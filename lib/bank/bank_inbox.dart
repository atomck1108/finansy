import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show ChangeNotifier;

import '../core/model.dart';
import '../core/store.dart';
import 'bank_text.dart';

/// Уведомление из журнала: что пришло, распознана ли операция, скрыл ли
/// телефон текст (Android 15 принимает суммы за одноразовые коды).
///
/// [app], [sum] и [op] — откуда, сколько и какая запись: по ним узнаём одну
/// оплату, о которой сообщили два приложения. На iPhone приложение неизвестно.
typedef BankLogEntry = ({
  int at,
  String text,
  bool ok,
  bool hidden,
  String app,
  String sum,
  String op,
});

/// Очередь уведомлений банков.
///
/// Системная часть (служба Android, действие для «Команд» на iPhone) кладёт
/// каждое уведомление отдельным файлом в папку `inbox`, даже когда приложение
/// закрыто. Здесь они разбираются и становятся тратами без категории.
class BankInbox extends ChangeNotifier {
  BankInbox(this.store, this.dir);

  static const _logSize = 20;

  /// Кошелёк и банк сообщают об одной оплате почти одновременно.
  static const _samePayment = Duration(minutes: 3);

  final Store store;
  final Directory dir;

  /// Последние уведомления, новые сверху. Только на этом телефоне.
  List<BankLogEntry> log = [];

  /// До какого уведомления человек уже видел журнал.
  int _seen = 0;

  /// Текст последнего уведомления скрыт телефоном: нужна настройка.
  bool get hidden => log.isNotEmpty && log.first.hidden;

  /// То же, но человек об этом ещё не знает.
  bool get hiddenUnseen => hidden && log.first.at > _seen;

  Future<void> _queue = Future.value();
  StreamSubscription<FileSystemEvent>? _watch;

  Directory get _inbox => Directory('${dir.path}/inbox');
  File get _logFile => File('${dir.path}/bank_log.json');

  Future<void> start() async {
    await _inbox.create(recursive: true);
    try {
      final j = jsonDecode(await _logFile.readAsString()) as Map;
      _seen = j['seen'] as int;
      log = [
        for (final e in j['log'] as List)
          (
            at: e['at'] as int,
            text: e['text'] as String,
            ok: e['ok'] == true,
            hidden: e['hidden'] == true,
            app: '${e['app'] ?? ''}',
            sum: '${e['sum'] ?? ''}',
            op: '${e['op'] ?? ''}',
          ),
      ];
      notifyListeners();
    } catch (_) {
      // Журнала ещё нет.
    }
    // Сначала следим, потом разбираем: пришедшее между делом не потеряется.
    // Готовый файл появляется переименованием; Apple сообщает о нём как о новом.
    if (FileSystemEntity.isWatchSupported) {
      _watch ??= _inbox
          .watch(events: FileSystemEvent.move | FileSystemEvent.create)
          .listen((_) => drain(), onError: (_) {});
    }
    await drain();
  }

  /// Человек открыл журнал.
  Future<void> seen() => _queue = _queue.then((_) async {
        if (!hiddenUnseen) return;
        _seen = log.first.at;
        notifyListeners();
        await _saveLog();
      }).catchError((_) {});

  Future<void> _saveLog() => _logFile.writeAsString(jsonEncode({
        'seen': _seen,
        'log': [
          for (final e in log)
            {
              'at': e.at,
              'text': e.text,
              'ok': e.ok,
              'hidden': e.hidden,
              'app': e.app,
              'sum': e.sum,
              'op': e.op,
            },
        ],
      }));

  Future<void> drain() => _queue = _queue.then((_) => _drain()).catchError((_) {});

  Future<void> _drain() async {
    if (!await _inbox.exists()) return;
    final files = [
      await for (final f in _inbox.list())
        if (f is File && f.path.endsWith('.json')) f,
    ]..sort((a, b) => a.path.compareTo(b.path));
    if (files.isEmpty) return;
    for (final f in files) {
      try {
        final j = jsonDecode(await f.readAsString()) as Map;
        _take('${j['title'] ?? ''}', '${j['text'] ?? ''}', j['at'] as int,
            hidden: j['hidden'] == true, app: '${j['app'] ?? ''}');
      } catch (_) {
        // Нечитаемый файл пропускаем, чтобы он не застрял в очереди.
      }
      await f.delete();
    }
    if (log.length > _logSize) log = log.sublist(0, _logSize);
    await _saveLog();
    notifyListeners();
  }

  void _take(String title, String text, int at,
      {required bool hidden, required String app}) {
    final tx = hidden ? null : parseBankText(title, text);
    final time = DateTime.fromMillisecondsSinceEpoch(at);
    // С остатком в тексте достаточно дня: второй телефон получит тот же номер.
    // Без остатка одинаковые покупки различаем по времени.
    final when =
        tx != null && tx.hasBalance ? dayKey(time) : '${at ~/ 60000}';
    final id = 'n-${_hash('$text|$when')}';
    final sum = tx == null ? '' : '${tx.income}${tx.amount}${tx.cur.code}';
    final known = tx == null || store.record(id) != null;
    final twin = known || app.isEmpty
        ? -1
        : log.indexWhere((e) =>
            e.sum == sum &&
            e.app.isNotEmpty &&
            e.app != app &&
            (e.at - at).abs() <= _samePayment.inMilliseconds);
    final entry = (
      at: at,
      text: '$title\n$text'.trim(),
      ok: tx != null,
      hidden: hidden,
      app: app,
      // Пара найдена: следующая такая же сумма — уже другая оплата.
      sum: twin < 0 ? sum : '',
      op: twin < 0 ? id : '',
    );
    if (twin >= 0) _join(twin, tx!);
    // Android 15 иногда сначала показывает уведомление со скрытым текстом, а
    // потом его же целиком. В журнале оставляем полное.
    final same = log.indexWhere((e) => e.at == at);
    if (same < 0) {
      log.insert(0, entry);
    } else if (log[same].hidden ||
        !hidden && entry.text.length > log[same].text.length) {
      log[same] = entry;
    }
    if (known || twin >= 0) return;
    store.addOp(
      id: id,
      income: tx.income,
      amount: tx.amount,
      cur: tx.cur,
      categoryId: '',
      day: time,
      note: tx.note,
      created: at,
    );
  }

  /// О той же оплате сообщило второе приложение: записи не прибавляем, но у
  /// кошелька (он пишет без остатка) название магазина понятнее, чем у банка.
  void _join(int i, BankTx tx) {
    final e = log[i];
    log[i] = (
      at: e.at,
      text: e.text,
      ok: e.ok,
      hidden: e.hidden,
      app: e.app,
      sum: '',
      op: e.op,
    );
    final op = store.pending.where((o) => o.id == e.op).firstOrNull;
    if (op != null && !tx.hasBalance && tx.note.isNotEmpty) {
      store.updateOp(op.withNote(tx.note));
    }
  }

  /// FNV-1a, 64 бита: одинаков на всех телефонах и между запусками.
  static String _hash(String s) {
    var h = 0xcbf29ce484222325;
    for (final b in utf8.encode(s)) {
      h = (h ^ b) * 0x100000001b3;
    }
    return h.toUnsigned(64).toRadixString(36).replaceFirst('-', '_');
  }

  @override
  void dispose() {
    unawaited(_watch?.cancel());
    super.dispose();
  }
}
