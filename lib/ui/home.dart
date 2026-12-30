import 'package:material_ui/material_ui.dart';

import '../core/store.dart';
import '../sync/engine.dart';
import 'analysis_page.dart';
import 'entry_page.dart';
import 'forecast_page.dart';
import 'history_page.dart';
import 'settings_page.dart';

class Home extends StatefulWidget {
  const Home({super.key, required this.store, required this.engine});

  final Store store;
  final SyncEngine engine;

  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  int _tab = 0;
  bool _income = false;

  static const _titles = ['', 'История', 'Анализ', 'Прогноз'];

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    return Scaffold(
      appBar: AppBar(
        title: _tab == 0
            ? SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: false, label: Text('Расход')),
                  ButtonSegment(value: true, label: Text('Доход')),
                ],
                selected: {_income},
                onSelectionChanged: (s) => setState(() => _income = s.first),
              )
            : Text(_titles[_tab]),
        actions: [
          _SyncButton(engine: widget.engine, onTap: _openSettings),
          IconButton(
            tooltip: 'Настройки',
            icon: const Icon(Icons.settings_outlined),
            onPressed: _openSettings,
          ),
        ],
      ),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: store,
          builder: (context, _) => Column(children: [
            if (store.saveFailed)
              const ListTile(
                leading: Icon(Icons.error_outline),
                title: Text('Не удалось сохранить данные на телефон'),
                subtitle: Text('Проверьте свободное место и не закрывайте '
                    'приложение'),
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
        destinations: const [
          NavigationDestination(icon: Icon(Icons.add_circle_outline), label: 'Ввод'),
          NavigationDestination(icon: Icon(Icons.list_alt), label: 'История'),
          NavigationDestination(icon: Icon(Icons.bar_chart), label: 'Анализ'),
          NavigationDestination(icon: Icon(Icons.savings_outlined), label: 'Прогноз'),
        ],
      ),
    );
  }

  void _openSettings() => Navigator.of(context).push(MaterialPageRoute(
      builder: (_) =>
          SettingsPage(store: widget.store, engine: widget.engine)));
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
          final (icon, tip) = engine.syncing
              ? (Icons.sync, 'Синхронизация…')
              : engine.errors.isEmpty
                  ? (Icons.cloud_done_outlined, 'Синхронизировано')
                  : (Icons.sync_problem, 'Второй телефон не в сети');
          return IconButton(tooltip: tip, icon: Icon(icon), onPressed: onTap);
        },
      );
}
