import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'bank/bank_inbox.dart';
import 'core/rates_api.dart';
import 'core/store.dart';
import 'l10n.dart';
import 'sync/discovery_nsd.dart';
import 'sync/engine.dart';
import 'ui/home.dart';

/// Имя телефона по умолчанию; меняется в настройках.
Future<String> _deviceName() async {
  if (Platform.isIOS) return 'iPhone';
  try {
    return await const MethodChannel('finansy/device')
            .invokeMethod<String>('model') ??
        'Android';
  } catch (_) {
    return 'Android';
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final dir = await getApplicationSupportDirectory();
  try {
    final store = await Store.open(File('${dir.path}/ledger.json'),
        deviceName: await _deviceName());
    runApp(FinansyApp(
        store: store,
        engine: SyncEngine(store, discovery: NsdDiscovery()),
        inbox: BankInbox(store, dir)));
  } on StoreDamaged catch (e) {
    runApp(MaterialApp(
      supportedLocales: S.locales,
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(S.of(context).damaged(e.path)),
            ),
          ),
        ),
      ),
    ));
  }
}

class FinansyApp extends StatefulWidget {
  const FinansyApp(
      {super.key,
      required this.store,
      required this.engine,
      required this.inbox});

  final Store store;
  final SyncEngine engine;
  final BankInbox inbox;

  @override
  State<FinansyApp> createState() => _FinansyAppState();
}

class _FinansyAppState extends State<FinansyApp> with WidgetsBindingObserver {
  Future<void> _queue = Future.value();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _resume();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// В фоне система закрывает сокеты, поэтому при возврате поднимаем их заново.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _resume();
    if (state == AppLifecycleState.paused) _enqueue(widget.engine.stop);
  }

  void _enqueue(Future<void> Function() f) =>
      _queue = _queue.then((_) => f()).catchError((_) {});

  void _resume() {
    _enqueue(widget.engine.start);
    unawaited(widget.inbox.start());
    unawaited(_refreshRates());
  }

  Future<void> _refreshRates() async {
    final info = widget.store.ratesInfo;
    final age = DateTime.now().millisecondsSinceEpoch - info.at;
    if (info.manual || age < const Duration(hours: 12).inMilliseconds) return;
    try {
      widget.store.setRates(await fetchRates(), manual: false);
    } catch (_) {
      // Нет интернета: работаем по последнему курсу, его дата видна в настройках.
    }
  }

  ThemeData _theme(Brightness b) {
    final scheme = ColorScheme.fromSeed(
        seedColor: const Color(0xFF0B7A5B), brightness: b);
    return ThemeData(
      colorScheme: scheme,
      appBarTheme: AppBarTheme(
          backgroundColor: scheme.surface, scrolledUnderElevation: 0),
      snackBarTheme:
          const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    );
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: widget.store.lang,
        builder: (context, lang, _) => MaterialApp(
          onGenerateTitle: (context) => S.of(context).appName,
          debugShowCheckedModeBanner: false,
          theme: _theme(Brightness.light),
          darkTheme: _theme(Brightness.dark),
          locale: lang == null ? null : Locale(lang),
          supportedLocales: S.locales,
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: Home(
              store: widget.store,
              engine: widget.engine,
              inbox: widget.inbox),
        ),
      );
}
