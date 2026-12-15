import 'dart:convert';
import 'dart:typed_data';

import 'models.dart';

/// Шаблон для импорта: разделитель «;» (так Excel в русской локали открывает и сохраняет CSV), UTF-8 с BOM.
Uint8List csvTemplateBytes() {
  const text = 'дата;калории;белки;жиры;углеводы\r\n'
      '01.01.2026;2500;130;70;300\r\n'
      '02.01.2026;2300;120;65;280\r\n';
  return Uint8List.fromList([0xEF, 0xBB, 0xBF, ...utf8.encode(text)]);
}

/// Декодирование файла: UTF-8, а если не вышло — Windows-1251 (старый «CSV» из Excel).
String decodeCsvBytes(Uint8List bytes) {
  String text;
  try {
    text = utf8.decode(bytes);
  } catch (_) {
    final b = StringBuffer();
    for (final x in bytes) {
      if (x >= 0xC0) {
        b.writeCharCode(0x410 + (x - 0xC0));
      } else if (x == 0xA8) {
        b.writeCharCode(0x401);
      } else if (x == 0xB8) {
        b.writeCharCode(0x451);
      } else {
        b.writeCharCode(x);
      }
    }
    text = b.toString();
  }
  if (text.isNotEmpty && text.codeUnitAt(0) == 0xFEFF) text = text.substring(1);
  return text;
}

class CsvRow {
  final String date; // yyyy-MM-dd
  final Macros m;
  const CsvRow(this.date, this.m);
}

class CsvParse {
  final List<CsvRow> rows;
  final List<String> errors;
  final int duplicates;
  const CsvParse(this.rows, this.errors, this.duplicates);
}

List<String> _splitLine(String line, String delim) {
  final out = <String>[];
  final cur = StringBuffer();
  var q = false;
  for (var i = 0; i < line.length; i++) {
    final ch = line[i];
    if (ch == '"') {
      if (q && i + 1 < line.length && line[i + 1] == '"') {
        cur.write('"');
        i++;
      } else {
        q = !q;
      }
    } else if (ch == delim && !q) {
      out.add(cur.toString());
      cur.clear();
    } else {
      cur.write(ch);
    }
  }
  out.add(cur.toString());
  return out.map((e) => e.trim()).toList();
}

String _detectDelimiter(String header) {
  var best = ';', bestN = -1;
  for (final d in [';', ',', '\t']) {
    var n = 0, q = false;
    for (final ch in header.split('')) {
      if (ch == '"') q = !q;
      if (ch == d && !q) n++;
    }
    if (n > bestN) {
      bestN = n;
      best = d;
    }
  }
  return best;
}

double? _num(String s) {
  var t = s.replaceAll(RegExp(r'[\s ]'), '');
  if (t.isEmpty) return null;
  t = t.replaceAll(',', '.');
  final v = double.tryParse(t);
  return v == null || !v.isFinite ? null : v;
}

String? _date(String raw) {
  final s = raw.trim();
  int? y, m, d;
  var r = RegExp(r'^(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})(?!\d)').firstMatch(s);
  if (r != null) {
    y = int.parse(r.group(1)!);
    m = int.parse(r.group(2)!);
    d = int.parse(r.group(3)!);
  } else {
    r = RegExp(r'^(\d{1,2})[-/.](\d{1,2})[-/.](\d{4}|\d{2})(?!\d)').firstMatch(s);
    if (r != null) {
      d = int.parse(r.group(1)!);
      m = int.parse(r.group(2)!);
      y = int.parse(r.group(3)!);
      if (y < 100) y += 2000;
    } else if (RegExp(r'^\d{5}$').hasMatch(s)) {
      // порядковый номер даты Excel
      final dt = DateTime.utc(1899, 12, 30).add(Duration(days: int.parse(s)));
      y = dt.year;
      m = dt.month;
      d = dt.day;
    }
  }
  if (y == null || m == null || d == null) return null;
  if (y < 2000 || y > 2100) return null;
  final dt = DateTime(y, m, d);
  if (dt.year != y || dt.month != m || dt.day != d) return null;
  return dkey(dt);
}

const _dateNames = ['дата', 'date', 'день'];
const _kcalNames = ['калории', 'калорий', 'ккал', 'kcal', 'calories', 'кал'];
const _pNames = ['белки', 'белок', 'protein', 'proteins', 'б'];
const _fNames = ['жиры', 'жир', 'fat', 'fats', 'ж'];
const _cNames = ['углеводы', 'углевод', 'carbs', 'carbohydrates', 'у'];

int _find(List<String> head, List<String> names) => head.indexWhere((h) => names.contains(h));

CsvParse parseCsv(String text) {
  final lines = text.split(RegExp(r'\r?\n')).where((l) => l.trim().isNotEmpty).toList();
  final errors = <String>[];
  if (lines.isEmpty) return const CsvParse([], ['Файл пустой'], 0);

  final delim = _detectDelimiter(lines.first);
  var iDate = 0, iK = 1, iP = 2, iF = 3, iC = 4;
  var start = 0;

  final head = _splitLine(lines.first, delim).map((e) => e.toLowerCase()).toList();
  if (_find(head, _dateNames) >= 0) {
    start = 1;
    iDate = _find(head, _dateNames);
    iK = _find(head, _kcalNames);
    iP = _find(head, _pNames);
    iF = _find(head, _fNames);
    iC = _find(head, _cNames);
    if (iK < 0 && iP < 0 && iF < 0 && iC < 0) {
      return const CsvParse([], ['Не нашёл колонки «калории», «белки», «жиры», «углеводы» в первой строке'], 0);
    }
  } else if (head.length == 4) {
    // старый формат без жиров: дата, калории, белки, углеводы
    iC = 3;
    iF = -1;
  }

  final byDate = <String, CsvRow>{};
  var dups = 0;
  for (var n = start; n < lines.length; n++) {
    final cells = _splitLine(lines[n], delim);
    String at(int i) => (i >= 0 && i < cells.length) ? cells[i] : '';
    final date = _date(at(iDate));
    if (date == null) {
      errors.add('строка ${n + 1}: не понял дату «${at(iDate)}»');
      continue;
    }
    if (date.compareTo(dkey(DateTime.now())) > 0) {
      errors.add('строка ${n + 1}: дата в будущем «${at(iDate)}»');
      continue;
    }
    final bad = <String>[
      for (final (name, i) in [('калории', iK), ('белки', iP), ('жиры', iF), ('углеводы', iC)])
        if (at(i).trim().isNotEmpty && _num(at(i)) == null) '$name «${at(i).trim()}»',
    ];
    if (bad.isNotEmpty) {
      errors.add('строка ${n + 1}: не число — ${bad.join(', ')}');
      continue;
    }
    final p = _num(at(iP)) ?? 0;
    final f = _num(at(iF)) ?? 0;
    final c = _num(at(iC)) ?? 0;
    var k = _num(at(iK));
    if (k == null) {
      if (p > 0 || f > 0 || c > 0) {
        k = 4 * p + 9 * f + 4 * c;
      } else {
        errors.add('строка ${n + 1}: нет калорий');
        continue;
      }
    }
    if (k < 0 || p < 0 || f < 0 || c < 0 || k > 10000 || p > 1000 || f > 1000 || c > 1000) {
      errors.add('строка ${n + 1}: странные значения');
      continue;
    }
    if (byDate.containsKey(date)) dups++;
    byDate[date] = CsvRow(date, Macros(k, p, f, c));
  }
  final rows = byDate.values.toList()..sort((a, b) => a.date.compareTo(b.date));
  return CsvParse(rows, errors, dups);
}
