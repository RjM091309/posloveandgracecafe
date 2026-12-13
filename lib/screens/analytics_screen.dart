import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models.dart';
import '../store.dart';
import '../theme.dart';
import '../widgets/common.dart';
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
              child: Row(
                children: [
                  SizedBox(width: 64, child: Text(shortDate(e.time), style: T.small)),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(e.label, style: T.body),
                        Text(
                          e.fromVault ? '${e.category.label}, paid from the vault' : e.category.label,
                          style: T.small,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(peso(e.amount), style: T.money),
                ],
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

class _ExpenseDialog extends StatefulWidget {
  const _ExpenseDialog();

  @override
  State<_ExpenseDialog> createState() => _ExpenseDialogState();
}

class _ExpenseDialogState extends State<_ExpenseDialog> {
  final _amount = TextEditingController();
  final _note = TextEditingController();
  ExpenseCategory _category = ExpenseCategory.ingredients;
  bool _fromVault = false;

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = Cafe.of(context);
    final amount = (int.tryParse(_amount.text) ?? 0) * 100;
    final tooMuch = _fromVault && amount > store.cashExpected;
    return AlertDialog(
      scrollable: true,
      title: const Text('Add expense'),
      content: SizedBox(
        width: 340,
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
                errorText: tooMuch ? 'Only ${peso(store.cashExpected)} is in the vault' : null,
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 14),
            const Text('Category', style: T.strong),
            const SizedBox(height: 8),
            DropdownButtonFormField<ExpenseCategory>(
              initialValue: _category,
              items: [for (final c in ExpenseCategory.values) DropdownMenuItem(value: c, child: Text(c.label))],
              onChanged: (v) => setState(() => _category = v ?? _category),
            ),
            const SizedBox(height: 14),
            const Text('What was it for? (optional)', style: T.strong),
            const SizedBox(height: 8),
            TextField(controller: _note),
            const SizedBox(height: 6),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Paid with cash from the vault', style: T.body),
              value: _fromVault,
              onChanged: (v) => setState(() => _fromVault = v),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: amount > 0 && !tooMuch
              ? () {
                  final note = _note.text.trim();
                  store.addExpense(_category, note.isEmpty ? _category.label : note, amount, fromVault: _fromVault);
                  Navigator.pop(context, true);
                }
              : null,
          child: const Text('Save expense'),
        ),
      ],
    );
  }
}
