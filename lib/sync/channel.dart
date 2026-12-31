import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// Почему обмен не удался; текст на языке телефона даёт экран.
enum SyncFail { offline, broken, notLinked, notOurApp, badData, tooMuch }

class SyncError implements Exception {
  SyncError(this.fail);
  final SyncFail fail;
  @override
  String toString() => 'SyncError: ${fail.name}';
}

/// Шифрованный канал между двумя телефонами с общим ключом журнала.
///
/// Каждая сторона шлёт случайные 32 байта; из них и общего ключа выводятся
/// два ключа AES-256-GCM, свой на каждое направление. Чужой телефон без ключа
/// не расшифрует ни одного сообщения и не пришлёт своё, а записанный раньше
/// обмен повторить нельзя: случайные байты каждый раз новые.
class SecureChannel {
  SecureChannel._(this._socket, this._in, this._sendKey, this._recvKey);

  static const _magic = [0x46, 0x49, 0x4e, 0x31]; // FIN1
  static const _maxFrame = 64 * 1024 * 1024;
  static const _timeout = Duration(seconds: 15);
  static final _aes = AesGcm.with256bits();

  final Socket _socket;
  final _Reader _in;
  final SecretKey _sendKey;
  final SecretKey _recvKey;
  int _sent = 0;
  int _received = 0;

  static Future<SecureChannel> open(
    Socket socket,
    Uint8List key, {
    required bool client,
  }) async {
    // Обрыв связи увидит чтение; у записи та же ошибка осталась бы без хозяина.
    socket.done.ignore();
    final reader = _Reader(socket);
    final r = Random.secure();
    final mine = Uint8List.fromList(List.generate(32, (_) => r.nextInt(256)));
    socket.add([..._magic, ...mine]);
    final hello = await reader.read(36).timeout(_timeout);
    for (var i = 0; i < 4; i++) {
      if (hello[i] != _magic[i]) throw SyncError(SyncFail.notOurApp);
    }
    final theirs = hello.sublist(4);
    final salt = client ? [...mine, ...theirs] : [...theirs, ...mine];
    Future<SecretKey> derive(String info) =>
        Hkdf(hmac: Hmac.sha256(), outputLength: 32).deriveKey(
            secretKey: SecretKey(key), nonce: salt, info: utf8.encode(info));
    final c2s = await derive('finansy c2s'), s2c = await derive('finansy s2c');
    return SecureChannel._(
        socket, reader, client ? c2s : s2c, client ? s2c : c2s);
  }

  static List<int> _nonce(int n) =>
      (ByteData(12)..setUint64(4, n)).buffer.asUint8List();

  Future<void> send(Map<String, dynamic> msg) async {
    final box = await _aes.encrypt(gzip.encode(utf8.encode(jsonEncode(msg))),
        secretKey: _sendKey, nonce: _nonce(_sent++));
    final len = box.cipherText.length + 16;
    if (len > _maxFrame) throw SyncError(SyncFail.tooMuch);
    _socket
      ..add((ByteData(4)..setUint32(0, len)).buffer.asUint8List())
      ..add(box.cipherText)
      ..add(box.mac.bytes);
    await _socket.flush().timeout(_timeout);
  }

  Future<Map<String, dynamic>> receive() async {
    final head = await _in.read(4).timeout(_timeout);
    final len = ByteData.sublistView(head).getUint32(0);
    if (len < 16 || len > _maxFrame) throw SyncError(SyncFail.badData);
    final body = await _in.read(len).timeout(_timeout);
    final List<int> plain;
    try {
      plain = await _aes.decrypt(
        SecretBox(Uint8List.sublistView(body, 0, len - 16),
            nonce: _nonce(_received++),
            mac: Mac(Uint8List.sublistView(body, len - 16))),
        secretKey: _recvKey,
      );
    } on SecretBoxAuthenticationError {
      throw SyncError(SyncFail.notLinked);
    }
    final j = jsonDecode(utf8.decode(gzip.decode(plain)));
    if (j is! Map<String, dynamic>) throw SyncError(SyncFail.badData);
    return j;
  }
}

class _Reader {
  _Reader(Stream<Uint8List> s) : _it = StreamIterator(s);

  final StreamIterator<Uint8List> _it;
  Uint8List _chunk = Uint8List(0);
  int _pos = 0;

  Future<Uint8List> read(int n) async {
    final out = BytesBuilder(copy: false);
    while (out.length < n) {
      if (_pos == _chunk.length) {
        if (!await _it.moveNext()) throw SyncError(SyncFail.broken);
        _chunk = _it.current;
        _pos = 0;
      }
      final take = min(n - out.length, _chunk.length - _pos);
      out.add(Uint8List.sublistView(_chunk, _pos, _pos + take));
      _pos += take;
    }
    return out.takeBytes();
  }
}
