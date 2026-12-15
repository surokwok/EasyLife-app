import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

/// Работа с ИИ: Gemini или Claude. Ключи хранятся только на телефоне (в настройках приложения).
const _base = 'https://generativelanguage.googleapis.com/v1beta';
const _claudeBase = 'https://api.anthropic.com/v1';
const claudeDefaultModel = 'claude-haiku-5-5';

class AiConfig {
  final String provider; // 'gemini' | 'claude'
  final String key, model;
  final List<String> models; // для Gemini: запасные модели при перегрузке
  final void Function(String model)? onModelSwitch;
  const AiConfig({required this.provider, required this.key, required this.model, this.models = const [], this.onModelSwitch});
}

class AiException implements Exception {
  final String message;
  AiException(this.message);
  @override
  String toString() => message;
}

String _errorText(int code, String body) {
  var detail = '';
  try {
    detail = '${(jsonDecode(body) as Map)['error']?['message'] ?? ''}';
  } catch (_) {}
  final low = detail.toLowerCase();
  if (code == 400 && (low.contains('api key') || low.contains('api_key'))) return 'Ключ Gemini не подходит. Проверь его в настройках.';
  if (code == 401 || code == 403) {
    if (low.contains('location') || low.contains('region')) return 'Gemini недоступен из этой страны без VPN.';
    return 'Нет доступа по этому ключу. Проверь ключ в настройках.';
  }
  if (code == 404) return 'Модель не найдена. Выбери другую модель в настройках.';
  if (code == 429) return 'Превышен лимит запросов Gemini. Подожди минуту и попробуй снова.';
  if (code >= 500) return 'Сервер Gemini временно не отвечает ($code)${detail.isEmpty ? '' : ': $detail'}.';
  return 'Ошибка Gemini ($code)${detail.isEmpty ? '' : ': $detail'}';
}

/// Модели, которые умеют generateContent (без генерации картинок, аудио и т. п.).
Future<List<String>> listModels(String key) async {
  final r = await http
      .get(Uri.parse('$_base/models?pageSize=200'), headers: {'x-goog-api-key': key})
      .timeout(const Duration(seconds: 15));
  if (r.statusCode != 200) throw AiException(_errorText(r.statusCode, r.body));
  final data = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
  final out = <String>[];
  for (final m in (data['models'] as List? ?? [])) {
    final map = Map<String, dynamic>.from(m as Map);
    final methods = (map['supportedGenerationMethods'] as List? ?? []).map((e) => '$e').toList();
    final name = '${map['name'] ?? ''}'.replaceFirst('models/', '');
    if (!methods.contains('generateContent') || !name.startsWith('gemini')) continue;
    if (RegExp(r'image|audio|tts|live|embedding|robotics|computer-use|veo|imagen|learnlm').hasMatch(name)) continue;
    out.add(name);
  }
  return out;
}

double _version(String name) {
  final m = RegExp(r'gemini-(\d+(?:\.\d+)?)').firstMatch(name);
  return m == null ? 0 : double.tryParse(m.group(1)!) ?? 0;
}

/// Оценка модели Gemini: самая новая стабильная Flash (не Lite), потом Flash-Lite, потом любая.
int _geminiScore(String n) {
  var s = (_version(n) * 100).round();
  if (n.contains('flash')) s += 10000;
  if (n.contains('lite')) s -= 3000;
  if (n.contains('preview') || n.contains('exp')) s -= 500;
  if (RegExp(r'-\d{3}$|-\d{2}-\d{4}$').hasMatch(n)) s -= 50; // предпочитаем «живой» алиас без даты
  if (n.contains('pro')) s -= 1000;
  return s;
}

/// Модель Gemini по умолчанию.
String pickDefaultModel(List<String> models) {
  if (models.isEmpty) return 'gemini-2.5-flash';
  final sorted = [...models]..sort((a, b) => _geminiScore(b).compareTo(_geminiScore(a)));
  return sorted.first;
}

class _HttpFail implements Exception {
  final int code;
  final String text;
  _HttpFail(this.code, this.text);
}

/// Запрос к выбранному ИИ. parts — части в формате Gemini (text / inline_data), для Claude переводятся.
Future<Map<String, dynamic>> _generate({
  required AiConfig cfg,
  required String system,
  required List<Map<String, dynamic>> parts,
  double temperature = 0.2,
}) async {
  if (cfg.provider == 'claude') return _claude(cfg.key, cfg.model, system, parts);

  // Gemini: повтор при перегрузке и переход на запасную модель.
  final queue = <String>[cfg.model];
  final rest = [...cfg.models]..remove(cfg.model);
  rest.sort((a, b) => _geminiScore(b).compareTo(_geminiScore(a)));
  queue.addAll(rest.where((m) => !m.contains('pro')).take(2));
  AiException? last;
  for (final m in queue) {
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final res = await _gemini(cfg.key, m, system, parts, temperature);
        if (m != cfg.model) cfg.onModelSwitch?.call(m);
        return res;
      } on _HttpFail catch (e) {
        last = AiException(e.text);
        final transient = e.code >= 500 || e.code == 429;
        if (!transient && e.code != 404) throw last; // ключ, доступ и т. п. — повторять бессмысленно
        if (e.code == 404) break; // модель недоступна — сразу следующая
        await Future<void>.delayed(Duration(milliseconds: attempt == 0 ? 1200 : 0));
      }
    }
  }
  throw last ?? AiException('Gemini не ответил. Попробуй позже.');
}

Future<Map<String, dynamic>> _claude(String key, String model, String system, List<Map<String, dynamic>> parts) async {
  final content = <Map<String, dynamic>>[];
  // Claude лучше работает, когда картинка идёт перед текстом.
  for (final p in parts.where((p) => p.containsKey('inline_data'))) {
    final d = Map<String, dynamic>.from(p['inline_data'] as Map);
    content.add({
      'type': 'image',
      'source': {'type': 'base64', 'media_type': d['mime_type'], 'data': d['data']},
    });
  }
  for (final p in parts.where((p) => p.containsKey('text'))) {
    content.add({'type': 'text', 'text': p['text']});
  }
  final body = jsonEncode({
    'model': model,
    'max_tokens': 4096,
    'system': system,
    'messages': [
      {'role': 'user', 'content': content}
    ],
  });
  http.Response r;
  for (var attempt = 0;; attempt++) {
    r = await http
        .post(Uri.parse('$_claudeBase/messages'), headers: _claudeHeaders(key), body: body)
        .timeout(const Duration(seconds: 150), onTimeout: () => throw AiException('Claude слишком долго отвечает. Попробуй ещё раз.'));
    final busy = r.statusCode == 529 || r.statusCode == 503 || r.statusCode == 429;
    if (!busy || attempt >= 1) break;
    await Future<void>.delayed(const Duration(milliseconds: 1500));
  }
  if (r.statusCode != 200) throw AiException(_claudeError(r.statusCode, utf8.decode(r.bodyBytes)));
  final data = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
  final text = (data['content'] as List? ?? [])
      .map((b) => Map<String, dynamic>.from(b as Map))
      .where((b) => b['type'] == 'text')
      .map((b) => '${b['text']}')
      .join();
  if (text.trim().isEmpty) throw AiException('Claude не дал ответа. Попробуй ещё раз.');
  return _extractJson(text);
}

Map<String, String> _claudeHeaders(String key) => {
      'x-api-key': key,
      'anthropic-version': '2023-06-01',
      'content-type': 'application/json',
    };

String _claudeError(int code, String body) {
  var detail = '';
  try {
    detail = '${(jsonDecode(body) as Map)['error']?['message'] ?? ''}';
  } catch (_) {}
  final low = detail.toLowerCase();
  if (code == 401) return 'Ключ Claude не подходит. Проверь его в настройках.';
  if (code == 400 && low.contains('credit')) return 'На счёте Claude закончились деньги. Пополни баланс на platform.claude.com.';
  if (code == 403) return 'Нет доступа по этому ключу Claude.';
  if (code == 404) return 'Модель Claude не найдена. Выбери другую модель в настройках.';
  if (code == 429) return 'Превышен лимит запросов Claude. Подожди минуту.';
  if (code == 529 || code >= 500) return 'Claude сейчас перегружен. Попробуй через минуту.';
  return 'Ошибка Claude ($code)${detail.isEmpty ? '' : ': $detail'}';
}

/// Проверяет ключ Claude и возвращает доступные модели.
Future<List<String>> listClaudeModels(String key) async {
  final r = await http
      .get(Uri.parse('$_claudeBase/models?limit=100'), headers: _claudeHeaders(key))
      .timeout(const Duration(seconds: 15));
  if (r.statusCode != 200) throw AiException(_claudeError(r.statusCode, utf8.decode(r.bodyBytes)));
  final data = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
  return (data['data'] as List? ?? []).map((m) => '${(m as Map)['id'] ?? ''}').where((id) => id.startsWith('claude')).toList();
}

/// Самая дешёвая модель Claude: Haiku 5.5, иначе любая Haiku, иначе первая.
String pickClaudeModel(List<String> models) {
  if (models.isEmpty || models.contains(claudeDefaultModel)) return claudeDefaultModel;
  final haiku = models.where((m) => m.contains('haiku')).toList()..sort();
  return haiku.isNotEmpty ? haiku.last : models.first;
}

Future<Map<String, dynamic>> _gemini(String key, String model, String system, List<Map<String, dynamic>> parts, double temperature) async {
  final body = jsonEncode({
    'system_instruction': {
      'parts': [
        {'text': system}
      ]
    },
    'contents': [
      {'role': 'user', 'parts': parts}
    ],
    'generationConfig': {
      'temperature': temperature,
      'responseMimeType': 'application/json',
    },
  });
  final r = await http
      .post(
        Uri.parse('$_base/models/$model:generateContent'),
        headers: {'x-goog-api-key': key, 'Content-Type': 'application/json'},
        body: body,
      )
      .timeout(const Duration(seconds: 150), onTimeout: () => throw AiException('Gemini слишком долго думает. Попробуй ещё раз или выбери модель Flash-Lite в настройках.'));
  if (r.statusCode != 200) throw _HttpFail(r.statusCode, _errorText(r.statusCode, utf8.decode(r.bodyBytes)));
  final data = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
  final cands = data['candidates'] as List? ?? [];
  if (cands.isEmpty) {
    final reason = data['promptFeedback']?['blockReason'];
    throw AiException(reason == null ? 'Gemini не дал ответа. Попробуй ещё раз.' : 'Gemini отказался отвечать ($reason).');
  }
  final content = Map<String, dynamic>.from((cands.first as Map)['content'] as Map? ?? {});
  final text = (content['parts'] as List? ?? [])
      .map((p) => Map<String, dynamic>.from(p as Map))
      .where((p) => p['thought'] != true && p['text'] != null)
      .map((p) => '${p['text']}')
      .join();
  return _extractJson(text);
}

Map<String, dynamic> _extractJson(String text) {
  var t = text.trim();
  t = t.replaceAll(RegExp(r'^```(?:json)?', multiLine: false), '').replaceAll(RegExp(r'```$'), '').trim();
  try {
    final whole = jsonDecode(t);
    if (whole is Map) return Map<String, dynamic>.from(whole);
    if (whole is List && whole.isNotEmpty) {
      if (whole.first is Map && (whole.first as Map).containsKey('items')) return Map<String, dynamic>.from(whole.first as Map);
      return {'items': whole};
    }
  } catch (_) {}
  final a = t.indexOf('{'), b = t.lastIndexOf('}');
  if (a < 0 || b <= a) throw AiException('Не удалось разобрать ответ ИИ. Попробуй ещё раз.');
  try {
    return Map<String, dynamic>.from(jsonDecode(t.substring(a, b + 1)) as Map);
  } catch (_) {
    throw AiException('Не удалось разобрать ответ ИИ. Попробуй ещё раз.');
  }
}

double _d(dynamic v) {
  if (v is num) return v.toDouble();
  return double.tryParse('$v'.replaceAll(',', '.').replaceAll(RegExp(r'[^0-9.\-]'), '')) ?? 0;
}

// ---------------------------------------------------------------------------
// Распознавание блюда
// ---------------------------------------------------------------------------

class AiItem {
  final String name;
  final double grams, kcal, p, f, c;
  final bool fromUser; // вес взят из подписи пользователя
  final String? saved; // название из «моих продуктов», если это он
  const AiItem(this.name, this.grams, this.kcal, this.p, this.f, this.c, this.fromUser, [this.saved]);
}

class AiMeal {
  final String title, comment;
  final List<AiItem> items;
  const AiMeal(this.title, this.items, this.comment);
  double get grams => items.fold(0, (s, x) => s + x.grams);
  double get kcal => items.fold(0, (s, x) => s + x.kcal);
  double get p => items.fold(0, (s, x) => s + x.p);
  double get f => items.fold(0, (s, x) => s + x.f);
  double get c => items.fold(0, (s, x) => s + x.c);
}

const _mealSystem = '''
Ты нутрициолог. По фото блюда, фото этикеток с упаковок и подписи пользователя оцени состав и КБЖУ.
Правила для этикеток (если они есть):
А. Этикетка — фото упаковки с таблицей пищевой ценности (обычно на 100 г). Каждая этикетка — отдельный продукт, если пользователь не сказал иначе.
Б. Для продукта с этикеткой бери КБЖУ строго с этикетки и пересчитывай на съеденный вес.
В. Сопоставь этикетки с тем, что видно на фото блюда (например, вафли и пирожное рядом с чаем). Если продукта с этикетки на фото не видно, всё равно учти его.
Г. Если вес не указан в подписи — оцени сам: по фото (сколько штук, какой размер), по весу упаковки или одной штуки с этикетки. Одна упаковка-порция — бери вес упаковки.
Д. Напитки и блюда без этикетки оценивай как обычно (например, чай без сахара почти 0 ккал).
Общие правила:
1. Подпись главнее фото. Если в подписи указан вес продукта («150 г риса»), используй ровно этот вес, ничего не меняй.
2. Продукты, которые видны на фото, но не указаны в подписи, найди сам и оцени их вес по размеру порции, посуде и количеству.
3. Если в подписи есть продукт, которого не видно на фото, всё равно учти его с указанным весом.
4. Если нет ни фото, ни этикеток, считай только по подписи.
5. Вес — готового продукта в тарелке. Масло и соусы учитывай, если они видны или упомянуты.
6. Калории должны сходиться с БЖУ: примерно 4 ккал на грамм белка и углеводов, 9 на грамм жиров.
7. Название блюда короткое, по-русски, 1–4 слова.
8. Если дан список «Мои продукты» и продукт из подписи или с фото — один из них (например, «протеин» и «скуп протеина»), верни в поле "saved" точное название из списка. Если вес не указан, бери порцию из списка. Для остальных продуктов "saved" не пиши.
Ответ строго JSON без пояснений:
{"title": "Рис с курицей", "items": [{"name": "Рис отварной", "grams": 150, "kcal": 195, "protein": 4, "fat": 0.5, "carbs": 43, "from_user": true, "saved": "рис"}], "comment": "Коротко, что оценено на глаз (до 100 символов) или пустая строка"}
''';

Future<AiMeal> recognizeMeal({
  required AiConfig cfg,
  String? photoPath,
  List<String> labelPaths = const [],
  String caption = '',
  String title = '',
  Map<String, double> saved = const {}, // мои продукты: название → порция, г
}) async {
  final parts = <Map<String, dynamic>>[];
  // Сначала все картинки по порядку, потом текст с описанием, какая картинка что значит.
  Future<void> addImage(String path) async {
    parts.add({
      'inline_data': {'mime_type': 'image/jpeg', 'data': base64Encode(await File(path).readAsBytes())}
    });
  }

  if (photoPath != null) await addImage(photoPath);
  for (final l in labelPaths) {
    await addImage(l);
  }
  final hint = StringBuffer();
  final n = labelPaths.length;
  if (photoPath != null && n > 0) {
    hint.writeln('Изображение 1 — фото блюда. Изображения 2–${n + 1} — этикетки упаковок ($n шт.).');
  } else if (photoPath != null) {
    hint.writeln('Изображение — фото блюда. Этикеток нет.');
  } else if (n > 0) {
    hint.writeln('Фото блюда нет. Изображения 1–$n — этикетки упаковок ($n шт.).');
  } else {
    hint.writeln('Фото нет.');
  }
  if (title.trim().isNotEmpty) hint.writeln('Название от пользователя: ${title.trim()}');
  hint.writeln(caption.trim().isEmpty ? 'Подписи нет: оцени всё по изображениям.' : 'Подпись пользователя: ${caption.trim()}');
  if (saved.isNotEmpty) {
    hint.writeln('Мои продукты: ${saved.entries.take(80).map((e) => '${e.key} (порция ${e.value.round()} г)').join('; ')}');
  }
  parts.add({'text': hint.toString()});
  final j = await _generate(cfg: cfg, system: _mealSystem, parts: parts);
  dynamic rawItems = j['items'] ?? j['products'] ?? j['ingredients'];
  if (rawItems is Map) rawItems = rawItems.values.toList();
  final items = <AiItem>[];
  for (final raw in (rawItems is List ? rawItems : const [])) {
    if (raw is! Map) continue;
    final m = Map<String, dynamic>.from(raw);
    final name = '${m['name'] ?? m['product'] ?? ''}'.trim();
    if (name.isEmpty) continue;
    items.add(AiItem(
      name,
      _d(m['grams'] ?? m['weight']),
      _d(m['kcal'] ?? m['calories']),
      _d(m['protein'] ?? m['proteins']),
      _d(m['fat'] ?? m['fats']),
      _d(m['carbs'] ?? m['carbohydrates']),
      m['from_user'] == true || m['from_user'] == 'true',
      '${m['saved'] ?? ''}'.trim().isEmpty ? null : '${m['saved']}'.trim(),
    ));
  }
  // Модель вернула только итог без списка продуктов.
  if (items.isEmpty && (j['kcal'] ?? j['calories']) != null) {
    items.add(AiItem('${j['title'] ?? 'Блюдо'}', _d(j['grams'] ?? j['weight']), _d(j['kcal'] ?? j['calories']),
        _d(j['protein']), _d(j['fat']), _d(j['carbs']), false));
  }
  if (items.isEmpty) throw AiException('Не удалось распознать еду. Добавь подпись с продуктами или другое фото.');
  final t = '${j['title'] ?? ''}'.trim();
  return AiMeal(t.isEmpty ? items.first.name : t, items, '${j['comment'] ?? ''}'.trim());
}

// ---------------------------------------------------------------------------
// Разбивка продукта на состав блюда
// ---------------------------------------------------------------------------

const _splitSystem = '''
Ты нутрициолог. Пользователь записал готовое блюдо одним продуктом. Разбей его на составные продукты с весами и КБЖУ.
Правила:
1. Сумма веса продуктов равна весу блюда.
2. Сумма ккал, белков, жиров и углеводов должна сходиться с данными блюда, отклонение не больше 5 %.
3. Опирайся на название: перечисленные в нём продукты (например, «кимбап, курица и хлеб») — отдельные строки.
4. Калории должны сходиться с БЖУ: примерно 4 ккал на грамм белка и углеводов, 9 на грамм жиров.
5. Если продукт есть в списке «Мои продукты», верни в поле "saved" точное название из списка. Для остальных "saved" не пиши.
6. Названия продуктов короткие, по-русски.
Ответ строго JSON без пояснений:
{"items": [{"name": "Хлеб тостовый", "grams": 60, "kcal": 160, "protein": 5, "fat": 2, "carbs": 30, "saved": "хлеб"}]}
''';

/// Разбивает продукт-блюдо на продукты. Вес и КБЖУ — на всю порцию.
Future<List<AiItem>> splitDish({
  required AiConfig cfg,
  required String name,
  required double grams,
  required double kcal,
  required double p,
  required double f,
  required double c,
  Map<String, double> saved = const {}, // мои продукты: название → порция, г
}) async {
  final hint = StringBuffer()
    ..writeln('Блюдо: $name')
    ..writeln('Вес: ${grams.round()} г. Ккал: ${kcal.round()}. Белки: ${p.toStringAsFixed(1)} г. '
        'Жиры: ${f.toStringAsFixed(1)} г. Углеводы: ${c.toStringAsFixed(1)} г.');
  if (saved.isNotEmpty) {
    hint.writeln('Мои продукты: ${saved.entries.take(80).map((e) => '${e.key} (порция ${e.value.round()} г)').join('; ')}');
  }
  final j = await _generate(cfg: cfg, system: _splitSystem, parts: [
    {'text': hint.toString()}
  ]);
  dynamic rawItems = j['items'] ?? j['products'] ?? j['ingredients'];
  if (rawItems is Map) rawItems = rawItems.values.toList();
  final items = <AiItem>[];
  for (final raw in (rawItems is List ? rawItems : const [])) {
    if (raw is! Map) continue;
    final m = Map<String, dynamic>.from(raw);
    final n = '${m['name'] ?? m['product'] ?? ''}'.trim();
    if (n.isEmpty) continue;
    items.add(AiItem(
      n,
      _d(m['grams'] ?? m['weight']),
      _d(m['kcal'] ?? m['calories']),
      _d(m['protein'] ?? m['proteins']),
      _d(m['fat'] ?? m['fats']),
      _d(m['carbs'] ?? m['carbohydrates']),
      false,
      '${m['saved'] ?? ''}'.trim().isEmpty ? null : '${m['saved']}'.trim(),
    ));
  }
  if (items.isEmpty) throw AiException('ИИ не смог разбить блюдо. Попробуй ещё раз или собери вручную.');
  return items;
}

const _sleepSystem = '''
Ты тренер по восстановлению. Тебе дают цифры за последние 7 дней: сон (отбой, подъём, длительность, дневной сон), питание (ккал и белок против цели), тренировки, шаги, вес в начале и в конце недели, цель по сну.
Разбери неделю: регулярность отбоя, недосып, связь сна с тренировками и едой, а также питание — в какие дни и насколько недобираешь белок или калории, есть ли закономерность.
Ответь одной строкой итога и не больше трёх советов. Каждый совет не длиннее двух предложений, конкретный: с временем или цифрой.
Без диагнозов и лекарств. По-русски, всего до 600 знаков.
Верни JSON: {"summary": "строка итога", "tips": ["совет", "совет"]}
''';

/// Разбор недели сна. facts — только цифры за 7 дней.
Future<Map<String, dynamic>> sleepReview({required AiConfig cfg, required String facts}) async {
  final j = await _generate(
    cfg: cfg,
    system: _sleepSystem,
    parts: [
      {'text': facts}
    ],
    temperature: 0.5,
  );
  final summary = '${j['summary'] ?? ''}'.trim();
  final tips = ((j['tips'] as List?) ?? const []).map((e) => '$e'.trim()).where((e) => e.isNotEmpty).take(3).toList();
  if (summary.isEmpty && tips.isEmpty) throw AiException('ИИ не прислал разбор. Попробуй ещё раз.');
  return {'summary': summary, 'tips': tips};
}


const _ideaSystem = '''
Ты спортивный нутрициолог. Предложи ОДНО блюдо, которое пользователь может съесть сейчас.
Учитывай: остаток калорий и БЖУ на сегодня, время и сколько часов до сна, что он любит и обычно ест, стоп-лист (эти блюда и продукты не предлагай).
Правила:
- Блюдо в его вкусе, но не повтор того, что он уже ест: новая вариация из похожих продуктов. Реалистичное: продукты из обычного магазина, готовится до 20 минут.
- Калории не больше остатка. Если до сна меньше 3 часов — не больше 500 ккал, нежирное, с упором на белок.
- Закрывай самый большой недобор (обычно белок).
- Граммовка каждого продукта, КБЖУ сходятся (4/9/4 ккал на грамм).
- Название по-русски, 1–4 слова. "why" — одна короткая фраза, почему это блюдо сейчас (до 120 символов).
Ответ строго JSON: {"title": "...", "items": [{"name": "...", "grams": 150, "kcal": 165, "protein": 31, "fat": 3.6, "carbs": 0}], "why": "..."}
''';

/// Идея нового блюда от ИИ. Возвращает блюдо как AiMeal (comment — «почему»).
Future<AiMeal> dishIdea({required AiConfig cfg, required String facts}) async {
  final j = await _generate(cfg: cfg, system: _ideaSystem, parts: [
    {'text': facts}
  ], temperature: 0.9);
  final items = <AiItem>[];
  for (final raw in ((j['items'] as List?) ?? const [])) {
    if (raw is! Map) continue;
    final m = Map<String, dynamic>.from(raw);
    final name = '${m['name'] ?? ''}'.trim();
    if (name.isEmpty) continue;
    items.add(AiItem(name, _d(m['grams']), _d(m['kcal']), _d(m['protein']), _d(m['fat']), _d(m['carbs']), false));
  }
  if (items.isEmpty) throw AiException('ИИ не прислал блюдо. Попробуй ещё раз.');
  final t = '${j['title'] ?? ''}'.trim();
  return AiMeal(t.isEmpty ? items.first.name : t, items, '${j['why'] ?? ''}'.trim());
}

/// Голос в текст для поля «Подпись». Звук понимает только Gemini.
Future<String> transcribeSpeech({required AiConfig cfg, required String audioPath}) async {
  if (cfg.provider != 'gemini') throw AiException('Голос распознаёт только Gemini.');
  final res = await _generate(
    cfg: cfg,
    system: 'Ты распознаёшь русскую речь. Запиши дословно, что сказано, с пунктуацией. '
        'Числа пиши цифрами, граммы как «г». Ничего не добавляй от себя. '
        'Если речи нет, верни пустую строку. Ответ строго JSON: {"text": "..."}',
    parts: [
      {
        'inline_data': {'mime_type': 'audio/wav', 'data': base64Encode(await File(audioPath).readAsBytes())}
      },
      {'text': 'Расшифруй запись.'},
    ],
    temperature: 0,
  );
  return '${res['text'] ?? ''}'.trim();
}
