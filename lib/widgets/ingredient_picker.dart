import 'package:flutter/material.dart';

import '../models.dart';
import '../store.dart';
import '../theme.dart';
import 'common.dart';
import 'item_dialogs.dart';

/// Tap-to-choose grid of ingredients for [item]. What the recipe already uses
/// starts selected; saving applies all changes at once.
class IngredientPicker extends StatefulWidget {
  const IngredientPicker(this.item, {super.key});
  final MenuItem item;

  static Future<void> show(BuildContext context, MenuItem item) =>
      showDialog<void>(context: context, builder: (_) => IngredientPicker(item));

  @override
  State<IngredientPicker> createState() => _IngredientPickerState();
}

class _IngredientPickerState extends State<IngredientPicker> {
  late final _chosen = {for (final r in widget.item.recipe) r.ingredientId};

  void _toggle(String id) => setState(() => _chosen.remove(id) || _chosen.add(id));

  Future<void> _new() async {
    final added = await showDialog<Ingredient>(context: context, builder: (_) => const IngredientDialog());
    if (added != null && mounted) setState(() => _chosen.add(added.id));
  }

  @override
  Widget build(BuildContext context) {
    final store = Cafe.of(context);
    // Cups are added by size, so they are not part of a recipe.
    final all = store.ingredients.where((i) => !i.isCup);
    // Likely choices first: pieces for pastries, measured ingredients for drinks.
    bool likely(Ingredient i) => (i.unit == 'pcs') != widget.item.isDrink;
    final shown = [...all.where(likely), ...all.where((i) => !likely(i))];

    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720, maxHeight: 680),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Ingredients for ${widget.item.name}', style: T.title.copyWith(fontSize: 19)),
              const SizedBox(height: 2),
              const Text('Tap everything that goes in. You can set the amounts after.', style: T.small),
              const SizedBox(height: 14),
              Expanded(
                child: GridView(
                  padding: const EdgeInsets.only(bottom: 14),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 150,
                    mainAxisExtent: 104,
                    mainAxisSpacing: 14,
                    crossAxisSpacing: 10,
                  ),
                  children: [
                    for (final i in shown)
                      _Tile(
                        label: i.name,
                        selected: _chosen.contains(i.id),
                        onTap: () => _toggle(i.id),
                        swatch: i.color,
                      ),
                    _Tile(label: 'New ingredient', selected: false, onTap: _new),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: () {
                      store.setRecipeIngredients(widget.item, [
                        for (final i in shown)
                          if (_chosen.contains(i.id)) i.id,
                      ]);
                      toast(context, 'Ingredients of ${widget.item.name} saved');
                      Navigator.pop(context);
                    },
                    child: Text('Save (${_chosen.length})'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.label, required this.selected, required this.onTap, this.swatch});
  final String label;
  final bool selected;
  final VoidCallback onTap;

  /// Null for the tile that creates a new ingredient.
  final Color? swatch;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    child: RaisedCard(
      color: selected ? C.pineSoft : C.surface,
      border: BorderSide(color: selected ? C.pine : C.line, width: selected ? 2 : 1),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: swatch ?? C.sunken,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: const Color(0x2214231C)),
                  ),
                  child: swatch == null ? const Icon(Icons.add, size: 20, color: C.pine) : null,
                ),
                const Spacer(),
                if (selected) const Icon(Icons.check_circle, color: C.pine, size: 24),
              ],
            ),
            const Spacer(),
            Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: T.strong.copyWith(fontSize: 13, height: 1.25),
            ),
          ],
        ),
      ),
    ),
  );
}
