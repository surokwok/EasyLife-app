import 'dart:convert';
import 'dart:io';

import 'package:easylife/models.dart';
import 'package:easylife/state.dart';
import 'package:flutter_test/flutter_test.dart';

/// Запуск с битыми данными и восстановление: данные не теряются и не затираются.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('easylife_load_'));
  // после restore сохранение идёт в фоне: на Windows папку можно удалить, только когда оно закончится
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

  File data() => File('${dir.path}/easylife_v2.json');
  File bak() => File('${dir.path}/easylife_v2.json.bak');
  List<File> broken() => dir.listSync().whereType<File>().where((f) => f.path.contains('.broken')).toList();

  Map<String, dynamic> entry(String id, String date, {Object? time, Object? photo}) =>
      {'id': id, 'date': date, 'title': 'Еда $id', 'kcal': 100, 'p': 1, 'f': 1, 'c': 1, 'time': time, 'photo': photo};

  Map<String, dynamic> file(List<Map<String, dynamic>> entries, {List<Map<String, dynamic>> diary = const []}) => {
        'activeId': 'p1',
        'profiles': [
          {'id': 'p1', 'name': 'Я', 'entries': entries, 'diary': diary}
        ],
      };

  test('целый файл читается без предупреждений и без копий', () async {
    data().writeAsStringSync(jsonEncode(file([entry('1', '2026-12-01')])));
    final a = AppState();
    await a.loadFrom(dir);
    expect(a.me.entries.length, 1);
    expect(a.startupNotice, isNull);
    expect(broken(), isEmpty);
  });

  test('одна битая запись пропускается, остальные на месте, исходник сохранён', () async {
    final original = jsonEncode(file([
      entry('1', '2026-12-01'),
      entry('2', 'вчера'), // неверная дата
      entry('3', '2026-12-02', time: 930), // число вместо времени — не страшно
    ]));
    data().writeAsStringSync(original);
    final a = AppState();
    await a.loadFrom(dir);
    expect(a.me.entries.map((e) => e.id), ['1', '3']);
    expect(a.me.entries.last.time, isNull);
    expect(a.startupNotice, contains('(1)'));
    expect(broken().single.readAsStringSync(), original);
  });

  test('главный файл испорчен — данные берутся из запасной копии', () async {
    data().writeAsStringSync('мусор');
    bak().writeAsStringSync(jsonEncode(file([entry('1', '2026-12-01')])));
    final a = AppState();
    await a.loadFrom(dir);
    expect(a.me.entries.length, 1);
    expect(a.startupNotice, contains('запасной копии'));
    expect(broken().single.readAsStringSync(), 'мусор');
  });

  test('испорчено всё — пустой профиль, оба исходника сохранены', () async {
    data().writeAsStringSync('мусор');
    bak().writeAsStringSync('{"profiles": [5]}');
    final a = AppState();
    await a.loadFrom(dir);
    expect(a.profiles.length, 1);
    expect(a.me.entries, isEmpty);
    expect(a.startupNotice, contains('не читается'));
    expect(broken().length, 2);
  });

  test('путь к фото за пределы папки приложения не принимается', () async {
    data().writeAsStringSync(jsonEncode(file(
      [entry('1', '2026-12-01', photo: '../easylife_v2.json')],
      diary: [
        {'id': 'd1', 'date': '2026-12-01', 'file': '../../etc/x.webp'},
        {'id': 'd2', 'date': '2026-12-01', 'file': 'diary/ok.webp'},
      ],
    )));
    final a = AppState();
    await a.loadFrom(dir);
    expect(a.me.entries.single.photo, isNull);
    expect(a.me.diary.map((d) => d.id), ['d2']);
  });

  test('копия, которая не читается, ничего не меняет', () async {
    data().writeAsStringSync(jsonEncode(file([entry('1', '2026-12-01')])));
    final a = AppState();
    await a.loadFrom(dir);
    expect(await a.restore('{"profiles": [1, 2]}'), isNotNull);
    expect(await a.restore('не json'), isNotNull);
    expect(a.me.entries.single.id, '1');
  });

  test('хорошая копия заменяет данные', () async {
    data().writeAsStringSync(jsonEncode(file([entry('1', '2026-12-01')])));
    final a = AppState();
    await a.loadFrom(dir);
    expect(await a.restore(jsonEncode(file([entry('7', '2026-12-03'), entry('8', '2026-12-04')]))), isNull);
    expect(a.me.entries.map((e) => e.id), ['7', '8']);
  });

  test('разбор списка считает пропущенное', () {
    parseSkipped = 0;
    final l = listOf<String>([1, {'a': 1}, {'a': 2}], (m) => m['a'] == 2 ? throw 'x' : 'ok');
    expect(l, ['ok']);
    expect(parseSkipped, 2);
  });
}
