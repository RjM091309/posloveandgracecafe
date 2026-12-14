import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models.dart';
import '../store.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/cup.dart';
import '../widgets/vault_cash.dart';
import 'checkout_dialog.dart';

class OrderScreen extends StatefulWidget {
  const OrderScreen({super.key});

  @override
  State<OrderScreen> createState() => _OrderScreenState();
}

class _OrderScreenState extends State<OrderScreen> {
  Category? _category;
  String _search = '';

  Future<void> _pick(MenuItem item) async {
    final store = Cafe.of(context);
    if (!store.canSell(item)) {
      await _explain(item);
      return;
    }
    if (!await ensureDayStarted(context) || !mounted) return;
    final line = item.isDrink
        ? await showDialog<OrderLine>(context: context, builder: (_) => CustomizeDialog(item))
        : OrderLine(item);
    if (line == null || !mounted) return;
    if (!store.addToCart(line)) {
      toast(context, 'Not enough ${store.missingWithCart(line).first.name.toLowerCase()}', bad: true);
    } else {
      toast(context, '${item.name} added to the order');
    }
  }

  /// Says why [item] cannot be sold and where to fix it.
  Future<void> _explain(MenuItem item) async {
    final store = Cafe.of(context);
    final line = OrderLine(item, size: store.baseSize);
    final empty = item.recipe.isEmpty;
    final fix = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text('${item.name} cannot be sold yet'),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                empty
                    ? 'It has no ingredients. The owner can add them in Menus.'
                    : 'There is not enough stock for one.',
                style: T.body,
              ),
              const SizedBox(height: 8),
              for (final i in store.missing([line]))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(i.name, style: T.strong),
                      Text(
                        'has ${qty(i.stock)}, needs ${qty(line.needs[i.id]!)} ${i.unit}',
                        style: T.small.copyWith(color: C.red),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Close')),
          if (!empty) FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Go to Stock')),
        ],
      ),
    );
    if (fix != true || !mounted) return;
    store.restockFor(item);
    OpenTab.stock(context);
  }

  @override
  Widget build(BuildContext context) {
    final store = Cafe.of(context);
    final noStock = store.withoutStock.length;
    final items = store.menu
        .where((m) => _category == null || m.category == _category)
        .where((m) => m.name.toLowerCase().contains(_search.toLowerCase()))
        .toList();

    final menu = ScreenFrame(
      title: 'New order',
      actions: [
        if (noStock > 0)
          _NoStock(
            noStock == 1 ? '${store.withoutStock.single.name} has no stock' : '$noStock ingredients have no stock',
          ),
        // Beside the title when there is room for both, as on a phone held sideways.
        LayoutBuilder(
          builder: (context, box) => SizedBox(
            width: box.maxWidth < 440 ? box.maxWidth : 240,
            child: TextField(
              onChanged: (v) => setState(() => _search = v),
              decoration: const InputDecoration(
                hintText: 'Search menu',
                prefixIcon: Icon(Icons.search, size: 20),
                fillColor: C.surface,
                isDense: true,
              ),
            ),
          ),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!store.dayStarted)
            Warning(
              'The day has not started',
              'Start it before taking orders.',
              action: 'Start day',
              onAction: () => startDay(context),
            ),
          ChoiceRow<Category?>(
            options: [(null, 'All'), for (final c in Category.values) (c, c.label)],
            selected: _category,
            onSelected: (c) => setState(() => _category = c),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: items.isEmpty
                ? const Center(child: Text('No menu item matches that search.', style: T.small))
                : GridView.builder(
                    padding: const EdgeInsets.only(bottom: 16),
                    gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 180,
                      mainAxisExtent: 172,
                      mainAxisSpacing: 12,
                      crossAxisSpacing: 12,
                    ),
                    itemCount: items.length,
                    itemBuilder: (_, i) => _MenuTile(items[i], onTap: () => _pick(items[i])),
                  ),
          ),
        ],
      ),
    );

    return LayoutBuilder(
      builder: (context, box) {
        // A tablet held upright: the menu on top, the order under it.
        if (box.maxWidth >= 600 && box.maxHeight > box.maxWidth) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: menu),
              // Small while empty, so the menu has the room; grows with the first item.
              Builder(
                builder: (context) {
                  final full = (box.maxHeight * .36).clamp(300.0, 440.0);
                  return AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    curve: Curves.easeOut,
                    height: store.cart.isEmpty ? 72 : full,
                    child: Material(
                      color: C.surface,
                      shape: const Border(top: BorderSide(color: C.line)),
                      clipBehavior: Clip.hardEdge,
                      // Laid out at its full height while the bar grows.
                      child: store.cart.isEmpty
                          ? const _EmptyOrder()
                          : OverflowBox(
                              alignment: Alignment.topCenter,
                              minHeight: full,
                              maxHeight: full,
                              child: const CartView(),
                            ),
                    ),
                  );
                },
              ),
            ],
          );
        }
        if (box.maxWidth >= 660) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: menu),
              SizedBox(
                width: box.maxWidth >= 1000 ? 370 : (box.maxWidth >= 800 ? 320 : 300),
                child: const Material(color: C.surface, child: CartView()),
              ),
            ],
          );
        }
        return Column(
          children: [
            Expanded(child: menu),
            if (store.cart.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54)),
                  onPressed: () => showModalBottomSheet<void>(
                    context: context,
                    isScrollControlled: true,
                    useSafeArea: true,
                    backgroundColor: C.surface,
                    builder: (_) => const FractionallySizedBox(heightFactor: .92, child: CartView(inSheet: true)),
                  ),
                  child: Row(
                    children: [
                      Expanded(child: Text('View order (${store.cartCount})')),
                      Text(peso(store.cartTotal)),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Says that some ingredients ran out, small enough to sit beside the title.
/// Tapping it opens Stock.
class _NoStock extends StatelessWidget {
  const _NoStock(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: 'Gray items cannot be sold until it is added',
    child: Material(
      color: C.redSoft,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: C.red.withValues(alpha: .35)),
        borderRadius: BorderRadius.circular(4),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => OpenTab.stock(context),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.error_outline, size: 20, color: C.red),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(text, style: T.strong.copyWith(color: C.red)),
                ),
                const Icon(Icons.chevron_right, size: 20, color: C.red),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// The order bar of an upright tablet before anything is added.
class _EmptyOrder extends StatelessWidget {
  const _EmptyOrder();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: Row(
      children: [
        const Icon(Icons.receipt_long_outlined, color: C.muted),
        const SizedBox(width: 12),
        const Expanded(child: Text('No items yet. Tap a drink or pastry to add it.', style: T.small)),
        Text('Total ${peso(0)}', style: T.money),
      ],
    ),
  );
}

class _MenuTile extends StatelessWidget {
  const _MenuTile(this.item, {required this.onTap});
  final MenuItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final store = Cafe.of(context);
    final line = OrderLine(item, size: store.baseSize);
    final missing = store.missing([line]);
    final left = store.servingsLeft(item);
    final empty = item.recipe.isEmpty;
    final out = !store.canSell(item);
    return RaisedCard(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Center(child: CupView(item, faded: out)),
            ),
            const SizedBox(height: 8),
            Text(
              item.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: T.strong.copyWith(color: out ? C.muted : C.ink),
            ),
            const SizedBox(height: 4),
            SizedBox(
              height: 24,
              child: Row(
                children: [
                  if (out)
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: empty
                            ? const Tag.warn('No ingredients yet')
                            : Tag.bad(item.isDrink ? 'Needs ${missing.first.name.toLowerCase()}' : 'Sold out'),
                      ),
                    )
                  else ...[
                    Expanded(
                      child: Text(peso(line.unitPrice), style: T.money.copyWith(color: C.muted)),
                    ),
                    if (left <= 10)
                      Flexible(
                        child: FittedBox(fit: BoxFit.scaleDown, child: Tag.warn('$left left')),
                      ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class CustomizeDialog extends StatefulWidget {
  const CustomizeDialog(this.item, {super.key});
  final MenuItem item;

  @override
  State<CustomizeDialog> createState() => _CustomizeDialogState();
}

class _CustomizeDialogState extends State<CustomizeDialog> {
  CupSize? _chosenSize;
  int _sweetness = 100;
  final _addOns = <AddOn>{};

  @override
  Widget build(BuildContext context) {
    final store = Cafe.of(context);
    final size = _chosenSize ?? store.sizeToSell(widget.item, withCart: true) ?? store.baseSize;
    final line = OrderLine(widget.item, size: size, sweetness: _sweetness, addOns: _addOns.toList());
    final missing = store.missingWithCart(line);

    Widget section(String title, Widget child) => Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: T.strong),
          const SizedBox(height: 8),
          child,
        ],
      ),
    );

    return AlertDialog(
      scrollable: true,
      insetPadding: const EdgeInsets.all(16),
      title: Text(widget.item.name),
      content: SizedBox(
        width: 420,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                SizedBox(height: 120, child: CupView(widget.item, addOns: _addOns.toList())),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final e in line.needs.entries)
                        Text(
                          '${store.ingredient(e.key).name}, ${qty(e.value)} ${store.ingredient(e.key).unit}',
                          style: T.small,
                        ),
                    ],
                  ),
                ),
              ],
            ),
            section(
              'Size',
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final s in store.sizes)
                    ChoiceChip(
                      label: Text('${s.label} ${s.volume} ${s.extraText}'.trim()),
                      selected: s == size,
                      showCheckmark: false,
                      onSelected: (_) => setState(() => _chosenSize = s),
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 13),
                      backgroundColor: C.surface,
                      selectedColor: C.pineSoft,
                      side: BorderSide(color: s == size ? C.pine : C.line),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
                      labelStyle: T.strong.copyWith(fontFamily: 'BeVietnamPro', color: s == size ? C.pine : C.ink),
                    ),
                ],
              ),
            ),
            section(
              'Sweetness',
              SegmentedButton<int>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: 0, label: Text('0%')),
                  ButtonSegment(value: 50, label: Text('50%')),
                  ButtonSegment(value: 100, label: Text('100%')),
                ],
                selected: {_sweetness},
                onSelectionChanged: (s) => setState(() => _sweetness = s.first),
              ),
            ),
            section(
              'Add-ons',
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final a in store.addOns)
                    FilterChip(
                      label: Text('${a.name} +₱${exact(a.price / 100)}'),
                      selected: _addOns.contains(a),
                      onSelected: (on) => setState(() => on ? _addOns.add(a) : _addOns.remove(a)),
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 13),
                      backgroundColor: C.surface,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
                      selectedColor: C.pineSoft,
                      checkmarkColor: C.pine,
                      side: const BorderSide(color: C.line),
                    ),
                ],
              ),
            ),
            if (missing.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Text(
                  'Not enough ${missing.map((i) => i.name.toLowerCase()).join(', ')} for this order.',
                  style: T.strong.copyWith(color: C.red),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: missing.isEmpty ? () => Navigator.pop(context, line) : null,
          child: Text('Add ${peso(line.total)}'),
        ),
      ],
    );
  }
}

class CartView extends StatelessWidget {
  const CartView({super.key, this.inSheet = false});
  final bool inSheet;

  Future<void> _onceStarted(BuildContext context, Future<void> Function(BuildContext) pay) async {
    if (await ensureDayStarted(context) && context.mounted) await pay(context);
  }

  Future<void> _charge(BuildContext context) async {
    final navigator = Navigator.of(context);
    if (inSheet) navigator.pop();
    await showDialog<void>(
      context: navigator.context,
      barrierDismissible: false,
      builder: (_) => const CheckoutDialog(),
    );
  }

  Future<void> _clear(BuildContext context) async {
    final store = Cafe.of(context);
    final sure = await confirm(
      context,
      title: 'Clear this order?',
      text: 'Everything in the current order will be taken out.',
      cancel: 'Keep it',
      action: 'Clear order',
    );
    if (!sure) return;
    store.clearCart();
    if (context.mounted) toast(context, 'Order cleared');
  }

  Future<void> _payLater(BuildContext context) async {
    final store = Cafe.of(context);
    final navigator = Navigator.of(context);
    final customer = await showDialog<String>(
      context: context,
      builder: (_) => PayLaterDialog(name: store.customer),
    );
    if (customer == null || store.cart.isEmpty || !context.mounted) return;
    store.placeOrder(customer: customer);
    toast(context, 'Sent to the barista. $customer pays later.');
    if (inSheet) navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final store = Cafe.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 48,
            child: Row(
              children: [
                const Expanded(child: Text('Current order', style: T.heading)),
                if (store.cart.isNotEmpty) TextButton(onPressed: () => _clear(context), child: const Text('Clear')),
                if (inSheet) const CloseButton(),
              ],
            ),
          ),
          const SizedBox(height: 8),
          const _CustomerName(),
          const SizedBox(height: 8),
          Expanded(
            child: store.cart.isEmpty
                ? const Center(
                    child: Text(
                      'No items yet.\nTap a drink or pastry to add it.',
                      textAlign: TextAlign.center,
                      style: T.small,
                    ),
                  )
                : ListView.separated(
                    itemCount: store.cart.length,
                    separatorBuilder: (_, _) => const Divider(),
                    itemBuilder: (context, i) {
                      final l = store.cart[i];
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(child: Text(l.name, style: T.strong)),
                                Text(peso(l.total), style: T.money),
                              ],
                            ),
                            Row(
                              children: [
                                Expanded(child: Text(l.details, style: T.small)),
                                AmountStepper(
                                  label: '${l.quantity}',
                                  what: l.name,
                                  onMinus: () {
                                    final last = l.quantity == 1;
                                    store.decrease(l);
                                    if (last) toast(context, '${l.name} taken out of the order');
                                  },
                                  onPlus: () {
                                    if (!store.increase(l)) {
                                      toast(context, 'Not enough stock for another ${l.name}', bad: true);
                                    }
                                  },
                                ),
                              ],
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
          const Divider(),
          const SizedBox(height: 10),
          MoneyRow('Total', peso(store.cartTotal), style: T.title),
          const SizedBox(height: 10),
          Row(
            children: [
              if (store.settings.payLater) ...[
                Expanded(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(56),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    onPressed: store.cart.isEmpty ? null : () => _onceStarted(context, _payLater),
                    child: const Text('Pay later'),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                flex: 2,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(56),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  onPressed: store.cart.isEmpty ? null : () => _onceStarted(context, _charge),
                  child: const Text('Pay now'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Optional, so the barista has a name to call.
class _CustomerName extends StatefulWidget {
  const _CustomerName();

  @override
  State<_CustomerName> createState() => _CustomerNameState();
}

class _CustomerNameState extends State<_CustomerName> {
  final _name = TextEditingController();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Empties when the order is sent or cleared.
    final name = Cafe.of(context).customer;
    if (_name.text != name) _name.text = name;
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = Cafe.of(context);
    return TextField(
      controller: _name,
      textCapitalization: TextCapitalization.words,
      inputFormatters: [LengthLimitingTextInputFormatter(30)],
      decoration: const InputDecoration(hintText: 'Customer name', prefixIcon: Icon(Icons.person_outline)),
      onChanged: (v) => store.customer = v,
    );
  }
}

/// Asks who the order is for, so it can be found when they pay.
class PayLaterDialog extends StatefulWidget {
  const PayLaterDialog({super.key, this.name = ''});

  /// Already typed on the order.
  final String name;

  @override
  State<PayLaterDialog> createState() => _PayLaterDialogState();
}

class _PayLaterDialogState extends State<PayLaterDialog> {
  late final _name = TextEditingController(text: widget.name);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = Cafe.of(context);
    final name = _name.text.trim();
    final open = store.unpaidOrders.where((o) => o.customer.toLowerCase() == name.toLowerCase()).length;
    return AlertDialog(
      scrollable: true,
      insetPadding: const EdgeInsets.all(16),
      title: const Text('Pay later'),
      content: SizedBox(
        width: 380,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Customer name', style: T.strong),
            const SizedBox(height: 8),
            TextField(
              controller: _name,
              autofocus: widget.name.isEmpty,
              textCapitalization: TextCapitalization.words,
              inputFormatters: [LengthLimitingTextInputFormatter(30)],
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 12),
            MoneyRow('To pay later', peso(store.cartTotal), style: T.strong),
            if (name.isNotEmpty && open > 0)
              Text('$name already has $open unpaid ${open == 1 ? 'order' : 'orders'}.', style: T.small),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: name.isEmpty ? null : () => Navigator.pop(context, name),
          child: const Text('Send to barista'),
        ),
      ],
    );
  }
}
