import 'package:flutter_test/flutter_test.dart';

import 'package:easylife/state.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final tomorrow = DateTime(now.year, now.month, now.day + 1);

  test('был открыт сегодняшний день — после полуночи открывается новый', () {
    final s = AppState()..refreshToday(tomorrow);
    expect(s.selectedDate, tomorrow);
  });

  test('выбран другой день — остаётся', () {
    final past = DateTime(now.year, now.month, now.day - 3);
    final s = AppState()
      ..selectDate(past)
      ..refreshToday(tomorrow);
    expect(s.selectedDate, past);
  });

  test('дата не менялась — ничего не происходит', () {
    var notified = 0;
    final s = AppState()..addListener(() => notified++);
    s.refreshToday(today);
    expect(notified, 0);
  });
}
