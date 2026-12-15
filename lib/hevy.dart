import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'models.dart';

/// Что удалось вытащить со страницы тренировки Hevy.
class HevyWorkout {
  final String url, title;
  final DateTime? date;
  final String? time; // HH:mm
  final int minutes, sets;
  final double volumeKg;
  final List<String> exercises;
  const HevyWorkout({
    required this.url,
    required this.title,
    this.date,
    this.time,
    required this.minutes,
    required this.sets,
    required this.volumeKg,
    required this.exercises,
  });
}

/// Проверяет ссылку и приводит её к виду `https://hevy.com/workout/<id>`.
String? normalizeHevyUrl(String raw) {
  final m = RegExp(r'hevy(?:app)?\.com/workout/([A-Za-z0-9_-]+)').firstMatch(raw.trim());
  if (m == null) return null;
  return 'https://hevy.com/workout/${m.group(1)}';
}

const _dur = {'продолжительность', 'длительность', 'duration'};
const _vol = {'объем', 'объём', 'volume'};
const _hdr = {
  'подходы', 'sets', 'повторения', 'reps', 'время', 'time', 'вес и повторения', 'weight & reps',
  'weight and reps', 'дистанция', 'distance', 'вес', 'weight',
};
final _mark = RegExp(r'^(\d{1,3}|W|D|F|Р|Д|О)$');
final _dateTime = RegExp(r'(?:\sв\s|\sat\s)(\d{1,2}):(\d{2})', caseSensitive: false);
const _months = ['янв', 'фев', 'мар', 'апр', 'ма', 'июн', 'июл', 'авг', 'сен', 'окт', 'ноя', 'дек'];
const _monthsEn = ['jan', 'feb', 'mar', 'apr', 'may', 'jun', 'jul', 'aug', 'sep', 'oct', 'nov', 'dec'];
const _weekdays = ['понедельник', 'вторник', 'среда', 'четверг', 'пятница', 'суббота', 'воскресенье'];

String _norm(String s) => s.replaceAll(' ', ' ').trim();

int _monthIndex(String word) {
  final w = word.toLowerCase();
  for (var i = 0; i < 12; i++) {
    if (i == 4 ? (w.startsWith('мая') || w.startsWith('май')) : w.startsWith(_months[i])) return i + 1;
    if (w.startsWith(_monthsEn[i])) return i + 1;
  }
  return 0;
}

DateTime? _parseDay(String line, DateTime today) {
  final low = line.toLowerCase();
  if (low.startsWith('сегодня') || low.startsWith('today')) return today;
  if (low.startsWith('вчера') || low.startsWith('yesterday')) return today.subtract(const Duration(days: 1));
  for (var i = 0; i < 7; i++) {
    if (low.startsWith(_weekdays[i])) {
      var back = (today.weekday - (i + 1)) % 7;
      if (back == 0) back = 7;
      return today.subtract(Duration(days: back));
    }
  }
  // «25 нояб. 2026 г. в 15:44», «25 ноября в 15:44»
  var m = RegExp(r'(\d{1,2})\s+([A-Za-zА-Яа-яЁё]+)\.?,?\s*(\d{4})?').firstMatch(line);
  if (m != null) {
    final mon = _monthIndex(m.group(2)!);
    if (mon > 0) return _withYear(int.parse(m.group(1)!), mon, m.group(3), today);
  }
  // «Nov 25, 2026 at 3:44»
  m = RegExp(r'([A-Za-z]+)\s+(\d{1,2}),?\s*(\d{4})?').firstMatch(line);
  if (m != null) {
    final mon = _monthIndex(m.group(1)!);
    if (mon > 0) return _withYear(int.parse(m.group(2)!), mon, m.group(3), today);
  }
  return null;
}

DateTime? _withYear(int day, int month, String? year, DateTime today) {
  var y = year == null ? today.year : int.parse(year);
  var d = DateTime(y, month, day);
  if (year == null && d.isAfter(today)) d = DateTime(y - 1, month, day);
  if (d.day != day) return null;
  return d;
}

/// Разбор видимого текста страницы тренировки (проверено на русской версии сайта).
HevyWorkout? parseHevyText(String url, String pageTitle, String text, {DateTime? now}) {
  final today = dayOnly(now ?? DateTime.now());
  final lines = text.split('\n').map(_norm).where((l) => l.isNotEmpty).toList();
  String? title;
  DateTime? date;
  String? time;
  var minutes = 0, sets = 0;
  var volume = 0.0;
  final exercises = <String>[];

  final di = lines.indexWhere((l) => _dateTime.hasMatch(' $l'));
  if (di >= 0) {
    final m = _dateTime.firstMatch(' ${lines[di]}')!;
    time = '${m.group(1)!.padLeft(2, '0')}:${m.group(2)}';
    date = _parseDay(lines[di], today);
    if (di + 1 < lines.length && !_dur.contains(lines[di + 1].toLowerCase())) title = lines[di + 1];
  }
  if (title == null && pageTitle.contains(' | ')) title = pageTitle.split(' | ').skip(1).join(' | ').trim();

  var expectName = false;
  var hasDuration = false;
  String? pending; // кандидат в название упражнения: подтверждается заголовком «ПОДХОДЫ»
  for (var i = 0; i < lines.length; i++) {
    final l = lines[i];
    final low = l.toLowerCase();
    final next = i + 1 < lines.length ? lines[i + 1] : '';
    if (_dur.contains(low) && next.isNotEmpty) {
      // Без \b: в Dart граница слова не работает после кириллицы.
      final h = RegExp(r'(\d+)\s*(ч|h)(?![A-Za-zА-Яа-яЁё])').firstMatch(next);
      final mm = RegExp(r'(\d+)\s*(мин|min|m)(?![A-Za-zА-Яа-яЁё])').firstMatch(next);
      minutes = (h == null ? 0 : int.parse(h.group(1)!) * 60) + (mm == null ? 0 : int.parse(mm.group(1)!));
      hasDuration = true;
      i++;
      continue;
    }
    if (_vol.contains(low) && next.isNotEmpty) {
      final v = RegExp(r'^([\d\s.,]+)\s*(кг|kg|lbs?|фунт)', caseSensitive: false).firstMatch(next);
      if (v != null) {
        volume = double.tryParse(v.group(1)!.replaceAll(' ', '').replaceAll(',', '.')) ?? 0;
        final unit = v.group(2)!.toLowerCase();
        if (unit.startsWith('lb') || unit.startsWith('фунт')) volume *= 0.4536;
      }
      i++;
      expectName = true;
      continue;
    }
    if (_mark.hasMatch(l) && RegExp(r'^\d').hasMatch(next)) {
      sets++;
      i++;
      expectName = true;
      continue;
    }
    if (_hdr.contains(low)) {
      if (pending != null) {
        exercises.add(pending);
        pending = null;
      }
      continue;
    }
    if (low.startsWith('лучш') || low.startsWith('best') || low.startsWith('pr ')) continue;
    if (expectName) {
      pending = l;
      expectName = false;
    }
  }
  if (!hasDuration && sets == 0) return null;
  return HevyWorkout(
    url: url,
    title: (title == null || title.isEmpty) ? 'Тренировка' : title,
    date: date,
    time: time,
    minutes: minutes,
    sets: sets,
    volumeKg: volume,
    exercises: exercises,
  );
}

/// Открывает ссылку в невидимом браузере внутри приложения и разбирает страницу.
/// Виджет надо положить в дерево (он размером 2×2 пикселя и почти прозрачный).
class HevyLoader extends StatefulWidget {
  final String url;
  final void Function(HevyWorkout w) onDone;
  final void Function(String error) onError;
  const HevyLoader({super.key, required this.url, required this.onDone, required this.onError});

  @override
  State<HevyLoader> createState() => _HevyLoaderState();
}

class _HevyLoaderState extends State<HevyLoader> {
  late final WebViewController _c;
  Timer? _poll;
  bool _finished = false;
  int _tries = 0;

  @override
  void initState() {
    super.initState();
    _c = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(NavigationDelegate(
        onWebResourceError: (e) {
          if (e.isForMainFrame ?? true) _fail('Не удалось открыть ссылку. Проверь интернет.');
        },
      ))
      ..loadRequest(Uri.parse(widget.url), headers: const {'Accept-Language': 'ru-RU,ru;q=0.9'});
    _poll = Timer.periodic(const Duration(milliseconds: 800), (_) => _check());
  }

  Future<void> _check() async {
    if (_finished) return;
    _tries++;
    if (_tries > 30) {
      _fail('Страница тренировки не загрузилась за 25 секунд. Проверь ссылку и интернет.');
      return;
    }
    try {
      final raw = await _c.runJavaScriptReturningResult(
          "JSON.stringify({t: document.title || '', x: document.body ? document.body.innerText : ''})");
      dynamic v = raw;
      // На Android результат приходит строкой в кавычках, иногда дважды закодированной.
      for (var k = 0; k < 2 && v is String; k++) {
        try {
          v = jsonDecode(v);
        } catch (_) {
          break;
        }
      }
      if (v is! Map) return;
      final text = '${v['x'] ?? ''}';
      final title = '${v['t'] ?? ''}';
      final low = text.toLowerCase();
      if (low.contains('404') && low.contains('not found')) {
        _fail('Тренировка по ссылке не найдена. Возможно, она скрыта или удалена.');
        return;
      }
      final w = parseHevyText(widget.url, title, text);
      if (w == null) return; // страница ещё грузится
      _finished = true;
      _poll?.cancel();
      widget.onDone(w);
    } catch (_) {
      // страница ещё не готова — попробуем на следующем тике
    }
  }

  void _fail(String msg) {
    if (_finished) return;
    _finished = true;
    _poll?.cancel();
    widget.onError(msg);
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Opacity(opacity: 0.01, child: SizedBox(width: 2, height: 2, child: WebViewWidget(controller: _c))),
    );
  }
}
