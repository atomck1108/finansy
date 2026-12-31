import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:path_provider/path_provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../bank/bank_inbox.dart';
import '../core/model.dart';
import '../core/money.dart';
import '../core/rates_api.dart';
import '../core/store.dart';
import '../l10n.dart';
import '../sync/channel.dart';
import '../sync/engine.dart';
import 'bank_page.dart';
import 'common.dart';
import 'entry_page.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage(
      {super.key,
      required this.store,
      required this.engine,
      required this.inbox});

  final Store store;
  final SyncEngine engine;
  final BankInbox inbox;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(S.of(context).settings)),
        body: ListenableBuilder(
          listenable: Listenable.merge([store, engine]),
          builder: (context, _) => ListView(
            padding: const EdgeInsets.only(bottom: 32),
            children: [
              ..._language(context),
              ..._currency(context),
              const SizedBox(height: 16),
              ListTile(
                leading: const Icon(Icons.notifications_active_outlined),
                title: Text(S.of(context).bankTitle),
                subtitle: Text(S.of(context).bankHint),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => BankPage(inbox: inbox))),
              ),
              ..._phones(context),
              ..._rates(context),
              ..._categories(context),
              ..._backup(context),
            ],
          ),
        ),
      );

  Widget _head(BuildContext context, String text) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 24, 16, 4),
        child: Text(text,
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
                color: Theme.of(context).colorScheme.primary)),
      );

  List<Widget> _language(BuildContext context) => [
        _head(context, S.of(context).language),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Wrap(spacing: 8, children: [
            for (final (code, title) in [
              (null, S.of(context).asOnPhone),
              for (final l in S.all) (l.code, l.languageName),
            ])
              ChoiceChip(
                showCheckmark: false,
                label: Text(title),
                selected: store.lang.value == code,
                onSelected: (_) => store.setLang(code),
              ),
          ]),
        ),
      ];

  List<Widget> _currency(BuildContext context) => [
        _head(context, S.of(context).mainCur),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(spacing: 8, children: [
              for (final c in Cur.values)
                ChoiceChip(
                  key: Key('main-${c.code}'),
                  showCheckmark: false,
                  label: Text('${c.sign} ${S.of(context).curTitle(c)}'),
                  selected: store.mainCur == c,
                  onSelected: (_) => store.setMainCur(c),
                ),
            ]),
            Text(S.of(context).mainCurHint,
                style: Theme.of(context).textTheme.bodySmall),
          ]),
        ),
      ];

  List<Widget> _phones(BuildContext context) {
    final s = S.of(context);
    return [
        _head(context, s.phones),
        ListTile(
          leading: const Icon(Icons.smartphone),
          title: Text(store.deviceName),
          subtitle: Text(s.thisPhone),
          trailing: const Icon(Icons.edit_outlined),
          onTap: () async {
            final n = await askText(context, s.phoneName, store.deviceName);
            if (n != null && n.trim().isNotEmpty) store.setDeviceName(n.trim());
          },
        ),
        for (final p in store.peers.values)
          ListTile(
            leading: const Icon(Icons.sync_alt),
            title: Text(p.name.isEmpty ? s.phone : p.name),
            subtitle: Text([
              if (p.lastSync > 0) s.lastSync(s.moment(p.lastSync)),
              if (engine.errors[p.id] case final f?) s.syncFail(f),
            ].join('\n')),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(children: [
            Expanded(
              child: FilledButton.icon(
                icon: const Icon(Icons.qr_code),
                label: Text(s.showQr),
                onPressed: engine.running
                    ? () => Navigator.of(context).push(MaterialPageRoute(
                        builder: (_) => _QrPage(engine: engine)))
                    : null,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton.tonalIcon(
                icon: const Icon(Icons.qr_code_scanner),
                label: Text(s.scan),
                onPressed: () => _scan(context),
              ),
            ),
          ]),
        ),
        if (store.peers.isNotEmpty)
          ListTile(
            leading: const Icon(Icons.sync),
            title: Text(engine.syncing ? s.syncing : s.syncNow),
            onTap: engine.syncing ? null : engine.syncAll,
          ),
        if (store.peers.isNotEmpty)
          ListTile(
            leading: const Icon(Icons.link_off),
            title: Text(s.unlink),
            onTap: () => _unlink(context),
          )
        else
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              s.linkHint,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
      ];
  }

  Future<void> _unlink(BuildContext context) async {
    final s = S.of(context);
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(s.unlinkTitle),
        content: Text(s.unlinkText),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(s.cancel)),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(s.unlink)),
        ],
      ),
    );
    if (yes == true) await engine.unlink();
  }

  Future<void> _scan(BuildContext context) async {
    final s = S.of(context);
    final inv = await Navigator.of(context)
        .push<Invite>(MaterialPageRoute(builder: (_) => const _ScanPage()));
    if (inv == null || !context.mounted) return;
    toast(context, s.connecting);
    try {
      await engine.join(inv);
      if (context.mounted) toast(context, s.linked);
    } catch (e) {
      if (!context.mounted) return;
      final why = e is SyncError && e.fail != SyncFail.offline
          ? s.syncFail(e.fail)
          : s.noAnswer;
      toast(context, why);
    }
  }

  List<Widget> _rates(BuildContext context) {
    final info = store.ratesInfo, r = info.rates, s = S.of(context);
    final when = info.manual
        ? s.rateManual
        : info.at == 0
            ? s.rateBuiltIn
            : s.rateUpdated(s.moment(info.at));
    return [
      _head(context, s.rates),
      ListTile(
        leading: const Icon(Icons.currency_exchange),
        title: Text('1 \$ = ${r.rub.toStringAsFixed(2).replaceAll('.', s.mark)} ₽'
            ' = ${s.major(r.vnd, Cur.vnd)}'),
        subtitle: Text('1 ₽ = ${s.major(r.vnd / r.rub, Cur.vnd)}\n$when'),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Wrap(spacing: 8, children: [
          ActionChip(
            label: Text(s.rateLoad),
            onPressed: () async {
              try {
                store.setRates(await fetchRates(), manual: false);
                if (context.mounted) toast(context, s.rateLoaded);
              } catch (_) {
                if (context.mounted) toast(context, s.rateFailed);
              }
            },
          ),
          ActionChip(
              label: Text(s.rateSet),
              onPressed: () => _manualRates(context)),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
        child: Text('Rates By Exchange Rate API (exchangerate-api.com)',
            style: Theme.of(context).textTheme.bodySmall),
      ),
    ];
  }

  Future<void> _manualRates(BuildContext context) async {
    final s = S.of(context);
    const kb = TextInputType.numberWithOptions(decimal: true);
    double? parse(String? v) => v == null
        ? null
        : double.tryParse(
            v.replaceAll(RegExp(r'[\s\u00A0]'), '').replaceAll(',', '.'));
    final r = store.ratesInfo.rates;
    final rub = parse(await askText(
        context, s.rubPerUsd, r.rub.toStringAsFixed(2),
        keyboard: kb));
    if (rub == null || !context.mounted) return;
    final vnd = parse(await askText(
        context, s.vndPerUsd, r.vnd.toStringAsFixed(0),
        keyboard: kb));
    if (vnd == null || !context.mounted) return;
    if (!Rates.valid(rub) || !Rates.valid(vnd)) {
      toast(context, s.ratePositive);
      return;
    }
    store.setRates(Rates(rub: rub, vnd: vnd), manual: true);
  }

  List<Widget> _categories(BuildContext context) => [
        for (final income in [false, true]) ...[
          _head(context, income
              ? S.of(context).incomeCategories
              : S.of(context).expenseCategories),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Wrap(spacing: 8, children: [
              for (final c in store.categories(income: income))
                InputChip(
                  label: Text('${c.emoji} ${S.of(context).category(c)}'),
                  onPressed: () => _editCategory(context, c, income),
                  onDeleted: () => store.deleteCategory(c),
                  deleteButtonTooltipMessage: S.of(context).delete,
                ),
              ActionChip(
                avatar: const Icon(Icons.add, size: 18),
                label: Text(S.of(context).add),
                onPressed: () => _editCategory(context, null, income),
              ),
            ]),
          ),
        ],
      ];

  /// Одно поле: значок в начале строки необязателен («🐱 Кот»).
  Future<void> _editCategory(
      BuildContext context, Category? old, bool income) async {
    final s = S.of(context);
    final shown = old == null ? '' : s.category(old);
    final text = await askText(
        context,
        old == null ? s.newCategory : s.categoryTitle,
        old == null ? '' : '${old.emoji} $shown');
    if (text == null || text.trim().isEmpty) return;
    final (emoji, name) = splitEmoji(text.trim());
    store.saveCategory(Category(
      id: old?.id ?? 'u-${Store.randomId()}',
      income: income,
      // Имя не меняли — оставляем исходное, иначе перевод «застынет».
      name: old != null && name == shown ? old.name : name,
      emoji: emoji ?? old?.emoji ?? '🏷️',
      order: old?.order ?? 1000,
    ));
  }

  List<Widget> _backup(BuildContext context) => [
        _head(context, S.of(context).dataFile),
        ListTile(
          leading: const Icon(Icons.ios_share),
          title: Text(S.of(context).exportFile),
          subtitle: Text(S.of(context).exportHint),
          onTap: () => _export(context),
        ),
        ListTile(
          leading: const Icon(Icons.file_open_outlined),
          title: Text(S.of(context).importFile),
          subtitle: Text(S.of(context).importHint),
          onTap: () => _import(context),
        ),
      ];

  Future<void> _export(BuildContext context) async {
    final box = context.findRenderObject() as RenderBox?;
    final dir = await getTemporaryDirectory();
    final f = File('${dir.path}/finansy-${dayKey(DateTime.now())}.json');
    await f.writeAsString(store.exportJson(), flush: true);
    await SharePlus.instance.share(ShareParams(
      files: [XFile(f.path, mimeType: 'application/json')],
      sharePositionOrigin:
          box == null ? null : box.localToGlobal(Offset.zero) & box.size,
    ));
  }

  Future<void> _import(BuildContext context) async {
    final s = S.of(context);
    final files = await FilePicker.pickFiles();
    if (files.isEmpty) return;
    final bytes = await files.first.readAsBytes();
    if (!context.mounted) return;
    try {
      final n = store.importJson(utf8.decode(bytes));
      toast(context, n == 0 ? s.importNothing : s.imported(n));
    } on FormatException {
      toast(context, s.notOurFile);
    }
  }
}

/// «🐱 Кот» → (🐱, Кот); без значка в начале → (null, весь текст).
(String?, String) splitEmoji(String s) {
  final first = s.characters.first;
  final rest = s.substring(first.length).trim();
  final isEmoji = !RegExp(r'[\p{L}\p{N}\p{P}]', unicode: true).hasMatch(first);
  return isEmoji && rest.isNotEmpty ? (first, rest) : (null, s);
}

class _QrPage extends StatefulWidget {
  const _QrPage({required this.engine});

  final SyncEngine engine;

  @override
  State<_QrPage> createState() => _QrPageState();
}

class _QrPageState extends State<_QrPage> {
  late final Future<Invite> _invite = widget.engine.invite();

  /// Связанные до показа кода: новый телефон в списке значит «готово».
  late final Set<String> _before;

  @override
  void initState() {
    super.initState();
    _before = {...widget.engine.store.peers.keys};
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(S.of(context).linkPhones)),
        body: ListenableBuilder(
          listenable: widget.engine,
          builder: (context, _) {
            for (final p in widget.engine.store.peers.values) {
              if (!_before.contains(p.id)) return _done(p.name);
            }
            return _code();
          },
        ),
      );

  Widget _done(String name) => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.check_circle,
              size: 72, color: Theme.of(context).colorScheme.primary),
          EmptyHint(S.of(context)
              .linkedWith(name.isEmpty ? S.of(context).phone : name)),
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: Text(S.of(context).close),
          ),
        ]),
      );

  Widget _code() => FutureBuilder(
        future: _invite,
        builder: (context, snap) {
          final inv = snap.data;
          if (inv == null) return const SizedBox.shrink();
          if (inv.addrs.isEmpty) {
            return EmptyHint(S.of(context).noWifi);
          }
          return ListView(
            padding: const EdgeInsets.all(24),
            children: [
              Center(
                child: Container(
                  color: Colors.white,
                  padding: const EdgeInsets.all(16),
                  child: QrImageView(data: inv.encode(), size: 280),
                ),
              ),
              const SizedBox(height: 24),
              Text(
                S.of(context).qrHint,
                textAlign: TextAlign.center,
              ),
            ],
          );
        },
      );
}

class _ScanPage extends StatefulWidget {
  const _ScanPage();

  @override
  State<_ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends State<_ScanPage> {
  bool _done = false;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(S.of(context).pointAtQr)),
        body: MobileScanner(
          errorBuilder: (context, e) => EmptyHint(
              e.errorCode == MobileScannerErrorCode.permissionDenied
                  ? S.of(context).noCamera
                  : S.of(context).cameraFailed),
          onDetect: (capture) {
            if (_done) return;
            for (final b in capture.barcodes) {
              final inv = Invite.tryParse(b.rawValue ?? '');
              if (inv == null) continue;
              _done = true;
              Navigator.pop(context, inv);
              return;
            }
          },
        ),
      );
}
