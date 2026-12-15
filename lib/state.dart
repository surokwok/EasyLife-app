import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';

import 'ai.dart';
import 'app_icon.dart';
import 'csv_io.dart';
import 'goalcalc.dart';
import 'models.dart';

final AppState app = AppState();

/// День питания: известные приёмы, итог за день и «неизвестный» остаток.
class DayView {
  final String date;
  final List<Entry> meals;
  final Macros known;
  final Entry? totalEntry;
  final Macros? unknown; // остаток итога дня, не объяснённый приёмами
  const DayView(this.date, this.meals, this.known, this.totalEntry, this.unknown);

  Macros get total => known + (unknown ?? Macros.zero);
  bool get hasData => meals.isNotEmpty || totalEntry != null;
}

class DayRow {
  final String date;
  final Macros m, goal;
  const DayRow(this.date, this.m, this.goal);
}

class RangeStats {
  final List<DayRow> rows;
  final Macros sum, goalSum;
  const RangeStats({required this.rows, required this.sum, required this.goalSum});
  int get days => rows.length;
  Macros get avg => days == 0 ? Macros.zero : sum * (1.0 / days);
  Macros get goalAvg => days == 0 ? Macros.zero : goalSum * (1.0 / days);

  /// Разница за день в среднем: плюс = перебор относительно цели, минус = недобор.
  Macros get avgDiff => days == 0 ? Macros.zero : (sum - goalSum) * (1.0 / days);
}

class ImportResult {
  final int added, replaced, skipped;
  const ImportResult(this.added, this.replaced, this.skipped);
}

/// Акцентный цвет палитры: группа, название, текст на кнопке, пара по умолчанию и набор цветов БЖУ.
class AccentDef {
  final String group, name;
  final Color color;
  final bool darkText; // текст на кнопке этого цвета: тёмный (true) или белый
  final int pair; // индекс пары по умолчанию
  final int set; // индекс набора цветов белков/жиров/углеводов
  const AccentDef(this.group, this.name, this.color, this.darkText, this.pair, this.set);
}

const accentGroups = ['Неон', 'Спорт', 'Комфорт'];

const accentDefs = <AccentDef>[
  AccentDef('Неон', 'Лайм', Color(0xFFCCFF33), true, 1, 0),
  AccentDef('Неон', 'Циан', Color(0xFF00E0FF), true, 0, 0),
  AccentDef('Неон', 'Малиновый', Color(0xFFFF2E93), true, 0, 1),
  AccentDef('Неон', 'Пурпурный', Color(0xFFE040FB), true, 4, 2),
  AccentDef('Неон', 'Лимонный', Color(0xFFEEFF41), true, 3, 2),
  AccentDef('Неон', 'Ультрафиолет', Color(0xFF9A6CFF), true, 1, 3),
  AccentDef('Спорт', 'Индиго', Color(0xFF4F46E5), false, 7, 4),
  AccentDef('Спорт', 'Морской', Color(0xFF06B6D4), true, 6, 4),
  AccentDef('Спорт', 'Хвойный зелёный', Color(0xFF059669), true, 9, 5),
  AccentDef('Спорт', 'Розовый', Color(0xFFFF8FB8), true, 8, 5),
  AccentDef('Спорт', 'Коралловый', Color(0xFFFF7A59), true, 7, 6),
  AccentDef('Комфорт', 'Лаванда', Color(0xFFB7A6F2), true, 12, 7),
  AccentDef('Комфорт', 'Мятный лёд', Color(0xFFA3E4D4), true, 11, 7),
  AccentDef('Комфорт', 'Василёк', Color(0xFF8C9BCF), true, 15, 8),
  AccentDef('Комфорт', 'Дымка', Color(0xFF9FB4C7), true, 15, 9),
  AccentDef('Комфорт', 'Пудра', Color(0xFFE7B8C8), true, 14, 9),
];

final accentChoices = <Color>[for (final d in accentDefs) d.color];

/// Наборы цветов колец: белки, жиры, углеводы. Берутся по основному цвету.
const macroSets = <List<Color>>[
  [Color(0xFFFF5CC8), Color(0xFFA678FF), Color(0xFF5C8CFF)],
  [Color(0xFF00E0FF), Color(0xFF8C7CFF), Color(0xFFFFB3E1)],
  [Color(0xFFFF7AF0), Color(0xFF8C7CFF), Color(0xFF5CE0FF)],
  [Color(0xFFFF6CB8), Color(0xFF5C9CFF), Color(0xFFD0B8FF)],
  [Color(0xFFFF4D8D), Color(0xFFA78BFA), Color(0xFFB8F0FF)],
  [Color(0xFF5C9CFF), Color(0xFF38D0E8), Color(0xFFB8A8FF)],
  [Color(0xFFE05CC8), Color(0xFF6C7CFF), Color(0xFFB8F0E8)],
  [Color(0xFFE8A0BF), Color(0xFF5C70C0), Color(0xFFD8F0FF)],
  [Color(0xFFC85A8C), Color(0xFF6A5FC8), Color(0xFFB8D8E8)],
  [Color(0xFFD86C9C), Color(0xFF6C7CD0), Color(0xFFEAF0FF)],
];

/// Старая палитра из 10 цветов -> ближайший цвет текущей.
const _oldAccentMap = [0, 1, 10, 3, 14, 2, 10, 5, 6, 8];

/// Палитра из 20 цветов (версия 2) -> текущая: повторы заменены на похожие цвета.
const _v2AccentMap = [0, 1, 2, 0, 3, 4, 5, 1, 6, 7, 8, 9, 10, 7, 11, 12, 15, 13, 14, 15];

class AppState extends ChangeNotifier {
  List<Profile> profiles = [];
  String activeId = '';
  String themeName = 'dark'; // dark | light
  int accentIndex = 0;
  int accent2Index = 1; // дополнительный цвет
  int accentRole = 0; // какой цвет сейчас выбирается в настройках: 0 — основной, 1 — дополнительный (не сохраняется)
  bool offline = false;
  String geckoMode = 'live'; // геккон: live — живой, still — статичный, hidden — скрыт
  String diaryGhost = ''; // id фото дневника для призрака в камере; пусто — последнее фото
  bool diaryBlur = false; // размывать превью фотодневника
  String geminiKey = ''; // только на телефоне, в защищённом хранилище; в копию данных не попадает
  String geminiModel = '';
  List<String> geminiModels = [];
  String aiProvider = 'gemini'; // gemini | claude
  bool iconRandom = true; // менять иконку случайно после каждого использования
  String iconFixed = 'IconGuy';
  bool stepsSync = false; // подтягивать шаги из Health Connect
  DateTime? stepsSyncedAt;
  String claudeKey = '';
  String claudeModel = '';
  List<String> claudeModels = [];
  /// Ключи ИИ лежат в защищённом хранилище. false — хранилище недоступно,
  /// ключи пока пишутся в файл настроек (перенос повторится при следующем запуске).
  bool _keysSecure = false;
  bool get keysSecure => _keysSecure;
  /// В прочитанном файле были поля ключей (старый формат или запасной режим):
  /// тогда значения из файла главнее хранилища.
  bool _keysInFile = false;
  static const _secure = FlutterSecureStorage();
  DateTime selectedDate = dayOnly(DateTime.now());
  DateTime _seenToday = dayOnly(DateTime.now()); // какой день был «сегодня» в прошлый раз

  // только что добавленная запись — её карточка коротко подсветится
  String? _flashId;
  DateTime? _flashAt;
  void _flash(String id) {
    _flashId = id;
    _flashAt = DateTime.now();
  }

  /// true один раз для только что добавленной записи (в течение пары секунд).
  bool takeFlash(String id) {
    if (_flashId != id || _flashAt == null) return false;
    final fresh = DateTime.now().difference(_flashAt!).inSeconds < 3;
    _flashId = null;
    return fresh;
  }

  File? _file;
  String docsPath = '';
  Map<String, DayView>? _views;

  Profile get me => profiles.firstWhere((p) => p.id == activeId, orElse: () => profiles.first);
  ThemeMode get themeMode => themeName == 'light' ? ThemeMode.light : ThemeMode.dark;
  Color get accent => accentChoices[accentIndex.clamp(0, accentChoices.length - 1).toInt()];
  Color get accent2 => accentChoices[accent2Index.clamp(0, accentChoices.length - 1).toInt()];
  AccentDef get accentDef => accentDefs[accentIndex.clamp(0, accentDefs.length - 1).toInt()];

  /// Текст на кнопках основного цвета — из таблицы палитры.
  Color get onAccent => accentDef.darkText ? const Color(0xFF14181A) : Colors.white;

  /// Цвета белков, жиров и углеводов по набору основного цвета.
  List<Color> get macroColors => macroSets[accentDef.set];

  // ---------- загрузка / сохранение ----------

  /// Сообщение при запуске: данные пришлось чинить или брать из запасной копии.
  String? startupNotice;

  // ---------- сон ----------
  static const sleepCardIds = ['reg', 'debt', 'cycle', 'train', 'food', 'nap', 'ai'];
  double sleepGoal = 8; // часов
  bool morningAsk = true; // утренний вопрос «Как спал?»
  int morningAfter = 360; // с какого времени спрашивать, минуты от полуночи
  bool sleepImport = false; // подтягивать сон из Health Connect
  List<String> sleepOrder = [...sleepCardIds]; // порядок выводов на странице сна
  Set<String> sleepOff = {}; // скрытые выводы
  String morningSkip = ''; // день, когда утренний вопрос уже закрыт
  Map<String, dynamic>? sleepReview; // последний разбор недели от ИИ

  /// Сон за день: ночь (проснулся в этот день) и дневной.
  List<SleepSession> sleepOn(String date) =>
      me.sleep.where((x) => x.date == date).toList()..sort((a, b) => a.start.compareTo(b.start));

  /// Ночь этого дня (самая длинная, если записано несколько).
  SleepSession? nightOn(String date) {
    SleepSession? best;
    for (final x in me.sleep) {
      if (x.nap || x.date != date) continue;
      if (best == null || x.length > best.length) best = x;
    }
    return best;
  }

  void saveSleep(SleepSession x) {
    me.sleep.removeWhere((e) => e.id == x.id);
    me.sleep.add(x);
    commit();
  }

  void deleteSleep(String id) {
    me.sleep.removeWhere((e) => e.id == id);
    commit();
  }

  /// Сон из Health Connect: свои записи не трогаем, пересекающиеся с ними — пропускаем.
  int applyHealthSleep(List<SleepSession> list) {
    var n = 0;
    for (final x in list) {
      final clash = me.sleep.any((e) => e.source != 'hc' && e.start.isBefore(x.end) && x.start.isBefore(e.end));
      if (clash) continue;
      final i = me.sleep.indexWhere((e) => e.id == x.id);
      if (i >= 0) {
        final old = me.sleep[i];
        if (old.start == x.start && old.end == x.end) continue;
        me.sleep[i] = x;
      } else {
        me.sleep.add(x);
      }
      n++;
    }
    if (n > 0) commit();
    return n;
  }

  void setSleepOptions({double? goal, bool? ask, int? after, bool? import}) {
    if (goal != null) sleepGoal = goal.clamp(4.0, 12.0).toDouble();
    if (ask != null) morningAsk = ask;
    if (after != null) morningAfter = after.clamp(0, 23 * 60 + 59).toInt();
    if (import != null) sleepImport = import;
    commit();
  }

  void setSleepOrder(List<String> ids) {
    sleepOrder = ids;
    commit();
  }

  void setSleepCard(String id, bool on) {
    on ? sleepOff.remove(id) : sleepOff.add(id);
    commit();
  }

  bool sleepCardOn(String id) => !sleepOff.contains(id);

  void skipMorning() {
    morningSkip = dkey(DateTime.now());
    commit();
  }

  void setSleepReview(Map<String, dynamic> r) {
    sleepReview = r;
    commit();
  }

  // ---------- советы «Что съесть» ----------
  bool foodTips = true;
  bool foodFatGuard = false; // не предлагать то, что даёт перебор по жирам
  String speechMode = 'device'; // диктовка в «Подпись»: device — телефон, ai — ИИ (только Gemini)
  Set<String> foodFav = {}; // любимые (ключ — название в нижнем регистре)
  Set<String> foodStop = {}; // не предлагать
  Map<String, String> foodSnooze = {}; // «не сейчас»: ключ → день

  static String foodKey(String title) => title.trim().toLowerCase();

  void setFoodOptions({bool? tips, bool? fatGuard}) {
    if (tips != null) foodTips = tips;
    if (fatGuard != null) foodFatGuard = fatGuard;
    commit();
  }

  /// ИИ понимает голос только с ключом Gemini — с Claude диктует телефон.
  String get speechModeLive => speechMode == 'ai' && aiProvider == 'gemini' ? 'ai' : 'device';

  void setSpeechMode(String m) {
    speechMode = m == 'ai' ? 'ai' : 'device';
    commit();
  }

  void setFoodFav(String title, bool on) {
    final k = foodKey(title);
    if (on) {
      foodFav.add(k);
      foodStop.remove(k);
    } else {
      foodFav.remove(k);
    }
    commit();
  }

  void setFoodStop(String title, bool on) {
    final k = foodKey(title);
    if (on) {
      foodStop.add(k);
      foodFav.remove(k);
    } else {
      foodStop.remove(k);
    }
    commit();
  }

  void snoozeFood(String title) {
    final today = dkey(DateTime.now());
    foodSnooze.removeWhere((_, d) => d != today);
    foodSnooze[foodKey(title)] = today;
    commit();
  }

  bool foodSnoozed(String key) => foodSnooze[key] == dkey(DateTime.now());

  // ---------- резервные копии в памяти телефона ----------
  bool autoBackup = true; // каждый день полная копия с фото
  static const backupKeep = 2; // автокопий хранится ровно две: сегодня и вчера
  String backupFolder = ''; // своя папка для копий; пусто — «Загрузки/EasyLife»
  bool backupPhotos = true; // копии с фото (.zip) или только данные (.json)
  bool backupRemind = true; // раз в 2 недели напоминать сделать копию самому
  String lastAutoBackup = ''; // день последней автокопии
  DateTime? lastAutoBackupAt;
  DateTime? lastManualBackup;
  String remindSnooze = ''; // «позже» — до этого дня не напоминаем
  bool _changedSinceBackup = false;
  bool _backupBusy = false;
  static const remindEveryDays = 14;

  /// Первый целый JSON-объект в тексте (если к файлу прилип мусор — отбрасываем его).
  static String? _firstJsonObject(String s) {
    final start = s.indexOf('{');
    if (start < 0) return null;
    var depth = 0;
    var inStr = false, esc = false;
    for (var i = start; i < s.length; i++) {
      final c = s.codeUnitAt(i);
      if (inStr) {
        if (esc) {
          esc = false;
        } else if (c == 0x5C) {
          esc = true;
        } else if (c == 0x22) {
          inStr = false;
        }
        continue;
      }
      if (c == 0x22) {
        inStr = true;
      } else if (c == 0x7B) {
        depth++;
      } else if (c == 0x7D) {
        depth--;
        if (depth == 0) return s.substring(start, i + 1);
      }
    }
    return null;
  }

  /// Читает файл данных. repaired = пришлось отрезать мусор в конце.
  static Future<({Map<String, dynamic> j, bool repaired})?> _readData(File f) async {
    try {
      if (!await f.exists()) return null;
      final text = await f.readAsString();
      try {
        final j = jsonDecode(text) as Map<String, dynamic>;
        if (j['profiles'] is List) return (j: j, repaired: false);
      } catch (_) {}
      final part = _firstJsonObject(text);
      if (part == null) return null;
      final j = jsonDecode(part) as Map<String, dynamic>;
      if (j['profiles'] is! List || (j['profiles'] as List).isEmpty) return null;
      return (j: j, repaired: true);
    } catch (_) {
      return null;
    }
  }

  Future<void> load() async => loadFrom(await getApplicationDocumentsDirectory());

  /// Загрузка данных из папки [dir]. Отдельно от [load], чтобы проверять тестами.
  /// Исходный файл, который не прочитался целиком, всегда остаётся копией «broken»:
  /// последующие сохранения его уже не затрут.
  @visibleForTesting
  Future<void> loadFrom(Directory dir) async {
    docsPath = dir.path;
    _file = File('${dir.path}/easylife_v2.json'); // отдельный файл: данные версии 1 не подтягиваются
    final main = _file!;
    final bak = File('${main.path}.bak');
    final mainExists = await main.exists();
    final r = await _readData(main);
    final fromMain = r != null && _tryApply(r.j);
    var skipped = fromMain ? parseSkipped : 0;
    var fromBak = false;
    if (!fromMain) {
      final b = await _readData(bak);
      fromBak = b != null && _tryApply(b.j);
      if (fromBak) {
        skipped = parseSkipped;
      } else if (await bak.exists()) {
        await _keepBroken(bak, '-bak');
      }
    }
    if (mainExists && (!fromMain || r.repaired || skipped > 0)) await _keepBroken(main);
    final notes = <String>[
      if (fromBak) 'Файл данных был повреждён. Данные восстановлены из запасной копии — проверь последние записи.',
      if (fromMain && r.repaired) 'Файл данных был повреждён, но его удалось починить. Проверь последние записи.',
      if (!fromMain && !fromBak && mainExists)
        'Файл данных повреждён и не читается. Повреждённая копия сохранена — восстанови данные из бэкапа в настройках.',
      if (skipped > 0)
        'Часть записей не прочиталась ($skipped) — они пропущены. Исходный файл сохранён отдельно.',
    ];
    if (notes.isNotEmpty) startupNotice = notes.join('\n\n');
    _writeGeckoMode();
    if (profiles.isEmpty) {
      final p = Profile(id: newId(), name: 'Я');
      profiles.add(p);
      activeId = p.id;
    }
    await _loadKeys();
    await save();
    // после переноса ключ остался в запасной копии .bak — второе сохранение её перепишет
    if (_keysSecure && _keysInFile) {
      _keysInFile = false;
      await save();
    }
  }

  /// Разбирает прочитанный файл. false — не вышло, состояние сброшено к пустому.
  bool _tryApply(Map<String, dynamic> j) {
    parseSkipped = 0;
    try {
      _apply(j);
      // профили в файле есть, но ни один не прочитался — файл считаем нечитаемым
      if (profiles.isEmpty && (j['profiles'] as List).isNotEmpty) throw const FormatException('профили');
      return true;
    } catch (_) {
      profiles = [];
      _keysInFile = false;
      geminiKey = '';
      claudeKey = '';
      return false;
    }
  }

  /// Копия файла, который не прочитался целиком: рядом, с отметкой времени.
  Future<void> _keepBroken(File f, [String tag = '']) async {
    try {
      await f.copy('$docsPath/easylife_v2.broken$tag-${DateTime.now().millisecondsSinceEpoch}.json');
    } catch (_) {}
  }

  /// Ключи ИИ: переносит из файла в защищённое хранилище или читает оттуда.
  /// Если хранилище не работает, ключи остаются в файле и ничего не теряется.
  Future<void> _loadKeys() async {
    try {
      geminiKey = await _syncKey('geminiKey', geminiKey);
      claudeKey = await _syncKey('claudeKey', claudeKey);
      _keysSecure = true; // дальше файл настроек пишется уже без ключей
    } catch (_) {
      _keysSecure = false; // значение ключа в ошибку не попадает
    }
  }

  Future<String> _syncKey(String name, String fromFile) async {
    if (!_keysInFile) return await _secure.read(key: name) ?? '';
    if (await _secure.read(key: name) != (fromFile.isEmpty ? null : fromFile)) {
      if (fromFile.isEmpty) {
        await _secure.delete(key: name);
      } else {
        await _secure.write(key: name, value: fromFile);
      }
      // убираем из файла, только если хранилище точно запомнило
      if (await _secure.read(key: name) != (fromFile.isEmpty ? null : fromFile)) throw StateError('not stored');
    }
    return fromFile;
  }

  /// Новый ключ (или удаление) — в хранилище. Не вышло: ключ уходит в файл.
  void _storeKey(String name, String value) {
    if (!_keysSecure) return;
    (value.isEmpty ? _secure.delete(key: name) : _secure.write(key: name, value: value)).catchError((Object _) {
      _keysSecure = false;
      commit();
    });
  }

  void _apply(Map<String, dynamic> j) {
    profiles = listOf(j['profiles'], Profile.fromJson);
    if (profiles.length > maxProfiles) profiles = profiles.sublist(0, maxProfiles);
    activeId = '${j['activeId'] ?? ''}';
    themeName = '${j['theme'] ?? 'dark'}' == 'light' ? 'light' : 'dark';
    final ver = j['accentV'] is num ? (j['accentV'] as num).toInt() : 1;
    int readAccent(Object? v, int def) {
      if (v is! num) return def;
      final i = v.toInt();
      if (ver <= 1) return _oldAccentMap[i.clamp(0, _oldAccentMap.length - 1).toInt()]; // перенос со старой палитры
      if (ver == 2) return _v2AccentMap[i.clamp(0, _v2AccentMap.length - 1).toInt()];
      return i.clamp(0, accentDefs.length - 1).toInt();
    }

    accentIndex = readAccent(j['accent'], 0);
    accent2Index = readAccent(j['accent2'], 1);
    offline = j['offline'] == true;
    geckoMode = const ['live', 'still', 'hidden'].contains(j['gecko']) ? '${j['gecko']}' : 'live';
    diaryBlur = j['diaryBlur'] == true;
    diaryGhost = '${j['diaryGhost'] ?? ''}';
    _keysInFile = j.containsKey('geminiKey') || j.containsKey('claudeKey');
    geminiKey = '${j['geminiKey'] ?? ''}';
    geminiModel = '${j['geminiModel'] ?? ''}';
    geminiModels = strList(j['geminiModels']);
    aiProvider = j['aiProvider'] == 'claude' ? 'claude' : 'gemini';
    iconRandom = j['iconRandom'] != false;
    iconFixed = '${j['iconFixed'] ?? 'IconGuy'}';
    if (!appIcons.any((o) => o.id == iconFixed)) iconFixed = 'IconGuy'; // имена из версии 0.4 больше не существуют
    stepsSync = j['stepsSync'] == true;
    autoBackup = j['autoBackup'] != false;
    backupFolder = '${j['backupFolder'] ?? ''}';
    backupPhotos = j['backupPhotos'] != false;
    backupRemind = j['backupRemind'] != false;
    lastAutoBackup = '${j['lastAutoBackup'] ?? ''}';
    lastAutoBackupAt = DateTime.tryParse('${j['lastAutoBackupAt'] ?? ''}');
    lastManualBackup = DateTime.tryParse('${j['lastManualBackup'] ?? ''}');
    remindSnooze = '${j['remindSnooze'] ?? ''}';
    sleepGoal = j['sleepGoal'] is num ? (j['sleepGoal'] as num).toDouble() : 8;
    morningAsk = j['morningAsk'] != false;
    morningAfter = j['morningAfter'] is num ? (j['morningAfter'] as num).toInt() : 360;
    sleepImport = j['sleepImport'] == true;
    final order = strList(j['sleepOrder']).where(sleepCardIds.contains).toList();
    sleepOrder = [...order, ...sleepCardIds.where((id) => !order.contains(id))];
    sleepOff = strList(j['sleepOff']).toSet();
    morningSkip = '${j['morningSkip'] ?? ''}';
    foodTips = j['foodTips'] != false;
    foodFatGuard = j['foodFatGuard'] == true;
    speechMode = j['speechMode'] == 'ai' ? 'ai' : 'device';
    foodFav = strList(j['foodFav']).toSet();
    foodStop = strList(j['foodStop']).toSet();
    foodSnooze = j['foodSnooze'] is Map ? (j['foodSnooze'] as Map).map((k, v) => MapEntry('$k', '$v')) : {};
    sleepReview = j['sleepReview'] is Map ? Map<String, dynamic>.from(j['sleepReview'] as Map) : null;
    claudeKey = '${j['claudeKey'] ?? ''}';
    claudeModel = '${j['claudeModel'] ?? ''}';
    claudeModels = strList(j['claudeModels']);
    if (profiles.isNotEmpty && !profiles.any((p) => p.id == activeId)) activeId = profiles.first.id;
    _views = null;
  }

  Map<String, dynamic> toJson() => {
        'version': 2,
        'activeId': activeId,
        'theme': themeName,
        'accent': accentIndex,
        'accent2': accent2Index,
        'accentV': 3,
        'offline': offline,
        'gecko': geckoMode,
        'diaryGhost': diaryGhost,
        'diaryBlur': diaryBlur,
        if (!_keysSecure) 'geminiKey': geminiKey,
        'geminiModel': geminiModel,
        'geminiModels': geminiModels,
        'aiProvider': aiProvider,
        'iconRandom': iconRandom,
        'iconFixed': iconFixed,
        'stepsSync': stepsSync,
        'autoBackup': autoBackup,
        'backupFolder': backupFolder,
        'backupPhotos': backupPhotos,
        'backupRemind': backupRemind,
        'lastAutoBackup': lastAutoBackup,
        'lastAutoBackupAt': lastAutoBackupAt?.toIso8601String(),
        'lastManualBackup': lastManualBackup?.toIso8601String(),
        'remindSnooze': remindSnooze,
        'sleepGoal': sleepGoal,
        'morningAsk': morningAsk,
        'morningAfter': morningAfter,
        'sleepImport': sleepImport,
        'sleepOrder': sleepOrder,
        'sleepOff': sleepOff.toList(),
        'morningSkip': morningSkip,
        'sleepReview': sleepReview,
        'foodTips': foodTips,
        'foodFatGuard': foodFatGuard,
        'speechMode': speechMode,
        'foodFav': foodFav.toList(),
        'foodStop': foodStop.toList(),
        'foodSnooze': foodSnooze,
        if (!_keysSecure) 'claudeKey': claudeKey,
        'claudeModel': claudeModel,
        'claudeModels': claudeModels,
        'profiles': profiles.map((p) => p.toJson()).toList(),
      };

  bool _saving = false, _dirty = false;

  /// Последняя запись на диск не удалась (нет места и т. п.): на экране висит предупреждение.
  bool saveFailed = false;

  /// Сохранения идут строго по очереди: два одновременных раньше писали в один файл и портили его.
  Future<void> save() async {
    _dirty = true;
    if (_saving) return; // текущее сохранение после себя запишет свежие данные
    _saving = true;
    try {
      while (_dirty) {
        _dirty = false;
        await _writeNow();
      }
      if (saveFailed) {
        saveFailed = false;
        notifyListeners();
      }
    } catch (_) {
      // данные остаются в памяти; следующее изменение попробует записать снова
      if (!saveFailed) {
        saveFailed = true;
        notifyListeners();
      }
    } finally {
      _saving = false;
    }
  }

  /// Повторить запись после предупреждения (кнопка «Ещё раз»).
  Future<void> retrySave() => save();

  Future<void> _writeNow() async {
    final f = _file;
    if (f == null) return;
    final tmp = File('${f.path}.tmp');
    final raf = await tmp.open(mode: FileMode.write);
    try {
      await raf.writeString(encodeData(toJson()));
      await raf.flush(); // сразу на диск, а не «когда-нибудь»
    } finally {
      await raf.close();
    }
    // прошлый рабочий файл остаётся запасной копией
    if (await f.exists()) {
      try {
        await f.copy('${f.path}.bak');
      } catch (_) {}
    }
    await tmp.rename(f.path);
  }

  void commit() {
    _changedSinceBackup = true;
    _views = null;
    notifyListeners();
    save();
  }

  void selectDate(DateTime d) {
    selectedDate = dayOnly(d);
    notifyListeners();
  }

  /// Вернулись в приложение, а дата сменилась: если был открыт «сегодняшний» день,
  /// переключаемся на новый. Выбранный вручную другой день остаётся.
  void refreshToday([DateTime? now]) {
    final today = dayOnly(now ?? DateTime.now());
    if (today == _seenToday) return;
    final wasToday = selectedDate == _seenToday;
    _seenToday = today;
    selectDate(wasToday ? today : selectedDate); // и подписи «Сегодня»/«Вчера» обновятся
  }

  // ---------- питание ----------

  Map<String, DayView> get views => _views ??= _buildViews();

  Map<String, DayView> _buildViews() {
    final byDate = <String, List<Entry>>{};
    for (final e in me.entries) {
      byDate.putIfAbsent(e.date, () => []).add(e);
    }
    final out = <String, DayView>{};
    byDate.forEach((date, list) {
      final meals = list.where((e) => !e.isTotal).toList();
      Entry? total;
      for (final e in list) {
        if (e.isTotal) total = e;
      }
      meals.sort((a, b) {
        final ta = a.time, tb = b.time;
        if (ta != null && tb != null) {
          final c = ta.compareTo(tb);
          return c != 0 ? c : a.id.compareTo(b.id);
        }
        if (ta != null) return -1; // с временем — выше по времени
        if (tb != null) return 1;
        // без времени — в порядке, расставленном пальцем; новые — в конец
        final pa = a.pos ?? double.infinity, pb = b.pos ?? double.infinity;
        final c = pa.compareTo(pb);
        return c != 0 ? c : a.id.compareTo(b.id);
      });
      var known = Macros.zero;
      for (final m in meals) {
        known = known + m.macros;
      }
      Macros? unknown;
      if (total != null) {
        final rest = (total.macros - known).atLeastZero();
        if (!rest.isEmpty) unknown = rest;
      }
      out[date] = DayView(date, meals, known, total, unknown);
    });
    return out;
  }

  DayView dayView(String date) => views[date] ?? DayView(date, const [], Macros.zero, null, null);

  bool hasFoodOn(String date) => views[date]?.hasData ?? false;

  /// Последняя дата, за которую есть записи питания.
  String? get lastFoodDate {
    String? best;
    views.forEach((k, v) {
      if (v.hasData && (best == null || k.compareTo(best!) > 0)) best = k;
    });
    return best;
  }

  /// Почему день закрыт (null — открыт). Только закрытые дни идут в статистику.
  String? closedReason(String date) {
    if (!hasFoodOn(date)) return null;
    if (me.openDays.contains(date)) {
      // Открыт, когда был последним днём: действует до начала следующего.
      final last = lastFoodDate;
      if (me.openUntilNext.contains(date) && last != null && last.compareTo(date) > 0) return 'начат следующий день';
      return null;
    }
    if (me.closedDays.contains(date)) return 'закрыт вручную';
    if (views[date]?.totalEntry != null) return 'внесён итог за день';
    final last = lastFoodDate;
    if (last != null && last.compareTo(date) > 0) return 'начат следующий день';
    return null;
  }

  bool isClosed(String date) => closedReason(date) != null;

  void setClosed(String date, bool closed) {
    if (closed) {
      me.openDays.remove(date);
      me.openUntilNext.remove(date);
      me.closedDays.add(date);
    } else {
      final last = lastFoodDate;
      me.closedDays.remove(date);
      me.openDays.add(date);
      // Открыли последний день — закроется сам, когда начнётся следующий.
      if (last == null || last.compareTo(date) <= 0) {
        me.openUntilNext.add(date);
      } else {
        me.openUntilNext.remove(date);
      }
    }
    commit();
  }

  /// Сколько дней с записями в периоде пока не закрыто (в статистику не попали).
  int openDaysIn(DateTime from, DateTime to) {
    final a = dkey(from), b = dkey(to);
    return views.entries.where((e) => e.value.hasData && e.key.compareTo(a) >= 0 && e.key.compareTo(b) <= 0 && !isClosed(e.key)).length;
  }

  bool get hasGoals => me.goals.isNotEmpty;

  Macros goalOn(String date) {
    Goal? best;
    for (final g in me.goals) {
      if (g.from.compareTo(date) <= 0 && (best == null || g.from.compareTo(best.from) > 0)) best = g;
    }
    if (best == null && me.goals.isNotEmpty) {
      best = me.goals.reduce((a, b) => a.from.compareTo(b.from) <= 0 ? a : b);
    }
    return best?.macros ?? Macros.zero;
  }

  RangeStats rangeStats(DateTime from, DateTime to) {
    final a = dkey(from), b = dkey(to);
    final keys = views.entries
        .where((e) => e.value.hasData && e.key.compareTo(a) >= 0 && e.key.compareTo(b) <= 0 && isClosed(e.key))
        .map((e) => e.key)
        .toList()
      ..sort();
    final rows = [for (final k in keys) DayRow(k, views[k]!.total, goalOn(k))];
    var sum = Macros.zero, gsum = Macros.zero;
    for (final r in rows) {
      sum = sum + r.m;
      gsum = gsum + r.goal;
    }
    return RangeStats(rows: rows, sum: sum, goalSum: gsum);
  }

  /// Сколько дней подряд (до сегодня) есть хотя бы один приём пищи или итог дня.
  int streak() {
    var d = dayOnly(DateTime.now());
    if (!hasFoodOn(dkey(d))) d = d.subtract(const Duration(days: 1));
    var n = 0;
    while (hasFoodOn(dkey(d))) {
      n++;
      d = d.subtract(const Duration(days: 1));
    }
    return n;
  }

  void saveEntry(Entry e) {
    if (e.isTotal) me.entries.removeWhere((x) => x.isTotal && x.date == e.date && x.id != e.id);
    final i = me.entries.indexWhere((x) => x.id == e.id);
    if (i >= 0) {
      final old = me.entries[i].photo;
      me.entries[i] = e;
      if (old != e.photo) _dropPhotosIfUnused([old]); // фото заменили или убрали
    } else {
      me.entries.add(e);
      _flash(e.id);
    }
    commit();
  }

  /// Новый порядок приёмов без времени за день (ids — в нужном порядке).
  void reorderMeals(List<String> ids) {
    for (var i = 0; i < ids.length; i++) {
      final k = me.entries.indexWhere((e) => e.id == ids[i]);
      if (k >= 0) me.entries[k] = me.entries[k].withPos(i.toDouble());
    }
    commit();
  }

  void deleteEntry(String id) {
    final photos = [for (final e in me.entries) if (e.id == id) e.photo];
    me.entries.removeWhere((e) => e.id == id);
    _dropPhotosIfUnused(photos);
    commit();
  }

  void upsertProduct(Product p) {
    me.products.removeWhere((x) => x.name.toLowerCase() == p.name.toLowerCase());
    me.products.add(p);
    me.products.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    commit();
  }

  /// Продукт изменили (в том числе переименовали): старая запись заменяется новой.
  void replaceProduct(String? oldName, Product p) {
    if (oldName != null) me.products.removeWhere((x) => x.name.toLowerCase() == oldName.toLowerCase());
    upsertProduct(p);
  }

  /// Продукт стал блюдом: блюдо сохраняется, продукт убирается.
  void productToDish(String name, Dish d) {
    me.products.removeWhere((x) => x.name.toLowerCase() == name.toLowerCase());
    upsertDish(d);
  }

  void deleteProduct(String name) {
    me.products.removeWhere((x) => x.name.toLowerCase() == name.toLowerCase());
    commit();
  }

  Product? productNamed(String name) {
    final n = name.trim().toLowerCase();
    for (final x in me.products) {
      if (x.name.toLowerCase() == n) return x;
    }
    return null;
  }

  /// Обычная порция продукта: сохранённая, иначе вес из последней записи с таким названием, иначе 100 г.
  double portionOf(Product p) {
    if (p.portion != null && p.portion! > 0) return p.portion!;
    final n = p.name.toLowerCase();
    Entry? last;
    for (final e in me.entries) {
      if (e.grams == null || e.title.toLowerCase() != n) continue;
      if (last == null || e.date.compareTo(last.date) > 0) last = e;
    }
    return last?.grams ?? 100;
  }

  // ---------- мои блюда ----------

  void upsertDish(Dish d) {
    me.dishes.removeWhere((x) => x.id == d.id || x.name.toLowerCase() == d.name.toLowerCase());
    me.dishes.add(d);
    me.dishes.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    commit();
  }

  void deleteDish(String id) {
    me.dishes.removeWhere((x) => x.id == id);
    commit();
  }

  /// Другое блюдо с таким же названием (кроме блюда [id]).
  Dish? dishClash(String name, String? id) =>
      me.dishes.where((x) => x.id != id && x.name.toLowerCase() == name.trim().toLowerCase()).firstOrNull;

  void renameDish(String id, String name) {
    final i = me.dishes.indexWhere((x) => x.id == id);
    if (i < 0 || name.trim().isEmpty) return;
    final d = me.dishes[i];
    me.dishes[i] = Dish(id: d.id, name: name.trim(), items: d.items);
    commit();
  }

  // ---------- активность ----------

  List<Activity> activitiesOn(String date) =>
      me.activities.where((a) => a.date == date && a.type != Activity.steps).toList()
        ..sort((a, b) {
          final ta = a.time ?? '', tb = b.time ?? '';
          final c = ta.compareTo(tb);
          return c != 0 ? c : a.id.compareTo(b.id);
        });

  int stepsOn(String date) {
    var n = 0;
    for (final a in me.activities) {
      if (a.date == date && a.type == Activity.steps) n += a.stepCount;
    }
    return n;
  }

  double activeKcalOn(String date) =>
      me.activities.where((a) => a.date == date).fold<double>(0, (s, a) => s + a.kcal);

  bool hasActivityOn(String date) => me.activities.any((a) => a.date == date);

  double get weightForCalc => me.latestWeight?.kg ?? 70;

  void saveActivity(Activity a) {
    if (a.type == Activity.steps) {
      me.activities.removeWhere((x) => x.type == Activity.steps && x.date == a.date && x.id != a.id);
    }
    final i = me.activities.indexWhere((x) => x.id == a.id);
    if (i >= 0) {
      me.activities[i] = a;
    } else {
      me.activities.add(a);
      _flash(a.id);
    }
    commit();
  }

  void deleteActivity(String id) {
    me.activities.removeWhere((a) => a.id == id);
    commit();
  }

  // ---------- цели и вес ----------

  void upsertGoal(Goal g) {
    me.goals.removeWhere((x) => x.from == g.from);
    me.goals.add(g);
    me.goals.sort((a, b) => a.from.compareTo(b.from));
    commit();
  }

  void deleteGoal(String from) {
    me.goals.removeWhere((x) => x.from == from);
    commit();
  }

  void addWeight(String date, double kg) {
    me.weights.removeWhere((w) => w.date == date);
    me.weights.add(WeightPoint(date, kg));
    me.weights.sort((a, b) => a.date.compareTo(b.date));
    _flash('w-$date');
    commit();
  }

  void deleteWeight(String date) {
    me.weights.removeWhere((w) => w.date == date);
    commit();
  }

  /// Сохраняет цель целиком и сразу пересчитывает норму на сегодня (прошлые дни не трогаются).
  /// protein и fat: null — рекомендуемые для цели.
  void setGoal({
    required String type,
    WeightPlan? plan,
    required String level,
    double? protein,
    double? fat,
    bool auto = true,
    bool extend = false,
  }) {
    final p = me;
    final edit = editsCurrentGoal(p, type, extend: extend);
    final old = p.plan;
    // у той же цели начало пути не меняется
    if (edit && old != null && plan != null) {
      plan = WeightPlan(startDate: old.startDate, startKg: old.startKg, targetDate: plan.targetDate, targetKg: plan.targetKg);
    }
    if (!edit) _archiveGoal();
    p.goalType = type;
    p.trainingLevel = level;
    p.proteinPerKg = protein;
    p.fatShare = fat;
    p.plan = goalNeedsPlan(type) ? plan : null; // поддержанию и рекомпозиции вес и дата не нужны
    p.autoGoal = goalNeedsPlan(type) && auto; // автоподстройка — только у целей с весом и датой
    if (!edit) _startGoal();
    _writeGoalToday();
    commit();
  }

  /// Цель «Вручную»: свои калории и БЖУ, автоподстройка выключается.
  void setManualGoalType() {
    if (me.goalType != GoalType.manual) {
      _archiveGoal();
      _startGoal();
    }
    me.goalType = GoalType.manual;
    me.autoGoal = false;
    commit();
  }

  /// Убрать цель. Уже созданные цели на день остаются.
  void clearGoal() {
    _archiveGoal();
    _startGoal();
    me.plan = null;
    me.autoGoal = false;
    me.goalType = me.goals.isNotEmpty ? GoalType.manual : '';
    commit();
  }

  /// Текущая цель уходит в историю (если была).
  void _archiveGoal() {
    final p = me;
    if (p.goalType.isEmpty) return;
    final today = dkey(DateTime.now());
    final plan = p.plan;
    final rec = goalNeedsPlan(p.goalType) ? plan : null;
    p.goalHistory.add(GoalRecord(
      type: p.goalType,
      start: p.goalStart.isNotEmpty ? p.goalStart : (plan?.startDate ?? today),
      end: today,
      startKg: rec?.startKg,
      targetKg: rec?.targetKg,
      targetDate: rec?.targetDate,
      endKg: p.latestWeight?.kg,
    ));
  }

  /// Новая цель начинается с чистого листа: поправки, напоминания и окно срока — заново.
  void _startGoal() {
    final p = me;
    p.goalStart = dkey(DateTime.now());
    p.kcalCorrection = 0;
    p.adjustCheckedAt = '';
    p.recompRemindedAt = '';
    p.goalEndHandled = '';
  }

  /// Записывает норму на сегодня по текущей цели (только по действию пользователя:
  /// сохранение цели, «Пересчитать сейчас», «Принять»). Прошлые дни сохраняют старую цель.
  bool _writeGoalToday() {
    final p = me;
    final t = p.goalType;
    if (t.isEmpty || t == GoalType.manual) return false;
    if (goalNeedsPlan(t) && p.plan == null) return false;
    final today = dayOnly(DateTime.now());
    final r = computeGoal(p);
    if (r == null) return false;
    p.goals.removeWhere((x) => x.from == dkey(today));
    p.goals.add(Goal(dkey(today), r.macros, auto: true));
    p.goals.sort((a, b) => a.from.compareTo(b.from));
    return true;
  }

  // ---------- автоподстройка, окончание цели, рекомпозиция ----------

  /// Предложение автоподстройки для карточки на «Питании» или null.
  AdjustOffer? get adjustSuggestion => adjustOffer(me);

  void acceptAdjust(AdjustOffer o) {
    me.kcalCorrection += o.step;
    me.adjustCheckedAt = dkey(DateTime.now());
    _writeGoalToday();
    commit();
  }

  void snoozeAdjust() {
    me.adjustCheckedAt = dkey(DateTime.now());
    commit();
  }

  /// Срок цели с весом и датой вышел, а окно об этом ещё не показано.
  bool get goalEnded {
    final p = me, plan = p.plan;
    if (!goalNeedsPlan(p.goalType) || plan == null) return false;
    return dayOnly(DateTime.now()).isAfter(parseKey(plan.targetDate)) && p.goalEndHandled != plan.targetDate;
  }

  void markGoalEndShown() {
    final plan = me.plan;
    if (plan == null) return;
    me.goalEndHandled = plan.targetDate;
    commit();
  }

  /// Рекомпозиция: раз в 4 недели напомнить проверить результат.
  bool get recompDue {
    final p = me;
    if (p.goalType != GoalType.recomp || p.goalStart.isEmpty) return false;
    final since = p.recompRemindedAt.isNotEmpty ? p.recompRemindedAt : p.goalStart;
    return dayOnly(DateTime.now()).difference(parseKey(since)).inDays >= 28;
  }

  void recompReminded() {
    me.recompRemindedAt = dkey(DateTime.now());
    commit();
  }

  /// Вызывать после правки роста, даты рождения или пола: пересчитывает норму на сегодня по цели.
  void profileChanged() {
    _writeGoalToday();
    commit();
  }

  void recalcGoalNow() {
    _writeGoalToday();
    commit();
  }

  // ---------- профили и настройки ----------

  void setActive(String id) {
    activeId = id;
    commit();
  }

  bool get canAddProfile => profiles.length < maxProfiles;

  void addProfile(String name) {
    if (!canAddProfile) return;
    final p = Profile(id: newId(), name: name);
    profiles.add(p);
    activeId = p.id;
    commit();
  }

  void deleteProfile(String id) {
    if (profiles.length <= 1) return;
    final photos = [
      for (final p in profiles)
        if (p.id == id) ...[
          p.avatar,
          for (final e in p.entries) e.photo,
          for (final d in p.diary) ...[d.file, d.thumb],
        ],
    ];
    profiles.removeWhere((p) => p.id == id);
    if (activeId == id) activeId = profiles.first.id;
    _dropPhotosIfUnused(photos);
    commit();
  }

  void setTheme(String name) {
    themeName = name;
    commit();
  }

  void setAccentRole(int r) {
    accentRole = r;
    notifyListeners();
  }

  void setAccent2(int i) {
    accent2Index = i;
    commit();
  }

  void setAccent(int i) {
    accentIndex = i;
    commit();
  }

  bool get aiReady => aiProvider == 'claude'
      ? claudeKey.isNotEmpty && claudeModel.isNotEmpty
      : geminiKey.isNotEmpty && geminiModel.isNotEmpty;

  String get aiModel => aiProvider == 'claude' ? claudeModel : geminiModel;

  AiConfig get aiConfig => aiProvider == 'claude'
      ? AiConfig(provider: 'claude', key: claudeKey, model: claudeModel)
      : AiConfig(
          provider: 'gemini',
          key: geminiKey,
          model: geminiModel,
          models: geminiModels,
          onModelSwitch: (m) {
            geminiModel = m; // запоминаем модель, которая ответила
            commit();
          },
        );

  void setAiProvider(String p) {
    aiProvider = p == 'claude' ? 'claude' : 'gemini';
    commit();
  }

  void setClaude(String key, String model, List<String> models) {
    claudeKey = key;
    claudeModel = model;
    claudeModels = models;
    _storeKey('claudeKey', key);
    commit();
  }

  void setClaudeModel(String m) {
    claudeModel = m;
    commit();
  }

  void setGemini(String key, String model, List<String> models) {
    geminiKey = key;
    geminiModel = model;
    geminiModels = models;
    _storeKey('geminiKey', key);
    commit();
  }

  void setGeminiModel(String m) {
    geminiModel = m;
    commit();
  }

  void setIconMode({required bool random, String? fixed}) {
    iconRandom = random;
    if (fixed != null) iconFixed = fixed;
    commit();
  }

  void setStepsSync(bool v) {
    stepsSync = v;
    commit();
  }

  /// Записывает шаги из Health Connect: по одной записи на день, данные Google Fit главнее ручного ввода.
  int applyHealthSteps(Map<String, int> byDate) {
    var changed = 0;
    final w = weightForCalc;
    byDate.forEach((date, steps) {
      final i = me.activities.indexWhere((a) => a.type == Activity.steps && a.date == date);
      if (i >= 0 && me.activities[i].stepCount == steps && me.activities[i].url == 'healthconnect') return;
      me.activities.removeWhere((a) => a.type == Activity.steps && a.date == date);
      me.activities.add(Activity(
        id: 'hc-$date',
        date: date,
        type: Activity.steps,
        title: 'Шаги',
        url: 'healthconnect',
        stepCount: steps,
        kcal: stepsKcal(steps, w),
      ));
      changed++;
    });
    stepsSyncedAt = DateTime.now();
    // без изменений не переписываем файл и не запускаем новую копию с фото
    changed > 0 ? commit() : notifyListeners();
    return changed;
  }

  bool stepsFromHealth(String date) =>
      me.activities.any((a) => a.type == Activity.steps && a.date == date && a.url == 'healthconnect');

  void setGeckoMode(String v) {
    geckoMode = v;
    _writeGeckoMode();
    commit();
  }

  /// Режим геккона отдельным файлом: заставка читает его раньше, чем загрузятся данные.
  void _writeGeckoMode() {
    if (docsPath.isEmpty) return;
    File('$docsPath/gecko_mode').writeAsString(geckoMode).catchError((Object _) => File(''));
  }

  void setOffline(bool v) {
    offline = v;
    commit();
  }

  // ---------- фото ----------

  String photoFile(String rel) => '$docsPath/$rel';

  /// Фото еды и аватары: JPEG (так его понимает ИИ), короткая сторона до 960 px.
  Future<String> savePhoto(XFile x, {String folder = 'photos'}) async {
    final dir = Directory('$docsPath/$folder');
    await dir.create(recursive: true);
    final rel = '$folder/${newId()}.jpg';
    try {
      final out = await FlutterImageCompress.compressAndGetFile(x.path, '$docsPath/$rel',
          minWidth: 960, minHeight: 960, quality: 82, format: CompressFormat.jpeg);
      if (out != null) return rel;
    } catch (_) {}
    await File(x.path).copy('$docsPath/$rel');
    return rel;
  }

  // ---------- фотодневник ----------

  static const diaryPerDay = 3;

  /// Фото дневника активного профиля: новые даты сверху, внутри дня по порядку добавления.
  List<DiaryPhoto> get diarySorted {
    final l = [...me.diary];
    l.sort((a, b) {
      final c = b.date.compareTo(a.date);
      return c != 0 ? c : a.addedAt.compareTo(b.addedAt);
    });
    return l;
  }

  List<DiaryPhoto> diaryOn(String date) =>
      [for (final d in me.diary) if (d.date == date) d]..sort((a, b) => a.addedAt.compareTo(b.addedAt));

  /// Самое свежее фото — для плитки в профиле и контура в камере.
  DiaryPhoto? get diaryLatest => me.diary.isEmpty ? null : diarySorted.first;

  /// Фото для призрака в камере: выбранное, а если его нет (не выбрано или удалено) — последнее.
  DiaryPhoto? get diaryGhostPhoto {
    if (diaryGhost.isNotEmpty) {
      for (final d in me.diary) {
        if (d.id == diaryGhost) return d;
      }
    }
    return diaryLatest;
  }

  bool isDiaryGhost(DiaryPhoto p) => diaryGhost.isNotEmpty && p.id == diaryGhost;

  /// Призрак один на весь дневник: новое фото снимает прежнее. id == null — снять.
  void setDiaryGhost(String? id) {
    diaryGhost = id ?? '';
    commit();
  }

  /// Скрыть или показать фото (одно или несколько).
  void setDiaryHidden(Iterable<DiaryPhoto> list, bool hidden) {
    for (final d in list) {
      d.hidden = hidden;
    }
    commit();
  }

  /// Сжимает исходник в webp. side — короткая сторона (960 → длинная ~1280 для фото 3:4).
  Future<String> _compressInto(String src, String folder, {required int side, required int quality}) async {
    final dir = Directory('$docsPath/$folder');
    await dir.create(recursive: true);
    final rel = '$folder/${newId()}.webp';
    XFile? out;
    try {
      out = await FlutterImageCompress.compressAndGetFile(
        src,
        '$docsPath/$rel',
        minWidth: side,
        minHeight: side,
        quality: quality,
        format: CompressFormat.webp,
      );
    } catch (_) {
      out = null;
    }
    if (out == null) {
      // Сжать не вышло (редкий формат): кладём как есть.
      final ext = src.contains('.') ? src.substring(src.lastIndexOf('.')) : '.jpg';
      final raw = '$folder/${newId()}$ext';
      await File(src).copy('$docsPath/$raw');
      return raw;
    }
    return rel;
  }

  Future<String> _makeThumb(String fileRel) => _compressInto('$docsPath/$fileRel', 'diary_thumbs', side: 300, quality: 70);

  /// Добавляет фото в дневник. Лимит дня проверяет экран.
  Future<DiaryPhoto> addDiaryPhoto(String srcPath, String date, String caption) async {
    final file = await _compressInto(srcPath, 'diary', side: 960, quality: 75);
    final thumb = await _makeThumb(file);
    final d = DiaryPhoto(
      id: newId(),
      date: date,
      file: file,
      thumb: thumb,
      caption: caption.trim(),
      addedAt: DateTime.now().millisecondsSinceEpoch,
    );
    me.diary.add(d);
    commit();
    return d;
  }

  void updateDiaryPhoto(DiaryPhoto d, {String? date, String? caption}) {
    if (date != null) d.date = date;
    if (caption != null) d.caption = caption.trim();
    commit();
  }

  void deleteDiaryPhoto(DiaryPhoto d) {
    me.diary.removeWhere((x) => x.id == d.id);
    for (final rel in [d.file, d.thumb]) {
      if (rel.isEmpty) continue;
      final f = File(photoFile(rel));
      if (f.existsSync()) f.deleteSync();
    }
    commit();
  }

  /// Пересоздаёт превью, которых нет на диске (после восстановления копии).
  Future<void> _restoreThumbs() async {
    var changed = false;
    for (final p in profiles) {
      for (final d in p.diary) {
        if (d.thumb.isNotEmpty && File(photoFile(d.thumb)).existsSync()) continue;
        if (!File(photoFile(d.file)).existsSync()) continue;
        try {
          d.thumb = await _makeThumb(d.file);
          changed = true;
        } catch (_) {}
      }
    }
    if (changed) commit();
  }

  // ---------- копия, восстановление, импорт CSV ----------

  Map<String, dynamic> _backupJson() => toJson()
    ..remove('geminiKey')
    ..remove('geminiModel')
    ..remove('geminiModels')
    ..remove('aiProvider')
    ..remove('claudeKey')
    ..remove('claudeModel')
    ..remove('claudeModels');

  /// Все фото, на которые ссылаются данные (превью дневника не входят).
  List<String> _photoRels() => {
        for (final p in profiles) ...[
          if (p.avatar != null) p.avatar!,
          for (final e in p.entries)
            if (e.photo != null) e.photo!,
          for (final d in p.diary) d.file,
        ],
      }.toList();

  /// Все файлы фото, на которые ссылаются данные, вместе с превью дневника.
  Set<String> _allPhotoRefs() => {
        ..._photoRels(),
        for (final p in profiles)
          for (final d in p.diary)
            if (d.thumb.isNotEmpty) d.thumb,
      };

  /// Удаляет файлы фото удалённых записей, если на них больше ничего не ссылается.
  void _dropPhotosIfUnused(Iterable<String?> rels) {
    final refs = _allPhotoRefs();
    for (final rel in rels) {
      if (rel == null || rel.isEmpty || refs.contains(rel) || safeRel(rel) == null) continue;
      try {
        final f = File(photoFile(rel));
        if (f.existsSync()) f.deleteSync();
      } catch (_) {}
    }
  }

  static const _photoDirs = ['photos', 'avatars', 'diary', 'diary_thumbs'];

  /// Фото на телефоне, на которые не ссылается ни одна запись (остались от старых версий).
  /// Файлы моложе суток не трогаем: их может держать открытое окно, где запись ещё не сохранена.
  List<File> unusedPhotos() {
    final refs = _allPhotoRefs();
    final fresh = DateTime.now().subtract(const Duration(days: 1));
    final out = <File>[];
    for (final name in _photoDirs) {
      final dir = Directory('$docsPath/$name');
      if (!dir.existsSync()) continue;
      for (final f in dir.listSync(recursive: true).whereType<File>()) {
        final rel = '$name/${f.path.substring(dir.path.length + 1).replaceAll(r'\', '/')}';
        if (refs.contains(rel)) continue;
        try {
          if (f.lastModifiedSync().isAfter(fresh)) continue;
        } catch (_) {
          continue;
        }
        out.add(f);
      }
    }
    return out;
  }

  /// Удаляет найденные ненужные фото. Возвращает, сколько удалено.
  int deleteUnusedPhotos(List<File> files) {
    final refs = _allPhotoRefs();
    var n = 0;
    for (final f in files) {
      final rel = f.path.substring(docsPath.length + 1).replaceAll(r'\', '/');
      if (refs.contains(rel)) continue; // за это время на него сослались — оставляем
      try {
        f.deleteSync();
        n++;
      } catch (_) {}
    }
    return n;
  }

  /// Сколько байт займут фото в копии.
  int photosBytes() {
    var n = 0;
    for (final rel in _photoRels()) {
      final f = File(photoFile(rel));
      if (f.existsSync()) n += f.lengthSync();
    }
    return n;
  }

  /// Папка копий в общей памяти телефона: «Загрузки/EasyLife». Её видно в «Файлах», она переживает удаление приложения.
  static const backupDirName = 'Download/EasyLife';
  static const _sdRoot = '/storage/emulated/0/';

  /// Можно ли писать в папку (создаёт её при необходимости).
  static Future<bool> canWriteTo(String path) async {
    try {
      final d = Directory(path);
      await d.create(recursive: true);
      final probe = File('${d.path}/.probe');
      await probe.writeAsString('ok', flush: true);
      await probe.delete();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Папка копий для показа человеку: «Загрузки/EasyLife» вместо /storage/emulated/0/Download/EasyLife.
  String get backupFolderLabel {
    var p = backupFolder.isEmpty ? '$_sdRoot$backupDirName' : backupFolder;
    if (p.startsWith(_sdRoot)) p = p.substring(_sdRoot.length);
    if (p.startsWith('Download')) p = 'Загрузки${p.substring('Download'.length)}';
    if (p.startsWith('Documents')) p = 'Документы${p.substring('Documents'.length)}';
    return p;
  }

  /// Своя папка для копий. Возвращает false, если в неё нельзя писать.
  Future<bool> setBackupFolder(String path) async {
    if (!await canWriteTo(path)) return false;
    backupFolder = path;
    commit();
    return true;
  }

  Future<Directory> backupDir({bool auto = false}) async {
    var base = Directory(backupFolder.isEmpty ? '$_sdRoot$backupDirName' : backupFolder);
    if (!await canWriteTo(base.path) && backupFolder.isNotEmpty) {
      base = Directory('$_sdRoot$backupDirName'); // своя папка недоступна — пишем в «Загрузки/EasyLife»
    }
    if (!await canWriteTo(base.path)) {
      // запасной вариант: папка приложения во внешней памяти (удаляется вместе с приложением)
      final ext = await getExternalStorageDirectory();
      base = Directory('${(ext ?? await getApplicationDocumentsDirectory()).path}/backups');
      await base.create(recursive: true);
    }
    if (!auto) return base;
    final d = Directory('${base.path}/auto');
    await d.create(recursive: true);
    return d;
  }

  /// Полная копия с фото в файл [target] — архив собирается в отдельном потоке, интерфейс не подвисает.
  Future<void> _writeZip(String target) async {
    final data = Uint8List.fromList(utf8.encode(encodeData(_backupJson())));
    final files = <List<String>>[
      for (final rel in _photoRels()) [rel, photoFile(rel)],
    ];
    await _zipInIsolate(target, data, files);
  }

  @visibleForTesting
  Future<void> writeZipTo(String target) => _writeZip(target);

  /// Копия в файл без расширения [base]: с фото — .zip, без — .json. Возвращает полный путь.
  Future<String> _writeBackup(String base) async {
    if (backupPhotos) {
      final path = '$base.zip';
      await _writeZip(path);
      return path;
    }
    final path = '$base.json';
    final part = File('$path.part');
    await part.writeAsString(encodeData(_backupJson()), flush: true);
    await part.rename(path);
    return path;
  }

  /// Данных нет совсем — такую «копию» не пишем поверх хороших.
  bool get _looksEmpty => profiles.every((p) => p.entries.isEmpty && p.weights.isEmpty && p.diary.isEmpty);

  /// Копия в память телефона сейчас (ручная, не удаляется автоматически). Возвращает путь к файлу.
  Future<String> backupToPhone() async {
    final dir = await backupDir();
    final n = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    final path = await _writeBackup('${dir.path}/easylife_${dkey(n)}_${two(n.hour)}-${two(n.minute)}');
    lastManualBackup = n;
    remindSnooze = '';
    await save();
    notifyListeners();
    return path;
  }

  /// Автокопия: раз в день и после изменений (не чаще раза в 30 минут). Старые автокопии удаляются, ручные — никогда.
  Future<void> maybeAutoBackup({bool force = false}) async {
    if (!autoBackup || _backupBusy || _file == null) return;
    final now = DateTime.now();
    final today = dkey(now);
    final stale = lastAutoBackup != today;
    final recent = lastAutoBackupAt != null && now.difference(lastAutoBackupAt!).inMinutes < 30;
    if (!force && !stale && (!_changedSinceBackup || recent)) return;
    if (_looksEmpty) return; // пустые данные не должны вытеснить хорошие копии
    _backupBusy = true;
    try {
      final dir = await backupDir(auto: true);
      final written = await _writeBackup('${dir.path}/easylife_auto_$today');
      // если переключили «с фото / без», убираем сегодняшнюю копию другого вида
      for (final ext in const ['.zip', '.json']) {
        final other = File('${dir.path}/easylife_auto_$today$ext');
        if (other.path != written && other.existsSync()) {
          try {
            other.deleteSync();
          } catch (_) {}
        }
      }
      _changedSinceBackup = false;
      lastAutoBackup = today;
      lastAutoBackupAt = now;
      await save();
      // оставляем только последние backupKeep автокопий
      final list = dir
          .listSync()
          .whereType<File>()
          .where((f) {
            final name = f.path.split('/').last;
            return name.startsWith('easylife_auto_') && (name.endsWith('.zip') || name.endsWith('.json'));
          })
          .toList()
        ..sort((a, b) => b.path.compareTo(a.path));
      for (final f in list.skip(backupKeep)) {
        try {
          f.deleteSync();
        } catch (_) {}
      }
      notifyListeners();
    } catch (_) {
      // копия не удалась — попробуем в следующий раз, данные приложения это не трогает
    } finally {
      _backupBusy = false;
    }
  }

  /// Пора напомнить о ручной копии.
  bool get backupDue {
    if (!backupRemind) return false;
    final today = dkey(DateTime.now());
    if (remindSnooze.isNotEmpty && today.compareTo(remindSnooze) < 0) return false;
    final last = lastManualBackup;
    return last == null || DateTime.now().difference(last).inDays >= remindEveryDays;
  }

  void snoozeBackupRemind() {
    remindSnooze = dkey(DateTime.now().add(const Duration(days: 2)));
    commit();
  }

  void setBackupOptions({bool? auto, bool? remind, bool? photos}) {
    if (auto != null) autoBackup = auto;
    if (photos != null) backupPhotos = photos;
    if (remind != null) backupRemind = remind;
    commit();
    if (auto == true || photos != null) maybeAutoBackup(force: true);
  }

  /// Копия того, что сейчас в приложении, перед восстановлением из файла. Сама не удаляется.
  /// null — копировать нечего. Если записать не вышло, бросает ошибку.
  Future<String?> backupBeforeRestore() async {
    if (_looksEmpty) return null;
    final dir = await backupDir();
    final n = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    return _writeBackup('${dir.path}/easylife_before_restore_${dkey(n)}_${two(n.hour)}-${two(n.minute)}-${two(n.second)}');
  }

  /// Копия: без фото — один .json, с фото — .zip (data.json + папки с фото), собирается в отдельном потоке.
  Future<File> exportFile({bool withPhotos = false}) async {
    final tmp = await getTemporaryDirectory();
    final day = dkey(DateTime.now());
    if (!withPhotos) {
      final f = File('${tmp.path}/easylife_backup_$day.json');
      await f.writeAsString(encodeData(_backupJson()));
      return f;
    }
    final path = '${tmp.path}/easylife_backup_${day}_photos.zip';
    await _writeZip(path);
    return File(path);
  }

  /// Восстановление из .json или .zip. Возвращает null при успехе или текст ошибки.
  /// Архив распаковывается в отдельном потоке и по одному файлу, поэтому большая копия не переполняет память.
  Future<String?> restoreFile(String path) async {
    try {
      final text = await _backupText(path, extract: true);
      if (text == null) return _noDataJson;
      final err = await restore(text);
      if (err == null) await _restoreThumbs();
      return err;
    } catch (_) {
      return 'Не удалось прочитать файл';
    }
  }

  /// Проверяет файл копии, ничего не меняя: так копия текущих данных делается, только если файл подходит.
  /// null — подходит, иначе текст ошибки.
  Future<String?> checkBackupFile(String path) async {
    try {
      final text = await _backupText(path, extract: false);
      return text == null ? _noDataJson : _backupProblem(text);
    } catch (_) {
      return 'Не удалось прочитать файл';
    }
  }

  static const _noDataJson = 'В архиве нет data.json — это не копия $appName';

  /// Текст данных из .json или .zip (null — в архиве нет data.json). extract — разложить фото из архива.
  Future<String?> _backupText(String path, {required bool extract}) async {
    final head = await File(path).openRead(0, 2).expand((b) => b).toList();
    final isZip = head.length == 2 && head[0] == 0x50 && head[1] == 0x4B;
    if (!isZip) return File(path).readAsString();
    return _unzipBackup(path, docsPath, extract: extract);
  }

  /// Похож ли текст на копию: null — да, иначе что не так.
  static String? _backupProblem(String text) {
    final Object? j;
    try {
      j = jsonDecode(text);
    } catch (_) {
      return 'Не удалось прочитать файл';
    }
    if (j is! Map || j['profiles'] is! List) return 'Это не файл копии $appName';
    if ((j['profiles'] as List).isEmpty) return 'В копии нет данных';
    return null;
  }

  /// Возвращает null при успехе или текст ошибки.
  Future<String?> restore(String text) async {
    try {
      final problem = _backupProblem(text);
      if (problem != null) return problem;
      final j = jsonDecode(text) as Map<String, dynamic>;
      final now = toJson();
      // настройки ИИ и сведения о копиях относятся к телефону, а не к данным: копия их не откатывает
      final keep = <String, dynamic>{
        for (final k in [
          'geminiModel', 'geminiModels', 'aiProvider', 'claudeModel', 'claudeModels', //
          'backupFolder', 'lastAutoBackup', 'lastAutoBackupAt', 'lastManualBackup', 'remindSnooze',
        ])
          k: now[k],
      };
      final gKey = geminiKey, cKey = claudeKey, inFile = _keysInFile;
      final before = toJson();
      void keepKeys() {
        geminiKey = gKey;
        claudeKey = cKey;
        _keysInFile = inFile;
      }

      // копия не прочиталась — всё остаётся как было, без половинчатого состояния
      if (!_tryApply({...j, ...keep})) {
        _apply(before);
        keepKeys();
        _views = null;
        return 'Не удалось прочитать файл';
      }
      keepKeys(); // ключи ИИ с телефона не затираются копией
      if (profiles.isEmpty) {
        final p = Profile(id: newId(), name: 'Я');
        profiles.add(p);
        activeId = p.id;
      }
      commit();
      return null;
    } catch (_) {
      return 'Не удалось прочитать файл';
    }
  }

  /// Сколько дней питания в периоде (для подтверждения удаления).
  int foodDaysIn(DateTime from, DateTime to) {
    final a = dkey(from), b = dkey(to);
    return me.entries.where((e) => e.date.compareTo(a) >= 0 && e.date.compareTo(b) <= 0).map((e) => e.date).toSet().length;
  }

  /// Удаляет все записи питания активного профиля в периоде (включительно).
  int deleteFoodIn(DateTime from, DateTime to) {
    final a = dkey(from), b = dkey(to);
    final n = foodDaysIn(from, to);
    bool inRange(Entry e) => e.date.compareTo(a) >= 0 && e.date.compareTo(b) <= 0;
    final photos = [for (final e in me.entries) if (inRange(e)) e.photo];
    me.entries.removeWhere(inRange);
    _dropPhotosIfUnused(photos);
    commit();
    return n;
  }

  /// Даты из файла, за которые в активном профиле уже есть записи питания.
  List<String> conflictDates(List<CsvRow> rows) => [for (final r in rows) if (hasFoodOn(r.date)) r.date];

  /// Добавляет строки CSV как «итог за день» в активный профиль.
  /// replace = true — заменить записи за уже занятые даты, false — пропустить такие даты.
  ImportResult importCsv(List<CsvRow> rows, {required bool replace}) {
    var added = 0, replaced = 0, skipped = 0;
    for (final r in rows) {
      final exists = hasFoodOn(r.date);
      if (exists && !replace) {
        skipped++;
        continue;
      }
      if (exists) {
        final photos = [for (final e in me.entries) if (e.date == r.date) e.photo];
        me.entries.removeWhere((e) => e.date == r.date);
        _dropPhotosIfUnused(photos);
        replaced++;
      } else {
        added++;
      }
      me.entries.add(Entry(
        id: newId(),
        date: r.date,
        kind: Entry.total,
        title: 'Итог за день',
        kcal: r.m.kcal,
        p: r.m.p,
        f: r.m.f,
        c: r.m.c,
      ));
      _views = null; // следующие строки видят актуальное состояние
    }
    commit();
    return ImportResult(added, replaced, skipped);
  }
}

/// Отдельная функция верхнего уровня: замыкание не захватывает состояние приложения (его нельзя передать в поток).
Future<void> _zipInIsolate(String t, Uint8List d, List<List<String>> f) => Isolate.run(() => _buildZip(t, d, f));

/// Собирает архив копии (в отдельном потоке). Фото пишутся по одному прямо из файла,
/// в памяти одновременно только данные и кусок текущего фото. Фото не сжимаются повторно — они уже сжаты.
Future<void> _buildZip(String target, Uint8List data, List<List<String>> files) async {
  final partPath = '$target.part';
  final enc = ZipFileEncoder()..create(partPath);
  try {
    enc.addArchiveFile(ArchiveFile('data.json', data.length, data));
    for (final f in files) {
      final file = File(f[1]);
      if (!file.existsSync()) continue;
      await enc.addFile(file, f[0], ZipFileEncoder.STORE);
    }
  } finally {
    await enc.close();
  }
  File(partPath).renameSync(target);
}

/// Распаковка копии (в отдельном потоке). Возвращает текст data.json или null, если его нет.
/// Фото раскладываются, только если data.json похож на копию, и только в свои папки.
Future<String?> _unzipBackup(String zipPath, String docs, {bool extract = true}) => Isolate.run(() async {
      final input = InputFileStream(zipPath);
      try {
        final arch = ZipDecoder().decodeBuffer(input);
        final dataFile = arch.findFile('data.json');
        if (dataFile == null) return null;
        final text = utf8.decode(dataFile.content as List<int>);
        final j = jsonDecode(text);
        if (!extract || j is! Map || j['profiles'] is! List || (j['profiles'] as List).isEmpty) return text; // ошибку назовёт restore
        const allowed = ['photos/', 'avatars/', 'diary/'];
        for (final f in arch.files) {
          if (!f.isFile || f.name == 'data.json') continue;
          final name = safeRel(f.name);
          if (name == null || !allowed.any(name.startsWith)) continue; // только свои папки
          await File('$docs/$name').parent.create(recursive: true);
          final out = OutputFileStream('$docs/$name');
          try {
            f.writeContent(out);
          } finally {
            await out.close();
          }
        }
        return text;
      } finally {
        await input.close();
      }
    });

/// Запись в файл не должна срываться из-за одного испорченного числа: оно станет нулём.
String encodeData(Object? data) =>
    jsonEncode(data, toEncodable: (v) => v is double ? 0 : (v as dynamic).toJson());
