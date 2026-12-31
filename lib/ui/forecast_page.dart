import 'package:material_ui/material_ui.dart';

import '../core/money.dart';
import '../core/stats.dart';
import '../core/store.dart';
import '../l10n.dart';
import 'common.dart';

/// Сколько получится откладывать: сейчас и при другом доходе.
class ForecastPage extends StatefulWidget {
  const ForecastPage({super.key, required this.store});

  final Store store;

  @override
  State<ForecastPage> createState() => _ForecastPageState();
}

class _ForecastPageState extends State<ForecastPage> {
  final _income = TextEditingController();
  final _expense = TextEditingController();
  Cur? _cur;

  @override
  void dispose() {
    _income.dispose();
    _expense.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store, view = store.viewCur;
    final avg = Averages(store.ops, DateTime.now(), view);
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final cur = _cur ?? view, s = S.of(context);
    double? typed(TextEditingController c) {
      final v = parseAmount(c.text, cur);
      return v == null ? null : store.ratesInfo.rates.convert(v, cur, view);
    }

    final income = typed(_income);
    final avgHere = store.ratesInfo.rates
        .convert((avg.expense * view.scale).round(), view, cur);
    // Пустое поле расхода — средний текущий расход.
    final expense =
        _expense.text.trim().isEmpty ? avg.expense : typed(_expense);
    final muted =
        theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      children: [
        ViewCurRow(store: store),
        const SizedBox(height: 12),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(s.atCurrent,
                  style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              if (avg.empty)
                Text(s.forecastEmpty)
              else ...[
                ValueRow(s.incomePerMonth, s.major(avg.income, view)),
                ValueRow(s.expensePerMonth, s.major(avg.expense, view)),
                const Divider(),
                _Savings(income: avg.income, expense: avg.expense, view: view),
                const SizedBox(height: 8),
                Text(
                  avg.rough ? s.rough(avg.days) : s.average(avg.days),
                  style: muted,
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(s.ifOtherIncome, style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(
                  child: _MoneyField(
                    key: const Key('whatif-income'),
                    controller: _income,
                    label: s.incomePerMonth,
                    invalid: _income.text.isNotEmpty && income == null,
                    onChanged: () => setState(() {}),
                  ),
                ),
                const SizedBox(width: 12),
                CurPicker(value: cur, onChanged: (c) => setState(() => _cur = c)),
              ]),
              const SizedBox(height: 8),
              _MoneyField(
                key: const Key('whatif-expense'),
                controller: _expense,
                label: s.expensePerMonth,
                hint: s.averageHint(s.major(avgHere, cur)),
                invalid: expense == null,
                onChanged: () => setState(() {}),
              ),
              const SizedBox(height: 12),
              if (income == null)
                Text(s.enterIncome, style: muted)
              else if (expense != null)
                _Savings(income: income, expense: expense, view: view),
            ],
          ),
        ),
      ],
    );
  }
}

class _MoneyField extends StatelessWidget {
  const _MoneyField(
      {super.key,
      required this.controller,
      required this.label,
      required this.invalid,
      required this.onChanged,
      this.hint});

  final TextEditingController controller;
  final String label;
  final String? hint;
  final bool invalid;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) => TextField(
        controller: controller,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          floatingLabelBehavior:
              hint == null ? null : FloatingLabelBehavior.always,
          errorText: invalid ? S.of(context).checkAmount : null,
        ),
        onChanged: (_) => onChanged(),
      );
}

class _Savings extends StatelessWidget {
  const _Savings(
      {required this.income, required this.expense, required this.view});

  final double income;
  final double expense;
  final Cur view;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final perMonth = income - expense, s = S.of(context);
    if (perMonth < 0) {
      return ValueRow(s.shortPerMonth, s.major(-perMonth, view),
          strong: true, color: scheme.error);
    }
    final share = income > 0 ? ' (${formatPercent(perMonth / income)})' : '';
    return Column(children: [
      ValueRow('${s.savePerMonth}$share', s.major(perMonth, view),
          strong: true, color: scheme.primary),
      for (final (n, label) in [
        (3, s.in3Months),
        (6, s.in6Months),
        (12, s.inYear),
      ])
        ValueRow(label, s.major(forecast(income, expense, n), view)),
    ]);
  }
}
