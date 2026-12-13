import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models.dart';
import '../printing/printer_link.dart';
import '../store.dart';
import '../theme.dart';
import '../widgets/cash_history.dart';
import '../widgets/common.dart';
import '../widgets/vault_cash.dart';

class VaultScreen extends StatefulWidget {
  const VaultScreen({super.key});

  @override
  State<VaultScreen> createState() => _VaultScreenState();
}

class _VaultScreenState extends State<VaultScreen> {
  static const _shortList = 20;
  bool _allMoves = false;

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
    if (!mounted) return;
    final done = '${cashIn ? 'Cash in' : 'Cash out'} recorded: ${peso(amount)}';
    toast(context, done);
    await openVaultFor(context, done);
  }

  Future<void> _open() async {
    final store = Cafe.of(context);
    var text = 'Open signal sent to the cash vault';
    var bad = false;
    try {
      await store.openDrawer();
    } on PrinterException catch (e) {
      text = '${e.message} Open the vault with its key.';
      bad = true;
    }
    if (mounted) toast(context, text, bad: bad);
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
          for (final m in _allMoves ? store.cashMoves : store.cashMoves.take(_shortList)) CashMoveLine(m),
          if (store.cashMoves.length > _shortList)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => setState(() => _allMoves = !_allMoves),
                child: Text(_allMoves ? 'Show fewer' : 'Show all ${store.cashMoves.length}'),
              ),
            ),
        ],
      ),
    );

    return ScreenFrame(
      title: 'Cash vault',
      actions: [
        if (!store.dayStarted)
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: C.mango, foregroundColor: C.ink),
            onPressed: () => startDay(context),
            child: const Text('Start day'),
          ),
        if (store.isOwner) OutlinedButton(onPressed: () => showCashHistory(context), child: const Text('History')),
        OutlinedButton(onPressed: () => _move(cashIn: true), child: const Text('Cash in')),
        OutlinedButton(onPressed: () => _move(cashIn: false), child: const Text('Cash out')),
        FilledButton(
          onPressed: _open,
          child: const Text('Open vault'),
        ),
      ],
      child: LayoutBuilder(
        builder: (context, box) {
          final today = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [balance, const SizedBox(height: 12), moves],
          );
          return SingleChildScrollView(
            padding: const EdgeInsets.only(bottom: 16),
            child: box.maxWidth >= 760
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 6, child: today),
                      const SizedBox(width: 12),
                      const Expanded(flex: 5, child: CashCountPanel()),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [today, const SizedBox(height: 12), const CashCountPanel()],
                  ),
          );
        },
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

  /// What a cash out counts as. Null until chosen, so a deposit is not saved as
  /// an expense by accident; holds null when the cash only moved.
  (ExpenseCategory?,)? _countAs;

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
              DropdownButtonFormField<(ExpenseCategory?,)>(
                initialValue: _countAs,
                isExpanded: true,
                hint: const Text('Choose one'),
                items: [
                  for (final c in ExpenseCategory.values) DropdownMenuItem(value: (c,), child: Text(c.label)),
                  const DropdownMenuItem(value: (null,), child: Text('Not an expense (bank deposit)')),
                ],
                onChanged: (v) => setState(() => _countAs = v),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: amount > 0 && !tooMuch && reason.isNotEmpty && (widget.cashIn || _countAs != null)
              ? () => Navigator.pop(context, (reason, amount, _countAs?.$1))
              : null,
          child: Text('Record ${verb.toLowerCase()}'),
        ),
      ],
    );
  }
}
