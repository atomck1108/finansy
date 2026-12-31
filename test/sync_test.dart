import 'dart:io';

import 'package:finansy/core/money.dart';
import 'package:finansy/core/store.dart';
import 'package:finansy/sync/channel.dart';
import 'package:finansy/sync/engine.dart';
import 'package:flutter_test/flutter_test.dart';

import 'temp.dart';

class FakeDiscovery implements Discovery {
  void Function(String, List<String>, int)? onFound;

  @override
  Future<void> start({
    required String deviceId,
    required String ledgerTag,
    required int port,
    required void Function(String, List<String>, int) onFound,
  }) async =>
      this.onFound = onFound;

  @override
  Future<void> stop() async {}
}

/// Два «телефона» обмениваются по настоящему сокету.
void main() {
  late Directory dir;
  late Store a, b;
  late SyncEngine ea, eb;

  void spend(Store s, int amount) => s.addOp(
      income: false,
      amount: amount,
      cur: Cur.vnd,
      categoryId: 'c-food',
      day: DateTime(2026, 12, 30));

  List<int> amounts(Store s) => s.ops.map((o) => o.amount).toList()..sort();

  Invite local(Store s, SyncEngine e) =>
      Invite(key: s.ledgerKey, addrs: ['127.0.0.1'], port: e.port);

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('finansy');
    a = await Store.open(File('${dir.path}/a'), deviceName: 'A');
    b = await Store.open(File('${dir.path}/b'), deviceName: 'B');
    ea = SyncEngine(a, preferredPort: 0);
    eb = SyncEngine(b, preferredPort: 0);
    await ea.start();
    await eb.start();
  });

  tearDown(() async {
    await ea.stop();
    await eb.stop();
    await a.save();
    await b.save();
    removeTemp(dir);
  });

  Future<void> until(bool Function() ok) async {
    for (var i = 0; i < 100 && !ok(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    expect(ok(), true);
  }

  test('привязка объединяет записи обоих, категории не двоятся', () async {
    spend(a, 1000);
    spend(b, 2000);
    final inv = Invite.tryParse(local(a, ea).encode())!;
    await eb.join(inv);
    expect(amounts(a), [1000, 2000]);
    expect(amounts(b), [1000, 2000]);
    expect(b.ledgerKey, a.ledgerKey);
    expect(b.categories(income: false).length,
        a.categories(income: false).length);
    expect(b.peers.keys, [a.deviceId]);
    await until(() => a.peers.containsKey(b.deviceId));
  });

  test('после привязки правка уходит сама, в обе стороны', () async {
    await eb.join(local(a, ea));
    await until(() => a.peers.containsKey(b.deviceId));
    spend(a, 5);
    await until(() => b.ops.length == 1);
    b.deleteOp(b.ops.single.id);
    await until(() => a.ops.isEmpty);
  });

  test('правки без связи сходятся после её возврата', () async {
    await eb.join(local(a, ea));
    await until(() => a.peers.containsKey(b.deviceId));
    await ea.stop();
    await eb.stop();
    spend(a, 1);
    spend(b, 2);
    await ea.start();
    await eb.start();
    // Порты новые: обновляем адрес, как это делает поиск в сети.
    a.peers[b.deviceId]!
      ..addrs = ['127.0.0.1']
      ..port = eb.port;
    await ea.syncAll();
    await until(() => a.ops.length == 2 && b.ops.length == 2);
  });

  test('новый адрес из поиска не теряется, пока занят старый', () async {
    await eb.join(local(a, ea));
    await until(() => a.peers.containsKey(b.deviceId));
    await ea.stop();
    final found = FakeDiscovery();
    final e = SyncEngine(a, discovery: found, preferredPort: 0);
    addTearDown(e.stop);
    // По старому адресу кто-то принимает соединение, но молчит.
    final silent = await ServerSocket.bind('127.0.0.1', 0);
    final held = <Socket>[];
    silent.listen(held.add);
    a.peers[b.deviceId]!
      ..addrs = ['127.0.0.1']
      ..port = silent.port;
    spend(a, 7);
    await e.start();
    await until(() => held.isNotEmpty);
    found.onFound!(b.deviceId, ['127.0.0.1'], eb.port);
    for (final s in held) {
      s.destroy();
    }
    await until(() => amounts(b).contains(7));
    await silent.close();
  });

  test('после отвязки прежний телефон не войдёт', () async {
    await eb.join(local(a, ea));
    await until(() => a.peers.containsKey(b.deviceId));
    await ea.unlink();
    spend(a, 9);
    await eb.syncAll();
    expect(eb.errors, isNotEmpty);
    expect(b.ops, isEmpty);
    expect(a.peers, isEmpty);
    expect(amounts(a), [9]);
  });

  test('чужой ключ не пускает и ничего не меняет', () async {
    spend(a, 1000);
    final own = b.ledgerKey;
    await expectLater(
        eb.join(Invite(
            key: Store.randomKey(), addrs: ['127.0.0.1'], port: ea.port)),
        throwsA(isA<SyncError>()));
    expect(b.ops, isEmpty);
    expect(b.ledgerKey, own);
    expect(a.peers, isEmpty);
  });

  test('записи не идут по сети открытым текстом', () async {
    a.addOp(
        income: false,
        amount: 1,
        cur: Cur.rub,
        categoryId: 'c-food',
        day: DateTime(2026),
        note: 'секретная заметка');
    final seen = <int>[];
    final proxy = await ServerSocket.bind('127.0.0.1', 0);
    proxy.listen((c) async {
      final s = await Socket.connect('127.0.0.1', ea.port);
      c.listen((d) {
        seen.addAll(d);
        s.add(d);
      }, onDone: s.destroy, onError: (_) {});
      s.listen((d) {
        seen.addAll(d);
        c.add(d);
      }, onDone: c.destroy, onError: (_) {});
    });
    await eb.join(
        Invite(key: a.ledgerKey, addrs: ['127.0.0.1'], port: proxy.port));
    await proxy.close();
    expect(b.ops.length, 1);
    expect(seen.length, greaterThan(500));
    final text = String.fromCharCodes(seen);
    expect(text.contains('hello'), false);
    expect(text.contains(a.deviceId), false);
  });

  test('5000 записей проходят за раз', () async {
    for (var i = 1; i <= 5000; i++) {
      spend(a, i);
    }
    final w = Stopwatch()..start();
    await eb.join(local(a, ea));
    expect(b.ops.length, 5000);
    expect(w.elapsed.inSeconds, lessThan(15));
  }, timeout: const Timeout(Duration(minutes: 2)));
}
