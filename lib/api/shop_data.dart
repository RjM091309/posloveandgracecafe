import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../models.dart';

typedef Json = Map<String, dynamic>;

// Some servers send numbers and yes/no values as text or 0/1. Both are read.
num _num(Object? v) => v is num ? v : num.parse('$v');
int _int(Object? v) => _num(v).round();
double _double(Object? v) => _num(v).toDouble();
bool _bool(Object? v) => v == true || v == 1 || v == '1' || v == 'true';
DateTime _time(Object? v) => DateTime.parse(v as String).toLocal();
String _utc(DateTime t) => t.toUtc().toIso8601String();
List<T> _list<T>(Object? v, T Function(Json j) read) => [for (final j in v as List? ?? const []) read(j as Json)];

/// A calendar day, `2026-12-13`.
String dayText(DateTime t) => '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}';

/// Pastry pictures by the name the server stores.
const pastryIcons = {
  'bread': Icons.bakery_dining,
  'donut': Icons.donut_large,
  'cookie': Icons.cookie,
  'slice': Icons.breakfast_dining,
};

/// Everything the server keeps for the shop, as one bundle.
class ShopData {
  ShopData({
    required this.ingredients,
    required this.menuItems,
    required this.cupSizes,
    required this.addOns,
    required this.orders,
    required this.cashMoves,
    required this.expenses,
    required this.dailySales,
    required this.settings,
    required this.printer,
    this.staff = const [],
    this.lastOrderNumber = 0,
    this.gcashQr,
  });

  /// Reads all of it or throws, so the app never ends up half loaded.
  factory ShopData.fromJson(Json j) {
    final items = _list(j['menuItems'], menuItemFromJson);
    final byId = {for (final m in items) m.id: m};
    final settings = j['settings'] as Json? ?? {};
    return ShopData(
      ingredients: _list(j['ingredients'], ingredientFromJson),
      menuItems: items,
      cupSizes: _list(j['cupSizes'], cupSizeFromJson)..sort((a, b) => a.ounces.compareTo(b.ounces)),
      addOns: _list(j['addOns'], addOnFromJson),
      orders: _list(j['orders'], (o) => orderFromJson(o, byId))..sort((a, b) => b.number.compareTo(a.number)),
      cashMoves: _list(j['cashMoves'], cashMoveFromJson)..sort((a, b) => b.time.compareTo(a.time)),
      expenses: _list(j['expenses'], expenseFromJson)..sort((a, b) => b.time.compareTo(a.time)),
      dailySales: {
        for (final d in j['dailySales'] as List? ?? const [])
          // No time zone in the text, so this is midnight on the tablet.
          DateTime.parse(d['date'] as String): {
            // PHP writes an empty map as a list.
            if (d['items'] case final Map items)
              for (final e in items.entries) e.key as String: _int(e.value),
          },
      },
      settings: settingsFromJson(settings),
      printer: printerFromJson(settings['receipt'] as Json? ?? {}),
      staff: _list(j['staff'], staffFromJson),
      lastOrderNumber: _int(j['lastOrderNumber'] ?? 0),
      gcashQr: _picture(j['gcashQr']),
    );
  }

  final List<Ingredient> ingredients;
  final List<MenuItem> menuItems;
  final List<CupSize> cupSizes;
  final List<AddOn> addOns;
  final List<Order> orders;
  final List<CashMove> cashMoves;
  final List<Expense> expenses;
  final Map<DateTime, Map<String, int>> dailySales;
  final ShopSettings settings;
  final PrinterSettings printer;
  final List<Staff> staff;

  /// The highest order number so far, whatever the day.
  final int lastOrderNumber;

  /// The shop's own GCash QR, as a PNG picture.
  final Uint8List? gcashQr;

  Json toJson() => {
    'ingredients': [for (final i in ingredients) ingredientToJson(i)],
    'menuItems': [for (final m in menuItems) menuItemToJson(m)],
    'cupSizes': [for (final s in cupSizes) cupSizeToJson(s)],
    'addOns': [for (final a in addOns) addOnToJson(a)],
    'orders': [for (final o in orders) orderToJson(o)],
    'cashMoves': [for (final c in cashMoves) cashMoveToJson(c)],
    'expenses': [for (final e in expenses) expenseToJson(e)],
    'dailySales': [
      for (final e in dailySales.entries) {'date': dayText(e.key), 'items': e.value},
    ],
    'settings': settingsToJson(settings, printer),
    'staff': [for (final s in staff) staffToJson(s)],
    'lastOrderNumber': lastOrderNumber,
    if (gcashQr case final png?) 'gcashQr': base64Encode(png),
  };
}

/// A damaged picture must not keep the shop closed.
Uint8List? _picture(Object? v) {
  try {
    return v is String && v.isNotEmpty ? base64Decode(v) : null;
  } on FormatException {
    return null;
  }
}

Json ingredientToJson(Ingredient i, {bool stock = true}) => {
  'id': i.id,
  'name': i.name,
  'unit': i.unit,
  if (stock) 'stock': i.stock,
  'full': i.full,
  'low': i.low,
  'unitCost': i.unitCost,
  'color': '#${(i.color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}',
  'layer': i.layer.name,
  'volume': i.volume,
};

Ingredient ingredientFromJson(Json j) => Ingredient(
  j['id'] as String,
  j['name'] as String,
  j['unit'] as String,
  // One missing number must not keep the whole shop closed.
  stock: _double(j['stock'] ?? 0),
  full: _double(j['full'] ?? 1),
  low: _double(j['low'] ?? 0),
  unitCost: _double(j['unitCost'] ?? 0),
  color: Color(0xFF000000 | int.parse((j['color'] as String).replaceFirst('#', ''), radix: 16)),
  layer: Layer.values.byName(j['layer'] as String? ?? 'none'),
  volume: _double(j['volume'] ?? 1),
);

Json menuItemToJson(MenuItem m) => {
  'id': m.id,
  'name': m.name,
  'category': m.category.name,
  'price': m.price,
  'iced': m.iced,
  'icon': pastryIcons.entries.where((e) => e.value == m.icon).firstOrNull?.key ?? 'bread',
  'removed': m.removed,
  'recipe': [
    for (final r in m.recipe) {'ingredientId': r.ingredientId, 'amount': r.amount},
  ],
};

MenuItem menuItemFromJson(Json j) => MenuItem(
  j['id'] as String,
  j['name'] as String,
  Category.values.byName(j['category'] as String),
  _int(j['price']),
  _list(j['recipe'], (r) => RecipeLine(r['ingredientId'] as String, _double(r['amount']))),
  iced: _bool(j['iced']),
  icon: pastryIcons[j['icon']] ?? Icons.bakery_dining,
)..removed = _bool(j['removed']);

Json cupSizeToJson(CupSize s) => {'id': s.cupId, 'label': s.label, 'ounces': s.ounces, 'extra': s.extra};

CupSize cupSizeFromJson(Json j) =>
    CupSize(j['label'] as String, _double(j['ounces']), _int(j['extra']), j['id'] as String);

Json addOnToJson(AddOn a) => {
  'id': a.id,
  'name': a.name,
  'price': a.price,
  'ingredientId': a.ingredientId,
  'amount': a.amount,
};

AddOn addOnFromJson(Json j) => AddOn(
  j['name'] as String,
  _int(j['price']),
  j['ingredientId'] as String,
  _double(j['amount']),
  id: j['id'] as String,
);

Json staffToJson(Staff s) => {
  'id': s.id,
  'name': s.name,
  'role': s.role.name,
  'salt': s.salt,
  'pinHash': s.pinHash,
  'recoveryHash': s.recoveryHash,
};

Staff staffFromJson(Json j) => Staff(
  j['id'] as String,
  j['name'] as String,
  Role.values.byName(j['role'] as String),
  salt: j['salt'] as String,
  pinHash: j['pinHash'] as String,
  recoveryHash: j['recoveryHash'] as String?,
);

Json orderToJson(Order o) => {
  'id': o.id,
  'number': o.number,
  'time': _utc(o.time),
  'customer': o.customer,
  'cashier': o.cashier,
  'status': o.status.name,
  'lines': [
    for (final l in o.lines)
      {
        'itemId': l.item.id,
        'name': l.name,
        'basePrice': l.basePrice,
        'size': l.isDrink ? cupSizeToJson(l.size) : null,
        'sweetness': l.sweetness,
        'addOns': [for (final a in l.addOns) addOnToJson(a)],
        'quantity': l.quantity,
        'total': l.total,
      },
  ],
  'payment': o.isPaid ? paymentToJson(o) : null,
  'void': o.isVoid ? voidToJson(o.voided!) : null,
  'stockUsed': ?o.taken,
};

Json voidToJson(OrderVoid v) => {'time': _utc(v.time), 'by': v.by, 'reason': v.reason, 'refund': v.refund};

Json paymentToJson(Order o) => {
  'paidAt': _utc(o.paidAt!),
  'method': o.method!.name,
  'discount': o.discount,
  'tendered': o.tendered,
  'total': o.total,
};

Order orderFromJson(Json j, Map<String, MenuItem> items) {
  final order = Order(
    id: j['id'] as String,
    number: _int(j['number']),
    time: _time(j['time']),
    customer: j['customer'] as String? ?? '',
    cashier: j['cashier'] as String? ?? '',
    status: OrderStatus.values.byName(j['status'] as String),
    lines: _list(j['lines'], (l) {
      final size = l['size'] as Json?;
      return OrderLine(
        items[l['itemId']] ??
            MenuItem(
              l['itemId'] as String,
              l['name'] as String,
              size == null ? Category.pastry : Category.other,
              0,
              [],
            ),
        name: l['name'] as String,
        isDrink: size != null,
        basePrice: _int(l['basePrice']),
        size: size == null ? CupSize.regular : cupSizeFromJson(size),
        sweetness: _int(l['sweetness'] ?? 100),
        addOns: _list(l['addOns'], addOnFromJson),
        quantity: _int(l['quantity']),
      );
    }),
  );
  if (j['payment'] case final Json p) {
    order
      ..paidAt = _time(p['paidAt'])
      ..method = PayMethod.values.byName(p['method'] as String)
      ..discount = _int(p['discount'])
      ..tendered = _int(p['tendered']);
  }
  if (j['stockUsed'] case final Map used) {
    order.taken = {for (final e in used.entries) e.key as String: _double(e.value)};
  }
  if (j['void'] case final Json v) {
    order.voided = OrderVoid(
      time: _time(v['time']),
      by: v['by'] as String? ?? '',
      reason: v['reason'] as String? ?? '',
      refund: _int(v['refund'] ?? 0),
    );
  }
  return order;
}

Json cashMoveToJson(CashMove c) => {
  'id': c.id,
  'kind': c.kind.name,
  'label': c.label,
  'amount': c.amount,
  'time': _utc(c.time),
  'by': c.by,
};

CashMove cashMoveFromJson(Json j) => CashMove(
  j['label'] as String,
  _int(j['amount']),
  _time(j['time']),
  id: j['id'] as String,
  kind: CashKind.values.byName(j['kind'] as String),
  by: j['by'] as String? ?? '',
);

Json expenseToJson(Expense e) => {
  'id': e.id,
  'category': e.category.name,
  'label': e.label,
  'amount': e.amount,
  'time': _utc(e.time),
  'fromVault': e.fromVault,
  'by': e.by,
};

Expense expenseFromJson(Json j) => Expense(
  ExpenseCategory.values.byName(j['category'] as String),
  j['label'] as String,
  _int(j['amount']),
  _time(j['time']),
  id: j['id'] as String,
  fromVault: _bool(j['fromVault']),
  by: j['by'] as String? ?? '',
);

/// Which printer is used belongs to the tablet, so it is left out.
Json settingsToJson(ShopSettings s, PrinterSettings p) => {
  'payLater': s.payLater,
  'methods': [for (final m in s.methods) m.name],
  'discountOn': s.discountOn,
  'discountPercent': s.discountPercent,
  'lockMinutes': s.lockMinutes,
  'receipt': {
    'shopName': p.shopName,
    'address': p.address,
    'footer': p.footer,
    'paperMm': p.paperMm,
    'autoPrint': p.autoPrint,
    'openDrawer': p.openDrawer,
  },
};

// A server with no settings yet gets the normal ones.

ShopSettings settingsFromJson(Json j) {
  final s = ShopSettings();
  if (j['payLater'] case final v?) s.payLater = _bool(v);
  if (j['discountOn'] case final v?) s.discountOn = _bool(v);
  if (j['discountPercent'] case final v?) s.discountPercent = _int(v);
  if (j['lockMinutes'] case final v?) s.lockMinutes = _int(v);
  if (j['methods'] case final List v) {
    s.methods
      ..clear()
      ..addAll(v.map((m) => PayMethod.values.byName(m as String)));
  }
  return s;
}

PrinterSettings printerFromJson(Json j) {
  final p = PrinterSettings();
  if (j['shopName'] case final String v) p.shopName = v;
  if (j['address'] case final String v) p.address = v;
  if (j['footer'] case final String v) p.footer = v;
  if (j['paperMm'] case final v?) p.paperMm = _int(v);
  if (j['autoPrint'] case final v?) p.autoPrint = _bool(v);
  if (j['openDrawer'] case final v?) p.openDrawer = _bool(v);
  return p;
}
