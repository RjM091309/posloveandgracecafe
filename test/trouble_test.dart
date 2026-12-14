import 'dart:convert';
import 'dart:io';

import 'package:cafe_pos/api/backup_folder.dart';
import 'package:cafe_pos/api/cafe_api.dart';
import 'package:cafe_pos/api/local_db.dart';
import 'package:cafe_pos/api/shop_data.dart';
import 'package:cafe_pos/main.dart';
import 'package:cafe_pos/models.dart';
import 'package:cafe_pos/store.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'safety_test.dart' show picture;
import 'widget_test.dart' show start;

/// Sample data that can be told to fail.
class _Shop implements ShopApi {
  Object? onSend;
  Object? onHistory;
  Future<List<Json>> Function()? onOrders;
  final sent = <String>[];

  @override
  Future<ShopData> load(DateTime now) async => (CafeStore()..startDay(0)).data;

  @override
  Future<Json> send(Change c) async {
    if (onSend case final e?) throw e;
    sent.add('${c.method} ${c.path}');
    return {};
  }

  @override
  Future<List<Json>> orders(DateTime from, DateTime to) async => await onOrders?.call() ?? [];

  @override
  Future<(int, List<CashMove>)> cashHistory(DateTime from, DateTime to) async =>
      onHistory == null ? (0, <CashMove>[]) : throw onHistory!;

  @override
  void close() {}
}

class _OddFolder implements BackupFolder {
  @override
  Future<String> save(String name, Uint8List bytes) async => throw StateError('odd');

  @override
  Future<List<String>> names() async => [];

  @override
  Future<void> delete(List<String> names) async {}
}

/// When something goes wrong, nothing is lost and someone is told.
void main() {
  setUpAll(sqfliteFfiInit);

  Future<void> tap(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  Future<CafeStore> open(WidgetTester tester, _Shop api, {Size size = const Size(1280, 800)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final s = CafeStore(api: api);
    await tester.pumpWidget(CafeApp(store: s));
    await tester.pumpAndSettle();
    s.logIn(s.staff.first, '1234');
    await tester.pumpAndSettle();
    return s;
  }

  Future<void> wait() => Future<void>.delayed(const Duration(milliseconds: 20));

  test('records that could not be opened once can be opened on the next try', () async {
    final folder = Directory.systemTemp.createTempSync('cafe_test');
    // In the way of the file, so opening it fails.
    final block = Directory('${folder.path}/cafe.db')..createSync();
    final s = CafeStore(
      api: LocalDb(starter: () => CafeStore().data, factory: databaseFactoryFfi, path: block.path),
    );
    while (s.loading) {
      await wait();
    }
    expect(s.loadError, isNotNull);
    block.deleteSync();
    await s.reload();
    expect(s.loadError, isNull);
    expect(s.menu, isNotEmpty);
  });

  group('changes that were refused', () {
    late Object? problem;
    late List<Change> sent;
    late Outbox box;
    setUp(() {
      problem = const ApiException('No.');
      sent = [];
      box = Outbox((c) async {
        if (problem case final e?) throw e;
        sent.add(c);
        return {};
      }, () {});
    });

    test('a newer edit keeps what only the refused one said', () async {
      box.add(Change('PUT', '/ingredients/milk', {'id': 'milk', 'name': 'Milk', 'stock': 500}, 'Milk'));
      await wait();
      expect(box.refused, hasLength(1));
      problem = null;
      box.add(Change('PUT', '/ingredients/milk', {'id': 'milk', 'name': 'Fresh milk'}, 'Fresh milk'));
      await wait();
      expect(box.refused, isEmpty);
      expect(sent.single.body, {'id': 'milk', 'name': 'Fresh milk', 'stock': 500});
    });

    test('trying again does not bring back what was removed since', () async {
      box.add(Change('PUT', '/add-ons/oat', {'id': 'oat'}, 'Oat milk'));
      await wait();
      problem = null;
      box
        ..add(Change('DELETE', '/add-ons/oat', null, 'Oat milk'))
        ..retry();
      await wait();
      expect([for (final c in sent) c.method], ['DELETE']);
    });

    test('trying again does not remove what was added since', () async {
      box.add(Change('DELETE', '/files/gcash-qr', null, 'GCash QR'));
      await wait();
      problem = null;
      box
        ..add(Change('PUT', '/files/gcash-qr', {'data': 'x'}, 'GCash QR'))
        ..retry();
      await wait();
      expect([for (final c in sent) c.method], ['PUT']);
    });

    test('a refusal means the connection works again', () async {
      problem = const ApiException('Cannot reach the server.', temporary: true);
      box.add(Change('PUT', '/settings', {}, 'Settings'));
      await wait();
      expect(box.error, isNotNull);
      problem = const ApiException('No.');
      box.retry();
      await wait();
      expect((box.error, box.refused.length), (null, 1));
    });

    test('a reply that cannot be used does not take the next change with it', () async {
      problem = null;
      box
        ..add(Change('POST', '/orders', {}, 'One', onReply: (_) => throw StateError('odd')))
        ..add(Change('POST', '/orders', {}, 'Two'))
        ..add(Change('POST', '/orders', {}, 'Three'));
      await wait();
      expect([for (final c in sent) c.label], ['One', 'Two', 'Three']);
      expect(box.waiting, isEmpty);
    });
  });

  testWidgets('old orders that cannot be read give a message, not an endless wait', (tester) async {
    final api = _Shop()
      ..onOrders = () async => [
        {'id': 'odd'},
      ];
    await open(tester, api);
    await tap(tester, find.text('Orders').last);
    await tap(tester, find.text('Past orders'));
    expect(find.text('Try again'), findsOneWidget);
    api.onOrders = null;
    await tap(tester, find.text('Try again'));
    expect(find.text('Try again'), findsNothing);
  });

  testWidgets('the cash history says when it cannot be read, and shows older days', (tester) async {
    final api = _Shop()..onHistory = StateError('odd');
    await open(tester, api);
    await tap(tester, find.text('Vault').last);
    await tap(tester, find.text('History'));
    expect(find.text('Try again'), findsOneWidget);
    api.onHistory = null;
    await tap(tester, find.text('Try again'));
    expect(find.text('Today'), findsWidgets);
    expect(tester.takeException(), isNull);
    await tap(tester, find.text('Show older'));
    expect(find.textContaining('Last 62 days'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an old order is refunded once, also while nothing can be saved', (tester) async {
    final yesterday = DateTime.now().subtract(const Duration(days: 1));
    final old = Order(number: 7, lines: [OrderLine(CafeStore().menu.first)], time: yesterday, status: OrderStatus.done)
      ..paidAt = yesterday
      ..method = PayMethod.cash
      ..tendered = 11000;
    final saved = orderToJson(old);
    final api = _Shop()..onOrders = () async => [jsonDecode(jsonEncode(saved)) as Json];
    final s = await open(tester, api);
    api.onSend = const ApiException('The disk is full.');
    final cash = s.cashExpected;
    final served = s.orders.length;
    for (var i = 0; i < 2; i++) {
      final found = (await s.ordersOn(yesterday)).singleWhere((o) => o.number == 7);
      s.voidOrder(found, by: s.staff.first, reason: 'Wrong order');
      await tester.pumpAndSettle();
    }
    expect(s.cashExpected, cash - 11000);
    expect(s.orders.where((o) => !o.isVoid), hasLength(served));
  });

  test('what was taken from stock is put back, also when the recipe has changed', () async {
    final folder = Directory.systemTemp.createTempSync('cafe_test');
    final s = CafeStore(
      api: LocalDb(starter: () => CafeStore().data, factory: databaseFactoryFfi, path: '${folder.path}/cafe.db'),
    );
    Future<void> settled() async {
      while (s.loading || s.outbox!.waiting.isNotEmpty) {
        await wait();
      }
    }

    await settled();
    final owner = s.saveStaff(null, name: 'Grace', role: Role.owner, pin: '1234');
    final beans = s.ingredient('beans').stock;
    for (final restart in [false, true]) {
      final item = s.menu.first;
      s.addToCart(OrderLine(item));
      final id = s.placeOrder().id;
      s.setRecipeAmount(item, item.recipe.first, item.recipe.first.amount + 30);
      await settled();
      if (restart) await s.reload();
      s.voidOrder(s.orders.firstWhere((o) => o.id == id), by: owner, reason: 'Wrong order', putBack: true);
      expect(s.ingredient('beans').stock, beans, reason: 'restart: $restart');
      await settled();
    }
    await s.reload();
    expect(s.ingredient('beans').stock, beans);
  });

  test('an unexpected problem with the daily copy is shown, not hidden', () async {
    final folder = Directory.systemTemp.createTempSync('cafe_test');
    final db = LocalDb(
      starter: () => CafeStore().data,
      factory: databaseFactoryFfi,
      path: '${folder.path}/cafe.db',
      folder: _OddFolder(),
    );
    final s = CafeStore(api: db);
    while (s.loading) {
      await wait();
    }
    s.saveStaff(null, name: 'Grace', role: Role.owner, pin: '1234');
    while (s.outbox!.waiting.isNotEmpty) {
      await wait();
    }
    await db.saveCopy();
    expect(db.copy.value.problem, isNotNull);
    db.close();
  });

  testWidgets('the back button does not close the app and lose the order', (tester) async {
    var closed = false;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'SystemNavigator.pop') closed = true;
      return null;
    });
    final s = await start(tester, const Size(1280, 800));
    s.addToCart(OrderLine(s.menu.first));
    await tester.pumpAndSettle();
    await tap(tester, find.text('Pay now'));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Complete sale'), findsNothing, reason: 'it still closes a dialog');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(closed, isFalse);
    expect(find.text('Current order'), findsOneWidget);
    expect(s.cart, hasLength(1));
    await tester.pump(const Duration(seconds: 5));
  });

  for (final size in const [Size(1280, 800), Size(360, 640)]) {
    testWidgets('a tablet with the wrong date says so at $size', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      var now = DateTime(2015);
      final s = CafeStore(api: _Shop(), clock: () => now);
      await tester.pumpWidget(CafeApp(store: s));
      await tester.pumpAndSettle();
      s.logIn(s.staff.first, '1234');
      await tester.pumpAndSettle();
      expect(find.textContaining('Jan 1, 2015'), findsOneWidget);
      expect(tester.takeException(), isNull);
      // Set right in Android's settings, then back to the app.
      now = DateTime.now();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.textContaining('Check the date'), findsNothing);
    });
  }

  testWidgets('a small QR picture still gets bigger when it is tapped', (tester) async {
    final s = await start(tester, const Size(800, 1280));
    s.setGcashQr((await tester.runAsync(() => picture(200, 200)))!);
    s.addToCart(OrderLine(s.menu.first));
    await tester.pumpAndSettle();
    await tap(tester, find.text('Pay now'));
    await tap(tester, find.text('GCash'));
    await tap(tester, find.bySemanticsLabel('Show the GCash QR bigger'));
    expect(tester.getSize(find.byType(Image).last).shortestSide, greaterThan(500));
  });

  testWidgets('throwing away changes is asked first, and said after', (tester) async {
    final api = _Shop()..onSend = const ApiException('No.');
    final s = await open(tester, api);
    s.updateSettings((x) => x.discountPercent = 35);
    await tester.pumpAndSettle();
    await tap(tester, find.text('Settings').last);
    await tap(tester, find.text('Data'));
    await tap(tester, find.text('Discard these and reload'));
    expect(s.settings.discountPercent, 35);
    await tap(tester, find.text('Discard'));
    expect(s.settings.discountPercent, 20);
    expect(find.textContaining('Reloaded'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });
}
