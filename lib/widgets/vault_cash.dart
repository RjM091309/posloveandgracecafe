import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models.dart';
import '../printing/printer_link.dart';
import '../store.dart';
import '../theme.dart';
import 'common.dart';

/// True when selling may go on. Before the day has started it asks to start it,
/// and stays false when that is cancelled.
Future<bool> ensureDayStarted(BuildContext context) async {
  final store = Cafe.of(context);
  if (!store.dayStarted) await startDay(context, beforeSelling: true);
  return store.dayStarted;
}

/// Adds cash to what was left in the vault, before the first sale of the day.
Future<void> startDay(BuildContext context, {bool beforeSelling = false}) async {
  final store = Cafe.of(context);
  final added = await showDialog<int>(context: context, builder: (_) => _StartDayDialog(store, beforeSelling));
  if (added == null || store.dayStarted) return;
  store.startDay(added);
  if (!context.mounted) return;
  final done = 'Day started. Opening cash: ${peso(store.openingCash)}';
  toast(context, done);
  // The drawer can take a moment to answer; selling does not wait for it.
  if (added > 0) unawaited(openVaultFor(context, done));
}

/// Opens the vault because cash has to go in or come out now. [done] was
/// already recorded, and stays so when the vault does not open.
Future<void> openVaultFor(BuildContext context, String done) async {
  final store = Cafe.of(context);
  if (store.device == null) return;
  try {
    await store.openDrawer();
  } on PrinterException catch (e) {
    if (context.mounted) toast(context, '$done. ${e.message} Open the vault with its key.', bad: true);
  }
}

class _StartDayDialog extends StatefulWidget {
  const _StartDayDialog(this.store, this.beforeSelling);
  final CafeStore store;
  final bool beforeSelling;

  @override
  State<_StartDayDialog> createState() => _StartDayDialogState();
}

class _StartDayDialogState extends State<_StartDayDialog> {
  final _amount = TextEditingController();

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final left = widget.store.openingCash;
    final added = ((double.tryParse(_amount.text) ?? 0) * 100).round();
    return AlertDialog(
      scrollable: true,
      insetPadding: const EdgeInsets.all(16),
      title: const Text('Start day'),
      content: SizedBox(
        width: 340,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.beforeSelling) ...[
              const Text('Start the day first, then you can take orders.', style: T.body),
              const SizedBox(height: 16),
            ],
            const Text('Cash to add', style: T.strong),
            const SizedBox(height: 8),
            TextField(
              controller: _amount,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d{0,7}\.?\d{0,2}'))],
              decoration: const InputDecoration(prefixText: '₱ ', hintText: '0'),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 8),
            const Text('Leave it empty if you are not adding any.', style: T.small),
            const Divider(height: 24),
            MoneyRow('Left from the last day', peso(left)),
            MoneyRow('Adding now', peso(added, sign: true)),
            MoneyRow('Opening cash', peso(left + added), style: T.heading),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(context, added), child: const Text('Start day')),
      ],
    );
  }
}

class CashMoveLine extends StatelessWidget {
  const CashMoveLine(this.move, {super.key});
  final CashMove move;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Row(
      children: [
        // Grows with a larger text setting instead of pushing the amount out.
        SizedBox(
          width: MediaQuery.textScalerOf(context).scale(76),
          child: Text(clock(move.time), style: T.small.copyWith(fontFeatures: tabular)),
        ),
        Expanded(child: Text(move.text, style: T.body)),
        const SizedBox(width: 8),
        // As wide as the amount, but never so wide that it runs off the edge.
        ConstrainedBox(
          constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .3),
          child: move.amount == 0
              ? const Text('No change', style: T.small, textAlign: TextAlign.end)
              : Text(
                  peso(move.amount, sign: true),
                  textAlign: TextAlign.end,
                  style: T.money.copyWith(color: move.amount < 0 ? C.red : C.pine),
                ),
        ),
      ],
    ),
  );
}

/// Checks the real cash against the records when the cafe closes.
class CashCountPanel extends StatefulWidget {
  const CashCountPanel({super.key});

  @override
  State<CashCountPanel> createState() => _CashCountPanelState();
}

class _CashCountPanelState extends State<CashCountPanel> {
  // Matches the MC405 tray: five bill slots and five coin slots, in centavos.
  static const _bills = [100000, 50000, 20000, 10000, 5000];
  static const _coins = [2000, 1000, 500, 100, 25];

  final _count = {
    for (final v in [..._bills, ..._coins]) v: 0,
  };

  static String _name(int v) => v < 100 ? '$v¢' : '₱${v ~/ 100}';

  Future<void> _save(int counted, int diff) async {
    if (diff != 0) {
      final sure = await confirm(
        context,
        title: diff < 0 ? 'Short by ${peso(-diff)}' : 'Over by ${peso(diff)}',
        text:
            'Count again if you are not sure. Saving changes the vault total to ${peso(counted)} '
            'and lists the difference in today\'s cash movements.',
        cancel: 'Count again',
        action: 'Save anyway',
      );
      if (!sure) return;
    }
    if (!mounted) return;
    Cafe.of(context).saveCount(counted);
    _reset();
    toast(context, 'Cash count saved: ${peso(counted)}');
  }

  /// For when everything was taken out. Asked first, since an empty form and an
  /// empty vault look the same.
  Future<void> _saveEmpty(int expected) async {
    final sure = await confirm(
      context,
      title: 'Is the vault empty?',
      text: expected == 0
          ? 'This saves a count of ₱0.00.'
          : 'This saves a count of ₱0.00, ${expected > 0 ? 'short' : 'over'} by ${peso(expected.abs())}. '
                'If you took cash out for the bank, record it with Cash out instead.',
      action: 'Yes, it is empty',
    );
    if (!sure || !mounted) return;
    Cafe.of(context).saveCount(0);
    toast(context, 'Cash count saved: ${peso(0)}');
  }

  void _reset() => setState(() => _count.updateAll((_, _) => 0));

  Future<void> _type(int v) async {
    final n = await showDialog<int>(context: context, builder: (_) => _PiecesDialog(_name(v), _count[v]!));
    if (n != null && mounted) setState(() => _count[v] = n);
  }

  Widget _row(int v) {
    final n = _count[v]!;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          SizedBox(width: 62, child: Text(_name(v), style: T.money)),
          AmountStepper(
            width: 44,
            label: '$n',
            what: _name(v),
            onEdit: () => _type(v),
            onMinus: n == 0 ? null : () => setState(() => _count[v] = n - 1),
            onPlus: () => setState(() => _count[v] = n + 1),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(peso(v * n), style: T.money.copyWith(color: n == 0 ? C.muted : C.ink)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _group(String title, List<int> values) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(title, style: T.small),
      const SizedBox(height: 4),
      for (final v in values) _row(v),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final expected = Cafe.of(context).cashExpected;
    final counted = _count.entries.fold(0, (s, e) => s + e.key * e.value);
    final diff = counted - expected;

    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text('Count the cash', style: T.heading),
                    Tag('End of day'),
                  ],
                ),
              ),
              TextButton(onPressed: counted == 0 ? null : _reset, child: const Text('Reset')),
            ],
          ),
          const Text(
            'Before you close, enter how many of each bill and coin are in the vault. Tap a number to type it.',
            style: T.small,
          ),
          const SizedBox(height: 10),
          _group('Bills', _bills),
          const SizedBox(height: 8),
          _group('Coins', _coins),
          const Divider(height: 24),
          MoneyRow('Counted', peso(counted), style: T.strong),
          MoneyRow('Should be in the vault', peso(expected)),
          if (counted > 0) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: diff == 0
                  ? const Tag('Balanced')
                  : diff < 0
                  ? Tag.bad('Short by ${peso(-diff)}')
                  : Tag.warn('Over by ${peso(diff)}'),
            ),
          ],
          const SizedBox(height: 12),
          FilledButton(onPressed: counted == 0 ? null : () => _save(counted, diff), child: const Text('Save count')),
          if (counted == 0) TextButton(onPressed: () => _saveEmpty(expected), child: const Text('The vault is empty')),
        ],
      ),
    );
  }
}

/// Types how many pieces there are, instead of tapping plus many times.
class _PiecesDialog extends StatefulWidget {
  const _PiecesDialog(this.name, this.count);
  final String name;
  final int count;

  @override
  State<_PiecesDialog> createState() => _PiecesDialogState();
}

class _PiecesDialogState extends State<_PiecesDialog> {
  late final _pieces = TextEditingController(text: '${widget.count}')
    ..selection = TextSelection(baseOffset: 0, extentOffset: '${widget.count}'.length);

  @override
  void dispose() {
    _pieces.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    void save() => Navigator.pop(context, int.tryParse(_pieces.text) ?? 0);
    return AlertDialog(
      scrollable: true,
      title: Text('How many ${widget.name}?'),
      content: SizedBox(
        width: 280,
        child: TextField(
          controller: _pieces,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
          decoration: const InputDecoration(suffixText: 'pcs'),
          onSubmitted: (_) => save(),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: save, child: const Text('OK')),
      ],
    );
  }
}
