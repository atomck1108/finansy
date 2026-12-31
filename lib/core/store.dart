import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show ChangeNotifier, ValueNotifier;

import 'model.dart';
import 'money.dart';

/// Другой телефон, с которым ведём общий журнал.
class Peer {
  Peer({
    required this.id,
    required this.name,
    required this.addrs,
    required this.port,
    this.lastSync = 0,
  });

  final String id;
  String name;
  List<String> addrs;
  int port;
  int lastSync;

  Map<String, dynamic> toJson() =>
      {'id': id, 'name': name, 'addrs': addrs, 'port': port, 'last': lastSync};

  static Peer? tryParse(Object? j) {
    if (j is! Map || j['id'] is! String || j['port'] is! int) return null;
    return Peer(
      id: j['id'] as String,
      name: j['name'] is String ? j['name'] as String : '',
      addrs: [
        if (j['addrs'] is List)
          for (final a in j['addrs'] as List)
            if (a is String) a,
      ],
      port: j['port'] as int,
      lastSync: j['last'] is int ? j['last'] as int : 0,
    );
  }
}

/// Файл журнала не читается. Молча начинать с нуля нельзя: затёрли бы данные.
class StoreDamaged implements Exception {
  StoreDamaged(this.path);
  final String path;
  @override
  String toString() => 'StoreDamaged: $path';
}

/// Журнал операций на телефоне: в памяти и в одном JSON-файле.
class Store extends ChangeNotifier {
  Store._(this._file);

  final File _file;
  final Map<String, Rec> _recs = {};

  late String deviceId;
  late String deviceName;

  /// Общий ключ связанных телефонов, 32 байта.
  late Uint8List ledgerKey;
  final Map<String, Peer> peers = {};

  Cur inputCur = Cur.rub;
  Cur viewCur = Cur.rub;

  /// Валюта, выбранная в настройках: с неё начинаются и ввод, и итоги.
  /// null — ещё не выбирали, тогда помним последние.
  Cur? _mainCur;
  Cur get mainCur => _mainCur ?? viewCur;

  /// Язык, выбранный в настройках; null — как в телефоне.
  final lang = ValueNotifier<String?>(null);
  int _clock = 0;

  /// Вызывается после правки на этом телефоне (не после слияния).
  void Function()? onLocalChange;

  List<Op>? _ops;
  Map<String, Category>? _cats;
  Future<void> _saving = Future.value();
  Future<void>? _queued;

  /// Последняя запись на диск не удалась (например, кончилось место).
  bool saveFailed = false;

  static String randomId([int bytes = 9]) {
    final r = Random.secure();
    return base64Url
        .encode(List.generate(bytes, (_) => r.nextInt(256)))
        .replaceAll('=', '');
  }

  static Uint8List randomKey() {
    final r = Random.secure();
    return Uint8List.fromList(List.generate(32, (_) => r.nextInt(256)));
  }

  static Future<Store> open(File file, {required String deviceName}) async {
    final s = Store._(file);
    final bak = File('${file.path}.bak');
    if (!await file.exists() && !await bak.exists()) {
      s
        ..deviceId = randomId()
        ..deviceName = deviceName
        ..ledgerKey = randomKey();
      for (final c in Category.defaults) {
        s._recs[c.id] = Rec(
            id: c.id, kind: Rec.kindCategory, ts: 0, dev: '', data: c.toData());
      }
      await s.save();
      return s;
    }
    for (final f in [file, bak]) {
      if (!await f.exists()) continue;
      try {
        s._load(jsonDecode(await f.readAsString()) as Map<String, dynamic>);
        return s;
      } catch (_) {
        // Пробуем предыдущую копию.
      }
    }
    throw StoreDamaged(file.path);
  }

  void _load(Map<String, dynamic> j) {
    _recs.clear();
    peers.clear();
    final key = base64Decode(j['key'] as String);
    if (key.length != 32) throw const FormatException('key');
    ledgerKey = key;
    deviceId = j['dev'] as String;
    deviceName = j['name'] as String;
    _mainCur = Cur.tryParse(j['mainCur']);
    inputCur = _mainCur ?? Cur.tryParse(j['inCur']) ?? Cur.rub;
    viewCur = _mainCur ?? Cur.tryParse(j['viewCur']) ?? Cur.rub;
    lang.value = j['lang'] is String ? j['lang'] as String : null;
    _clock = j['clock'] as int? ?? 0;
    for (final r in j['recs'] as List) {
      final rec = Rec.tryParse(r);
      if (rec != null) _recs[rec.id] = rec;
    }
    for (final p in j['peers'] as List? ?? const []) {
      final peer = Peer.tryParse(p);
      if (peer != null) peers[peer.id] = peer;
    }
  }

  /// Правки, сделанные до начала записи, попадают в неё все сразу.
  Future<void> save() => _queued ??= _saving = _saving.then((_) async {
        _queued = null;
        var failed = false;
        try {
          await _write();
        } catch (_) {
          failed = true;
        }
        if (failed != saveFailed) {
          saveFailed = failed;
          notifyListeners();
        }
      });

  /// Пишем во временный файл и переименовываем: обрыв записи не портит данные.
  Future<void> _write() async {
    final text = jsonEncode({
      'v': 1,
      'dev': deviceId,
      'name': deviceName,
      'key': base64Encode(ledgerKey),
      'inCur': inputCur.code,
      'viewCur': viewCur.code,
      'mainCur': ?_mainCur?.code,
      'lang': lang.value,
      'clock': _clock,
      'peers': [for (final p in peers.values) p.toJson()],
      'recs': [for (final r in _recs.values) r.toJson()],
    });
    final tmp = File('${_file.path}.tmp');
    await tmp.writeAsString(text, flush: true);
    if (await _file.exists()) await _file.rename('${_file.path}.bak');
    await tmp.rename(_file.path);
  }

  // ---- Чтение ----

  Iterable<Rec> get records => _recs.values;
  Rec? record(String id) => _recs[id];

  /// Операции: новые сверху.
  List<Op> get ops => _ops ??= [
        for (final r in _recs.values)
          if (r.kind == Rec.kindOp && !r.deleted) ?Op.tryParse(r),
      ]..sort((a, b) {
          final d = b.day.compareTo(a.day);
          if (d != 0) return d;
          final c = b.created.compareTo(a.created);
          return c != 0 ? c : b.id.compareTo(a.id);
        });

  /// Траты из уведомлений банка, которым ещё не выбрали категорию.
  List<Op> get pending => [
        for (final o in ops)
          if (o.categoryId.isEmpty) o,
      ];

  /// Категория последней операции с тем же описанием.
  String? suggestCategory(Op op) {
    if (op.note.isEmpty) return null;
    for (final o in ops) {
      if (o.categoryId.isNotEmpty &&
          o.income == op.income &&
          o.note == op.note &&
          _recs[o.categoryId]?.deleted == false) {
        return o.categoryId;
      }
    }
    return null;
  }

  Map<String, Category> get _catMap => _cats ??= {
        for (final r in _recs.values)
          if (r.kind == Rec.kindCategory) r.id: ?Category.tryParse(r),
      };

  /// Категория операции, в том числе уже удалённая из списка.
  Category category(String id) =>
      _catMap[id] ??
      Category(id: id, income: false, name: '', emoji: '•');

  List<Category> categories({required bool income}) => [
        for (final c in _catMap.values)
          if (c.income == income && !(_recs[c.id]?.deleted ?? true)) c,
      ]..sort((a, b) {
          final o = a.order.compareTo(b.order);
          return o != 0 ? o : a.name.compareTo(b.name);
        });

  RatesInfo get ratesInfo {
    final r = _recs[RatesInfo.recId];
    return (r == null || r.deleted ? null : RatesInfo.tryParse(r)) ??
        const RatesInfo(rates: Rates.fallback, at: 0, manual: false);
  }

  // ---- Правки на этом телефоне ----

  int _tick() {
    _clock = max(DateTime.now().millisecondsSinceEpoch, _clock + 1);
    return _clock;
  }

  void _put(String id, String kind, Map<String, dynamic> data,
      {bool deleted = false}) {
    _recs[id] = Rec(
        id: id,
        kind: kind,
        ts: _tick(),
        dev: deviceId,
        data: data,
        deleted: deleted);
    _changed();
    onLocalChange?.call();
  }

  void _changed() {
    _ops = null;
    _cats = null;
    unawaited(save());
    notifyListeners();
  }

  Op addOp({
    required bool income,
    required int amount,
    required Cur cur,
    required String categoryId,
    required DateTime day,
    String note = '',
    String? id,
    int? created,
  }) {
    final op = Op(
      id: id ?? randomId(),
      income: income,
      amount: amount,
      cur: cur,
      categoryId: categoryId,
      day: dayOnly(day),
      rates: ratesInfo.rates,
      note: note.trim(),
      author: deviceName,
      created: created ?? DateTime.now().millisecondsSinceEpoch,
    );
    _put(op.id, Rec.kindOp, op.toData());
    return op;
  }

  void updateOp(Op op) => _put(op.id, Rec.kindOp, op.toData());

  void deleteOp(String id) {
    if (_recs.containsKey(id)) _put(id, Rec.kindOp, const {}, deleted: true);
  }

  void saveCategory(Category c) => _put(c.id, Rec.kindCategory, c.toData());

  /// Имя и значок оставляем: старые операции продолжают их показывать.
  void deleteCategory(Category c) =>
      _put(c.id, Rec.kindCategory, c.toData(), deleted: true);

  void setRates(Rates r, {required bool manual}) => _put(
      RatesInfo.recId,
      Rec.kindRates,
      RatesInfo(
              rates: r,
              at: DateTime.now().millisecondsSinceEpoch,
              manual: manual)
          .toData());

  void setInputCur(Cur c) {
    inputCur = c;
    unawaited(save());
    notifyListeners();
  }

  void setViewCur(Cur c) {
    viewCur = c;
    unawaited(save());
    notifyListeners();
  }

  void setMainCur(Cur c) {
    _mainCur = inputCur = viewCur = c;
    unawaited(save());
    notifyListeners();
  }

  void setLang(String? code) {
    lang.value = code;
    unawaited(save());
    notifyListeners();
  }

  void setDeviceName(String name) {
    deviceName = name;
    unawaited(save());
    notifyListeners();
  }

  // ---- Слияние ----

  Map<String, String> summary() =>
      {for (final r in _recs.values) r.id: r.stamp};

  /// Принимает записи другого телефона, возвращает число изменившихся.
  int merge(Iterable<Object?> incoming) {
    var n = 0;
    for (final j in incoming) {
      final rec = j is Rec ? j : Rec.tryParse(j);
      if (rec == null || !rec.newerThan(_recs[rec.id])) continue;
      _recs[rec.id] = rec;
      _clock = max(_clock, rec.ts);
      n++;
    }
    if (n > 0) _changed();
    return n;
  }

  void putPeer(Peer p) {
    peers[p.id] = p;
    unawaited(save());
    notifyListeners();
  }

  /// Переход в общий журнал другого телефона. Свои записи остаются и сольются.
  void adoptKey(Uint8List key) {
    if (base64Encode(key) == base64Encode(ledgerKey)) return;
    ledgerKey = key;
    peers.clear();
    unawaited(save());
    notifyListeners();
  }

  String exportJson() => jsonEncode({
        'format': 'finansy',
        'v': 1,
        'recs': [for (final r in _recs.values) r.toJson()],
      });

  /// Добавляет записи из файла. Повторный импорт ничего не удваивает.
  int importJson(String text) {
    final j = jsonDecode(text);
    if (j is! Map || j['format'] != 'finansy' || j['recs'] is! List) {
      throw const FormatException('not a finansy file');
    }
    final n = merge(j['recs'] as List);
    if (n > 0) onLocalChange?.call();
    return n;
  }
}
