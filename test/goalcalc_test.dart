import 'package:flutter_test/flutter_test.dart';

import 'package:easylife/goalcalc.dart';
import 'package:easylife/models.dart';

/// Проверка формул целей по docs/specs/goals.md.
void main() {
  final today = DateTime(2026, 12, 7);
  String inDays(int d) => dkey(today.add(Duration(days: d)));

  Profile person({
    double kg = 70,
    double cm = 178,
    String sex = 'm',
    String type = '',
    String level = TrainingLevel.beginner,
    double? target,
    int days = 112,
    double? protein,
    double? fat,
    List<WeightPoint>? weights,
    String goalStart = '',
    bool auto = false,
    double correction = 0,
    String checkedAt = '',
  }) =>
      Profile(
        id: 'p',
        name: 'Тест',
        birthDate: '1996-01-01', // 30 лет
        heightCm: cm,
        sex: sex,
        weights: weights ?? [WeightPoint(dkey(today), kg)],
        plan: target == null ? null : WeightPlan(startDate: dkey(today), startKg: kg, targetDate: inDays(days), targetKg: target),
        goalType: type,
        trainingLevel: level,
        proteinPerKg: protein,
        fatShare: fat,
        goalStart: goalStart,
        autoGoal: auto,
        kcalCorrection: correction,
        adjustCheckedAt: checkedAt,
      );

  GoalResult calc(Profile p) => computeGoal(p, today: today)!;

  // 70 кг, 178 см, 30 лет, мужчина, без активности: BMR 1667,5, поддержание ×1,375.
  const bmr70 = 1667.5;
  const maint70 = bmr70 * 1.375;

  group('Набор мышц', () {
    test('обычный темп: профицит = темп × 7700 / 7, белок 1,8, жиры 25%', () {
      final r = calc(person(type: GoalType.gain, target: 74, days: 112)); // 0,25 кг/нед
      expect(r.rateKgWeek, closeTo(0.25, 1e-9));
      expect(r.adjustKcal, closeTo(275, 1e-6));
      expect(r.macros.kcal, 2600); // 2567,8 → вверх до 100
      expect(r.macros.p, 130); // 126 → вверх до 5
      expect(r.macros.f, closeTo(r.macros.kcal * 0.25 / 9, 1e-6));
      expect(r.macros.c, roundUpTo((2600 - 4 * 130 - 9 * r.macros.f) / 4, 10));
      expect(r.macros.c % 10, 0);
      expect(r.warning, isNull);
    });

    test('потолок по стажу: 0,4% / 0,25% / 0,15% в неделю', () {
      for (final (level, share) in [
        (TrainingLevel.beginner, 0.004),
        (TrainingLevel.experienced, 0.0025),
        (TrainingLevel.pro, 0.0015),
      ]) {
        final r = calc(person(type: GoalType.gain, level: level, target: 76, days: 56)); // 0,75 кг/нед
        expect(r.rateKgWeek, closeTo(70 * share, 1e-9), reason: level);
        expect(r.warning, isNotNull);
        expect(r.suggestedDate, today.add(Duration(days: (6 / (70 * share)).ceil() * 7)));
      }
    });

    test('профицит не больше 500 ккал', () {
      final r = calc(person(kg: 150, cm: 200, type: GoalType.gain, target: 170, days: 70));
      expect(r.adjustKcal, 500);
    });

    test('цель ниже веса — предупреждение, без профицита', () {
      final r = calc(person(type: GoalType.gain, target: 68));
      expect(r.notes, contains('Для набора цель должна быть выше текущего веса'));
      expect(r.adjustKcal, 0);
    });
  });

  group('Дефицит и сушка', () {
    test('дефицит: потолок 1% и не больше 750 ккал', () {
      // 120 кг, 190 см: BMR 2242,5, поддержание 3083 — минус 750 ещё выше BMR
      final r = calc(person(kg: 120, cm: 190, type: GoalType.deficit, target: 105, days: 28));
      expect(r.rateKgWeek, closeTo(-1.2, 1e-9));
      expect(r.adjustKcal, -750);
      expect(r.macros.p, 165); // 1,8 × 90,25 (вес при ИМТ 25 для 190 см) = 162,5 → 165
      // 20% калорий = 52 г — меньше нижней границы 0,8 г на кг (72 г)
      expect(r.macros.f, closeTo(0.8 * 90.25, 1e-6));
    });

    test('сушка: потолок 0,5%, белок 2,2', () {
      final r = calc(person(kg: 80, cm: 185, type: GoalType.dry, target: 74, days: 28));
      expect(r.rateKgWeek, closeTo(-0.4, 1e-9));
      expect(r.macros.p, 180); // 2,2 × 80 = 176 → 180
      expect(r.warning, contains('0.5%'));
    });

    test('цель выше веса — подпись для дефицита и для сушки', () {
      expect(calc(person(type: GoalType.deficit, target: 72)).notes,
          contains('Для дефицита цель должна быть ниже текущего веса'));
      expect(calc(person(type: GoalType.dry, target: 70)).notes, contains('Для сушки цель должна быть ниже текущего веса'));
    });

    test('калории не ниже базового обмена', () {
      // 60 кг, 160 см, женщина: BMR 1289, поддержание 1772, дефицит 660 ушёл бы ниже BMR
      final r = calc(person(kg: 60, cm: 160, sex: 'f', type: GoalType.deficit, target: 54, days: 28));
      expect(r.bmr, 1289);
      expect(r.macros.kcal, 1300); // базовый обмен 1289 → вверх до 100
      expect(r.notes.any((n) => n.contains('базового обмена')), isTrue);
    });

    test('ИМТ после цели ниже 18,5 — предупреждение', () {
      final r = calc(person(kg: 50, cm: 160, sex: 'f', type: GoalType.deficit, target: 46, days: 120));
      expect(r.notes.any((n) => n.contains('ИМТ будет 18,0') || n.contains('ИМТ будет 18.0')), isTrue);
    });
  });

  group('Без целевого веса', () {
    test('поддержание: без плана, белок 1,6, жиры 25%', () {
      final r = calc(person(type: GoalType.maintain));
      expect(r.adjustKcal, 0);
      expect(r.macros.kcal, roundUpTo(maint70, 100));
      expect(r.macros.p, 115); // 1,6 × 70 = 112 → 115
    });

    test('рекомпозиция: белок 2,0', () {
      expect(calc(person(type: GoalType.recomp)).macros.p, 140);
    });

    test('вручную — расчёта нет', () {
      expect(computeGoal(person(type: GoalType.manual), today: today), isNull);
    });

    test('набору без плана не хватает целевого веса', () {
      final missing = <String>[];
      expect(computeGoal(person(type: GoalType.gain), today: today, missing: missing), isNull);
      expect(missing, ['целевой вес']);
    });
  });

  group('Жиры', () {
    test('при 2800 ккал жиры 25% — около 78 г, а не 50', () {
      // 100 кг, 190 см: поддержание ≈ 2839 ккал
      final r = calc(person(kg: 100, cm: 190, type: GoalType.maintain));
      expect(r.macros.f, closeTo(r.macros.kcal * 0.25 / 9, 1e-6));
      expect(r.macros.f, greaterThan(75));
    });

    test('нижняя граница 0,8 г на кг', () {
      final r = calc(person(type: GoalType.maintain, fat: 0.05));
      expect(r.macros.f, closeTo(0.8 * 70, 1e-6));
    });

    test('свои белок и жиры из профиля', () {
      final r = calc(person(type: GoalType.maintain, protein: 2.4, fat: 0.30));
      expect(r.macros.p, 170); // 2,4 × 70 = 168 → 170
      expect(r.macros.f, closeTo(r.macros.kcal * 0.30 / 9, 1e-6));
    });
  });

  test('округление вверх: калории до 100, белок до 5, углеводы до 10', () {
    expect(roundUpTo(2614, 100), 2700);
    expect(roundUpTo(2600, 100), 2600);
    expect(roundUpTo(111, 5), 115);
    expect(roundUpTo(116, 5), 120);
    expect(roundUpTo(371, 10), 380);
    expect(roundUpTo(370.0000000001, 10), 370); // дробная погрешность не добавляет шаг
  });

  group('Настройки экрана цели', () {
    test('несохранённые стаж, белок и жиры главнее профиля; null — рекомендуемые', () {
      final p = person(type: GoalType.gain, target: 76, days: 56, protein: 2.5, fat: 0.33);
      final r = computeGoal(p,
          today: today, opts: const GoalOptions(level: TrainingLevel.experienced, protein: null, fat: 0.30))!;
      expect(r.rateKgWeek, closeTo(70 * 0.0025, 1e-9));
      expect(r.proteinPerKg, 1.8);
      expect(r.fatShare, 0.30);
    });
  });

  group('Автоподстройка', () {
    // три взвешивания за последние 2 недели: −12, −6 и сегодня
    List<WeightPoint> ws(double a, double b, double c) =>
        [WeightPoint(inDays(-12), a), WeightPoint(inDays(-6), b), WeightPoint(dkey(today), c)];
    final started = inDays(-20); // цель поставлена 20 дней назад
    // набор 70 → 74 за 100 дней: темп 0,28 кг/нед (потолок начинающего)
    Profile gain(List<WeightPoint> w, {bool auto = true, double corr = 0, String checked = '', String start = ''}) =>
        person(type: GoalType.gain, target: 74, days: 100, weights: w, goalStart: start.isEmpty ? started : start,
            auto: auto, correction: corr, checkedAt: checked);

    test('тренд веса: наименьшие квадраты, кг в неделю', () {
      expect(weightTrend(ws(70, 70.3, 70.6)), closeTo(0.35, 1e-9));
    });

    test('вес стоит — предложить +100 ккал', () {
      final p = gain(ws(70, 70, 70));
      final o = adjustOffer(p, today: today)!;
      expect(o.step, 100);
      expect(o.newKcal, o.oldKcal + 100);
      expect(o.text, startsWith('Вес растёт медленнее плана: +0.00 кг вместо +0.28'));
    });

    test('вес растёт быстрее — предложить −100 ккал', () {
      final o = adjustOffer(gain(ws(69, 69.8, 70.6)), today: today)!;
      expect(o.step, -100);
      expect(o.text, startsWith('Вес растёт быстрее плана'));
    });

    test('по плану (разница меньше 0,1 кг в неделю) — молчит', () {
      expect(adjustOffer(gain(ws(69.53, 69.77, 70)), today: today), isNull);
    });

    test('меньше 3 взвешиваний за 2 недели — молчит', () {
      expect(adjustOffer(gain([WeightPoint(inDays(-20), 69), WeightPoint(dkey(today), 70)]), today: today), isNull);
    });

    test('раньше чем через 2 недели после цели или последнего ответа — молчит', () {
      expect(adjustOffer(gain(ws(70, 70, 70), start: inDays(-10)), today: today), isNull);
      expect(adjustOffer(gain(ws(70, 70, 70), checked: inDays(-13)), today: today), isNull);
      expect(adjustOffer(gain(ws(70, 70, 70), checked: inDays(-14)), today: today), isNotNull);
    });

    test('автоподстройка выключена или цель без даты — молчит', () {
      expect(adjustOffer(gain(ws(70, 70, 70), auto: false), today: today), isNull);
      expect(adjustOffer(person(type: GoalType.maintain, weights: ws(70, 70, 70), goalStart: started, auto: true), today: today),
          isNull);
    });

    test('профицит упёрся в 500 ккал — больше не предлагает', () {
      expect(adjustOffer(gain(ws(70, 70, 70), corr: 500), today: today), isNull);
    });

    test('дефицит: худеем быстрее плана — предложить +100', () {
      final p = person(
          kg: 120, cm: 190, type: GoalType.deficit, target: 110, days: 100,
          weights: ws(122, 121, 120), goalStart: started, auto: true);
      final o = adjustOffer(p, today: today)!;
      expect(o.step, 100);
      expect(o.text, startsWith('Вес уходит быстрее плана'));
    });

    test('принятая поправка входит в калории', () {
      final base = calc(gain(ws(70, 70, 70)));
      final plus = calc(gain(ws(70, 70, 70), corr: 100));
      expect(plus.macros.kcal, base.macros.kcal + 100);
    });
  });

  group('Правка цели или новая', () {
    Profile gain(int days) => person(type: GoalType.gain, target: 74, days: days);

    test('тот же тип, срок не вышел — правка текущей', () {
      expect(editsCurrentGoal(gain(30), GoalType.gain, today: today), isTrue);
      expect(editsCurrentGoal(gain(0), GoalType.gain, today: today), isTrue);
      expect(editsCurrentGoal(person(type: GoalType.maintain), GoalType.maintain, today: today), isTrue);
    });

    test('другой тип или цели не было — новая', () {
      expect(editsCurrentGoal(gain(30), GoalType.deficit, today: today), isFalse);
      expect(editsCurrentGoal(person(), GoalType.gain, today: today), isFalse);
    });

    test('срок вышел: «Продлить» — та же, обычное сохранение — новая', () {
      expect(editsCurrentGoal(gain(-1), GoalType.gain, today: today), isFalse);
      expect(editsCurrentGoal(gain(-1), GoalType.gain, extend: true, today: today), isTrue);
    });
  });

  group('Кардио', () {
    test('интенсивность старой записи подбирается по калориям', () {
      for (var i = 0; i < 3; i++) {
        expect(guessCardioIntensity(30, cardioKcal(30, i, 70), 70), i);
        expect(guessCardioIntensity(30, cardioKcal(30, i, 70), 71), i); // вес чуть изменился
      }
    });

    test('интенсивность сохраняется и читается, у старых записей её нет', () {
      const a = Activity(id: 'a', date: '2026-12-01', type: Activity.cardio, intensity: 2);
      expect(Activity.fromJson(a.toJson()).intensity, 2);
      expect(Activity.fromJson({'id': 'a', 'date': '2026-12-01', 'type': 'cardio'}).intensity, isNull);
    });
  });

  group('Перенос старого плана', () {
    Map<String, dynamic> oldJson({double? target, bool goals = false}) => {
          'id': 'p',
          'name': 'Я',
          'weights': [
            {'date': dkey(today), 'kg': 70},
          ],
          if (target != null)
            'plan': {'startDate': dkey(today), 'startKg': 70, 'targetDate': inDays(90), 'targetKg': target},
          if (goals)
            'goals': [
              {'from': dkey(today), 'kcal': 2000, 'p': 100, 'f': 60, 'c': 250},
            ],
        };

    test('цель выше веса → набор, ниже → дефицит, почти равна → поддержание', () {
      expect(Profile.fromJson(oldJson(target: 75)).goalType, GoalType.gain);
      expect(Profile.fromJson(oldJson(target: 65)).goalType, GoalType.deficit);
      expect(Profile.fromJson(oldJson(target: 70.2)).goalType, GoalType.maintain);
    });

    test('без плана: свои значения или не задана', () {
      expect(Profile.fromJson(oldJson(goals: true)).goalType, GoalType.manual);
      expect(Profile.fromJson(oldJson()).goalType, '');
    });

    test('план и стаж сохраняются, новый формат читается как есть', () {
      final p = Profile.fromJson(oldJson(target: 75));
      expect(p.plan!.targetKg, 75);
      expect(p.trainingLevel, TrainingLevel.beginner);
      final again = Profile.fromJson({...p.toJson(), 'goalType': GoalType.dry, 'trainingLevel': TrainingLevel.pro});
      expect(again.goalType, GoalType.dry);
      expect(again.trainingLevel, TrainingLevel.pro);
    });
  });

  test('новая цель считается без прежних поправок', () {
    final p = person(type: GoalType.gain, target: 74, correction: 200);
    final clean = computeGoal(p, today: today, correction: 0)!;
    expect(clean.macros.kcal, calc(person(type: GoalType.gain, target: 74)).macros.kcal);
    expect(calc(p).macros.kcal, greaterThan(clean.macros.kcal));
  });

  test('вес на дату: последнее взвешивание не позже неё', () {
    final p = person(weights: [WeightPoint(inDays(-10), 68), WeightPoint(dkey(today), 72)]);
    expect(weightOn(p, inDays(-20)), 68);
    expect(weightOn(p, inDays(-5)), 68);
    expect(weightOn(p, dkey(today)), 72);
    expect(weightOn(person(weights: []), dkey(today)), isNull);
  });
}
