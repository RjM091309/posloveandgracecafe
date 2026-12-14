import 'dart:io';

import 'package:cafe_pos/api/local_db.dart';
import 'package:cafe_pos/models.dart';
import 'package:cafe_pos/printing/escpos.dart';
import 'package:cafe_pos/store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'widget_test.dart' show start;

/// Voids, corrected expenses and old orders.
void main() {
  late Directory folder;
  setUpAll(sqfliteFfiInit);
  setUp(() => folder = Directory.systemTemp.createTempSync('cafe_test'));

  Future<CafeStore> open({DateTime? at}) async {
    final store = CafeStore(
      api: LocalDb(starter: () => CafeStore().data, factory: databaseFactoryFfi, path: '${folder.path}/cafe.db'),
      clock: () => at ?? DateTime.now(),
    );
    while (store.loading) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(store.loadError, isNull);
    return store;
  }

  Future<void> saved(CafeStore store) async {
    while (store.outbox!.waiting.isNotEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(store.unsaved, 0);
  }

  Order sell(CafeStore s, {PayMethod? method = PayMethod.cash, int discount = 0}) {
    expect(s.addToCart(OrderLine(s.menu.first)), isTrue);
    final o = s.placeOrder();
    if (method != null) {
      s.payOrder(o, method: method, discount: discount, tendered: o.subtotal - discount);
    }
    return o;
  }

  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final tomorrow = DateTime(now.year, now.month, now.day + 1);

  test('a voided sale leaves the vault, the sales and, when asked, the stock as before', () async {
    final s = await open();
    final owner = s.saveStaff(null, name: 'Grace', role: Role.owner, pin: '1234');
    s.startDay(100000);
    final kept = sell(s);
    final beans = s.ingredient('beans').stock;
    final cash = sell(s, discount: 1000);
    final gcash = sell(s, method: PayMethod.gcash);
    final later = sell(s, method: null);
    expect(s.salesBetween(today, tomorrow), 11000 + 10000 + 11000);

    s.voidOrder(cash, by: owner, reason: 'Entered twice', putBack: true);
    s.voidOrder(gcash, by: owner, reason: 'Wrong order');
    s.voidOrder(later, by: owner, reason: 'Customer cancelled', putBack: true);
    s.voidOrder(cash, by: owner, reason: 'Again', putBack: true);
    void check(CafeStore s) {
      expect(s.salesBetween(today, tomorrow), 11000);
      expect(s.topSellers(today, tomorrow).first.$2, 11000);
      expect(s.cashExpected, 100000 + 11000);
      expect(s.ingredient('beans').stock, beans - 18, reason: 'the GCash drink was already made');
      expect(s.unpaidOrders, isEmpty);
      expect(s.cashMoves.where((m) => m.amount == -10000).single.text, startsWith('Refund for order #'));
    }

    check(s);
    await saved(s);
    final again = await open();
    check(again);
    final o = (await again.ordersOn(today)).firstWhere((o) => o.id == cash.id);
    expect((o.voided!.by, o.voided!.reason, o.voided!.refund), ('Grace', 'Entered twice', 10000));

    final next = await open(at: now.add(const Duration(days: 1)));
    expect(next.orders.single.id, kept.id, reason: 'nothing left to do for the voided ones');
    expect(next.salesBetween(today, tomorrow), 11000);
    expect(next.cashExpected, 111000);
  });

  test('a GCash sale can be paid back in cash', () {
    final s = CafeStore();
    final cash = s.cashExpected;
    final o = sell(s, method: PayMethod.gcash);
    s.voidOrder(o, by: s.staff.first, reason: 'Wrong order', inCash: true);
    expect(s.cashExpected, cash - o.total);
  });

  test('an order of an earlier day can be found and voided', () async {
    final s = await open();
    final owner = s.saveStaff(null, name: 'Grace', role: Role.owner, pin: '1234');
    s.startDay(100000);
    final o = sell(s);
    s.advance(o);
    s.advance(o);
    await saved(s);

    final next = await open(at: now.add(const Duration(days: 1)));
    expect(next.orders, isEmpty);
    expect(await next.ordersOn(tomorrow), isEmpty);
    final found = (await next.ordersOn(today)).single;
    expect((found.number, found.total, found.lines.single.name), (o.number, o.total, 'Americano'));
    expect(next.salesBetween(today, tomorrow), o.total);
    next.voidOrder(found, by: owner, reason: 'Customer cancelled');
    expect(next.salesBetween(today, tomorrow), 0);
    expect(next.cashExpected, 100000);
    await saved(next);
    expect((await open(at: now.add(const Duration(days: 1)))).salesBetween(today, tomorrow), 0);
  });

  test('a sale that was paid but not served counts once', () async {
    final s = await open();
    s.startDay(0);
    final o = sell(s);
    await saved(s);
    final next = await open(at: now.add(const Duration(days: 1)));
    expect(next.orders.single.id, o.id, reason: 'still has to be served');
    expect(next.salesBetween(today, tomorrow), o.total);
    expect(next.topSellers(today, tomorrow).first.$2, o.total);
  });

  test('an expense can be corrected and removed, with its cash', () async {
    final s = await open();
    s.logIn(s.saveStaff(null, name: 'Grace', role: Role.owner, pin: '1234'), '1234');
    s.startDay(100000);
    s.addExpense(ExpenseCategory.other, 'Ice', 50000, fromVault: true);
    s.addExpense(ExpenseCategory.rent, 'Rent', 70000);
    final ice = s.expenses.last;
    expect(s.changesVault(ice), isTrue);
    s.editExpense(ice, category: ExpenseCategory.ingredients, label: 'Ice, 2 bags', amount: 5050);
    s.removeExpense(s.expenses.first);
    await saved(s);

    final again = await open();
    final e = again.expenses.single;
    expect((e.label, e.amount, e.by, e.category), ('Ice, 2 bags', 5050, 'Grace', ExpenseCategory.ingredients));
    expect(again.cashExpected, 100000 - 5050);
    again.removeExpense(e);
    expect(again.cashExpected, 100000);
    await saved(again);
    final last = await open();
    expect(last.expenses, isEmpty);
    expect(last.cashExpected, 100000);
  });

  test('correcting an expense leaves a vault that was counted after it', () {
    final s = CafeStore();
    s.addExpense(ExpenseCategory.other, 'Ice', 5000, fromVault: true);
    s.saveCount(123400);
    final e = s.expenses.first;
    expect(s.changesVault(e), isFalse);
    s.editExpense(e, category: e.category, label: e.label, amount: 7000);
    expect((s.expenses.first.amount, s.cashExpected), (7000, 123400));
    s.removeExpense(s.expenses.first);
    expect(s.cashExpected, 123400);
  });

  test('a voided order says so on paper', () {
    final s = CafeStore();
    final o = sell(s);
    s.voidOrder(o, by: s.staff.first, reason: 'Wrong order');
    expect(String.fromCharCodes(receiptBytes(o, s.printer)), contains('VOID'));
  });

  Future<void> tap(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  for (final size in const [Size(1280, 800), Size(800, 1280), Size(1024, 600), Size(360, 640)]) {
    testWidgets('a cashier voids an order only with the PIN of an owner, at $size', (tester) async {
      final s = await start(tester, size);
      expect(s.logIn(s.staff.last, '1111'), isTrue);
      final cash = s.cashExpected;
      final milk = s.ingredient('milk').stock;
      await tester.pumpAndSettle();
      await tap(tester, find.text('Orders').last);
      await tap(tester, find.text('Past orders'));
      expect(find.text('Today'), findsOneWidget);
      // Mark's order: paid in cash, not made yet.
      await tap(tester, find.text('#1044 Mark').last);
      expect(find.text('Receipt #1044'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tap(tester, find.text('Void order'));

      final order = s.orders.firstWhere((o) => o.number == 1044);
      final button = find.widgetWithText(FilledButton, 'Void order');
      expect(find.textContaining('comes out of the vault'), findsOneWidget);
      await tester.enterText(find.byType(TextField).last, '1111');
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(button).onPressed, isNull, reason: 'no reason yet');
      await tap(tester, find.text('Customer cancelled'));
      await tap(tester, button);
      expect(find.text('That is not the PIN of an owner.'), findsOneWidget);
      expect(order.isVoid, isFalse);

      await tester.enterText(find.byType(TextField).last, '1234');
      await tester.pumpAndSettle();
      await tap(tester, button);
      expect(order.isVoid, isTrue);
      expect(order.voided!.by, 'Mabot');
      expect(s.user!.name, 'Marvin', reason: 'the cashier stays logged in');
      expect(s.cashExpected, cash - order.total);
      expect(s.ingredient('milk').stock, greaterThan(milk));
      expect(find.text('Void order'), findsNothing);
      expect(find.textContaining('by Mabot'), findsOneWidget);
      await tester.tap(find.byType(CloseButton).last);
      await tester.pumpAndSettle();
      expect(find.text('Void'), findsOneWidget);
      await tester.tap(find.byTooltip('Day before'));
      await tester.pumpAndSettle();
      expect(find.text('No orders on this day.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('an expense is edited and removed at $size', (tester) async {
      final s = await start(tester, size);
      final cash = s.cashExpected;
      await tap(tester, find.text('Analytics').last);
      await tap(tester, find.byTooltip('Edit Bought ice'));
      expect(find.textContaining('the vault total changes too'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, '99.50');
      await tester.pumpAndSettle();
      await tap(tester, find.widgetWithText(FilledButton, 'Save'));
      expect(s.expenses.first.amount, 9950);
      expect(s.cashExpected, cash + 15000 - 9950);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      await tap(tester, find.byTooltip('Edit Bought ice'));
      await tap(tester, find.text('Remove expense'));
      expect(find.textContaining('The cash goes back'), findsOneWidget);
      await tap(tester, find.widgetWithText(FilledButton, 'Remove'));
      expect(find.byTooltip('Edit Bought ice'), findsNothing);
      expect(s.cashExpected, cash + 15000);
      expect(tester.takeException(), isNull);
    });
  }
}
