import 'package:material_ui/material_ui.dart';

import '../core/money.dart';
import '../core/stats.dart';
import '../core/store.dart';
import 'common.dart';

/// Итоги месяца и доли категорий.
class AnalysisPage extends StatefulWidget {
  const AnalysisPage({super.key, required this.store});

  final Store store;

  @override
  State<AnalysisPage> createState() => _AnalysisPageState();
}

class _AnalysisPageState extends State<AnalysisPage> {
  /// Сдвиг от текущего месяца: 0 — текущий, −1 — прошлый.
  int _shift = 0;
  bool _income = false;

  @override
  Widget build(BuildContext context) {
    final store = widget.store, view = store.viewCur;
    final now = DateTime.now();
    final m = DateTime(now.year, now.month + _shift);
    final s = MonthStats(store.ops, m.year, m.month, view);
    final shares = _income ? s.incomeShares : s.expenseShares;
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final savedShare = s.savedShare;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      children: [
        Row(children: [
          IconButton(
              tooltip: 'Предыдущий месяц',
              onPressed: () => setState(() => _shift--),
              icon: const Icon(Icons.chevron_left)),
          Expanded(
            child: Text(monthTitle(m.year, m.month),
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium),
          ),
          IconButton(
              tooltip: 'Следующий месяц',
              onPressed: _shift < 0 ? () => setState(() => _shift++) : null,
              icon: const Icon(Icons.chevron_right)),
        ]),
        ViewCurRow(store: store),
        const SizedBox(height: 12),
        Panel(
          child: Column(children: [
            ValueRow('Доходы', formatMajor(s.income, view)),
            ValueRow('Расходы', formatMajor(s.expense, view)),
            const Divider(),
            ValueRow(
              s.saved < 0 ? 'Потрачено сверх дохода' : 'Осталось',
              formatMajor(s.saved.abs(), view),
              strong: true,
              color: s.saved < 0 ? scheme.error : scheme.primary,
            ),
            if (savedShare != null && savedShare >= 0)
              ValueRow('Доля от дохода', formatPercent(savedShare)),
          ]),
        ),
        const SizedBox(height: 16),
        SegmentedButton<bool>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: false, label: Text('Расходы')),
            ButtonSegment(value: true, label: Text('Доходы')),
          ],
          selected: {_income},
          onSelectionChanged: (v) => setState(() => _income = v.first),
        ),
        const SizedBox(height: 8),
        if (shares.isEmpty)
          EmptyHint(_income
              ? 'В этом месяце доходов нет'
              : 'В этом месяце расходов нет'),
        for (final c in shares)
          _ShareBar(
            title: '${store.category(c.categoryId).emoji}  '
                '${store.category(c.categoryId).name}',
            amount: formatMajor(c.amount, view),
            share: c.share,
            // Самая крупная категория занимает всю ширину.
            width: c.amount / shares.first.amount,
          ),
      ],
    );
  }
}

class _ShareBar extends StatelessWidget {
  const _ShareBar(
      {required this.title,
      required this.amount,
      required this.share,
      required this.width});

  final String title;
  final String amount;
  final double share;
  final double width;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme, s = Theme.of(context).colorScheme;
    return Semantics(
      container: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(children: [
          Row(children: [
            Expanded(
                child: Text(title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.bodyLarge)),
            Text(amount, style: t.bodyMedium?.copyWith(color: s.onSurfaceVariant)),
            SizedBox(
              width: 52,
              child: Text(formatPercent(share),
                  textAlign: TextAlign.right,
                  style: t.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            ),
          ]),
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: width.clamp(0.01, 1),
              child: Container(
                height: 8,
                decoration: BoxDecoration(
                  color: s.primary,
                  borderRadius:
                      const BorderRadius.horizontal(right: Radius.circular(4)),
                ),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}
