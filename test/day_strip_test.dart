import 'package:easylife/state.dart';
import 'package:easylife/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('открытый календарь переходит на месяц выбранного дня', (t) async {
    await initializeDateFormatting('ru');
    app.selectDate(DateTime(2026, 12, 1));
    await t.pumpWidget(MaterialApp(
      home: Scaffold(body: ListView(children: [DayStrip(marked: (_) => false, progress: (_) => 0.5)])),
    ));
    // открыть календарь за полоску-ручку под днями
    await t.tapAt(Offset(400, t.getRect(find.byType(DayStrip)).bottom - 12));
    await t.pumpAndSettle();
    expect(find.text('Декабрь'), findsOneWidget);

    app.selectDate(DateTime(2026, 11, 30));
    await t.pumpAndSettle();
    expect(find.text('Ноябрь'), findsOneWidget);
    expect(find.text('Декабрь'), findsNothing);
  });

  testWidgets('шапка календаря помещается на узком экране', (t) async {
    await initializeDateFormatting('ru');
    app.selectDate(DateTime(2026, 9, 10)); // не текущий месяц — есть кнопка «Сегодня»
    t.view.physicalSize = const Size(320, 700);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      home: Scaffold(body: ListView(children: [DayStrip(marked: (_) => false)])),
    ));
    await t.tapAt(Offset(160, t.getRect(find.byType(DayStrip)).bottom - 12));
    await t.pumpAndSettle();
    expect(find.text('Сегодня'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('в календаре видны значки тренировок и вес', (t) async {
    await initializeDateFormatting('ru');
    app.selectDate(DateTime(2026, 11, 20));
    t.view.physicalSize = const Size(500, 700); // тестовый шрифт шире настоящего
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ListView(children: [
          DayStrip(
            marked: (_) => false,
            progress: (_) => 0.5,
            badges: (d) => (workout: d == '2026-11-10', cardio: d == '2026-11-10'),
            caption: (d) => d == '2026-11-11' ? '63.4' : null,
          ),
        ]),
      ),
    ));
    await t.tapAt(Offset(250, t.getRect(find.byType(DayStrip)).bottom - 12));
    await t.pumpAndSettle();
    expect(find.text('63.4'), findsOneWidget);
    expect(find.byIcon(Icons.local_fire_department), findsNWidgets(2)); // клетка и подпись внизу
    expect(find.byIcon(Icons.directions_run), findsNWidgets(2));
    expect(find.text('перебор'), findsNothing);
    expect(t.takeException(), isNull);
  });
}
