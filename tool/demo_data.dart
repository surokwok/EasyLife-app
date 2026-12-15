// Выдуманные данные для скриншотов в README: полтора месяца, сегодняшний день заполнен.
// Для тестов есть tool/test_data.dart (там сегодня пусто).
// Запуск: dart run tool/demo_data.dart  →  build/easylife_demo_data.json
import 'dart:convert';
import 'dart:io';
import 'dart:math';

final now = DateTime.now();
final random = Random(7); // одно и то же при каждом запуске

const days = 45;

DateTime ago(int d, [int hour = 0, int minute = 0]) =>
    DateTime(now.year, now.month, now.day - d, hour, minute);
String day(DateTime d) =>
    '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';

/// Название, граммы, белки, жиры, углеводы на порцию. Калории считаются по БЖУ.
typedef Food = (String, int, int, int, int);

const breakfasts = <Food>[
  ('Овсянка с бананом', 380, 20, 18, 88),
  ('Омлет с сыром и тостами', 320, 34, 24, 48),
  ('Сырники со сметаной', 300, 36, 20, 62),
];
const lunches = <Food>[
  ('Курица с рисом и овощами', 480, 48, 14, 98),
  ('Паста с говядиной', 450, 42, 20, 100),
  ('Гречка с индейкой', 460, 46, 14, 88),
];
const snacks = <Food>[
  ('Йогурт с гранолой', 280, 16, 10, 58),
  ('Банан и миндаль', 190, 9, 16, 46),
  ('Творог с ягодами', 260, 32, 9, 30),
];
const dinners = <Food>[
  ('Лосось с картофелем', 420, 38, 20, 66),
  ('Плов с курицей', 430, 36, 18, 92),
  ('Индейка с булгуром', 420, 42, 12, 80),
];

int kcalOf(Food x) => x.$3 * 4 + x.$4 * 9 + x.$5 * 4;

Map<String, Object?> meal(int d, int n, Food x, String time, double scale) => {
      'id': 'e$d-$n',
      'date': day(ago(d)),
      'kind': 'meal',
      'title': x.$1,
      'note': '',
      'time': time,
      'kcal': (kcalOf(x) * scale).round(),
      'p': (x.$3 * scale).round(),
      'f': (x.$4 * scale).round(),
      'c': (x.$5 * scale).round(),
      'grams': (x.$2 * scale).round(),
      'photo': null,
    };

Map<String, Object?> activity(String id, int d, String type, String title,
        {String? time, int minutes = 0, int sets = 0, int steps = 0, int volume = 0, required num kcal, List<String> exercises = const []}) =>
    {
      'id': id,
      'date': day(ago(d)),
      'type': type,
      'title': title,
      'time': time,
      'url': null,
      'minutes': minutes,
      'sets': sets,
      'steps': steps,
      'volume': volume,
      'kcal': kcal,
      'kcalManual': false,
      if (type == 'cardio') 'intensity': 2,
      'exercises': exercises,
    };

const workouts = [
  ('Грудь и трицепс', ['Жим лёжа', 'Жим гантелей', 'Разгибания на блоке']),
  ('Спина и бицепс', ['Тяга блока', 'Подтягивания', 'Сгибания с гантелями']),
  ('Ноги и плечи', ['Присед', 'Жим ногами', 'Жим стоя']),
];

List<Map<String, Object?>> activitiesOf(int d) {
  final steps = d == 0 ? 8640 : 6200 + random.nextInt(5600);
  final w = workouts[(d ~/ 2) % workouts.length];
  return [
    activity('s$d', d, 'steps', 'Шаги', steps: steps, kcal: steps * 70 * 0.00057),
    if (d % 7 == 0 || d % 7 == 2 || d % 7 == 4)
      activity('w$d', d, 'workout', w.$1,
          time: '18:10', minutes: 55 + d % 4 * 5, sets: 16 + d % 3, volume: 5400 + (days - d) * 35, kcal: 290 + d % 4 * 15, exercises: w.$2),
    if (d % 7 == 5) activity('c$d', d, 'cardio', 'Бег', time: '09:20', minutes: 30, kcal: 315),
  ];
}

Map<String, Object> night(int d) {
  // ночь на день d: отбой около 23:20, подъём около 7:10
  final start = ago(d + 1, 23, 20).add(Duration(minutes: random.nextInt(60) - 30));
  final end = ago(d, 7, 10).add(Duration(minutes: random.nextInt(50) - 20));
  return {'id': 'n$d', 'start': start.toIso8601String(), 'end': end.toIso8601String(), 'nap': false, 'source': 'manual'};
}

void main() {
  const products = <(String, double, double, double, double, int)>[
    ('Куриное филе', 165, 31, 3.6, 0, 150),
    ('Рис отварной', 130, 2.7, 0.3, 28, 180),
    ('Творог 5%', 121, 17, 5, 1.8, 200),
    ('Банан', 89, 1.1, 0.3, 23, 120),
  ];
  const startKg = 68.0;

  final profile = {
    'id': 'demo',
    'name': 'Алекс',
    'birthDate': '1996-01-15',
    'heightCm': 178,
    'sex': 'm',
    'entries': [
      for (var d = days; d >= 0; d--)
        for (final (n, (list, time)) in [
          (breakfasts, '08:30'),
          (lunches, '13:15'),
          (snacks, '16:40'),
          (dinners, '19:20'),
        ].indexed)
          // сегодня ужин ещё впереди
          if (d > 0 || n < 3) meal(d, n, list[(d + n) % list.length], time, d == 0 ? 1 : 1.0 + random.nextDouble() * 0.16),
    ],
    'products': [
      for (final (name, kcal, p, f, c, portion) in products)
        {'name': name, 'kcal': kcal, 'p': p, 'f': f, 'c': c, 'portion': portion},
    ],
    'dishes': <Object>[],
    'goals': [
      {'from': day(ago(days)), 'kcal': 2500, 'p': 135, 'f': 70, 'c': 333, 'auto': false},
    ],
    'weights': [
      for (var d = days; d >= 0; d -= 3)
        {'date': day(ago(d)), 'kg': ((startKg + (days - d) * 0.045 + (random.nextDouble() - 0.5) * 0.35) * 10).round() / 10},
    ],
    'activities': [for (var d = days; d >= 0; d--) ...activitiesOf(d)],
    'sleep': [for (var d = days; d >= 0; d--) night(d)],
    'plan': {'startDate': day(ago(days)), 'startKg': startKg, 'targetDate': day(ago(-75)), 'targetKg': 73},
    'autoGoal': false,
    'goalType': 'gain',
    'trainingLevel': 'beginner',
    'goalStart': day(ago(days)),
  };

  final data = {
    'version': 2,
    'activeId': 'demo',
    'autoBackup': false,
    'backupRemind': false,
    'iconRandom': false,
    'morningAsk': false,
    'stepsSync': true, // прячет карточку с предложением подключить шаги
    'profiles': [profile],
  };

  final file = File('build/easylife_demo_data.json')..createSync(recursive: true);
  file.writeAsStringSync(jsonEncode(data));
  stdout.writeln(file.path);
}
