import '../core/money.dart';

/// Операция, найденная в тексте уведомления или SMS банка.
class BankTx {
  const BankTx({
    required this.income,
    required this.amount,
    required this.cur,
    required this.note,
    required this.hasBalance,
  });

  final bool income;
  final int amount;
  final Cur cur;

  /// Магазин или назначение платежа, если нашлись.
  final String note;

  /// В тексте есть остаток: такой текст не повторяется дословно, и одинаковые
  /// уведомления на двух телефонах — одна и та же операция.
  final bool hasBalance;
}

const _num = r'\d{1,3}(?:[ .,]\d{3})+(?:[.,]\d{1,2})?(?!\d)|\d+(?:[.,]\d{1,2})?(?!\d)';
const _word = r'(?![A-Za-zА-Яа-яЁёÀ-ỹ])';

/// «-50,000 VND», «1 234,50 ₽», «+ VND 10,000», «$12.50».
final _money = RegExp(
    r'(?:(?<![A-Za-zА-Яа-яЁё\d])([+-]) ?|(?<![\d:./*,]))'
    '(?:($_num) ?(₽|руб\\.?$_word|р\\.?$_word|RU[BR]$_word|\\\$|US\\\$|USD$_word|'
    '₫|đồng$_word|dong$_word|VN[DĐ]$_word|[đd]$_word)'
    '|(₽|RU[BR]|US\\\$|USD|\\\$|₫|VN[DĐ])\\)? ?([+-])? ?(?!0\\d)($_num))',
    caseSensitive: false);

final _balance = RegExp(
    r'(?:доступн\w*|баланс\w*|остат\w*|остал\w*|лимит\w*|dostupno|balans\w*|ostat\w*|so du|\bsd\b|\bsdc\b|'
    r'balance|available|avail\.?|limit)[^+\-]{0,28}$');

/// Не операция, а код, отказ, предупреждение о будущем списании.
final _never = RegExp(
    r'\botp\b|код[аом]* (?:подтвержд|для|:|\d)|никому не|ma xac (?:thuc|nhan)|'
    r'verification code|one-time|passcode|'
    r'отказ|отклон|недостаточно|не прош|не выполн|otkaz|otklon|nedostatochno|'
    r'(?:kod|parol)\b|spishem|budet spis|declin|failed|insufficient|'
    r'khong thanh cong|that bai|khong du|'
    r'спишем|будет спис|предстоящ|напомина|sap den han|will be charged|upcoming');

final _ad = RegExp(
    r'skidk|promokod|predlozh|odobren|oformite|потратьте|скидк|промокод|акци[яи]|предлож|одобрен|оформите|получите|'
    r'khuyen mai|uu dai|muc phi|bieu phi|voucher|discount|offer|promo|'
    r'hoan tien (?:den|toi|len)\b|(?:nhan|xem|mo) ngay|gioi thieu ban|'
    // Счёт или просьба заплатить: деньги ещё не ушли.
    r'han thanh toan|(?:can|vui long|chua|cho) thanh toan|den han|nhac ban|yeu cau');

/// Сказано, что операция прошла: слова из рекламы рядом уже не мешают.
final _done = RegExp(
    r'(?:thanh toan|chuyen(?: tien| khoan)?|giao dich|nhan tien) thanh cong|'
    r'ban (?:da|vua) (?:thanh toan|chuyen|nhan)');

/// Кошелёк пополнили со своей карты или вывели на неё: это не трата.
final _own = RegExp(
    r'\bnap (?:tien )?(?:[\d.,]+ ?(?:d|₫|vnd) )?(?:vao |tu )?(?:vi\b|momo|zalopay)|'
    r'\brut (?:tien )?(?:[\d.,]+ ?(?:d|₫|vnd) )?(?:tu vi\b|vi\b|ve\b)|'
    r'momo[ -]?cash[ -]?(?:in|out)');

/// Порядок важен: «возврат покупки» — доход, «покупка… кэшбэк» — расход.
final _refund = RegExp(
    r'возврат|отмена (?:покупки|операции|оплаты)|'
    r'vozvrat|otmena (?:pokupki|operacii|operatsii|oplaty)|hoan tien|refund');

final _purchase = RegExp(
    r'покуп|оплат|списан|pokup|oplat|spisan|thanh toan|nap tien dien thoai|\bnap\b.*cho so|purchase|\bpaid\b|spent|debited|charged');

final _in = RegExp(
    r'пополн|зачисл|поступ|перевод от|вам перев|перев[её]л[аи]? вам|получен|'
    r'зарплата|аванс|popoln|zachisl|postup|perevod ot|poluchen|zarplata|выплата процентов|к[эе]шб[эе]к|'
    r'(?<!nguoi |loi )\bnhan\b|tai khoan.{0,30} vua tang|duoc cong|cong vao|tien vao|ghi co|'
    r'received|credited|deposit|salary|top-?up|transfer from');

final _out = RegExp(
    r'списал|снят|выдача|плат[её]ж|перев[оеё]|комисси|'
    r'spisal|snyat|vydacha|platezh|perevod|komissi|'
    r'chuyen|\btieu\b|tai khoan.{0,30} vua giam|\btru\b|\brut\b|\bmua\b|tien ra|ghi no|'
    r'payment|withdraw|\bsent\b|transfer');

const _marks = {
  'a': 'àáạảãâầấậẩẫăằắặẳẵ',
  'e': 'èéẹẻẽêềếệểễ',
  'i': 'ìíịỉĩ',
  'o': 'òóọỏõôồốộổỗơờớợởỡ',
  'u': 'ùúụủũưừứựửữ',
  'y': 'ỳýỵỷỹ',
  'd': 'đ',
};
final _fold = {
  for (final e in _marks.entries)
    for (final c in e.value.split('')) c: e.key,
};

/// Строчные буквы без вьетнамских знаков: банки пишут и так, и так.
/// Длина строки не меняется, позиции совпадают с исходными.
String foldText(String s) =>
    s.toLowerCase().split('').map((c) => _fold[c] ?? c).join();

int? _minor(String digits, Cur c) {
  final m = RegExp(r'^(.*?)(?:[.,](\d{1,2}))?$').firstMatch(digits)!;
  final whole = m.group(1)!.replaceAll(RegExp(r'\D'), '');
  if (whole.isEmpty || whole.length > 13) return null;
  final frac = c.decimals == 0 ? 0 : int.parse((m.group(2) ?? '0').padRight(2, '0'));
  final v = int.parse(whole) * c.scale + frac;
  return v > 0 ? v : null;
}

Cur _cur(String s) {
  final t = s.toLowerCase();
  if (t.contains(r'$') || t == 'usd') return Cur.usd;
  if (t.startsWith('р') || t.startsWith('ru') || t == '₽') return Cur.rub;
  return Cur.vnd;
}

/// Разбирает уведомление банка. null — это не операция: код, реклама, остаток.
BankTx? parseBankText(String title, String body) {
  final text = '$title\n$body'
      .replaceAll(RegExp('[\u00A0\u2007\u2009\u202F\t]'), ' ')
      .replaceAll(RegExp('[−–]'), '-')
      .trim();
  if (text.length > 2000) return null;
  final low = foldText(text);
  if (_never.hasMatch(low) || _own.hasMatch(low)) return null;

  RegExpMatch? hit;
  var hasBalance = false;
  var from = 0;
  for (final m in _money.allMatches(text)) {
    final sign = m.group(1) ?? m.group(5);
    // Остаток узнаём по слову перед суммой; сумма со знаком — это изменение.
    if (sign == null && _balance.hasMatch(low.substring(from, m.start))) {
      hasBalance = true;
    } else {
      hit ??= m;
    }
    from = m.end;
  }
  if (hit == null || (!hasBalance && !_done.hasMatch(low) && _ad.hasMatch(low))) return null;

  final cur = _cur(hit.group(3) ?? hit.group(4)!);
  final amount = _minor(hit.group(2) ?? hit.group(6)!, cur);
  if (amount == null) return null;

  final sign = hit.group(1) ?? hit.group(5);
  final bool income;
  if (sign != null) {
    income = sign == '+';
  } else if (_refund.hasMatch(low)) {
    income = true;
  } else if (_purchase.hasMatch(low)) {
    income = false;
  } else if (_in.hasMatch(low)) {
    income = true;
  } else if (_out.hasMatch(low) ||
      // Apple Wallet: карта, магазин и отдельной строкой сумма.
      text.split('\n').last.trim() == hit.group(0)!.trim()) {
    income = false;
  } else {
    return null;
  }
  return BankTx(
    income: income,
    amount: amount,
    cur: cur,
    note: _note(title, text.replaceRange(hit.start, hit.end, ' ')),
    // ACB пишет остаток без валюты: «So du 74,611».
    hasBalance:
        hasBalance || RegExp(r'(?:so du|\bsd\b)[ :]*\d').hasMatch(low),
  );
}

/// Назначение платежа; «GD:» у одних банков — сумма, у других — назначение.
final _memos = [
  RegExp(r'\b(?:noi dung(?: gd| ck| giao dich| chuyen khoan)?|loi nhan|mo ta) *: *(?=\S)'),
  RegExp(r'(?:^|[\n|.;]) *(?:nd(?: *:|(?= ))|memo *:) *(?=\S)'),
  RegExp(r'(?:^|[\n|.;]) *gd *: *(?=[a-z])'),
  RegExp(r'\b(?:transaction (?:note|content|description)|description|remarks?) *: *(?=\S)'),
  // Vietcombank: «Ref MBVCB.123456.HIGHLANDS COFFEE», номера пропускаем.
  RegExp(r'\bref[ :.]+(?:mbvcb[. ]+)?(?:\w*\d\w*[. ]+)*(?=[a-z]{3}[a-z .&-]*$)'),
];

/// BIDV: «MB-TKThe 0901234567_Tran Thi Lan, tai VPBank. ND NGUYEN VAN A
/// Transfer -CTLNHIDO0001». Нужен получатель, а не свой счёт и своё имя.
final _payee = RegExp(
    r'(?:\bmb ?- ?)?\btk ?the *[a-z0-9]+_([^,\n|;]+?) *(?:, *tai [^.\n]*)?(?:\. *(?:nd\b[ :]*)?|\n|$)');

/// Текст перевода, который банк подставляет сам.
final _autoMemo = RegExp(r'^(?:[A-Z ]+ )?(?:[Tt]ransfer|[Cc]huyen (?:tien|khoan))$');
final _tails = [
  RegExp(r'[ -]*\bctln\w+'),
  RegExp(r'\btransaction code *:[^\n]*'),
  RegExp(r'(?:доступн|баланс|остат|dostupno|balans|ostat|so du|\bsd\b|(?:ending |available |current )?balance|получатель|poluchatel)[^\n|;]*'),
  RegExp(r'(?:карта|сч[её]т|karta|sch[eyo]+t) ?\*\d+'),
];
final _lead = RegExp(
    r'^.*?(?:покупка|оплата|pokupka|oplata|perevod|purchase|payment|\bpaid\b|thanh toan(?: thanh cong)?)'
    r'(?: на| cho| at| for)? +');
/// «Bạn đã chuyển … đến LAN», «Giao dịch … tại Circle K»: оставляем имя.
final _whom = RegExp(
    r'^(?:(?:momo: )?(?:ban|giao dich|hoan tien|tai khoan)\b.*?\b(?:tai|cho|den|tu) +)+');
final _after = RegExp(r' (?:thanh cong|(?:luc|vao|ngay) \d.*)$');
final _at = RegExp('^(?:tại|cho) +', caseSensitive: false);
final _service = RegExp(
    r'^(?:(?:карт|сч[её]т|kart[ay]|sch[eyo]+t|mir|visa|tk\b|tai khoan|stk|account|card|acc\b|so tien|'
    r'ref|ma gd|ma giao dich|transaction (?:time|amount|code|note)|luc|vao luc|thoi gian|ps\b|biendong|bien dong|thong bao|'
    r'получатель|к[эе]шб[эе]к).*'
    r'|(?:покупка|оплата|списание|перевод(?: по сбп)?|пополнение|зачисление|'
    r'поступление|возврат(?: средств)?|на|pokupka|oplata|spisanie|perevod|'
    r'popolnenie|zachislenie|postuplenie|vozvrat|na|purchase|payment|paid|thanh toan)?'
    r'[\s\d.,:;/*+()-]*)$');

/// Что останется показать человеку: без остатка, номеров карт и дат.
String _note(String title, String text) {
  var low = foldText(text);
  final parts = <String>[];
  final payee = _payee.firstMatch(low);
  if (payee != null) {
    final at = payee.start + payee.group(0)!.indexOf('_') + 1;
    parts.add(text.substring(at, at + payee.group(1)!.length).trim());
    text = text.substring(payee.end);
    low = foldText(text);
  }
  final memo = _memos.map((m) => m.firstMatch(low)).nonNulls.firstOrNull;
  final src = memo != null
      ? text.substring(memo.end)
      : text.startsWith(title.trim())
          ? text.substring(title.trim().length)
          : text;
  for (final raw in src.split(RegExp(r'\n|\||;|(?<=\S{3})\. |\.$'))) {
    // Остаток, карту и слово «покупка» убираем, магазин оставляем.
    var p = raw.trim().replaceAll(RegExp(r' +'), ' ');
    for (final t in _tails) {
      final m = t.firstMatch(foldText(p));
      if (m != null) p = p.replaceRange(m.start, m.end, '');
    }
    final lead = _lead.firstMatch(foldText('$p '));
    if (lead != null) p = '$p '.substring(lead.end);
    final whom = _whom.firstMatch(foldText(p));
    if (whom != null) p = p.substring(whom.end);
    p = p.trim().replaceFirst(_at, '');
    final after = _after.firstMatch(foldText(p));
    if (after != null) p = p.substring(0, after.start);
    p = p
        .replaceAll(RegExp(r' +'), ' ')
        .replaceAll(RegExp(r'^[ .,:-]+|(?: \.|[ ,:-])+$'), '');
    if (p.length < 2 || _service.hasMatch(foldText(p))) continue;
    if (payee != null && _autoMemo.hasMatch(p)) continue;
    parts.add(p);
  }
  // Заголовок полезен, когда в тексте одна сумма: там бывает магазин.
  final note = parts.isEmpty && !_money.hasMatch(title)
      ? title.trim()
      : parts.take(2).join(' · ');
  return note.length > 80 ? '${note.substring(0, 79)}…' : note;
}
