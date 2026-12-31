import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../bank/bank_inbox.dart';
import '../core/model.dart';
import '../core/store.dart';
import '../l10n.dart';
import 'common.dart';

/// Траты из уведомлений: одно нажатие на категорию — и запись разобрана.
class PendingPage extends StatelessWidget {
  const PendingPage({super.key, required this.store});

  final Store store;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(S.of(context).pendingTitle)),
        body: ListenableBuilder(
          listenable: store,
          builder: (context, _) {
            final list = store.pending;
            if (list.isEmpty) return EmptyHint(S.of(context).pendingEmpty);
            return ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              itemCount: list.length,
              separatorBuilder: (_, _) => const SizedBox(height: 12),
              itemBuilder: (_, i) =>
                  _PendingCard(key: ValueKey(list[i].id), store: store, op: list[i]),
            );
          },
        ),
      );
}

class _PendingCard extends StatelessWidget {
  const _PendingCard({super.key, required this.store, required this.op});

  final Store store;
  final Op op;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context), theme = Theme.of(context);
    final cats = store.categories(income: op.income);
    // Категория, выбранная для этого магазина в прошлый раз, идёт первой.
    final hint = store.suggestCategory(op);
    final first = cats.indexWhere((c) => c.id == hint);
    if (first > 0) cats.insert(0, cats.removeAt(first));
    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text('${op.income ? '+' : '−'}${s.minor(op.amount, op.cur)}',
                style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: op.income ? theme.colorScheme.primary : null)),
          ),
          IconButton(
            tooltip: s.notExpense,
            icon: const Icon(Icons.close),
            onPressed: () => store.deleteOp(op.id),
          ),
        ]),
        if (op.note.isNotEmpty) Text(op.note, style: theme.textTheme.bodyLarge),
        Text(
          [
            s.moment(op.created),
            if (store.peers.isNotEmpty) op.author,
          ].join(' · '),
          style: theme.textTheme.bodySmall
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 4, children: [
          for (final c in cats)
            ChoiceChip(
              showCheckmark: false,
              label: Text('${c.emoji} ${s.category(c)}'),
              selected: c.id == hint,
              onSelected: (_) => store.updateOp(op.withCategory(c.id)),
            ),
        ]),
      ]),
    );
  }
}

/// Настройка чтения уведомлений: доступ, приложения, что пришло последним.
class BankPage extends StatefulWidget {
  const BankPage({super.key, required this.inbox, this.ios});

  final BankInbox inbox;

  /// Для тестов; обычно определяется по телефону.
  final bool? ios;

  @override
  State<BankPage> createState() => _BankPageState();
}

class _BankPageState extends State<BankPage> with WidgetsBindingObserver {
  static const _channel = MethodChannel('finansy/bank');

  bool _access = false;
  Set<String> _chosen = {};
  Map<String, String> _apps = {};
  String _query = '';

  late final bool _ios = widget.ios ?? Platform.isIOS;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (!_ios) _load();
    widget.inbox.seen();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Вернулись из настроек телефона: доступ мог измениться.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_ios) _load();
  }

  Future<void> _load() async {
    final access = await _channel.invokeMethod<bool>('access');
    final chosen = await _channel.invokeListMethod<String>('chosen');
    final apps = await _channel.invokeMapMethod<String, String>('installed');
    if (!mounted) return;
    setState(() {
      _access = access ?? false;
      _chosen = {...?chosen};
      _apps = apps ?? {};
    });
  }

  void _toggle(String app, bool on) {
    setState(() => on ? _chosen.add(app) : _chosen.remove(app));
    _channel.invokeMethod<void>('choose', _chosen.toList());
  }

  /// Выбранные, затем похожие на банк, затем остальные по алфавиту.
  List<MapEntry<String, String>> _sorted() {
    final q = _query.trim().toLowerCase();
    int rank(MapEntry<String, String> e) => _chosen.contains(e.key)
        ? 0
        : _bankish.hasMatch('${e.key} ${e.value}')
            ? 1
            : 2;
    return [
      for (final e in _apps.entries)
        if (q.isEmpty || e.value.toLowerCase().contains(q)) e,
    ]..sort((a, b) {
        final r = rank(a).compareTo(rank(b));
        return r != 0
            ? r
            : a.value.toLowerCase().compareTo(b.value.toLowerCase());
      });
  }

  static final _bankish = RegExp(
      r'bank|банк|sber|сбер|tinkoff|vtb|втб|momo|zalopay|vnpay|viettelpay|'
      r'vietcom|techcom|\bvcb|bidv|agribank|wallet|messaging|\bmms\b|\bsms\b|pay\b',
      caseSensitive: false);

  @override
  Widget build(BuildContext context) {
    final s = S.of(context), theme = Theme.of(context);
    final small = theme.textTheme.bodySmall;
    Widget head(String t) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
          child: Text(t,
              style: theme.textTheme.titleSmall
                  ?.copyWith(color: theme.colorScheme.primary)),
        );
    Widget hint(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
        child: Text(t, style: small));
    final apps = _sorted();

    return Scaffold(
      appBar: AppBar(title: Text(s.bankTitle)),
      body: ListenableBuilder(
        listenable: widget.inbox,
        builder: (context, _) => CustomScrollView(slivers: [
          SliverList.list(children: [
            if (_ios)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(s.iosSteps, style: theme.textTheme.bodyLarge),
              )
            else ...[
              ListTile(
                leading: Icon(
                    _access ? Icons.check_circle : Icons.error_outline,
                    color: _access
                        ? theme.colorScheme.primary
                        : theme.colorScheme.error),
                title: Text(s.bankAccess),
                subtitle: Text(_access ? s.bankAccessOn : s.bankAccessOff),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _channel.invokeMethod<void>('openAccess'),
              ),
              if (!_access) ...[
                hint(s.bankRestricted),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: ActionChip(
                      label: Text(s.appInfo),
                      onPressed: () =>
                          _channel.invokeMethod<void>('openAppInfo'),
                    ),
                  ),
                ),
              ],
              if (widget.inbox.hidden)
                ListTile(
                  leading: Icon(Icons.visibility_off_outlined,
                      color: theme.colorScheme.error),
                  title: Text(s.hiddenTitle),
                  subtitle: Text(s.hiddenHint),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () =>
                      _channel.invokeMethod<void>('openNotifications'),
                ),
            ],
            head(s.bankLog),
            if (widget.inbox.log.isEmpty) hint(s.bankLogEmpty) else hint(s.bankLogHint),
            for (final e in widget.inbox.log.take(5))
              ListTile(
                dense: true,
                leading: Icon(e.ok ? Icons.check : Icons.remove,
                    color: e.ok ? theme.colorScheme.primary : null),
                title:
                    Text(e.text, maxLines: 3, overflow: TextOverflow.ellipsis),
                subtitle: Text(
                    '${e.ok ? s.recognized : s.notRecognized} · ${s.moment(e.at)}'),
                onTap: () {
                  Clipboard.setData(ClipboardData(text: e.text));
                  toast(context, s.copied);
                },
              ),
            if (!_ios) ...[
              head(s.bankApps),
              hint(s.bankAppsHint),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: TextField(
                  decoration: InputDecoration(
                      hintText: s.search, prefixIcon: const Icon(Icons.search)),
                  onChanged: (v) => setState(() => _query = v),
                ),
              ),
            ],
          ]),
          if (!_ios)
            SliverList.builder(
              itemCount: apps.length,
              itemBuilder: (_, i) => SwitchListTile(
                key: ValueKey(apps[i].key),
                title: Text(apps[i].value),
                value: _chosen.contains(apps[i].key),
                onChanged: (v) => _toggle(apps[i].key, v),
              ),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 32)),
        ]),
      ),
    );
  }
}
