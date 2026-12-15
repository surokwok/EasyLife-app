import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import 'package:flutter/services.dart';
import 'package:health/health.dart';

import 'ai.dart';
import 'app_icon.dart';
import 'mascot/gecko_view.dart';
import 'models.dart';
import 'screens/menu.dart';
import 'state.dart';
import 'steps_sync.dart';
import 'ui.dart';

/// Цвет сна.
const sleepColor = Color(0xFFB07CFF);

String hm(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
String hmMin(int m) {
  final v = ((m % 1440) + 1440) % 1440;
  return '${(v ~/ 60).toString().padLeft(2, '0')}:${(v % 60).toString().padLeft(2, '0')}';
}

/// «7 ч 20 мин»
String sleepDur(double hours) {
  final m = (hours * 60).round();
  if (m < 60) return '$m мин';
  return m % 60 == 0 ? '${m ~/ 60} ч' : '${m ~/ 60} ч ${m % 60} мин';
}

int _clock(DateTime d) => d.hour * 60 + d.minute;

/// Время отбоя в минутах от 18:00 — чтобы 23:30 и 00:30 стояли рядом.
int _bedRel(DateTime d) => (_clock(d) - 18 * 60 + 1440) % 1440;

/// Начало и конец ночи в минутах от 18:00. Отбой между 12:00 и 18:00 — раньше нуля.
(int, int) nightSpan(DateTime start, DateTime end) {
  var from = _bedRel(start);
  if (from >= 18 * 60) from -= 1440;
  return (from, from + end.difference(start).inMinutes);
}

/// Шкала «Ночей за неделю»: обычно 21:00–08:00, шире (по целым часам), если ночь не помещается.
(int, int) weekAxis(Iterable<(int, int)> nights) {
  var lo = 3 * 60, hi = 14 * 60;
  for (final (from, to) in nights) {
    lo = math.min(lo, (from / 60).floor() * 60);
    hi = math.max(hi, (to / 60).ceil() * 60);
  }
  return (lo, hi);
}

/// Подписи шкалы: 21, 00, 04, 08 и края, если шкала растянута. Близкие к краю убираются.
List<int> weekTicks(int lo, int hi) => [
      if (lo < 3 * 60) lo,
      for (final t in [3 * 60, 6 * 60, 10 * 60, 14 * 60])
        if ((t == lo || t - lo >= 90) && (t == hi || hi - t >= 90)) t,
      if (hi > 14 * 60) hi,
    ];

int _median(List<int> v) {
  final s = [...v]..sort();
  return s[s.length ~/ 2];
}

int _round5(int m) => (m / 5).round() * 5;

// ---------------------------------------------------------------------------
// Расчёты
// ---------------------------------------------------------------------------

class SleepCalc {
  /// 7 дней, от старого к сегодняшнему.
  static List<String> weekDays([DateTime? to]) {
    final t = dayOnly(to ?? DateTime.now());
    return [for (var i = 6; i >= 0; i--) dkey(t.subtract(Duration(days: i)))];
  }

  static List<SleepSession> nights(List<String> days) => [
        for (final d in days)
          if (app.nightOn(d) != null) app.nightOn(d)!
      ];

  static double? avg(List<SleepSession> n) => n.isEmpty ? null : n.fold(0.0, (t, x) => t + x.hours) / n.length;

  static double debt(List<SleepSession> n) => n.fold(0.0, (t, x) => t + math.max(0.0, app.sleepGoal - x.hours));

  /// Обычное время отбоя и подъёма (минуты от полуночи) по последним ночам.
  static ({int bed, int wake}) usual() {
    final from = dkey(DateTime.now().subtract(const Duration(days: 21)));
    final list = app.me.sleep.where((x) => !x.nap && x.date.compareTo(from) >= 0).toList()
      ..sort((a, b) => b.end.compareTo(a.end));
    final last = list.take(7).toList();
    if (last.isEmpty) return (bed: 23 * 60, wake: 7 * 60);
    final bed = (_median([for (final x in last) _bedRel(x.start)]) + 18 * 60) % 1440;
    final wake = _median([for (final x in last) _clock(x.end)]);
    return (bed: _round5(bed) % 1440, wake: _round5(wake) % 1440);
  }

  static String reg(List<SleepSession> n) {
    if (n.length < 3) return 'Нужно хотя бы 3 ночи за неделю, чтобы оценить режим.';
    final rels = [for (final x in n) _bedRel(x.start)];
    final lo = rels.reduce(math.min), hi = rels.reduce(math.max);
    final spread = _round5(((hi - lo) / 2).round());
    final mid = _round5(_median(rels) + 18 * 60);
    if (spread <= 20) return 'Отбой ровный: ±$spread мин вокруг ${hmMin(mid)}. Так держать.';
    return 'Отбой гуляет на ±$spread мин (${hmMin(lo + 18 * 60)}–${hmMin(hi + 18 * 60)}). Ложись в ${hmMin(mid)} ±20 мин.';
  }

  static String debtText(List<SleepSession> n) {
    if (n.isEmpty) return 'Отметь ночи — посчитаю недосып за неделю.';
    final d = debt(n);
    if (d < 0.25) return 'Недосыпа нет: все ночи не короче цели ${fmtGoal()}.';
    final per = (d * 60 / 7).round();
    return 'За неделю не хватило ${sleepDur(d)} до цели. Вернуть можно понемногу: ложись на $per мин раньше в ближайшие 7 дней.';
  }

  static String cycles() {
    final w = usual().wake;
    return 'Встать в ${hmMin(w)} → лечь в ${hmMin(w - 15 - 540)} (6 циклов) или ${hmMin(w - 15 - 450)} (5 циклов). '
        'Цикл сна ≈ 90 мин, ещё 15 мин — на засыпание.';
  }

  static String train() {
    final n = app.nightOn(dkey(DateTime.now()));
    if (n == null) return 'Отметь сегодняшнюю ночь — подскажу, как тренироваться.';
    final h = n.hours;
    if (h < 6) return 'Сегодня сон ${sleepDur(h)} — тренировку лучше облегчить: меньше подходов, без рекордов.';
    if (h < app.sleepGoal - 0.5) return 'Сон ${sleepDur(h)} — тренируйся как обычно, но рабочие веса не повышай.';
    return 'Сон ${sleepDur(h)} — можно тренироваться в полную силу.';
  }

  static String food() {
    final short = <double>[], normal = <double>[];
    final today = dayOnly(DateTime.now());
    for (var i = 0; i < 30; i++) {
      final d = dkey(today.subtract(Duration(days: i)));
      final n = app.nightOn(d);
      final kcal = app.dayView(d).total.kcal;
      if (n == null || kcal <= 0) continue;
      (n.hours < 6 ? short : normal).add(kcal);
    }
    if (short.length < 2 || normal.length < 2) {
      return 'Пока мало данных: нужно хотя бы по 2 коротких (до 6 ч) и обычных ночи с записанной едой.';
    }
    double a(List<double> v) => v.reduce((x, y) => x + y) / v.length;
    final diff = (a(short) - a(normal)).round();
    if (diff.abs() < 80) return 'После коротких ночей ты ешь примерно столько же, сколько обычно.';
    return 'После ночей короче 6 ч ты ешь в среднем на ${diff.abs()} ккал ${diff > 0 ? 'больше' : 'меньше'}.';
  }

  static String nap() {
    final naps = app.sleepOn(dkey(DateTime.now())).where((x) => x.nap).toList();
    final long = naps.any((x) => x.length.inMinutes > 30);
    final late = naps.any((x) => x.start.hour >= 16);
    final b = StringBuffer('Лучший дневной сон — 20 мин до 15:00.');
    if (long) b.write(' Сегодня больше 30 мин: можешь проснуться разбитым, а вечером дольше засыпать.');
    if (late) b.write(' Сон после 16:00 сдвигает отбой — сегодня ложись, когда почувствуешь сонливость.');
    if (!long && !late) b.write(' Дольше 30 мин — уйдёшь в глубокий сон и проснёшься разбитым.');
    return b.toString();
  }

  static String fmtGoal() => sleepDur(app.sleepGoal);

  /// Неделя (понедельник) — ключ кэша разбора.
  static String weekKey() {
    final t = dayOnly(DateTime.now());
    return dkey(t.subtract(Duration(days: t.weekday - 1)));
  }

  /// Цифры за 7 дней для ИИ.
  static String facts() {
    final days = weekDays();
    final b = StringBuffer('Цель сна: ${fmtGoal()}.\n');
    for (final d in days) {
      final s = app.sleepOn(d);
      final v = app.dayView(d).total;
      final g = app.goalOn(d);
      final acts = app.activitiesOn(d).where((a) => a.type != Activity.steps).toList();
      b.write('$d: ');
      final night = app.nightOn(d);
      b.write(night == null ? 'ночь не записана' : 'ночь ${hm(night.start)}–${hm(night.end)} (${sleepDur(night.hours)})');
      for (final x in s.where((x) => x.nap)) {
        b.write(', дневной сон ${hm(x.start)}–${hm(x.end)}');
      }
      if (v.kcal > 0) b.write('; ккал ${v.kcal.round()} из ${g.kcal.round()}, белок ${v.p.round()} из ${g.p.round()} г');
      if (acts.isNotEmpty) {
        b.write('; тренировки: ${acts.map((a) => '${a.title.isEmpty ? a.type : a.title}${a.minutes > 0 ? ' ${a.minutes} мин' : ''}').join(', ')}');
      }
      final st = app.stepsOn(d);
      if (st > 0) b.write('; шаги $st');
      b.writeln();
    }
    final w = app.me.weights.where((x) => x.date.compareTo(days.first) >= 0).toList()..sort((a, c) => a.date.compareTo(c.date));
    if (w.isNotEmpty) b.writeln('Вес: ${w.first.kg} кг → ${w.last.kg} кг.');
    return b.toString();
  }
}

// ---------------------------------------------------------------------------
// Health Connect
// ---------------------------------------------------------------------------

/// Сон из Health Connect. Разрешение отдельное от шагов, чтобы не ломать их синхронизацию.
class SleepSync {
  static final Health _h = Health();
  static bool _configured = false;
  static bool _running = false;
  static const _types = [HealthDataType.SLEEP_SESSION];
  static const _access = [HealthDataAccess.READ];

  static Future<void> _cfg() async {
    if (_configured) return;
    await _h.configure();
    _configured = true;
  }

  static Future<bool> hasAccess() async {
    try {
      await _cfg();
      return await _h.hasPermissions(_types, permissions: _access) ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> requestAccess() async {
    await _cfg();
    final problem = await StepsSync.availability();
    if (problem != null) throw Exception(problem);
    return AppIcon.external(() => _h.requestAuthorization(_types, permissions: _access));
  }

  /// Забирает сон за [days] дней. Возвращает число новых или изменённых записей.
  static Future<int> sync({int days = 14}) async {
    if (_running || !app.sleepImport) return 0;
    _running = true;
    try {
      await _cfg();
      if (!await hasAccess()) return 0;
      final now = DateTime.now();
      final pts = await _h.getHealthDataFromTypes(
        types: _types,
        startTime: dayOnly(now).subtract(Duration(days: days)),
        endTime: now,
      );
      final out = <SleepSession>[];
      for (final p in pts) {
        final start = p.dateFrom.toLocal(), end = p.dateTo.toLocal();
        final len = end.difference(start).inMinutes;
        if (len < 10 || len > 16 * 60) continue;
        // днём и коротко — дневной сон
        final nap = len < 180 && start.hour >= 10 && start.hour < 19;
        out.add(SleepSession(id: 'hc-${p.uuid}', start: start, end: end, nap: nap, source: 'hc'));
      }
      return app.applyHealthSleep(out);
    } catch (_) {
      return 0;
    } finally {
      _running = false;
    }
  }
}

// ---------------------------------------------------------------------------
// Карточка «Сон» на вкладке «Активность»
// ---------------------------------------------------------------------------

class SleepRingCard extends StatelessWidget {
  final String date;
  const SleepRingCard({super.key, required this.date});

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final n = app.nightOn(date);
    final m = n == null ? 0 : n.length.inMinutes;
    final big = n == null ? '—' : '${m ~/ 60}ч${m % 60 == 0 ? '' : ' ${m % 60}м'}';
    return SizedBox(
      height: 124,
      child: Panel(
        onTap: () => Navigator.of(context).push(// свой ScaffoldMessenger: сообщения страницы сна уходят вместе с ней
            MaterialPageRoute<void>(builder: (_) => const ScaffoldMessenger(child: SleepScreen()))),
        padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  oneLine('Сон', const TextStyle(fontSize: 16, fontWeight: FontWeight.w500), align: Alignment.centerLeft),
                  const SizedBox(height: 4),
                  oneLine(big, const TextStyle(fontSize: 28, fontWeight: FontWeight.w700), align: Alignment.centerLeft),
                  oneLine('цель ${sleepDur(app.sleepGoal)}', TextStyle(color: look.muted), align: Alignment.centerLeft),
                ],
              ),
            ),
            const SizedBox(width: 6),
            Ring(
              value: app.sleepGoal == 0 ? 0 : (n?.hours ?? 0) / app.sleepGoal,
              color: sleepColor,
              size: 50,
              stroke: 6,
              child: const Icon(Icons.bedtime_outlined, size: 20, color: sleepColor),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Страница «Сон и восстановление»
// ---------------------------------------------------------------------------

class SleepScreen extends StatefulWidget {
  const SleepScreen({super.key});
  @override
  State<SleepScreen> createState() => _SleepScreenState();
}

class _SleepScreenState extends State<SleepScreen> {
  bool aiBusy = false;
  String? aiError;

  @override
  void initState() {
    super.initState();
    SleepSync.sync();
  }

  Future<void> _askAi() async {
    if (!app.aiReady) {
      snack(context, 'Сначала вставь ключ ИИ: Профиль → Настройки → ИИ.');
      return;
    }
    if (app.offline) {
      snack(context, 'Включён офлайн-режим: разбор недоступен.');
      return;
    }
    setState(() {
      aiBusy = true;
      aiError = null;
    });
    try {
      final r = await sleepReview(cfg: app.aiConfig, facts: SleepCalc.facts());
      app.setSleepReview({...r, 'week': SleepCalc.weekKey(), 'date': dkey(DateTime.now())});
    } on AiException catch (e) {
      if (mounted) setState(() => aiError = e.message);
    } catch (e) {
      if (mounted) setState(() => aiError = 'Ошибка: $e');
    } finally {
      if (mounted) setState(() => aiBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        final look = Look.of(context);
        final days = SleepCalc.weekDays();
        final nights = SleepCalc.nights(days);
        final today = app.nightOn(days.last);
        final avg = SleepCalc.avg(nights);
        final debt = SleepCalc.debt(nights);
        return Scaffold(
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
              children: [
                Row(
                  children: [
                    IconButton(onPressed: () => Navigator.maybePop(context), icon: const Icon(Icons.arrow_back, size: 26)),
                    const SizedBox(width: 4),
                    const Expanded(
                      child: Text('Сон и восстановление', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w600)),
                    ),
                  ],
                ),
                // спящий геккон: поза своя на каждую ночь
                SleepGecko(date: days.last),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(child: _tile('Эта ночь', today == null ? '—' : sleepDur(today.hours), look)),
                    const SizedBox(width: 10),
                    Expanded(child: _tile('Среднее', avg == null ? '—' : sleepDur(avg), look)),
                    const SizedBox(width: 10),
                    Expanded(child: _tile('Недосып', nights.isEmpty ? '—' : sleepDur(debt), look, warn: debt >= 1)),
                  ],
                ),
                const SizedBox(height: 12),
                _weekCard(context, days, look),
                const SizedBox(height: 12),
                _dayCard(context, days.last, look),
                for (final id in app.sleepOrder)
                  if (app.sleepCardOn(id)) ...[const SizedBox(height: 12), _insight(context, id, nights, look)],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _tile(String label, String value, Look look, {bool warn = false}) => Panel(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            oneLine(label, TextStyle(color: look.muted, fontSize: 13), align: Alignment.centerLeft),
            const SizedBox(height: 4),
            oneLine(value, TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: warn ? MC.over : null),
                align: Alignment.centerLeft),
          ],
        ),
      );

  // ----- ночи за неделю -----

  Widget _weekCard(BuildContext context, List<String> days, Look look) {
    const wd = ['Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Вс'];
    final spans = {
      for (final d in days)
        if (app.nightOn(d) case final n?) d: nightSpan(n.start, n.end),
    };
    final (lo, hi) = weekAxis(spans.values);
    double pos(int t) => (t - lo) / (hi - lo);
    return Panel(
      padding: const EdgeInsets.fromLTRB(16, 10, 10, 14),
      child: Column(
        children: [
          Row(
            children: [
              const Expanded(child: Text('Ночи за неделю', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600))),
              TextButton.icon(
                onPressed: () => showSleepSheet(context, date: days.last),
                icon: const Icon(Icons.add, size: 20),
                label: const Text('Ночь'),
                style: TextButton.styleFrom(foregroundColor: sleepColor),
              ),
            ],
          ),
          const SizedBox(height: 4),
          for (final d in days)
            () {
              final n = app.nightOn(d);
              final dt = DateTime.parse(d);
              final good = n != null && n.hours >= 7;
              return InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => showSleepSheet(context, date: d, session: n),
                child: SizedBox(
                  height: 34,
                  child: Row(
                    children: [
                      SizedBox(
                        width: 50,
                        child: Text('${wd[dt.weekday - 1]} ${dt.day}',
                            style: TextStyle(color: d == days.last ? null : look.muted, fontWeight: d == days.last ? FontWeight.w600 : null)),
                      ),
                      Expanded(
                        child: LayoutBuilder(builder: (_, c) {
                          final w = c.maxWidth;
                          return Stack(
                            alignment: Alignment.centerLeft,
                            children: [
                              // высота стопки — по полоске, иначе её обрежет до толщины линии
                              SizedBox(height: 14, child: Center(child: Container(height: 2, color: look.card2))),
                              if (n != null)
                                Positioned(
                                  left: w * pos(spans[d]!.$1),
                                  width: math.max(6.0, w * (pos(spans[d]!.$2) - pos(spans[d]!.$1))),
                                  height: 14,
                                  child: Container(
                                    decoration: BoxDecoration(
                                      color: good ? sleepColor : MC.over,
                                      borderRadius: BorderRadius.circular(7),
                                    ),
                                  ),
                                ),
                            ],
                          );
                        }),
                      ),
                      SizedBox(
                        width: 80,
                        child: Text(n == null ? '—' : sleepDur(n.hours),
                            maxLines: 1, softWrap: false, textAlign: TextAlign.right, style: TextStyle(fontSize: 13, color: n == null ? look.muted : null)),
                      ),
                    ],
                  ),
                ),
              );
            }(),
          Padding(
            padding: const EdgeInsets.only(left: 50, right: 80, top: 2),
            child: LayoutBuilder(builder: (_, c) {
              final w = c.maxWidth;
              // t — минуты от 18:00
              Widget lbl(int t) => Positioned(
                    left: w * pos(t) - 12,
                    width: 24,
                    child: Text('${(18 + t ~/ 60) % 24}'.padLeft(2, '0'),
                        textAlign: TextAlign.center, style: TextStyle(fontSize: 11, color: look.muted)),
                  );
              return SizedBox(
                height: 16,
                child: Stack(clipBehavior: Clip.none, children: [for (final t in weekTicks(lo, hi)) lbl(t)]),
              );
            }),
          ),
        ],
      ),
    );
  }

  // ----- сутки: ночь и дневной сон -----

  Widget _dayCard(BuildContext context, String date, Look look) {
    final day = DateTime.parse(date);
    final dayEnd = day.add(const Duration(days: 1));
    final blocks = <(double, double, bool, SleepSession)>[];
    for (final x in app.me.sleep) {
      if (!x.end.isAfter(day) || !x.start.isBefore(dayEnd)) continue;
      final s = x.start.isBefore(day) ? day : x.start;
      final e = x.end.isAfter(dayEnd) ? dayEnd : x.end;
      blocks.add((s.difference(day).inMinutes / 1440, e.difference(day).inMinutes / 1440, x.nap, x));
    }
    Widget dot(Color c, String t) => Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 10, height: 10, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(5))),
          const SizedBox(width: 6),
          Text(t, style: TextStyle(fontSize: 12, color: look.muted)),
        ]);
    return Panel(
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(child: Text('Сутки', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600))),
              IconButton(
                tooltip: 'Дневной сон',
                onPressed: () => showSleepSheet(context, date: date, nap: true),
                icon: const Icon(Icons.add, color: sleepColor),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: LayoutBuilder(builder: (_, c) {
              final w = c.maxWidth;
              return Column(
                children: [
                  SizedBox(
                    height: 22,
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: Container(decoration: BoxDecoration(color: look.card2, borderRadius: BorderRadius.circular(8))),
                        ),
                        for (final b in blocks)
                          Positioned(
                            left: w * b.$1,
                            width: math.max(4.0, w * (b.$2 - b.$1)),
                            top: 0,
                            bottom: 0,
                            child: GestureDetector(
                              onTap: () => showSleepSheet(context, date: b.$4.date, session: b.$4),
                              child: Container(
                                decoration: BoxDecoration(
                                  color: b.$3 ? sleepColor.withAlpha(120) : sleepColor,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      for (final t in ['0', '6', '12', '18', '24']) Text(t, style: TextStyle(fontSize: 11, color: look.muted)),
                    ],
                  ),
                ],
              );
            }),
          ),
          const SizedBox(height: 8),
          Wrap(spacing: 16, children: [dot(sleepColor, 'Ночь'), dot(sleepColor.withAlpha(120), 'Дневной сон')]),
        ],
      ),
    );
  }

  // ----- выводы -----

  Widget _insight(BuildContext context, String id, List<SleepSession> nights, Look look) {
    switch (id) {
      case 'reg':
        return _card('Режим', SleepCalc.reg(nights), look, extra: nights.length >= 3 ? _regStrip(nights, look) : null);
      case 'debt':
        return _card('Недосып за неделю', SleepCalc.debtText(nights), look);
      case 'cycle':
        return _card('Циклы сна', SleepCalc.cycles(), look);
      case 'train':
        return _card('Сон и тренировки', SleepCalc.train(), look);
      case 'food':
        return _card('Сон и еда', SleepCalc.food(), look);
      case 'nap':
        return _card('Дневной сон', SleepCalc.nap(), look);
      case 'ai':
        return _aiCard(look);
    }
    return const SizedBox.shrink();
  }

  Widget _card(String title, String text, Look look, {Widget? extra}) => Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            Text(text, style: TextStyle(color: look.muted, height: 1.35)),
            if (extra != null) ...[const SizedBox(height: 12), extra],
          ],
        ),
      );

  /// Точки отбоя на шкале 21:00–03:00 и зелёная зона ±20 мин.
  Widget _regStrip(List<SleepSession> nights, Look look) {
    const from = 21 * 60, len = 6 * 60;
    double pos(int m) => (((m - from + 1440) % 1440).clamp(0, len)) / len;
    final rels = [for (final x in nights) _bedRel(x.start)];
    final mid = _round5(_median(rels) + 18 * 60);
    return LayoutBuilder(builder: (_, c) {
      final w = c.maxWidth;
      return Column(
        children: [
          SizedBox(
            height: 18,
            child: Stack(
              alignment: Alignment.centerLeft,
              children: [
                Container(height: 2, color: look.card2),
                Positioned(
                  left: w * pos(mid - 20),
                  width: w * (pos(mid + 20) - pos(mid - 20)),
                  height: 14,
                  child: Container(
                      decoration: BoxDecoration(color: MC.good.withAlpha(70), borderRadius: BorderRadius.circular(7))),
                ),
                for (final x in nights)
                  Positioned(
                    left: (w * pos(_clock(x.start)) - 5).clamp(0.0, w - 10),
                    child: Container(
                        width: 10, height: 10, decoration: const BoxDecoration(color: sleepColor, shape: BoxShape.circle)),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 2),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (final t in ['21:00', '00:00', '03:00']) Text(t, style: TextStyle(fontSize: 11, color: look.muted)),
            ],
          ),
        ],
      );
    });
  }

  Widget _aiCard(Look look) {
    final r = app.sleepReview;
    final fresh = r != null && r['week'] == SleepCalc.weekKey();
    final doneToday = fresh && r['date'] == dkey(DateTime.now());
    final tips = fresh ? ((r['tips'] as List?) ?? const []).map((e) => '$e').toList() : const <String>[];
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Разбор недели от ИИ', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
          if (fresh) ...[
            const SizedBox(height: 8),
            Text('${r['summary'] ?? ''}', style: const TextStyle(height: 1.35, fontWeight: FontWeight.w500)),
            for (final t in tips)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('•  ', style: TextStyle(color: sleepColor)),
                    Expanded(child: Text(t, style: TextStyle(color: look.muted, height: 1.35))),
                  ],
                ),
              ),
          ] else ...[
            const SizedBox(height: 6),
            Text('ИИ посмотрит сон, еду и тренировки за 7 дней и даст до трёх советов.',
                style: TextStyle(color: look.muted, height: 1.35)),
          ],
          if (aiError != null) ...[
            const SizedBox(height: 8),
            Text(aiError!, style: const TextStyle(color: MC.over)),
          ],
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: aiBusy || doneToday ? null : _askAi,
              icon: aiBusy
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.auto_awesome, size: 18),
              label: Text(doneToday ? 'Обновить можно завтра' : (fresh ? 'Обновить разбор' : 'Разобрать неделю')),
              style: OutlinedButton.styleFrom(
                foregroundColor: sleepColor,
                side: BorderSide(color: sleepColor.withAlpha(doneToday ? 60 : 160)),
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Окно ночи / дневного сна
// ---------------------------------------------------------------------------

Future<void> showSleepSheet(BuildContext context, {required String date, SleepSession? session, bool nap = false, int? bed, int? wake}) =>
    showSheet<void>(context, (_) => _SleepSheet(date: date, session: session, nap: session?.nap ?? nap, bed: bed, wake: wake));

class _SleepSheet extends StatefulWidget {
  final String date;
  final SleepSession? session;
  final bool nap;
  final int? bed, wake;
  const _SleepSheet({required this.date, this.session, required this.nap, this.bed, this.wake});
  @override
  State<_SleepSheet> createState() => _SleepSheetState();
}

class _SleepSheetState extends State<_SleepSheet> {
  late bool nap = widget.nap;
  late String date;
  late int bed, wake; // минуты от полуночи
  SleepSession? session; // что изменяем; null — новая запись
  String? msg; // почему не сохранилось: снэкбар под окном не виден

  @override
  void initState() {
    super.initState();
    session = widget.session;
    date = session?.date ?? widget.date;
    final s = session;
    if (s != null) {
      _timesFrom(s);
    } else {
      _defaultTimes(widget.bed, widget.wake);
      _openExisting();
    }
  }

  void _timesFrom(SleepSession s) {
    bed = _clock(s.start);
    wake = _clock(s.end);
  }

  void _defaultTimes([int? b, int? w]) {
    final u = nap ? null : SleepCalc.usual();
    bed = b ?? u?.bed ?? 14 * 60;
    wake = w ?? u?.wake ?? 14 * 60 + 20;
  }

  /// Ночь за день одна: при добавлении открывается уже записанная.
  void _openExisting() {
    if (widget.session != null) return;
    final old = session;
    session = nap ? null : app.nightOn(date);
    final s = session;
    if (s != null) {
      _timesFrom(s);
    } else if (old != null) {
      _defaultTimes();
    }
  }

  (DateTime, DateTime) _range() {
    final d = DateTime.parse(date);
    final end = d.add(Duration(minutes: wake));
    var start = d.add(Duration(minutes: bed));
    if (!nap && bed >= wake) start = start.subtract(const Duration(days: 1));
    return (start, end);
  }

  Future<void> _pick(bool isBed) async {
    final m = isBed ? bed : wake;
    final r = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: m ~/ 60, minute: m % 60),
      helpText: nap ? (isBed ? 'Начало' : 'Конец') : (isBed ? 'Лёг' : 'Встал'),
    );
    if (r == null || !mounted) return;
    setState(() {
      msg = null;
      if (isBed) {
        bed = r.hour * 60 + r.minute;
      } else {
        wake = r.hour * 60 + r.minute;
      }
    });
  }

  Future<void> _pickDate() async {
    final r = await pickDate(context, DateTime.parse(date), last: DateTime.now(), title: 'Дата сна');
    if (r != null && mounted) {
      setState(() {
        msg = null;
        date = dkey(r);
        _openExisting();
      });
    }
  }

  void _save() {
    // изменяемую ночь перенесли на день, где ночь уже есть
    final from = widget.session;
    if (!nap && from != null && (from.nap || from.date != date) && app.nightOn(date) != null) {
      setState(() => msg = 'За этот день ночь уже есть.');
      return;
    }
    final (s, e) = _range();
    final len = e.difference(s).inMinutes;
    if (len < 10) {
      setState(() => msg = nap ? 'Конец дневного сна должен быть позже начала' : 'Слишком короткая ночь');
      return;
    }
    if (len > 16 * 60) {
      setState(() => msg = 'Больше 16 часов — проверь время');
      return;
    }
    HapticFeedback.lightImpact();
    app.saveSleep(SleepSession(id: session?.id ?? newId(), start: s, end: e, nap: nap));
    Navigator.pop(context);
  }

  Future<void> _delete() async {
    // дату в окне могли поменять без сохранения — называем ту, что у самой записи
    final when = DateFormat('d MMMM', 'ru').format(DateTime.parse(session!.date));
    if (!await confirm(context, session!.nap ? 'Удалить дневной сон за $when?' : 'Удалить ночь за $when?')) return;
    app.deleteSleep(session!.id);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final (s, e) = _range();
    final len = e.difference(s).inMinutes;
    Widget row(String label, String value, VoidCallback onTap) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Material(
            color: look.card2,
            borderRadius: BorderRadius.circular(16),
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                child: Row(children: [
                  Expanded(child: Text(label, style: TextStyle(color: look.muted, fontSize: 16))),
                  Text(value, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                ]),
              ),
            ),
          ),
        );
    return SheetFrame(
      title: session == null ? (nap ? 'Дневной сон' : 'Ночь') : 'Изменить сон',
      actions: [
        if (session != null)IconButton(onPressed: _delete, icon: const Icon(Icons.delete_outline, size: 26)),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Segmented(
            labels: const ['Ночь', 'Дневной'],
            selected: nap ? 1 : 0,
            onChanged: (i) => setState(() {
              msg = null;
              nap = i == 1;
              _openExisting();
            }),
          ),
          const SizedBox(height: 14),
          row(nap ? 'День' : 'Проснулся', cap(relDay(DateTime.parse(date))), _pickDate),
          row(nap ? 'Начало' : 'Лёг', hmMin(bed), () => _pick(true)),
          row(nap ? 'Конец' : 'Встал', hmMin(wake), () => _pick(false)),
          const SizedBox(height: 4),
          Center(
            child: Text(len > 0 ? sleepDur(len / 60) : '—',
                style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w700, color: sleepColor)),
          ),
          if (msg != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
              child: Text(msg!, style: TextStyle(color: errorColor(context), fontSize: 13)),
            ),
          const SizedBox(height: 16),
          AccentButton(label: 'Сохранить', onPressed: _save),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Утренний вопрос на «Питании»
// ---------------------------------------------------------------------------

/// Показывать ли сегодня утренний вопрос про сон.
bool morningCardVisible(String date) {
  final now = DateTime.now();
  final today = dkey(now);
  return app.morningAsk &&
      date == today &&
      _clock(now) >= app.morningAfter &&
      app.morningSkip != today &&
      app.nightOn(today) == null;
}

class MorningSleepCard extends StatelessWidget {
  const MorningSleepCard({super.key});

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final now = DateTime.now();
    final today = dkey(now);
    final u = SleepCalc.usual();
    var wake = u.wake;
    if (wake > _clock(now)) wake = _round5(_clock(now)); // ещё не «обычное» время подъёма — берём сейчас
    final len = ((wake - u.bed) + 1440) % 1440;
    Widget btn(String t, VoidCallback onTap, {bool main = false}) => Expanded(
          child: Material(
            color: main ? sleepColor : sleepColor.withAlpha(look.dark ? 40 : 30),
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Text(t,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontWeight: FontWeight.w600, color: main ? Colors.white : look.text)),
              ),
            ),
          ),
        );
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
        decoration: BoxDecoration(
          color: sleepColor.withAlpha(look.dark ? 34 : 26),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: sleepColor.withAlpha(90)),
        ),
        child: Column(
          children: [
            Row(
              children: [
                const Icon(Icons.bedtime_outlined, color: sleepColor, size: 22),
                const SizedBox(width: 10),
                Expanded(
                  child: Text('Сон: ${hmMin(u.bed)} → ${hmMin(wake)}?',
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                ),
                Text(sleepDur(len / 60), style: TextStyle(color: look.muted)),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                btn('✓ Да', () {
                  HapticFeedback.lightImpact();
                  final d = DateTime.parse(today);
                  final end = d.add(Duration(minutes: wake));
                  var start = d.add(Duration(minutes: u.bed));
                  if (u.bed >= wake) start = start.subtract(const Duration(days: 1));
                  app.saveSleep(SleepSession(id: newId(), start: start, end: end));
                }, main: true),
                const SizedBox(width: 8),
                btn('Изменить', () => showSleepSheet(context, date: today, bed: u.bed, wake: wake)),
                const SizedBox(width: 8),
                SizedBox(
                  width: 48,
                  child: Row(children: [btn('✕', app.skipMorning)]),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Настройки страниц
// ---------------------------------------------------------------------------

const sleepCardTitles = {
  'reg': 'Режим',
  'debt': 'Недосып за неделю',
  'cycle': 'Циклы сна',
  'train': 'Сон и тренировки',
  'food': 'Сон и еда',
  'nap': 'Советы по дневному сну',
  'ai': 'Кнопка «Разбор недели от ИИ»',
};

class PageSettingsScreen extends StatefulWidget {
  const PageSettingsScreen({super.key});
  @override
  State<PageSettingsScreen> createState() => _PageSettingsScreenState();
}

class _PageSettingsScreenState extends State<PageSettingsScreen> {
  final Map<String, GlobalKey> _keys = {};
  List<double> _centers = [];
  int _dragFrom = -1, _hover = -1;
  bool _hcBusy = false;
  int page = 0; // 0 — сон, 1 — питание

  GlobalKey _key(String id) => _keys.putIfAbsent(id, () => GlobalKey());

  void _start(int index) {
    HapticFeedback.mediumImpact();
    _dragFrom = index;
    _hover = index;
    _centers = [
      for (final id in app.sleepOrder)
        () {
          final box = _key(id).currentContext?.findRenderObject() as RenderBox?;
          if (box == null || !box.attached) return 0.0;
          return box.localToGlobal(Offset(0, box.size.height / 2)).dy;
        }(),
    ];
  }

  void _move(PointerMoveEvent ev) {
    if (_dragFrom < 0 || _centers.isEmpty) return;
    var slot = 0;
    for (var i = 0; i < _centers.length; i++) {
      if (i == _dragFrom) continue;
      if (_centers[i] < ev.position.dy) slot++;
    }
    if (slot != _hover) {
      _hover = slot;
      HapticFeedback.selectionClick();
    }
  }

  void _reorder(int from, int to) {
    if (to == from) return;
    HapticFeedback.lightImpact();
    final ids = [...app.sleepOrder];
    final id = ids.removeAt(from);
    ids.insert(to, id);
    app.setSleepOrder(ids);
  }

  /// Поднятая строка: чуть крупнее и с тенью, без обводки.
  Widget _proxy(Widget child, int index, Animation<double> anim) => AnimatedBuilder(
        animation: anim,
        child: child,
        builder: (_, ch) {
          final t = Curves.easeOutCubic.transform(anim.value);
          return Transform.scale(
            scale: 1 + 0.03 * t,
            child: Material(
              type: MaterialType.transparency,
              child: Stack(children: [
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  bottom: 8,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [BoxShadow(color: Colors.black.withAlpha((130 * t).round()), blurRadius: 24, offset: const Offset(0, 10))],
                    ),
                  ),
                ),
                ch!,
              ]),
            ),
          );
        },
      );

  Future<void> _toggleImport(bool on) async {
    if (!on) {
      app.setSleepOptions(import: false);
      return;
    }
    setState(() => _hcBusy = true);
    try {
      var ok = await SleepSync.hasAccess();
      if (!ok) ok = await SleepSync.requestAccess();
      if (!ok) {
        if (mounted) snack(context, 'Нет разрешения на сон в Health Connect');
        return;
      }
      app.setSleepOptions(import: true);
      final n = await SleepSync.sync(days: 30);
      if (mounted) snack(context, n > 0 ? 'Загружено записей сна: $n' : 'Health Connect пока не прислал сон');
    } catch (e) {
      if (mounted) snack(context, '$e'.replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _hcBusy = false);
    }
  }

  Future<void> _pickAfter() async {
    final m = app.morningAfter;
    final r = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: m ~/ 60, minute: m % 60),
      helpText: 'Спрашивать после',
    );
    if (r != null) app.setSleepOptions(after: r.hour * 60 + r.minute);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        final look = Look.of(context);
        Widget line(String title, Widget trailing, {String? sub, VoidCallback? onTap}) => InkWell(
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(title, style: const TextStyle(fontSize: 16)),
                      if (sub != null) Text(sub, style: TextStyle(color: look.muted, fontSize: 13)),
                    ]),
                  ),
                  trailing,
                ]),
              ),
            );
        Widget round(IconData i, VoidCallback? onTap) => Material(
              color: look.card2,
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: onTap,
                child: Padding(padding: const EdgeInsets.all(8), child: Icon(i, size: 20)),
              ),
            );
        final order = app.sleepOrder;
        return Scaffold(
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
              children: [
                Row(children: [
                  IconButton(onPressed: () => Navigator.maybePop(context), icon: const Icon(Icons.arrow_back, size: 26)),
                  const SizedBox(width: 4),
                  const Expanded(child: Text('Настройки страниц', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w600))),
                ]),
                const SizedBox(height: 10),
                Row(children: [
                  for (final (i, t) in const [(0, 'Сон'), (1, 'Питание')])
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: Material(
                        color: page == i ? look.accent : look.card2,
                        borderRadius: BorderRadius.circular(20),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(20),
                          onTap: () => setState(() => page = i),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
                            child: Text(t,
                                style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: page == i ? FontWeight.w600 : FontWeight.w500,
                                    color: page == i ? look.onAccent : look.muted)),
                          ),
                        ),
                      ),
                    ),
                ]),
                if (page == 0) ...[
                const SectionTitle('Сон и восстановление'),
                Panel(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(children: [
                    line(
                      'Цель сна',
                      Row(mainAxisSize: MainAxisSize.min, children: [
                        round(Icons.remove, app.sleepGoal <= 4 ? null : () => app.setSleepOptions(goal: app.sleepGoal - 0.5)),
                        SizedBox(
                          width: 96,
                          child: Text(sleepDur(app.sleepGoal),
                              textAlign: TextAlign.center, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                        ),
                        round(Icons.add, app.sleepGoal >= 12 ? null : () => app.setSleepOptions(goal: app.sleepGoal + 0.5)),
                      ]),
                    ),
                    line(
                      'Утренний вопрос',
                      AccentSwitch(value: app.morningAsk, onChanged: (v) => app.setSleepOptions(ask: v)),
                      sub: '«Как спал?» на странице «Питание»',
                    ),
                    if (app.morningAsk)
                      line(
                        'Спрашивать после',
                        Text(hmMin(app.morningAfter), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: look.accentFg)),
                        onTap: _pickAfter,
                      ),
                    line(
                      'Сон из Health Connect',
                      _hcBusy
                          ? const Padding(
                              padding: EdgeInsets.all(12),
                              child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2)))
                          : AccentSwitch(value: app.sleepImport, onChanged: _toggleImport),
                      sub: 'с часов или браслета, если они пишут сон',
                    ),
                  ]),
                ),
                const SectionTitle('Что показывать на странице'),
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
                  child: Text('Зажми строку, чтобы поменять порядок', style: TextStyle(color: look.muted)),
                ),
                Listener(
                  onPointerMove: _move,
                  child: ReorderableListView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    buildDefaultDragHandles: false,
                    padding: EdgeInsets.zero,
                    itemCount: order.length,
                    proxyDecorator: _proxy,
                    onReorderStart: _start,
                    onReorderEnd: (_) => _dragFrom = -1,
                    onReorderItem: _reorder,
                    itemBuilder: (_, i) {
                      final id = order[i];
                      return _LiftDrag(
                        key: ValueKey('sleep-card-$id'),
                        index: i,
                        child: KeyedSubtree(
                          key: _key(id),
                          child: Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Container(
                              decoration: BoxDecoration(color: look.card, borderRadius: BorderRadius.circular(16)),
                              padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
                              child: Row(children: [
                                Expanded(child: Text(sleepCardTitles[id] ?? id, style: const TextStyle(fontSize: 16))),
                                AccentSwitch(value: app.sleepCardOn(id), onChanged: (v) => app.setSleepCard(id, v)),
                              ]),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
                ],
                if (page == 1) ...[
                const SectionTitle('Питание'),
                Panel(
                  padding: const EdgeInsets.fromLTRB(16, 12, 10, 12),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const MenuScreen())),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        const Text('Меню', style: TextStyle(fontSize: 16)),
                        Text('продукты и блюда · ${app.me.products.length} и ${app.me.dishes.length}',
                            style: TextStyle(color: look.muted, fontSize: 13)),
                      ]),
                    ),
                    Icon(Icons.chevron_right, color: look.muted),
                  ]),
                ),
                const SizedBox(height: 10),
                Panel(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(children: [
                    line('Советы «Что съесть»', AccentSwitch(value: app.foodTips, onChanged: (v) => app.setFoodOptions(tips: v)),
                        sub: 'внизу страницы «Питание», только сегодня'),
                    line('Следить за жирами',
                        AccentSwitch(value: app.foodFatGuard, onChanged: (v) => app.setFoodOptions(fatGuard: v)),
                        sub: 'Не предлагать блюда, с которыми выйдешь за цель по жирам'),
                    line(
                      'Распознавание речи',
                      SizedBox(
                        width: 150,
                        child: Segmented(
                          labels: const ['Android', 'ИИ'],
                          selected: app.speechModeLive == 'ai' ? 1 : 0,
                          off: app.aiProvider == 'gemini' ? const {} : const {1},
                          onChanged: (i) => app.setSpeechMode(i == 1 ? 'ai' : 'device'),
                        ),
                      ),
                      sub: app.aiProvider == 'gemini' ? 'диктовка в подписи к блюду' : 'ИИ: нужен ключ Gemini',
                    ),
                  ]),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
                  child: Text('Любимые — предлагаю чаще', style: TextStyle(color: look.muted)),
                ),
                if (app.foodFav.isEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 0, 4, 4),
                    child: Text('Пока пусто. Отметь блюдо ♥ в окне блюда.', style: TextStyle(color: look.muted, fontSize: 13)),
                  ),
                for (final k in (app.foodFav.toList()..sort()))
                  _tasteTile('♥ ${cap(k)}', 'Убрать', () => app.setFoodFav(k, false), look),
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
                  child: Text('Не предлагать', style: TextStyle(color: look.muted)),
                ),
                if (app.foodStop.isEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 0, 4, 4),
                    child: Text('Пока пусто.', style: TextStyle(color: look.muted, fontSize: 13)),
                  ),
                for (final k in (app.foodStop.toList()..sort()))
                  _tasteTile(cap(k), 'Вернуть', () => app.setFoodStop(k, false), look, accent: true),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _tasteTile(String title, String action, VoidCallback onTap, Look look, {bool accent = false}) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Container(
          decoration: BoxDecoration(color: look.card, borderRadius: BorderRadius.circular(16)),
          padding: const EdgeInsets.fromLTRB(16, 2, 4, 2),
          child: Row(children: [
            Expanded(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16))),
            TextButton(
              onPressed: onTap,
              style: TextButton.styleFrom(foregroundColor: accent ? look.accentFg : look.muted),
              child: Text(action),
            ),
          ]),
        ),
      );
}

/// Перетаскивание по удержанию ~0,3 с.
class _LiftDrag extends ReorderableDelayedDragStartListener {
  const _LiftDrag({super.key, required super.child, required super.index});
  @override
  MultiDragGestureRecognizer createRecognizer() =>
      DelayedMultiDragGestureRecognizer(delay: const Duration(milliseconds: 300), debugOwner: this);
}
