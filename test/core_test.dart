import 'dart:convert';
import 'dart:io';

import 'package:finansy/core/model.dart';
import 'package:finansy/core/money.dart';
import 'package:finansy/core/rates_api.dart';
import 'package:finansy/core/stats.dart';
import 'package:finansy/core/store.dart';
import 'package:finansy/l10n.dart';
import 'package:finansy/ui/settings_page.dart' show splitEmoji;
import 'package:flutter_test/flutter_test.dart';

import 'temp.dart';

const rates = Rates(rub: 80, vnd: 24000);

Op op(int amount, DateTime day,
        {bool income = false, Cur cur = Cur.rub, String cat = 'c-food'}) =>
    Op(
        id: '$amount$day$cat',
        income: income,
        amount: amount,
        cur: cur,
        categoryId: cat,
        day: dayOnly(day),
        rates: rates);

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('finansy'));
  tearDown(() => removeTemp(dir));

  test('разбор и показ сумм', () {
    expect(parseAmount('1 250,5', Cur.rub), 125050);
    expect(parseAmount('0,07', Cur.usd), 7);
    expect(parseAmount('45000', Cur.vnd), 45000);
    for (final bad in ['', '0', '0,00', ',', 'abc', '-5', '1,234']) {
      expect(parseAmount(bad, Cur.rub), null, reason: bad);
    }
    expect(parseAmount('1,5', Cur.vnd), null);
    String plain(String s) => s.replaceAll('\u00A0', ' ');
    expect(plain(formatMinor(125050, Cur.rub)), '1 250,50 ₽');
    expect(plain(formatMinor(1200000, Cur.vnd)), '1 200 000 ₫');
    expect(plain(formatMinor(-500, Cur.usd)), '−5 \$');
    expect(plain(formatMajor(3.456, Cur.usd)), '3,46 \$');
  });

  test('переводы: точка в донгах делит разряды, каждая категория переведена',
      () {
    expect(parseAmount('45.000', Cur.vnd), 45000);
    expect(parseAmount('1,250,000', Cur.vnd), 1250000);
    expect(parseAmount('45.5', Cur.vnd), null);
    expect(parseAmount('45.50', Cur.usd), 4550);
    expect(S.en.minor(125050, Cur.usd), '1\u00A0250.50\u00A0\$');
    expect(S.vi.day(DateTime(2020, 3, 5)), '5 tháng 3 năm 2020');
    for (final s in [S.vi, S.en]) {
      for (final c in Category.defaults) {
        expect(s.category(c), isNot(c.name), reason: c.id);
      }
    }
  });

  test('пересчёт валют', () {
    expect(rates.convert(8000, Cur.rub, Cur.usd), 1);
    expect(rates.convert(8000, Cur.rub, Cur.vnd), 24000);
    expect(rates.convert(24000, Cur.vnd, Cur.rub), 80);
    expect(rates.convert(150, Cur.usd, Cur.usd), 1.5);
  });

  test('месяц: доли категорий по убыванию в сумме дают 100%', () {
    final s = MonthStats([
      op(30000, DateTime(2026, 12, 5)), // 300 ₽
      op(150000, DateTime(2026, 12, 6), cur: Cur.vnd, cat: 'c-cafe'), // 500 ₽
      op(250, DateTime(2026, 12, 7), cur: Cur.usd, cat: 'c-home'), // 200 ₽
      op(400000, DateTime(2026, 12, 1), income: true, cat: 'i-salary'),
      op(999900, DateTime(2026, 11, 30)),
    ], 2026, 12, Cur.rub);
    expect(s.expense, 1000);
    expect(s.income, 4000);
    expect(s.saved, 3000);
    expect(s.savedShare, 0.75);
    expect(s.expenseShares.map((c) => c.categoryId),
        ['c-cafe', 'c-food', 'c-home']);
    expect(s.expenseShares.map((c) => c.share), [0.5, 0.3, 0.2]);
  });

  test('средний месяц и прогноз', () {
    final now = DateTime(2026, 12, 30);
    // 90 дней по 100 ₽ и три зарплаты по 10 000 ₽.
    final a = Averages([
      for (var i = 0; i < 90; i++) op(10000, now.subtract(Duration(days: i))),
      for (final i in [0, 30, 60])
        op(1000000, now.subtract(Duration(days: i)), income: true),
      op(5000000, now.subtract(const Duration(days: 200))),
      op(5000000, now.add(const Duration(days: 3))),
    ], now, Cur.rub);
    expect(a.days, 90);
    expect(a.rough, false);
    expect(a.expense, closeTo(100 * daysInMonth, 0.01));
    expect(a.income, closeTo(30000 / 90 * daysInMonth, 0.01));
    expect(forecast(5000, 3000, 12), 24000);
    expect(forecast(3000, 5000, 6), -12000);
  });

  test('короткая история не раздувает зарплату и первую покупку', () {
    final now = DateTime(2026, 12, 30);
    final a = Averages(
        [op(1000000, now, income: true), op(70000, now)], now, Cur.rub);
    expect(a.rough, true);
    expect(a.income, closeTo(10000, 0.01));
    // Единственная трата в категории (аренда) считается один раз.
    expect(a.expense, closeTo(700, 0.01));
    // Повторилась в другой день — растягиваем на месяц.
    final b = Averages([
      op(70000, now),
      op(70000, now.subtract(const Duration(days: 9))),
    ], now, Cur.rub);
    expect(b.expense, closeTo(1400 / 10 * daysInMonth, 0.01));
    expect(Averages(const [], now, Cur.rub).empty, true);
  });

  test('данные переживают перезапуск, повреждённый файл не затирается',
      () async {
    final f = File('${dir.path}/ledger.json');
    final s = await Store.open(f, deviceName: 'A');
    s.addOp(
        income: false,
        amount: 100,
        cur: Cur.usd,
        categoryId: 'c-food',
        day: DateTime(2026, 12, 30),
        note: 'кофе');
    s.setLang('vi');
    await s.save();
    final again = await Store.open(f, deviceName: 'X');
    expect(again.ops.single.note, 'кофе');
    expect(again.deviceName, 'A');
    expect(again.lang.value, 'vi');
    expect(again.ledgerKey, s.ledgerKey);

    await s.save(); // теперь и предыдущая копия содержит запись
    f.writeAsStringSync('{"обрыв');
    expect((await Store.open(f, deviceName: 'X')).ops.length, 1,
        reason: 'берём предыдущую копию');
    File('${f.path}.bak').writeAsStringSync('тоже');
    await expectLater(
        Store.open(f, deviceName: 'X'), throwsA(isA<StoreDamaged>()));
    expect(f.readAsStringSync(), '{"обрыв');
  });

  test('основная валюта: с неё начинаем после запуска', () async {
    final f = File('${dir.path}/ledger.json');
    var s = await Store.open(f, deviceName: 'A');
    // Пока не выбрана, помним последние.
    s.setInputCur(Cur.usd);
    await s.save();
    s = await Store.open(f, deviceName: 'A');
    expect((s.inputCur, s.viewCur, s.mainCur), (Cur.usd, Cur.rub, Cur.rub));

    s.setMainCur(Cur.vnd);
    expect((s.inputCur, s.viewCur, s.mainCur), (Cur.vnd, Cur.vnd, Cur.vnd));
    // Разовая смена основную не трогает.
    s.setInputCur(Cur.usd);
    s.setViewCur(Cur.rub);
    expect(s.mainCur, Cur.vnd);
    await s.save();
    s = await Store.open(f, deviceName: 'A');
    expect((s.inputCur, s.viewCur, s.mainCur), (Cur.vnd, Cur.vnd, Cur.vnd));
  });

  test('ошибка записи видна и проходит после удачной', () async {
    final s = await Store.open(File('${dir.path}/ledger.json'), deviceName: 'A');
    final block = Directory('${dir.path}/ledger.json.tmp')..createSync();
    await s.save();
    expect(s.saveFailed, true);
    block.deleteSync();
    await s.save();
    expect(s.saveFailed, false);
  });

  test('слияние не зависит от порядка, удаление не воскресает', () async {
    final a = await Store.open(File('${dir.path}/a'), deviceName: 'A');
    final b = await Store.open(File('${dir.path}/b'), deviceName: 'B');
    final o = a.addOp(
        income: false,
        amount: 100,
        cur: Cur.rub,
        categoryId: 'c-food',
        day: DateTime(2026, 12, 30));
    final old = a.record(o.id)!;
    b.merge([old.toJson()]);
    expect(b.ops.length, 1);
    b.deleteOp(o.id);
    expect(b.merge([old.toJson()]), 0);
    expect(b.ops, isEmpty);
    a.merge(b.records);
    expect(a.ops, isEmpty);
    expect(a.merge(b.records), 0);
    expect(a.merge([null, 5, <String, dynamic>{}, {'id': 'x'}]), 0);
    await a.save();
    await b.save();
  });

  test('файл: повторная загрузка ничего не удваивает', () async {
    final a = await Store.open(File('${dir.path}/a'), deviceName: 'A');
    final b = await Store.open(File('${dir.path}/b'), deviceName: 'B');
    a.addOp(
        income: true,
        amount: 5,
        cur: Cur.vnd,
        categoryId: 'i-salary',
        day: DateTime(2026, 1, 1));
    expect(b.importJson(a.exportJson()), 1);
    expect(b.importJson(a.exportJson()), 0);
    expect(a.exportJson(), isNot(contains(base64Encode(a.ledgerKey))));
    expect(() => b.importJson('{}'), throwsFormatException);
    await a.save();
    await b.save();
  });

  test('ответ источника курсов', () {
    final r = parseRates(
        '{"result":"success","rates":{"RUB":82.05,"VND":25954,"EUR":1}}');
    expect(r.rub, 82.05);
    expect(() => parseRates('{"result":"error"}'), throwsFormatException);
  });

  test('значок категории', () {
    expect(splitEmoji('🐱 Кот'), ('🐱', 'Кот'));
    expect(splitEmoji('Кот'), (null, 'Кот'));
  });
}
