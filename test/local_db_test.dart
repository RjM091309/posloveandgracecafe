import 'dart:io';

import 'package:cafe_pos/api/cafe_api.dart';
import 'package:cafe_pos/api/local_db.dart';
import 'package:cafe_pos/models.dart';
import 'package:cafe_pos/store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory folder;
  LocalDb db([String name = 'cafe.db']) =>
      LocalDb(starter: () => CafeStore().data, factory: databaseFactoryFfi, path: '${folder.path}/$name');

  Future<CafeStore> open(LocalDb db) async {
    final store = CafeStore(api: db);
    while (store.loading) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(store.loadError, isNull);
    return store;
  }

  Future<void> saved(CafeStore store) async {
    while (store.outbox!.waiting.isNotEmpty) {
      expect(store.outbox!.error, isNull);
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(store.outbox!.refused, isEmpty);
  }

  setUpAll(sqfliteFfiInit);
  setUp(() => folder = Directory.systemTemp.createTempSync('cafe_test'));

  void expectSame(CafeStore a, CafeStore b) {
    Map<String, dynamic> plain(CafeStore s) {
      final j = s.data.toJson();
      for (final list in ['ingredients', 'orders', 'cashMoves', 'expenses']) {
        (j[list] as List).sort((x, y) => ((x as Map)['id'] as String).compareTo((y as Map)['id'] as String));
      }
      return j;
    }

    expect(plain(a), plain(b));
  }

  test('the first start has the menu but no sales and no staff', () async {
    final store = await open(db());
    expect(store.menu, isNotEmpty);
    expect(store.ingredient('beans').stock, 2400);
    expect([...store.orders, ...store.expenses, ...store.staff], isEmpty);
    expect(store.cashExpected, 0);
  });

  test('every kind of change is still there after closing the app', () async {
    final path = db();
    final store = await open(path);
    final owner = store.saveStaff(null, name: 'Grace', role: Role.owner, pin: '1234');
    expect(store.logIn(owner, '1234'), isTrue);
    store.moveCash('Change fund', 100000);
    store.addToCart(OrderLine(store.menu.first, size: store.sizes.last, addOns: [store.addOns.first]));
    store.customer = 'Joy';
    final paid = store.placeOrder();
    store.payOrder(paid, method: PayMethod.cash, discount: 1000, tendered: 50000);
    store.advance(paid);
    store.addToCart(OrderLine(store.menu[13], quantity: 2));
    store.placeOrder(customer: 'Mark');
    store.restock(store.ingredient('milk'), 9000, paid: 99000, fromVault: true);
    store.addExpense(ExpenseCategory.rent, 'Rent', 500000);
    final item = store.saveItem(null, name: 'Flat White', price: 14500, category: Category.hot, iced: false);
    store.setRecipeIngredients(item, ['beans', 'milk']);
    store.removeItem(store.menu[1]);
    final oat = store.ingredient('oat');
    store.saveIngredient(
      oat,
      name: 'Oat drink',
      unit: 'ml',
      stock: 1234,
      low: 100,
      unitCost: 20,
      color: oat.color,
      layer: oat.layer,
    );
    store.saveSize(null, label: 'Small', ounces: 8, extra: -2000, cups: 30, cupCost: 400);
    store.saveAddOn(store.addOns.last, null);
    store.updateSettings((s) => s.discountPercent = 15);
    store.updatePrinter((p) => p.footer = 'Salamat!');
    await saved(store);

    final again = await open(path);
    expectSame(again, store);
    expect(again.orders.map((o) => (o.number, o.cashier)), [(2, 'Grace'), (1, 'Grace')]);
    expect(again.unpaidOrders.single.customer, 'Mark');
    expect(again.cashExpected, store.cashExpected);
    expect(again.user, isNull, reason: 'asks for the PIN again');
    expect(again.logIn(again.staff.single, '9999'), isFalse);
    expect(again.logIn(again.staff.single, '1234'), isTrue);
  });

  test('a new day opens with the cash left from the day before', () async {
    final path = db();
    final store = await open(path);
    store.moveCash('Change fund', 100000);
    store.addToCart(OrderLine(store.menu.first));
    store.addToCart(OrderLine(store.menu[1]));
    final order = store.placeOrder();
    store.payOrder(order, method: PayMethod.cash, discount: 5000, tendered: 50000);
    store.advance(order);
    store.advance(order);
    await saved(store);

    final tomorrow = await path.load(DateTime.now().add(const Duration(days: 1)));
    expect(tomorrow.orders, isEmpty);
    expect(tomorrow.lastOrderNumber, 1);
    expect(tomorrow.cashMoves.single.kind, CashKind.opening);
    expect(tomorrow.cashMoves.single.amount, 100000 + 20000);
    expect(tomorrow.dailySales.values.single.values.reduce((a, b) => a + b), 20000);
  });

  test('the same change sent twice counts once', () async {
    final path = db();
    final store = await open(path);
    final time = DateTime.now().toUtc().toIso8601String();
    final order = {
      'id': 'o1',
      'number': 1,
      'time': time,
      'status': 'preparing',
      'lines': <Object>[],
      'payment': null,
      'stockUsed': {'beans': 18},
    };
    final payment = {'paidAt': time, 'method': 'cash', 'discount': 0, 'tendered': 500, 'total': 500};
    final restock = {
      'id': 'r1',
      'ingredientId': 'beans',
      'amount': 100,
      'unitCost': 95,
      'expense': {
        'id': 'r1',
        'category': 'ingredients',
        'label': 'Beans',
        'amount': 9500,
        'time': time,
        'fromVault': true,
      },
    };
    for (var i = 0; i < 2; i++) {
      await path.send(Change('POST', '/orders', order, ''));
      await path.send(Change('POST', '/orders/o1/payment', payment, ''));
      await path.send(Change('POST', '/restocks', restock, ''));
    }
    await store.reload();
    expect(store.ingredient('beans').stock, 2400 - 18 + 100);
    expect((store.orders.length, store.expenses.length), (1, 1));
    expect(store.cashExpected, 500 - 9500);
  });

  test('a backup restores on another tablet, and a bad file changes nothing', () async {
    final one = db();
    final store = await open(one);
    store.saveStaff(null, name: 'Grace', role: Role.owner, pin: '1234');
    store.addToCart(OrderLine(store.menu.first));
    store.payOrder(store.placeOrder(), method: PayMethod.gcash, discount: 0, tendered: 11000);
    store.addExpense(ExpenseCategory.other, 'Tissue ñ', 5000, fromVault: true);
    await saved(store);
    final text = await one.backup();

    final two = db('other.db');
    final other = await open(two);
    for (final bad in ['', 'hello', '{}', '{"app":"cafe_pos","version":1,"records":[]}', text.substring(0, 500)]) {
      await expectLater(two.restore(bad), throwsA(isA<ApiException>()));
    }
    await other.reload();
    expect(other.menu, isNotEmpty);
    await two.restore(text);
    await other.reload();
    expectSame(other, store);
  });
}
