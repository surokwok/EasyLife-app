import 'dart:math';

/// Название приложения — меняется только здесь.
const String appName = 'EasyLife';

const int maxProfiles = 3;

/// Идентификатор фиксированной длины: порядок строк = порядок создания.
String newId() => '${DateTime.now().microsecondsSinceEpoch}${1000 + Random().nextInt(9000)}';

String dkey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

DateTime parseKey(String s) {
  final p = s.split('-');
  return DateTime(int.parse(p[0]), int.parse(p[1]), int.parse(p[2]));
}

DateTime dayOnly(DateTime d) => DateTime(d.year, d.month, d.day);

// ---------------------------------------------------------------------------
// Осторожное чтение данных: битая запись пропускается, а не роняет весь файл.
// ---------------------------------------------------------------------------

/// Сколько записей пропущено при последнем разборе (обнуляет тот, кто читает файл).
int parseSkipped = 0;

final _dayKeyRe = RegExp(r'^\d{4}-\d{2}-\d{2}$');

/// Дата записи «гггг-мм-дд». Неверная дата — запись битая.
String dayKeyOf(Object? v) {
  final s = '$v';
  if (!_dayKeyRe.hasMatch(s)) throw FormatException('дата', s);
  return s;
}

/// Текст или null: число и прочее в текстовом поле не роняют разбор.
String? strOrNull(Object? v) => v is String ? v : null;

/// Путь к фото внутри папки приложения. Выход наружу («..», абсолютный путь) — null.
String? safeRel(Object? v) {
  if (v is! String || v.isEmpty) return null;
  final s = v.replaceAll(r'\', '/');
  if (s.startsWith('/') || s.contains(':') || s.split('/').contains('..')) return null;
  return s;
}

/// Список записей: не-словари и записи, которые не читаются, пропускаются и считаются.
List<T> listOf<T>(Object? raw, T Function(Map<String, dynamic>) f) {
  if (raw is! List) return [];
  final out = <T>[];
  for (final e in raw) {
    try {
      out.add(f(Map<String, dynamic>.from(e as Map)));
    } catch (_) {
      parseSkipped++;
    }
  }
  return out;
}

/// Список строк; не список — пусто.
List<String> strList(Object? raw) => raw is List ? [for (final e in raw) '$e'] : [];

double numD(dynamic v) {
  final d = v is num ? v.toDouble() : (double.tryParse('$v') ?? 0);
  return d.isFinite ? d : 0;
}

class Macros {
  final double kcal, p, f, c;
  const Macros(this.kcal, this.p, this.f, this.c);
  static const zero = Macros(0, 0, 0, 0);
  Macros operator +(Macros o) => Macros(kcal + o.kcal, p + o.p, f + o.f, c + o.c);
  Macros operator -(Macros o) => Macros(kcal - o.kcal, p - o.p, f - o.f, c - o.c);
  Macros operator *(double k) => Macros(kcal * k, p * k, f * k, c * k);
  Macros atLeastZero() => Macros(max(0, kcal), max(0, p), max(0, f), max(0, c));
  bool get isEmpty => kcal <= 0 && p <= 0 && f <= 0 && c <= 0;
}

/// Запись питания. kind 'meal' — приём пищи; 'total' — итог за весь день (один на дату).
class Entry {
  static const meal = 'meal';
  static const total = 'total';

  final String id, date, kind, title, note;
  final String? time; // HH:mm, необязательно
  final double kcal, p, f, c;
  final double? grams;
  final String? photo; // относительный путь внутри папки приложения
  final double? pos; // место среди приёмов без времени (перестановка пальцем)

  const Entry({
    required this.id,
    required this.date,
    this.kind = meal,
    required this.title,
    this.note = '',
    this.time,
    required this.kcal,
    required this.p,
    required this.f,
    required this.c,
    this.grams,
    this.photo,
    this.pos,
  });

  bool get isTotal => kind == total;

  /// Та же запись на новом месте в списке дня.
  Entry withPos(double? v) => Entry(
      id: id, date: date, kind: kind, title: title, note: note, time: time,
      kcal: kcal, p: p, f: f, c: c, grams: grams, photo: photo, pos: v);
  Macros get macros => Macros(kcal, p, f, c);

  Map<String, dynamic> toJson() => {
        'id': id,
        'date': date,
        'kind': kind,
        'title': title,
        'note': note,
        'time': time,
        'kcal': kcal,
        'p': p,
        'f': f,
        'c': c,
        'grams': grams,
        'photo': photo,
        if (pos != null) 'pos': pos,
      };

  factory Entry.fromJson(Map<String, dynamic> j) {
    final oldTotal = j['meal'] == 'Итог дня';
    return Entry(
      id: '${j['id']}',
      date: dayKeyOf(j['date']),
      kind: j['kind'] == total || oldTotal ? total : meal,
      title: '${j['title'] ?? ''}',
      note: '${j['note'] ?? ''}',
      time: strOrNull(j['time']),
      kcal: numD(j['kcal']),
      p: numD(j['p']),
      f: numD(j['f']),
      c: numD(j['c']),
      grams: j['grams'] == null ? null : numD(j['grams']),
      photo: safeRel(j['photo']),
      pos: j['pos'] == null ? null : numD(j['pos']),
    );
  }
}

/// Продукт: КБЖУ хранятся на 100 г, показываются на порцию [portion].
class Product {
  final String name;
  final double kcal, p, f, c;
  final double? portion; // обычная порция, г (null — старая запись)
  const Product({required this.name, required this.kcal, required this.p, required this.f, required this.c, this.portion});

  Macros get per100 => Macros(kcal, p, f, c);
  Macros at(double grams) => per100 * (grams / 100);

  Map<String, dynamic> toJson() => {'name': name, 'kcal': kcal, 'p': p, 'f': f, 'c': c, if (portion != null) 'portion': portion};
  factory Product.fromJson(Map<String, dynamic> j) => Product(
        name: '${j['name']}',
        kcal: numD(j['kcal']),
        p: numD(j['p']),
        f: numD(j['f']),
        c: numD(j['c']),
        portion: j['portion'] == null ? null : numD(j['portion']),
      );
}

/// Продукт внутри блюда: вес и КБЖУ на 100 г.
class DishItem {
  final String name;
  final double grams;
  final Macros per100;
  const DishItem(this.name, this.grams, this.per100);
  Macros get macros => per100 * (grams / 100);
  DishItem withGrams(double g) => DishItem(name, g, per100);

  Map<String, dynamic> toJson() =>
      {'name': name, 'grams': grams, 'kcal': per100.kcal, 'p': per100.p, 'f': per100.f, 'c': per100.c};
  factory DishItem.fromJson(Map<String, dynamic> j) =>
      DishItem('${j['name']}', numD(j['grams']), Macros(numD(j['kcal']), numD(j['p']), numD(j['f']), numD(j['c'])));
}

/// «Моё блюдо»: набор продуктов с весами.
class Dish {
  final String id, name;
  final List<DishItem> items;
  const Dish({required this.id, required this.name, required this.items});
  double get grams => items.fold(0.0, (s, x) => s + x.grams);
  Macros get macros => items.fold(Macros.zero, (s, x) => s + x.macros);

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'items': items.map((e) => e.toJson()).toList()};
  factory Dish.fromJson(Map<String, dynamic> j) => Dish(
        id: '${j['id']}',
        name: '${j['name']}',
        items: listOf(j['items'], DishItem.fromJson),
      );
}

/// Цель на день, действует с даты [from] до следующей цели.
/// auto = true — рассчитана автоматически по плану веса.
class Goal {
  final String from;
  final Macros macros;
  final bool auto;
  const Goal(this.from, this.macros, {this.auto = false});

  Map<String, dynamic> toJson() =>
      {'from': from, 'kcal': macros.kcal, 'p': macros.p, 'f': macros.f, 'c': macros.c, 'auto': auto};
  factory Goal.fromJson(Map<String, dynamic> j) => Goal(
        dayKeyOf(j['from']),
        Macros(numD(j['kcal']), numD(j['p']), numD(j['f']), numD(j['c'])),
        auto: j['auto'] == true,
      );
}

/// Тип цели питания.
class GoalType {
  static const gain = 'gain'; // набор мышц
  static const deficit = 'deficit'; // похудение
  static const dry = 'dry'; // сушка: минус жир, мышцы сохраняются
  static const maintain = 'maintain'; // поддержание
  static const recomp = 'recomp'; // рекомпозиция: вес почти тот же
  static const manual = 'manual'; // свои калории и БЖУ
  static const all = [gain, deficit, dry, maintain, recomp, manual];

  /// Тип по плану веса: цель выше веса — набор, ниже — дефицит, почти равна — поддержание.
  static String forPlan(WeightPlan plan, double currentKg) {
    final d = plan.targetKg - currentKg;
    if (d > 0.3) return gain;
    if (d < -0.3) return deficit;
    return maintain;
  }
}

/// Прошлая цель для истории.
class GoalRecord {
  final String type, start, end; // GoalType, даты yyyy-MM-dd
  final double? startKg, targetKg, endKg;
  final String? targetDate;
  const GoalRecord({
    required this.type,
    required this.start,
    required this.end,
    this.startKg,
    this.targetKg,
    this.endKg,
    this.targetDate,
  });

  Map<String, dynamic> toJson() => {
        'type': type,
        'start': start,
        'end': end,
        if (startKg != null) 'startKg': startKg,
        if (targetKg != null) 'targetKg': targetKg,
        if (endKg != null) 'endKg': endKg,
        if (targetDate != null) 'targetDate': targetDate,
      };

  factory GoalRecord.fromJson(Map<String, dynamic> j) => GoalRecord(
        type: '${j['type'] ?? ''}',
        start: '${j['start'] ?? ''}',
        end: '${j['end'] ?? ''}',
        startKg: j['startKg'] == null ? null : numD(j['startKg']),
        targetKg: j['targetKg'] == null ? null : numD(j['targetKg']),
        endKg: j['endKg'] == null ? null : numD(j['endKg']),
        targetDate: strOrNull(j['targetDate']),
      );
}

/// Стаж силовых тренировок: от него зависит потолок набора.
class TrainingLevel {
  static const beginner = 'beginner'; // до 1 года
  static const experienced = 'experienced'; // 1–5 лет
  static const pro = 'pro'; // больше 5 лет
  static const all = [beginner, experienced, pro];
}

class WeightPoint {
  final String date;
  final double kg;
  const WeightPoint(this.date, this.kg);
  Map<String, dynamic> toJson() => {'date': date, 'kg': kg};
  factory WeightPoint.fromJson(Map<String, dynamic> j) => WeightPoint(dayKeyOf(j['date']), numD(j['kg']));
}

class WeightPlan {
  final String startDate, targetDate;
  final double startKg, targetKg;
  const WeightPlan({required this.startDate, required this.startKg, required this.targetDate, required this.targetKg});
  Map<String, dynamic> toJson() =>
      {'startDate': startDate, 'startKg': startKg, 'targetDate': targetDate, 'targetKg': targetKg};
  factory WeightPlan.fromJson(Map<String, dynamic> j) => WeightPlan(
        startDate: dayKeyOf(j['startDate']),
        startKg: numD(j['startKg']),
        targetDate: dayKeyOf(j['targetDate']),
        targetKg: numD(j['targetKg']),
      );
}

/// Активность: силовая тренировка, кардио или шаги за день.
class Activity {
  static const workout = 'workout';
  static const cardio = 'cardio';
  static const steps = 'steps';

  final String id, date, type, title;
  final String? time, url;
  final int minutes, sets, stepCount;
  final double volumeKg;
  final double kcal;
  final bool kcalManual;
  final int? intensity; // кардио: 0 лёгкая, 1 средняя, 2 высокая; null — старая запись
  final List<String> exercises;

  const Activity({
    required this.id,
    required this.date,
    required this.type,
    this.title = '',
    this.time,
    this.url,
    this.minutes = 0,
    this.sets = 0,
    this.stepCount = 0,
    this.volumeKg = 0,
    this.kcal = 0,
    this.kcalManual = false,
    this.intensity,
    this.exercises = const [],
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'date': date,
        'type': type,
        'title': title,
        'time': time,
        'url': url,
        'minutes': minutes,
        'sets': sets,
        'steps': stepCount,
        'volume': volumeKg,
        'kcal': kcal,
        'kcalManual': kcalManual,
        if (intensity != null) 'intensity': intensity,
        'exercises': exercises,
      };

  factory Activity.fromJson(Map<String, dynamic> j) => Activity(
        id: '${j['id']}',
        date: dayKeyOf(j['date']),
        type: '${j['type']}',
        title: '${j['title'] ?? ''}',
        time: strOrNull(j['time']),
        url: strOrNull(j['url']),
        minutes: numD(j['minutes']).round(),
        sets: numD(j['sets']).round(),
        stepCount: numD(j['steps']).round(),
        volumeKg: numD(j['volume']),
        kcal: numD(j['kcal']),
        kcalManual: j['kcalManual'] == true,
        intensity: j['intensity'] == null ? null : numD(j['intensity']).round(),
        exercises: strList(j['exercises']),
      );
}

/// Совет ИИ по питанию.
class Tip {
  final String date, period, text;
  const Tip(this.date, this.period, this.text);
  Map<String, dynamic> toJson() => {'date': date, 'period': period, 'text': text};
  factory Tip.fromJson(Map<String, dynamic> j) => Tip('${j['date']}', '${j['period']}', '${j['text']}');
}

/// Фото фотодневника: сжатое фото, превью, дата и подпись.
class DiaryPhoto {
  final String id;
  String date; // yyyy-MM-dd
  final String file; // относительный путь, webp ~1280 px
  String thumb; // превью ~300 px; в копию не входит, создаётся заново
  String caption;
  final int addedAt; // мс, для порядка внутри дня
  bool hidden; // скрыто: в ленте и на профиле — квадратиками

  DiaryPhoto({required this.id, required this.date, required this.file, required this.thumb, this.caption = '', required this.addedAt, this.hidden = false});

  Map<String, dynamic> toJson() =>
      {'id': id, 'date': date, 'file': file, 'thumb': thumb, 'caption': caption, 'addedAt': addedAt, if (hidden) 'hidden': true};
  factory DiaryPhoto.fromJson(Map<String, dynamic> j) => DiaryPhoto(
        id: '${j['id']}',
        date: dayKeyOf(j['date']),
        file: safeRel(j['file']) ?? (throw const FormatException('путь к фото')),
        thumb: safeRel(j['thumb']) ?? '',
        caption: '${j['caption'] ?? ''}',
        addedAt: j['addedAt'] is num ? (j['addedAt'] as num).toInt() : 0,
        hidden: j['hidden'] == true,
      );
}

class Profile {
  final String id;
  String name;
  String? avatar; // относительный путь внутри папки приложения
  double avatarScale, avatarDx, avatarDy; // положение фото в круге (сдвиг в долях размера)
  String? birthDate; // yyyy-MM-dd
  double? heightCm;
  String sex; // 'm' | 'f'
  List<Entry> entries;
  List<Product> products;
  List<Dish> dishes; // мои блюда
  List<Goal> goals;
  List<WeightPoint> weights;
  List<Activity> activities;
  List<Tip> tips;
  List<DiaryPhoto> diary;
  List<SleepSession> sleep; // ночной и дневной сон
  Set<String> closedDays; // закрыты вручную
  Set<String> openDays; // вручную исключены из статистики
  Set<String> openUntilNext; // открыты последним днём: закроются с началом следующего
  WeightPlan? plan;
  bool autoGoal; // пересчитывать цель по плану веса раз в неделю
  String goalType; // GoalType; пусто — цель не задана
  String trainingLevel; // TrainingLevel
  double? proteinPerKg; // свой белок, г на кг; null — рекомендуемый для цели
  double? fatShare; // свои жиры, доля калорий; null — рекомендуемая для цели
  String goalStart; // с какого дня действует текущая цель
  double kcalCorrection; // принятые поправки автоподстройки, ккал в день
  String adjustCheckedAt; // когда последний раз принято или отложено предложение автоподстройки
  String recompRemindedAt; // последнее напоминание рекомпозиции
  String goalEndHandled; // дата цели, для которой уже показано окно «Срок цели закончился»
  List<GoalRecord> goalHistory; // прошлые цели
  int stepGoal, activeKcalGoal, activeMinGoal;

  Profile({
    required this.id,
    required this.name,
    this.avatar,
    this.avatarScale = 1,
    this.avatarDx = 0,
    this.avatarDy = 0,
    this.birthDate,
    this.heightCm,
    this.sex = 'm',
    List<Entry>? entries,
    List<Product>? products,
    List<Dish>? dishes,
    List<Goal>? goals,
    List<WeightPoint>? weights,
    List<Activity>? activities,
    List<Tip>? tips,
    List<DiaryPhoto>? diary,
    List<SleepSession>? sleep,
    Set<String>? closedDays,
    Set<String>? openDays,
    Set<String>? openUntilNext,
    this.plan,
    this.autoGoal = false,
    this.goalType = '',
    this.trainingLevel = TrainingLevel.beginner,
    this.proteinPerKg,
    this.fatShare,
    this.goalStart = '',
    this.kcalCorrection = 0,
    this.adjustCheckedAt = '',
    this.recompRemindedAt = '',
    this.goalEndHandled = '',
    List<GoalRecord>? goalHistory,
    this.stepGoal = 10000,
    this.activeKcalGoal = 500,
    this.activeMinGoal = 60,
  })  : entries = entries ?? [],
        products = products ?? [],
        dishes = dishes ?? [],
        goals = goals ?? [],
        weights = weights ?? [],
        activities = activities ?? [],
        tips = tips ?? [],
        diary = diary ?? [],
        sleep = sleep ?? [],
        closedDays = closedDays ?? {},
        openDays = openDays ?? {},
        openUntilNext = openUntilNext ?? {},
        goalHistory = goalHistory ?? [];

  int? get age {
    if (birthDate == null) return null;
    final b = parseKey(birthDate!);
    final n = DateTime.now();
    var a = n.year - b.year;
    if (n.month < b.month || (n.month == b.month && n.day < b.day)) a--;
    return a;
  }

  WeightPoint? get latestWeight => weights.isEmpty ? null : weights.last;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'avatar': avatar,
        'avatarScale': avatarScale,
        'avatarDx': avatarDx,
        'avatarDy': avatarDy,
        'birthDate': birthDate,
        'heightCm': heightCm,
        'sex': sex,
        'entries': entries.map((e) => e.toJson()).toList(),
        'products': products.map((e) => e.toJson()).toList(),
        'dishes': dishes.map((e) => e.toJson()).toList(),
        'goals': goals.map((e) => e.toJson()).toList(),
        'weights': weights.map((e) => e.toJson()).toList(),
        'activities': activities.map((e) => e.toJson()).toList(),
        'tips': tips.map((e) => e.toJson()).toList(),
        'diary': diary.map((e) => e.toJson()).toList(),
        'sleep': sleep.map((e) => e.toJson()).toList(),
        'closedDays': closedDays.toList(),
        'openDays': openDays.toList(),
        'openUntilNext': openUntilNext.toList(),
        'plan': plan?.toJson(),
        'autoGoal': autoGoal,
        'goalType': goalType,
        'trainingLevel': trainingLevel,
        'proteinPerKg': proteinPerKg,
        'fatShare': fatShare,
        'goalStart': goalStart,
        'kcalCorrection': kcalCorrection,
        'adjustCheckedAt': adjustCheckedAt,
        'recompRemindedAt': recompRemindedAt,
        'goalEndHandled': goalEndHandled,
        'goalHistory': goalHistory.map((e) => e.toJson()).toList(),
        'stepGoal': stepGoal,
        'activeKcalGoal': activeKcalGoal,
        'activeMinGoal': activeMinGoal,
      };

  factory Profile.fromJson(Map<String, dynamic> j) {
    List<T> list<T>(String k, T Function(Map<String, dynamic>) f) => listOf(j[k], f);
    WeightPlan? plan;
    if (j['plan'] is Map) {
      try {
        plan = WeightPlan.fromJson(Map<String, dynamic>.from(j['plan'] as Map));
      } catch (_) {
        parseSkipped++;
      }
    }
    final birth = '${j['birthDate']}';
    final p = Profile(
      id: '${j['id']}',
      name: '${j['name'] ?? 'Профиль'}',
      avatar: safeRel(j['avatar']),
      avatarScale: j['avatarScale'] == null ? 1 : numD(j['avatarScale']),
      avatarDx: numD(j['avatarDx']),
      avatarDy: numD(j['avatarDy']),
      birthDate: _dayKeyRe.hasMatch(birth) ? birth : null,
      heightCm: j['heightCm'] == null ? null : numD(j['heightCm']),
      sex: '${j['sex'] ?? 'm'}',
      entries: list('entries', Entry.fromJson),
      products: list('products', Product.fromJson),
      dishes: list('dishes', Dish.fromJson),
      goals: list('goals', Goal.fromJson),
      weights: list('weights', WeightPoint.fromJson),
      activities: list('activities', Activity.fromJson),
      tips: list('tips', Tip.fromJson),
      diary: list('diary', DiaryPhoto.fromJson),
      sleep: list('sleep', SleepSession.fromJson),
      closedDays: strList(j['closedDays']).toSet(),
      openDays: strList(j['openDays']).toSet(),
      openUntilNext: strList(j['openUntilNext']).toSet(),
      plan: plan,
      autoGoal: j['autoGoal'] == true,
      goalType: GoalType.all.contains(j['goalType']) ? '${j['goalType']}' : '',
      trainingLevel: TrainingLevel.all.contains(j['trainingLevel']) ? '${j['trainingLevel']}' : TrainingLevel.beginner,
      proteinPerKg: j['proteinPerKg'] == null ? null : numD(j['proteinPerKg']),
      fatShare: j['fatShare'] == null ? null : numD(j['fatShare']),
      goalStart: '${j['goalStart'] ?? ''}',
      kcalCorrection: numD(j['kcalCorrection']),
      adjustCheckedAt: '${j['adjustCheckedAt'] ?? ''}',
      recompRemindedAt: '${j['recompRemindedAt'] ?? ''}',
      goalEndHandled: '${j['goalEndHandled'] ?? ''}',
      goalHistory: list('goalHistory', GoalRecord.fromJson),
      stepGoal: j['stepGoal'] == null ? 10000 : numD(j['stepGoal']).round(),
      activeKcalGoal: j['activeKcalGoal'] == null ? 500 : numD(j['activeKcalGoal']).round(),
      activeMinGoal: j['activeMinGoal'] == null ? 60 : numD(j['activeMinGoal']).round(),
    );
    // Перенос со старой версии: типа цели ещё не было — выводим его из плана веса.
    if (!j.containsKey('goalType')) p.goalType = p.guessGoalType();
    if (!j.containsKey('goalStart')) p.goalStart = p.plan?.startDate ?? '';
    return p;
  }

  /// Тип цели для данных старой версии: по плану веса, а без плана — свои значения, если они есть.
  String guessGoalType() {
    final pl = plan;
    if (pl != null) return GoalType.forPlan(pl, latestWeight?.kg ?? pl.startKg);
    return goals.isNotEmpty ? GoalType.manual : '';
  }
}

/// Отрезок сна. Ночь относится к дню, когда проснулся; дневной сон — к дню, когда был.
class SleepSession {
  final String id;
  final DateTime start, end;
  final bool nap;
  final String source; // manual | hc
  const SleepSession({required this.id, required this.start, required this.end, this.nap = false, this.source = 'manual'});

  Duration get length => end.difference(start);
  double get hours => length.inMinutes / 60;
  String get date => dkey(nap ? start : end);

  Map<String, dynamic> toJson() => {
        'id': id,
        'start': start.toIso8601String(),
        'end': end.toIso8601String(),
        'nap': nap,
        'source': source,
      };

  factory SleepSession.fromJson(Map<String, dynamic> j) => SleepSession(
        id: '${j['id']}',
        start: DateTime.parse('${j['start']}'),
        end: DateTime.parse('${j['end']}'),
        nap: j['nap'] == true,
        source: '${j['source'] ?? 'manual'}',
      );
}
