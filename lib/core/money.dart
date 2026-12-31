/// Валюты и курсы. Суммы хранятся целыми числами в минимальных единицах
/// (копейки, центы, донги), чтобы не накапливалась ошибка округления.
library;

enum Cur {
  rub('RUB', '₽', 2),
  usd('USD', r'$', 2),
  vnd('VND', '₫', 0);

  const Cur(this.code, this.sign, this.decimals);

  final String code;
  final String sign;
  final int decimals;

  int get scale => decimals == 0 ? 1 : 100;

  static Cur? tryParse(Object? code) {
    for (final c in values) {
      if (c.code == code) return c;
    }
    return null;
  }
}

/// Сколько рублей и донгов стоит один доллар.
class Rates {
  const Rates({required this.rub, required this.vnd});

  /// Курс на 30.12.2026: нужен только до первой загрузки свежего.
  static const fallback = Rates(rub: 82.06, vnd: 25954);

  final double rub;
  final double vnd;

  double perUsd(Cur c) => switch (c) {
        Cur.rub => rub,
        Cur.usd => 1,
        Cur.vnd => vnd,
      };

  /// [minor] единиц валюты [from] → сумма в целых единицах валюты [to].
  double convert(int minor, Cur from, Cur to) {
    final major = minor / from.scale;
    if (from == to) return major;
    return major / perUsd(from) * perUsd(to);
  }

  static bool valid(num? v) => v != null && v.isFinite && v > 0;
}

const _nbsp = '\u00A0';

String _group(String digits) {
  final b = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) b.write(_nbsp);
    b.write(digits[i]);
  }
  return b.toString();
}

/// Точная сумма операции: «1 250,50 ₽», «45 000 ₫».
String formatMinor(int minor, Cur c, {String mark = ','}) {
  final neg = minor < 0;
  final a = minor.abs();
  final whole = _group((a ~/ c.scale).toString());
  final frac = a % c.scale;
  final tail = frac == 0 ? '' : '$mark${frac.toString().padLeft(c.decimals, '0')}';
  return '${neg ? '−' : ''}$whole$tail$_nbsp${c.sign}';
}

/// Расчётная сумма. Копейки показываем только у небольших сумм в долларах.
String formatMajor(double v, Cur c, {String mark = ','}) {
  if (!v.isFinite) return '—';
  if (c == Cur.usd && v.abs() < 100) {
    return formatMinor((v * c.scale).round(), c, mark: mark);
  }
  return formatMinor(v.round() * c.scale, c, mark: mark);
}

String formatPercent(double share) {
  final p = share * 100;
  if (!p.isFinite) return '—';
  if (p > 0 && p < 1) return '<1%';
  return '${p.round()}%'.replaceFirst('-', '−');
}

/// Разбирает введённую сумму («1 250,5») в минимальные единицы.
/// Возвращает null, если это не положительная сумма.
int? parseAmount(String text, Cur c) {
  var s = text.replaceAll(RegExp(r'[\s\u00A0]'), '').replaceAll('.', ',');
  // У донгов нет дробной части: «45.000» — это сорок пять тысяч.
  if (c.decimals == 0 && RegExp(r'^\d{1,3}(,\d{3})+$').hasMatch(s)) {
    s = s.replaceAll(',', '');
  }
  final m = RegExp(r'^(\d{1,13})(?:,(\d*))?$').firstMatch(s);
  if (m == null) return null;
  var frac = m.group(2) ?? '';
  if (frac.length > c.decimals) return null;
  frac = frac.padRight(c.decimals, '0');
  final minor = int.parse(m.group(1)!) * c.scale +
      (frac.isEmpty ? 0 : int.parse(frac));
  return minor > 0 ? minor : null;
}

/// Группирует разряды в строке, которую набирают на клавиатуре.
String prettyInput(String raw, {String mark = ','}) {
  final parts = raw.split(',');
  final whole = _group(parts[0].isEmpty ? '0' : parts[0]);
  return parts.length > 1 ? '$whole$mark${parts[1]}' : whole;
}
