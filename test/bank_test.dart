import 'dart:convert';
import 'dart:io';

import 'package:finansy/bank/bank_inbox.dart';
import 'package:finansy/bank/bank_text.dart';
import 'package:finansy/core/money.dart';
import 'package:finansy/core/store.dart';
import 'package:flutter_test/flutter_test.dart';

/// Знак: минус — расход, плюс — доход. Сумма в минимальных единицах.
const samples = [
  // Россия
  ('', 'Покупка на 802.00 RUB, карта *3349. Доступно 5297.64 RUB', -80200, Cur.rub, ''),
  ('Т-Банк', 'Покупка 89,90 RUB, карта *4321. Пятёрочка. Доступно 5 000 RUB', -8990, Cur.rub, 'Пятёрочка'),
  ('Т-Банк', 'Покупка, карта *2552. 56 RUB. STOLOVAYA. Доступно 65,3 RUB', -5600, Cur.rub, 'STOLOVAYA'),
  ('Т-Банк', 'Покупка на 3\u202F073 ₽. Ozon. Доступно 1\u202F215 ₽', -307300, Cur.rub, 'Ozon'),
  ('Сбер', 'Покупка 1 234,50 ₽. Пятёрочка. Карта *4321', -123450, Cur.rub, 'Пятёрочка'),
  ('900', 'MIR-5424 18:43 Покупка 164р GURMAN Баланс: 10 789.8р', -16400, Cur.rub, 'GURMAN'),
  ('', 'Пополнение. Счет RUB. 3535,96 ₽. Др. банк. Доступно 3535,96 ₽', 353596, Cur.rub, null),
  ('', 'Перевод от Иван И. 1 500 ₽. Баланс 10 000 ₽', 150000, Cur.rub, null),
  ('', 'Перевод. Счет RUB. 250 ₽. Милана Н. Баланс 0 ₽', -25000, Cur.rub, null),
  ('', 'Отмена покупки на 155.00 RUB Поехали!. Доступно 5000.00 RUB', 15500, Cur.rub, null),
  ('Альфа-Банк', 'Списание со счёта 4*9211 Perevod на 34.00 RUR Получатель 795*8425 10.11.2026 19:08:47', -3400, Cur.rub, null),
  ('', 'Покупка на 3300.97 RUB, карта *3349. Кешбэк баллами Плюса: 99. Доступно 3886.30 RUB.', -330097, Cur.rub, null),
  ('ВТБ', 'Поступление 1500р Счет*1234 от ИВАН И. Баланс 5000р', 150000, Cur.rub, null),
  // Транслит в SMS
  ('900', 'Pokupka. Karta *1111. 1250.50 RUB. PYATEROCHKA. Dostupno 54321.10 RUB', -125050, Cur.rub, 'PYATEROCHKA'),
  ('901', 'Oplata 450 RUB. Karta *1111. YANDEX TAXI. Balans 53871.10 RUB', -45000, Cur.rub, 'YANDEX TAXI'),
  ('900', 'Zachislenie 20000 RUB. Schet *1111. Balans 73871.10 RUB', 2000000, Cur.rub, null),
  ('900', 'Vozvrat pokupki 450 RUB. OZON. Balans 73871.10 RUB', 45000, Cur.rub, null),
  // Вьетнам
  ('MB Bank', 'TK 01xxx789|GD: -52,000VND 10/12/26 15:14 |SD: 1,234,567VND|ND: HIGHLANDS COFFEE', -52000, Cur.vnd, 'HIGHLANDS COFFEE'),
  ('Vietcombank', 'So du TK VCB 0123456789 +2,000,000 VND luc 10-12-2026 15:14:00. Ref MBVCB.123', 2000000, Cur.vnd, null),
  ('Vietcombank', 'Số dư TK VCB 0123456789 -45,000 VND lúc 10-12-2026 15:14:00. Số dư 1,200,000 VND. Ref MBVCB.123', -45000, Cur.vnd, null),
  ('Vietcombank', 'SD TK 0011002233 -85,000VND luc 31-12-2026 08:15:10. SD 2,345,678VND. Ref HIGHLANDS COFFEE', -85000, Cur.vnd, 'HIGHLANDS COFFEE'),
  ('Vietcombank', 'SD TK 0011002233 -85,000VND luc 31-12-2026 08:15:10. SD 2,345,678VND. Ref MBVCB.7654321.tra sua', -85000, Cur.vnd, 'tra sua'),
  ('+ VND 10,000', 'Account: ******1111\nBalance: VND 1,500,954\nchuyen tien', 10000, Cur.vnd, 'chuyen tien'),
  ('- VND 150,000', 'Account: ******1111\nBalance: VND 1,500,954\nGRAB', -150000, Cur.vnd, 'GRAB'),
  ('TPBank Mobile', 'TK: xxxx1234567\n(TPBank): 08/12/26;15:15\nPS:-2.000VND\nSD: 90.000VND\nND: tra sua', -2000, Cur.vnd, 'tra sua'),
  ('ACB', 'ACB: TK 6529871(VND) + 2,000 luc 22:19 01/12/2026. So du 74,611. GD: ABC', 2000, Cur.vnd, 'ABC'),
  ('MoMo', 'Thanh toán thành công 35.000đ cho Circle K', -35000, Cur.vnd, null),
  ('MoMo', 'Bạn đã nhận 50.000 ₫ từ Lan', 50000, Cur.vnd, null),
  // Доллары и Apple Wallet
  ('Bank', r'You paid $12.50 at Starbucks', -1250, Cur.usd, null),
  ('Visa', 'Circle K\n₫45,000', -45000, Cur.vnd, 'Circle K'),
];

const notOperations = [
  ('Сбер', 'Код для оплаты 500 ₽: 1234. Никому не сообщайте'),
  ('Т-Банк', 'Отказ. Недостаточно средств. Покупка 500 ₽'),
  ('Т-Банк', 'Куртки и пуховики от 2 184 ₽'),
  ('Ozon', '+1000 ₽ у вас на счёте. Потратьте на покупку одежды до 29 октября'),
  ('Сбер', 'Баланс карты *1234: 10 000 ₽'),
  ('Techcombank', 'Cập nhật mức phí SMS biến động số dư: 15.000 đồng/tháng'),
  ('MB', 'Ma xac thuc OTP 123456 cho giao dich 500,000 VND'),
  ('Банк', 'Завтра спишем 990 ₽ за подписку'),
  ('777', 'Skidka 50%! Kredit do 300000 RUB bez spravok, zhmi'),
  ('900', 'Kod 1234. Pokupka 500 RUB OZON. Nikomu ne soobshchayte'),
  ('900', 'Otkaz. Nedostatochno sredstv. Pokupka 500 RUB'),
  ('Банк', 'Мы обновили приложение'),
];

void main() {
  for (final (title, body, amount, cur, note) in samples) {
    test('операция: $body', () {
      final t = parseBankText(title, body);
      expect(t, isNotNull);
      expect((t!.income ? t.amount : -t.amount, t.cur), (amount, cur));
      if (note != null) expect(t.note, note);
      expect(t.note, isNot(matches(RegExp('Доступно|Баланс|SD:|Balans|Dostupno'))));
    });
  }

  for (final (title, body) in notOperations) {
    test('не операция: $body',
        () => expect(parseBankText(title, body), null));
  }

  group('очередь', () {
    late Directory dir;
    late Store store;
    late BankInbox inbox;
    var n = 0;

    setUp(() async {
      dir = Directory.systemTemp.createTempSync('finansy');
      store = await Store.open(File('${dir.path}/a'), deviceName: 'A');
      inbox = BankInbox(store, dir);
    });
    tearDown(() async {
      await store.save();
      dir.deleteSync(recursive: true);
    });

    void push(String text, DateTime at,
        {String title = 'Банк', bool hidden = false}) {
      final q = Directory('${dir.path}/inbox')..createSync();
      File('${q.path}/${n++}.json').writeAsStringSync(jsonEncode({
        'title': title,
        'text': text,
        'at': at.millisecondsSinceEpoch,
        'hidden': hidden,
      }));
    }

    final day = DateTime(2026, 12, 30, 12);

    test('трата ждёт категории и не двоится', () async {
      const text = 'Покупка 100 ₽. Кофейня. Доступно 900 ₽';
      push(text, day);
      push(text, day.add(const Duration(minutes: 5)));
      push('Текст скрыт', day);
      await inbox.drain();
      final o = store.pending.single;
      expect((o.amount, o.note, o.day), (10000, 'Кофейня', DateTime.utc(2026, 12, 30)));
      expect(inbox.log.map((e) => e.ok), [true, true]);
      expect(Directory('${dir.path}/inbox').listSync(), isEmpty);

      // Удалённая (например, перевод себе) не возвращается.
      store.deleteOp(o.id);
      push(text, day);
      await inbox.drain();
      expect(store.pending, isEmpty);
    });

    test('одинаковые покупки без остатка в разное время — разные', () async {
      push('Покупка 50 ₽. Метро', day);
      push('Покупка 50 ₽. Метро', day.add(const Duration(hours: 2)));
      await inbox.drain();
      expect(store.pending.length, 2);
    });

    test('одно уведомление на двух телефонах — одна запись', () async {
      final other = await Store.open(File('${dir.path}/b'), deviceName: 'B');
      const text = 'Покупка 100 ₽. Кофейня. Доступно 900 ₽';
      push(text, day);
      await inbox.drain();
      push(text, day.add(const Duration(seconds: 40)));
      await BankInbox(other, dir).drain();
      store.merge(other.records.toList());
      expect(store.pending.length, 1);
      await other.save();
    });

    test('категория подсказывается по прошлой такой же трате', () async {
      push('Покупка 100 ₽. Кофейня', day);
      await inbox.drain();
      final o = store.pending.single;
      expect(store.suggestCategory(o), null);
      store.updateOp(o.withCategory('c-cafe'));
      expect(store.pending, isEmpty);
      push('Покупка 150 ₽. Кофейня', day.add(const Duration(days: 1)));
      await inbox.drain();
      expect(store.suggestCategory(store.pending.single), 'c-cafe');
    });

    test('скрытый телефоном текст: предупреждаем, пока не увидят', () async {
      push('Покупка 100 ₽ скрыта', day, title: '', hidden: true);
      await inbox.drain();
      expect((inbox.hidden, inbox.hiddenUnseen), (true, true));
      expect(store.pending, isEmpty);
      await inbox.seen();
      expect((inbox.hidden, inbox.hiddenUnseen), (true, false));

      // После перезапуска не напоминаем о том же, о новом — напоминаем.
      final again = BankInbox(store, dir);
      await again.start();
      expect((again.hidden, again.hiddenUnseen), (true, false));
      final next = day.add(const Duration(hours: 1));
      push('скрыто', next, title: '', hidden: true);
      await again.drain();
      expect(again.hiddenUnseen, true);

      // То же уведомление пришло целиком: предупреждать не о чем.
      push('Покупка 100 ₽. Кофейня', next);
      await again.drain();
      expect((again.hidden, again.log.length), (false, 2));
      expect(store.pending.length, 1);
      again.dispose();
    });

    test('пришедшее при открытом приложении разбирается сразу', () async {
      await inbox.start();
      final f = File('${dir.path}/inbox/z.tmp')
        ..writeAsStringSync(jsonEncode({
          'title': 'Банк',
          'text': 'Покупка 70 ₽. Метро',
          'at': day.millisecondsSinceEpoch,
        }));
      f.renameSync('${dir.path}/inbox/z.json');
      for (var i = 0; i < 50 && store.pending.isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(store.pending.single.amount, 7000);
      inbox.dispose();
    });

    test('испорченный файл не мешает остальным', () async {
      Directory('${dir.path}/inbox').createSync();
      File('${dir.path}/inbox/x.json').writeAsStringSync('{"обрыв');
      push('Покупка 100 ₽. Кофейня', day);
      await inbox.drain();
      expect(store.pending.length, 1);
      expect(Directory('${dir.path}/inbox').listSync(), isEmpty);
    });
  });
}
