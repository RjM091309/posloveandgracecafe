import 'dart:convert';
import 'dart:io';

import 'package:cafe_pos/api/cafe_api.dart';
import 'package:cafe_pos/api/shop_data.dart';
import 'package:cafe_pos/main.dart';
import 'package:cafe_pos/models.dart';
import 'package:cafe_pos/store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// Answers like the server in docs/api.md and remembers what it was sent.
class FakeServer {
  FakeServer(this.start);
  Json start;
  final calls = <(String, Json)>[];

  /// Returns a status other than 200 to fail that call.
  int Function(String call) answer = (_) => 200;

  late final api = CafeApi(
    'http://shop.test/',
    client: MockClient((request) async {
      final call = '${request.method} ${request.url.path.replaceFirst('/api/v1', '')}';
      final code = answer(call);
      if (code == 0) throw http.ClientException('offline');
      if (code != 200) return http.Response(jsonEncode({'message': 'No: $code'}), code);
      if (call == 'GET /bootstrap') return http.Response.bytes(utf8.encode(jsonEncode(start)), 200);
      calls.add((call, request.body.isEmpty ? {} : jsonDecode(request.body) as Json));
      return http.Response(call == 'POST /orders' ? '{"number": 2001}' : '', 200);
    }),
  );

  List<String> get paths => [for (final (call, _) in calls) call];
}

Json demo() => jsonDecode(jsonEncode(CafeStore().data)) as Json;

Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 30));

void main() {
  test('everything survives the trip to the server and back', () async {
    final start = demo();
    final store = CafeStore(api: FakeServer(start).api);
    await settle();
    expect(store.loadError, isNull);
    expect(store.ready, isTrue);
    expect(jsonDecode(jsonEncode(store.data)), start);
    final local = CafeStore();
    expect(store.cashExpected, local.cashExpected);
    expect(store.openingCash, 200000);
    expect(store.buckets(Period.months).map((b) => b.profit), local.buckets(Period.months).map((b) => b.profit));
  });

  test('a sale is sent in order, with the stock it used', () async {
    final server = FakeServer(demo());
    final store = CafeStore(api: server.api);
    await settle();
    store.addToCart(OrderLine(store.menu.first, quantity: 2));
    store.customer = ' Joy ';
    final order = store.placeOrder();
    store.payOrder(order, method: PayMethod.cash, discount: 0, tendered: 50000);
    store.advance(order);
    await settle();
    expect(server.paths, ['POST /orders', 'POST /orders/${order.id}/payment', 'PUT /orders/${order.id}/status']);
    final body = server.calls.first.$2;
    expect(body['customer'], 'Joy');
    expect(body['stockUsed'], {'beans': 36, 'water': 400, 'cup12': 2});
    expect(body['payment'], isNull);
    expect(server.calls[1].$2['total'], 22000);
    // The server's number wins, in the vault list too.
    expect(order.number, 2001);
    expect(store.cashMoves.first.label, 'Order #2001');
    expect(store.customer, '');
  });

  test('every kind of change reaches the server', () async {
    final server = FakeServer(demo());
    final store = CafeStore(api: server.api);
    await settle();
    Future<List<(String, Json)>> sent(void Function() change) async {
      server.calls.clear();
      change();
      await settle();
      return List.of(server.calls);
    }

    final milk = store.ingredient('milk');
    final latte = store.menu[1];
    var calls = await sent(() => store.restock(milk, 1000, paid: 12000, fromVault: true));
    expect(calls.single.$1, 'POST /restocks');
    expect(calls.single.$2['unitCost'], 12);
    expect((calls.single.$2['expense'] as Json)['fromVault'], true);

    void edit(double stock) => store.saveIngredient(
      milk,
      name: 'Milk',
      unit: 'ml',
      stock: stock,
      low: 3000,
      unitCost: 12,
      color: milk.color,
      layer: milk.layer,
    );
    calls = await sent(() => edit(milk.stock));
    expect(calls.single.$1, 'PUT /ingredients/milk');
    expect(calls.single.$2.containsKey('stock'), isFalse);
    calls = await sent(() => edit(5000));
    expect(calls.single.$2['stock'], 5000);

    calls = await sent(() => store.saveItem(latte, name: 'Latte', price: 15000, category: latte.category, iced: false));
    expect(calls.single.$2['price'], 15000);
    calls = await sent(() => store.removeItem(latte));
    expect((calls.single.$1, calls.single.$2['removed']), ('PUT /menu-items/latte', true));

    calls = await sent(() => store.saveSize(null, label: 'Small', ounces: 8, extra: -2000, cups: 10));
    expect(calls.map((c) => c.$1.split('/cup-').first), ['PUT /ingredients', 'PUT ']);
    calls = await sent(() => store.removeSize(store.sizes.first));
    expect(calls.map((c) => c.$1.split(' ').first), ['DELETE', 'DELETE']);

    calls = await sent(() => store.saveAddOn(null, const AddOn('Ube', 2500, 'ube', 10)));
    expect(calls.single.$1, 'PUT /add-ons/${store.addOns.last.id}');
    expect(store.addOns.last.id, isNotEmpty);
    calls = await sent(() => store.saveAddOn(store.addOns.last, null));
    expect(calls.single.$1, startsWith('DELETE /add-ons/'));

    calls = await sent(() => store.moveCash('Change fund', 50000));
    expect((calls.single.$1, calls.single.$2['kind']), ('POST /cash-moves', 'other'));
    calls = await sent(() => store.addExpense(ExpenseCategory.rent, 'Rent', 100));
    expect(calls.single.$1, 'POST /expenses');
    calls = await sent(() => store.updateSettings((s) => s.payLater = false));
    expect((calls.single.$1, calls.single.$2['payLater']), ('PUT /settings', false));
  });

  testWidgets('waits out a lost connection, then sends everything', (tester) async {
    final server = FakeServer(demo());
    final store = CafeStore(api: server.api);
    await tester.pump();
    server.answer = (_) => 0;
    store.addExpense(ExpenseCategory.other, 'Tissue', 5000);
    for (final name in ['A', 'AB', 'ABC']) {
      store.updatePrinter((p) => p.shopName = name);
    }
    await tester.pump();
    expect(store.outbox!.error, 'Cannot reach the server.');
    expect(store.outbox!.waiting.length, 2);
    server.answer = (_) => 200;
    await tester.pump(const Duration(seconds: 6));
    expect(server.paths, ['POST /expenses', 'PUT /settings']);
    expect((server.calls.last.$2['receipt'] as Json)['shopName'], 'ABC');
    expect(store.outbox!.error, isNull);
    store.dispose();
  });

  test('a refused change is kept, and does not block the next', () async {
    final server = FakeServer(demo());
    final store = CafeStore(api: server.api);
    await settle();
    server.answer = (call) => call == 'POST /cash-moves' ? 422 : 200;
    store.moveCash('Change fund', 50000);
    store.addExpense(ExpenseCategory.other, 'Tissue', 5000);
    await settle();
    expect(store.outbox!.refused.single.$2, 'No: 422');
    expect(server.paths, ['POST /expenses']);
    server.answer = (_) => 200;
    store.outbox!.retry();
    await settle();
    expect(store.outbox!.refused, isEmpty);
    expect(server.paths.last, 'POST /cash-moves');
  });

  test('reads numbers and yes/no values sent as text', () async {
    final start = demo();
    final item = (start['menuItems'] as List).first as Json;
    item['price'] = '11000';
    item['removed'] = 0;
    ((start['ingredients'] as List).first as Json)['unitCost'] = '95.50';
    ((start['dailySales'] as List).first as Json)['items'] = <Object>[];
    final store = CafeStore(api: FakeServer(start).api);
    await settle();
    expect(store.loadError, isNull);
    expect(store.menu.first.price, 11000);
    expect(store.ingredient('beans').unitCost, 95.5);
  });

  testWidgets('a brand new, empty server opens on every screen', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final server = FakeServer({});
    final store = CafeStore(api: server.api);
    await tester.pumpWidget(CafeApp(store: store));
    await tester.pumpAndSettle();
    expect(server.paths.length, 2, reason: 'the first cup size');
    expect(find.text('Set up the owner'), findsOneWidget);
    store.logIn(store.saveStaff(null, name: 'Grace', role: Role.owner, pin: '1234'), '1234');
    await tester.pumpAndSettle();
    for (final tab in ['Sell', 'Orders', 'Stock', 'Menus', 'Vault', 'Analytics', 'Settings']) {
      await tester.tap(find.text(tab).last);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: tab);
    }
    await tester.tap(find.text('Data'));
    await tester.pumpAndSettle();
    expect(find.text('Everything saved'), findsOneWidget);
  });

  testWidgets('a server that is down shows why and lets you try again', (tester) async {
    final server = FakeServer(demo())..answer = (_) => 0;
    await tester.pumpWidget(CafeApp(store: CafeStore(api: server.api)));
    await tester.pumpAndSettle();
    expect(find.text('Cannot reach the server.'), findsOneWidget);
    server.answer = (_) => 200;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Who is using the tablet?'), findsOneWidget);
  });

  // Run with WRITE_EXAMPLE=1 to refresh the file after changing the data.
  test('the example for server makers still loads', () {
    final file = File('docs/bootstrap-example.json');
    if (Platform.environment['WRITE_EXAMPLE'] == '1') {
      final data = demo();
      data['expenses'] = (data['expenses'] as List).take(6).toList();
      data['dailySales'] = (data['dailySales'] as List).reversed.take(3).toList();
      file.writeAsStringSync('${const JsonEncoder.withIndent('  ').convert(data)}\n');
    }
    final data = ShopData.fromJson(jsonDecode(file.readAsStringSync()) as Json);
    expect(data.menuItems, isNotEmpty);
    expect(data.orders, isNotEmpty);
  });
}
