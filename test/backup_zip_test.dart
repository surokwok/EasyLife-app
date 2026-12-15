import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:easylife/state.dart';
import 'package:flutter_test/flutter_test.dart';

/// Копия с фото: собирается по одному файлу и целиком восстанавливается.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final dirs = <Directory>[];
  Directory tmp() => Directory.systemTemp.createTempSync('easylife_zip_')..let(dirs.add);

  tearDown(() async {
    for (final d in dirs) {
      for (var i = 0; i < 20; i++) {
        try {
          d.deleteSync(recursive: true);
          break;
        } on FileSystemException {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
      }
    }
    dirs.clear();
  });

  Map<String, dynamic> data(String photo) => {
        'activeId': 'p1',
        'profiles': [
          {
            'id': 'p1',
            'name': 'Я',
            'entries': [
              {'id': '1', 'date': '2026-12-01', 'title': 'Суп', 'kcal': 200, 'p': 1, 'f': 1, 'c': 1, 'photo': photo}
            ],
          }
        ],
      };

  test('копия с фото восстанавливается в пустое приложение', () async {
    final src = tmp(), dst = tmp(), out = tmp();
    final photo = List<int>.generate(300000, (i) => i % 251);
    File('${src.path}/photos/a.jpg')
      ..createSync(recursive: true)
      ..writeAsBytesSync(photo);
    File('${src.path}/easylife_v2.json').writeAsStringSync(jsonEncode(data('photos/a.jpg')));
    final a = AppState();
    await a.loadFrom(src);
    final zip = '${out.path}/copy.zip';
    await a.writeZipTo(zip);
    expect(File('$zip.part').existsSync(), isFalse);

    final b = AppState();
    await b.loadFrom(dst);
    expect(await b.restoreFile(zip), isNull);
    expect(b.me.entries.single.title, 'Суп');
    expect(File('${dst.path}/photos/a.jpg').readAsBytesSync(), photo);
  });

  test('чужие пути в архиве не распаковываются', () async {
    final dst = tmp(), out = tmp();
    final json = utf8.encode(jsonEncode(data('photos/a.jpg')));
    final arch = Archive()
      ..addFile(ArchiveFile('data.json', json.length, json))
      ..addFile(ArchiveFile('photos/../../evil.txt', 1, [1]))
      ..addFile(ArchiveFile('other/x.jpg', 1, [1]))
      ..addFile(ArchiveFile('photos/a.jpg', 1, [7]));
    final zip = File('${out.path}/copy.zip')..writeAsBytesSync(ZipEncoder().encode(arch)!);
    final b = AppState();
    await b.loadFrom(dst);
    expect(await b.restoreFile(zip.path), isNull);
    expect(File('${dst.path}/photos/a.jpg').readAsBytesSync(), [7]);
    expect(File('${dst.path}/other/x.jpg').existsSync(), isFalse);
    expect(File('${dst.parent.path}/evil.txt').existsSync(), isFalse);
  });

  test('архив без data.json — понятная ошибка', () async {
    final dst = tmp(), out = tmp();
    final arch = Archive()..addFile(ArchiveFile('photos/a.jpg', 1, [1]));
    final zip = File('${out.path}/x.zip')..writeAsBytesSync(ZipEncoder().encode(arch)!);
    final b = AppState();
    await b.loadFrom(dst);
    expect(await b.restoreFile(zip.path), contains('нет data.json'));
    expect(File('${dst.path}/photos/a.jpg').existsSync(), isFalse);
  });
}

extension<T> on T {
  void let(void Function(T) f) => f(this);
}
