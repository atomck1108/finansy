import 'package:material_ui/material_ui.dart';

import '../core/money.dart';
import '../core/store.dart';
import '../l10n.dart';

Future<DateTime?> pickDay(BuildContext context, DateTime initial) =>
    showDatePicker(
      context: context,
      initialDate: DateTime(initial.year, initial.month, initial.day),
      firstDate: DateTime(2000),
      lastDate: DateTime.now().add(const Duration(days: 366)),
    );

void toast(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

class CurPicker extends StatelessWidget {
  const CurPicker({super.key, required this.value, required this.onChanged});

  final Cur value;
  final ValueChanged<Cur> onChanged;

  @override
  Widget build(BuildContext context) => SegmentedButton<Cur>(
        showSelectedIcon: false,
        style: const ButtonStyle(visualDensity: VisualDensity.compact),
        segments: [
          for (final c in Cur.values)
            ButtonSegment(
              value: c,
              tooltip: S.of(context).curTitle(c),
              label: Text(c.sign,
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.w600)),
            ),
        ],
        selected: {value},
        onSelectionChanged: (s) => onChanged(s.first),
      );
}

/// Валюта, в которой показаны итоги.
class ViewCurRow extends StatelessWidget {
  const ViewCurRow({super.key, required this.store});

  final Store store;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Expanded(
            child: Text(S.of(context).showIn,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant)),
          ),
          CurPicker(value: store.viewCur, onChanged: store.setViewCur),
        ],
      );
}

class Panel extends StatelessWidget {
  const Panel({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(16),
        ),
        child: child,
      );
}

/// Строка «подпись — сумма».
class ValueRow extends StatelessWidget {
  const ValueRow(this.label, this.value, {super.key, this.strong = false, this.color});

  final String label;
  final String value;
  final bool strong;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final style = strong
        ? t.titleLarge?.copyWith(fontWeight: FontWeight.w700, color: color)
        : t.titleMedium?.copyWith(color: color);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Expanded(child: Text(label, style: t.bodyLarge)),
          const SizedBox(width: 12),
          Flexible(
            child: FittedBox(
                fit: BoxFit.scaleDown, child: Text(value, style: style)),
          ),
        ],
      ),
    );
  }
}

class EmptyHint extends StatelessWidget {
  const EmptyHint(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(32),
        child: Center(
          child: Text(text,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant)),
        ),
      );
}
