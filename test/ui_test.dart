import 'dart:io';

import 'package:finansy/bank/bank_inbox.dart';
import 'package:finansy/core/model.dart';
import 'package:finansy/core/money.dart';
import 'package:finansy/core/store.dart';
import 'package:finansy/sync/engine.dart';
import 'package:finansy/l10n.dart';
import 'package:finansy/ui/bank_page.dart';
import 'package:finansy/ui/home.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'temp.dart';

void main() {
  late Directory dir;
  late Store store;

  Future<void> open(WidgetTester t, Size size, {S lang = S.ru}) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.runAsync(() async {
      dir = Directory.systemTemp.createTempSync('finansy');
      store = await Store.open(File('${dir.path}/a'), deviceName: 'A');
    });
    addTearDown(() => removeTemp(dir));
    store.lang.value = lang.code;
    // Без FinansyApp: оно открывает порт и загружает курс.
    await t.pumpWidget(ValueListenableBuilder(
      valueListenable: store.lang,
      builder: (_, lang, _) => MaterialApp(
        locale: Locale(lang!),
        supportedLocales: S.locales,
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Home(
            store: store,
            engine: SyncEngine(store),
            inbox: BankInbox(store, dir)),
      ),
    ));
    await t.pumpAndSettle();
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

  // Самый узкий экран: длинные переводы не должны вылезать за край.
  for (final s in S.all) {
    testWidgets('все экраны на языке ${s.languageName}', (t) async {
      await open(t, const Size(320, 568), lang: s);
      final food = s.category(Category.defaults.first);
      await type(t, ['1', '2', ',', '5']);
      expect(find.text('12${s.mark}5\u00A0₽'), findsOneWidget);
      await t.tap(find.text(food).first);
      await t.pumpAndSettle();
      expect(store.ops.single.amount, 1250);
      expect(t.takeException(), null, reason: s.tabEntry);
      for (final tab in [s.tabHistory, s.tabAnalysis, s.tabForecast]) {
        await t.tap(find.text(tab).last);
        await t.pumpAndSettle();
        expect(t.takeException(), null, reason: tab);
      }
      await t.tap(find.byTooltip(s.settings));
      await t.pumpAndSettle();
      await t.scrollUntilVisible(find.text(s.showQr), 100,
          scrollable: find.byType(Scrollable).last);
      for (var i = 0; i < 8; i++) {
        await t.drag(find.byType(ListView).last, const Offset(0, -300));
        await t.pumpAndSettle();
        expect(t.takeException(), null, reason: s.settings);
      }
      expect(find.text(s.importFile), findsOneWidget);
    });
  }

  testWidgets('язык меняется в настройках', (t) async {
    await open(t, const Size(412, 915));
    await t.tap(find.byTooltip(S.ru.settings));
    await t.pumpAndSettle();
    await t.tap(find.text('Tiếng Việt'));
    await t.pumpAndSettle();
    expect(find.text(S.vi.settings), findsOneWidget);
    expect(store.lang.value, 'vi');
  });

  testWidgets('несколько трат за вчера подряд, потом снова сегодня', (t) async {
    await open(t, const Size(320, 568));
    final now = DateTime.now(), today = dayOnly(now);
    final yesterday = dayOnly(DateTime(now.year, now.month, now.day - 1));
    expect(find.textContaining('Сегодня · '), findsOneWidget);
    await t.tap(find.byTooltip(S.ru.dayBack));
    await t.pumpAndSettle();
    expect(find.textContaining('Вчера · '), findsOneWidget);
    for (final k in ['1', '2']) {
      await type(t, [k]);
      await t.tap(find.text('Продукты').first);
      await t.pumpAndSettle();
      expect(t.takeException(), null);
    }
    expect(find.textContaining('· Вчера'), findsOneWidget);
    expect(store.ops.map((o) => o.day), [yesterday, yesterday]);
    await t.tap(find.byTooltip(S.ru.toToday));
    await t.pumpAndSettle();
    await type(t, ['3']);
    await t.tap(find.text('Продукты').first);
    await t.pumpAndSettle();
    expect(store.ops.first.day, today);
    // Календарь открывается по нажатию на день.
    await t.tap(find.byKey(const Key('day')));
    await t.pumpAndSettle();
    expect(find.byType(DatePickerDialog), findsOneWidget);
  });

  testWidgets('основная валюта меняется в настройках', (t) async {
    await open(t, const Size(412, 915));
    store.addOp(
        income: false,
        amount: 5000000,
        cur: Cur.vnd,
        categoryId: 'c-food',
        day: DateTime.now());
    await t.pumpAndSettle();
    await type(t, ['1', '2', ',', '5']);
    await t.tap(find.byTooltip(S.ru.settings));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('main-VND')));
    await t.pumpAndSettle();
    expect(store.mainCur, Cur.vnd);
    await t.tap(find.byType(BackButton));
    await t.pumpAndSettle();
    // Ввод сразу в донгах (копейки начатой суммы отброшены), итоги тоже.
    expect(find.text(formatMinor(12, Cur.vnd)), findsOneWidget);
    await type(t, ['000']);
    expect(find.text(formatMinor(12000, Cur.vnd)), findsOneWidget);
    await t.tap(find.text('Анализ').last);
    await t.pumpAndSettle();
    expect(find.textContaining(formatMinor(5000000, Cur.vnd)), findsWidgets);
    // Запись осталась в своей валюте.
    expect((store.ops.single.amount, store.ops.single.cur), (5000000, Cur.vnd));
  });

  testWidgets('переименованная категория не переводится, встроенная — да',
      (t) async {
    await open(t, const Size(412, 1800), lang: S.en);
    await t.tap(find.byTooltip(S.en.settings));
    await t.pumpAndSettle();
    // Открыли и закрыли без изменений: перевод не «застыл».
    await t.tap(find.text('🛒 Groceries'));
    await t.pumpAndSettle();
    await t.tap(find.text(S.en.done));
    await t.pumpAndSettle();
    expect(S.vi.category(store.category('c-food')), 'Thực phẩm');
    await t.tap(find.text('🛒 Groceries'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'Market');
    await t.tap(find.text(S.en.done));
    await t.pumpAndSettle();
    expect(S.vi.category(store.category('c-food')), 'Market');
    expect(store.category('c-food').emoji, '🛒');
  });

  testWidgets('трата из банка: одно нажатие на категорию', (t) async {
    await open(t, const Size(320, 568));
    Op bank(String id, String note) => store.addOp(
        id: id,
        income: false,
        amount: 5200000,
        cur: Cur.vnd,
        categoryId: '',
        day: DateTime.now(),
        note: note);
    bank('n-1', 'HIGHLANDS COFFEE');
    bank('n-2', 'Перевод себе');
    await t.pumpAndSettle();
    expect(t.takeException(), null);
    await t.tap(find.text('Ждут категории: 2'));
    await t.pumpAndSettle();
    final cafe = find.descendant(
        of: find.byKey(const ValueKey('n-1')), matching: find.text('🍜 Кафе'));
    await t.scrollUntilVisible(cafe, 100,
        scrollable: find.byType(Scrollable).last);
    await t.pumpAndSettle();
    await t.tap(cafe);
    await t.pumpAndSettle();
    expect(store.category(store.ops.firstWhere((o) => o.id == 'n-1').categoryId).id,
        'c-cafe');
    final skip = find.byTooltip('Не записывать');
    await t.ensureVisible(skip);
    await t.pumpAndSettle();
    await t.tap(skip);
    await t.pumpAndSettle();
    expect(find.text('Всё разобрано'), findsOneWidget);
    expect(store.ops.length, 1);
    expect(t.takeException(), null);
  });

  for (final s in S.all) {
    for (final ios in [true, false]) {
      testWidgets('уведомления банков, ${s.code}, ${ios ? 'iPhone' : 'Android'}',
          (t) async {
        await open(t, const Size(320, 568), lang: s);
        List<Object?>? saved;
        const channel = MethodChannel('finansy/bank');
        t.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel,
            (call) async {
          if (call.method == 'choose') saved = call.arguments as List;
          return switch (call.method) {
            'access' => false,
            'chosen' => <String>[],
            'installed' => {'a.notes': 'Aaa', 'ru.sber': 'СберБанк'},
            _ => null,
          };
        });
        final inbox = BankInbox(store, dir)
          ..log = [(at: 0, text: 'Покупка 100 ₽', ok: false, hidden: true, app: '', sum: '', op: '')];
        await t.pumpWidget(MaterialApp(
          locale: Locale(s.code),
          supportedLocales: S.locales,
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: BankPage(inbox: inbox, ios: ios),
        ));
        await t.pumpAndSettle();
        expect(t.takeException(), null);
        await t.scrollUntilVisible(
            ios ? find.text('Покупка 100 ₽') : find.text('Aaa'), 200,
            scrollable: find.byType(Scrollable).first);
        expect(t.takeException(), null);
        if (ios) return;
        // Банк выше остальных приложений.
        expect(t.getTopLeft(find.text('СберБанк')).dy,
            lessThan(t.getTopLeft(find.text('Aaa')).dy));
        await t.tap(find.text('СберБанк'));
        await t.pumpAndSettle();
        expect(saved, ['ru.sber']);
      });
    }
  }
}
