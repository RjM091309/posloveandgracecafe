import 'package:cafe_pos/main.dart';
import 'package:cafe_pos/models.dart';
import 'package:cafe_pos/store.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'open_tab.dart';

void main() {
  Future<void> open(WidgetTester tester, CafeStore store, [Size size = const Size(1280, 800)]) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(CafeApp(store: store));
    await tester.pumpAndSettle();
  }

  Future<void> tapKeys(WidgetTester tester, String digits) async {
    for (final d in digits.split('')) {
      await tester.ensureVisible(find.text(d).last);
      await tester.tap(find.text(d).last);
      await tester.pumpAndSettle();
    }
    // The last number opens after a short pause.
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
  }

  for (final size in const [Size(1280, 800), Size(800, 1280), Size(1024, 600), Size(360, 640)]) {
    testWidgets('a cashier logs in and sees only the counter at $size', (tester) async {
      final store = CafeStore();
      await open(tester, store, size);
      await tester.tap(find.text('Marvin'));
      await tester.pumpAndSettle();
      await tapKeys(tester, '1234');
      expect(find.text('Wrong PIN. Try again.'), findsOneWidget);
      await tapKeys(tester, '1111');
      for (final tab in ['Sell', 'Orders', 'Stock', 'Vault']) {
        expect(find.text(tab), findsWidgets, reason: tab);
      }
      for (final tab in ['Menus', 'Analytics', 'Settings']) {
        expect(find.text(tab), findsNothing, reason: tab);
      }
      store.addToCart(OrderLine(store.menu.first));
      await tester.tap(find.byTooltip('Log out'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(store.user, isNotNull);
      await tester.tap(find.byTooltip('Log out'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Log out'));
      await tester.pumpAndSettle();
      expect(find.text('Who is using the tablet?'), findsOneWidget);
      expect(store.cart, isNotEmpty);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('first start sets up the owner, and the code replaces a forgotten PIN', (tester) async {
    final store = CafeStore()..staff.clear();
    await open(tester, store);
    await tester.enterText(find.byType(TextField), 'Joy');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    await tapKeys(tester, '2580');
    await tapKeys(tester, '2581');
    expect(find.text('The two PINs are different. Choose again.'), findsOneWidget);
    await tapKeys(tester, '2580');
    await tapKeys(tester, '2580');
    final code = tester.widget<Text>(find.textContaining(RegExp(r'^\d{4} \d{4}$'))).data!.replaceAll(' ', '');
    await tester.tap(find.text('I wrote it down'));
    await tester.pumpAndSettle();
    expect((store.user!.name, store.isOwner), ('Joy', true));

    store.logOut();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Joy'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Forgot PIN?'));
    await tester.pumpAndSettle();
    await tapKeys(tester, code);
    await tapKeys(tester, '7777');
    await tapKeys(tester, '7777');
    expect(store.user!.name, 'Joy');
    expect(store.staff.single.checks('7777'), isTrue);
    expect(store.staff.single.checks('2580'), isFalse);
  });

  testWidgets('the keyboard works, and wrong tries are slowed down', (tester) async {
    final store = CafeStore();
    await open(tester, store);
    await tester.tap(find.text('Mabot'));
    await tester.pumpAndSettle();
    for (final k in [LogicalKeyboardKey.digit1, LogicalKeyboardKey.digit2, LogicalKeyboardKey.digit3]) {
      await tester.sendKeyEvent(k);
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.digit4);
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    expect(store.user!.name, 'Mabot');
    store.logOut();
    final grace = store.staff.first;
    for (var i = 0; i < 5; i++) {
      expect(store.logIn(grace, '0000'), isFalse);
    }
    expect(store.lockedFor, greaterThan(25));
    expect(store.logIn(grace, '1234'), isFalse);
  });

  testWidgets('the owner adds staff in Settings', (tester) async {
    final store = CafeStore();
    store.logIn(store.staff.first, '1234');
    await open(tester, store);
    await openTab(tester, 'Settings');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Staff'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add staff'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(find.byType(TextField).evaluate().length - 2), 'Liza');
    await tester.enterText(find.byType(TextField).last, '4321');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Add staff').last);
    await tester.pumpAndSettle();
    expect(store.staff.last.name, 'Liza');
    expect(store.staff.last.role, Role.cashier);
    expect(store.staff.last.checks('4321'), isTrue);
    store.removeStaff(store.staff.first);
    expect(store.staff.length, 3, reason: 'the last owner stays');
  });

  for (final size in const [Size(1280, 800), Size(800, 1280), Size(360, 640)]) {
    testWidgets('a new install warns about missing stock at $size', (tester) async {
      final store = CafeStore()..clearSamples();
      store.logIn(store.saveStaff(null, name: 'Joy', role: Role.owner, pin: '1234'), '1234');
      await open(tester, store, size);
      expect(find.textContaining('ingredients have no stock'), findsOneWidget);
      await tester.tap(find.text('Americano').first);
      await tester.pumpAndSettle();
      expect(find.text('Americano cannot be sold yet'), findsOneWidget);
      expect(find.text('has 0, needs 18 g'), findsOneWidget);
      await tester.tap(find.text('Go to Stock').last);
      await tester.pumpAndSettle();
      expect(find.text('To sell Americano, add these 3'), findsOneWidget);
      expect(find.text('Needs 18 g more'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Espresso beans')).dy,
        lessThan(tester.getTopLeft(find.text('Fresh milk').first).dy),
      );
      for (final id in ['beans', 'water', 'cup12']) {
        store.restock(store.ingredient(id), 5000, paid: 100000);
      }
      await tester.pumpAndSettle();
      await tester.tap(find.text('Americano can be sold now'));
      await tester.pumpAndSettle();
      expect(store.restockingFor, isNull);
      await openTab(tester, 'Stock');
      await tester.pumpAndSettle();
      expect(find.text('No stock'), findsWidgets);
      for (final tab in ['Menus', 'Orders', 'Vault', 'Analytics', 'Settings']) {
        await openTab(tester, tab);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: tab);
      }
      for (final i in store.ingredients) {
        store.restock(i, 5000, paid: 100000);
      }
      expect(store.withoutStock, isEmpty);
      expect(store.withoutCost, isEmpty);
    });
  }

  test('orders remember who took them', () {
    final store = CafeStore();
    store.logIn(store.staff.last, '1111');
    store.addToCart(OrderLine(store.menu.first));
    expect(store.placeOrder().cashier, 'Marvin');
  });
}
