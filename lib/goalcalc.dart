import 'dart:math';

import 'models.dart';

// ---------------------------------------------------------------------------
// Нормы для целей (docs/specs/goals.md)
// ---------------------------------------------------------------------------

/// Потолок набора по стажу, доля массы тела в неделю.
const Map<String, double> gainCapShare = {
  TrainingLevel.beginner: 0.004,
  TrainingLevel.experienced: 0.0025,
  TrainingLevel.pro: 0.0015,
};

/// Потолок похудения на дефиците и на сушке, доля массы тела в неделю.
const double deficitCapShare = 0.01;
const double dryCapShare = 0.005;

/// Наибольший профицит при наборе и дефицит при похудении, ккал в день.
const double maxSurplusKcal = 500;
const double maxDeficitKcal = 750;

/// Ккал на килограмм изменения веса.
const double kcalPerKg = 7700;

/// Рекомендуемый белок по цели, г на кг (вес при ИМТ 25, если фактический больше).
const Map<String, double> proteinPerKgFor = {
  GoalType.gain: 1.8,
  GoalType.maintain: 1.6,
  GoalType.deficit: 1.8,
  GoalType.dry: 2.2,
  GoalType.recomp: 2.0,
};

/// Рекомендуемые жиры по цели, доля калорий.
const Map<String, double> fatShareFor = {
  GoalType.gain: 0.25,
  GoalType.maintain: 0.25,
  GoalType.recomp: 0.25,
  GoalType.deficit: 0.20,
  GoalType.dry: 0.20,
};

/// Жиры не ниже этого, г на кг.
const double minFatPerKg = 0.8;

/// Цели, которым нужны целевой вес и дата.
bool goalNeedsPlan(String type) => type == GoalType.gain || type == GoalType.deficit || type == GoalType.dry;

/// Потолок темпа для цели, кг в неделю (со знаком: минус — похудение). 0 — темпа нет.
double rateCap(String type, String level, double kg) => switch (type) {
      GoalType.gain => kg * (gainCapShare[level] ?? gainCapShare[TrainingLevel.beginner]!),
      GoalType.deficit => -kg * deficitCapShare,
      GoalType.dry => -kg * dryCapShare,
      _ => 0,
    };

/// Настройки цели, ещё не сохранённые в профиль (экран настройки цели).
/// protein и fat: null — рекомендуемые для цели.
class GoalOptions {
  final String level;
  final double? protein, fat;
  const GoalOptions({required this.level, this.protein, this.fat});
}

/// Округление вверх до шага: 2614 → 2700 при шаге 100. Погрешность дробей не добавляет шаг.
double roundUpTo(double v, double step) => (v / step - 1e-9).ceil() * step;

/// Вес для белка и жиров: фактический, а при большом весе — вес при ИМТ 25.
double macroRefKg(double kg, double cm) => min(kg, 25 * pow(cm / 100, 2).toDouble());

class GoalResult {
  final Macros macros;
  final double bmr, maintenance, rateKgWeek, adjustKcal;
  final double avgSteps, avgExerciseKcal;
  final bool hasActivityData;
  final String type; // GoalType, по которому посчитано
  final double proteinPerKg, fatShare; // чем посчитаны белок и жиры
  final String? warning; // темп выше потолка
  final DateTime? suggestedDate; // срок, который укладывается в разумный темп
  final List<String> notes; // прочие предупреждения: направление цели, ИМТ, базовый обмен
  const GoalResult({
    required this.macros,
    required this.bmr,
    required this.maintenance,
    required this.rateKgWeek,
    required this.adjustKcal,
    required this.avgSteps,
    required this.avgExerciseKcal,
    required this.hasActivityData,
    required this.type,
    required this.proteinPerKg,
    required this.fatShare,
    this.warning,
    this.suggestedDate,
    this.notes = const [],
  });
}

/// Базовый обмен по формуле Миффлина — Сан-Жеора.
double bmrOf(double kg, double cm, int age, String sex) => 10 * kg + 6.25 * cm - 5 * age + (sex == 'm' ? 5 : -161);

/// Оценка калорий шагов.
double stepsKcal(int steps, double kg) => steps * kg * 0.00057;

/// Калории силовой тренировки: MET с поправкой на плотность нагрузки.
/// density = тоннаж / (минуты × вес); MET = 3,5 + density / 0,8, в пределах 3–8.
double workoutKcal(int minutes, double tonnageKg, double weightKg) {
  if (minutes <= 0 || weightKg <= 0) return 0;
  var met = 3.5;
  if (tonnageKg > 0) {
    final density = tonnageKg / (minutes * weightKg);
    met = (3.5 + density / 0.8).clamp(3.0, 8.0).toDouble();
  }
  return (met * weightKg * (minutes / 60)).roundToDouble();
}

/// Вес, который был в этот день: последнее взвешивание не позже даты,
/// а если раньше взвешиваний не было — самое первое.
double? weightOn(Profile p, String date) {
  if (p.weights.isEmpty) return null;
  return p.weights.lastWhere((w) => w.date.compareTo(date) <= 0, orElse: () => p.weights.first).kg;
}

/// MET по интенсивности кардио: 0 лёгкая, 1 средняя, 2 высокая.
double cardioKcal(int minutes, int intensity, double kg) {
  const met = [3.5, 6.0, 9.0];
  return met[intensity.clamp(0, 2).toInt()] * kg * (minutes / 60);
}

/// Интенсивность старой записи кардио, где она не сохранялась: ближайшая по калориям.
int guessCardioIntensity(int minutes, double kcal, double kg) {
  var best = 1;
  for (final i in [0, 2]) {
    if ((cardioKcal(minutes, i, kg) - kcal).abs() < (cardioKcal(minutes, best, kg) - kcal).abs()) best = i;
  }
  return best;
}

/// Расчёт цели. [type] — тип цели (по умолчанию из профиля; пусто — по плану веса).
/// Возвращает null, если не хватает данных (список причин в [missing]) или цель «Вручную».
GoalResult? computeGoal(Profile p,
    {WeightPlan? plan, String? type, GoalOptions? opts, DateTime? today, List<String>? missing, double? correction}) {
  // поправки автоподстройки: у новой цели их ещё нет (передают 0)
  final corr = correction ?? p.kcalCorrection;
  final level = opts?.level ?? p.trainingLevel;
  final customProtein = opts == null ? p.proteinPerKg : opts.protein;
  final customFat = opts == null ? p.fatShare : opts.fat;
  final now = dayOnly(today ?? DateTime.now());
  final w = p.latestWeight?.kg;
  final h = p.heightCm;
  final a = p.age;
  final pl = plan ?? p.plan;
  var t = type ?? p.goalType;
  if (t.isEmpty && pl != null && w != null) t = GoalType.forPlan(pl, w);
  if (t == GoalType.manual) return null;
  final lack = <String>[
    if (w == null) 'текущий вес',
    if (h == null) 'рост',
    if (a == null) 'дата рождения',
    if (pl == null && (t.isEmpty || goalNeedsPlan(t))) 'целевой вес',
  ];
  if (lack.isNotEmpty) {
    missing?.addAll(lack);
    return null;
  }
  final kg = w!, cm = h!, age = a!;
  if (t.isEmpty) t = GoalType.maintain;

  // Активность за последние 14 дней.
  final from = now.subtract(const Duration(days: 13));
  final inRange = p.activities.where((x) {
    final d = parseKey(x.date);
    return !d.isBefore(from) && !d.isAfter(now);
  }).toList();
  var steps = 0, stepDays = 0;
  var exercise = 0.0;
  for (final x in inRange) {
    if (x.type == Activity.steps) {
      steps += x.stepCount;
      stepDays++;
    } else {
      exercise += x.kcal;
    }
  }
  final avgSteps = stepDays == 0 ? 0.0 : steps / stepDays;
  final avgExercise = exercise / 14;
  final hasData = inRange.isNotEmpty;

  final bmr = bmrOf(kg, cm, age, p.sex);
  // База 1,2 — повседневные дела, сверху фактические шаги и тренировки.
  // Нет данных об активности — берём «лёгкую» (1,375).
  final maintenance = hasData ? bmr * 1.2 + stepsKcal(avgSteps.round(), kg) * 0.7 + avgExercise : bmr * 1.375;

  var rate = 0.0;
  String? warning;
  DateTime? suggested;
  final notes = <String>[];
  var adjust = 0.0;

  if (goalNeedsPlan(t)) {
    final plan0 = pl!;
    final diff = plan0.targetKg - kg;
    final weeks = max(parseKey(plan0.targetDate).difference(now).inDays, 1) / 7.0;
    final up = t == GoalType.gain;
    final name = switch (t) { GoalType.gain => 'набора', GoalType.dry => 'сушки', _ => 'дефицита' };
    if (up ? diff <= 0.05 : diff >= -0.05) {
      notes.add('Для $name цель должна быть ${up ? 'выше' : 'ниже'} текущего веса');
    } else {
      rate = diff / weeks;
      final cap = rateCap(t, level, kg);
      if (rate.abs() > cap.abs()) {
        final needWeeks = (diff.abs() / cap.abs()).ceil();
        suggested = now.add(Duration(days: needWeeks * 7));
        warning = up
            ? 'Темп ${rate.toStringAsFixed(2)} кг в неделю быстрее, чем растут мышцы '
                '(не больше ${cap.toStringAsFixed(2)} кг в неделю при твоём стаже). Лишнее уйдёт в жир. '
                'Реалистичный срок для ${_kg(diff)} кг — около $needWeeks нед.'
            : 'Это быстрее ${_pct(cap.abs() / kg)} массы тела в неделю — мышцы начнут теряться. '
                'Спокойный срок — около $needWeeks нед.';
        rate = cap; // питание считаем по потолку
      }
      // профицит и дефицит: темп × 7700 / 7, в пределах потолков
      adjust = (rate * kcalPerKg / 7).clamp(-maxDeficitKcal, maxSurplusKcal).toDouble();
    }
  }

  // принятые поправки автоподстройки, профицит и дефицит — в пределах потолков
  if (goalNeedsPlan(t) && corr != 0) {
    adjust = (adjust + corr).clamp(-maxDeficitKcal, maxSurplusKcal).toDouble();
  }
  var kcal = maintenance + adjust;
  if (kcal < bmr) {
    kcal = bmr;
    adjust = bmr - maintenance;
    notes.add('Калории подняты до базового обмена: ${bmr.round()} ккал. Ниже есть не стоит.');
  }
  kcal = roundUpTo(kcal, 100); // цифры для людей: калории вверх до 100

  // ИМТ после цели
  final endKg = goalNeedsPlan(t) ? pl!.targetKg : kg;
  final endBmi = bmiOf(endKg, cm);
  if (endBmi < 18.5) {
    notes.add('После цели ИМТ будет ${endBmi.toStringAsFixed(1)} — ниже нормы (18,5).');
  }

  // Белок и жиры — от веса, а при большом весе от веса при ИМТ 25.
  final refKg = macroRefKg(kg, cm);
  final protKg = customProtein ?? proteinPerKgFor[t]!;
  final fatSh = customFat ?? fatShareFor[t]!;
  var prot = protKg * refKg;
  var fat = max(kcal * fatSh / 9, minFatPerKg * refKg);
  // Белки и жиры не могут дать больше калорий, чем вся норма: тогда уменьшаем их вместе.
  final pf = 4 * prot + 9 * fat;
  if (pf > kcal && pf > 0) {
    final k = kcal / pf;
    prot *= k;
    fat *= k;
  }
  prot = roundUpTo(prot, 5); // белок вверх до 5, жиры не округляем
  var carb = roundUpTo((kcal - 4 * prot - 9 * fat) / 4, 10); // углеводы вверх до 10
  if (carb < 0) carb = 0;

  return GoalResult(
    macros: Macros(kcal, prot, fat, carb),
    bmr: bmr,
    maintenance: maintenance,
    rateKgWeek: rate,
    adjustKcal: adjust,
    avgSteps: avgSteps,
    avgExerciseKcal: avgExercise,
    hasActivityData: hasData,
    type: t,
    proteinPerKg: protKg,
    fatShare: fatSh,
    warning: warning,
    suggestedDate: suggested,
    notes: notes,
  );
}

/// Сохранение цели — правка текущей, а не новая: тип тот же и срок ещё не вышел
/// (или его продлевают). Тогда в «прошлые цели» ничего не уходит, поправки остаются.
bool editsCurrentGoal(Profile p, String type, {bool extend = false, DateTime? today}) {
  if (p.goalType != type) return false;
  final plan = p.plan;
  if (extend || !goalNeedsPlan(type) || plan == null) return true;
  return !dayOnly(today ?? DateTime.now()).isAfter(parseKey(plan.targetDate));
}

// ---------------------------------------------------------------------------
// Автоподстройка: раз в 2 недели сравнить тренд веса с планом
// ---------------------------------------------------------------------------

/// Дней между проверками и сколько взвешиваний нужно за это время.
const int adjustEveryDays = 14;
const int adjustMinWeighIns = 3;

/// Отставание или опережение плана, при котором предлагаем поправку, кг в неделю.
const double adjustGapKg = 0.1;

/// Шаг поправки, ккал в день (калории округлены до 100 — шаг ровно меняет цифру).
const double adjustStepKcal = 100;

class AdjustOffer {
  final double actualRate, planRate; // кг в неделю
  final double step; // +100 или −100 ккал
  final double oldKcal, newKcal;
  final String text; // «Вес растёт медленнее плана: +0,1 кг вместо +0,25 в неделю»
  const AdjustOffer(this.actualRate, this.planRate, this.step, this.oldKcal, this.newKcal, this.text);
}

/// Наклон веса по взвешиваниям, кг в неделю (метод наименьших квадратов).
double weightTrend(List<WeightPoint> points) {
  final d0 = parseKey(points.first.date);
  final xs = [for (final w in points) parseKey(w.date).difference(d0).inDays.toDouble()];
  final ys = [for (final w in points) w.kg];
  final n = xs.length;
  final mx = xs.reduce((a, b) => a + b) / n, my = ys.reduce((a, b) => a + b) / n;
  var num = 0.0, den = 0.0;
  for (var i = 0; i < n; i++) {
    num += (xs[i] - mx) * (ys[i] - my);
    den += (xs[i] - mx) * (xs[i] - mx);
  }
  return den == 0 ? 0 : num / den * 7;
}

/// Предложение автоподстройки или null (рано, мало взвешиваний, всё по плану, упёрлись в потолок).
AdjustOffer? adjustOffer(Profile p, {DateTime? today}) {
  final now = dayOnly(today ?? DateTime.now());
  final t = p.goalType, plan = p.plan;
  if (!goalNeedsPlan(t) || !p.autoGoal || plan == null) return null;
  if (now.isAfter(parseKey(plan.targetDate))) return null; // срок вышел — другое окно
  final since = p.adjustCheckedAt.isNotEmpty ? p.adjustCheckedAt : (p.goalStart.isNotEmpty ? p.goalStart : plan.startDate);
  if (now.difference(parseKey(since)).inDays < adjustEveryDays) return null;
  final from = now.subtract(const Duration(days: adjustEveryDays - 1));
  final recent = [
    for (final w in p.weights)
      if (!parseKey(w.date).isBefore(from) && !parseKey(w.date).isAfter(now)) w,
  ];
  if (recent.length < adjustMinWeighIns) return null;
  final cur = computeGoal(p, today: now);
  if (cur == null || cur.rateKgWeek == 0) return null;
  final actual = weightTrend(recent);
  final planRate = cur.rateKgWeek;
  final gap = actual - planRate;
  if (gap.abs() < adjustGapKg) return null;
  // ниже плана — есть больше, выше — меньше (для похудения так же: «выше» значит худеем медленнее)
  final step = gap < 0 ? adjustStepKcal : -adjustStepKcal;
  final saved = p.kcalCorrection;
  p.kcalCorrection = saved + step;
  final next = computeGoal(p, today: now);
  p.kcalCorrection = saved;
  if (next == null || next.macros.kcal == cur.macros.kcal) return null; // упёрлись в потолок или базовый обмен
  final up = planRate > 0;
  final slower = up ? actual < planRate : actual > planRate;
  final what = up ? 'Вес растёт' : 'Вес уходит';
  String kg(double v) => '${v >= 0 ? '+' : '−'}${v.abs().toStringAsFixed(2)}';
  return AdjustOffer(actual, planRate, step, cur.macros.kcal, next.macros.kcal,
      '$what ${slower ? 'медленнее' : 'быстрее'} плана: ${kg(actual)} кг вместо ${kg(planRate)} в неделю');
}

String _kg(double v) {
  final r = (v * 10).round() / 10;
  return r == r.roundToDouble() ? r.toInt().toString() : r.toStringAsFixed(1);
}

String _pct(double share) {
  final v = share * 100;
  return '${v == v.roundToDouble() ? v.toInt() : v.toStringAsFixed(1)}%';
}

/// Название типа цели.
String goalTypeLabel(String type) => switch (type) {
      GoalType.gain => 'Набор мышц',
      GoalType.deficit => 'Дефицит',
      GoalType.dry => 'Сушка',
      GoalType.maintain => 'Поддержание',
      GoalType.recomp => 'Рекомпозиция',
      GoalType.manual => 'Свои значения',
      _ => 'Не задана',
    };

/// Название цели для профиля.
String goalLabel(Profile p) {
  if (p.goalType.isNotEmpty) return goalTypeLabel(p.goalType);
  return p.goals.isEmpty ? 'Не задана' : 'Свои значения';
}

/// Индекс массы тела и его словесная оценка.
double bmiOf(double kg, double cm) => kg / pow(cm / 100, 2);

String bmiLabel(double b) {
  if (b < 18.5) return 'Дефицит';
  if (b < 25) return 'Норма';
  if (b < 30) return 'Избыток';
  return 'Ожирение';
}
