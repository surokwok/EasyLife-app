import 'package:flutter_test/flutter_test.dart';

import 'package:easylife/sleep.dart';

/// Шкала «Ночей за неделю». Всё в минутах от 18:00.
void main() {
  (int, int) night(int h1, int m1, int h2, int m2) =>
      nightSpan(DateTime(2026, 12, h1 >= 12 ? 9 : 10, h1, m1), DateTime(2026, 12, 10, h2, m2));

  test('обычные ночи — шкала 21–08', () {
    final axis = weekAxis([night(23, 30, 7, 0), night(1, 0, 8, 0)]);
    expect(axis, (180, 840));
    expect(weekTicks(axis.$1, axis.$2), [180, 360, 600, 840]);
  });

  test('поздний подъём и ранний отбой — шкала растягивается', () {
    final axis = weekAxis([night(1, 0, 9, 40), night(19, 30, 6, 0)]);
    expect(axis, (60, 960)); // 19:00–10:00
    expect(weekTicks(axis.$1, axis.$2), [60, 180, 360, 600, 840, 960]);
  });

  test('подписи у растянутого края не налезают', () {
    expect(weekTicks(120, 900), [120, 360, 600, 900]); // 20–09: без 21 и 08
  });

  test('отбой днём не уезжает в правый край', () {
    expect(night(17, 0, 1, 0), (-60, 420));
  });
}
