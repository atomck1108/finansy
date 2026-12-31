import 'package:material_ui/material_ui.dart';

import '../bank/bank_inbox.dart';
import '../core/store.dart';
import '../l10n.dart';
import '../sync/engine.dart';
import 'analysis_page.dart';
import 'bank_page.dart';
import 'entry_page.dart';
import 'forecast_page.dart';
import 'history_page.dart';
import 'settings_page.dart';

class Home extends StatefulWidget {
  const Home(
      {super.key,
      required this.store,
      required this.engine,
      required this.inbox});

  final Store store;
  final SyncEngine engine;
  final BankInbox inbox;

  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  int _tab = 0;
  bool _income = false;

  @override
  Widget build(BuildContext context) {
    final store = widget.store, s = S.of(context);
    return Scaffold(
      appBar: AppBar(
        title: _tab == 0
            ? SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(value: false, label: Text(s.expense)),
                  ButtonSegment(value: true, label: Text(s.income)),
                ],
                selected: {_income},
                onSelectionChanged: (v) => setState(() => _income = v.first),
              )
            : Text(['', s.tabHistory, s.tabAnalysis, s.tabForecast][_tab]),
        actions: [
          _SyncButton(engine: widget.engine, onTap: _openSettings),
          IconButton(
            tooltip: s.settings,
            icon: const Icon(Icons.settings_outlined),
            onPressed: _openSettings,
          ),
        ],
      ),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: Listenable.merge([store, widget.inbox]),
          builder: (context, _) => Column(children: [
            if (store.saveFailed)
              ListTile(
                leading: const Icon(Icons.error_outline),
                title: Text(s.saveFailed),
                subtitle: Text(s.saveFailedHint),
              ),
            if (store.pending.isNotEmpty)
              _Banner(
                icon: Icons.notifications_active_outlined,
                text: s.pending(store.pending.length),
                onTap: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => PendingPage(store: store))),
              ),
            if (widget.inbox.hiddenUnseen)
              _Banner(
                icon: Icons.visibility_off_outlined,
                text: s.hiddenTitle,
                onTap: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => BankPage(inbox: widget.inbox))),
              ),
            Expanded(
              child: IndexedStack(
                index: _tab,
                children: [
                  EntryPage(store: store, income: _income),
                  HistoryPage(store: store),
                  AnalysisPage(store: store),
                  ForecastPage(store: store),
                ],
              ),
            ),
          ]),
        ),
      ),
      bottomNavigationBar: NavigationBar(
        height: 64,
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: [
          NavigationDestination(
              icon: const Icon(Icons.add_circle_outline), label: s.tabEntry),
          NavigationDestination(
              icon: const Icon(Icons.list_alt), label: s.tabHistory),
          NavigationDestination(
              icon: const Icon(Icons.bar_chart), label: s.tabAnalysis),
          NavigationDestination(
              icon: const Icon(Icons.savings_outlined), label: s.tabForecast),
        ],
      ),
    );
  }

  void _openSettings() => Navigator.of(context).push(MaterialPageRoute(
      builder: (_) =>
          SettingsPage(
              store: widget.store,
              engine: widget.engine,
              inbox: widget.inbox)));
}

/// Полоса над экраном: уведомления банков ждут человека.
class _Banner extends StatelessWidget {
  const _Banner({required this.icon, required this.text, required this.onTap});

  final IconData icon;
  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
      child: Material(
        color: scheme.tertiaryContainer,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: SizedBox(
            height: 44,
            child: Row(children: [
              const SizedBox(width: 12),
              Icon(icon,
                  size: 20, color: scheme.onTertiaryContainer),
              const SizedBox(width: 10),
              Expanded(
                child: Text(text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: scheme.onTertiaryContainer)),
              ),
              Icon(Icons.chevron_right, color: scheme.onTertiaryContainer),
              const SizedBox(width: 8),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Состояние связи с другим телефоном; скрыта, пока телефоны не связаны.
class _SyncButton extends StatelessWidget {
  const _SyncButton({required this.engine, required this.onTap});

  final SyncEngine engine;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([engine, engine.store]),
        builder: (context, _) {
          if (engine.store.peers.isEmpty) return const SizedBox.shrink();
          final s = S.of(context);
          final (icon, tip) = engine.syncing
              ? (Icons.sync, s.syncing)
              : engine.errors.isEmpty
                  ? (Icons.cloud_done_outlined, s.synced)
                  : (Icons.sync_problem, s.otherOffline);
          return IconButton(tooltip: tip, icon: Icon(icon), onPressed: onTap);
        },
      );
}
