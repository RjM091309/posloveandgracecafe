import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models.dart';
import '../store.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/item_dialogs.dart';

class IngredientsScreen extends StatefulWidget {
  const IngredientsScreen({super.key});

  @override
  State<IngredientsScreen> createState() => _IngredientsScreenState();
}

class _IngredientsScreenState extends State<IngredientsScreen> {
  bool _lowOnly = false;

  Future<void> _restock(Ingredient i) async {
    final store = Cafe.of(context);
    final bought = await showDialog<_Purchase>(context: context, builder: (_) => _RestockDialog(i));
    if (bought == null || !mounted) return;
    store.restock(i, bought.amount, paid: bought.paid, fromVault: bought.fromVault);
    toast(context, 'Added ${qty(bought.amount)} ${i.unit} of ${i.name.toLowerCase()} for ${peso(bought.paid)}');
  }

  Future<void> _add() async {
    final added = await showDialog<Ingredient>(context: context, builder: (_) => const IngredientDialog());
    if (added != null && mounted) toast(context, '${added.name} added. You can now use it in Menus.');
  }

  Future<void> _edit(Ingredient i) async {
    final saved = await showDialog<Ingredient>(
      context: context,
      builder: (_) => IngredientDialog(ingredient: i),
    );
    if (saved != null && mounted) toast(context, '${saved.name} updated');
  }

  @override
  Widget build(BuildContext context) {
    final store = Cafe.of(context);
    final low = store.ingredients.where((i) => i.isLow).toList();
    final noStock = store.withoutStock.length;
    final noCost = store.withoutCost.length;
    final item = store.restockingFor;
    final short = item == null ? const <Ingredient, double>{} : store.shortFor(item);
    final listed = _lowOnly && item == null ? low : [...low, ...store.ingredients.where((i) => !i.isLow)];
    // What someone came here to fix goes first.
    final shown = [...short.keys, ...listed.where((i) => !short.containsKey(i))];

    return ScreenFrame(
      title: 'Ingredients',
      actions: [
        SegmentedButton<bool>(
          showSelectedIcon: false,
          style: SegmentedButton.styleFrom(backgroundColor: C.surface),
          segments: [
            ButtonSegment(value: false, label: Text('All (${store.ingredients.length})')),
            ButtonSegment(value: true, label: Text('Low stock (${low.length})')),
          ],
          selected: {_lowOnly},
          onSelectionChanged: (s) => setState(() => _lowOnly = s.first),
        ),
        FilledButton(onPressed: _add, child: const Text('New ingredient')),
      ],
      child: shown.isEmpty
          ? const Center(child: Text('Everything is above its restock level.', style: T.small))
          : ListView(
              key: ValueKey(item),
              padding: const EdgeInsets.only(bottom: 16),
              children: [
                if (item != null && short.isNotEmpty)
                  Warning(
                    'To sell ${item.name}, add ${short.length == 1 ? 'this' : 'these ${short.length}'}',
                    [for (final e in short.entries) '${e.key.name} (${qty(e.value)} ${e.key.unit} more)'].join(', '),
                  ),
                if (item != null && short.isEmpty)
                  Warning.solved(
                    '${item.name} can be sold now',
                    'Everything it needs is in stock.',
                    action: 'Back to Sell',
                    onAction: () {
                      store.restockFor(null);
                      OpenTab.sell(context);
                    },
                  ),
                if (item == null && noStock > 0)
                  Warning(
                    '$noStock ${noStock == 1 ? 'ingredient has' : 'ingredients have'} no stock',
                    'Menus that use them cannot be sold. Tap the pencil to enter what you already have, or Restock for a new purchase.',
                  ),
                if (item == null && noCost > 0)
                  Warning(
                    '$noCost ${noCost == 1 ? 'ingredient has' : 'ingredients have'} no cost',
                    'The profit shown for their menus is too high until the cost is entered.',
                  ),
                Panel(
                  padding: EdgeInsets.zero,
                  child: LayoutBuilder(
                    builder: (context, box) => Column(
                      children: [
                        for (final (n, i) in shown.indexed) ...[
                          if (n > 0) const Divider(),
                          _StockRow(
                            i,
                            short: short[i],
                            wide: box.maxWidth >= 620,
                            onRestock: () => _restock(i),
                            onEdit: () => _edit(i),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}

class _StockRow extends StatelessWidget {
  const _StockRow(this.i, {this.short, required this.wide, required this.onRestock, required this.onEdit});
  final Ingredient i;

  /// How much more is needed right now; marks the row.
  final double? short;
  final bool wide;
  final VoidCallback onRestock;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final usedIn = Cafe.of(context).menu.where((m) => m.recipe.any((r) => r.ingredientId == i.id)).length;
    final name = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(i.name, style: T.strong),
            if (i.stock <= 0) const Tag.bad('No stock') else if (i.isLow) const Tag.warn('Low'),
            if (i.unitCost <= 0) const Tag.bad('No cost'),
          ],
        ),
        if (short != null)
          Text(
            'Needs ${qty(short!)} ${i.unit} more',
            style: T.small.copyWith(color: C.red, fontWeight: FontWeight.w600),
          )
        else if (usedIn > 0)
          Text('Used in $usedIn menu ${usedIn == 1 ? 'item' : 'items'}', style: T.small),
      ],
    );
    final level = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text.rich(
          TextSpan(
            children: [
              TextSpan(text: '${qty(i.stock)} ${i.unit}', style: T.money),
              TextSpan(text: '  restock at ${qty(i.low)}', style: T.small),
            ],
          ),
        ),
        const SizedBox(height: 6),
        ExcludeSemantics(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: (i.stock / i.full).clamp(0, 1),
              minHeight: 7,
              color: i.isLow ? C.mango : C.pine,
              backgroundColor: C.bg,
            ),
          ),
        ),
      ],
    );
    final restock = short == null
        ? OutlinedButton(onPressed: onRestock, child: const Text('Restock'))
        : FilledButton(onPressed: onRestock, child: const Text('Restock'));
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: short == null
          ? null
          : const BoxDecoration(
              color: C.redSoft,
              border: Border(left: BorderSide(color: C.red, width: 5)),
            ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: i.color,
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: const Color(0x1F14231C)),
            ),
          ),
          const SizedBox(width: 14),
          if (wide) ...[
            Expanded(flex: 4, child: name),
            const SizedBox(width: 16),
            Expanded(flex: 5, child: level),
          ] else
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [name, const SizedBox(height: 6), level],
              ),
            ),
          const SizedBox(width: 16),
          if (wide) ...[
            restock,
            const SizedBox(width: 4),
            IconButton(tooltip: 'Edit ${i.name}', onPressed: onEdit, icon: const Icon(Icons.edit_outlined)),
          ] else
            Column(
              children: [
                restock,
                TextButton(onPressed: onEdit, child: const Text('Edit')),
              ],
            ),
        ],
      ),
    );
  }
}

typedef _Purchase = ({double amount, int paid, bool fromVault});

class _RestockDialog extends StatefulWidget {
  const _RestockDialog(this.i);
  final Ingredient i;

  @override
  State<_RestockDialog> createState() => _RestockDialogState();
}

class _RestockDialogState extends State<_RestockDialog> {
  static final _decimal = FilteringTextInputFormatter.allow(RegExp(r'^\d{0,6}\.?\d{0,2}'));
  final _amount = TextEditingController();
  final _paid = TextEditingController();
  bool _fromVault = false;

  @override
  void dispose() {
    _amount.dispose();
    _paid.dispose();
    super.dispose();
  }

  /// Costs per ml or gram are often below a centavo, so show more decimals.
  String _perUnit(double centavos) =>
      '₱${(centavos / 100).toStringAsFixed(centavos > 0 && centavos < 10 ? 4 : (centavos < 1000 ? 3 : 2))}';

  @override
  Widget build(BuildContext context) {
    final i = widget.i;
    final cash = Cafe.of(context).cashExpected;
    final amount = double.tryParse(_amount.text) ?? 0;
    final typed = double.tryParse(_paid.text);
    final paid = typed == null ? null : (typed * 100).round();
    final tooMuch = _fromVault && (paid ?? 0) > cash;

    Widget field(String label, TextEditingController controller, InputDecoration decoration, {bool focus = false}) =>
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(label, style: T.strong),
              const SizedBox(height: 8),
              TextField(
                controller: controller,
                autofocus: focus,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [_decimal],
                decoration: decoration,
                onChanged: (_) => setState(() {}),
              ),
            ],
          ),
        );

    return AlertDialog(
      scrollable: true,
      insetPadding: const EdgeInsets.all(16),
      title: Text('Restock ${i.name.toLowerCase()}'),
      content: SizedBox(
        width: 340,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            field('Amount bought', _amount, InputDecoration(suffixText: i.unit), focus: true),
            field(
              'Total price paid',
              _paid,
              InputDecoration(
                prefixText: '₱ ',
                errorText: tooMuch ? 'Only ${peso(cash)} is in the vault' : null,
                helperText: amount > 0 ? 'At the last price: ${peso((amount * i.unitCost).round())}' : null,
              ),
            ),
            MoneyRow('Stock', '${qty(i.stock)} → ${qty(i.stock + amount)} ${i.unit}'),
            MoneyRow('Last cost per ${i.unit}', _perUnit(i.unitCost)),
            if (amount > 0 && (paid ?? 0) > 0)
              MoneyRow('New cost per ${i.unit}', _perUnit(paid! / amount), style: T.strong),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Paid with cash from the vault', style: T.body),
              value: _fromVault,
              onChanged: (v) => setState(() => _fromVault = v),
            ),
            const Text('The price is added to your expenses and updates menu costs.', style: T.small),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: amount > 0 && paid != null && !tooMuch
              ? () => Navigator.pop(context, (amount: amount, paid: paid, fromVault: _fromVault))
              : null,
          child: const Text('Add stock'),
        ),
      ],
    );
  }
}
