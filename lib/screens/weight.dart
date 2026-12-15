import 'dart:async';
import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

import '../mascot/gecko_view.dart';
import '../models.dart';
import '../state.dart';
import '../ui.dart';
import 'goals.dart';

class WeightScreen extends StatefulWidget {
  const WeightScreen({super.key});
  @override
  State<WeightScreen> createState() => _WeightScreenState();
}

class _WeightScreenState extends State<WeightScreen> {
  static const periodLabels = ['Нед', 'Мес', '3 мес', 'Полгода', 'Год'];
  static const periodDays = [7, 30, 90, 182, 365];
  int period = 1;
  int shown = 5; // сколько взвешиваний в списке: сначала 5, по кнопке ещё 10

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        final p = app.me;
        final look = Look.of(context);
        final cur = p.latestWeight;
        final plan = p.plan;
        return Scaffold(
          floatingActionButton: AddFab(onPressed: () => showWeighSheet(context, date: dkey(_notFuture(app.selectedDate)))),
          body: SafeArea(
            bottom: false,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
              children: [
                DayStrip(
                  marked: (d) => p.weights.any((w) => w.date == d),
                  caption: (d) {
                    final day = p.weights.where((w) => w.date == d);
                    return day.isEmpty ? null : fmtNum(day.last.kg);
                  },
                ),
                _currentCard(look, cur),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(child: _targetCard(context, look, plan)),
                    const SizedBox(width: 12),
                    Expanded(child: _remainCard(context, look, cur, plan)),
                  ],
                ),
                const SectionTitle('Динамика веса'),
                Panel(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                  child: Column(
                    children: [
                      PeriodChips(labels: periodLabels, selected: period, onChanged: (i) => setState(() => period = i)),
                      const SizedBox(height: 14),
                      SizedBox(height: 210, child: _chart(look, p, plan)),
                    ],
                  ),
                ),
                const SectionTitle('История взвешиваний'),
                if (p.weights.isEmpty)
                  const Empty('Пока нет записей. Нажми «+», чтобы внести вес.')
                else
                  Panel(
                    padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 6),
                    child: Column(
                      children: [
                        for (final w in p.weights.reversed.take(shown))
                          // строка при свайпе не выходит за края карточки
                          ClipRRect(
                            key: ValueKey('wc-${w.date}'),
                            borderRadius: BorderRadius.circular(14),
                            child: Dismissible(
                            key: ValueKey('w-${w.date}'),
                            direction: DismissDirection.endToStart,
                            background: deleteBackground(radius: 14),
                            confirmDismiss: (_) => confirm(context, '${DateFormat('d MMMM', 'ru').format(parseKey(w.date))} · ${fmtNum(w.kg)} кг',
                                title: 'Удалить это взвешивание?'),
                            onDismissed: (_) => app.deleteWeight(w.date),
                            child: FlashOnce(
                              id: 'w-${w.date}',
                              child: ListTile(
                              onTap: () => showWeighSheet(context, date: w.date, initial: w.kg),
                              // прошлые годы подписываем годом, иначе их не отличить от нынешнего
                              title: Text(
                                  DateFormat(parseKey(w.date).year == DateTime.now().year ? 'd MMM' : 'd MMM yyyy', 'ru')
                                      .format(parseKey(w.date)),
                                  style: TextStyle(color: look.muted)),
                              trailing: Text('${fmtNum(w.kg)} кг', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                            ),
                            ),
                          ),
                          ),
                        if (p.weights.length > shown)
                          TextButton(onPressed: () => setState(() => shown += 10), child: const Text('Показать ещё')),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// Изменение веса: относительно записи недельной давности (или самой ранней).
  /// Если такая запись старше недели, в подписи — её дата, а не «за неделю».
  ({double delta, String span})? _change(Profile p) {
    if (p.weights.length < 2) return null;
    final last = p.weights.last;
    final lastD = parseKey(last.date);
    WeightPoint? base;
    for (final w in p.weights) {
      if (w.date == last.date) continue;
      if (lastD.difference(parseKey(w.date)).inDays >= 7) base = w;
    }
    if (base != null) {
      final from = parseKey(base.date);
      final fmt = from.year == lastD.year ? 'd MMMM' : 'd MMMM yyyy';
      final span = lastD.difference(from).inDays <= 7 ? 'за неделю' : 'с ${DateFormat(fmt, 'ru').format(from)}';
      return (delta: last.kg - base.kg, span: span);
    }
    final first = p.weights.first;
    return (delta: last.kg - first.kg, span: 'с первого взвешивания');
  }

  Widget _currentCard(Look look, WeightPoint? cur) {
    final ch = _change(app.me);
    return Panel(
      padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 16),
      child: SizedBox(
        width: double.infinity,
        child: Column(
          children: [
            Text(cur == null ? '—' : '${fmtNum(cur.kg)} кг', style: const TextStyle(fontSize: 46, fontWeight: FontWeight.w700)),
            const SizedBox(height: 2),
            if (ch != null)
              Text(
                '${signedN(ch.delta, d: 1)} кг ${ch.span}',
                style: TextStyle(fontSize: 16, color: look.accent2Fg, fontWeight: FontWeight.w500),
              )
            else
              Text(cur == null ? 'нажми «+», чтобы внести вес' : 'нужно ещё одно взвешивание для динамики',
                  style: TextStyle(color: look.muted)),
          ],
        ),
      ),
    );
  }

  Widget _targetCard(BuildContext context, Look look, WeightPlan? plan) {
    return Panel(
      onTap: () => showWeightGoalSheet(context),
      padding: const EdgeInsets.all(16),
      child: SizedBox(
        height: 86 + MediaQuery.textScalerOf(context).scale(54) - 54, // крупный шрифт
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            oneLine('Целевой вес', const TextStyle(fontSize: 16, fontWeight: FontWeight.w500), align: Alignment.centerLeft),
            const Spacer(),
            Text(plan == null ? 'Задать' : '${fmtNum(plan.targetKg)} кг',
                style: TextStyle(fontSize: plan == null ? 22 : 26, fontWeight: FontWeight.w700, color: plan == null ? look.accentFg : null)),
          ],
        ),
      ),
    );
  }

  Widget _remainCard(BuildContext context, Look look, WeightPoint? cur, WeightPlan? plan) {
    String value = '—', sub = '';
    if (cur != null && plan != null) {
      final d = plan.targetKg - cur.kg;
      value = '${fmtNum(d.abs())} кг';
      sub = d.abs() < 0.05 ? 'цель достигнута' : (d > 0 ? '(набрать)' : '(сбросить)');
    }
    return Panel(
      onTap: () => showWeightGoalSheet(context),
      padding: const EdgeInsets.all(16),
      child: SizedBox(
        height: 86 + MediaQuery.textScalerOf(context).scale(54) - 54, // крупный шрифт
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            oneLine('До цели', const TextStyle(fontSize: 16, fontWeight: FontWeight.w500), align: Alignment.centerLeft),
            const Spacer(),
            Text.rich(TextSpan(children: [
              TextSpan(text: value, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700)),
            ])),
            if (sub.isNotEmpty) Text(sub, style: TextStyle(fontSize: 12, color: look.muted)),
          ],
        ),
      ),
    );
  }

  Widget _chart(Look look, Profile p, WeightPlan? plan) {
    final days = periodDays[period];
    final today = dayOnly(DateTime.now());
    final start = today.subtract(Duration(days: days));
    final pts = p.weights.where((w) => !parseKey(w.date).isBefore(start)).toList();
    if (pts.isEmpty) return const Empty('Нет взвешиваний за этот период');
    double xOf(String d) => parseKey(d).difference(start).inDays.toDouble();
    final spots = [for (final w in pts) FlSpot(xOf(w.date), w.kg)];
    var lo = spots.map((s) => s.y).reduce(math.min), hi = spots.map((s) => s.y).reduce(math.max);
    final double t = plan?.targetKg ?? 0;
    final showTarget = plan != null && t >= lo - 4 && t <= hi + 4;
    if (showTarget) {
      lo = math.min(lo, t);
      hi = math.max(hi, t);
    }
    final minY = (lo - 1).floorToDouble(), maxY = (hi + 1).ceilToDouble();
    final lineColor = look.accent2Fg; // графики — дополнительным цветом
    return LineChart(
      LineChartData(
        minX: 0,
        maxX: days.toDouble(),
        minY: minY,
        maxY: maxY,
        gridData: FlGridData(
          show: true,
          drawVerticalLine: false,
          getDrawingHorizontalLine: (v) => FlLine(color: look.muted.withAlpha(50), strokeWidth: 1, dashArray: [4, 4]),
        ),
        borderData: FlBorderData(show: false),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 44,
              getTitlesWidget: (v, meta) {
                // деление рядом с крайним не подписываем — цифры налезали
                final near = meta.appliedInterval * 0.7;
                final crowded = v != meta.max && v != meta.min && (meta.max - v < near || v - meta.min < near);
                return Padding(
                  padding: const EdgeInsets.only(left: 8), // сегодняшняя точка стоит у самого края
                  child: Text(
                    !crowded && v == v.roundToDouble() ? v.toInt().toString() : '',
                    style: TextStyle(fontSize: 11, color: look.muted),
                  ),
                );
              },
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 26,
              interval: math.max(1.0, (days / 4).roundToDouble()),
              getTitlesWidget: (v, meta) {
                // подпись, почти совпадающая с последней, не рисуется — иначе они налезают
                if (v != meta.max && meta.max - v < meta.appliedInterval * 0.7) return const SizedBox.shrink();
                return SideTitleWidget(
                  axisSide: meta.axisSide,
                  space: 6,
                  // крайние даты не выходят за края графика
                  fitInside: SideTitleFitInsideData.fromTitleMeta(meta, distanceFromEdge: 0),
                  // на годовом графике крайние даты без года совпадают
                  child: Text(DateFormat(days >= 365 ? 'LLL yy' : 'd MMM', 'ru').format(start.add(Duration(days: v.round()))),
                      style: TextStyle(fontSize: 10, color: look.muted)),
                );
              },
            ),
          ),
        ),
        extraLinesData: ExtraLinesData(
          horizontalLines: [
            if (showTarget)
              HorizontalLine(y: t, color: look.muted.withAlpha(160), strokeWidth: 1.5, dashArray: [6, 5]),
          ],
        ),
        lineBarsData: [
          LineChartBarData(
            spots: spots,
            // без сглаживания: при большом перерыве в записях кривая шла петлёй назад
            color: lineColor,
            barWidth: 3,
            dotData: const FlDotData(show: true),
            belowBarData: BarAreaData(
              show: true,
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [lineColor.withAlpha(90), lineColor.withAlpha(0)],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Взвешиваться «завтра» нельзя: будущий день заменяем на сегодня.
DateTime _notFuture(DateTime d) => d.isAfter(DateTime.now()) ? DateTime.now() : d;

Future<void> showWeighSheet(BuildContext context, {required String date, double? initial}) {
  return showSheet<void>(context, (_) => WeighSheet(date: date, initial: initial));
}

/// Окно «Взвешивание»: крупное число, шаг 0,1 кг и линейка.
class WeighSheet extends StatefulWidget {
  final String date;
  final double? initial;
  const WeighSheet({super.key, required this.date, this.initial});
  @override
  State<WeighSheet> createState() => _WeighSheetState();
}

class _WeighSheetState extends State<WeighSheet> {
  late String date;
  late double raw;

  double get value => (raw * 10).round() / 10;
  bool? joy; // после сохранения: радость или удивление геккона
  String? note; // «ближе к цели на X кг» и т. п.
  Timer? _close;

  @override
  void dispose() {
    _close?.cancel();
    super.dispose();
  }

  /// Удаляет исходную запись (её дату), даже если в окне успели поменять дату.
  Future<void> _delete() async {
    final kg = widget.initial!;
    final when = DateFormat('d MMMM', 'ru').format(parseKey(widget.date));
    final ok = await confirm(context, '$when · ${fmtNum(kg)} кг', title: 'Удалить это взвешивание?');
    if (!ok || !mounted) return;
    app.deleteWeight(widget.date);
    Navigator.pop(context);
  }

  /// Записать вес; если есть с чем сравнить — геккон реагирует, окно закрывается само.
  Future<void> _save() async {
    final v = value;
    if (joy != null || v < minKg || v > maxKg) return;
    // дату старой записи поменяли — она переезжает, а не копируется
    final moved = widget.initial != null && date != widget.date;
    // в окне выбрали дату, где вес уже есть, — заменяем только с согласия
    if (date != widget.date && app.me.weights.any((w) => w.date == date)) {
      final when = DateFormat('d MMMM', 'ru').format(parseKey(date));
      final ok = await confirm(context, 'Старая запись за этот день удалится.',
          title: 'Заменить вес за $when?', ok: 'Заменить', icon: Icons.warning_amber_rounded);
      if (!ok || !mounted) return;
    }
    final before = [
      for (final w in app.me.weights)
        if (w.date != date && !(moved && w.date == widget.date) && w.date.compareTo(date) < 0) w
    ];
    final prev = before.isEmpty ? null : before.last.kg;
    app.addWeight(date, v);
    if (moved) app.deleteWeight(widget.date);
    final mode = geckoMode(context);
    if (prev == null || mode == GeckoMode.hidden) {
      Navigator.pop(context);
      return;
    }
    double r1(double x) => (x * 10).round() / 10;
    final target = app.me.plan?.targetKg;
    late bool happy;
    late String text;
    if (target != null) {
      final a = (prev - target).abs(), b = (v - target).abs();
      happy = b <= a;
      final d = fmtNum(r1((a - b).abs()));
      text = happy ? 'ближе к цели на $d кг' : 'дальше от цели на $d кг';
    } else {
      final d = r1(v - prev);
      happy = d <= 0;
      text = happy ? '−${fmtNum(-d)} кг к прошлому' : '+${fmtNum(d)} кг к прошлому';
    }
    setState(() {
      joy = happy;
      note = text;
    });
    _close = Timer(Duration(milliseconds: mode == GeckoMode.still ? 1500 : 2300), () {
      if (mounted) Navigator.pop(context);
    });
  }


  @override
  void initState() {
    super.initState();
    date = widget.date;
    final existing = app.me.weights.where((w) => w.date == date).toList();
    raw = widget.initial ?? (existing.isNotEmpty ? existing.last.kg : (app.me.latestWeight?.kg ?? 65));
  }

  void _step(double d) {
    if (joy != null) return;
    setState(() => raw = (((raw * 10).round() + (d * 10).round()) / 10).clamp(minKg, maxKg).toDouble());
  }

  Future<void> _typeValue() async {
    if (joy != null) return;
    var title = 'Вес', text = fmtNum(value);
    // неверное число не пропадает молча: окно остаётся с подсказкой, пока не поправят или не отменят
    while (mounted) {
      final t = await askText(context, title, initial: text, suffix: 'кг', number: true);
      if (t == null || !mounted) return;
      final v = parseNum(t);
      if (v != null && v >= minKg && v <= maxKg) {
        setState(() => raw = v);
        return;
      }
      title = 'Вес от ${fmtNum(minKg)} до ${fmtNum(maxKg)} кг';
      text = t;
    }
  }

  Future<void> _pickDate() async {
    if (joy != null) return;
    final r = await pickDate(context, _notFuture(parseKey(date)), last: DateTime.now(), title: 'Дата взвешивания', caption: (d) {
      final day = app.me.weights.where((w) => w.date == d);
      return day.isEmpty ? null : fmtNum(day.last.kg);
    });
    if (r != null) setState(() => date = dkey(r));
  }

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return SheetFrame(
      title: 'Взвешивание',
      // существующую запись можно удалить: корзина, как в окнах еды и активности
      actions: [if (widget.initial != null && joy == null) IconButton(onPressed: _delete, icon: const Icon(Icons.delete_outline))],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _stepBtn('−0.1', () => _step(-0.1), look),
              GestureDetector(
                onTap: _typeValue,
                child: Text.rich(TextSpan(children: [
                  TextSpan(text: fmtNum(value), style: TextStyle(fontSize: 52, fontWeight: FontWeight.w700, color: look.accentFg)),
                  TextSpan(text: ' кг', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w600, color: look.accentFg)),
                ])),
              ),
              _stepBtn('+0.1', () => _step(0.1), look),
            ],
            ),
          // после сохранения: подпись и геккон рядом с числом
          AnimatedSize(
            duration: motion(context, 220),
            curve: Curves.easeOutCubic,
            child: joy == null
                ? const SizedBox(width: double.infinity)
                : Row(
                    children: [
                      Expanded(
                        child: Text(note!,
                            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: joy! ? MC.good : const Color(0xFFFFB86B))),
                      ),
                      WeightGecko(joy: joy!),
                    ],
                  ),
          ),
          const SizedBox(height: 18),
          _Ruler(
            value: raw,
            onChanged: (v) {
              if (joy == null) setState(() => raw = v.clamp(minKg, maxKg).toDouble());
            },
          ),
          const SizedBox(height: 18),
          GestureDetector(
            onTap: _pickDate,
            child: Container(
              height: 50,
              decoration: BoxDecoration(
                border: Border.all(color: look.muted.withAlpha(110)),
                borderRadius: BorderRadius.circular(25),
              ),
              alignment: Alignment.center,
              child: Text(relDay(parseKey(date))),
            ),
          ),
          const SizedBox(height: 18),
          AccentButton(
            label: 'Записать вес',
            onPressed: _save,
          ),
        ],
      ),
    );
  }

  Widget _stepBtn(String text, VoidCallback onTap, Look look) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(color: look.card2, borderRadius: BorderRadius.circular(20)),
        child: Text(text, style: const TextStyle(fontWeight: FontWeight.w600)),
      ),
    );
  }
}

/// Линейка: тянешь влево — вес растёт, вправо — падает.
class _Ruler extends StatelessWidget {
  final double value;
  final ValueChanged<double> onChanged;
  const _Ruler({required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return GestureDetector(
      onHorizontalDragUpdate: (d) => onChanged(value - d.delta.dx / 12 * 0.1),
      child: Container(
        height: 64,
        decoration: BoxDecoration(color: look.card2, borderRadius: BorderRadius.circular(16)),
        clipBehavior: Clip.antiAlias,
        child: CustomPaint(
          painter: _RulerPainter(value, look.muted, look.accent),
          size: Size.infinite,
        ),
      ),
    );
  }
}

class _RulerPainter extends CustomPainter {
  final double value;
  final Color tick, center;
  _RulerPainter(this.value, this.tick, this.center);

  @override
  void paint(Canvas canvas, Size size) {
    const px = 12.0; // пикселей на 0,1 кг
    final mid = size.width / 2;
    final base = (value * 10).round();
    final span = (size.width / px / 2).ceil() + 2;
    final paint = Paint()..strokeCap = StrokeCap.round;
    for (var k = -span; k <= span; k++) {
      final t = base + k; // в десятых
      final x = mid + (t - value * 10) * px;
      final isWhole = t % 10 == 0;
      final isHalf = t % 5 == 0;
      final h = isWhole ? 30.0 : (isHalf ? 22.0 : 14.0);
      paint
        ..strokeWidth = isWhole ? 2 : 1.4
        ..color = tick.withAlpha(isWhole ? 220 : 130);
      canvas.drawLine(Offset(x, size.height / 2 - h / 2), Offset(x, size.height / 2 + h / 2), paint);
    }
    paint
      ..strokeWidth = 3
      ..color = center;
    canvas.drawLine(Offset(mid, 8), Offset(mid, size.height - 8), paint);
  }

  @override
  bool shouldRepaint(_RulerPainter o) => o.value != value || o.tick != tick || o.center != center;
}
