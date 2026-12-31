import 'money.dart';

/// Запись общего журнала. При слиянии побеждает более поздняя правка,
/// удаление — тоже правка, поэтому удалённое не «воскресает».
class Rec {
  const Rec({
    required this.id,
    required this.kind,
    required this.ts,
    required this.dev,
    required this.data,
    this.deleted = false,
  });

  static const kindOp = 'op';
  static const kindCategory = 'cat';
  static const kindRates = 'rates';

  final String id;
  final String kind;

  /// Логическое время правки в миллисекундах.
  final int ts;

  /// Телефон, сделавший правку: разрешает спор при равном времени.
  final String dev;
  final bool deleted;
  final Map<String, dynamic> data;

  String get stamp => '$ts:$dev';

  bool newerThan(Rec? other) {
    if (other == null) return true;
    if (ts != other.ts) return ts > other.ts;
    return dev.compareTo(other.dev) > 0;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'k': kind,
        't': ts,
        'v': dev,
        if (deleted) 'x': 1,
        'd': data,
      };

  /// Возвращает null для повреждённой записи: одна плохая строка с другого
  /// телефона не должна ломать журнал.
  static Rec? tryParse(Object? j) {
    if (j is! Map) return null;
    final id = j['id'], kind = j['k'], ts = j['t'], dev = j['v'], d = j['d'];
    if (id is! String || id.isEmpty || kind is! String) return null;
    if (ts is! int || ts < 0 || dev is! String || d is! Map) return null;
    final rec = Rec(
      id: id,
      kind: kind,
      ts: ts,
      dev: dev,
      deleted: j['x'] == 1,
      data: Map<String, dynamic>.from(d),
    );
    if (rec.deleted) return rec;
    if (kind == kindOp && Op.tryParse(rec) == null) return null;
    if (kind == kindCategory && Category.tryParse(rec) == null) return null;
    if (kind == kindRates && RatesInfo.tryParse(rec) == null) return null;
    return rec;
  }
}

String dayKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}'
    '-${d.day.toString().padLeft(2, '0')}';

/// Дни считаем в UTC: переход на летнее время не сдвигает счёт.
DateTime dayOnly(DateTime d) => DateTime.utc(d.year, d.month, d.day);

/// Доход или расход.
class Op {
  const Op({
    required this.id,
    required this.income,
    required this.amount,
    required this.cur,
    required this.categoryId,
    required this.day,
    required this.rates,
    this.note = '',
    this.author = '',
    this.created = 0,
  });

  final String id;
  final bool income;
  final int amount;
  final Cur cur;
  final String categoryId;
  final DateTime day;

  /// Курс на момент записи: старые месяцы не пересчитываются задним числом.
  final Rates rates;
  final String note;
  final String author;
  final int created;

  Op withCategory(String id) => _with(id, note);

  Op withNote(String note) => _with(categoryId, note);

  Op _with(String category, String note) => Op(
        id: id,
        income: income,
        amount: amount,
        cur: cur,
        categoryId: category,
        day: day,
        rates: rates,
        note: note,
        author: author,
        created: created,
      );

  double inCur(Cur to) => rates.convert(amount, cur, to);

  Map<String, dynamic> toData() => {
        'in': income ? 1 : 0,
        'a': amount,
        'c': cur.code,
        'g': categoryId,
        'day': dayKey(day),
        'r': rates.rub,
        'n': rates.vnd,
        if (note.isNotEmpty) 'note': note,
        if (author.isNotEmpty) 'by': author,
        'at': created,
      };

  static Op? tryParse(Rec rec) {
    final d = rec.data;
    final cur = Cur.tryParse(d['c']);
    final amount = d['a'], cat = d['g'], day = d['day'];
    final rub = d['r'], vnd = d['n'], note = d['note'], by = d['by'];
    final at = d['at'];
    if (cur == null || amount is! int || amount <= 0 || cat is! String) {
      return null;
    }
    if (rub is! num || !Rates.valid(rub) || vnd is! num || !Rates.valid(vnd)) {
      return null;
    }
    final parsed = day is String && day.length == 10
        ? DateTime.tryParse(day)
        : null;
    if (parsed == null) return null;
    return Op(
      id: rec.id,
      income: d['in'] == 1,
      amount: amount,
      cur: cur,
      categoryId: cat,
      day: dayOnly(parsed),
      rates: Rates(rub: rub.toDouble(), vnd: vnd.toDouble()),
      note: note is String ? note : '',
      author: by is String ? by : '',
      created: at is int ? at : 0,
    );
  }
}

class Category {
  const Category({
    required this.id,
    required this.income,
    required this.name,
    required this.emoji,
    this.order = 1000,
  });

  final String id;
  final bool income;
  final String name;
  final String emoji;
  final int order;

  Map<String, dynamic> toData() =>
      {'in': income ? 1 : 0, 'name': name, 'e': emoji, 'o': order};

  static Category? tryParse(Rec rec) {
    final name = rec.data['name'], e = rec.data['e'], o = rec.data['o'];
    if (name is! String || name.isEmpty) return null;
    return Category(
      id: rec.id,
      income: rec.data['in'] == 1,
      name: name,
      emoji: e is String && e.isNotEmpty ? e : '•',
      order: o is int ? o : 1000,
    );
  }

  /// Одинаковые id на всех телефонах: после привязки категории не двоятся.
  static const defaults = [
    Category(id: 'c-food', income: false, name: 'Продукты', emoji: '🛒', order: 1),
    Category(id: 'c-cafe', income: false, name: 'Кафе', emoji: '🍜', order: 2),
    Category(id: 'c-transport', income: false, name: 'Транспорт', emoji: '🛵', order: 3),
    Category(id: 'c-home', income: false, name: 'Жильё', emoji: '🏠', order: 4),
    Category(id: 'c-net', income: false, name: 'Связь', emoji: '📱', order: 5),
    Category(id: 'c-health', income: false, name: 'Здоровье', emoji: '💊', order: 6),
    Category(id: 'c-shop', income: false, name: 'Покупки', emoji: '🛍️', order: 7),
    Category(id: 'c-fun', income: false, name: 'Отдых', emoji: '🎬', order: 8),
    Category(id: 'c-travel', income: false, name: 'Поездки', emoji: '✈️', order: 9),
    Category(id: 'c-gift', income: false, name: 'Подарки', emoji: '🎁', order: 10),
    Category(id: 'c-other', income: false, name: 'Другое', emoji: '📦', order: 11),
    Category(id: 'i-salary', income: true, name: 'Зарплата', emoji: '💼', order: 1),
    Category(id: 'i-side', income: true, name: 'Подработка', emoji: '🧰', order: 2),
    Category(id: 'i-gift', income: true, name: 'Подарок', emoji: '🎁', order: 3),
    Category(id: 'i-interest', income: true, name: 'Проценты', emoji: '🏦', order: 4),
    Category(id: 'i-other', income: true, name: 'Другое', emoji: '➕', order: 5),
  ];
}

/// Действующий курс: загруженный из интернета или заданный вручную.
class RatesInfo {
  const RatesInfo({required this.rates, required this.at, required this.manual});

  static const recId = 'rates';

  final Rates rates;

  /// Когда курс получен, мс. 0 — встроенный курс.
  final int at;
  final bool manual;

  Map<String, dynamic> toData() =>
      {'r': rates.rub, 'n': rates.vnd, 'at': at, 'm': manual ? 1 : 0};

  static RatesInfo? tryParse(Rec rec) {
    final r = rec.data['r'], n = rec.data['n'], at = rec.data['at'];
    if (r is! num || !Rates.valid(r) || n is! num || !Rates.valid(n)) {
      return null;
    }
    return RatesInfo(
      rates: Rates(rub: r.toDouble(), vnd: n.toDouble()),
      at: at is int ? at : 0,
      manual: rec.data['m'] == 1,
    );
  }
}
