import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';

/// A random id (UUID v4). Made on the tablet, so a record keeps the same id
/// however many times it is sent to the server.
String newId() {
  final random = Random.secure();
  final b = [for (var i = 0; i < 16; i++) random.nextInt(256)];
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final hex = [for (final v in b) v.toRadixString(16).padLeft(2, '0')].join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-'
      '${hex.substring(16, 20)}-${hex.substring(20)}';
}

/// Money is stored in centavos so totals never drift.
String peso(int centavos, {bool sign = false}) {
  final abs = centavos.abs();
  final whole = (abs ~/ 100).toString().replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+$)'),
    (_) => ',',
  );
  final prefix = centavos < 0 ? '-' : (sign ? '+' : '');
  return '$prefix₱$whole.${(abs % 100).toString().padLeft(2, '0')}';
}

/// [peso] without the sign, for receipts: the printer cannot print it.
String plainPeso(int centavos) => peso(centavos).replaceAll('₱', '');

/// For amounts that were worked out, such as a recipe for a bigger cup. A scale
/// shows no more than one decimal. Use [exact] for what someone typed.
String qty(double v) => exact(v, 1);

/// Every decimal that counts, up to [decimals], for prices and amounts that are
/// typed and saved again.
String exact(double v, [int decimals = 2]) {
  final text = v.toStringAsFixed(decimals);
  return text.contains('.') ? text.replaceFirst(RegExp(r'\.?0+$'), '') : text;
}

/// A smaller difference in stock is only rounding: bigger cups use thirds of a gram.
const crumb = .001;

/// Stock after adding or taking some, without the dust that decimals leave.
double tidy(double v) => v.abs() < crumb ? 0 : (v * 1e6).roundToDouble() / 1e6;

/// Splits [discount] over amounts by their size, so what is left of each adds up
/// to exactly what was paid.
List<int> afterDiscount(List<int> amounts, int discount) {
  var left = amounts.fold(0, (s, a) => s + a);
  return [
    for (final a in amounts)
      () {
        final share = left == 0 ? 0 : (discount * a / left).round();
        discount -= share;
        left -= a;
        return a - share;
      }(),
  ];
}

String clock(DateTime t) {
  final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
  return '$h:${t.minute.toString().padLeft(2, '0')} ${t.hour < 12 ? 'AM' : 'PM'}';
}

/// How long ago [t] was, or the time itself once that says more.
String agoText(DateTime t, DateTime now) {
  final minutes = now.difference(t).inMinutes;
  if (minutes < 1) return 'Just now';
  if (minutes < 60) return '$minutes min ago';
  return t.day == now.day && minutes < 24 * 60 ? clock(t) : '${shortDate(t)}, ${clock(t)}';
}

String dateText(DateTime t) =>
    '${t.month.toString().padLeft(2, '0')}/${t.day.toString().padLeft(2, '0')}/${t.year}';

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

String monthName(DateTime t) => _months[t.month - 1];
String weekdayName(DateTime t) => _weekdays[t.weekday - 1];
String shortDate(DateTime t) => '${monthName(t)} ${t.day}';

enum ExpenseCategory {
  ingredients('Ingredients and supplies'),
  salaries('Salaries'),
  rent('Rent'),
  utilities('Utilities'),
  other('Other');

  const ExpenseCategory(this.label);
  final String label;
}

class Expense {
  Expense(this.category, this.label, this.amount, this.time, {String? id, this.fromVault = false, this.by = ''})
    : id = id ?? newId();
  final String id;
  final ExpenseCategory category;
  final String label;
  final int amount;
  final DateTime time;
  final bool fromVault;

  /// Who recorded it. Empty in records from before this was kept.
  final String by;

  bool isWithin(DateTime start, DateTime end) => !time.isBefore(start) && time.isBefore(end);
}

enum Period {
  days('7 days', 'per day'),
  weeks('4 weeks', 'per week'),
  months('6 months', 'per month');

  const Period(this.label, this.per);
  final String label;
  final String per;
}

/// One group of bars: the days from [start] up to, not including, [end].
class Bucket {
  Bucket(this.label, this.fullLabel, this.start, this.end, this.sales, this.expenses);
  final String label;
  final String fullLabel;
  final DateTime start;
  final DateTime end;
  final int sales;
  final int expenses;
  int get profit => sales - expenses;
}

/// Where an ingredient sits in the drawn cup, bottom to top.
enum Layer { none, syrup, base, shot }

class Ingredient {
  Ingredient(
    this.id,
    this.name,
    this.unit, {
    required this.stock,
    required this.full,
    required this.low,
    required this.unitCost,
    required this.color,
    this.layer = Layer.none,
    this.volume = 1,
  });

  final String id;
  String name;
  final String unit;
  double stock;
  double full;

  /// At or below this amount the ingredient needs restocking.
  double low;

  /// Centavos per unit.
  double unitCost;
  Color color;
  Layer layer;

  /// Millilitres one unit adds to the cup (18 g of beans pulls about 54 ml).
  double volume;

  bool get isLow => stock <= low;

  /// Cups are added by size, never by a recipe. Their ids start with "cup".
  bool get isCup => id.startsWith('cup');
}

class RecipeLine {
  RecipeLine(this.ingredientId, this.amount);
  final String ingredientId;
  double amount;
}

enum Category {
  hot('Hot coffee'),
  iced('Iced coffee'),
  other('Non-coffee'),
  pastry('Pastry');

  const Category(this.label);
  final String label;
}

class CupSize {
  const CupSize(this.label, this.ounces, this.extra, this.cupId);

  final String label;
  final double ounces;

  /// Centavos added to the menu price; negative for a cheaper, smaller cup.
  final int extra;

  /// The cup counted in stock for this size. Each size has its own, so this
  /// also identifies the size.
  final String cupId;

  /// Recipes are written for this many ounces and scaled for other sizes.
  static const recipeOunces = 12.0;
  static const regular = CupSize('Regular', 12, 0, 'cup12');
  static const large = CupSize('Large', 16, 2500, 'cup16');

  double get factor => ounces / recipeOunces;
  String get volume => '${qty(ounces)} oz';
  String get extraText => extra == 0 ? '' : '${extra < 0 ? '-' : '+'}₱${exact(extra.abs() / 100)}';
}

class MenuItem {
  MenuItem(
    this.id,
    this.name,
    this.category,
    this.price,
    this.recipe, {
    this.iced = false,
    this.icon = Icons.bakery_dining,
  });

  final String id;
  String name;
  Category category;
  int price;
  final List<RecipeLine> recipe;
  bool iced;

  /// Shown for pastries; drinks are drawn from their recipe.
  final IconData icon;

  /// Off the menu, but kept so past orders and analytics still add up.
  bool removed = false;

  /// Hot drinks with milk get a layer of foam.
  bool get foam => isDrink && !iced && recipe.any((r) => r.ingredientId == 'milk' || r.ingredientId == 'oat');

  bool get isDrink => category != Category.pastry;
}

class AddOn {
  const AddOn(this.name, this.price, this.ingredientId, this.amount, {this.id = ''});

  /// Given by the store when the add-on is first saved.
  final String id;
  final String name;
  final int price;
  final String ingredientId;
  final double amount;
}

class OrderLine {
  OrderLine(
    this.item, {
    this.size = CupSize.regular,
    this.sweetness = 100,
    this.addOns = const [],
    this.quantity = 1,
    int? basePrice,
    String? name,
    bool? isDrink,
  }) : basePrice = basePrice ?? item.price,
       name = name ?? item.name,
       isDrink = isDrink ?? item.isDrink;

  final MenuItem item;

  // Fixed when ordered, so later changes to the menu do not alter old orders.
  final int basePrice;
  final String name;

  /// Comes in a cup of [size].
  final bool isDrink;
  final CupSize size;
  final int sweetness;
  final List<AddOn> addOns;
  int quantity;

  int get unitPrice =>
      basePrice +
      (isDrink ? size.extra : 0) +
      addOns.fold(0, (s, a) => s + a.price);
  int get total => unitPrice * quantity;

  bool sameAs(OrderLine o) =>
      item.id == o.item.id &&
      size == o.size &&
      sweetness == o.sweetness &&
      unitPrice == o.unitPrice &&
      addOns.length == o.addOns.length &&
      addOns.every(o.addOns.contains);

  String get details => [
    if (isDrink) '${size.label} ${size.volume}',
    if (isDrink && sweetness != 100) '$sweetness% sweet',
    ...addOns.map((a) => a.name),
  ].join(', ');

  /// Everything the barista needs for this line.
  Map<String, double> get needs {
    final out = <String, double>{};
    void add(String id, double n) => out[id] = (out[id] ?? 0) + n * quantity;
    for (final r in item.recipe) {
      add(r.ingredientId, isDrink ? r.amount * size.factor : r.amount);
    }
    for (final a in addOns) {
      add(a.ingredientId, a.amount);
    }
    if (isDrink) add(size.cupId, 1);
    return out;
  }
}

enum PayMethod {
  cash('Cash', Icons.payments_outlined),
  gcash('GCash', Icons.qr_code_2),
  card('Card', Icons.credit_card);

  const PayMethod(this.label, this.icon);
  final String label;
  final IconData icon;
}

enum OrderStatus {
  preparing('Preparing'),
  ready('Ready'),
  done('Served');

  const OrderStatus(this.label);
  final String label;
}

/// An order cancelled with an owner's PIN. It stays on record but is no sale.
class OrderVoid {
  const OrderVoid({required this.time, required this.by, required this.reason, this.refund = 0});
  final DateTime time;

  /// The owner who allowed it.
  final String by;
  final String reason;

  /// Cash that went back out of the vault.
  final int refund;
}

/// Paid at once, or sent to the barista first and paid later.
class Order {
  Order({
    required this.number,
    required this.lines,
    required this.time,
    this.customer = '',
    this.cashier = '',
    this.status = OrderStatus.preparing,
    String? id,
  }) : id = id ?? newId();

  final String id;

  /// Counted on the tablet; the server may answer with a different one.
  int number;
  final List<OrderLine> lines;
  final DateTime time;

  /// Called out when the order is ready. Always set when paying later.
  final String customer;

  /// Who was logged in when it was placed.
  final String cashier;
  OrderStatus status;

  /// Null until paid. Sales count on this day.
  DateTime? paidAt;
  PayMethod? method;
  int discount = 0;
  int tendered = 0;

  /// Null unless the order was cancelled.
  OrderVoid? voided;

  /// What it took from stock when it was placed, by ingredient id. The recipe
  /// may change after. Null in records from before this was kept.
  Map<String, double>? taken;

  bool get isPaid => paidAt != null;
  bool get isVoid => voided != null;

  /// Counts in the sales.
  bool get isSale => isPaid && !isVoid;
  bool get isUnpaid => !isPaid && !isVoid;

  /// Still to be made or handed over.
  bool get isOpen => status != OrderStatus.done && !isVoid;
  int get subtotal => lines.fold(0, (s, l) => s + l.total);
  int get total => subtotal - discount;
  int get change => tendered - total;

  /// What was paid for each menu item, by its id. Adds up to [total].
  Map<String, int> get sold {
    final paid = afterDiscount([for (final l in lines) l.total], discount);
    final out = <String, int>{};
    for (final (i, l) in lines.indexed) {
      out[l.item.id] = (out[l.item.id] ?? 0) + paid[i];
    }
    return out;
  }

  /// Everything it takes from stock.
  Map<String, double> get needs {
    final out = <String, double>{};
    for (final l in lines) {
      l.needs.forEach((id, n) => out[id] = (out[id] ?? 0) + n);
    }
    return out;
  }
}

enum Role {
  owner('Owner', 'Everything'),
  cashier('Cashier', 'Sell, Orders, Stock and Vault');

  const Role(this.label, this.access);
  final String label;
  final String access;
}

/// Someone who can log in. Only a hash of the PIN is kept.
class Staff {
  const Staff(this.id, this.name, this.role, {required this.salt, required this.pinHash, this.recoveryHash});

  final String id;
  final String name;
  final Role role;
  final String salt;
  final String pinHash;

  /// Of the code the first owner wrote down, for a forgotten PIN.
  final String? recoveryHash;

  bool checks(String pin) => hash(pin, salt) == pinHash;
  bool recovers(String code) => recoveryHash != null && hash(code, salt) == recoveryHash;

  /// Repeated so that guessing every PIN from a copied file takes longer.
  static String hash(String secret, String salt) {
    List<int> bytes = utf8.encode('$salt:$secret');
    for (var i = 0; i < 5000; i++) {
      bytes = sha256.convert(bytes).bytes;
    }
    return base64Encode(bytes);
  }
}

/// `count` corrects the total after counting the real cash.
enum CashKind { opening, sale, expense, count, other }

class CashMove {
  CashMove(this.label, this.amount, this.time, {String? id, this.kind = CashKind.other, this.by = ''})
    : id = id ?? newId();

  /// The id of the order or expense it came from, or its own.
  final String id;
  final CashKind kind;
  final String label;
  final int amount;
  final DateTime time;

  /// Who recorded it. Empty for sales, and when [label] says it already.
  final String by;

  String get text => by.isEmpty ? label : '$label, by $by';
}

/// The vault on one day.
class CashDay {
  CashDay(this.day, this.moves);
  final DateTime day;

  /// Oldest first, starting with what was left from the day before.
  final List<CashMove> moves;

  int _sum(Set<CashKind> kinds) => moves.where((m) => kinds.contains(m.kind)).fold(0, (s, m) => s + m.amount);

  int get opening => _sum({CashKind.opening});
  int get sales => _sum({CashKind.sale});
  int get other => _sum({CashKind.expense, CashKind.other});
  int get closing => moves.fold(0, (s, m) => s + m.amount);

  /// What was short (negative) or over. Counting again after a mistake evens
  /// it out.
  int get difference => _sum({CashKind.count});

  /// The cash found at the last count, or null when nobody counted.
  int? get counted {
    final last = moves.lastIndexWhere((m) => m.kind == CashKind.count);
    return last < 0 ? null : moves.take(last + 1).fold<int>(0, (s, m) => s + m.amount);
  }
}

class ShopSettings {
  bool payLater = true;

  /// Accepted besides cash.
  final methods = {PayMethod.gcash, PayMethod.card};
  bool discountOn = true;
  int discountPercent = 20;

  /// Minutes without a touch before the login screen comes back. 0 is never.
  int lockMinutes = 10;
}

/// What every receipt says, and what happens after a sale. Which printer is used
/// belongs to the tablet, so it is kept apart.
class PrinterSettings {
  int paperMm = 58;
  bool autoPrint = true;
  bool openDrawer = true;
  String shopName = 'LOVE & GRACE CAFE';
  String address = 'Rainbow New Life Church';
  String footer = 'Salamat po! Balik kayo.';
}
