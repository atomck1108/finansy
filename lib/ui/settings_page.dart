import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:path_provider/path_provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../core/model.dart';
import '../core/money.dart';
import '../core/rates_api.dart';
import '../core/store.dart';
import '../sync/channel.dart';
import '../sync/engine.dart';
import 'common.dart';
import 'entry_page.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key, required this.store, required this.engine});

  final Store store;
  final SyncEngine engine;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Настройки')),
        body: ListenableBuilder(
          listenable: Listenable.merge([store, engine]),
          builder: (context, _) => ListView(
            padding: const EdgeInsets.only(bottom: 32),
            children: [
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

  List<Widget> _phones(BuildContext context) => [
        _head(context, 'Телефоны'),
        ListTile(
          leading: const Icon(Icons.smartphone),
          title: Text(store.deviceName),
          subtitle: const Text('Этот телефон. Имя видно у общих записей'),
          trailing: const Icon(Icons.edit_outlined),
          onTap: () async {
            final n = await askText(context, 'Имя телефона', store.deviceName);
            if (n != null && n.trim().isNotEmpty) store.setDeviceName(n.trim());
          },
        ),
        for (final p in store.peers.values)
          ListTile(
            leading: const Icon(Icons.sync_alt),
            title: Text(p.name),
            subtitle: Text([
              if (p.lastSync > 0) 'Обмен: ${momentTitle(p.lastSync)}',
              ?engine.errors[p.id],
            ].join('\n')),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(children: [
            Expanded(
              child: FilledButton.icon(
                icon: const Icon(Icons.qr_code),
                label: const Text('Показать QR'),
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
                label: const Text('Сканировать'),
                onPressed: () => _scan(context),
              ),
            ),
          ]),
        ),
        if (store.peers.isNotEmpty)
          ListTile(
            leading: const Icon(Icons.sync),
            title: Text(
                engine.syncing ? 'Синхронизация…' : 'Синхронизировать сейчас'),
            onTap: engine.syncing ? null : engine.syncAll,
          ),
        if (store.peers.isNotEmpty)
          ListTile(
            leading: const Icon(Icons.link_off),
            title: const Text('Отвязать'),
            onTap: () => _unlink(context),
          )
        else
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              'На одном телефоне покажите QR, на другом отсканируйте. '
              'Оба должны быть в одной Wi-Fi сети. Дальше обмен идёт сам, '
              'когда приложение открыто на обоих.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
      ];

  Future<void> _unlink(BuildContext context) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Отвязать этот телефон?'),
        content: const Text('Обмен со всеми связанными телефонами прекратится. '
            'Записи останутся на каждом. Чтобы связать снова, '
            'понадобится новый QR.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Отмена')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Отвязать')),
        ],
      ),
    );
    if (yes == true) await engine.unlink();
  }

  Future<void> _scan(BuildContext context) async {
    final inv = await Navigator.of(context)
        .push<Invite>(MaterialPageRoute(builder: (_) => const _ScanPage()));
    if (inv == null || !context.mounted) return;
    toast(context, 'Подключаюсь…');
    try {
      await engine.join(inv);
      if (context.mounted) toast(context, 'Готово: данные общие');
    } catch (e) {
      if (!context.mounted) return;
      final why = e is SyncError && e.message != 'Не в сети'
          ? e.message
          : 'Второй телефон не отвечает. Проверьте, что оба в одной Wi-Fi сети '
              'и QR открыт на экране';
      toast(context, why);
    }
  }

  List<Widget> _rates(BuildContext context) {
    final info = store.ratesInfo, r = info.rates;
    final when = info.manual
        ? 'Задан вручную'
        : info.at == 0
            ? 'Встроенный курс на 30.12.2026, свежий ещё не загружен'
            : 'Обновлён: ${momentTitle(info.at)}';
    return [
      _head(context, 'Курсы'),
      ListTile(
        leading: const Icon(Icons.currency_exchange),
        title: Text('1 \$ = ${r.rub.toStringAsFixed(2).replaceAll('.', ',')} ₽'
            ' = ${formatMajor(r.vnd, Cur.vnd)}'),
        subtitle: Text('1 ₽ = ${formatMajor(r.vnd / r.rub, Cur.vnd)}\n$when'),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Wrap(spacing: 8, children: [
          ActionChip(
            label: const Text('Обновить из интернета'),
            onPressed: () async {
              try {
                store.setRates(await fetchRates(), manual: false);
                if (context.mounted) toast(context, 'Курс обновлён');
              } catch (_) {
                if (context.mounted) toast(context, 'Не удалось загрузить курс');
              }
            },
          ),
          ActionChip(
              label: const Text('Задать вручную'),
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
    const kb = TextInputType.numberWithOptions(decimal: true);
    double? parse(String? s) => s == null
        ? null
        : double.tryParse(
            s.replaceAll(RegExp(r'[\s\u00A0]'), '').replaceAll(',', '.'));
    final r = store.ratesInfo.rates;
    final rub = parse(await askText(
        context, 'Рублей за 1 доллар', r.rub.toStringAsFixed(2),
        keyboard: kb));
    if (rub == null || !context.mounted) return;
    final vnd = parse(await askText(
        context, 'Донгов за 1 доллар', r.vnd.toStringAsFixed(0),
        keyboard: kb));
    if (vnd == null || !context.mounted) return;
    if (!Rates.valid(rub) || !Rates.valid(vnd)) {
      toast(context, 'Курс должен быть больше нуля');
      return;
    }
    store.setRates(Rates(rub: rub, vnd: vnd), manual: true);
  }

  List<Widget> _categories(BuildContext context) => [
        for (final income in [false, true]) ...[
          _head(context, income ? 'Категории доходов' : 'Категории расходов'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Wrap(spacing: 8, children: [
              for (final c in store.categories(income: income))
                InputChip(
                  label: Text('${c.emoji} ${c.name}'),
                  onPressed: () => _editCategory(context, c, income),
                  onDeleted: () => store.deleteCategory(c),
                  deleteButtonTooltipMessage: 'Удалить',
                ),
              ActionChip(
                avatar: const Icon(Icons.add, size: 18),
                label: const Text('Добавить'),
                onPressed: () => _editCategory(context, null, income),
              ),
            ]),
          ),
        ],
      ];

  /// Одно поле: значок в начале строки необязателен («🐱 Кот»).
  Future<void> _editCategory(
      BuildContext context, Category? old, bool income) async {
    final text = await askText(
        context,
        old == null ? 'Новая категория, можно с эмодзи' : 'Категория',
        old == null ? '' : '${old.emoji} ${old.name}');
    if (text == null || text.trim().isEmpty) return;
    final (emoji, name) = splitEmoji(text.trim());
    store.saveCategory(Category(
      id: old?.id ?? 'u-${Store.randomId()}',
      income: income,
      name: name,
      emoji: emoji ?? old?.emoji ?? '🏷️',
      order: old?.order ?? 1000,
    ));
  }

  List<Widget> _backup(BuildContext context) => [
        _head(context, 'Файл с данными'),
        ListTile(
          leading: const Icon(Icons.ios_share),
          title: const Text('Сохранить или отправить файл'),
          subtitle: const Text('Копия или обмен, когда телефоны далеко. '
              'Файл не зашифрован'),
          onTap: () => _export(context),
        ),
        ListTile(
          leading: const Icon(Icons.file_open_outlined),
          title: const Text('Загрузить файл'),
          subtitle: const Text('Записи добавятся к имеющимся без повторов'),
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
    final files = await FilePicker.pickFiles();
    if (files.isEmpty) return;
    final bytes = await files.first.readAsBytes();
    if (!context.mounted) return;
    try {
      final n = store.importJson(utf8.decode(bytes));
      toast(context, n == 0 ? 'Нового в файле нет' : 'Обновлено записей: $n');
    } on FormatException {
      toast(context, 'Это не файл приложения «Финансы»');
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
        appBar: AppBar(title: const Text('Связать телефоны')),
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
          EmptyHint('Готово: данные общие с «$name».'),
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Закрыть'),
          ),
        ]),
      );

  Widget _code() => FutureBuilder(
        future: _invite,
        builder: (context, snap) {
          final inv = snap.data;
          if (inv == null) return const SizedBox.shrink();
          if (inv.addrs.isEmpty) {
            return const EmptyHint('Телефон не подключён к Wi-Fi.\n'
                'Подключите оба к одной сети или раздайте её с одного из них.');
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
              const Text(
                'На втором телефоне: Настройки → Сканировать.\n\n'
                'Не закрывайте этот экран, пока не появится «Готово». '
                'Код открывает доступ к вашим данным: не публикуйте его.',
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
        appBar: AppBar(title: const Text('Наведите на QR-код')),
        body: MobileScanner(
          errorBuilder: (context, e) => EmptyHint(
              e.errorCode == MobileScannerErrorCode.permissionDenied
                  ? 'Нет доступа к камере.\nРазрешите его в настройках телефона.'
                  : 'Камера не запустилась. Закройте экран и попробуйте снова.'),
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
