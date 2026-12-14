import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models.dart';
import '../store.dart';
import '../theme.dart';
import 'common.dart';

final _decimal = FilteringTextInputFormatter.allow(RegExp(r'^\d{0,6}\.?\d{0,2}'));

/// One ml or gram often costs less than a centavo.
final _unitCost = FilteringTextInputFormatter.allow(RegExp(r'^\d{0,6}\.?\d{0,4}'));

/// What a field says now, or [was] while nobody changed its text. The text can
/// be rounded, and saving must not round the number behind it.
double? _typed(TextEditingController c, String text, double? was) =>
    was != null && c.text == text ? was : double.tryParse(c.text);

Future<bool> confirmRemove(BuildContext context, String name, String effect) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Remove $name?'),
        content: SizedBox(width: 320, child: Text(effect, style: T.body)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: C.red),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    ) ??
    false;

class _Field extends StatelessWidget {
  const _Field(this.label, this.child);
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label, style: T.strong),
        const SizedBox(height: 8),
        child,
      ],
    ),
  );
}

/// Adds a menu item, or edits [item]. Returns the saved item.
class MenuItemDialog extends StatefulWidget {
  const MenuItemDialog({super.key, this.item});
  final MenuItem? item;

  @override
  State<MenuItemDialog> createState() => _MenuItemDialogState();
}

class _MenuItemDialogState extends State<MenuItemDialog> {
  late final _name = TextEditingController(text: widget.item?.name);
  late final _price = TextEditingController(text: widget.item == null ? '' : exact(widget.item!.price / 100));
  late Category _category = widget.item?.category ?? Category.hot;
  late bool _iced = widget.item?.iced ?? false;
  MenuItem? _copyFrom;

  @override
  void dispose() {
    _name.dispose();
    _price.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = Cafe.of(context);
    final adding = widget.item == null;
    final name = _name.text.trim();
    final price = ((double.tryParse(_price.text) ?? 0) * 100).round();
    final taken = store.menu.any((m) => m != widget.item && m.name.toLowerCase() == name.toLowerCase());
    final iced = switch (_category) {
      Category.hot || Category.pastry => false,
      Category.iced => true,
      Category.other => _iced,
    };

    return AlertDialog(
      scrollable: true,
      insetPadding: const EdgeInsets.all(16),
      title: Text(adding ? 'Add menu' : 'Edit details'),
      content: SizedBox(
        width: 380,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Field(
              'Name',
              TextField(
                controller: _name,
                autofocus: adding,
                textCapitalization: TextCapitalization.words,
                inputFormatters: [LengthLimitingTextInputFormatter(40)],
                decoration: InputDecoration(
                  hintText: 'Iced Mocha',
                  errorText: taken ? 'This name is already on the menu' : null,
                ),
                onChanged: (_) => setState(() {}),
              ),
            ),
            _Field(
              _category == Category.pastry ? 'Price' : 'Price for ${store.baseSize.label}, ${store.baseSize.volume}',
              TextField(
                controller: _price,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [_decimal],
                decoration: const InputDecoration(prefixText: '₱ '),
                onChanged: (_) => setState(() {}),
              ),
            ),
            _Field(
              'Category',
              DropdownButtonFormField<Category>(
                initialValue: _category,
                items: [for (final c in Category.values) DropdownMenuItem(value: c, child: Text(c.label))],
                onChanged: (v) => setState(() {
                  if (v == null || v == _category) return;
                  _category = v;
                  _copyFrom = null; // Only items of the same category are offered.
                }),
              ),
            ),
            if (_category == Category.other)
              _Field(
                'Served',
                SegmentedButton<bool>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: false, label: Text('Hot')),
                    ButtonSegment(value: true, label: Text('Iced')),
                  ],
                  selected: {_iced},
                  onSelectionChanged: (s) => setState(() => _iced = s.first),
                ),
              ),
            if (adding)
              _Field(
                'Start with ingredients from',
                DropdownButtonFormField<MenuItem?>(
                  key: ValueKey(_category),
                  initialValue: _copyFrom,
                  isExpanded: true,
                  items: [
                    const DropdownMenuItem(value: null, child: Text('None, start empty')),
                    for (final m in store.menu.where((m) => m.category == _category))
                      DropdownMenuItem(value: m, child: Text(m.name)),
                  ],
                  onChanged: (v) => setState(() => _copyFrom = v),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: name.isEmpty || taken || price <= 0
              ? null
              : () => Navigator.pop(
                  context,
                  store.saveItem(
                    widget.item,
                    name: name,
                    price: price,
                    category: _category,
                    iced: iced,
                    copyFrom: _copyFrom,
                  ),
                ),
          child: Text(adding ? 'Add menu' : 'Save'),
        ),
      ],
    );
  }
}

/// Adds an ingredient to stock, or edits [ingredient]. Returns the saved one.
class IngredientDialog extends StatefulWidget {
  const IngredientDialog({super.key, this.ingredient});
  final Ingredient? ingredient;

  @override
  State<IngredientDialog> createState() => _IngredientDialogState();
}

class _IngredientDialogState extends State<IngredientDialog> {
  static const _colors = [
    (Color(0xFF3B2114), 'Dark brown'),
    (Color(0xFF9A5B2E), 'Brown'),
    (Color(0xFFE3B768), 'Gold'),
    (Color(0xFFF3E9DA), 'Cream'),
    (Color(0xFFD9485A), 'Red'),
    (Color(0xFF7A4FA3), 'Purple'),
    (Color(0xFF7FA650), 'Green'),
    (Color(0xFF5B9DB5), 'Blue'),
  ];
  late final _old = widget.ingredient;
  late final _name = TextEditingController(text: _old?.name);
  late final _stockText = _old == null ? '' : exact(_old.stock);
  late final _lowText = _old == null ? '' : exact(_old.low);
  late final _costText = _old == null ? '' : exact(_old.unitCost / 100, 4);
  late final _stock = TextEditingController(text: _stockText);
  late final _low = TextEditingController(text: _lowText);
  late final _cost = TextEditingController(text: _costText);
  late String _unit = _old?.unit ?? 'ml';
  late Layer _layer = _old?.layer ?? Layer.syrup;
  late Color _color = _old?.color ?? _colors[2].$1;

  Future<void> _remove() async {
    final store = Cafe.of(context);
    final sure = await confirmRemove(context, _old!.name, 'Its stock count will be deleted. Recorded expenses stay.');
    if (!sure || !mounted) return;
    toast(context, '${_old.name} removed from stock');
    Navigator.pop(context);
    store.removeIngredient(_old);
  }

  @override
  void dispose() {
    for (final c in [_name, _stock, _low, _cost]) {
      c.dispose();
    }
    super.dispose();
  }

  Widget _number(TextEditingController c, {String? prefix, String? suffix, TextInputFormatter? format}) => TextField(
    controller: c,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    inputFormatters: [format ?? _decimal],
    decoration: InputDecoration(prefixText: prefix, suffixText: suffix),
    onChanged: (_) => setState(() {}),
  );

  @override
  Widget build(BuildContext context) {
    final store = Cafe.of(context);
    final name = _name.text.trim();
    final stock = _typed(_stock, _stockText, _old?.stock);
    final low = _typed(_low, _lowText, _old?.low);
    // In centavos.
    final pesos = double.tryParse(_cost.text);
    final cost = _typed(_cost, _costText, _old?.unitCost) == null
        ? null
        : _old != null && _cost.text == _costText
        ? _old.unitCost
        : pesos! * 100;
    final blocked = _old == null ? null : store.removalBlock(_old);
    final taken = store.ingredients.any((i) => i != _old && i.name.toLowerCase() == name.toLowerCase());
    final ready = name.isNotEmpty && !taken && stock != null && low != null && cost != null;

    return AlertDialog(
      scrollable: true,
      insetPadding: const EdgeInsets.all(16),
      title: Text(_old == null ? 'New ingredient' : 'Edit ingredient'),
      content: SizedBox(
        width: 400,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Field(
              'Name',
              TextField(
                controller: _name,
                autofocus: _old == null,
                textCapitalization: TextCapitalization.sentences,
                inputFormatters: [LengthLimitingTextInputFormatter(40)],
                decoration: InputDecoration(
                  hintText: 'Hazelnut syrup',
                  errorText: taken ? 'This ingredient already exists' : null,
                ),
                onChanged: (_) => setState(() {}),
              ),
            ),
            if (_old == null)
              _Field(
                'Measured in',
                SegmentedButton<String>(
                  showSelectedIcon: false,
                  segments: [
                    for (final u in ['ml', 'g', 'pcs']) ButtonSegment(value: u, label: Text(u)),
                  ],
                  selected: {_unit},
                  onSelectionChanged: (s) => setState(() {
                    _unit = s.first;
                    if (_unit == 'pcs') _layer = Layer.none;
                  }),
                ),
              ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: _Field('Stock now', _number(_stock, suffix: _unit))),
                const SizedBox(width: 12),
                Expanded(child: _Field('Restock at', _number(_low, suffix: _unit))),
              ],
            ),
            _Field('Cost per $_unit', _number(_cost, prefix: '₱ ', format: _unitCost)),
            if (_unit != 'pcs')
              _Field(
                'In the cup drawing',
                DropdownButtonFormField<Layer>(
                  initialValue: _layer,
                  isExpanded: true,
                  items: const [
                    DropdownMenuItem(value: Layer.syrup, child: Text('Bottom: syrup or sauce')),
                    DropdownMenuItem(value: Layer.base, child: Text('Middle: milk or water')),
                    DropdownMenuItem(value: Layer.shot, child: Text('Top: coffee, tea or powder')),
                    DropdownMenuItem(value: Layer.none, child: Text('Not shown')),
                  ],
                  onChanged: (v) => setState(() => _layer = v ?? _layer),
                ),
              ),
            _Field(
              'Color',
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final (color, label) in [
                    if (_old != null && _colors.every((c) => c.$1 != _old.color)) (_old.color, 'Current color'),
                    ..._colors,
                  ])
                    Semantics(
                      label: label,
                      button: true,
                      selected: color == _color,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(4),
                        onTap: () => setState(() => _color = color),
                        child: Container(
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            color: color,
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(color: color == _color ? C.ink : C.line, width: color == _color ? 3 : 1),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (blocked != null)
              Text(blocked, style: T.small)
            else if (_old != null)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  style: TextButton.styleFrom(foregroundColor: C.red),
                  onPressed: _remove,
                  icon: const Icon(Icons.delete_outline, size: 20),
                  label: const Text('Remove ingredient'),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: ready
              ? () => Navigator.pop(
                  context,
                  store.saveIngredient(
                    _old,
                    name: name,
                    unit: _unit,
                    stock: stock,
                    low: low,
                    unitCost: cost,
                    color: _color,
                    layer: _layer,
                  ),
                )
              : null,
          child: Text(_old == null ? 'Add ingredient' : 'Save'),
        ),
      ],
    );
  }
}

/// Creates a cup size, or edits [size].
class SizeDialog extends StatefulWidget {
  const SizeDialog({super.key, this.size});
  final CupSize? size;

  @override
  State<SizeDialog> createState() => _SizeDialogState();
}

class _SizeDialogState extends State<SizeDialog> {
  late final _old = widget.size;
  late final _name = TextEditingController(text: _old?.label);
  late final _ounces = TextEditingController(text: _old == null ? '' : exact(_old.ounces));
  late final _extra = TextEditingController(text: _old == null ? '' : exact(_old.extra / 100));
  final _cups = TextEditingController();
  final _cost = TextEditingController();

  @override
  void dispose() {
    for (final c in [_name, _ounces, _extra, _cups, _cost]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = Cafe.of(context);
    final name = _name.text.trim();
    final ounces = double.tryParse(_ounces.text) ?? 0;
    final pesos = double.tryParse(_extra.text);
    final extra = pesos == null ? null : (pesos * 100).round();
    final cups = double.tryParse(_cups.text);
    final cost = double.tryParse(_cost.text);
    final others = store.sizes.where((s) => s != _old);
    final nameTaken = others.any((s) => s.label.toLowerCase() == name.toLowerCase());
    final ouncesTaken = others.any((s) => s.ounces == ounces);
    final cheapest = store.menu.where((m) => m.isDrink).fold(99999900, (least, m) => m.price < least ? m.price : least);
    final tooLow = extra != null && cheapest + extra <= 0;
    final ready =
        name.isNotEmpty &&
        !nameTaken &&
        ounces > 0 &&
        !ouncesTaken &&
        extra != null &&
        !tooLow &&
        (_old != null || (cups != null && cost != null));

    Widget number(TextEditingController c, InputDecoration decoration, {TextInputFormatter? format}) => TextField(
      controller: c,
      keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
      inputFormatters: [format ?? _decimal],
      decoration: decoration,
      onChanged: (_) => setState(() {}),
    );

    return AlertDialog(
      scrollable: true,
      insetPadding: const EdgeInsets.all(16),
      title: Text(_old == null ? 'New cup size' : 'Edit cup size'),
      content: SizedBox(
        width: 380,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Field(
              'Name',
              TextField(
                controller: _name,
                autofocus: _old == null,
                textCapitalization: TextCapitalization.words,
                inputFormatters: [LengthLimitingTextInputFormatter(16)],
                decoration: InputDecoration(
                  hintText: 'Extra Large',
                  errorText: nameTaken ? 'This size already exists' : null,
                ),
                onChanged: (_) => setState(() {}),
              ),
            ),
            _Field(
              'Cup size',
              number(
                _ounces,
                InputDecoration(
                  suffixText: 'oz',
                  errorText: ouncesTaken ? 'There is already a ${qty(ounces)} oz size' : null,
                  helperText: ounces > 0
                      ? 'Uses ${(ounces / CupSize.recipeOunces * 100).round()}% of the 12 oz ingredients'
                      : null,
                ),
              ),
            ),
            _Field(
              'Added to the menu price',
              number(
                _extra,
                InputDecoration(
                  prefixText: '₱ ',
                  errorText: tooLow ? 'Some drinks would cost nothing' : null,
                  helperText: '0 for the same price, or a minus like -20 for a smaller cup',
                  helperMaxLines: 2,
                ),
                format: FilteringTextInputFormatter.allow(RegExp(r'^-?\d{0,4}\.?\d{0,2}')),
              ),
            ),
            if (_old == null)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: _Field('Cups in stock', number(_cups, const InputDecoration(suffixText: 'pcs')))),
                  const SizedBox(width: 12),
                  Expanded(child: _Field('Cost per cup', number(_cost, const InputDecoration(prefixText: '₱ ')))),
                ],
              ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: ready
              ? () {
                  store.saveSize(
                    _old,
                    label: name,
                    ounces: ounces,
                    extra: extra,
                    cups: cups ?? 0,
                    cupCost: (cost ?? 0) * 100,
                  );
                  toast(context, _old == null ? 'Cup size $name added' : 'Cup size $name updated');
                  Navigator.pop(context);
                }
              : null,
          child: Text(_old == null ? 'Add size' : 'Save'),
        ),
      ],
    );
  }
}

/// Creates an add-on, or edits [addOn].
class AddOnDialog extends StatefulWidget {
  const AddOnDialog({super.key, this.addOn});
  final AddOn? addOn;

  @override
  State<AddOnDialog> createState() => _AddOnDialogState();
}

class _AddOnDialogState extends State<AddOnDialog> {
  late final _old = widget.addOn;
  late final _name = TextEditingController(text: _old?.name);
  late final _price = TextEditingController(text: _old == null ? '' : exact(_old.price / 100));
  late final _amount = TextEditingController(text: _old == null ? '' : exact(_old.amount));
  late String? _ingredient = _old?.ingredientId;

  @override
  void dispose() {
    _name.dispose();
    _price.dispose();
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = Cafe.of(context);
    final name = _name.text.trim();
    final price = double.tryParse(_price.text);
    final amount = double.tryParse(_amount.text) ?? 0;
    final id = _ingredient;
    final taken = store.addOns.any((a) => a != _old && a.name.toLowerCase() == name.toLowerCase());
    Widget number(TextEditingController c, {String? prefix, String? suffix}) => TextField(
      controller: c,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [_decimal],
      decoration: InputDecoration(prefixText: prefix, suffixText: suffix),
      onChanged: (_) => setState(() {}),
    );
    return AlertDialog(
      scrollable: true,
      insetPadding: const EdgeInsets.all(16),
      title: Text(_old == null ? 'New add-on' : 'Edit add-on'),
      content: SizedBox(
        width: 360,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Field(
              'Name',
              TextField(
                controller: _name,
                autofocus: _old == null,
                textCapitalization: TextCapitalization.sentences,
                inputFormatters: [LengthLimitingTextInputFormatter(24)],
                decoration: InputDecoration(errorText: taken ? 'This add-on already exists' : null),
                onChanged: (_) => setState(() {}),
              ),
            ),
            _Field('Price', number(_price, prefix: '₱ ')),
            _Field(
              'Ingredient it uses',
              DropdownButtonFormField<String>(
                initialValue: id,
                isExpanded: true,
                hint: const Text('Choose one'),
                items: [
                  for (final i in store.ingredients.where((i) => !i.isCup))
                    DropdownMenuItem(value: i.id, child: Text(i.name)),
                ],
                onChanged: (v) => setState(() => _ingredient = v),
              ),
            ),
            _Field('Amount per add-on', number(_amount, suffix: id == null ? null : store.ingredient(id).unit)),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: name.isEmpty || taken || price == null || amount <= 0 || id == null
              ? null
              : () {
                  store.saveAddOn(_old, AddOn(name, (price * 100).round(), id, amount));
                  toast(context, _old == null ? 'Add-on $name added' : 'Add-on $name updated');
                  Navigator.pop(context);
                },
          child: Text(_old == null ? 'Add' : 'Save'),
        ),
      ],
    );
  }
}

/// Types an exact recipe amount instead of stepping to it.
class AmountDialog extends StatefulWidget {
  const AmountDialog({super.key, required this.ingredient, required this.amount});
  final Ingredient ingredient;
  final double amount;

  @override
  State<AmountDialog> createState() => _AmountDialogState();
}

class _AmountDialogState extends State<AmountDialog> {
  late final _amount = TextEditingController(text: exact(widget.amount))
    ..selection = TextSelection(baseOffset: 0, extentOffset: exact(widget.amount).length);

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final value = double.tryParse(_amount.text) ?? 0;
    void save() => Navigator.pop(context, value);
    return AlertDialog(
      scrollable: true,
      title: Text(widget.ingredient.name),
      content: SizedBox(
        width: 280,
        child: _Field(
          'Amount',
          TextField(
            controller: _amount,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [_decimal],
            decoration: InputDecoration(suffixText: widget.ingredient.unit),
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => value > 0 ? save() : null,
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: value > 0 ? save : null, child: const Text('Save')),
      ],
    );
  }
}
