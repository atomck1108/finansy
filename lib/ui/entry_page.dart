import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../core/model.dart';
import '../core/money.dart';
import '../core/store.dart';
import '../l10n.dart';
import 'common.dart';

/// Быстрый ввод: набрать сумму и нажать категорию — операция записана.
class EntryPage extends StatefulWidget {
  const EntryPage({super.key, required this.store, required this.income});

  final Store store;
  final bool income;

  @override
  State<EntryPage> createState() => _EntryPageState();
}

class _EntryPageState extends State<EntryPage> {
  String _raw = '';
  DateTime? _day;
  String _note = '';

  /// Только что записанная операция: её можно отменить, пока не начат новый ввод.
  Op? _last;
  bool _needAmount = false;

  Store get store => widget.store;
  Cur get cur => store.inputCur;

  void _key(String k) {
    HapticFeedback.selectionClick();
    setState(() {
      _last = null;
      _needAmount = false;
      if (k == '<') {
        if (_raw.isNotEmpty) _raw = _raw.substring(0, _raw.length - 1);
        return;
      }
      var next = _raw;
      if (k == ',') {
        if (next.contains(',')) return;
        next = next.isEmpty ? '0,' : '$next,';
      } else {
        next = next == '0' ? k : next + k;
        if (RegExp(r'^0+$').hasMatch(next)) next = '0';
      }
      final parts = next.split(',');
      if (parts[0].length > 12) return;
      if (parts.length > 1 && parts[1].length > cur.decimals) return;
      _raw = next;
    });
  }

  void _setCur(Cur c) {
    // В донгах нет копеек: дробную часть отбрасываем.
    if (c.decimals == 0) _raw = _raw.split(',').first;
    store.setInputCur(c);
  }

  void _save(Category c) {
    final amount = parseAmount(_raw, cur);
    if (amount == null) {
      setState(() {
        _last = null;
        _needAmount = true;
      });
      return;
    }
    final op = store.addOp(
      income: widget.income,
      amount: amount,
      cur: cur,
      categoryId: c.id,
      day: _day ?? DateTime.now(),
      note: _note,
    );
    HapticFeedback.mediumImpact();
    setState(() {
      _raw = '';
      _day = null;
      _note = '';
      _last = op;
    });
  }

  Future<void> _editNote() async {
    final text = await askText(context, S.of(context).note, _note);
    if (text != null) setState(() => _note = text.trim());
  }

  /// Строка под суммой: подтверждение записи, пересчёт или подсказка.
  /// Не всплывает поверх клавиш, чтобы траты можно было вводить подряд.
  Widget _status(ThemeData theme, int? amount) {
    final s = S.of(context);
    final scheme = theme.colorScheme;
    final last = _last;
    if (last != null) {
      final c = store.category(last.categoryId);
      return Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.check, size: 18, color: scheme.primary),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
                '${s.category(c)}: ${s.minor(last.amount, last.cur)}',
                maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
          TextButton(
            style: const ButtonStyle(visualDensity: VisualDensity.compact),
            onPressed: () {
              store.deleteOp(last.id);
              setState(() => _last = null);
            },
            child: Text(s.undo),
          ),
        ],
      );
    }
    final text = _needAmount
        ? s.amountFirst
        : amount == null
            ? s.amountThenCategory
            : [
                for (final c in Cur.values)
                  if (c != cur)
                    '≈ ${s.major(store.ratesInfo.rates.convert(amount, cur, c), c)}',
              ].join('   ');
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(text,
          style: theme.textTheme.bodyMedium?.copyWith(
              color: _needAmount ? scheme.error : scheme.onSurfaceVariant)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), s = S.of(context);
    final amount = parseAmount(_raw, cur);
    final cats = store.categories(income: widget.income);
    final muted = theme.colorScheme.onSurfaceVariant;

    return LayoutBuilder(builder: (context, box) {
      final keyH = min(56.0, max(42.0, box.maxHeight * 0.085));
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Column(
          children: [
            SizedBox(
              height: 60,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '${prettyInput(_raw, mark: s.mark)}\u00A0${cur.sign}',
                  key: const Key('amount'),
                  style: theme.textTheme.displayMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: _raw.isEmpty ? muted : null,
                  ),
                ),
              ),
            ),
            SizedBox(height: 32, child: Center(child: _status(theme, amount))),
            const SizedBox(height: 6),
            Row(
              children: [
                CurPicker(value: cur, onChanged: _setCur),
                const SizedBox(width: 8),
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(children: [
                      ActionChip(
                        avatar: const Icon(Icons.event, size: 18),
                        label: Text(s.day(_day ?? DateTime.now())),
                        onPressed: () async {
                          final d =
                              await pickDay(context, _day ?? DateTime.now());
                          if (d != null) setState(() => _day = d);
                        },
                      ),
                      const SizedBox(width: 6),
                      ActionChip(
                        avatar: const Icon(Icons.notes, size: 18),
                        label: Text(_note.isEmpty ? s.note : _note),
                        onPressed: _editNote,
                      ),
                    ]),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Expanded(
              child: GridView.builder(
                padding: const EdgeInsets.symmetric(vertical: 4),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 4,
                  mainAxisExtent: 68,
                  crossAxisSpacing: 8,
                  mainAxisSpacing: 8,
                ),
                itemCount: cats.length,
                itemBuilder: (_, i) => _CategoryTile(
                  category: cats[i],
                  active: amount != null,
                  onTap: () => _save(cats[i]),
                ),
              ),
            ),
            const SizedBox(height: 4),
            for (final row in [
              const ['1', '2', '3'],
              const ['4', '5', '6'],
              const ['7', '8', '9'],
              [cur.decimals == 0 ? '000' : ',', '0', '<'],
            ])
              Row(
                children: [
                  for (final k in row)
                    Expanded(
                      child: SizedBox(
                        height: keyH,
                        child: InkWell(
                          key: Key('key-$k'),
                          borderRadius: BorderRadius.circular(12),
                          onTap: () => _key(k),
                          onLongPress:
                              k == '<' ? () => setState(() => _raw = '') : null,
                          child: Center(
                            child: k == '<'
                                ? Icon(Icons.backspace_outlined,
                                    semanticLabel: s.erase)
                                : Text(k == ',' ? s.mark : k,
                                    style: theme.textTheme.headlineSmall),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            const SizedBox(height: 4),
          ],
        ),
      );
    });
  }
}

class _CategoryTile extends StatelessWidget {
  const _CategoryTile(
      {required this.category, required this.active, required this.onTap});

  final Category category;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    return Material(
      color: active ? s.secondaryContainer : s.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(category.emoji, style: const TextStyle(fontSize: 22)),
              const SizedBox(height: 2),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(S.of(context).category(category),
                    maxLines: 1,
                    style: TextStyle(
                        fontSize: 13,
                        color: active ? s.onSecondaryContainer : s.onSurface)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<String?> askText(BuildContext context, String title, String initial,
        {TextInputType? keyboard}) =>
    showDialog<String>(
      context: context,
      builder: (_) =>
          _TextDialog(title: title, initial: initial, keyboard: keyboard),
    );

class _TextDialog extends StatefulWidget {
  const _TextDialog({required this.title, required this.initial, this.keyboard});

  final String title;
  final String initial;
  final TextInputType? keyboard;

  @override
  State<_TextDialog> createState() => _TextDialogState();
}

class _TextDialogState extends State<_TextDialog> {
  late final _c = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title),
        content: TextField(
          controller: _c,
          autofocus: true,
          keyboardType: widget.keyboard,
          textCapitalization: TextCapitalization.sentences,
          onSubmitted: (v) => Navigator.pop(context, v),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(S.of(context).cancel)),
          FilledButton(
              onPressed: () => Navigator.pop(context, _c.text),
              child: Text(S.of(context).done)),
        ],
      );
}
