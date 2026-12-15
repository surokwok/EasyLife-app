import 'package:easylife/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  DateTime? result;
  var done = false;

  Future<void> open(WidgetTester t, DateTime init, {DateTime? first, DateTime? last}) async {
    await initializeDateFormatting('ru');
    result = null;
    done = false;
    t.view.physicalSize = const Size(500, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await pickDate(context, init, first: first, last: last);
              done = true;
            },
            child: const Text('открыть'),
          ),
        ),
      ),
    ));
    await t.tap(find.text('открыть'));
    await t.pumpAndSettle();
  }

  Future<void> press(WidgetTester t, Finder f) async {
    await t.tap(f);
    await t.pumpAndSettle();
  }

  testWidgets('выбор дня и «Выбрать»', (t) async {
    await open(t, DateTime(2026, 11, 10), last: DateTime(2026, 11, 20));
    await press(t, find.text('12'));
    await press(t, find.text('Выбрать'));
    expect(result, DateTime(2026, 11, 12));
  });

  testWidgets('«Отмена» возвращает null', (t) async {
    await open(t, DateTime(2026, 11, 10));
    await press(t, find.text('12'));
    await press(t, find.text('Отмена'));
    expect(done, true);
    expect(result, null);
  });

  testWidgets('день вне диапазона не выбирается, следующий месяц закрыт', (t) async {
    await open(t, DateTime(2026, 11, 10), last: DateTime(2026, 11, 20));
    await press(t, find.text('25'));
    await press(t, find.byIcon(Icons.chevron_right));
    expect(find.text('Ноябрь'), findsOneWidget);
    await press(t, find.text('Выбрать'));
    expect(result, DateTime(2026, 11, 10));
  });

  testWidgets('дата рождения: год, потом месяц и день', (t) async {
    await open(t, DateTime(2000), first: DateTime(1930), last: DateTime(2026, 12, 15));
    await press(t, find.text('Январь'));
    await press(t, find.text('1990'));
    await press(t, find.text('Март'));
    await press(t, find.text('7'));
    await press(t, find.text('Выбрать'));
    expect(result, DateTime(1990, 3, 7));
  });
}
