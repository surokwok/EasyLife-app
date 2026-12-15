import 'package:easylife/csv_io.dart';
import 'package:easylife/state.dart';
import 'package:easylife/ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('NaN и бесконечность — не числа', () {
    expect(parseNum('NaN'), isNull);
    expect(parseNum('9' * 330), isNull);
    expect(parseNum('1,5'), 1.5);
  });

  test('испорченное число не срывает сохранение', () {
    expect(encodeData({'a': double.nan, 'b': double.infinity, 'c': 2.5}), '{"a":0,"b":0,"c":2.5}');
  });

  test('CSV: NaN и будущая дата не принимаются', () {
    final r = parseCsv('дата;калории\n07.12.2020;NaN\n01.01.2099;2000\n08.12.2020;1500');
    expect(r.rows.map((x) => x.date), ['2020-12-08']);
    expect(r.errors, hasLength(2));
  });
}
