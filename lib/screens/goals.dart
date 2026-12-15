import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../goalcalc.dart';
import '../models.dart';
import '../state.dart';
import '../ui.dart';

void openGoals(BuildContext context) {
  Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const GoalsScreen()));
}

AppBar plainBar(BuildContext context, String title) {
  final look = Look.of(context);
  return AppBar(
    title: Text(title, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w600)),
    backgroundColor: look.bg,
    elevation: 0,
    scrolledUnderElevation: 0,
    surfaceTintColor: Colors.transparent,
  );
}

String _date(DateTime d) => DateFormat('d MMMM yyyy', 'ru').format(d);
String _short(String key) => DateFormat('d MMM yyyy', 'ru').format(parseKey(key));

IconData goalTypeIcon(String type) => switch (type) {
      GoalType.gain => Icons.fitness_center,
      GoalType.deficit => Icons.trending_down,
      GoalType.dry => Icons.local_fire_department_outlined,
      GoalType.maintain => Icons.balance,
      GoalType.recomp => Icons.autorenew,
      GoalType.manual => Icons.tune,
      _ => Icons.track_changes,
    };

const _typeHints = {
  GoalType.gain: 'Вес растёт за счёт мышц',
  GoalType.deficit: 'Снизить вес',
  GoalType.dry: 'Минус жир, мышцы остаются',
  GoalType.maintain: 'Держать нынешний вес',
  GoalType.recomp: 'Больше мышц, меньше жира, вес тот же',
  GoalType.manual: 'Свои калории и БЖУ',
};

const _levelLabels = ['Начинающий', 'Опытный', 'Профи'];
const _levelHints = ['до 1 года регулярных силовых', '1–5 лет регулярных силовых', 'больше 5 лет регулярных силовых'];

// ---------------------------------------------------------------------------
// Экран «Цели»
// ---------------------------------------------------------------------------

class GoalsScreen extends StatelessWidget {
  const GoalsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        final p = app.me;
        final look = Look.of(context);
        final plan = p.plan;
        final type = p.goalType;
        final calc = type.isNotEmpty && type != GoalType.manual; // цель считается приложением
        final String sub;
        if (type.isEmpty) {
          sub = 'Выбери цель — КБЖУ посчитается по росту, весу и активности.';
        } else if (goalNeedsPlan(type) && plan != null) {
          sub = '${fmtNum(plan.startKg)} → ${fmtNum(plan.targetKg)} кг к ${_date(parseKey(plan.targetDate))}';
        } else if (type == GoalType.manual) {
          sub = 'Свои калории и БЖУ';
        } else {
          sub = 'Без целевого веса';
        }
        return Scaffold(
          appBar: plainBar(context, 'Цели'),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
            children: [
              Panel(
                onTap: () => showWeightGoalSheet(context),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(color: look.card2, borderRadius: BorderRadius.circular(12)),
                      child: Icon(goalTypeIcon(type), color: look.accentFg, size: 22),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(goalLabel(p), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                          const SizedBox(height: 2),
                          Text(sub, style: TextStyle(color: look.muted, height: 1.35)),
                        ],
                      ),
                    ),
                    Icon(Icons.chevron_right, color: look.muted),
                  ],
                ),
              ),
              if (calc) ...[
                const SizedBox(height: 10),
                Panel(
                  child: Column(
                    children: [
                      if (goalNeedsPlan(type))
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text('Автоподстройка'),
                                  Text('Раз в 2 недели сверяет вес с планом и предлагает поправку',
                                      style: TextStyle(color: look.muted, fontSize: 12, height: 1.3)),
                                ],
                              ),
                            ),
                            AccentSwitch(
                              value: p.autoGoal,
                              onChanged: (v) {
                                p.autoGoal = v;
                                app.commit();
                              },
                            ),
                          ],
                        ),
                      Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            onPressed: () {
                              final missing = <String>[];
                              final r = computeGoal(p, missing: missing);
                              if (r == null) {
                                snack(context, 'Для расчёта нужно: ${missing.join(', ')}.');
                              } else {
                                app.recalcGoalNow();
                                snack(context, 'Цель пересчитана: ${f0(r.macros.kcal)} ккал.');
                              }
                            },
                            icon: const Icon(Icons.refresh, size: 20),
                            label: const Text('Пересчитать сейчас'),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
              const SectionTitle('Цели на день'),
              if (p.goals.isEmpty)
                const Empty('Целей пока нет. Нажми «Добавить цель».')
              else
                for (final g in p.goals.reversed)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Dismissible(
                      key: ValueKey('g-${g.from}'),
                      direction: DismissDirection.endToStart,
                      background: deleteBackground(),
                      confirmDismiss: (_) => confirm(context, 'Удалить эту цель?'),
                      onDismissed: (_) => app.deleteGoal(g.from),
                      child: Panel(
                        onTap: () => showManualGoalSheet(context, goal: g),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Text('с ${_date(parseKey(g.from))}', style: const TextStyle(fontWeight: FontWeight.w600)),
                                      if (g.auto) ...[
                                        const SizedBox(width: 8),
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                          decoration: BoxDecoration(
                                              color: look.accent.withAlpha(look.dark ? 40 : 70), borderRadius: BorderRadius.circular(8)),
                                          child: Text('авто', style: TextStyle(fontSize: 12, color: look.accentFg)),
                                        ),
                                      ],
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '${f0(g.macros.kcal)} ккал · Б ${f0(g.macros.p)} · Ж ${f0(g.macros.f)} · У ${f0(g.macros.c)}',
                                    style: TextStyle(color: look.muted),
                                  ),
                                ],
                              ),
                            ),
                            Icon(Icons.edit_outlined, size: 18, color: look.muted),
                          ],
                        ),
                      ),
                    ),
                  ),
              if (p.goalHistory.isNotEmpty) ...[
                const SectionTitle('Прошлые цели'),
                for (final h in p.goalHistory.reversed)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Panel(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                      child: Row(
                        children: [
                          Icon(goalTypeIcon(h.type), size: 20, color: look.muted),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(goalTypeLabel(h.type), style: const TextStyle(fontWeight: FontWeight.w600)),
                                Text(
                                  '${_short(h.start)} – ${_short(h.end)}'
                                  '${h.startKg != null && h.endKg != null ? ' · ${fmtNum(h.startKg!)} → ${fmtNum(h.endKg!)} кг' : ''}'
                                  '${h.targetKg != null ? ' из ${fmtNum(h.targetKg!)}' : ''}',
                                  style: TextStyle(color: look.muted, fontSize: 13),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
              const SectionTitle('Активность'),
              Panel(
                onTap: () => showActivityGoalSheet(context),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Шаги ${thousands(p.stepGoal)} · ${p.activeKcalGoal} ккал · ${p.activeMinGoal} мин в день',
                        style: TextStyle(color: look.muted),
                      ),
                    ),
                    Icon(Icons.edit_outlined, size: 18, color: look.muted),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              AccentButton(label: 'Добавить цель', icon: Icons.add, onPressed: () => showAddGoalChooser(context)),
            ],
          ),
        );
      },
    );
  }
}

Future<void> showAddGoalChooser(BuildContext context) {
  return showSheet<void>(
    context,
    (ctx) => SheetFrame(
      title: 'Добавить цель',
      child: Column(
        children: [
          ListTile(
            leading: const Icon(Icons.track_changes),
            title: const Text('Цель'),
            subtitle: const Text('Набор, дефицит, сушка и другие, КБЖУ считается само'),
            onTap: () {
              Navigator.pop(ctx);
              showWeightGoalSheet(context);
            },
          ),
          ListTile(
            leading: const Icon(Icons.tune),
            title: const Text('Свои значения КБЖУ'),
            subtitle: const Text('Вписать норму калорий и БЖУ вручную'),
            onTap: () {
              Navigator.pop(ctx);
              showManualGoalSheet(context, markManual: true);
            },
          ),
          ListTile(
            leading: const Icon(Icons.directions_walk),
            title: const Text('Активность'),
            subtitle: const Text('Шаги, калории и время тренировок в день'),
            onTap: () {
              Navigator.pop(ctx);
              showActivityGoalSheet(context);
            },
          ),
        ],
      ),
    ),
  );
}

// ---------------------------------------------------------------------------
// Настройка цели: выбор → настройка → итог
// ---------------------------------------------------------------------------

/// Открывает настройку цели (выбор типа, вес и срок, итог с правкой).
/// [extend] — «Продлить»: сразу настройка текущей цели.
Future<void> showWeightGoalSheet(BuildContext context, {bool extend = false}) =>
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => GoalSetupScreen(extend: extend)));

class GoalSetupScreen extends StatefulWidget {
  final bool extend;
  const GoalSetupScreen({super.key, this.extend = false});
  @override
  State<GoalSetupScreen> createState() => _GoalSetupScreenState();
}

class _GoalSetupScreenState extends State<GoalSetupScreen> {
  int step = 0; // 0 — выбор, 1 — настройка, 2 — итог
  String type = '';
  final targetC = TextEditingController();
  late DateTime date;
  late DateTime setupDate; // дата из настройки — «рекомендуемый» темп
  String level = TrainingLevel.beginner;
  bool auto = true;
  double? protein, fat; // свои значения; null — рекомендуемые

  DateTime get today => dayOnly(DateTime.now());

  @override
  void initState() {
    super.initState();
    final p = app.me;
    final plan = p.plan;
    type = p.goalType == GoalType.manual ? '' : p.goalType;
    date = plan == null ? today.add(const Duration(days: 120)) : parseKey(plan.targetDate);
    if (!date.isAfter(today)) date = today.add(const Duration(days: 30));
    setupDate = date;
    if (plan != null) targetC.text = fmtNum(plan.targetKg);
    level = p.trainingLevel;
    auto = !goalNeedsPlan(p.goalType) || p.autoGoal; // по умолчанию включена
    protein = p.proteinPerKg;
    fat = p.fatShare;
    if (widget.extend && type.isNotEmpty) step = 1;
  }

  @override
  void dispose() {
    targetC.dispose();
    super.dispose();
  }

  WeightPoint? get cur => app.me.latestWeight;
  double? get target => parseNum(targetC.text);

  /// Ошибка целевого веса или null, если всё верно.
  String? get targetError {
    final t = target, c = cur;
    if (t == null || c == null) return null;
    if (t < minKg || t > maxKg) return 'Вес от ${minKg.round()} до ${maxKg.round()} кг';
    if (type == GoalType.gain && t <= c.kg) return 'Для набора цель должна быть выше текущего веса';
    if (type == GoalType.deficit && t >= c.kg) return 'Для дефицита цель должна быть ниже текущего веса';
    if (type == GoalType.dry && t >= c.kg) return 'Для сушки цель должна быть ниже текущего веса';
    return null;
  }

  bool get setupOk {
    if (cur == null) return false;
    if (!goalNeedsPlan(type)) return true;
    return target != null && targetError == null && date.isAfter(today);
  }

  WeightPlan? get plan {
    final c = cur, t = target;
    if (!goalNeedsPlan(type) || c == null || t == null) return null;
    return WeightPlan(startDate: c.date, startKg: c.kg, targetDate: dkey(date), targetKg: t);
  }

  GoalOptions get opts => GoalOptions(level: level, protein: protein, fat: fat);

  Future<void> _choose(String t) async {
    HapticFeedback.selectionClick();
    if (t == GoalType.manual) {
      final ok = await showManualGoalSheet(context, markManual: true);
      if (ok && mounted) Navigator.pop(context);
      return;
    }
    setState(() {
      type = t;
      step = 1;
    });
  }

  @override
  Widget build(BuildContext context) {
    final title = switch (step) { 0 => 'Какая цель?', 1 => goalTypeLabel(type), _ => 'Итог' };
    return PopScope(
      canPop: step == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => step--);
      },
      child: Scaffold(
        appBar: plainBar(context, title),
        body: ListenableBuilder(
          listenable: app,
          builder: (context, _) => switch (step) { 0 => _chooser(context), 1 => _setup(context), _ => _summary(context) },
        ),
      ),
    );
  }

  // ---------- выбор ----------

  Widget _chooser(BuildContext context) {
    final look = Look.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
      children: [
        for (final t in GoalType.all)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Material(
              color: look.card,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
                side: t == app.me.goalType ? BorderSide(color: look.accent, width: 2) : BorderSide.none,
              ),
              child: InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: () => _choose(t),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
                  child: Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(color: look.card2, borderRadius: BorderRadius.circular(12)),
                        child: Icon(goalTypeIcon(t), color: look.accentFg, size: 22),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(goalTypeLabel(t) == 'Свои значения' ? 'Вручную' : goalTypeLabel(t),
                                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                            const SizedBox(height: 2),
                            Text(_typeHints[t]!, style: TextStyle(color: look.muted, fontSize: 13)),
                          ],
                        ),
                      ),
                      Icon(Icons.chevron_right, color: look.muted),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  // ---------- настройка ----------

  Widget _setup(BuildContext context) {
    final look = Look.of(context);
    final c = cur;
    if (c == null) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
        children: [
          Text('Сначала внеси текущий вес на вкладке «Вес»: от него считается цель.',
              style: TextStyle(color: look.muted, height: 1.4)),
          const SizedBox(height: 16),
          AccentButton(label: 'Понятно', onPressed: () => Navigator.pop(context)),
        ],
      );
    }
    final err = targetError;
    final levelIdx = TrainingLevel.all.indexOf(level).clamp(0, 2);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
          child: Text('Сейчас ${fmtNum(c.kg)} кг (${DateFormat('d MMM', 'ru').format(parseKey(c.date))})',
              style: TextStyle(color: look.muted)),
        ),
        if (goalNeedsPlan(type)) ...[
          TextField(
            controller: targetC,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: deco(context, 'Целевой вес', suffix: 'кг'),
            onChanged: (_) => setState(() {}),
          ),
          if (err != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 6, 6, 0),
              child: Text(err, style: TextStyle(color: errorColor(context), fontSize: 13)),
            ),
          const SizedBox(height: 10),
          Material(
            color: look.card2,
            borderRadius: BorderRadius.circular(16),
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () async {
                final r = await pickDate(context, date, first: today.add(const Duration(days: 1)), title: 'Дата цели');
                if (r != null) setState(() => date = dayOnly(r));
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('К дате', style: TextStyle(color: look.muted, fontSize: 12)),
                          const SizedBox(height: 2),
                          Text(_date(date), style: const TextStyle(fontSize: 16)),
                        ],
                      ),
                    ),
                    Icon(Icons.calendar_today_outlined, size: 20, color: look.muted),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
        ],
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
          child: Text('Стаж силовых тренировок', style: TextStyle(color: look.muted, fontSize: 13)),
        ),
        Segmented(
          labels: _levelLabels,
          selected: levelIdx,
          onChanged: (i) => setState(() => level = TrainingLevel.all[i]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 6, 6, 0),
          child: Text(_levelHints[levelIdx], style: TextStyle(color: look.muted, fontSize: 12)),
        ),
        if (goalNeedsPlan(type)) ...[
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Автоподстройка'),
                    Text('Раз в 2 недели сверяет вес с планом и предлагает поправку',
                        style: TextStyle(color: look.muted, fontSize: 12, height: 1.3)),
                  ],
                ),
              ),
              AccentSwitch(value: auto, onChanged: (v) => setState(() => auto = v)),
            ],
          ),
        ],
        const SizedBox(height: 16),
        AccentButton(
          label: 'Дальше',
          onPressed: setupOk
              ? () {
                  FocusScope.of(context).unfocus();
                  setState(() {
                    setupDate = date;
                    step = 2;
                  });
                }
              : null,
        ),
        if (app.me.goalType.isNotEmpty)
          TextButton(
            onPressed: () async {
              if (await confirm(context, 'Убрать цель? Уже созданные цели на день останутся.', ok: 'Убрать')) {
                app.clearGoal();
                if (context.mounted) Navigator.pop(context);
              }
            },
            child: const Text('Убрать цель'),
          ),
      ],
    );
  }

  // ---------- итог ----------

  Widget _summary(BuildContext context) {
    final look = Look.of(context);
    final p = app.me;
    final missing = <String>[];
    // как при сохранении: у новой цели прежние поправки сбрасываются
    final edit = editsCurrentGoal(p, type, extend: widget.extend);
    final res = computeGoal(p, plan: plan, type: type, opts: opts, missing: missing, correction: edit ? null : 0);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
      children: [
        if (res == null)
          Panel(
            child: Text(
              'Чтобы посчитать КБЖУ, заполни в профиле: ${missing.join(', ')}. Цель сохранится и так.',
              style: const TextStyle(color: MC.over, height: 1.4),
            ),
          )
        else ...[
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Цель на день', style: TextStyle(color: look.muted, fontSize: 13)),
                const SizedBox(height: 4),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(f0(res.macros.kcal), style: TextStyle(fontSize: 40, fontWeight: FontWeight.w700, color: look.accentFg)),
                    const SizedBox(width: 6),
                    Text('ккал', style: TextStyle(fontSize: 18, color: look.accentFg)),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    _macroBox(look, f0(res.macros.p), 'белок, г', look.prot),
                    const SizedBox(width: 8),
                    _macroBox(look, f0(res.macros.f), 'жиры, г', look.fat),
                    const SizedBox(width: 8),
                    _macroBox(look, f0(res.macros.c), 'углеводы, г', look.carb),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  'Поддержание ≈ ${f0(res.maintenance)} ккал'
                  '${res.hasActivityData ? ' (шаги и тренировки за 14 дней)' : ' (активность не внесена, взята лёгкая)'}'
                  '${res.adjustKcal.abs() >= 0.5 ? ', ${signedN(res.adjustKcal)} ккал на цель' : ''}. '
                  'Калории округлены вверх до 100, белок до 5 г, углеводы до 10 г.',
                  style: TextStyle(color: look.muted, fontSize: 12, height: 1.35),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Panel(
            padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
            child: Column(
              children: [
                _editRow(look, 'Белок', '${fmtNum(res.proteinPerKg)} г на кг', () => _editProtein(res)),
                _editRow(look, 'Жиры', '${(res.fatShare * 100).round()}% калорий', () => _editFat(res)),
                if (goalNeedsPlan(type) && res.rateKgWeek != 0)
                  _editRow(look, 'Темп', '${signedN(res.rateKgWeek, d: 2)} кг в неделю', () => _editRate(res)),
              ],
            ),
          ),
          if (res.warning != null) ...[
            const SizedBox(height: 10),
            Text(res.warning!, style: TextStyle(color: errorColor(context), fontSize: 13, height: 1.35)),
            if (res.suggestedDate != null)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () => setState(() => date = setupDate = res.suggestedDate!),
                  child: Text('Поставить срок ${DateFormat('d MMM yyyy', 'ru').format(res.suggestedDate!)}'),
                ),
              ),
          ],
          for (final n in res.notes)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(n, style: TextStyle(color: errorColor(context), fontSize: 13, height: 1.35)),
            ),
        ],
        const SizedBox(height: 18),
        AccentButton(
          label: 'Сохранить цель',
          onPressed: () {
            app.setGoal(type: type, plan: plan, level: level, protein: protein, fat: fat, auto: auto, extend: widget.extend);
            Navigator.pop(context);
          },
        ),
      ],
    );
  }

  Widget _macroBox(Look look, String v, String label, Color color) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(color: look.card2, borderRadius: BorderRadius.circular(14)),
          child: Column(
            children: [
              Text(v, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: color)),
              Text(label, style: TextStyle(fontSize: 11, color: look.muted)),
            ],
          ),
        ),
      );

  Widget _editRow(Look look, String name, String value, VoidCallback onTap) => Row(
        children: [
          Expanded(
            child: Text.rich(TextSpan(children: [
              TextSpan(text: '$name  ', style: const TextStyle(fontSize: 15)),
              TextSpan(text: value, style: TextStyle(fontSize: 14, color: look.muted)),
            ])),
          ),
          TextButton(
            onPressed: onTap,
            style: TextButton.styleFrom(foregroundColor: look.accentFg),
            child: const Text('изменить'),
          ),
        ],
      );

  double get _refKg => macroRefKg(cur!.kg, app.me.heightCm ?? 170);

  Future<void> _editProtein(GoalResult res) async {
    final rec = proteinPerKgFor[res.type]!;
    final ref = _refKg;
    final v = await showSheet<double>(
      context,
      (_) => _SliderSheet(
        title: 'Белок',
        value: res.proteinPerKg,
        min: 1.2,
        max: 3.0,
        divisions: 18,
        recommended: rec,
        big: (v) => fmtNum(v),
        sub: (v) => 'г на кг · ${f0(v * ref)} г',
        note: (v) => 'Рекомендуемый для цели «${goalTypeLabel(res.type)}»: ${fmtNum(rec)}',
      ),
    );
    if (v != null && mounted) setState(() => protein = (v - rec).abs() < 1e-6 ? null : v);
  }

  Future<void> _editFat(GoalResult res) async {
    final rec = fatShareFor[res.type]!;
    final ref = _refKg;
    final kcal = res.macros.kcal, protG = res.macros.p;
    double grams(double share) => math.max(kcal * share / 9, minFatPerKg * ref);
    final v = await showSheet<double>(
      context,
      (_) => _SliderSheet(
        title: 'Жиры',
        value: res.fatShare.clamp(0.20, 0.35).toDouble(),
        min: 0.20,
        max: 0.35,
        divisions: 15,
        recommended: rec,
        big: (v) => '${(v * 100).round()}%',
        sub: (v) => 'калорий · ${f0(grams(v))} г',
        note: (v) => 'Углеводы: ${f0(math.max(0, (kcal - 4 * protG - 9 * grams(v)) / 4))} г. '
            'Не меньше ${fmtNum(minFatPerKg)} г на кг (${f0(minFatPerKg * ref)} г).',
      ),
    );
    if (v != null && mounted) setState(() => fat = (v - rec).abs() < 1e-6 ? null : v);
  }

  Future<void> _editRate(GoalResult res) async {
    final c = cur!, t = target!;
    final diff = t - c.kg;
    final cap = rateCap(type, level, c.kg).abs();
    final minRate = math.min(0.05, cap / 2);
    double rateFor(DateTime d) => diff.abs() / (math.max(d.difference(today).inDays, 1) / 7);
    DateTime dateFor(double rate) => today.add(Duration(days: (diff.abs() / rate * 7).ceil()));
    final rec = rateFor(setupDate).clamp(minRate, cap).toDouble();
    final sign = diff > 0 ? '+' : '−';
    final up = diff > 0;
    final v = await showSheet<double>(
      context,
      (_) => _SliderSheet(
        title: 'Темп',
        value: res.rateKgWeek.abs().clamp(minRate, cap).toDouble(),
        min: minRate,
        max: cap,
        divisions: math.max(1, ((cap - minRate) / 0.01).round()),
        recommended: rec,
        big: (v) => '$sign${v.toStringAsFixed(2)}',
        sub: (v) => 'кг в неделю · ${fmtNum(t)} кг к ${_date(dateFor(v))}',
        note: (v) => up
            ? 'Быстрее нельзя: при твоём стаже мышцы растут не больше ${cap.toStringAsFixed(2)} кг в неделю, лишнее уйдёт в жир.'
            : 'Быстрее нельзя: ${type == GoalType.dry ? 'на сушке больше 0,5%' : 'больше 1%'} веса в неделю — и мышцы начнут теряться.',
      ),
    );
    if (v != null && mounted) setState(() => date = dateFor(v));
  }
}

/// Нижнее окно с ползунком: значение, пояснение, «Вернуть рекомендуемое» и «Готово».
class _SliderSheet extends StatefulWidget {
  final String title;
  final double value, min, max, recommended;
  final int divisions;
  final String Function(double) big, sub, note;
  const _SliderSheet({
    required this.title,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.recommended,
    required this.big,
    required this.sub,
    required this.note,
  });
  @override
  State<_SliderSheet> createState() => _SliderSheetState();
}

class _SliderSheetState extends State<_SliderSheet> {
  late double v = widget.value.clamp(widget.min, widget.max).toDouble();

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return SheetFrame(
      title: widget.title,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(widget.big(v), style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w700)),
              const SizedBox(width: 8),
              Expanded(child: Text(widget.sub(v), style: TextStyle(color: look.muted))),
            ],
          ),
          const SizedBox(height: 8),
          Slider(
            value: v,
            min: widget.min,
            max: widget.max,
            divisions: widget.divisions,
            activeColor: look.accent,
            inactiveColor: look.card2,
            thumbColor: look.accent,
            onChanged: (x) {
              HapticFeedback.selectionClick();
              setState(() => v = x);
            },
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: [
                Text(widget.big(widget.min), style: TextStyle(color: look.muted, fontSize: 12)),
                const Spacer(),
                Text(widget.big(widget.max), style: TextStyle(color: look.muted, fontSize: 12)),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Text(widget.note(v), style: TextStyle(color: look.muted, fontSize: 13, height: 1.35)),
          const SizedBox(height: 16),
          PillButton(
            label: 'Вернуть рекомендуемое',
            onTap: () => setState(() => v = widget.recommended.clamp(widget.min, widget.max).toDouble()),
          ),
          const SizedBox(height: 10),
          AccentButton(label: 'Готово', onPressed: () => Navigator.pop(context, v)),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Карточки на «Питании»: автоподстройка и напоминание рекомпозиции
// ---------------------------------------------------------------------------

/// Показываются только на сегодняшнем дне. Сами следят за app (не const-ловушка).
class GoalCards extends StatelessWidget {
  /// День страницы, на которой стоят карточки.
  final String date;
  const GoalCards({super.key, required this.date});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        if (date != dkey(DateTime.now())) return const SizedBox.shrink();
        final offer = app.adjustSuggestion;
        final recomp = app.recompDue;
        if (offer == null && !recomp) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (offer != null)
              _GoalCard(
                icon: Icons.tune,
                title: offer.text,
                sub: 'Новая цель: ${f0(offer.newKcal)} ккал (было ${f0(offer.oldKcal)})',
                main: 'Принять',
                onMain: () {
                  HapticFeedback.lightImpact();
                  app.acceptAdjust(offer);
                  snack(context, 'Цель на день: ${f0(offer.newKcal)} ккал');
                },
                second: 'Не сейчас',
                onSecond: app.snoozeAdjust,
              ),
            if (recomp)
              _GoalCard(
                icon: Icons.autorenew,
                title: '4 недели рекомпозиции',
                sub: 'Сравни фото в Фотодневнике и рабочие веса на тренировках.',
                main: 'Понятно',
                onMain: app.recompReminded,
              ),
          ],
        );
      },
    );
  }
}

class _GoalCard extends StatelessWidget {
  final IconData icon;
  final String title, sub, main;
  final String? second;
  final VoidCallback onMain;
  final VoidCallback? onSecond;
  const _GoalCard({
    required this.icon,
    required this.title,
    required this.sub,
    required this.main,
    required this.onMain,
    this.second,
    this.onSecond,
  });

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    Widget btn(String t, VoidCallback onTap, bool primary) => Expanded(
          child: Material(
            color: primary ? look.accent : look.card2,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Text(t,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontWeight: FontWeight.w600, color: primary ? look.onAccent : look.text)),
              ),
            ),
          ),
        );
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
        decoration: BoxDecoration(
          color: look.card,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: look.accent.withAlpha(90)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, color: look.accentFg, size: 22),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, height: 1.3)),
                      const SizedBox(height: 2),
                      Text(sub, style: TextStyle(color: look.muted, fontSize: 13, height: 1.3)),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                btn(main, onMain, true),
                if (second != null) ...[const SizedBox(width: 8), btn(second!, onSecond ?? () {}, false)],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// «Срок цели закончился»
// ---------------------------------------------------------------------------

/// Показывается один раз на следующий день после даты цели.
Future<void> showGoalEndSheet(BuildContext context) async {
  final p = app.me, plan = p.plan;
  if (plan == null) return;
  app.markGoalEndShown();
  final cur = p.latestWeight?.kg;
  final action = await showSheet<String>(
    context,
    (ctx) => SheetFrame(
      title: 'Срок цели закончился',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(goalTypeLabel(p.goalType), style: TextStyle(color: Look.of(ctx).muted)),
          const SizedBox(height: 4),
          Text(
            '${fmtNum(plan.startKg)} → ${cur == null ? '—' : fmtNum(cur)} кг из ${fmtNum(plan.targetKg)}',
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 18),
          AccentButton(label: 'Продлить', onPressed: () => Navigator.pop(ctx, 'extend')),
          const SizedBox(height: 10),
          PillButton(label: 'Перейти на поддержание', onTap: () => Navigator.pop(ctx, 'maintain')),
          const SizedBox(height: 10),
          PillButton(label: 'Новая цель', onTap: () => Navigator.pop(ctx, 'new')),
        ],
      ),
    ),
  );
  if (!context.mounted) return;
  switch (action) {
    case 'extend':
      await showWeightGoalSheet(context, extend: true);
    case 'maintain':
      app.setGoal(type: GoalType.maintain, level: p.trainingLevel, auto: false);
      snack(context, 'Цель: поддержание');
    case 'new':
      await showWeightGoalSheet(context);
  }
}

// ---------------------------------------------------------------------------
// Свои значения КБЖУ
// ---------------------------------------------------------------------------

/// Окно своих КБЖУ. true — сохранено. [markManual] — выбрана цель «Вручную».
Future<bool> showManualGoalSheet(BuildContext context, {Goal? goal, bool markManual = false}) async =>
    await showSheet<bool>(context, (_) => ManualGoalSheet(goal: goal, markManual: markManual)) == true;

class ManualGoalSheet extends StatefulWidget {
  final Goal? goal;
  final bool markManual;
  const ManualGoalSheet({super.key, this.goal, this.markManual = false});
  @override
  State<ManualGoalSheet> createState() => _ManualGoalSheetState();
}

class _ManualGoalSheetState extends State<ManualGoalSheet> {
  late DateTime from;
  final k = TextEditingController();
  final p = TextEditingController();
  final f = TextEditingController();
  final c = TextEditingController();

  @override
  void initState() {
    super.initState();
    final g = widget.goal;
    from = g == null ? dayOnly(DateTime.now()) : parseKey(g.from);
    if (g != null) {
      k.text = f0(g.macros.kcal);
      p.text = fmtNum(g.macros.p);
      f.text = fmtNum(g.macros.f);
      c.text = fmtNum(g.macros.c);
    }
  }

  @override
  void dispose() {
    for (final x in [k, p, f, c]) {
      x.dispose();
    }
    super.dispose();
  }

  Widget _field(TextEditingController ctrl, String label, String suffix, double max) => Expanded(
        child: TextField(
          controller: ctrl,
          inputFormatters: [MaxNumberFormatter(max)],
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: deco(context, label, suffix: suffix),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return SheetFrame(
      title: widget.goal == null ? 'Свои значения' : 'Цель на день',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GestureDetector(
            onTap: () async {
              final r = await pickDate(context, from, title: 'Начало действия');
              if (r != null) setState(() => from = dayOnly(r));
            },
            child: Container(
              height: 50,
              decoration: BoxDecoration(border: Border.all(color: look.muted.withAlpha(110)), borderRadius: BorderRadius.circular(25)),
              alignment: Alignment.center,
              child: Text('Действует с ${_date(from)}'),
            ),
          ),
          const SizedBox(height: 12),
          Row(children: [_field(k, 'Калории', 'ккал', 10000), const SizedBox(width: 8), _field(p, 'Белки', 'г', 1000)]),
          const SizedBox(height: 8),
          Row(children: [_field(f, 'Жиры', 'г', 1000), const SizedBox(width: 8), _field(c, 'Углеводы', 'г', 1000)]),
          const SizedBox(height: 18),
          AccentButton(
            label: 'Сохранить',
            onPressed: () {
              final kk = parseNum(k.text);
              if (kk == null || kk <= 0) {
                snack(context, 'Впиши калории.');
                return;
              }
              final old = widget.goal;
              final nf = dkey(from);
              if (old != null && old.from != nf) app.deleteGoal(old.from);
              app.upsertGoal(Goal(nf, Macros(kk, parseNum(p.text) ?? 0, parseNum(f.text) ?? 0, parseNum(c.text) ?? 0)));
              if (widget.markManual) app.setManualGoalType();
              Navigator.pop(context, true);
            },
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Цели по активности
// ---------------------------------------------------------------------------

Future<void> showActivityGoalSheet(BuildContext context) => showSheet<void>(context, (_) => const ActivityGoalSheet());

class ActivityGoalSheet extends StatefulWidget {
  const ActivityGoalSheet({super.key});
  @override
  State<ActivityGoalSheet> createState() => _ActivityGoalSheetState();
}

class _ActivityGoalSheetState extends State<ActivityGoalSheet> {
  late final steps = TextEditingController(text: '${app.me.stepGoal}');
  late final kcal = TextEditingController(text: '${app.me.activeKcalGoal}');
  late final mins = TextEditingController(text: '${app.me.activeMinGoal}');

  @override
  void dispose() {
    steps.dispose();
    kcal.dispose();
    mins.dispose();
    super.dispose();
  }

  Widget _f(TextEditingController c, String label, String suffix, double max) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextField(
          controller: c,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly, MaxNumberFormatter(max)],
          decoration: deco(context, label, suffix: suffix),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return SheetFrame(
      title: 'Цели по активности',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _f(steps, 'Шаги в день', 'шагов', 100000),
          _f(kcal, 'Активные калории в день', 'ккал', 10000),
          _f(mins, 'Время тренировок в день', 'мин', 600),
          const SizedBox(height: 8),
          AccentButton(
            label: 'Сохранить',
            onPressed: () {
              final s = parseNum(steps.text), k = parseNum(kcal.text), m = parseNum(mins.text);
              if (s == null || k == null || m == null || s <= 0 || k <= 0 || m <= 0) {
                snack(context, 'Впиши положительные числа во все поля.');
                return;
              }
              app.me.stepGoal = s.round();
              app.me.activeKcalGoal = k.round();
              app.me.activeMinGoal = m.round();
              app.commit();
              Navigator.pop(context);
            },
          ),
        ],
      ),
    );
  }
}
