import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show ChangeNotifier;

import '../core/model.dart';
import '../core/store.dart';
import 'bank_text.dart';

/// Уведомление из журнала: что пришло и распознана ли операция.
typedef BankLogEntry = ({int at, String text, bool ok});

/// Очередь уведомлений банков.
///
/// Системная часть (служба Android, действие для «Команд» на iPhone) кладёт
/// каждое уведомление отдельным файлом в папку `inbox`, даже когда приложение
/// закрыто. Здесь они разбираются и становятся тратами без категории.
class BankInbox extends ChangeNotifier {
  BankInbox(this.store, this.dir);

  static const _logSize = 20;

  final Store store;
  final Directory dir;

  /// Последние уведомления, новые сверху. Только на этом телефоне.
  List<BankLogEntry> log = [];

  Future<void> _queue = Future.value();
  StreamSubscription<FileSystemEvent>? _watch;

  Directory get _inbox => Directory('${dir.path}/inbox');
  File get _logFile => File('${dir.path}/bank_log.json');

  Future<void> start() async {
    await _inbox.create(recursive: true);
    try {
      final j = jsonDecode(await _logFile.readAsString()) as List;
      log = [
        for (final e in j)
          (at: e['at'] as int, text: e['text'] as String, ok: e['ok'] == true),
      ];
      notifyListeners();
    } catch (_) {
      // Журнала ещё нет.
    }
    await drain();
    if (FileSystemEntity.isWatchSupported) {
      _watch ??= _inbox
          .watch(events: FileSystemEvent.move)
          .listen((_) => drain(), onError: (_) {});
    }
  }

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
        _take('${j['title'] ?? ''}', '${j['text'] ?? ''}', j['at'] as int);
      } catch (_) {
        // Нечитаемый файл пропускаем, чтобы он не застрял в очереди.
      }
      await f.delete();
    }
    if (log.length > _logSize) log = log.sublist(0, _logSize);
    await _logFile.writeAsString(jsonEncode([
      for (final e in log) {'at': e.at, 'text': e.text, 'ok': e.ok},
    ]));
    notifyListeners();
  }

  void _take(String title, String text, int at) {
    final tx = parseBankText(title, text);
    final entry = (at: at, text: '$title\n$text'.trim(), ok: tx != null);
    // Android 15 иногда сначала показывает уведомление со скрытым текстом, а
    // потом его же целиком. В журнале оставляем полное.
    final same = log.indexWhere((e) => e.at == at);
    if (same < 0) {
      log.insert(0, entry);
    } else if (entry.text.length > log[same].text.length) {
      log[same] = entry;
    }
    if (tx == null) return;
    final time = DateTime.fromMillisecondsSinceEpoch(at);
    // С остатком в тексте достаточно дня: второй телефон получит тот же номер.
    // Без остатка одинаковые покупки различаем по времени.
    final when = tx.hasBalance ? dayKey(time) : '${at ~/ 60000}';
    final id = 'n-${_hash('$text|$when')}';
    if (store.record(id) != null) return;
    store.addOp(
      id: id,
      income: tx.income,
      amount: tx.amount,
      cur: tx.cur,
      categoryId: '',
      day: time,
      note: tx.note,
    );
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
