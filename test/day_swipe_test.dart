import 'package:easylife/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late DateTime date;

  Future<void> open(WidgetTester t) async {
    date = DateTime(2026, 12, 14);
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: StatefulBuilder(
          builder: (context, set) => DaySwipe(
            date: date,
            onChanged: (d) => set(() => date = d),
            builder: (days) => ListView(children: [days]),
            page: (d, current) => Column(
              children: [
                SizedBox(height: 100, child: Center(child: Text('день ${d.day}'))),
                Dismissible(
                  key: ValueKey('r${d.day}'),
                  direction: DismissDirection.endToStart,
                  confirmDismiss: (_) async => false,
                  child: SizedBox(height: 80, width: double.infinity, child: Text('запись ${d.day}')),
                ),
              ],
            ),
          ),
        ),
      ),
    ));
  }

  testWidgets('влево — следующий день, вправо — предыдущий', (t) async {
    await open(t);
    await t.fling(find.text('день 14'), const Offset(-400, 0), 1000);
    await t.pumpAndSettle();
    expect(date, DateTime(2026, 12, 15));
    expect(find.text('день 15'), findsOneWidget);
    expect(find.text('день 14'), findsNothing);

    await t.fling(find.text('день 15'), const Offset(400, 0), 1000);
    await t.pumpAndSettle();
    expect(date, DateTime(2026, 12, 14));
    expect(find.text('день 14'), findsOneWidget);
  });

  testWidgets('соседний день виден, пока тянешь; короткое движение не листает', (t) async {
    await open(t);
    final g = await t.startGesture(t.getCenter(find.text('день 14')));
    await g.moveBy(const Offset(-40, 0));
    await g.moveBy(const Offset(-80, 0));
    await t.pump(const Duration(seconds: 1));
    expect(find.text('день 15'), findsOneWidget);
    await g.up();
    await t.pumpAndSettle();
    expect(date, DateTime(2026, 12, 14));
    expect(find.text('день 15'), findsNothing);
  });

  testWidgets('пустое место внизу тоже листает', (t) async {
    await open(t);
    await t.flingFrom(const Offset(400, 500), const Offset(-400, 0), 1000);
    await t.pumpAndSettle();
    expect(date, DateTime(2026, 12, 15));
  });

  testWidgets('свайп по записи не листает дни', (t) async {
    await open(t);
    for (final dx in [-400.0, 400.0]) {
      await t.fling(find.text('запись 14'), Offset(dx, 0), 1000);
      await t.pumpAndSettle();
      expect(date, DateTime(2026, 12, 14));
    }
  });
}
