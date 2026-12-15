import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../goalcalc.dart';
import '../hevy.dart';
import '../sleep.dart';
import '../steps_sync.dart';
import '../mascot/gecko.dart';
import '../mascot/gecko_view.dart';
import '../models.dart';
import '../state.dart';
import '../ui.dart';

/// Кольцо шагов и текст карточки: геккон гуляет под кольцом и не останавливается на тексте.
final _stepsRing = GlobalKey();
final _stepsText = GlobalKey();
final _stepsPose = GeckoPose(-60, (i) => i < 90 ? .002 : .016, curl: .6);

class ActivityScreen extends StatelessWidget {
  const ActivityScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        final key = dkey(app.selectedDate);
        return Scaffold(
          floatingActionButton: AddFab(onPressed: () => showActivitySheet(context, date: key)),
          body: SafeArea(
            bottom: false,
            child: DaySwipe(
              date: app.selectedDate,
              onChanged: app.selectDate,
              page: (date, current) => _day(context, date, current),
              builder: (days) => ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
                children: [
                  DayStrip(
                    marked: app.hasActivityOn,
                    // кольцо — шаги от цели; без шагов остаётся одна дорожка
                    progress: (d) => app.me.stepGoal > 0 ? app.stepsOn(d) / app.me.stepGoal : 0,
                    badges: (d) {
                      final list = app.activitiesOn(d);
                      return (
                        workout: list.any((a) => a.type == Activity.workout),
                        cardio: list.any((a) => a.type == Activity.cardio),
                      );
                    },
                  ),
                  days,
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  /// Один день под полоской. [current] — выбранный, а не соседний при свайпе.
  Widget _day(BuildContext context, DateTime date, bool current) {
    final p = app.me;
    final key = dkey(date);
    final look = Look.of(context);
    final steps = app.stepsOn(key);
    final kcal = app.activeKcalOn(key);
    final list = app.activitiesOn(key);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
                Panel(
                  onTap: () => showActivitySheet(context, date: key, type: Activity.steps),
                  padding: const EdgeInsets.fromLTRB(20, 18, 18, 18),
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      // геккон под содержимым: гуляет по карточке, кольцо шагов поверх
                      Positioned(
                        left: -20,
                        top: -18,
                        right: -18,
                        bottom: -18,
                        // геккон и его метки только у выбранного дня: два одинаковых GlobalKey нельзя
                        child: current
                            ? GeckoLayer(
                                seek: false,
                                scale: .34,
                                target: _stepsRing,
                                avoid: [_stepsText],
                                pose: _stepsPose,
                                poseAt: const Offset(-16, 25),
                              )
                            : const SizedBox(),
                      ),
                      Row(
                    children: [
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          // метки отдельными листьями: ключ не уносит кольцо и текст на другой день
                          child: Stack(children: [Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Шаги', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w500)),
                            const SizedBox(height: 6),
                            CountUp(
                              value: steps.toDouble(),
                              format: (v) => thousands(v),
                              builder: (t) => Text.rich(TextSpan(children: [
                                TextSpan(text: t, style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w700)),
                                TextSpan(
                                    text: ' / ${thousands(p.stepGoal)} ${plural(p.stepGoal, 'шаг', 'шага', 'шагов')}',
                                    style: TextStyle(fontSize: 17, color: look.muted)),
                              ])),
                            ),
                            if (app.stepsFromHealth(key))
                              Text('из Google Fit', style: TextStyle(fontSize: 12, color: look.muted))
                            else if (steps == 0)
                              Text(app.stepsSync ? 'Google Fit пока не прислал шаги' : 'нажми, чтобы внести шаги',
                                  style: TextStyle(fontSize: 12, color: look.muted)),
                          ],
                        ), if (current) Positioned.fill(child: IgnorePointer(child: SizedBox(key: _stepsText)))]),
                        ),
                      ),
                      Stack(children: [
                        Ring(
                          value: p.stepGoal == 0 ? 0 : steps / p.stepGoal,
                          color: look.accent2,
                          size: 84,
                          stroke: 10,
                          glow: true,
                          backing: look.card,
                          child: Icon(Icons.directions_walk, size: 32, color: look.accent2Fg),
                        ),
                        if (current) Positioned.fill(child: IgnorePointer(child: SizedBox(key: _stepsRing))),
                      ]),
                    ],
                  ),
                    ],
                  ),
                ),
                const _StepsSyncCard(),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: _ringCard(
                        'Активность',
                        f0(kcal),
                        'ккал',
                        p.activeKcalGoal == 0 ? 0 : kcal / p.activeKcalGoal,
                        MC.burn,
                        Icons.local_fire_department,
                        look,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: SleepRingCard(date: key),
                    ),
                  ],
                ),
                SectionTitle(relDay(date).startsWith('Сегодня') ? 'Сегодня' : relDay(date)),
                if (list.isEmpty && steps == 0) const Empty('Активностей за этот день нет.\nНажми «+», чтобы добавить тренировку, кардио или шаги.'),
                if (list.isEmpty && steps > 0)
                  const Empty('Шаги — в карточке сверху.\nНажми «+», чтобы добавить тренировку или кардио.'),
                for (final a in list) _tile(context, a, look),
      ],
    );
  }

  Widget _ringCard(String label, String big, String unit, double v, Color color, IconData icon, Look look) {
    return SizedBox(
      height: 124,
      child: Panel(
        padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  oneLine(label, const TextStyle(fontSize: 16, fontWeight: FontWeight.w500), align: Alignment.centerLeft),
                  const SizedBox(height: 4),
                  oneLine(big, const TextStyle(fontSize: 28, fontWeight: FontWeight.w700), align: Alignment.centerLeft),
                  oneLine(unit.isEmpty ? ' ' : unit, TextStyle(color: look.muted), align: Alignment.centerLeft),
                ],
              ),
            ),
            const SizedBox(width: 6),
            Ring(value: v, color: color, size: 50, stroke: 6, child: Icon(icon, size: 20, color: color)),
          ],
        ),
      ),
    );
  }

  Widget _tile(BuildContext context, Activity a, Look look) {
    final isWorkout = a.type == Activity.workout;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Dismissible(
        key: ValueKey(a.id),
        direction: DismissDirection.endToStart,
        background: deleteBackground(),
        confirmDismiss: (_) => confirm(context, 'Удалить «${a.title}»?'),
        onDismissed: (_) => app.deleteActivity(a.id),
        child: Panel(
          flashId: a.id,
          onTap: () => showActivitySheet(context, date: a.date, activity: a),
          padding: const EdgeInsets.all(14),
          child: isWorkout ? _workout(a, look) : _cardio(a, look),
        ),
      ),
    );
  }

  Widget _workout(Activity a, Look look) {
    Widget stat(String label, String value) => Expanded(
          child: Column(
            children: [
              Text(label, style: TextStyle(color: look.muted, fontSize: 13)),
              const SizedBox(height: 2),
              Text(value, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            ],
          ),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.fitness_center, size: 18, color: look.accentFg),
            const SizedBox(width: 8),
            Expanded(
              child: Text(a.title.isEmpty ? 'Тренировка' : a.title,
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
            ),
            if (a.time != null) Text(a.time!, style: TextStyle(color: look.muted)),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            stat('Время', fmtDur(a.minutes)),
            stat('Подходы', '${a.sets}'),
            stat('Объём', a.volumeKg > 0 ? '${thousands(a.volumeKg)} кг' : '—'),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          [
            if (a.exercises.isNotEmpty) '${a.exercises.length} ${plural(a.exercises.length, 'упражнение', 'упражнения', 'упражнений')}',
            '${a.kcalManual ? '' : '≈ '}${f0(a.kcal)} ккал',
            if (a.url != null) 'Hevy',
          ].join(' · '),
          style: TextStyle(color: look.muted, fontSize: 13),
        ),
      ],
    );
  }

  Widget _cardio(Activity a, Look look) {
    return Row(
      children: [
        Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(color: look.card2, shape: BoxShape.circle),
          child: Icon(Icons.directions_run, color: look.muted),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(a.title.isEmpty ? 'Кардио' : a.title,
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
              Text('${a.minutes} мин • ${a.kcalManual ? '' : '≈ '}${f0(a.kcal)} ккал', style: TextStyle(color: look.muted)),
            ],
          ),
        ),
        if (a.time != null) Text(a.time!, style: TextStyle(color: look.muted)),
      ],
    );
  }
}

/// Подключение и обновление шагов из Google Fit (через Health Connect).
class _StepsSyncCard extends StatefulWidget {
  const _StepsSyncCard();
  @override
  State<_StepsSyncCard> createState() => _StepsSyncCardState();
}

class _StepsSyncCardState extends State<_StepsSyncCard> {
  bool busy = false;

  Future<void> _connect() async {
    setState(() => busy = true);
    try {
      final ok = await StepsSync.requestAccess();
      if (!mounted) return;
      if (!ok && !await StepsSync.hasAccess()) {
        if (!mounted) return;
        snack(context, 'Доступ к шагам не выдан. Его можно включить в Health Connect → Разрешения приложений → EasyLife.');
        return;
      }
      app.setStepsSync(true);
      final n = await StepsSync.sync();
      if (mounted) snack(context, n == 0 ? 'Подключено. Шагов из Google Fit пока нет.' : 'Подключено. Обновлено дней: $n.');
    } catch (e) {
      if (mounted) snack(context, '$e'.replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _refresh() async {
    setState(() => busy = true);
    try {
      if (!await StepsSync.hasAccess()) {
        app.setStepsSync(false);
        if (mounted) snack(context, 'Доступ к шагам отозван. Подключи заново.');
        return;
      }
      final n = await StepsSync.sync();
      if (mounted) snack(context, n == 0 ? 'Новых шагов нет.' : 'Обновлено дней: $n.');
    } catch (e) {
      if (mounted) snack(context, 'Не удалось обновить шаги: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    if (app.stepsSync) {
      final t = app.stepsSyncedAt;
      return Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Row(
          children: [
            const SizedBox(width: 6),
            Icon(Icons.sync, size: 16, color: look.muted),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                t == null ? 'Шаги подтягиваются из Google Fit' : 'Google Fit, обновлено в ${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}',
                style: TextStyle(fontSize: 12, color: look.muted),
              ),
            ),
            TextButton(onPressed: busy ? null : _refresh, child: Text(busy ? 'Обновляю…' : 'Обновить')),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Panel(
        onTap: busy ? null : _connect,
        child: Row(
          children: [
            Icon(Icons.directions_walk, color: look.accentFg),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Подтягивать шаги из Google Fit', style: TextStyle(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 2),
                  Text('Через Health Connect: шаги будут обновляться сами', style: TextStyle(fontSize: 12, color: look.muted)),
                ],
              ),
            ),
            if (busy) const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) else Icon(Icons.chevron_right, color: look.muted),
          ],
        ),
      ),
    );
  }
}

Future<void> showActivitySheet(BuildContext context, {required String date, Activity? activity, String? type}) {
  return showSheet<void>(context, (_) => ActivitySheet(date: date, activity: activity, type: type));
}

String _hhmm(TimeOfDay t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

/// Окно «Новая активность»: тренировка, кардио или шаги.
class ActivitySheet extends StatefulWidget {
  final String date;
  final Activity? activity;
  final String? type;
  const ActivitySheet({super.key, required this.date, this.activity, this.type});
  @override
  State<ActivitySheet> createState() => _ActivitySheetState();
}

class _ActivitySheetState extends State<ActivitySheet> {
  static const types = [Activity.workout, Activity.cardio, Activity.steps];
  late String date;
  int tab = 0;
  int intensity = 1;
  int _openedIntensity = 1; // какой была при открытии записи
  String? time;
  final titleC = TextEditingController();
  final minC = TextEditingController();
  final setsC = TextEditingController();
  final volC = TextEditingController();
  final urlC = TextEditingController();
  final stepsC = TextEditingController();
  final kcalC = TextEditingController();

  // Hevy
  String? loadingUrl; // пока не null — идёт загрузка
  HevyWorkout? hevy;
  String? hevyError;
  String? msg; // почему не сохранилось: снэкбар под окном не виден

  bool get editing => widget.activity != null;

  /// Шаги выбранного дня: в списке их нет, поэтому удаляются из этого окна.
  Activity? get _stepsRecord {
    if (types[tab] != Activity.steps) return null;
    for (final a in app.me.activities) {
      if (a.date == date && a.type == Activity.steps) return a;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    date = widget.date;
    final a = widget.activity;
    if (a != null) {
      tab = types.indexOf(a.type);
      time = a.time;
      titleC.text = a.title;
      minC.text = a.minutes == 0 ? '' : '${a.minutes}';
      setsC.text = a.sets == 0 ? '' : '${a.sets}';
      volC.text = a.volumeKg == 0 ? '' : fmtNum(a.volumeKg);
      urlC.text = a.url ?? '';
      stepsC.text = a.stepCount == 0 ? '' : '${a.stepCount}';
      if (a.kcalManual) kcalC.text = f0(a.kcal);
      if (a.type == Activity.cardio) {
        // у старой записи с калориями вручную подбирать не по чему — остаётся «Средняя»
        intensity = a.intensity ?? (a.kcalManual ? 1 : guessCardioIntensity(a.minutes, a.kcal, app.weightForCalc));
        _openedIntensity = intensity;
      }
      if (a.type == Activity.workout) {
        hevy = HevyWorkout(
          url: a.url ?? '',
          title: a.title,
          date: parseKey(a.date),
          time: a.time,
          minutes: a.minutes,
          sets: a.sets,
          volumeKg: a.volumeKg,
          exercises: a.exercises,
        );
      }
    } else {
      tab = widget.type == null ? 0 : types.indexOf(widget.type!);
      if (tab < 0) tab = 0;
      final s = app.stepsOn(date);
      if (tab == 2 && s > 0) stepsC.text = '$s';
      if (tab == 0) _pasteFromClipboard(silent: true);
    }
  }

  Future<void> _pasteFromClipboard({bool silent = false}) async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final t = data?.text ?? '';
    final url = normalizeHevyUrl(t);
    if (url == null) {
      if (!silent && mounted) {
        setState(() {
          hevyError = null;
          msg = 'В буфере обмена нет ссылки на тренировку Hevy.';
        });
      }
      return;
    }
    if (!mounted) return;
    setState(() {
      msg = null;
      urlC.text = url;
    });
    _loadHevy();
  }

  void _loadHevy() {
    msg = null;
    final url = normalizeHevyUrl(urlC.text);
    if (url == null) {
      setState(() => hevyError = 'Нужна ссылка вида https://hevy.com/workout/…');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      hevyError = null;
      hevy = null;
      loadingUrl = url;
    });
  }

  @override
  void dispose() {
    for (final c in [titleC, minC, setsC, volC, urlC, stepsC, kcalC]) {
      c.dispose();
    }
    super.dispose();
  }

  int _int(TextEditingController c) => (parseNum(c.text) ?? 0).round();

  double get _estimate {
    final w = app.weightForCalc;
    switch (types[tab]) {
      case Activity.workout:
        final h = hevy;
        return h == null ? workoutKcal(_int(minC), parseNum(volC.text) ?? 0, w) : _workoutKcal(h);
      case Activity.cardio:
        // время и интенсивность не трогали — калории записи остаются прежними
        final a = widget.activity;
        if (a != null && !a.kcalManual && _int(minC) == a.minutes && intensity == _openedIntensity) return a.kcal;
        return cardioKcal(_int(minC), intensity, w);
      default:
        return stepsKcal(_int(stepsC), w);
    }
  }

  /// Калории тренировки. У сохранённой записи они меняются, только если изменили
  /// длительность или упражнения, — и тогда считаются по весу в день тренировки.
  double _workoutKcal(HevyWorkout w) {
    final a = widget.activity;
    if (a == null || a.type != Activity.workout) return workoutKcal(w.minutes, w.volumeKg, app.weightForCalc);
    if (w.minutes == a.minutes && w.volumeKg == a.volumeKg && w.exercises.join('\n') == a.exercises.join('\n')) {
      return a.kcal;
    }
    return workoutKcal(w.minutes, w.volumeKg, weightOn(app.me, date) ?? app.weightForCalc);
  }

  Future<void> _pickDate() async {
    final r = await pickDate(context, parseKey(date), title: 'Дата активности');
    if (r != null) setState(() => date = dkey(r));
  }

  Future<void> _pickTime() async {
    final cur = time == null
        ? TimeOfDay.now()
        : TimeOfDay(hour: int.parse(time!.split(':')[0]), minute: int.parse(time!.split(':')[1]));
    final r = await showTimePicker(context: context, initialTime: cur);
    if (r != null) setState(() => time = _hhmm(r));
  }

  void _save() {
    final type = types[tab];
    final manual = parseNum(kcalC.text);
    final kcal = manual ?? _estimate;
    if (type == Activity.steps) {
      final n = _int(stepsC);
      if (n <= 0) {
        setState(() => msg = 'Впиши количество шагов.');
        return;
      }
      app.saveActivity(Activity(
        id: widget.activity?.id ?? newId(),
        date: date,
        type: type,
        title: 'Шаги',
        stepCount: n,
        kcal: kcal,
        kcalManual: manual != null,
      ));
    } else if (type == Activity.workout) {
      final w = hevy;
      if (w == null) {
        setState(() => msg = 'Вставь ссылку на тренировку и дождись загрузки.');
        return;
      }
      if (w.minutes <= 0) {
        setState(() => msg = 'Укажи длительность тренировки: нажми на «Время».');
        return;
      }
      app.saveActivity(Activity(
        id: widget.activity?.id ?? newId(),
        date: date,
        type: type,
        title: w.title,
        time: w.time,
        url: w.url.isEmpty ? null : w.url,
        minutes: w.minutes,
        sets: w.sets,
        volumeKg: w.volumeKg,
        exercises: w.exercises,
        kcal: _workoutKcal(w),
      ));
    } else {
      final m = _int(minC);
      if (m <= 0) {
        setState(() => msg = 'Впиши длительность в минутах.');
        return;
      }
      final title = titleC.text.trim();
      app.saveActivity(Activity(
        id: widget.activity?.id ?? newId(),
        date: date,
        type: type,
        title: title.isEmpty ? (type == Activity.workout ? 'Тренировка' : 'Кардио') : title,
        time: time,
        url: urlC.text.trim().isEmpty ? null : urlC.text.trim(),
        minutes: m,
        sets: type == Activity.workout ? _int(setsC) : 0,
        volumeKg: type == Activity.workout ? (parseNum(volC.text) ?? 0) : 0,
        kcal: kcal,
        kcalManual: manual != null,
        intensity: type == Activity.cardio ? intensity : null,
      ));
    }
    Navigator.pop(context);
  }

  Future<void> _delete() async {
    final a = widget.activity ?? _stepsRecord;
    if (a == null) return;
    if (await confirm(context, a.type == Activity.steps ? 'Удалить шаги за этот день?' : 'Удалить эту активность?')) {
      app.deleteActivity(a.id);
      if (mounted) Navigator.pop(context);
    }
  }

  Widget _num(TextEditingController c, String label, {required double max, String? suffix}) => TextField(
        controller: c,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly, MaxNumberFormatter(max)],
        decoration: deco(context, label, suffix: suffix),
        onChanged: (_) => setState(() => msg = null),
      );

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final type = types[tab];
    final noWeight = app.me.latestWeight == null;
    return SheetFrame(
      title: editing ? 'Активность' : (_stepsRecord != null ? 'Шаги' : 'Новая активность'),
      actions: [if (editing || _stepsRecord != null) IconButton(onPressed: _delete, icon: const Icon(Icons.delete_outline))],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!editing) ...[
            Segmented(labels: const ['Тренировка', 'Кардио', 'Шаги'], selected: tab, onChanged: (i) => setState(() {
              msg = null;
              tab = i;
            })),
            const SizedBox(height: 14),
          ],
          if (type == Activity.workout) ...[
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: urlC,
                    keyboardType: TextInputType.url,
                    decoration: deco(context, '', hint: 'Ссылка из Hevy').copyWith(
                      prefixIcon: Icon(Icons.link, color: look.muted),
                    ),
                    onSubmitted: (_) => _loadHevy(),
                    onChanged: (_) => setState(() => msg = hevyError = null),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 52,
                  height: 52,
                  child: IconButton.filledTonal(
                    onPressed: loadingUrl != null ? null : () => _pasteFromClipboard(),
                    icon: const Icon(Icons.content_paste),
                    tooltip: 'Вставить',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (loadingUrl != null)
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(color: look.card2, borderRadius: BorderRadius.circular(18)),
                child: Row(
                  children: [
                    const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5)),
                    const SizedBox(width: 14),
                    const Expanded(child: Text('Загружаю тренировку из Hevy…')),
                    HevyLoader(
                      key: ValueKey(loadingUrl),
                      url: loadingUrl!,
                      onDone: (w) {
                        if (!mounted) return;
                        setState(() {
                          loadingUrl = null;
                          hevy = w;
                          if (w.date != null) date = dkey(w.date!);
                        });
                      },
                      onError: (e) {
                        if (!mounted) return;
                        setState(() {
                          loadingUrl = null;
                          hevyError = e;
                        });
                      },
                    ),
                  ],
                ),
              )
            else if (hevy != null)
              _hevyPreview(hevy!, look)
            else
              AccentButton(label: 'Загрузить', icon: Icons.download, onPressed: _loadHevy),
            if (hevyError != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
                child: Text(hevyError!, style: TextStyle(color: errorColor(context), fontSize: 13)),
              ),
            if (hevy != null && loadingUrl == null && urlC.text.isNotEmpty && normalizeHevyUrl(urlC.text) != hevy!.url)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(onPressed: _loadHevy, icon: const Icon(Icons.refresh, size: 18), label: const Text('Загрузить эту ссылку')),
              ),
          ],
          if (type == Activity.cardio) ...[
            TextField(controller: titleC, decoration: deco(context, 'Что делал (бег, прогулка, велосипед)')),
            const SizedBox(height: 10),
            _num(minC, 'Время', max: 600, suffix: 'мин'),
            const SizedBox(height: 10),
            Segmented(labels: const ['Лёгкая', 'Средняя', 'Высокая'], selected: intensity, onChanged: (i) => setState(() => intensity = i)),
          ],
          if (type == Activity.steps) ...[
            _num(stepsC, 'Шаги за день', max: 100000),
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
              child: Text(app.stepsSync
                  ? 'Шаги приходят из Google Fit. Ручное значение заменится, когда Fit пришлёт данные за этот день.'
                  : 'За один день хранится одно значение: новая запись заменяет прежнюю.',
                  style: TextStyle(color: look.muted, fontSize: 12)),
            ),
          ],
          if (type != Activity.workout) ...[
          const SizedBox(height: 12),
          TextField(
            controller: kcalC,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [MaxNumberFormatter(10000)],
            decoration: deco(context, 'Калории, если знаешь точно', suffix: 'ккал', hint: '≈ ${f0(_estimate)} (оценка)'),
            onChanged: (_) => setState(() => msg = null),
          ),
          ],
          if (noWeight)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
              child: Text('Вес ещё не внесён: оценка калорий считается на 70 кг.', style: TextStyle(color: look.muted, fontSize: 12)),
            ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(flex: 3, child: _pill(Icons.event, relDay(parseKey(date)), _pickDate)),
              if (type == Activity.cardio) ...[
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: _pill(
                    Icons.schedule,
                    time ?? 'Время',
                    _pickTime,
                    trailing: time == null
                        ? null
                        : GestureDetector(
                            onTap: () => setState(() => time = null),
                            child: Icon(Icons.close, size: 16, color: look.muted),
                          ),
                  ),
                ),
              ],
            ],
          ),
          if (msg != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
              child: Text(msg!, style: TextStyle(color: errorColor(context), fontSize: 13)),
            ),
          const SizedBox(height: 18),
          AccentButton(
            label: editing || _stepsRecord != null ? 'Сохранить' : (type == Activity.workout ? 'Добавить тренировку' : 'Добавить'),
            onPressed: type == Activity.workout && (hevy == null || loadingUrl != null) ? null : _save,
          ),
        ],
      ),
    );
  }

  HevyWorkout _copyHevy(HevyWorkout w, {int? minutes, String? time, bool clearTime = false}) => HevyWorkout(
        url: w.url,
        title: w.title,
        date: w.date,
        time: clearTime ? null : (time ?? w.time),
        minutes: minutes ?? w.minutes,
        sets: w.sets,
        volumeKg: w.volumeKg,
        exercises: w.exercises,
      );

  Future<void> _editDuration() async {
    final w = hevy;
    if (w == null) return;
    final hC = TextEditingController(text: w.minutes == 0 ? '' : '${w.minutes ~/ 60}');
    final mC = TextEditingController(text: w.minutes == 0 ? '' : '${w.minutes % 60}');
    final ok = await showAppDialog<bool>(
      context,
      icon: Icons.timer_outlined,
      title: 'Длительность',
      body: (ctx) => Row(
        children: [
          Expanded(child: TextField(controller: hC, autofocus: true, keyboardType: TextInputType.number, decoration: deco(ctx, 'Часы', suffix: 'ч'))),
          const SizedBox(width: 8),
          Expanded(child: TextField(controller: mC, keyboardType: TextInputType.number, decoration: deco(ctx, 'Минуты', suffix: 'мин'))),
        ],
      ),
      actions: const [DlgAction('Отмена', false), DlgAction('Сохранить', true, kind: DlgKind.primary)],
    );
    if (ok != true || !mounted) return;
    final total = (parseNum(hC.text) ?? 0).round() * 60 + (parseNum(mC.text) ?? 0).round();
    if (total <= 0 || total > 600) {
      setState(() => msg = 'Впиши длительность от 1 минуты до 10 часов.');
      return;
    }
    setState(() {
      msg = null;
      hevy = _copyHevy(w, minutes: total);
    });
  }

  Future<void> _editStart() async {
    final w = hevy;
    if (w == null) return;
    final t = w.time;
    final cur = t == null ? TimeOfDay.now() : TimeOfDay(hour: int.parse(t.split(':')[0]), minute: int.parse(t.split(':')[1]));
    final r = await showTimePicker(context: context, initialTime: cur, helpText: 'Начало тренировки');
    if (r != null && mounted) setState(() => hevy = _copyHevy(w, time: _hhmm(r)));
  }

  Widget _hevyPreview(HevyWorkout w, Look look) {
    Widget stat(String label, String value, {VoidCallback? onTap}) => Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Flexible(child: oneLine(label, TextStyle(color: look.muted, fontSize: 13))),
                    if (onTap != null) ...[const SizedBox(width: 3), Icon(Icons.edit_outlined, size: 13, color: look.accentFg)],
                  ],
                ),
                const SizedBox(height: 2),
                oneLine(value, TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: onTap != null && value == '—' ? look.accentFg : null)),
              ],
            ),
          ),
        );
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: look.card2, borderRadius: BorderRadius.circular(18)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.check_circle, size: 18, color: look.accentFg),
              const SizedBox(width: 8),
              Expanded(
                child: Text(w.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
              ),
              GestureDetector(
                onTap: _editStart,
                child: Row(
                  children: [
                    Icon(Icons.schedule, size: 15, color: look.muted),
                    const SizedBox(width: 3),
                    Text(w.time ?? 'начало', style: TextStyle(color: w.time == null ? look.accentFg : look.muted)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(children: [
            stat('Время', w.minutes == 0 ? '—' : fmtDur(w.minutes), onTap: _editDuration),
            stat('Подходы', '${w.sets}'),
            stat('Объём', w.volumeKg > 0 ? '${thousands(w.volumeKg)} кг' : '—'),
          ]),
          if (w.exercises.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              '${w.exercises.length} ${plural(w.exercises.length, 'упражнение', 'упражнения', 'упражнений')}: ${w.exercises.join(', ')}',
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: look.muted, fontSize: 13, height: 1.35),
            ),
          ],
          const SizedBox(height: 6),
          Text('Нажми на время или начало, чтобы поправить.', style: TextStyle(color: look.muted, fontSize: 12)),
          const SizedBox(height: 2),
          Text(w.minutes == 0
                  ? 'Укажи длительность, чтобы посчитать калории'
                  : '≈ ${f0(_workoutKcal(w))} ккал (по весу, длительности и тоннажу)',
              style: TextStyle(color: look.muted, fontSize: 12)),
        ],
      ),
    );
  }

  Widget _pill(IconData icon, String text, VoidCallback onTap, {Widget? trailing}) {
    final look = Look.of(context);
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 50,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          border: Border.all(color: look.muted.withAlpha(110)),
          borderRadius: BorderRadius.circular(25),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 18, color: look.muted),
            const SizedBox(width: 6),
            Flexible(child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis)),
            if (trailing != null) ...[const SizedBox(width: 6), trailing],
          ],
        ),
      ),
    );
  }
}
