// Выдуманные данные для тестов на эмуляторе. Даты отсчитываются от сегодняшнего дня.
// Запуск: dart run tool/test_data.dart  →  build/easylife_test_data.json
import 'dart:convert';
import 'dart:io';

final now = DateTime.now();
final today = DateTime(now.year, now.month, now.day);

DateTime ago(int days) => DateTime(today.year, today.month, today.day - days);
String day(DateTime d) =>
    '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';

Map<String, Object> item(String name, int grams, int kcal, double p, double f, double c) =>
    {'name': name, 'grams': grams, 'kcal': kcal, 'p': p, 'f': f, 'c': c};

Map<String, Object?> meal(int d, int n, String title, String time, int grams, int kcal, int p, int f, int c) => {
      'id': 'e$d-$n',
      'date': day(ago(d)),
      'kind': 'meal',
      'title': title,
      'note': '',
      'time': time,
      'kcal': kcal,
      'p': p,
      'f': f,
      'c': c,
      'grams': grams,
      'photo': null,
    };

void main() {
  final chicken = item('Куриное филе', 150, 165, 31, 3.6, 0);
  final mash = item('Картофельное пюре', 200, 90, 2, 3, 14);
  final rice = item('Рис отварной', 180, 130, 2.7, 0.3, 28);

  final profile = {
    'id': 'test',
    'name': 'Тест',
    'birthDate': '1996-01-15',
    'heightCm': 178,
    'sex': 'm',
    // сегодня пусто, чтобы было куда добавлять
    'entries': [
      for (var d = 14; d >= 1; d--) ...[
        meal(d, 1, 'Овсянка с бананом', '08:30', 300, 420, 14, 9, 70),
        meal(d, 2, 'Курица с рисом', '13:30', 330, 480, 51, 6, 50),
        meal(d, 3, 'Творог 5%', '20:00', 200, 242, 34, 10, 6),
      ],
    ],
    'products': [
      for (final x in [chicken, mash, rice])
        {'name': x['name'], 'kcal': x['kcal'], 'p': x['p'], 'f': x['f'], 'c': x['c'], 'portion': x['grams']},
    ],
    'dishes': [
      {'id': 'd1', 'name': 'Курица с пюре', 'items': [chicken, mash]},
      {'id': 'd2', 'name': 'Курица с рисом', 'items': [chicken, rice]},
    ],
    'goals': [
      {'from': day(ago(20)), 'kcal': 2700, 'p': 130, 'f': 75, 'c': 380, 'auto': true},
    ],
    'weights': [
      for (var d = 14; d >= 1; d -= 2) {'date': day(ago(d)), 'kg': (700 - d * 2) / 10},
    ],
    'activities': [
      for (final d in [12, 9, 5, 2])
        {
          'id': 'w$d',
          'date': day(ago(d)),
          'type': 'workout',
          'title': 'Тренировка: грудь и спина',
          'time': '18:00',
          'url': null,
          'minutes': 60,
          'sets': 18,
          'steps': 0,
          'volume': 6200,
          'kcal': 310,
          'kcalManual': false,
          'exercises': ['Жим лёжа', 'Тяга блока', 'Присед'],
        },
      {
        'id': 'c1',
        'date': day(ago(3)),
        'type': 'cardio',
        'title': 'Бег',
        'time': '07:30',
        'url': null,
        'minutes': 30,
        'sets': 0,
        'steps': 0,
        'volume': 0,
        'kcal': 315,
        'kcalManual': false,
        'intensity': 2,
        'exercises': <String>[],
      },
      for (var d = 7; d >= 1; d--)
        {
          'id': 's$d',
          'date': day(ago(d)),
          'type': 'steps',
          'title': 'Шаги',
          'time': null,
          'url': null,
          'minutes': 0,
          'sets': 0,
          'steps': 6000 + d * 700,
          'volume': 0,
          'kcal': (6000 + d * 700) * 70 * 0.00057,
          'kcalManual': false,
          'exercises': <String>[],
        },
    ],
    'sleep': [
      for (var d = 9; d >= 0; d--)
        {
          'id': 'n$d',
          'start': DateTime(today.year, today.month, today.day - d - 1, 23, 10 + d * 4).toIso8601String(),
          'end': DateTime(today.year, today.month, today.day - d, 7, d * 3).toIso8601String(),
          'nap': false,
          'source': 'manual',
        },
    ],
    'plan': {'startDate': day(ago(20)), 'startKg': 68, 'targetDate': day(ago(-90)), 'targetKg': 73},
    'autoGoal': true,
    'goalType': 'gain',
    'trainingLevel': 'beginner',
    'goalStart': day(ago(20)),
  };

  final data = {
    'version': 2,
    'activeId': 'test',
    'autoBackup': false,
    'backupRemind': false,
    'iconRandom': false,
    'morningAsk': false,
    'profiles': [profile],
  };

  final file = File('build/easylife_test_data.json')..createSync(recursive: true);
  file.writeAsStringSync(jsonEncode(data));
  stdout.writeln(file.path);
}
