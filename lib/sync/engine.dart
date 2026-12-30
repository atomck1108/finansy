import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart' show ChangeNotifier;

import '../core/model.dart';
import '../core/store.dart';
import 'channel.dart';

/// Поиск телефонов в локальной сети (Bonjour / mDNS).
abstract class Discovery {
  Future<void> start({
    required String deviceId,
    required String ledgerTag,
    required int port,
    required void Function(String deviceId, List<String> addrs, int port) onFound,
  });
  Future<void> stop();
}

/// Приглашение в общий журнал: содержимое QR-кода.
class Invite {
  Invite({required this.key, required this.addrs, required this.port});

  static const _prefix = 'finansy1:';

  final Uint8List key;
  final List<String> addrs;
  final int port;

  String encode() =>
      _prefix +
      base64Url.encode(utf8.encode(
          jsonEncode({'k': base64Encode(key), 'a': addrs, 'p': port})));

  static Invite? tryParse(String text) {
    if (!text.startsWith(_prefix)) return null;
    try {
      final j = jsonDecode(
          utf8.decode(base64Url.decode(text.substring(_prefix.length)))) as Map;
      final key = base64Decode(j['k'] as String);
      if (key.length != 32) return null;
      return Invite(
          key: key, addrs: (j['a'] as List).cast<String>(), port: j['p'] as int);
    } catch (_) {
      return null;
    }
  }
}

/// Прямой обмен между телефонами. Каждый и принимает соединения, и сам
/// подключается к известным телефонам; за одно соединение данные идут в обе
/// стороны.
class SyncEngine extends ChangeNotifier {
  SyncEngine(this.store, {this.discovery, this.preferredPort = 47821});

  final Store store;
  final Discovery? discovery;
  final int preferredPort;

  ServerSocket? _server;
  Timer? _periodic;
  Timer? _debounce;
  final Set<String> _busy = {};
  bool _again = false;

  /// Адреса из поиска в сети: свежее сохранённых, пробуем их первыми.
  final Map<String, ({List<String> addrs, int port})> _found = {};

  /// Последняя ошибка по телефону; пусто — последний обмен удался.
  final Map<String, String> errors = {};

  int get port => _server?.port ?? 0;
  bool get running => _server != null;
  bool get syncing => _busy.isNotEmpty;

  Future<void> start() async {
    if (_server != null) return;
    ServerSocket server;
    try {
      server = await ServerSocket.bind(InternetAddress.anyIPv4, preferredPort);
    } on SocketException {
      server = await ServerSocket.bind(InternetAddress.anyIPv4, 0);
    }
    _server = server;
    server.listen(_serve, onError: (_) {});
    store.onLocalChange = _onLocalChange;
    _periodic = Timer.periodic(const Duration(minutes: 1), (_) => syncAll());
    await _advertise();
    unawaited(syncAll());
    notifyListeners();
  }

  Future<void> stop() async {
    _periodic?.cancel();
    _debounce?.cancel();
    store.onLocalChange = null;
    final s = _server;
    _server = null;
    await discovery?.stop();
    await s?.close();
  }

  Future<void> _advertise() async {
    try {
      await discovery?.stop();
      await discovery?.start(
        deviceId: store.deviceId,
        ledgerTag: await ledgerTag(store.ledgerKey),
        port: port,
        onFound: (id, addrs, port) {
          if (id == store.deviceId || !running) return;
          _found[id] = (addrs: addrs, port: port);
          unawaited(_trySync(id));
        },
      );
    } catch (_) {
      // Поиск в сети может быть запрещён: остаются сохранённые адреса и QR.
    }
  }

  /// Метка журнала для поиска в сети. Сам ключ по ней не восстановить.
  static Future<String> ledgerTag(Uint8List key) async {
    final mac = await Hmac.sha256()
        .calculateMac(utf8.encode('finansy tag'), secretKey: SecretKey(key));
    return base64Url.encode(mac.bytes.sublist(0, 9));
  }

  void _onLocalChange() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 700), syncAll);
  }

  Future<List<String>> localAddresses() async {
    final list =
        await NetworkInterface.list(type: InternetAddressType.IPv4);
    final all = [
      for (final i in list)
        for (final a in i.addresses)
          if (!a.isLoopback) a.address,
    ];
    // Домашние сети первыми: по ним соединение вероятнее всего.
    int rank(String a) => a.startsWith('192.168.')
        ? 0
        : a.startsWith('10.') || a.startsWith('172.')
            ? 1
            : 2;
    return all..sort((a, b) => rank(a).compareTo(rank(b)));
  }

  Future<Invite> invite() async => Invite(
      key: store.ledgerKey, addrs: await localAddresses(), port: port);

  /// Подключение по QR-коду. Ключ меняем только после удачного обмена.
  Future<void> join(Invite inv) async {
    await _exchange(inv.addrs, inv.port, inv.key, onReady: () {
      store.adoptKey(inv.key);
    });
    await _advertise();
    notifyListeners();
  }

  /// Прекращает обмен со всеми: со сменой ключа прежние телефоны не войдут.
  Future<void> unlink() async {
    store.adoptKey(Store.randomKey());
    _found.clear();
    errors.clear();
    await _advertise();
    notifyListeners();
  }

  Future<void> syncAll() async {
    if (!running) return;
    if (_busy.isNotEmpty) {
      _again = true;
      return;
    }
    await Future.wait([
      for (final id in {...store.peers.keys, ..._found.keys}) _trySync(id),
    ]);
  }

  Future<void> _trySync(String id) async {
    if (!_busy.add(id)) {
      _again = true;
      return;
    }
    notifyListeners();
    try {
      final found = _found[id], known = store.peers[id];
      try {
        await _exchange(
            {...?found?.addrs, ...?known?.addrs}.toList(),
            found?.port ?? known!.port,
            store.ledgerKey);
      } catch (_) {
        // Пока пробовали, поиск мог принести новый адрес: его не трогаем.
        if (_found[id] == found) _found.remove(id);
        rethrow;
      }
      errors.remove(id);
    } on SyncError catch (e) {
      errors[id] = e.message;
    } catch (_) {
      errors[id] = 'Обмен прервался, повторю сам';
    } finally {
      _busy.remove(id);
      if (_again && _busy.isEmpty) {
        _again = false;
        if (running) _onLocalChange();
      }
      notifyListeners();
    }
  }

  Future<Socket> _connect(List<String> addrs, int port) async {
    for (final a in addrs) {
      try {
        return await Socket.connect(a, port,
            timeout: const Duration(seconds: 3));
      } catch (_) {
        // Пробуем следующий адрес.
      }
    }
    throw SyncError('Не в сети');
  }

  Future<Map<String, dynamic>> _hello() async => {
        'dev': store.deviceId,
        'name': store.deviceName,
        'addrs': await localAddresses(),
        'port': port,
      };

  void _remember(Map<String, dynamic> hello, String remoteAddr) {
    final p = Peer.tryParse({...hello, 'id': hello['dev']});
    if (p == null || p.id == store.deviceId) return;
    p
      ..addrs = {remoteAddr, ...p.addrs}.toList()
      ..lastSync = DateTime.now().millisecondsSinceEpoch;
    errors.remove(p.id);
    store.putPeer(p);
  }

  /// Записи, которых у другой стороны нет или они старее.
  List<Map<String, dynamic>> _missingAt(Map<String, dynamic> theirs) => [
        for (final r in store.records)
          if (theirs[r.id] != r.stamp && r.newerThan(_stampRec(theirs[r.id])))
            r.toJson(),
      ];

  static Rec? _stampRec(Object? stamp) {
    if (stamp is! String) return null;
    final i = stamp.indexOf(':');
    final ts = i < 0 ? null : int.tryParse(stamp.substring(0, i));
    if (ts == null) return null;
    return Rec(
        id: '', kind: '', ts: ts, dev: stamp.substring(i + 1), data: const {});
  }

  Future<void> _exchange(List<String> addrs, int port, Uint8List key,
      {void Function()? onReady}) async {
    final socket = await _connect(addrs, port);
    final remote = socket.remoteAddress.address;
    try {
      final ch = await SecureChannel.open(socket, key, client: true);
      await ch.send({'hello': await _hello(), 'sum': store.summary()});
      final a = await ch.receive();
      onReady?.call();
      store.merge(a['recs'] as List);
      await ch.send({'recs': _missingAt(a['sum'] as Map<String, dynamic>)});
      await ch.receive();
      _remember(a['hello'] as Map<String, dynamic>, remote);
    } finally {
      socket.destroy();
    }
  }

  Future<void> _serve(Socket socket) async {
    final remote = socket.remoteAddress.address;
    try {
      final ch = await SecureChannel.open(socket, store.ledgerKey, client: false);
      final q = await ch.receive();
      await ch.send({
        'hello': await _hello(),
        'sum': store.summary(),
        'recs': _missingAt(q['sum'] as Map<String, dynamic>),
      });
      final b = await ch.receive();
      store.merge(b['recs'] as List);
      await ch.send({'ok': 1});
      _remember(q['hello'] as Map<String, dynamic>, remote);
      notifyListeners();
    } catch (_) {
      // Чужое или оборванное соединение: данные уже слиты целиком либо никак.
    } finally {
      // Даём последнему сообщению уйти до закрытия.
      unawaited(socket.close().catchError((_) {}).timeout(
          const Duration(seconds: 5), onTimeout: () {}).whenComplete(socket.destroy));
    }
  }
}
