import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models.dart';
import '../printing/printer_link.dart';
import '../store.dart';
import '../theme.dart';
import '../widgets/common.dart';

class VaultScreen extends StatefulWidget {
  const VaultScreen({super.key});

  @override
  State<VaultScreen> createState() => _VaultScreenState();
}

class _VaultScreenState extends State<VaultScreen> {
  // Matches the MC405 tray: five bill slots and five coin slots, in centavos.
  static const _bills = [100000, 50000, 20000, 10000, 5000];
  static const _coins = [2000, 1000, 500, 100, 25];
  final _count = {
    for (final v in [..._bills, ..._coins]) v: 0,
  };

  static String _name(int v) => v < 100 ? '$v¢' : '₱${v ~/ 100}';

  Future<void> _move({required bool cashIn}) async {
    final store = Cafe.of(context);
    final move = await showDialog<(String, int, ExpenseCategory?)>(
      context: context,
      builder: (_) => _CashDialog(cashIn: cashIn, available: store.cashExpected),
    );
    if (move == null) return;
    final (reason, amount, category) = move;
    if (category != null) {
      store.addExpense(category, reason, amount, fromVault: true);
    } else {
      store.moveCash(reason, cashIn ? amount : -amount);
    }
  }

  Future<void> _open() async {
    final store = Cafe.of(context);
    var text = 'Open signal sent to the cash vault';
    try {
      await store.openDrawer();
    } on PrinterException catch (e) {
      text = '${e.message} Open the vault with its key.';
    }
    if (mounted) toast(context, text);
  }

  @override
  Widget build(BuildContext context) {
    final store = Cafe.of(context);
    final expected = store.cashExpected;
    final otherMoves = expected - store.cashSales - store.openingCash;

    final balance = RaisedCard(
      color: C.pine,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Cash that should be in the vault', style: T.body.copyWith(color: const Color(0xFFCFE3D8))),
            Text(peso(expected), style: T.bigMoney.copyWith(color: Colors.white, fontSize: 40)),
            const SizedBox(height: 12),
            for (final (label, value) in [
              ('Opening cash', peso(store.openingCash)),
              ('Cash sales', peso(store.cashSales, sign: true)),
              ('Other cash in and out', peso(otherMoves, sign: true)),
            ])
              MoneyRow(label, value, style: T.body.copyWith(color: Colors.white)),
          ],
        ),
      ),
    );

    final moves = Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Today\'s cash movements', style: T.heading),
          const SizedBox(height: 8),
          for (final m in store.cashMoves)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  SizedBox(
                    width: 76,
                    child: Text(clock(m.time), style: T.small.copyWith(fontFeatures: tabular)),
                  ),
                  Expanded(child: Text(m.label, style: T.body)),
                  Text(peso(m.amount, sign: true), style: T.money.copyWith(color: m.amount < 0 ? C.red : C.pine)),
                ],
              ),
            ),
        ],
      ),
    );

    return ScreenFrame(
      title: 'Cash vault',
      actions: [
        OutlinedButton(onPressed: () => _move(cashIn: true), child: const Text('Cash in')),
        OutlinedButton(onPressed: () => _move(cashIn: false), child: const Text('Cash out')),
        FilledButton(
          onPressed: _open,
          child: const Text('Open vault'),
        ),
      ],
      child: LayoutBuilder(
        builder: (context, box) {
          final left = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [balance, const SizedBox(height: 12), moves],
          );
          final count = _countPanel(expected);
          return SingleChildScrollView(
            padding: const EdgeInsets.only(bottom: 16),
            child: box.maxWidth >= 760
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 6, child: left),
                      const SizedBox(width: 12),
                      Expanded(flex: 5, child: count),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [left, const SizedBox(height: 12), count],
                  ),
          );
        },
      ),
    );
  }

  Widget _countRow(int v) {
    final n = _count[v]!;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          SizedBox(width: 62, child: Text(_name(v), style: T.money)),
          AmountStepper(
            label: '$n',
            what: _name(v),
            onMinus: n == 0 ? null : () => setState(() => _count[v] = n - 1),
            onPlus: () => setState(() => _count[v] = n + 1),
          ),
          Expanded(
            child: Text(
              peso(v * n),
              textAlign: TextAlign.right,
              style: T.money.copyWith(color: n == 0 ? C.muted : C.ink),
            ),
          ),
        ],
      ),
    );
  }

  Widget _countPanel(int expected) {
    final counted = _count.entries.fold(0, (s, e) => s + e.key * e.value);
    final diff = counted - expected;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(child: Text('Count the cash', style: T.heading)),
              TextButton(
                onPressed: counted == 0 ? null : () => setState(() => _count.updateAll((_, _) => 0)),
                child: const Text('Reset'),
              ),
            ],
          ),
          for (final (title, values) in [('Bills', _bills), ('Coins', _coins)]) ...[
            Padding(
              padding: const EdgeInsets.only(top: 6, bottom: 2),
              child: Text(title, style: T.small),
            ),
            for (final v in values) _countRow(v),
          ],
          const Divider(height: 24),
          MoneyRow('Counted', peso(counted), style: T.strong),
          MoneyRow('Expected', peso(expected)),
          const SizedBox(height: 10),
          if (counted == 0)
            const Text('Enter how many of each bill and coin you have.', style: T.small)
          else
            Align(
              alignment: Alignment.centerLeft,
              child: diff == 0
                  ? const Tag('Balanced')
                  : diff < 0
                  ? Tag.bad('Short by ${peso(-diff)}')
                  : Tag.warn('Over by ${peso(diff)}'),
            ),
        ],
      ),
    );
  }
}

class _CashDialog extends StatefulWidget {
  const _CashDialog({required this.cashIn, required this.available});
  final bool cashIn;
  final int available;

  @override
  State<_CashDialog> createState() => _CashDialogState();
}

class _CashDialogState extends State<_CashDialog> {
  final _amount = TextEditingController();
  final _reason = TextEditingController();

  /// Null when the cash only moved, such as a bank deposit.
  late ExpenseCategory? _category = widget.cashIn ? null : ExpenseCategory.ingredients;

  @override
  void dispose() {
    _amount.dispose();
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final amount = (int.tryParse(_amount.text) ?? 0) * 100;
    final tooMuch = !widget.cashIn && amount > widget.available;
    final reason = _reason.text.trim();
    final verb = widget.cashIn ? 'Cash in' : 'Cash out';
    return AlertDialog(
      scrollable: true,
      title: Text(verb),
      content: SizedBox(
        width: 320,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Amount', style: T.strong),
            const SizedBox(height: 8),
            TextField(
              controller: _amount,
              autofocus: true,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(7)],
              decoration: InputDecoration(
                prefixText: '₱ ',
                errorText: tooMuch ? 'Only ${peso(widget.available)} is in the vault' : null,
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 14),
            const Text('Reason', style: T.strong),
            const SizedBox(height: 8),
            TextField(
              controller: _reason,
              decoration: InputDecoration(hintText: widget.cashIn ? 'Added change' : 'Bought milk'),
              onChanged: (_) => setState(() {}),
            ),
            if (!widget.cashIn) ...[
              const SizedBox(height: 14),
              const Text('Count as', style: T.strong),
              const SizedBox(height: 8),
              DropdownButtonFormField<ExpenseCategory?>(
                initialValue: _category,
                isExpanded: true,
                items: [
                  for (final c in ExpenseCategory.values) DropdownMenuItem(value: c, child: Text(c.label)),
                  const DropdownMenuItem(value: null, child: Text('Not an expense (bank deposit)')),
                ],
                onChanged: (v) => setState(() => _category = v),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: amount > 0 && !tooMuch && reason.isNotEmpty
              ? () => Navigator.pop(context, (reason, amount, _category))
              : null,
          child: Text('Record ${verb.toLowerCase()}'),
        ),
      ],
    );
  }
}
