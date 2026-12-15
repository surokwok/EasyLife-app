import 'dart:convert';
import 'dart:io';

import 'package:easylife/state.dart';
import 'package:flutter_test/flutter_test.dart';

/// Фото удалённых записей не копятся, а нужные фото никогда не удаляются.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('easylife_photos_'));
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

  File photo(String rel, {bool old = true}) {
    final f = File('${dir.path}/$rel')
      ..createSync(recursive: true)
      ..writeAsBytesSync([1, 2, 3]);
    if (old) f.setLastModifiedSync(DateTime.now().subtract(const Duration(days: 3)));
    return f;
  }

  Map<String, dynamic> entry(String id, String? p) =>
      {'id': id, 'date': '2026-12-01', 'title': 'Еда', 'kcal': 1, 'p': 0, 'f': 0, 'c': 0, 'photo': p};

  Future<AppState> load(List<Map<String, dynamic>> entries) async {
    File('${dir.path}/easylife_v2.json').writeAsStringSync(jsonEncode({
      'activeId': 'p1',
      'profiles': [
        {'id': 'p1', 'name': 'Я', 'entries': entries}
      ],
    }));
    final a = AppState();
    await a.loadFrom(dir);
    return a;
  }

  test('удаление записи удаляет её фото, общее фото остаётся', () async {
    final own = photo('photos/own.jpg'), shared = photo('photos/shared.jpg');
    final a = await load([entry('1', 'photos/own.jpg'), entry('2', 'photos/shared.jpg'), entry('3', 'photos/shared.jpg')]);
    a.deleteEntry('1');
    a.deleteEntry('2');
    expect(own.existsSync(), isFalse);
    expect(shared.existsSync(), isTrue);
  });

  test('уборка находит только старые фото без записей', () async {
    photo('photos/used.jpg');
    final orphan = photo('diary/orphan.webp');
    photo('photos/fresh.jpg', old: false); // окно могло ещё не сохранить запись
    final a = await load([entry('1', 'photos/used.jpg')]);
    final found = a.unusedPhotos();
    expect(found.map((f) => f.path.replaceAll(r'\', '/').split('/').last), ['orphan.webp']);
    expect(a.deleteUnusedPhotos(found), 1);
    expect(orphan.existsSync(), isFalse);
    expect(File('${dir.path}/photos/used.jpg').existsSync(), isTrue);
    expect(File('${dir.path}/photos/fresh.jpg').existsSync(), isTrue);
  });
}
