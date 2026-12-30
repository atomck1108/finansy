import 'dart:io';

import 'package:finansy/core/money.dart';
import 'package:finansy/core/store.dart';
import 'package:finansy/sync/engine.dart';
import 'package:finansy/ui/home.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory dir;
  late Store store;

  Future<void> open(WidgetTester t, Size size) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.runAsync(() async {
      dir = Directory.systemTemp.createTempSync('finansy');
      store = await Store.open(File('${dir.path}/a'), deviceName: 'A');
    });
    addTearDown(() => dir.deleteSync(recursive: true));
    await t.pumpWidget(MaterialApp(
        home: Home(store: store, engine: SyncEngine(store))));
  }

  Future<void> type(WidgetTester t, List<String> keys) async {
    for (final k in keys) {
      await t.tap(find.byKey(Key('key-$k')));
      await t.pump();
    }
  }

  // Маленький iPhone SE и обычный Android.
  for (final size in const [Size(320, 568), Size(375, 667), Size(412, 915)]) {
    testWidgets('трата в донгах: сумма и категория, $size', (t) async {
      await open(t, size);
      await t.tap(find.text('₫').first);
      await t.pumpAndSettle();
      await type(t, ['4', '5', '000']);
      await t.tap(find.text('Продукты').first);
      await t.pumpAndSettle();
      final o = store.ops.single;
      expect((o.amount, o.cur, o.categoryId, o.income),
          (45000, Cur.vnd, 'c-food', false));
      for (final tab in ['История', 'Анализ', 'Прогноз']) {
        await t.tap(find.text(tab).last);
        await t.pumpAndSettle();
        expect(t.takeException(), null, reason: tab);
      }
    });
  }

  testWidgets('без суммы не записывает; доход; отмена', (t) async {
    await open(t, const Size(412, 915));
    await t.tap(find.text('Продукты').first);
    await t.pumpAndSettle();
    expect(store.ops, isEmpty);
    expect(find.text('Сначала наберите сумму'), findsOneWidget);

    await t.tap(find.text('Доход'));
    await t.pumpAndSettle();
    await type(t, ['1', '0', ',', '5']);
    await t.tap(find.text('Зарплата').first);
    await t.pumpAndSettle();
    expect(store.ops.single.amount, 1050);
    expect(store.ops.single.income, true);
    await t.tap(find.text('Отменить'));
    await t.pumpAndSettle();
    expect(store.ops, isEmpty);
  });

  testWidgets('прогноз от введённого дохода', (t) async {
    await open(t, const Size(412, 1400));
    store.addOp(
        income: false,
        amount: 70000,
        cur: Cur.rub,
        categoryId: 'c-food',
        day: DateTime.now());
    await t.pump();
    await t.tap(find.text('Прогноз').last);
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('whatif-income')), '10000');
    await t.pumpAndSettle();
    expect(find.text('средний ${formatMinor(70000, Cur.rub)}'), findsOneWidget);
    // Расход — средний, 700 ₽: остаётся 9300 ₽.
    expect(find.text(formatMinor(930000, Cur.rub)), findsOneWidget);
    expect(find.text(formatMajor(9300 * 12, Cur.rub)), findsOneWidget);
    // Свой расход вместо среднего.
    await t.enterText(find.byKey(const Key('whatif-expense')), '4000');
    await t.pumpAndSettle();
    expect(find.text(formatMinor(600000, Cur.rub)), findsOneWidget);
  });
}
