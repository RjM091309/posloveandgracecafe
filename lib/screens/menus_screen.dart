import 'package:flutter/material.dart';

import '../models.dart';
import '../store.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/cup.dart';
import '../widgets/ingredient_picker.dart';
import '../widgets/item_dialogs.dart';

class MenusScreen extends StatefulWidget {
  const MenusScreen({super.key});

  @override
  State<MenusScreen> createState() => _MenusScreenState();
}

class _MenusScreenState extends State<MenusScreen> {
  String _id = 'macchiato';

  Future<void> _add() async {
    final added = await showDialog<MenuItem>(context: context, builder: (_) => const MenuItemDialog());
    if (added == null || !mounted) return;
    setState(() => _id = added.id);
    toast(context, '${added.name} added to the menu. Now choose its ingredients.');
    await IngredientPicker.show(context, added);
  }

  @override
  Widget build(BuildContext context) {
    final store = Cafe.of(context);
    final menu = store.menu;
    final item = menu.where((m) => m.id == _id).firstOrNull ?? menu.firstOrNull;

    return ScreenFrame(
      title: 'Menus',
      actions: [
        FilledButton.icon(onPressed: _add, icon: const Icon(Icons.add, size: 20), label: const Text('Add menu')),
      ],
      child: item == null
          ? const Center(child: Text('Nothing here yet. Add your first menu.', style: T.small))
          : LayoutBuilder(
              builder: (context, box) {
                if (box.maxWidth < 720) {
                  return ListView(
                    padding: const EdgeInsets.only(bottom: 16),
                    children: [
                      DropdownMenu<String>(
                        key: ValueKey('${item.id} ${item.name}'),
                        expandedInsets: EdgeInsets.zero,
                        initialSelection: item.id,
                        requestFocusOnTap: false,
                        inputDecorationTheme: const InputDecorationTheme(
                          filled: true,
                          fillColor: C.surface,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.all(Radius.circular(4)),
                            borderSide: BorderSide(color: C.line),
                          ),
                        ),
                        dropdownMenuEntries: [
                          for (final m in store.menu) DropdownMenuEntry(value: m.id, label: m.name),
                        ],
                        onSelected: (v) => setState(() => _id = v ?? _id),
                      ),
                      const SizedBox(height: 12),
                      _MenuDetail(item),
                    ],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 310,
                      child: ListView(
                        padding: const EdgeInsets.only(bottom: 16),
                        children: [
                          for (final c in Category.values.where((c) => menu.any((m) => m.category == c)))
                            Padding(
                              padding: const EdgeInsets.only(bottom: 14),
                              child: Panel(
                                padding: EdgeInsets.zero,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    Padding(
                                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
                                      child: Text(c.label, style: T.heading),
                                    ),
                                    const Divider(),
                                    for (final m in store.menu.where((m) => m.category == c))
                                      ListTile(
                                        contentPadding: const EdgeInsets.symmetric(horizontal: 14),
                                        horizontalTitleGap: 10,
                                        selected: m == item,
                                        selectedTileColor: C.pineSoft,
                                        selectedColor: C.pine,
                                        leading: SizedBox(height: 36, child: CupView(m)),
                                        title: Text(m.name, style: T.strong),
                                        trailing: Text(peso(m.price), style: T.small.copyWith(fontFeatures: tabular)),
                                        onTap: () => setState(() => _id = m.id),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.only(bottom: 16),
                        child: _MenuDetail(item),
                      ),
                    ),
                  ],
                );
              },
            ),
    );
  }
}

class _MenuDetail extends StatelessWidget {
  const _MenuDetail(this.item);
  final MenuItem item;

  @override
  Widget build(BuildContext context) {
    final store = Cafe.of(context);
    final cost = store.costOf(item).round();
    final noCost = [
      for (final id in OrderLine(item, size: store.baseSize).needs.keys)
        if (store.ingredient(id).unitCost <= 0) store.ingredient(id),
    ];
    final profit = item.price - cost;
    final left = store.servingsLeft(item);
    final facts = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Text(item.name, style: T.title)),
            IconButton(
              tooltip: 'Edit name, price and category',
              onPressed: () async {
                final saved = await showDialog<MenuItem>(
                  context: context,
                  builder: (_) => MenuItemDialog(item: item),
                );
                if (saved != null && context.mounted) toast(context, '${saved.name} updated');
              },
              icon: const Icon(Icons.edit_outlined),
            ),
            IconButton(
              tooltip: 'Remove from menu',
              onPressed: () => _remove(context, store),
              icon: const Icon(Icons.delete_outline),
            ),
          ],
        ),
        const SizedBox(height: 4),
        MoneyRow('Price', peso(item.price)),
        if (noCost.isNotEmpty)
          Warning(
            'Profit is not correct yet',
            'No cost entered for ${noCost.map((i) => i.name.toLowerCase()).join(', ')}.',
          ),
        MoneyRow(item.isDrink ? 'Ingredients and cup' : 'Cost', peso(cost)),
        const Divider(height: 14),
        MoneyRow('Gross profit', '${peso(profit)} (${(profit * 100 / item.price).round()}%)', style: T.strong),
        MoneyRow('Can make now', '$left'),
      ],
    );

    return Panel(
      padding: const EdgeInsets.all(20),
      child: LayoutBuilder(
        builder: (context, box) {
          final wide = box.maxWidth >= 460;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (wide)
                Row(
                  children: [
                    SizedBox(height: 210, child: CupView(item)),
                    const SizedBox(width: 28),
                    Expanded(child: facts),
                  ],
                )
              else ...[
                Center(child: SizedBox(height: 170, child: CupView(item))),
                const SizedBox(height: 12),
                facts,
              ],
              const SizedBox(height: 24),
              Text(item.isDrink ? 'Ingredients for a 12 oz cup' : 'Ingredients for one serving', style: T.heading),
              const SizedBox(height: 6),
              if (item.recipe.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Text('No ingredients yet. Choose them below to start selling this.', style: T.small),
                ),
              for (final r in item.recipe) _line(context, store, r, wide),
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: () => IngredientPicker.show(context, item),
                  icon: const Icon(Icons.grid_view, size: 20),
                  label: const Text('Choose ingredients'),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _remove(BuildContext context, CafeStore store) async {
    final sure = await confirmRemove(
      context,
      item.name,
      'It will no longer be sold. Past orders and analytics stay the same.',
    );
    if (!sure) return;
    store.removeItem(item);
    if (context.mounted) toast(context, '${item.name} removed from the menu');
  }

  Widget _line(BuildContext context, CafeStore store, RecipeLine r, bool wide) {
    final i = store.ingredient(r.ingredientId);
    final step = i.unit == 'pcs' || r.amount <= 20 ? 1.0 : (r.amount <= 60 ? 5.0 : 10.0);
    void set(double amount) {
      store.setRecipeAmount(item, r, amount);
      toast(
        context,
        amount > 0
            ? '${i.name} in ${item.name}: ${exact(amount)} ${i.unit}'
            : '${i.name} taken out of ${item.name}',
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: C.line)),
      ),
      child: Row(
        children: [
          Container(
            width: 14,
            height: 14,
            decoration: BoxDecoration(
              color: i.color,
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: const Color(0x2214231C)),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(child: Text(i.name, style: T.body)),
          if (wide) Text(peso((i.unitCost * r.amount).round()), style: T.small.copyWith(fontFeatures: tabular)),
          const SizedBox(width: 12),
          AmountStepper(
            width: 68,
            label: '${exact(r.amount)} ${i.unit}',
            what: i.name,
            onEdit: () async {
              final typed = await showDialog<double>(
                context: context,
                builder: (_) => AmountDialog(ingredient: i, amount: r.amount),
              );
              if (typed != null && context.mounted) set(typed);
            },
            onMinus: () => set(r.amount - step),
            onPlus: () => set(r.amount + step),
          ),
        ],
      ),
    );
  }
}
