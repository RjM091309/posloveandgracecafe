import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'api/cafe_api.dart';
import 'api/shop_data.dart';
import 'models.dart';
import 'printing/escpos.dart';
import 'printing/printer_link.dart';

/// All app state. Screens only talk to its methods.
///
/// Without an [api] it runs on sample data. With one, the tablet's database or
/// a server, it starts from what is saved there, applies every change at once,
/// and saves it in the background.
class CafeStore extends ChangeNotifier {
  CafeStore({this.api, this.link, this.clock = DateTime.now}) {
    _loadDevice();
    if (api == null) {
      _seed();
    } else {
      reload();
    }
  }

  // Saving

  final ShopApi? api;

  /// Tells which day it is. Tests move it past midnight.
  final DateTime Function() clock;

  /// Null on sample data.
  late final Outbox? outbox = api == null ? null : Outbox(api!.send, _changed);

  bool loading = false;

  /// False until the saved data has been read once.
  bool ready = false;
  String? loadError;
  bool _disposed = false;

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  /// Replaces everything with what is saved. The current order is dropped
  /// unless [keepCart] is set.
  Future<void> reload({bool keepCart = false}) async {
    if (loading) return;
    loading = true;
    loadError = null;
    _changed();
    try {
      final now = clock();
      final saved = await api!.load(now);
      final kept = keepCart ? [...cart] : const <OrderLine>[];
      _use(saved);
      if (kept.isEmpty) customer = '';
      kept.forEach(_putBack);
      _day = DateTime(now.year, now.month, now.day);
      outbox!.refused.clear();
      ready = true;
    } on ApiException catch (e) {
      loadError = e.message;
    } catch (e) {
      // Such as a record the app cannot read. Say so instead of loading forever.
      loadError = 'The records could not be opened. $e';
    }
    loading = false;
    _changed();
  }

  DateTime? _day;

  /// Starts the new day when the app was left open overnight: yesterday's
  /// closing cash becomes today's opening cash. An unfinished order stays.
  void checkDay() {
    final now = clock();
    final idle = outbox != null && outbox!.waiting.isEmpty && outbox!.refused.isEmpty;
    if (ready && idle && _day != DateTime(now.year, now.month, now.day)) reload(keepCart: true);
  }

  /// Puts a line from before a reload in the cart again, using what was just
  /// loaded. Left out when its item or size is gone.
  void _putBack(OrderLine l) {
    final item = menu.where((m) => m.id == l.item.id).firstOrNull;
    final size = l.isDrink ? sizes.where((s) => s.cupId == l.size.cupId).firstOrNull : l.size;
    if (item == null || size == null) return;
    cart.add(
      OrderLine(
        item,
        name: l.name,
        isDrink: l.isDrink,
        basePrice: l.basePrice,
        size: size,
        sweetness: l.sweetness,
        addOns: [for (final a in l.addOns) addOns.where((b) => b.id == a.id).firstOrNull ?? a],
        quantity: l.quantity,
      ),
    );
  }

  /// The newest record that is later than now, if any: then the date of the
  /// tablet is wrong, or was, and sales count on the wrong day.
  DateTime? get recordAhead {
    var last = clock().add(const Duration(hours: 1));
    final limit = last;
    for (final o in orders) {
      if (o.time.isAfter(last)) last = o.time;
    }
    for (final m in cashMoves) {
      if (m.time.isAfter(last)) last = m.time;
    }
    return last == limit ? null : last;
  }

  /// Changes that are not saved and may be lost when the app closes. Zero while
  /// things are still going through normally.
  int get unsaved => outbox == null ? 0 : outbox!.refused.length + (outbox!.error == null ? 0 : outbox!.waiting.length);

  void _use(ShopData d) {
    void fill<T>(List<T> list, List<T> from) => list
      ..clear()
      ..addAll(from);
    fill(ingredients, d.ingredients);
    fill(allItems, d.menuItems);
    fill(addOns, d.addOns);
    fill(sizes, d.cupSizes);
    fill(orders, d.orders);
    fill(cashMoves, d.cashMoves);
    fill(expenses, d.expenses);
    pastSales
      ..clear()
      ..addAll(d.dailySales);
    settings = d.settings;
    printer = d.printer;
    gcashQr = d.gcashQr;
    _lastNumber = d.lastOrderNumber;
    fill(staff, d.staff);
    user = staff.where((s) => s.id == user?.id).firstOrNull;
    cart.clear();
    // A new shop needs one size before it can sell a drink.
    if (sizes.isEmpty) saveSize(null, label: 'Regular', ounces: CupSize.recipeOunces, extra: 0);
  }

  /// Everything in the shape the server sends it.
  ShopData get data => ShopData(
    ingredients: ingredients,
    menuItems: allItems,
    cupSizes: sizes,
    addOns: addOns,
    orders: orders,
    cashMoves: cashMoves,
    expenses: expenses,
    dailySales: pastSales,
    settings: settings,
    printer: printer,
    staff: staff,
    lastOrderNumber: _lastNumber,
    gcashQr: gcashQr,
  );

  void _send(String method, String path, Json? body, String label, {void Function(Json reply)? onReply}) =>
      outbox?.add(Change(method, path, body, label, onReply: onReply));

  void _sendItem(MenuItem m) => _send('PUT', '/menu-items/${m.id}', menuItemToJson(m), m.name);

  /// Stock is sent only when it was counted by hand; sales and deliveries
  /// change it on the server.
  void _sendIngredient(Ingredient i, {required bool stock}) =>
      _send('PUT', '/ingredients/${i.id}', ingredientToJson(i, stock: stock), i.name);

  void _sendSettings() => _send('PUT', '/settings', settingsToJson(settings, printer), 'Settings');

  @override
  void dispose() {
    _disposed = true;
    outbox?.close();
    api?.close();
    super.dispose();
  }

  final ingredients = <Ingredient>[
    Ingredient('beans', 'Espresso beans', 'g', stock: 2400, full: 5000, low: 800, unitCost: 95, color: const Color(0xFF3B2114), layer: Layer.shot, volume: 3),
    Ingredient('milk', 'Fresh milk', 'ml', stock: 7200, full: 12000, low: 3000, unitCost: 10, color: const Color(0xFFF3E9DA), layer: Layer.base),
    Ingredient('oat', 'Oat milk', 'ml', stock: 900, full: 4000, low: 1000, unitCost: 19, color: const Color(0xFFE6D5B8), layer: Layer.base),
    Ingredient('condensed', 'Condensed milk', 'ml', stock: 1500, full: 3000, low: 600, unitCost: 22, color: const Color(0xFFF2D9A0), layer: Layer.syrup, volume: 1.4),
    Ingredient('vanilla', 'Vanilla syrup', 'ml', stock: 620, full: 1500, low: 300, unitCost: 45, color: const Color(0xFFE3B768), layer: Layer.syrup, volume: 1.4),
    Ingredient('caramel', 'Caramel sauce', 'ml', stock: 280, full: 1500, low: 300, unitCost: 48, color: const Color(0xFFC2741F), layer: Layer.syrup, volume: 1.8),
    Ingredient('choco', 'Chocolate sauce', 'ml', stock: 840, full: 1500, low: 300, unitCost: 42, color: const Color(0xFF5A2E1C), layer: Layer.syrup, volume: 1.6),
    Ingredient('ube', 'Ube halaya', 'g', stock: 1100, full: 2000, low: 400, unitCost: 38, color: const Color(0xFF7A4FA3), layer: Layer.syrup, volume: 1.6),
    Ingredient('strawberry', 'Strawberry puree', 'ml', stock: 700, full: 1500, low: 300, unitCost: 40, color: const Color(0xFFD9485A), layer: Layer.syrup, volume: 1.5),
    Ingredient('matcha', 'Matcha powder', 'g', stock: 3, full: 250, low: 50, unitCost: 650, color: const Color(0xFF7FA650), layer: Layer.shot, volume: 14),
    Ingredient('water', 'Filtered water', 'ml', stock: 18000, full: 20000, low: 4000, unitCost: 0.5, color: const Color(0xFF6E4327), layer: Layer.base),
    Ingredient('ice', 'Ice', 'g', stock: 6500, full: 10000, low: 2500, unitCost: 1, color: const Color(0xFFCFE3EA)),
    Ingredient('cup12', 'Cup and lid, 12 oz', 'pcs', stock: 140, full: 300, low: 60, unitCost: 550, color: const Color(0xFFB9C4BE)),
    Ingredient('cup16', 'Cup and lid, 16 oz', 'pcs', stock: 48, full: 300, low: 60, unitCost: 650, color: const Color(0xFF93A29A)),
    Ingredient('ensaymada', 'Ensaymada', 'pcs', stock: 14, full: 24, low: 6, unitCost: 3800, color: const Color(0xFFE9C46A)),
    Ingredient('croissant', 'Butter croissant', 'pcs', stock: 9, full: 20, low: 5, unitCost: 4800, color: const Color(0xFFD69A4A)),
    Ingredient('cookie', 'Choco chip cookie', 'pcs', stock: 22, full: 40, low: 10, unitCost: 2600, color: const Color(0xFFA9713C)),
    Ingredient('banana', 'Banana bread slice', 'pcs', stock: 4, full: 16, low: 5, unitCost: 3200, color: const Color(0xFFC99A4B)),
  ];

  /// Includes items removed from the menu. Screens use [menu].
  final allItems = <MenuItem>[
    MenuItem('americano', 'Americano', Category.hot, 11000, [RecipeLine('beans', 18), RecipeLine('water', 200)]),
    MenuItem('latte', 'Cafe Latte', Category.hot, 14000, [RecipeLine('beans', 18), RecipeLine('milk', 210)]),
    MenuItem('cappuccino', 'Cappuccino', Category.hot, 13500, [RecipeLine('beans', 18), RecipeLine('milk', 150)]),
    MenuItem('spanish', 'Spanish Latte', Category.hot, 15000, [RecipeLine('beans', 18), RecipeLine('milk', 170), RecipeLine('condensed', 30)]),
    MenuItem('macchiato', 'Caramel Macchiato', Category.hot, 16500, [RecipeLine('beans', 18), RecipeLine('milk', 180), RecipeLine('vanilla', 10), RecipeLine('caramel', 15)]),
    MenuItem('mocha', 'Cafe Mocha', Category.hot, 16000, [RecipeLine('beans', 18), RecipeLine('milk', 180), RecipeLine('choco', 30)]),
    MenuItem('iamericano', 'Iced Americano', Category.iced, 12000, [RecipeLine('beans', 18), RecipeLine('water', 160), RecipeLine('ice', 120)], iced: true),
    MenuItem('ispanish', 'Iced Spanish Latte', Category.iced, 16000, [RecipeLine('beans', 18), RecipeLine('milk', 150), RecipeLine('condensed', 35), RecipeLine('ice', 120)], iced: true),
    MenuItem('iube', 'Iced Ube Latte', Category.iced, 17500, [RecipeLine('beans', 18), RecipeLine('milk', 140), RecipeLine('ube', 35), RecipeLine('ice', 120)], iced: true),
    MenuItem('icaramel', 'Iced Caramel Latte', Category.iced, 17000, [RecipeLine('beans', 18), RecipeLine('milk', 150), RecipeLine('caramel', 25), RecipeLine('ice', 120)], iced: true),
    MenuItem('matcha', 'Iced Matcha Latte', Category.other, 17000, [RecipeLine('matcha', 4), RecipeLine('milk', 170), RecipeLine('vanilla', 15), RecipeLine('ice', 120)], iced: true),
    MenuItem('strawberry', 'Strawberry Milk', Category.other, 15000, [RecipeLine('strawberry', 45), RecipeLine('milk', 180), RecipeLine('ice', 120)], iced: true),
    MenuItem('hotchoco', 'Hot Chocolate', Category.other, 13000, [RecipeLine('choco', 45), RecipeLine('milk', 200)]),
    MenuItem('ensaymada', 'Ensaymada', Category.pastry, 7500, [RecipeLine('ensaymada', 1)], icon: Icons.donut_large),
    MenuItem('croissant', 'Butter Croissant', Category.pastry, 9500, [RecipeLine('croissant', 1)], icon: Icons.bakery_dining),
    MenuItem('cookie', 'Choco Chip Cookie', Category.pastry, 6500, [RecipeLine('cookie', 1)], icon: Icons.cookie),
    MenuItem('banana', 'Banana Bread', Category.pastry, 8000, [RecipeLine('banana', 1)], icon: Icons.breakfast_dining),
  ];

  List<MenuItem> get menu => [for (final m in allItems) if (!m.removed) m];

  final addOns = <AddOn>[
    const AddOn('Extra shot', 3000, 'beans', 9, id: 'shot'),
    const AddOn('Oat milk', 4000, 'oat', 60, id: 'oat'),
    const AddOn('Vanilla', 2000, 'vanilla', 10, id: 'vanilla'),
    const AddOn('Caramel', 2000, 'caramel', 10, id: 'caramel'),
  ];

  final cart = <OrderLine>[];

  /// Who the current order is for; may be empty. Set while typing.
  String customer = '';

  final orders = <Order>[];
  final cashMoves = <CashMove>[];
  var printer = PrinterSettings();
  var settings = ShopSettings();

  /// Shown at payment for the customer to scan. A PNG picture, or null.
  Uint8List? gcashQr;

  /// Smallest first, never empty.
  final sizes = <CupSize>[CupSize.regular, CupSize.large];

  /// The size sold at the menu price, or the smallest when every size differs.
  CupSize get baseSize => sizes.where((s) => s.extra == 0).firstOrNull ?? sizes.first;

  /// Newest first.
  final expenses = <Expense>[];

  /// Sales in centavos per menu item for days before today, after discounts.
  final pastSales = <DateTime, Map<String, int>>{};

  /// Past orders can name an ingredient that has since been removed.
  Ingredient ingredient(String id) =>
      ingredients.where((i) => i.id == id).firstOrNull ??
      Ingredient(id, 'Removed ingredient', '', stock: 0, full: 1, low: 0, unitCost: 0, color: const Color(0xFFA6B3AC));

  // Stock

  List<Ingredient> missing(Iterable<OrderLine> lines) {
    final need = <String, double>{};
    for (final l in lines) {
      l.needs.forEach((id, n) => need[id] = (need[id] ?? 0) + n);
    }
    return [
      for (final e in need.entries)
        if (ingredient(e.key).stock + crumb < e.value) ingredient(e.key),
    ];
  }

  /// The size to offer first for [item]: the usual one, or another when its cup
  /// or an ingredient has run out. Null when no size can be made.
  CupSize? sizeToSell(MenuItem item, {bool withCart = false}) {
    for (final s in item.isDrink ? [baseSize, ...sizes] : [baseSize]) {
      if (missing([if (withCart) ...cart, OrderLine(item, size: s)]).isEmpty) return s;
    }
    return null;
  }

  bool canSell(MenuItem item) => item.recipe.isNotEmpty && sizeToSell(item) != null;

  /// Ingredients and cups that something on the menu needs.
  Set<Ingredient> get _needed => {
    for (final m in menu)
      for (final r in m.recipe) ingredient(r.ingredientId),
    for (final s in sizes) ingredient(s.cupId),
    for (final a in addOns) ingredient(a.ingredientId),
  };

  List<Ingredient> get withoutStock => [for (final i in _needed) if (i.stock <= 0) i];

  /// Their menu items look more profitable than they are.
  List<Ingredient> get withoutCost => [for (final i in _needed) if (i.unitCost <= 0) i];

  /// The menu item someone came to the Stock screen to fix.
  MenuItem? restockingFor;

  void restockFor(MenuItem? item) {
    if (restockingFor == item) return;
    restockingFor = item;
    notifyListeners();
  }

  /// How much more of each ingredient one regular serving of [item] needs.
  Map<Ingredient, double> shortFor(MenuItem item) => {
    for (final e in OrderLine(item, size: baseSize).needs.entries)
      if (ingredient(e.key).stock + crumb < e.value) ingredient(e.key): e.value - ingredient(e.key).stock,
  };

  /// What would run short if [line] joined the current cart.
  List<Ingredient> missingWithCart(OrderLine line) => missing([...cart, line]);

  /// How many servings current stock can make, in the size that gives the most.
  int servingsLeft(MenuItem item) {
    if (item.recipe.isEmpty) return 0;
    int of(CupSize s) => OrderLine(
      item,
      size: s,
    ).needs.entries.map((e) => (ingredient(e.key).stock + crumb) ~/ e.value).fold(9999, math.min);
    return item.isDrink ? sizes.map(of).fold(0, math.max) : of(baseSize);
  }

  double costOf(MenuItem item) => OrderLine(item, size: baseSize).needs.entries.fold(
    0,
    (s, e) => s + ingredient(e.key).unitCost * e.value,
  );

  /// Adds stock and records what was paid as an expense. The price paid becomes
  /// the ingredient's cost, so recipe costs follow the latest purchase.
  /// Without [paid], the last known cost is used.
  void restock(Ingredient i, double amount, {int? paid, bool fromVault = false}) {
    i.stock = tidy(i.stock + amount);
    i.full = math.max(i.full, i.stock);
    if (paid != null && paid > 0) i.unitCost = paid / amount;
    final expense = Expense(
      ExpenseCategory.ingredients,
      'Restocked ${i.name.toLowerCase()}, ${qty(amount)} ${i.unit}',
      paid ?? (i.unitCost * amount).round(),
      DateTime.now(),
      fromVault: fromVault,
      by: _user,
    );
    _record(expense);
    _send('POST', '/restocks', {
      'id': expense.id,
      'ingredientId': i.id,
      'amount': amount,
      'unitCost': i.unitCost,
      'expense': expenseToJson(expense),
    }, expense.label);
    notifyListeners();
  }

  void setRecipeAmount(MenuItem item, RecipeLine line, double amount) {
    if (amount <= 0) {
      item.recipe.remove(line);
    } else {
      line.amount = amount;
    }
    _sendItem(item);
    notifyListeners();
  }

  /// Adds a menu item when [item] is null, otherwise updates it.
  MenuItem saveItem(
    MenuItem? item, {
    required String name,
    required int price,
    required Category category,
    required bool iced,
    MenuItem? copyFrom,
  }) {
    if (item == null) {
      item = MenuItem(newId(), name, category, price, [
        for (final r in copyFrom?.recipe ?? const <RecipeLine>[]) RecipeLine(r.ingredientId, r.amount),
      ], iced: iced);
      allItems.add(item);
    } else {
      item
        ..name = name
        ..price = price
        ..category = category
        ..iced = iced;
    }
    _sendItem(item);
    notifyListeners();
    return item;
  }

  void removeItem(MenuItem item) {
    item.removed = true;
    cart.removeWhere((l) => l.item == item);
    _sendItem(item);
    notifyListeners();
  }

  /// Adds an ingredient when [old] is null, otherwise updates it.
  Ingredient saveIngredient(
    Ingredient? old, {
    required String name,
    required String unit,
    required double stock,
    required double low,
    required double unitCost,
    required Color color,
    required Layer layer,
  }) {
    // Syrups look too thin at true scale; dry coffee or tea brews into more liquid.
    final volume = layer == Layer.syrup ? 1.5 : (layer == Layer.shot && unit == 'g' ? 3.0 : 1.0);
    final full = math.max(1.0, math.max(stock, low * 4));
    final counted = old == null || old.stock != stock;
    if (old == null) {
      old = Ingredient(newId(), name, unit,
          stock: stock, full: full, low: low, unitCost: unitCost, color: color, layer: layer, volume: volume);
      ingredients.add(old);
    } else {
      if (layer != old.layer) old.volume = volume;
      old
        ..name = name
        ..stock = stock
        ..full = math.max(old.full, full)
        ..low = low
        ..unitCost = unitCost
        ..color = color
        ..layer = layer;
    }
    _sendIngredient(old, stock: counted);
    notifyListeners();
    return old;
  }

  /// Why [i] cannot be removed, or null when it can.
  String? removalBlock(Ingredient i) {
    if (i.isCup) return 'This cup belongs to a size. Remove the size in Settings, under Ordering.';
    final used = [
      for (final m in menu)
        if (m.recipe.any((r) => r.ingredientId == i.id)) m.name,
      for (final a in addOns)
        if (a.ingredientId == i.id) '${a.name} add-on',
    ];
    if (used.isEmpty) return null;
    final more = used.length > 3 ? ' and ${used.length - 3} more' : '';
    return 'Cannot be removed while used in ${used.take(3).join(', ')}$more.';
  }

  void removeIngredient(Ingredient i) {
    if (removalBlock(i) != null) return;
    for (final m in allItems.where((m) => m.recipe.any((r) => r.ingredientId == i.id))) {
      m.recipe.removeWhere((r) => r.ingredientId == i.id);
      _sendItem(m);
    }
    ingredients.remove(i);
    _send('DELETE', '/ingredients/${i.id}', null, i.name);
    notifyListeners();
  }

  /// Makes the recipe use exactly [ids]. Amounts already set are kept.
  void setRecipeIngredients(MenuItem item, List<String> ids) {
    item.recipe.removeWhere((r) => !ids.contains(r.ingredientId));
    for (final id in ids) {
      if (item.recipe.every((r) => r.ingredientId != id)) {
        item.recipe.add(RecipeLine(id, _usualAmount(id, item)));
      }
    }
    _sendItem(item);
    notifyListeners();
  }

  /// The middle amount other recipes use, or a typical one for its kind.
  double _usualAmount(String id, MenuItem except) {
    final used = [
      for (final m in menu)
        if (m != except)
          for (final r in m.recipe)
            if (r.ingredientId == id) r.amount,
    ]..sort();
    if (used.isNotEmpty) return used[used.length ~/ 2];
    final i = ingredient(id);
    if (i.unit == 'pcs') return 1;
    return switch (i.layer) {
      Layer.base => 150,
      Layer.syrup => 20,
      Layer.shot => i.unit == 'g' ? 5 : 30,
      Layer.none => 10,
    };
  }

  // Cart

  int get cartTotal => cart.fold(0, (s, l) => s + l.total);
  int get cartCount => cart.fold(0, (s, l) => s + l.quantity);

  /// Returns false when there is not enough stock.
  bool addToCart(OrderLine line) {
    if (missingWithCart(line).isNotEmpty) return false;
    final same = cart.where((l) => l.sameAs(line)).firstOrNull;
    if (same == null) {
      cart.add(line);
    } else {
      same.quantity += line.quantity;
    }
    notifyListeners();
    return true;
  }

  void decrease(OrderLine line) {
    line.quantity--;
    if (line.quantity <= 0) cart.remove(line);
    notifyListeners();
  }

  bool increase(OrderLine line) {
    line.quantity++;
    final ok = missing(cart).isEmpty;
    if (!ok) line.quantity--;
    notifyListeners();
    return ok;
  }

  void clearCart() {
    cart.clear();
    customer = '';
    notifyListeners();
  }

  int _lastNumber = 0;

  /// Sends the cart to the barista, unpaid, and takes its ingredients from stock.
  Order placeOrder({String? customer}) {
    final order = Order(
      number: ++_lastNumber,
      lines: List.of(cart),
      time: DateTime.now(),
      customer: (customer ?? this.customer).trim(),
      cashier: _user,
    );
    final used = order.taken = order.needs;
    used.forEach(_useStock);
    orders.insert(0, order);
    cart.clear();
    this.customer = '';
    _send('POST', '/orders', orderToJson(order), 'Order #${order.number}', onReply: (reply) {
      if (reply['number'] case final int number when number != order.number) _renumber(order, number);
    });
    notifyListeners();
    return order;
  }

  void _useStock(String id, double amount) {
    final i = ingredient(id);
    i.stock = tidy(i.stock - amount);
  }

  void _renumber(Order o, int number) {
    _lastNumber = math.max(_lastNumber, number);
    o.number = number;
    final at = cashMoves.indexWhere((m) => m.id == o.id);
    if (at >= 0) cashMoves[at] = _saleMove(o);
  }

  CashMove _saleMove(Order o) =>
      CashMove('Order #${o.number}', o.total, o.paidAt!, id: o.id, kind: CashKind.sale);

  void payOrder(Order o, {required PayMethod method, required int discount, required int tendered, DateTime? at}) {
    if (o.isPaid || o.isVoid) return;
    o
      ..paidAt = at ?? DateTime.now()
      ..method = method
      ..discount = discount
      ..tendered = tendered;
    if (method == PayMethod.cash) {
      cashMoves.insert(0, _saleMove(o));
    }
    _send('POST', '/orders/${o.id}/payment', paymentToJson(o), 'Payment for #${o.number}');
    notifyListeners();
  }

  List<Order> get unpaidOrders => [for (final o in orders) if (o.isUnpaid) o];

  /// The cash that has to come out of the vault when [o] is voided. Cash that
  /// was recorded is always taken out again; for GCash and card only when the
  /// customer gets it back [inCash].
  int refundFor(Order o, {bool inCash = false}) =>
      o.isPaid && (inCash || o.method == PayMethod.cash) ? o.total : 0;

  /// Cancels an order for good. It stays on record, but no longer counts as a
  /// sale. With [putBack] its ingredients return to stock.
  void voidOrder(Order o, {required Staff by, required String reason, bool putBack = false, bool inCash = false}) {
    if (o.isVoid) return;
    final refund = refundFor(o, inCash: inCash);
    final past = o.isPaid ? pastSales[_dayOf(o.paidAt!)] : null;
    if (past != null) o.sold.forEach((id, amount) => past[id] = (past[id] ?? 0) - amount);
    final v = o.voided = OrderVoid(time: DateTime.now(), by: by.name, reason: reason, refund: refund);
    // One found in Past orders stays here too, so it cannot be refunded again
    // when this is not saved yet.
    if (orders.every((x) => x.id != o.id)) orders.add(o);
    final back = putBack ? o.taken ?? o.needs : const <String, double>{};
    back.forEach((id, n) => _useStock(id, -n));
    if (refund != 0) {
      cashMoves.insert(
        0,
        CashMove('Refund for order #${o.number}', -refund, v.time, id: 'void-${o.id}', kind: CashKind.sale, by: by.name),
      );
    }
    _send('POST', '/orders/${o.id}/void', {...voidToJson(v), 'stockBack': back}, 'Void of #${o.number}');
    notifyListeners();
  }

  /// Orders placed or paid on [day], newest first.
  Future<List<Order>> ordersOn(DateTime day) async {
    final from = _dayOf(day), to = DateTime(day.year, day.month, day.day + 1);
    // The ones in memory first: they also have changes that are still on their way.
    final here = {
      for (final o in orders)
        if (_within(o.time, from, to) || (o.isPaid && _within(o.paidAt!, from, to))) o.id: o,
    };
    final items = {for (final m in allItems) m.id: m};
    final saved = api == null ? const <Json>[] : await api!.orders(from, to);
    return [
      ...here.values,
      for (final j in saved)
        if (!here.containsKey(j['id'])) orderFromJson(j, items),
    ]..sort((a, b) => b.number.compareTo(a.number));
  }

  void advance(Order o) {
    final next = math.min(o.status.index + 1, OrderStatus.values.length - 1);
    o.status = OrderStatus.values[next];
    _send('PUT', '/orders/${o.id}/status', {'status': o.status.name}, 'Order #${o.number}');
    notifyListeners();
  }

  // Cash

  int get cashExpected => cashMoves.fold(0, (s, m) => s + m.amount);
  int get cashSales =>
      cashMoves.where((m) => m.kind == CashKind.sale).fold(0, (s, m) => s + m.amount);

  /// What was in the vault when the day started.
  int get openingCash =>
      cashMoves.where((m) => m.kind == CashKind.opening).fold(0, (s, m) => s + m.amount);

  /// True once someone has started the day. Every day has one opening move, the
  /// cash left from the day before; starting the day adds a second.
  bool get dayStarted => cashMoves.where((m) => m.kind == CashKind.opening).length > 1;

  /// Puts [added] in the vault, on top of what was left from the day before.
  void startDay(int added) {
    if (dayStarted) return;
    moveCash('Start day${_by()}', added, kind: CashKind.opening);
  }

  String get _user => user?.name ?? '';
  String _by() => user == null ? '' : ' by $_user';

  void moveCash(String label, int amount, {CashKind kind = CashKind.other}) {
    final move = CashMove(label, amount, DateTime.now(), kind: kind, by: kind == CashKind.other ? _user : '');
    cashMoves.insert(0, move);
    _send('POST', '/cash-moves', cashMoveToJson(move), label);
    notifyListeners();
  }

  /// Records that [counted] is really in the vault. Any difference becomes a
  /// cash move, so the total, and tomorrow's opening cash, match the real cash.
  void saveCount(int counted) {
    moveCash('Cash count${_by()}: ${peso(counted)}', counted - cashExpected, kind: CashKind.count);
  }

  /// The vault on each of the last [days] days and today, newest first. Days
  /// without any cash moves, such as when closed, are left out.
  Future<List<CashDay>> cashHistory(int days) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final from = DateTime(now.year, now.month, now.day - days);
    final (before, past) = api == null ? _sampleCash(today) : await api!.cashHistory(from, today);
    final byDay = <DateTime, List<CashMove>>{};
    for (final m in past.toList()..sort((a, b) => a.time.compareTo(b.time))) {
      byDay.putIfAbsent(DateTime(m.time.year, m.time.month, m.time.day), () => []).add(m);
    }
    var left = before;
    final out = <CashDay>[];
    byDay.forEach((day, moves) {
      out.add(CashDay(day, [CashMove('Left from the last day', left, day, kind: CashKind.opening), ...moves]));
      left = out.last.closing;
    });
    // Today already starts with what was left.
    out.add(CashDay(today, cashMoves.reversed.toList()));
    return out.reversed.toList();
  }

  (int, List<CashMove>) _sampleCash(DateTime today) {
    if (pastSales.isEmpty) return (0, const []);
    CashMove at(int day, int hour, String label, int amount, CashKind kind) =>
        CashMove(label, amount, DateTime(today.year, today.month, today.day - day, hour), kind: kind);
    return (200000, [
      at(3, 12, 'Order #1012', 310000, CashKind.sale),
      at(3, 20, 'Bank deposit', -310000, CashKind.other),
      at(2, 8, 'Start day by Marvin', 50000, CashKind.opening),
      at(2, 12, 'Order #1024', 390000, CashKind.sale),
      at(2, 20, 'Cash count by Marvin: ₱6,300.00', -10000, CashKind.count),
      at(2, 21, 'Bank deposit', -430000, CashKind.other),
      at(1, 12, 'Order #1033', 420000, CashKind.sale),
      at(1, 20, 'Cash count by Mabot: ₱6,200.00', 0, CashKind.count),
      at(1, 21, 'Bank deposit', -420000, CashKind.other),
    ]);
  }

  void addExpense(ExpenseCategory category, String label, int amount, {bool fromVault = false}) {
    final expense = Expense(category, label, amount, DateTime.now(), fromVault: fromVault, by: _user);
    _record(expense);
    _send('POST', '/expenses', expenseToJson(expense), label);
    notifyListeners();
  }

  void _record(Expense e) {
    expenses.insert(0, e);
    if (e.fromVault) cashMoves.insert(0, _expenseMove(e));
  }

  CashMove _expenseMove(Expense e) =>
      CashMove(e.label, -e.amount, e.time, id: e.id, kind: CashKind.expense, by: e.by);

  /// Where today's vault still has [e], or -1. Once the cash was counted the
  /// total follows the real cash, so correcting the expense must not move it.
  int _moveOf(Expense e) {
    final at = e.fromVault ? cashMoves.indexWhere((m) => m.id == e.id) : -1;
    return cashMoves.take(math.max(at, 0)).any((m) => m.kind == CashKind.count) ? -1 : at;
  }

  /// True when correcting or removing [e] also changes the vault total.
  bool changesVault(Expense e) => _moveOf(e) >= 0;

  /// Corrects an expense. When it was paid stays the same.
  void editExpense(Expense old, {required ExpenseCategory category, required String label, required int amount}) {
    final at = expenses.indexOf(old);
    if (at < 0) return;
    final moved = _moveOf(old);
    final e = Expense(category, label, amount, old.time, id: old.id, fromVault: old.fromVault, by: old.by);
    expenses[at] = e;
    _send('PUT', '/expenses/${e.id}', expenseToJson(e), label);
    if (moved >= 0) {
      final move = cashMoves[moved] = _expenseMove(e);
      _send('PUT', '/cash-moves/${move.id}', cashMoveToJson(move), label);
    }
    notifyListeners();
  }

  void removeExpense(Expense e) {
    final moved = _moveOf(e);
    if (!expenses.remove(e)) return;
    _send('DELETE', '/expenses/${e.id}', null, e.label);
    if (moved >= 0) {
      cashMoves.removeAt(moved);
      _send('DELETE', '/cash-moves/${e.id}', null, e.label);
    }
    notifyListeners();
  }

  // Analytics

  static bool _within(DateTime t, DateTime start, DateTime end) => !t.isBefore(start) && t.isBefore(end);
  static DateTime _dayOf(DateTime t) => DateTime(t.year, t.month, t.day);

  /// Orders paid in this time that [pastSales] does not have yet. One paid on
  /// an earlier day stays in [orders] until it is served, but is counted there.
  Iterable<Order> _newSales(DateTime start, DateTime end) =>
      orders.where((o) => o.isSale && _within(o.paidAt!, start, end) && !pastSales.containsKey(_dayOf(o.paidAt!)));

  int salesBetween(DateTime start, DateTime end) {
    var sum = 0;
    pastSales.forEach((day, items) {
      if (_within(day, start, end)) items.forEach((_, amount) => sum += amount);
    });
    return _newSales(start, end).fold(sum, (s, o) => s + o.total);
  }

  int expensesBetween(DateTime start, DateTime end) =>
      expenses.where((e) => e.isWithin(start, end)).fold(0, (s, e) => s + e.amount);

  List<(ExpenseCategory, int)> expensesByCategory(DateTime start, DateTime end) {
    final sums = <ExpenseCategory, int>{};
    for (final e in expenses.where((e) => e.isWithin(start, end))) {
      sums[e.category] = (sums[e.category] ?? 0) + e.amount;
    }
    return [for (final e in sums.entries) (e.key, e.value)]..sort((a, b) => b.$2.compareTo(a.$2));
  }

  /// Menu items by sales, after discounts.
  List<(MenuItem, int)> topSellers(DateTime start, DateTime end) {
    final sums = {for (final m in allItems) m.id: 0};
    pastSales.forEach((day, items) {
      if (_within(day, start, end)) items.forEach((id, amount) => sums[id] = (sums[id] ?? 0) + amount);
    });
    for (final o in _newSales(start, end)) {
      o.sold.forEach((id, amount) => sums[id] = (sums[id] ?? 0) + amount);
    }
    return [for (final m in allItems) (m, sums[m.id]!)]..sort((a, b) => b.$2.compareTo(a.$2));
  }

  /// Groups ending today, oldest first.
  List<Bucket> buckets(Period period) {
    final now = DateTime.now();
    DateTime day(int offset) => DateTime(now.year, now.month, now.day + offset);
    Bucket make(String label, String full, DateTime start, DateTime end) =>
        Bucket(label, full, start, end, salesBetween(start, end), expensesBetween(start, end));
    return switch (period) {
      Period.days => [
        for (var i = 6; i >= 0; i--)
          make(i == 0 ? 'Today' : weekdayName(day(-i)), '${weekdayName(day(-i))}, ${shortDate(day(-i))}', day(-i), day(1 - i)),
      ],
      Period.weeks => [
        for (var w = 3; w >= 0; w--)
          make(shortDate(day(-w * 7 - 6)), '${shortDate(day(-w * 7 - 6))} to ${shortDate(day(-w * 7))}', day(-w * 7 - 6), day(-w * 7 + 1)),
      ],
      Period.months => [
        for (var m = 5; m >= 0; m--)
          () {
            final start = DateTime(now.year, now.month - m);
            return make(monthName(start), '${monthName(start)} ${start.year}', start, m == 0 ? day(1) : DateTime(now.year, now.month - m + 1));
          }(),
      ],
    };
  }

  /// Keeps the shop's GCash QR, a PNG picture, or takes it away.
  void setGcashQr(Uint8List? png) {
    gcashQr = png;
    const path = '/files/gcash-qr';
    png == null
        ? _send('DELETE', path, null, 'GCash QR')
        : _send('PUT', path, {'id': 'gcash-qr', 'data': base64Encode(png)}, 'GCash QR');
    notifyListeners();
  }

  void updateSettings(void Function(ShopSettings s) change) {
    change(settings);
    _sendSettings();
    notifyListeners();
  }

  /// Adds a size when [old] is null, together with its cup in stock.
  void saveSize(
    CupSize? old, {
    required String label,
    required double ounces,
    required int extra,
    double cups = 0,
    double cupCost = 0,
  }) {
    final String cupId;
    if (old == null) {
      cupId = 'cup-${newId()}';
      final at = ingredients.lastIndexWhere((i) => i.isCup) + 1;
      final cup = Ingredient(cupId, 'Cup and lid, ${qty(ounces)} oz', 'pcs',
          stock: cups, full: math.max(cups, 100), low: 20, unitCost: cupCost, color: const Color(0xFFA6B3AC));
      ingredients.insert(at, cup);
      _sendIngredient(cup, stock: true);
    } else {
      cupId = old.cupId;
      final cup = ingredient(cupId);
      if (old.ounces != ounces && cup.name == 'Cup and lid, ${old.volume}') {
        cup.name = 'Cup and lid, ${qty(ounces)} oz';
        _sendIngredient(cup, stock: false);
      }
      sizes.remove(old);
    }
    final size = CupSize(label, ounces, extra, cupId);
    sizes
      ..add(size)
      ..sort((a, b) => a.ounces.compareTo(b.ounces));
    _send('PUT', '/cup-sizes/$cupId', cupSizeToJson(size), '$label size');
    notifyListeners();
  }

  /// Also drops its cup from stock and any cart lines in that size.
  void removeSize(CupSize size) {
    if (sizes.length == 1) return;
    sizes.remove(size);
    cart.removeWhere((l) => l.isDrink && l.size.cupId == size.cupId);
    ingredients.removeWhere((i) => i.id == size.cupId);
    _send('DELETE', '/cup-sizes/${size.cupId}', null, '${size.label} size');
    _send('DELETE', '/ingredients/${size.cupId}', null, '${size.label} cups');
    notifyListeners();
  }

  /// Replaces [old] with [next]. A null [old] adds, a null [next] removes.
  void saveAddOn(AddOn? old, AddOn? next) {
    final at = old == null ? addOns.length : addOns.indexOf(old);
    if (old != null) addOns.removeAt(at);
    if (next != null) {
      final saved = AddOn(next.name, next.price, next.ingredientId, next.amount, id: old?.id ?? newId());
      addOns.insert(at, saved);
      _send('PUT', '/add-ons/${saved.id}', addOnToJson(saved), saved.name);
    } else if (old != null) {
      _send('DELETE', '/add-ons/${old.id}', null, old.name);
    }
    notifyListeners();
  }

  void updatePrinter(void Function(PrinterSettings p) change) {
    change(printer);
    _sendSettings();
    notifyListeners();
  }

  // Printing. The MC405 drawer opens through the printer's cable, so it needs
  // the printer too.

  /// Null where the app cannot print, such as the web preview.
  final PrinterLink? link;

  /// The printer chosen on this tablet. It can still be off or out of reach.
  PrinterDevice? device;

  Future<void> _loadDevice() async {
    try {
      device = await link?.chosen() ?? device;
    } on PrinterException {
      return; // Stays unchosen; Settings says so.
    }
    _changed();
  }

  Future<void> chooseDevice(PrinterDevice d) async {
    await link!.choose(d);
    device = d;
    _changed();
  }

  /// These throw [PrinterException] with the reason when it did not work.
  Future<void> printReceipt(Order o) => _print(receiptBytes(o, printer));
  Future<void> printTest() => _print(testBytes(printer));
  Future<void> openDrawer() => _print(Uint8List.fromList(drawerKick));

  /// After a payment: the drawer first, since the change is waiting on it.
  Future<void> openDrawerAndPrint(Order o) =>
      _print(Uint8List.fromList([...drawerKick, ...receiptBytes(o, printer)]));

  Future<void> _print(Uint8List bytes) async {
    final d = device;
    if (link == null || d == null) throw const PrinterException('No printer is set up on this device.');
    await link!.send(d, bytes);
  }

  // Staff

  final staff = <Staff>[];

  /// Who is using the tablet. Null shows the login screen.
  Staff? user;

  bool get isOwner => user?.role == Role.owner;

  int _wrongPins = 0;
  DateTime? _lockedUntil;

  /// Seconds left before another PIN may be tried.
  int get lockedFor {
    final left = _lockedUntil?.difference(DateTime.now()).inMilliseconds ?? 0;
    return left <= 0 ? 0 : (left / 1000).ceil();
  }

  bool _allow(bool right) {
    if (right) {
      _wrongPins = 0;
    } else if (++_wrongPins >= 5) {
      _wrongPins = 0;
      _lockedUntil = DateTime.now().add(const Duration(seconds: 30));
    }
    return right;
  }

  /// The owner whose PIN this is, or null. For what only an owner may allow
  /// while someone else is logged in.
  Staff? ownerWith(String pin) {
    if (lockedFor > 0) return null;
    final owner = staff.where((s) => s.role == Role.owner && s.checks(pin)).firstOrNull;
    return _allow(owner != null) ? owner : null;
  }

  DateTime? _lastTouch;

  /// Someone is using the tablet.
  void touched() => _lastTouch = clock();

  /// True when the tablet was left alone long enough to lock it.
  bool get leftAlone {
    final since = _lastTouch;
    return user != null &&
        settings.lockMinutes > 0 &&
        since != null &&
        clock().difference(since).inMinutes >= settings.lockMinutes;
  }

  bool logIn(Staff s, String pin) {
    if (lockedFor > 0 || !_allow(s.checks(pin))) return false;
    user = s;
    touched();
    notifyListeners();
    return true;
  }

  void logOut() {
    user = null;
    notifyListeners();
  }

  bool checkRecovery(Staff s, String code) => lockedFor == 0 && _allow(s.recovers(code));

  /// Adds someone when [old] is null. A null [pin] keeps the old one.
  Staff saveStaff(Staff? old, {required String name, required Role role, String? pin, String? recoveryCode}) {
    final salt = old?.salt ?? newId();
    final saved = Staff(
      old?.id ?? newId(),
      name,
      role,
      salt: salt,
      pinHash: pin == null ? old!.pinHash : Staff.hash(pin, salt),
      recoveryHash: recoveryCode == null ? old?.recoveryHash : Staff.hash(recoveryCode, salt),
    );
    if (old == null) {
      staff.add(saved);
    } else {
      staff[staff.indexWhere((s) => s.id == old.id)] = saved;
    }
    if (user?.id == saved.id) user = saved;
    _send('PUT', '/staff/${saved.id}', staffToJson(saved), saved.name);
    notifyListeners();
    return saved;
  }

  /// The shop always keeps an owner, so someone can open the settings.
  bool isLastOwner(Staff s) => s.role == Role.owner && staff.where((o) => o.role == Role.owner).length == 1;

  void removeStaff(Staff s) {
    if (isLastOwner(s) || s.id == user?.id) return;
    staff.removeWhere((o) => o.id == s.id);
    _send('DELETE', '/staff/${s.id}', null, s.name);
    notifyListeners();
  }

  // Sample data

  /// What a new shop starts with: the menu as a guide, but no made-up people,
  /// sales, stock or costs.
  void clearSamples() {
    for (final list in [staff, orders, cashMoves, expenses, cart]) {
      list.clear();
    }
    pastSales.clear();
    _lastNumber = 0;
    user = null;
    for (final i in ingredients) {
      i
        ..stock = 0
        ..unitCost = 0;
    }
    notifyListeners();
  }

  void _seed() {
    staff.addAll([
      Staff('owner', 'Mabot', Role.owner, salt: 'owner', pinHash: Staff.hash('1234', 'owner')),
      Staff('cashier', 'Marvin', Role.cashier, salt: 'cashier', pinHash: Staff.hash('1111', 'cashier')),
    ]);
    final now = DateTime.now();
    DateTime ago(int m) => now.subtract(Duration(minutes: m));
    MenuItem m(String id) => menu.firstWhere((i) => i.id == id);
    _seedHistory(now);
    cashMoves.add(CashMove('Left from the last day', 200000, ago(190), kind: CashKind.opening));
    void seed(int number, int minutes, List<OrderLine> lines, OrderStatus status, {String customer = '', PayMethod? method, int tendered = 0}) {
      final order = Order(number: number, lines: lines, time: ago(minutes), customer: customer, status: status);
      orders.insert(0, order);
      _lastNumber = number;
      if (method != null) payOrder(order, method: method, discount: 0, tendered: tendered, at: order.time);
    }

    seed(1041, 52, [OrderLine(m('latte'), quantity: 2), OrderLine(m('croissant'))], OrderStatus.done, customer: 'Liza', method: PayMethod.cash, tendered: 50000);
    seed(1042, 31, [OrderLine(m('iube'), size: CupSize.large)], OrderStatus.done, method: PayMethod.gcash, tendered: 20000);
    _record(Expense(ExpenseCategory.ingredients, 'Bought ice', 15000, ago(24), fromVault: true));
    seed(1043, 9, [OrderLine(m('americano')), OrderLine(m('ensaymada'), quantity: 2)], OrderStatus.ready, customer: 'Ate Grace');
    seed(1044, 3, [OrderLine(m('ispanish'), sweetness: 50), OrderLine(m('mocha'), size: CupSize.large, addOns: [addOns[0]])], OrderStatus.preparing, customer: 'Mark', method: PayMethod.cash, tendered: 40000);
  }

  /// Made-up but steady history so the analytics screen has something to show.
  void _seedHistory(DateTime now) {
    final random = math.Random(7);
    const popular = {'latte': 9, 'ispanish': 11, 'iube': 8, 'icaramel': 7, 'spanish': 6, 'americano': 5, 'croissant': 5};
    final today = DateTime(now.year, now.month, now.day);
    final first = DateTime(now.year, now.month - 5);
    void spend(ExpenseCategory c, String label, int pesos, DateTime day) =>
        expenses.insert(0, Expense(c, label, pesos * 100, day.add(const Duration(hours: 9))));

    for (var d = first; d.isBefore(today); d = DateTime(d.year, d.month, d.day + 1)) {
      final busy = d.weekday >= DateTime.friday ? 1.3 : .95;
      pastSales[d] = {
        for (final m in menu)
          m.id: m.price * ((popular[m.id] ?? 3) * busy * (.7 + random.nextDouble() * .6)).round(),
      };
      if (d.day == 1) spend(ExpenseCategory.rent, 'Monthly rent', 28000, d);
      if (d.day == 8) spend(ExpenseCategory.utilities, 'Electricity, water and internet', 10500 + random.nextInt(2500), d);
      if (d.day == 20) spend(ExpenseCategory.other, 'Repairs and cleaning supplies', 2500 + random.nextInt(2500), d);
      if (d.day == 15 || d.day == DateTime(d.year, d.month + 1, 0).day) {
        spend(ExpenseCategory.salaries, 'Staff salaries', 32000, d);
      }
      if (d.weekday == DateTime.monday || d.weekday == DateTime.thursday) {
        spend(ExpenseCategory.ingredients, 'Beans, milk and supplies', 11500 + random.nextInt(4500), d);
      }
    }
  }
}

/// Gives the widgets below it the store, and rebuilds the ones that use it
/// when something changes.
class Cafe extends StatefulWidget {
  const Cafe({super.key, required this.store, this.active = true, required this.child});
  final CafeStore store;

  /// False for a tab that is not on screen. It catches up when it is shown
  /// again, so a sale does not rebuild every tab.
  final bool active;
  final Widget child;

  static CafeStore of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_CafeScope>()!.store;

  /// The store without rebuilding on its changes.
  static CafeStore read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_CafeScope>()!.store;

  @override
  State<Cafe> createState() => _CafeState();
}

class _CafeState extends State<Cafe> {
  int _version = 0;
  bool _behind = false;

  @override
  void initState() {
    super.initState();
    widget.store.addListener(_changed);
  }

  @override
  void didUpdateWidget(Cafe old) {
    super.didUpdateWidget(old);
    if (old.store != widget.store) {
      old.store.removeListener(_changed);
      widget.store.addListener(_changed);
    }
    if (widget.active && _behind) {
      _behind = false;
      _version++;
    }
  }

  @override
  void dispose() {
    widget.store.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (widget.active) {
      setState(() => _version++);
    } else {
      _behind = true;
    }
  }

  @override
  Widget build(BuildContext context) => _CafeScope(store: widget.store, version: _version, child: widget.child);
}

class _CafeScope extends InheritedWidget {
  const _CafeScope({required this.store, required this.version, required super.child});
  final CafeStore store;
  final int version;

  @override
  bool updateShouldNotify(_CafeScope old) => version != old.version || store != old.store;
}
