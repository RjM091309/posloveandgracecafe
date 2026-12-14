import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models.dart';
import '../store.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/item_dialogs.dart' show confirmRemove;
import '../widgets/sales_chart.dart';

class AnalyticsScreen extends StatefulWidget {
  const AnalyticsScreen({super.key});

  @override
  State<AnalyticsScreen> createState() => _AnalyticsScreenState();
}

class _AnalyticsScreenState extends State<AnalyticsScreen> {
  static const _shortList = 6;
  Period _period = Period.weeks;
  bool _table = false;
  bool _allExpenses = false;

  Future<void> _addExpense() async {
    final store = Cafe.of(context);
    final saved = await showDialog<bool>(context: context, builder: (_) => const _ExpenseDialog());
    if (saved == true && mounted) {
      toast(context, 'Expense recorded: ${peso(store.expenses.first.amount)}');
    }
  }

  Future<void> _editExpense(Expense e) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _ExpenseDialog(expense: e),
    );
    if (saved != null && mounted) toast(context, saved ? 'Expense updated' : 'Expense removed: ${peso(e.amount)}');
  }

  @override
  Widget build(BuildContext context) {
    final store = Cafe.of(context);
    final buckets = store.buckets(_period);
    final start = buckets.first.start, end = buckets.last.end;
    final sales = buckets.fold(0, (s, b) => s + b.sales);
    final expenses = buckets.fold(0, (s, b) => s + b.expenses);
    final profit = sales - expenses;

    final chart = Panel(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text('Sales and expenses ${_period.per}', style: T.heading)),
              TextButton(
                onPressed: () => setState(() => _table = !_table),
                child: Text(_table ? 'Show chart' : 'Show table'),
              ),
            ],
          ),
          if (_table)
            _BucketTable(buckets)
          else ...[
            const Wrap(
              spacing: 16,
              children: [LegendKey('Sales', ChartColors.sales), LegendKey('Expenses', ChartColors.expenses)],
            ),
            const SizedBox(height: 20),
            SalesExpenseChart(buckets),
          ],
        ],
      ),
    );

    final byCategory = store.expensesByCategory(start, end);
    final breakdown = Panel(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Where the money went', style: T.heading),
          const SizedBox(height: 8),
          if (byCategory.isEmpty)
            const Text('No expenses in this period.', style: T.small)
          else
            RankedBars([for (final (c, v) in byCategory) (c.label, v)], color: ChartColors.expenses),
        ],
      ),
    );
    final top = [
      for (final (m, v) in store.topSellers(start, end).take(5))
        if (v > 0) (m.name, v),
    ];
    final sellers = Panel(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Top sellers', style: T.heading),
          const SizedBox(height: 8),
          if (top.isEmpty)
            const Text('No sales in this period.', style: T.small)
          else
            RankedBars(top, color: ChartColors.sales),
        ],
      ),
    );

    final list = store.expenses.where((e) => e.isWithin(start, end)).toList();
    final shown = _allExpenses ? list : list.take(_shortList);
    final log = Panel(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Expenses', style: T.heading),
          const SizedBox(height: 4),
          if (list.isEmpty) const Text('No expenses in this period.', style: T.small),
          for (final e in shown)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: LayoutBuilder(
                builder: (context, box) {
                  // A large amount left no room for the name on a phone.
                  final narrow = box.maxWidth < 360;
                  final amount = Text(peso(e.amount), style: T.money);
                  return Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(e.label, style: T.body),
                            Text(
                              [
                                shortDate(e.time),
                                e.category.label,
                                if (e.fromVault) 'paid from the vault',
                                if (e.by.isNotEmpty) 'by ${e.by}',
                              ].join(', '),
                              style: T.small,
                            ),
                            if (narrow) amount,
                          ],
                        ),
                      ),
                      if (!narrow) ...[const SizedBox(width: 12), amount],
                      IconButton(
                        tooltip: 'Edit ${e.label}',
                        onPressed: () => _editExpense(e),
                        icon: const Icon(Icons.edit_outlined, size: 20),
                      ),
                    ],
                  );
                },
              ),
            ),
          if (list.length > _shortList)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => setState(() => _allExpenses = !_allExpenses),
                child: Text(_allExpenses ? 'Show fewer' : 'Show all ${list.length}'),
              ),
            ),
        ],
      ),
    );

    return ScreenFrame(
      title: 'Analytics',
      actions: [
        SegmentedButton<Period>(
          showSelectedIcon: false,
          style: SegmentedButton.styleFrom(backgroundColor: C.surface),
          segments: [for (final p in Period.values) ButtonSegment(value: p, label: Text(p.label))],
          selected: {_period},
          onSelectionChanged: (s) => setState(() => _period = s.first),
        ),
        FilledButton(onPressed: _addExpense, child: const Text('Add expense')),
      ],
      child: LayoutBuilder(
        builder: (context, box) {
          final wide = box.maxWidth >= 720;
          const gap = SizedBox(width: 12, height: 12);
          final tiles = [
            _Figure('Sales', peso(sales), '${shortDate(start)} to today'),
            _Figure(
              'Expenses',
              peso(expenses),
              sales == 0 ? 'No sales yet' : '${(expenses * 100 / sales).round()}% of sales',
            ),
            _Figure(
              profit < 0 ? 'Loss' : 'Profit',
              peso(profit.abs()),
              'Sales minus expenses',
              color: profit < 0 ? C.red : C.pine,
            ),
          ];
          return SingleChildScrollView(
            padding: const EdgeInsets.only(bottom: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Panel(
                  padding: const EdgeInsets.all(20),
                  child: wide
                      ? Row(children: [for (final t in tiles) Expanded(child: t)])
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            tiles[2],
                            const SizedBox(height: 16),
                            Row(
                              children: [
                                Expanded(child: tiles[0]),
                                const SizedBox(width: 12),
                                Expanded(child: tiles[1]),
                              ],
                            ),
                          ],
                        ),
                ),
                gap,
                chart,
                gap,
                if (wide)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: breakdown),
                      gap,
                      Expanded(child: sellers),
                    ],
                  )
                else ...[
                  breakdown,
                  gap,
                  sellers,
                ],
                gap,
                log,
                const SizedBox(height: 12),
                Text(
                  '${store.api == null ? 'Days before today are sample data. ' : ''}Expenses count on the day they are paid.',
                  style: T.small,
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure(this.label, this.value, this.note, {this.color = C.ink});
  final String label;
  final String value;
  final String note;
  final Color color;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: T.strong),
      FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          value,
          style: T.bigMoney.copyWith(fontSize: 30, color: color, fontFeatures: const []),
        ),
      ),
      Text(note, style: T.small),
    ],
  );
}

class _BucketTable extends StatelessWidget {
  const _BucketTable(this.buckets);
  final List<Bucket> buckets;

  @override
  Widget build(BuildContext context) {
    TableRow row(List<String> cells, TextStyle style) => TableRow(
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: C.line)),
      ),
      children: [
        for (final (i, c) in cells.indexed)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 3),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: i == 0 ? Alignment.centerLeft : Alignment.centerRight,
              child: Text(c, style: style.copyWith(fontFeatures: tabular)),
            ),
          ),
      ],
    );
    return Table(
      children: [
        row(['Date', 'Sales', 'Expenses', 'Profit'], T.small),
        for (final b in buckets) row([b.fullLabel, peso(b.sales), peso(b.expenses), peso(b.profit)], T.body),
      ],
    );
  }
}

/// Records an expense, or corrects [expense]. Answers true when saved and false
/// when removed.
class _ExpenseDialog extends StatefulWidget {
  const _ExpenseDialog({this.expense});
  final Expense? expense;

  @override
  State<_ExpenseDialog> createState() => _ExpenseDialogState();
}

class _ExpenseDialogState extends State<_ExpenseDialog> {
  late final _old = widget.expense;
  late final _amount = TextEditingController(text: _old == null ? '' : exact(_old.amount / 100));
  late final _note = TextEditingController(text: _old?.label);
  late ExpenseCategory _category = _old?.category ?? ExpenseCategory.ingredients;
  late bool _fromVault = _old?.fromVault ?? false;

  Future<void> _remove(CafeStore store) async {
    final sure = await confirmRemove(
      context,
      'this expense',
      '${_old!.label}, ${peso(_old.amount)}. '
          '${store.changesVault(_old) ? 'The cash goes back in the vault total.' : 'The vault total stays the same.'} '
          'Stock also stays as it is.',
    );
    if (!sure || !mounted) return;
    store.removeExpense(_old);
    Navigator.pop(context, false);
  }

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = Cafe.of(context);
    final amount = ((double.tryParse(_amount.text) ?? 0) * 100).round();
    final inVault = _old == null || store.changesVault(_old);
    // The old amount is already out of the vault.
    final available = store.cashExpected + (_old?.amount ?? 0);
    final tooMuch = _fromVault && inVault && amount > available;
    return AlertDialog(
      scrollable: true,
      title: Text(_old == null ? 'Add expense' : 'Edit expense'),
      content: SizedBox(
        width: 340,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Amount', style: T.strong),
            const SizedBox(height: 8),
            TextField(
              controller: _amount,
              autofocus: _old == null,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d{0,7}\.?\d{0,2}'))],
              decoration: InputDecoration(
                prefixText: '₱ ',
                errorText: tooMuch ? 'Only ${peso(available)} is in the vault' : null,
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 14),
            const Text('Category', style: T.strong),
            const SizedBox(height: 8),
            DropdownButtonFormField<ExpenseCategory>(
              isExpanded: true,
              initialValue: _category,
              items: [for (final c in ExpenseCategory.values) DropdownMenuItem(value: c, child: Text(c.label))],
              onChanged: (v) => setState(() => _category = v ?? _category),
            ),
            const SizedBox(height: 14),
            const Text('What was it for? (optional)', style: T.strong),
            const SizedBox(height: 8),
            TextField(controller: _note),
            const SizedBox(height: 6),
            if (_old == null)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Paid with cash from the vault', style: T.body),
                value: _fromVault,
                onChanged: (v) => setState(() => _fromVault = v),
              )
            else ...[
              if (_fromVault)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    inVault
                        ? 'Paid with cash from the vault, so the vault total changes too.'
                        : 'Paid with cash from the vault on an earlier day or before the last count. '
                              'The vault total stays the same.',
                    style: T.small,
                  ),
                ),
              if (_old.category == ExpenseCategory.ingredients)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    'The stock and the cost per unit stay as they are. Correct those in Stock.',
                    style: T.small,
                  ),
                ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  style: TextButton.styleFrom(foregroundColor: C.red),
                  onPressed: () => _remove(store),
                  icon: const Icon(Icons.delete_outline, size: 20),
                  label: const Text('Remove expense'),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: amount > 0 && !tooMuch
              ? () {
                  final note = _note.text.trim();
                  final label = note.isEmpty ? _category.label : note;
                  _old == null
                      ? store.addExpense(_category, label, amount, fromVault: _fromVault)
                      : store.editExpense(_old, category: _category, label: label, amount: amount);
                  Navigator.pop(context, true);
                }
              : null,
          child: Text(_old == null ? 'Save expense' : 'Save'),
        ),
      ],
    );
  }
}
