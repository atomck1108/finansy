import 'dart:convert';

import 'package:nsd/nsd.dart' as nsd;

import 'engine.dart';

/// Поиск через системный Bonjour (iPhone) и NSD (Android).
class NsdDiscovery implements Discovery {
  static const _type = '_finansy._tcp';

  nsd.Registration? _reg;
  nsd.Discovery? _disc;

  @override
  Future<void> start({
    required String deviceId,
    required String ledgerTag,
    required int port,
    required void Function(String, List<String>, int) onFound,
  }) async {
    _reg = await nsd.register(nsd.Service(
      name: 'finansy-$deviceId',
      type: _type,
      port: port,
      txt: {'id': utf8.encode(deviceId), 'tag': utf8.encode(ledgerTag)},
    ));
    final d = await nsd.startDiscovery(_type,
        ipLookupType: nsd.IpLookupType.v4);
    _disc = d;
    d.addServiceListener((s, status) {
      if (status != nsd.ServiceStatus.found) return;
      final id = s.txt?['id'], tag = s.txt?['tag'], p = s.port;
      if (id == null || tag == null || p == null) return;
      if (utf8.decode(tag, allowMalformed: true) != ledgerTag) return;
      onFound(utf8.decode(id, allowMalformed: true),
          [for (final a in s.addresses ?? const []) a.address], p);
    });
  }

  @override
  Future<void> stop() async {
    final r = _reg, d = _disc;
    _reg = null;
    _disc = null;
    if (d != null) await nsd.stopDiscovery(d);
    if (r != null) await nsd.unregister(r);
  }
}
