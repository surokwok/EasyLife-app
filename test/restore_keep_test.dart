import 'dart:convert';
import 'dart:io';

import 'package:easylife/state.dart';
import 'package:flutter_test/flutter_test.dart';

/// Восстановление: проверка файла заранее и сведения о копиях не откатываются.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('easylife_keep_'));
  tearDown(() async {
    for (var i = 0; i < 20; i++) {
      try {
        dir.deleteSync(recursive: true);
        return;
      } on FileSystemException {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }
  });

  Map<String, dynamic> data(String last) => {
        'activeId': 'p1',
        'lastManualBackup': last,
        'profiles': [
          {
            'id': 'p1',
            'name': 'Я',
            'entries': [
              {'id': '1', 'date': '2026-12-01', 'title': 'Суп', 'kcal': 1, 'p': 0, 'f': 0, 'c': 0}
            ],
          }
        ],
      };

  test('время последней копии не откатывается при восстановлении', () async {
    File('${dir.path}/easylife_v2.json').writeAsStringSync(jsonEncode(data('2026-12-15T04:35:00.000')));
    final a = AppState();
    await a.loadFrom(dir);
    expect(await a.restore(jsonEncode(data('2026-12-15T04:22:00.000'))), isNull);
    expect(a.lastManualBackup, DateTime.parse('2026-12-15T04:35:00.000'));
  });

  test('проверка файла копии ничего не меняет', () async {
    File('${dir.path}/easylife_v2.json').writeAsStringSync(jsonEncode(data('2026-12-15T04:35:00.000')));
    final a = AppState();
    await a.loadFrom(dir);
    final bad = File('${dir.path}/bad.json')..writeAsStringSync('мусор');
    final empty = File('${dir.path}/empty.json')..writeAsStringSync('{"profiles": []}');
    final good = File('${dir.path}/good.json')..writeAsStringSync(jsonEncode(data('x')));
    expect(await a.checkBackupFile(bad.path), 'Не удалось прочитать файл');
    expect(await a.checkBackupFile(empty.path), 'В копии нет данных');
    expect(await a.checkBackupFile(good.path), isNull);
    expect(a.me.entries.single.title, 'Суп');
  });
}
