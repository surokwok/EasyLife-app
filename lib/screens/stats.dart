import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

import '../models.dart';
import '../state.dart';
import '../ui.dart';

class StatsScreen extends StatefulWidget {
  const StatsScreen({super.key});
  @override
  State<StatsScreen> createState() => _StatsScreenState();
}

class _StatsScreenState extends State<StatsScreen> {
  int mode = 1; // 0 день, 1 неделя, 2 месяц
  DateTime anchor = dayOnly(DateTime.now());
  DateTime get from {
    if (mode == 0) return anchor;
    if (mode == 1) return anchor.subtract(Duration(days: anchor.weekday - 1));
    return DateTime(anchor.year, anchor.month, 1);
  }

  DateTime get to {
    if (mode == 0) return anchor;
    if (mode == 1) return from.add(const Duration(days: 6));
    return DateTime(anchor.year, anchor.month + 1, 0);
  }

  void _shift(int dir) {
    setState(() {
      if (mode == 0) anchor = anchor.add(Duration(days: dir));
      if (mode == 1) anchor = anchor.add(Duration(days: 7 * dir));
      if (mode == 2) anchor = DateTime(anchor.year, anchor.month + dir, 1);
    });
  }

  String get _title {
    if (mode == 0) return DateFormat('d MMMM', 'ru').format(anchor);
    if (mode == 1) return '${DateFormat('d MMM', 'ru').format(from)} — ${DateFormat('d MMM', 'ru').format(to)}';
    return cap(DateFormat('LLLL', 'ru').format(anchor));
  }

  String get _subtitle => mode == 1
      ? cap(DateFormat('LLLL yyyy', 'ru').format(to))
      : (mode == 0 ? cap(DateFormat('EEEE, yyyy', 'ru').format(anchor)) : '${anchor.year}');

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        final look = Look.of(context);
        final st = app.rangeStats(from, to);
        return Scaffold(
          body: SafeArea(
            bottom: false,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
              children: [
                Segmented(labels: const ['День', 'Неделя', 'Месяц'], selected: mode, onChanged: (i) => setState(() {
                  // смотрели текущий период — новый тоже открываем с сегодняшнего дня
                  final today = dayOnly(DateTime.now());
                  if (!today.isBefore(from) && !today.isAfter(to)) anchor = today;
                  mode = i;
                })),
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    IconButton(onPressed: () => _shift(-1), icon: const Icon(Icons.chevron_left, size: 30)),
                    Column(
                      children: [
                        Text(_title, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w500)),
                        Text(_subtitle, style: TextStyle(color: look.muted)),
                      ],
                    ),
                    IconButton(onPressed: () => _shift(1), icon: const Icon(Icons.chevron_right, size: 30)),
                  ],
                ),
                const SectionTitle('Питание'),
                if (st.days == 0)
                  Empty(app.openDaysIn(from, to) > 0
                      ? 'За этот период нет закрытых дней. Открытые дни попадут в статистику, когда ты их закроешь или начнёшь следующий день.'
                      : 'За этот период записей питания нет.')
                else ...[
                  Row(children: [
                    Expanded(child: _card('Калории', 'ккал', st.avg.kcal, st.goalAvg.kcal, st.avgDiff.kcal, 0, look)),
                    const SizedBox(width: 12),
                    Expanded(child: _card('Белки', 'г', st.avg.p, st.goalAvg.p, st.avgDiff.p, 1, look)),
                  ]),
                  const SizedBox(height: 12),
                  Row(children: [
                    Expanded(child: _card('Жиры', 'г', st.avg.f, st.goalAvg.f, st.avgDiff.f, 1, look)),
                    const SizedBox(width: 12),
                    Expanded(child: _card('Углеводы', 'г', st.avg.c, st.goalAvg.c, st.avgDiff.c, 1, look)),
                  ]),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
                    child: Text(
                      (mode == 0
                              ? ''
                              : 'Среднее за ${st.days} ${plural(st.days, 'закрытый день', 'закрытых дня', 'закрытых дней')}.') +
                          (st.goalAvg.kcal <= 0
                              ? ''
                              : mode == 0
                                  ? 'Разница с целью: плюс — перебор, минус — недобор.'
                                  : ' Разница — это среднее отклонение от цели за день: плюс — перебор, минус — недобор.') +
                          (app.openDaysIn(from, to) > 0
                              ? ' Не учтено открытых дней: ${app.openDaysIn(from, to)}.'
                              : ''),
                      style: TextStyle(fontSize: 12, color: look.muted, height: 1.35),
                    ),
                  ),
                  if (mode != 0) ...[
                    const SectionTitle('Калории по дням'),
                    Panel(
                      padding: const EdgeInsets.fromLTRB(8, 16, 12, 8),
                      child: SizedBox(height: 200, child: _chart(st, look)),
                    ),
                    const SectionTitle('Дни'),
                    _table(st, look),
                  ],
                ],
                const SectionTitle('Тренировки и вес'),
                ..._activityBlock(look),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _card(String label, String unit, double avg, double goal, double diff, int d, Look look) {
    final tol = goal * 0.08;
    final ok = goal > 0 && diff.abs() <= tol;
    return SizedBox(
      height: 160,
      child: Panel(
      padding: const EdgeInsets.fromLTRB(14, 14, 12, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          oneLine(label, const TextStyle(fontSize: 17, fontWeight: FontWeight.w500), align: Alignment.centerLeft),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text('${d == 0 ? thousands(avg) : fmtNum(avg)} $unit', style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700)),
          ),
          Text(mode == 0 ? 'за день' : 'среднее', style: TextStyle(fontSize: 12, color: look.muted)),
          if (goal > 0)
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: DiffChip(
                ok ? 'в цели' : '${signedN(diff, d: d)} $unit ${diff > 0 ? 'перебор' : 'недобор'}',
                ok: ok,
              ),
            )
          else
            Text('цель не задана', style: TextStyle(fontSize: 12, color: look.muted)),
        ],
      ),
      ),
    );
  }

  Widget _chart(RangeStats st, Look look) {
    final start = from;
    final n = to.difference(start).inDays + 1;
    final byDay = {for (final r in st.rows) parseKey(r.date).difference(start).inDays: r};
    var top = st.goalAvg.kcal;
    for (final r in st.rows) {
      top = math.max(top, r.m.kcal);
    }
    final maxY = math.max(500.0, (top * 1.15 / 500).ceilToDouble() * 500);
    final goalLine = st.goalAvg.kcal;
    final groups = <BarChartGroupData>[];
    for (var i = 0; i < n; i++) {
      final r = byDay[i];
      groups.add(BarChartGroupData(x: i, barRods: [
        BarChartRodData(
          toY: r?.m.kcal ?? 0,
          width: mode == 1 ? 22 : 6,
          color: r != null && r.goal.kcal > 0 && r.m.kcal > r.goal.kcal * 1.08 ? MC.over : look.accent2,
          borderRadius: BorderRadius.circular(mode == 1 ? 6 : 3),
        ),
      ]));
    }
    return BarChart(
      BarChartData(
        maxY: maxY,
        minY: 0,
        alignment: BarChartAlignment.spaceAround,
        barTouchData: BarTouchData(enabled: false),
        gridData: FlGridData(
          show: true,
          drawVerticalLine: false,
          horizontalInterval: maxY / 4,
          getDrawingHorizontalLine: (v) => FlLine(color: look.muted.withAlpha(45), strokeWidth: 1, dashArray: [4, 4]),
        ),
        borderData: FlBorderData(show: false),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 44,
              interval: maxY / 4,
              getTitlesWidget: (v, meta) => Text(thousands(v), style: TextStyle(fontSize: 10, color: look.muted)),
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 24,
              getTitlesWidget: (v, meta) {
                final i = v.toInt();
                final d = start.add(Duration(days: i));
                final show = mode == 1 || d.day == 1 || d.day % 5 == 0;
                if (!show) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    mode == 1 ? cap(DateFormat('E', 'ru').format(d)) : '${d.day}',
                    style: TextStyle(fontSize: 10, color: look.muted),
                  ),
                );
              },
            ),
          ),
        ),
        extraLinesData: ExtraLinesData(
          horizontalLines: [
            if (goalLine > 0)
              HorizontalLine(y: goalLine, color: look.muted.withAlpha(170), strokeWidth: 1.5, dashArray: [6, 5]),
          ],
        ),
        barGroups: groups,
      ),
    );
  }

  Widget _table(RangeStats st, Look look) {
    double mx(double Function(Macros) f) => st.rows.map((r) => f(r.m)).reduce(math.max);
    final mk = mx((m) => m.kcal), mp = mx((m) => m.p), mf = mx((m) => m.f), mc = mx((m) => m.c);
    const head = TextStyle(fontSize: 12, fontWeight: FontWeight.w600);
    Widget h(String t, Color c) => Expanded(child: Center(child: Text(t, style: head.copyWith(color: c))));
    return Panel(
      padding: const EdgeInsets.fromLTRB(10, 12, 10, 12),
      child: Column(
        children: [
          Row(children: [const SizedBox(width: 56), h('Ккал', look.accent2Fg), h('Б', look.prot), h('Ж', look.fat), h('У', look.carb)]),
          const SizedBox(height: 6),
          for (final r in st.rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  SizedBox(
                    width: 56,
                    child: Text(DateFormat('d EEE', 'ru').format(parseKey(r.date)), style: TextStyle(fontSize: 12, color: look.muted)),
                  ),
                  _cell(r.m.kcal, mk, look.accent2, 0, look),
                  _cell(r.m.p, mp, look.prot, 1, look),
                  _cell(r.m.f, mf, look.fat, 1, look),
                  _cell(r.m.c, mc, look.carb, 1, look),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _cell(double v, double mx, Color color, int d, Look look) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(7),
          child: SizedBox(
            height: 28,
            child: Stack(
              children: [
                Positioned.fill(child: Container(color: color.withAlpha(24))),
                FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: mx > 0 ? (v / mx).clamp(0.0, 1.0).toDouble() : 0.0,
                  child: Container(color: color.withAlpha(look.dark ? 110 : 130)),
                ),
                Center(child: Text(fmtD(v, d), style: const TextStyle(fontSize: 12))),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _activityBlock(Look look) {
    final p = app.me;
    final a = dkey(from), b = dkey(to);
    final acts = p.activities.where((x) => x.date.compareTo(a) >= 0 && x.date.compareTo(b) <= 0).toList();
    final trainings = acts.where((x) => x.type != Activity.steps).toList();
    final workouts = acts.where((x) => x.type == Activity.workout).toList();
    final minutes = trainings.fold<int>(0, (s, x) => s + x.minutes);
    final sets = workouts.fold<int>(0, (s, x) => s + x.sets);
    final kcal = acts.fold<double>(0, (s, x) => s + x.kcal);
    final stepsList = acts.where((x) => x.type == Activity.steps).toList();
    final stepsAvg = stepsList.isEmpty ? 0 : stepsList.fold<int>(0, (s, x) => s + x.stepCount) / stepsList.length;
    final w = p.weights.where((x) => x.date.compareTo(a) >= 0 && x.date.compareTo(b) <= 0).toList();

    Widget weightTile;
    if (mode == 0) {
      weightTile = MiniStat(label: 'Вес', value: w.isEmpty ? '—' : '${fmtNum(w.last.kg)} кг', icon: Icons.monitor_weight_outlined);
    } else {
      weightTile = MiniStat(
        label: 'Вес',
        value: w.length < 2 ? '—' : '${signedN(w.last.kg - w.first.kg, d: 1)} кг',
        icon: Icons.monitor_weight_outlined,
      );
    }

    Widget row(List<Widget> items) => Row(
          children: [
            for (var i = 0; i < items.length; i++) ...[
              Expanded(child: items[i]),
              if (i < items.length - 1) const SizedBox(width: 10),
            ],
          ],
        );

    return [
      row([
        MiniStat(label: 'Время', value: minutes == 0 ? '—' : fmtDur(minutes), icon: Icons.schedule),
        MiniStat(label: 'Подходы', value: sets == 0 ? '—' : '$sets', icon: Icons.fitness_center),
        weightTile,
      ]),
      const SizedBox(height: 10),
      row([
        MiniStat(label: 'Тренировок', value: trainings.isEmpty ? '—' : '${trainings.length}', icon: Icons.directions_run),
        MiniStat(label: mode == 0 ? 'Шаги' : 'Шаги в день', value: stepsList.isEmpty ? '—' : thousands(stepsAvg), icon: Icons.directions_walk),
        MiniStat(label: 'Сожжено', value: kcal == 0 ? '—' : thousands(kcal), icon: Icons.local_fire_department),
      ]),
    ];
  }
}
