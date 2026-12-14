import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:cafe_pos/api/cafe_api.dart';
import 'package:cafe_pos/api/local_db.dart';
import 'package:cafe_pos/api/shop_data.dart';
import 'package:cafe_pos/main.dart';
import 'package:cafe_pos/models.dart';
import 'package:cafe_pos/store.dart';
import 'package:cafe_pos/widgets/gcash_qr.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'widget_test.dart' show start;

/// A tablet that cannot save, or cannot read its records.
class _Broken implements ShopApi {
  _Broken({this.onSend, this.onLoad});
  Object? onSend;
  final Object? onLoad;

  @override
  Future<ShopData> load(DateTime now) async => onLoad == null ? (CafeStore()..startDay(0)).data : throw onLoad!;

  @override
  Future<Json> send(Change c) async => onSend == null ? {} : throw onSend!;

  @override
  Future<List<Json>> orders(DateTime from, DateTime to) async => throw const ApiException('Cannot reach the server.');

  @override
  Future<(int, List<CashMove>)> cashHistory(DateTime from, DateTime to) async => (0, <CashMove>[]);

  @override
  void close() {}
}

Future<Uint8List> picture(int width, int height) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawRect(const Rect.fromLTWH(0, 0, 20, 20), Paint());
  final image = await recorder.endRecording().toImage(width, height);
  return (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
}

/// Mistakes that should not cost the shop money or records.
void main() {
  Future<void> tap(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  for (final size in const [Size(1280, 800), Size(800, 1280), Size(1024, 600), Size(360, 640)]) {
    testWidgets('everyone sees on every screen that something is not saved, at $size', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = _Broken(onSend: const ApiException('The disk is full.', temporary: true));
      final s = CafeStore(api: api);
      await tester.pumpWidget(CafeApp(store: s));
      await tester.pumpAndSettle();
      s.logIn(s.staff.last, '1111');
      await tester.pumpAndSettle();
      expect(find.textContaining('not saved'), findsNothing);
      s.moveCash('Change', 5000);
      await tester.pump(const Duration(milliseconds: 100));
      for (final tab in ['Orders', 'Stock', 'Vault', 'Sell']) {
        await tester.tap(find.text(tab).last);
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.textContaining('1 change is not saved'), findsOneWidget, reason: tab);
        expect(tester.takeException(), isNull, reason: tab);
      }
      api.onSend = null;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.textContaining('not saved'), findsNothing);
      s.dispose();
      await tester.pumpWidget(const SizedBox());
    });
  }

  test('an unexpected error does not stop saving or hide itself', () async {
    final api = _Broken(onSend: StateError('odd'));
    final s = CafeStore(api: api);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    s.moveCash('One', 100);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(s.unsaved, 1);
    api.onSend = null;
    s.moveCash('Two', 100);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(s.unsaved, 1, reason: 'the second went through');
    s.outbox!.retry();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(s.unsaved, 0);
  });

  testWidgets('records that cannot be read give a message, not an endless wait', (tester) async {
    final s = CafeStore(api: _Broken(onLoad: const FormatException('bad record')));
    await tester.pumpWidget(CafeApp(store: s));
    await tester.pumpAndSettle();
    expect(find.textContaining('The records could not be opened'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
  });

  test('an order left overnight does not hold up the new day', () async {
    sqfliteFfiInit();
    final folder = Directory.systemTemp.createTempSync('cafe_test');
    var now = DateTime.now();
    final s = CafeStore(
      api: LocalDb(starter: () => CafeStore().data, factory: databaseFactoryFfi, path: '${folder.path}/cafe.db'),
      clock: () => now,
    );
    Future<void> settled() async {
      while (s.loading || s.outbox!.waiting.isNotEmpty) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    }

    await settled();
    s.startDay(100000);
    s.addToCart(OrderLine(s.menu[1], size: s.sizes.last, addOns: [s.addOns.first], quantity: 2));
    s.customer = 'Joy';
    final total = s.cart.single.total;
    await settled();
    now = now.add(const Duration(days: 1));
    s.checkDay();
    await settled();
    expect(s.dayStarted, isFalse);
    expect((s.cart.single.total, s.cart.single.quantity, s.customer), (total, 2, 'Joy'));
    expect(s.menu, contains(s.cart.single.item), reason: 'the item just loaded, not the old one');
  });

  testWidgets('drinks still sell in another size when one cup has run out', (tester) async {
    final s = await start(tester, const Size(1280, 800));
    s.ingredient('cup12').stock = 0;
    s.clearCart();
    await tester.pumpAndSettle();
    final latte = s.menu.firstWhere((m) => m.id == 'latte');
    expect(s.canSell(latte), isTrue);
    await tap(tester, find.text(latte.name).first);
    await tap(tester, find.textContaining('Add ₱').last);
    expect(s.cart.single.size.cupId, 'cup16');
    s.ingredient('cup16').stock = 0;
    expect(s.canSell(latte), isFalse);
  });

  test('the last serving is not refused because of rounding', () {
    final s = CafeStore();
    s.ingredient('matcha').stock = 64;
    s.ingredient('cup16').stock = 500;
    final matcha = s.menu.firstWhere((m) => m.id == 'matcha');
    var sold = 0;
    while (s.addToCart(OrderLine(matcha, size: s.sizes.last))) {
      s.placeOrder();
      sold++;
    }
    expect((sold, s.ingredient('matcha').stock), (12, 0));
  });

  test('changing the menu does not change an order that was already placed', () {
    final s = CafeStore();
    final m = s.menu.firstWhere((m) => m.id == 'latte');
    s.addToCart(OrderLine(m, size: s.sizes.last));
    final o = s.placeOrder();
    final total = o.total;
    s.saveItem(m, name: 'Special', price: 99900, category: Category.pastry, iced: false);
    expect((o.total, o.lines.single.name, o.lines.single.isDrink), (total, 'Cafe Latte', true));
  });

  testWidgets('the keypad starts over after a button, and two quick taps sell once', (tester) async {
    final s = await start(tester, const Size(1280, 800));
    s.addToCart(OrderLine(s.menu.first));
    await tester.pumpAndSettle();
    await tap(tester, find.text('Pay now'));
    await tap(tester, find.text('₱500'));
    for (final d in ['2', '0', '0']) {
      await tap(tester, find.text(d).last);
    }
    expect(find.text('₱200.00'), findsOneWidget);
    expect(find.text('₱90.00'), findsOneWidget);
    final before = s.orders.length;
    final pay = tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Complete sale')).onPressed!;
    pay();
    pay();
    await tester.pumpAndSettle();
    expect(s.orders.length, before + 1);
    expect(s.orders.first.tendered, 20000);
  });

  testWidgets('saving without changes keeps every centavo', (tester) async {
    final s = await start(tester, const Size(1280, 800));
    final item = s.menu.first..price = 9925;
    final beans = s.ingredient('beans')
      ..unitCost = 35000 / 1500
      ..stock = 2400.128;
    s.clearCart();
    await tap(tester, find.text('Menus').last);
    await tap(tester, find.byIcon(Icons.edit_outlined).first);
    await tap(tester, find.text('Save'));
    expect(item.price, 9925);
    await tap(tester, find.text('Stock').last);
    await tap(tester, find.byTooltip('Edit ${beans.name}').first);
    await tap(tester, find.text('Save'));
    expect((beans.unitCost, beans.stock), (35000 / 1500, 2400.128));
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    await tap(tester, find.byTooltip('Edit ${beans.name}').first);
    await tester.enterText(find.byType(TextField).at(3), '0.0955');
    await tap(tester, find.text('Save'));
    expect(beans.unitCost, closeTo(9.55, .00001));
  });

  for (final size in const [Size(1280, 800), Size(360, 640)]) {
    testWidgets('an empty vault can be counted at $size', (tester) async {
      final s = await start(tester, size);
      final cash = s.cashExpected;
      await tap(tester, find.text('Vault').last);
      await tap(tester, find.text('The vault is empty'));
      expect(find.textContaining('short by ${peso(cash)}'), findsOneWidget);
      await tap(tester, find.text('Yes, it is empty'));
      expect(s.cashExpected, 0);
      expect(s.cashMoves.first.kind, CashKind.count);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a tablet left alone locks, and keeps the order', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var now = DateTime(2026, 5, 1, 9);
    final s = CafeStore(clock: () => now);
    Future<void> wait(int minutes) async {
      for (var i = 0; i < minutes; i++) {
        now = now.add(const Duration(minutes: 1));
        await tester.pump(const Duration(minutes: 1));
      }
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(CafeApp(store: s));
    await tester.pumpAndSettle();
    s.logIn(s.staff.first, '1234');
    s.startDay(0);
    s.addToCart(OrderLine(s.menu.first));
    await tester.pumpAndSettle();
    await wait(9);
    await tap(tester, find.text('Pay now'));
    await wait(9);
    expect(s.user, isNotNull, reason: 'a touch starts the wait over');
    await wait(1);
    expect(s.user, isNull);
    expect(find.text('Who is using the tablet?'), findsOneWidget);
    expect(find.text('Pay now'), findsNothing);
    expect(s.cart, hasLength(1));

    s.logIn(s.staff.first, '1234');
    s.updateSettings((x) => x.lockMinutes = 0);
    await tester.pumpAndSettle();
    await wait(60);
    expect(s.user, isNotNull);
  });

  testWidgets('the owner chooses when the tablet locks', (tester) async {
    final s = await start(tester, const Size(360, 640));
    await tap(tester, find.text('Settings').last);
    await tap(tester, find.text('Staff'));
    await tap(tester, find.text('30 min'));
    expect(s.settings.lockMinutes, 30);
    expect(tester.takeException(), isNull);
  });

  for (final size in const [Size(1280, 800), Size(1024, 600), Size(360, 640)]) {
    testWidgets('the GCash QR of the shop shows at payment at $size', (tester) async {
      final s = await start(tester, size);
      final png = (await tester.runAsync(() => picture(300, 400)))!;
      s.addToCart(OrderLine(s.menu.first));
      await tester.pumpAndSettle();
      if (find.text('View order (1)').evaluate().isNotEmpty) await tap(tester, find.text('View order (1)'));
      await tap(tester, find.text('Pay now'));
      await tap(tester, find.text('GCash'));
      expect(find.textContaining('printed GCash QR'), findsOneWidget);
      expect(find.byType(GcashQr), findsNothing);
      s.setGcashQr(png);
      await tester.pumpAndSettle();
      expect(find.byType(GcashQr), findsOneWidget);
      await tap(tester, find.byType(GcashQr));
      expect(tester.takeException(), isNull);
      await tester.tapAt(const Offset(4, 4));
      await tester.pumpAndSettle();
      await tap(tester, find.text('Payment received'));
      expect(s.orders.first.method, PayMethod.gcash);
    });
  }

  testWidgets('the QR picture can be changed and removed in Settings', (tester) async {
    final s = await start(tester, const Size(360, 640));
    await tap(tester, find.text('Settings').last);
    await tap(tester, find.text('Payment'));
    expect(find.text('Add picture'), findsOneWidget);
    s.setGcashQr((await tester.runAsync(() => picture(300, 400)))!);
    await tester.pumpAndSettle();
    expect(find.text('Change picture'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tap(tester, find.widgetWithText(TextButton, 'Remove'));
    await tap(tester, find.widgetWithText(FilledButton, 'Remove'));
    expect(s.gcashQr, isNull);
  });

  testWidgets('a big picture is made small, and other files are refused', (tester) async {
    await tester.runAsync(() async {
      final small = await smallPng(await picture(2400, 3200));
      final image = (await (await ui.instantiateImageCodec(small)).getNextFrame()).image;
      expect((image.width, image.height), (750, 1000));
      final tiny = await smallPng(await picture(2400, 3200), most: 100);
      expect(tiny.length, lessThan(small.length));
      await expectLater(smallPng(Uint8List.fromList([1, 2, 3])), throwsA(anything));
    });
  });

  test('the QR and who did what are still there after closing the app and in a backup', () async {
    sqfliteFfiInit();
    final folder = Directory.systemTemp.createTempSync('cafe_test');
    LocalDb db(String name) =>
        LocalDb(starter: () => CafeStore().data, factory: databaseFactoryFfi, path: '${folder.path}/$name');
    Future<CafeStore> open(LocalDb db) async {
      final s = CafeStore(api: db);
      while (s.loading) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(s.loadError, isNull);
      return s;
    }

    final first = db('a.db');
    final s = await open(first);
    s.logIn(s.saveStaff(null, name: 'Grace', role: Role.owner, pin: '1234'), '1234');
    s.setGcashQr(Uint8List.fromList([1, 2, 3]));
    s.moveCash('Change', 50000);
    s.restock(s.ingredient('milk'), 100, paid: 1000, fromVault: true);
    s.updateSettings((x) => x.lockMinutes = 5);
    while (s.outbox!.waiting.isNotEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    final other = db('b.db');
    await open(other);
    await other.restore(await first.backup());
    for (final again in [await open(first), await open(other)]) {
      expect(again.gcashQr, [1, 2, 3]);
      expect(again.settings.lockMinutes, 5);
      expect(again.cashMoves.map((m) => m.text), containsAll(['Change, by Grace', 'Restocked fresh milk, 100 ml, by Grace']));
      expect(again.expenses.single.by, 'Grace');
    }
  });
}
