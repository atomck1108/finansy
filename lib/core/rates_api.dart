import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'money.dart';

/// Открытый источник курсов без ключа, обновляется раз в сутки.
/// Условие использования — подпись «Rates By Exchange Rate API».
final ratesUrl = Uri.parse('https://open.er-api.com/v6/latest/USD');

Rates parseRates(String body) {
  final j = jsonDecode(body);
  final r = j is Map && j['result'] == 'success' ? j['rates'] : null;
  final rub = r is Map ? r['RUB'] : null, vnd = r is Map ? r['VND'] : null;
  if (rub is! num || !Rates.valid(rub) || vnd is! num || !Rates.valid(vnd)) {
    throw const FormatException('no rates in the response');
  }
  return Rates(rub: rub.toDouble(), vnd: vnd.toDouble());
}

Future<Rates> fetchRates() async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  try {
    final res = await (await client.getUrl(ratesUrl)).close();
    if (res.statusCode != 200) throw HttpException('HTTP ${res.statusCode}');
    return parseRates(await res.transform(utf8.decoder).join());
  } finally {
    client.close(force: true);
  }
}
