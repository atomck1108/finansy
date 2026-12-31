import 'package:material_ui/material_ui.dart';

import '../core/model.dart';
import '../core/money.dart';
import '../core/store.dart';
import '../l10n.dart';
import 'common.dart';

class HistoryPage extends StatelessWidget {
  const HistoryPage({super.key, required this.store});

  final Store store;

  @override
  Widget build(BuildContext context) {
    final ops = store.ops, l = S.of(context);
    if (ops.isEmpty) {
      return EmptyHint(l.historyEmpty);
    }
    // Плоский список: заголовок дня, затем его операции.
    final rows = <Object>[];
    DateTime? day;
    for (final o in ops) {
      if (o.day != day) {
        day = o.day;
        rows.add(o.day);
      }
      rows.add(o);
    }
    final spent = <DateTime, double>{};
    for (final o in ops.where((o) => !o.income)) {
      spent.update(o.day, (v) => v + o.inCur(store.viewCur),
          ifAbsent: () => o.inCur(store.viewCur));
    }
    final theme = Theme.of(context);
    return ListView.builder(
      itemCount: rows.length,
      itemBuilder: (context, i) {
        final r = rows[i];
        if (r is DateTime) {
          final s = spent[r];
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Row(children: [
              Expanded(
                  child: Text(l.day(r), style: theme.textTheme.titleSmall)),
              if (s != null)
                Text(l.spent(l.major(s, store.viewCur)),
                    style: theme.textTheme.bodySmall),
            ]),
          );
        }
        final o = r as Op;
        final c = store.category(o.categoryId);
        final sub = [
          if (o.note.isNotEmpty) o.note,
          if (store.peers.isNotEmpty && o.author.isNotEmpty) o.author,
        ].join(' · ');
        return ListTile(
          leading: Text(c.emoji, style: const TextStyle(fontSize: 26)),
          title: Text(l.category(c)),
          subtitle: sub.isEmpty ? null : Text(sub),
          trailing: Text(
            '${o.income ? '+' : '−'}${l.minor(o.amount, o.cur)}',
            style: theme.textTheme.titleMedium?.copyWith(
                color: o.income ? theme.colorScheme.primary : null),
          ),
          onTap: () => showModalBottomSheet<void>(
            context: context,
            isScrollControlled: true,
            showDragHandle: true,
            builder: (_) => _EditSheet(store: store, op: o),
          ),
        );
      },
    );
  }
}

class _EditSheet extends StatefulWidget {
  const _EditSheet({required this.store, required this.op});

  final Store store;
  final Op op;

  @override
  State<_EditSheet> createState() => _EditSheetState();
}

class _EditSheetState extends State<_EditSheet> {
  late Cur _cur = widget.op.cur;
  late String _cat = widget.op.categoryId;
  late DateTime _day = widget.op.day;
  late final _note = TextEditingController(text: widget.op.note);
  late final _amount = TextEditingController(
      text: formatMinor(widget.op.amount, widget.op.cur)
          .replaceAll(widget.op.cur.sign, '')
          .trim());

  @override
  void dispose() {
    _note.dispose();
    _amount.dispose();
    super.dispose();
  }

  void _save() {
    final amount = parseAmount(_amount.text, _cur);
    if (amount == null) return;
    final o = widget.op;
    widget.store.updateOp(Op(
      id: o.id,
      income: o.income,
      amount: amount,
      cur: _cur,
      categoryId: _cat,
      day: dayOnly(_day),
      rates: o.rates,
      note: _note.text.trim(),
      author: o.author,
      created: o.created,
    ));
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final cats = widget.store.categories(income: widget.op.income);
    if (!cats.any((c) => c.id == _cat)) cats.add(widget.store.category(_cat));
    final ok = parseAmount(_amount.text, _cur) != null;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
          16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.op.income ? s.income : s.expense,
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: TextField(
                  controller: _amount,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: s.amount,
                    errorText: ok ? null : s.checkAmount,
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(width: 12),
              CurPicker(value: _cur, onChanged: (c) => setState(() => _cur = c)),
            ]),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 4, children: [
              for (final c in cats)
                ChoiceChip(
                  showCheckmark: false,
                  label: Text('${c.emoji} ${s.category(c)}'),
                  selected: c.id == _cat,
                  onSelected: (_) => setState(() => _cat = c.id),
                ),
            ]),
            const SizedBox(height: 8),
            TextField(
              controller: _note,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(labelText: s.note),
            ),
            const SizedBox(height: 12),
            ActionChip(
              avatar: const Icon(Icons.event, size: 18),
              label: Text(s.day(_day)),
              onPressed: () async {
                final d = await pickDay(context, _day);
                if (d != null) setState(() => _day = d);
              },
            ),
            const SizedBox(height: 12),
            Row(children: [
              TextButton.icon(
                icon: const Icon(Icons.delete_outline),
                label: Text(s.delete),
                onPressed: () {
                  widget.store.deleteOp(widget.op.id);
                  Navigator.pop(context);
                },
              ),
              const Spacer(),
              FilledButton(
                  onPressed: ok ? _save : null, child: Text(s.save)),
            ]),
          ],
        ),
      ),
    );
  }
}
