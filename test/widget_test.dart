import 'package:cafe_pos/main.dart';
import 'package:cafe_pos/models.dart';
import 'package:cafe_pos/store.dart';
import 'package:cafe_pos/widgets/common.dart';
import 'package:cafe_pos/widgets/ingredient_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'open_tab.dart';

Future<CafeStore> start(WidgetTester tester, Size size, {bool dayStarted = true}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final store = CafeStore();
  store.user = store.staff.first;
  if (dayStarted) store.startDay(0);
  await tester.pumpWidget(CafeApp(store: store));
  await tester.pumpAndSettle();
  return store;
}

void main() {
  test('peso formats centavos', () {
    expect(peso(0), '₱0.00');
    expect(peso(123456789), '₱1,234,567.89');
    expect(peso(-15000), '-₱150.00');
  });

  for (final size in const [
    Size(1366, 768),
    Size(1280, 800),
    Size(800, 1280),
    Size(1024, 600),
    Size(600, 1024),
    Size(1024, 768),
    Size(768, 1024),
    Size(390, 844),
    Size(360, 640),
    Size(640, 360),
  ]) {
    testWidgets('every screen fits at $size', (tester) async {
      await start(tester, size);
      for (final tab in ['Orders', 'Stock', 'Menus', 'Vault', 'Analytics', 'Settings', 'Sell']) {
        await openTab(tester, tab);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: tab);
      }
    });

    testWidgets('cash sale at $size updates stock, vault and queue', (tester) async {
      final store = await start(tester, size);
      final beans = store.ingredient('beans').stock;
      final cash = store.cashExpected;

      await tester.tap(find.text('Americano').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add ₱110.00'));
      await tester.pumpAndSettle();
      if (find.text('View order (1)').evaluate().isNotEmpty) {
        await tester.tap(find.text('View order (1)'));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('Pay now'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('₱500'));
      await tester.tap(find.text('₱500'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Complete sale'));
      await tester.tap(find.text('Complete sale'));
      await tester.pumpAndSettle();

      expect(find.text('Give change'), findsOneWidget);
      expect(find.text('₱390.00'), findsWidgets);
      expect(store.ingredient('beans').stock, beans - 18);
      expect(store.cashExpected, cash + 11000);
      expect(store.orders.first.status, OrderStatus.preparing);
      expect(store.cart, isEmpty);
      expect(tester.takeException(), isNull);
    });
  }

  // The smallest phones, big screens, and the larger text sizes in the
  // phone's settings.
  for (final (size, text) in const [
    (Size(320, 568), 1.0),
    (Size(1920, 1080), 1.0),
    (Size(360, 640), 1.6),
    (Size(640, 360), 1.3),
    (Size(1280, 800), 1.6),
    (Size(800, 1280), 1.6),
  ]) {
    testWidgets('every screen fits at $size with text x$text', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = text;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await start(tester, size);
      for (final tab in ['Orders', 'Stock', 'Menus', 'Vault', 'Analytics', 'Settings', 'Sell']) {
        await openTab(tester, tab);
        expect(tester.takeException(), isNull, reason: tab);
      }
    });
  }

  testWidgets('cash-out counted as an expense reaches vault and analytics', (tester) async {
    final store = await start(tester, const Size(390, 844));
    final cash = store.cashExpected;
    final spent = store.buckets(Period.days).last.expenses;
    await openTab(tester, 'Vault');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cash out'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), '200');
    await tester.enterText(find.byType(TextField).at(1), 'Bought milk');
    await tester.pumpAndSettle();
    // It has to be said what the cash was for.
    final record = find.widgetWithText(FilledButton, 'Record cash out');
    expect(tester.widget<FilledButton>(record).onPressed, isNull);
    await tester.tap(find.text('Choose one'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(ExpenseCategory.ingredients.label).last);
    await tester.pumpAndSettle();
    await tester.tap(record);
    await tester.pumpAndSettle();
    expect(store.cashExpected, cash - 20000);
    expect(store.buckets(Period.days).last.expenses, spent + 20000);
  });

  testWidgets('a bank deposit leaves the vault but is not an expense', (tester) async {
    final store = await start(tester, const Size(1280, 800));
    final cash = store.cashExpected;
    final spent = store.buckets(Period.days).last.expenses;
    await openTab(tester, 'Vault');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cash out'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), '500');
    await tester.enterText(find.byType(TextField).at(1), 'Deposit');
    await tester.tap(find.text('Choose one'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Not an expense (bank deposit)').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Record cash out'));
    await tester.pumpAndSettle();
    expect(store.cashExpected, cash - 50000);
    expect(store.buckets(Period.days).last.expenses, spent);
  });

  testWidgets('every analytics period and the table fit on a small phone', (tester) async {
    await start(tester, const Size(360, 640));
    await openTab(tester, 'Analytics');
    await tester.pumpAndSettle();
    for (final p in Period.values) {
      await tester.tap(find.text(p.label));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Show table'));
      await tester.tap(find.text('Show table'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Show chart'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: p.label);
    }
  });

  test('period totals agree with categories and deposits are not expenses', () {
    final store = CafeStore();
    for (final p in Period.values) {
      final b = store.buckets(p);
      for (var i = 1; i < b.length; i++) {
        expect(b[i].start, b[i - 1].end);
      }
      final total = b.fold(0, (s, x) => s + x.expenses);
      final split = store.expensesByCategory(b.first.start, b.last.end).fold(0, (s, x) => s + x.$2);
      expect(split, total);
      expect(b.every((x) => x.sales >= 0), isTrue);
    }
    final before = store.buckets(Period.days).last.expenses;
    store.moveCash('Bank deposit', -50000);
    expect(store.buckets(Period.days).last.expenses, before);
    store.restock(store.ingredient('matcha'), 100);
    expect(store.buckets(Period.days).last.expenses, before + 65000);
  });

  for (final size in const [Size(1280, 800), Size(800, 1280), Size(360, 640)]) {
    testWidgets('add a recipe, give it an ingredient and sell it at $size', (tester) async {
      final store = await start(tester, size);
      await openTab(tester, 'Menus');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add menu'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Iced Mocha'), 'Long Black');
      await tester.enterText(find.widgetWithText(TextField, '₱ '), '99.50');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Add menu').last);
      await tester.pumpAndSettle();

      final item = store.menu.last;
      expect((item.name, item.price), ('Long Black', 9950));
      expect(store.servingsLeft(item), 0);

      // The picker opens by itself: tap several, change one's mind, save once.
      for (final name in ['Espresso beans', 'Fresh milk', 'Fresh milk', 'Filtered water']) {
        final tile = find.descendant(of: find.byType(IngredientPicker), matching: find.text(name));
        await tester.scrollUntilVisible(
          tile,
          80,
          scrollable: find.descendant(of: find.byType(GridView), matching: find.byType(Scrollable)).last,
        );
        await tester.ensureVisible(tile);
        await tester.pumpAndSettle();
        await tester.tap(tile);
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('Save (2)'));
      await tester.pumpAndSettle();
      expect(item.recipe.map((r) => r.ingredientId), ['beans', 'water']);
      expect(item.recipe.first.amount, 18);

      await tester.ensureVisible(find.text('18 g'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('18 g'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, '20');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(item.recipe.first.amount, 20);
      expect(store.addToCart(OrderLine(item)), isTrue);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('new ingredient form fits and saves on a small phone', (tester) async {
    final store = await start(tester, const Size(360, 640));
    await openTab(tester, 'Stock');
    await tester.pumpAndSettle();
    await tester.tap(find.text('New ingredient'));
    await tester.pumpAndSettle();
    for (final (i, text) in ['Hazelnut syrup', '750', '200', '0.45'].indexed) {
      await tester.enterText(find.byType(TextField).at(i), text);
    }
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add ingredient'));
    await tester.pumpAndSettle();
    final i = store.ingredients.last;
    expect((i.name, i.stock, i.unitCost), ('Hazelnut syrup', 750, 45));

    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();

    // It is unused, so it can be edited and then removed.
    final edit = find.text('Edit').last;
    await tester.scrollUntilVisible(find.text('Hazelnut syrup'), 200, scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(edit);
    await tester.pumpAndSettle();
    await tester.tap(edit);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(1), '500');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect((i.stock, i.unitCost), (500, 45));
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    await tester.tap(edit);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Remove ingredient'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove ingredient'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    expect(store.ingredients.contains(i), isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('restocking records the price paid', (tester) async {
    final store = await start(tester, const Size(800, 1280));
    final oat = store.ingredient('oat');
    final cash = store.cashExpected;
    await openTab(tester, 'Stock');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Restock').first); // Oat milk is the first low item.
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), '2000');
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Add stock')).onPressed, isNull);
    await tester.enterText(find.byType(TextField).at(1), '450.50');
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add stock'));
    await tester.pumpAndSettle();
    expect(oat.stock, 2900);
    expect(oat.unitCost, closeTo(22.525, .0001));
    expect(store.expenses.first.amount, 45050);
    expect(store.cashExpected, cash - 45050);
    expect(tester.takeException(), isNull);
  });

  for (final size in const [Size(1280, 800), Size(800, 1280), Size(360, 640)]) {
    testWidgets('pay later goes to the barista, then is paid from Orders at $size', (tester) async {
      final store = await start(tester, size);
      final cash = store.cashExpected;
      final beans = store.ingredient('beans').stock;
      final sales = store.buckets(Period.days).last.sales;
      store.addToCart(OrderLine(store.menu.first));
      await tester.pumpAndSettle();
      if (find.text('View order (1)').evaluate().isNotEmpty) {
        await tester.tap(find.text('View order (1)'));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('Pay later'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'Joy');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Send to barista'));
      await tester.pumpAndSettle();

      final order = store.orders.first;
      expect((order.customer, order.isPaid, order.status), ('Joy', false, OrderStatus.preparing));
      expect(store.cart, isEmpty);
      expect(store.ingredient('beans').stock, beans - 18);
      expect(store.cashExpected, cash);
      expect(store.buckets(Period.days).last.sales, sales);

      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      await openTab(tester, 'Orders');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Unpaid (2)'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Take payment ₱110.00'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Take payment ₱110.00'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Exact'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Exact'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Complete sale'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Complete sale'));
      await tester.pumpAndSettle();
      expect(order.isPaid, isTrue);
      expect(store.orders.where((o) => o.number == order.number).length, 1);
      expect(store.ingredient('beans').stock, beans - 18);
      expect(store.cashExpected, cash + 11000);
      expect(store.buckets(Period.days).last.sales, sales + 11000);
      expect(tester.takeException(), isNull);
    });
  }

  for (final size in const [Size(1280, 800), Size(800, 1280), Size(360, 640)]) {
    testWidgets('every settings section fits at $size', (tester) async {
      await start(tester, size);
      await openTab(tester, 'Settings');
      await tester.pumpAndSettle();
      for (final s in ['Printer and vault', 'Ordering', 'Payment', 'Add-ons', 'Shop and receipt']) {
        await tester.ensureVisible(find.text(s));
        await tester.pumpAndSettle();
        await tester.tap(find.text(s));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: s);
      }
    });
  }

  testWidgets('settings change how orders and payment work', (tester) async {
    final store = await start(tester, const Size(1280, 800));
    store.updateSettings(
      (s) => s
        ..payLater = false
        ..methods.clear()
        ..discountPercent = 10,
    );
    store.saveSize(store.sizes.last, label: 'Large', ounces: 16, extra: 4000);
    store.saveAddOn(null, const AddOn('Ube swirl', 2500, 'ube', 10));
    await tester.pumpAndSettle();
    expect(find.text('Pay later'), findsNothing);
    await tester.tap(find.text('Americano').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Large 16 oz +₱40'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ube swirl +₱25'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add ₱175.00'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pay now'));
    await tester.pumpAndSettle();
    expect(find.text('GCash'), findsNothing);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(find.text('₱157.50'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('add a cup size and sell in it', (tester) async {
    final store = await start(tester, const Size(360, 640));
    await openTab(tester, 'Settings');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Ordering'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ordering'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('New size'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New size'));
    await tester.pumpAndSettle();
    for (final (i, text) in ['Extra Large', '24', '45', '50', '8'].indexed) {
      await tester.enterText(find.byType(TextField).at(i), text);
    }
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add size'));
    await tester.pumpAndSettle();
    expect(store.sizes.map((s) => s.label), ['Regular', 'Large', 'Extra Large']);
    expect(store.ingredient(store.sizes.last.cupId).stock, 50);

    await openTab(tester, 'Sell');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Americano').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Extra Large 24 oz +₱45'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add ₱155.00'));
    await tester.pumpAndSettle();
    expect(store.cart.single.needs['beans'], 36);
    expect(tester.takeException(), isNull);
  });

  test('removing sizes keeps the shop working', () {
    final store = CafeStore();
    final latte = store.menu.firstWhere((m) => m.id == 'latte');
    store.saveSize(null, label: 'Small', ounces: 8, extra: -2000, cups: 30, cupCost: 400);
    expect(store.baseSize.label, 'Regular');
    store.addToCart(OrderLine(latte));
    store.removeSize(CupSize.regular);
    expect(store.cart, isEmpty);
    expect(store.ingredients.any((i) => i.id == 'cup12'), isFalse);
    expect(store.servingsLeft(latte), greaterThan(0));
    expect(store.costOf(latte), greaterThan(0));
    store.removeSize(CupSize.large);
    store.removeSize(store.sizes.single);
    expect(store.sizes.single.label, 'Small');
  });

  test('add-ons can be edited, removed, and free their ingredient', () {
    final store = CafeStore();
    final oat = store.addOns.firstWhere((a) => a.ingredientId == 'oat');
    store.saveAddOn(oat, const AddOn('Oat milk', 5000, 'oat', 80));
    expect(store.addOns[1].price, 5000);
    expect(store.removalBlock(store.ingredient('oat')), isNotNull);
    store.saveAddOn(store.addOns[1], null);
    expect(store.removalBlock(store.ingredient('oat')), isNull);
  });

  testWidgets('tabs, buttons and search share one height', (tester) async {
    await start(tester, const Size(1280, 800));
    expect(tester.getSize(find.byType(TextField).first).height, 48);
    for (final tab in ['Sell', 'Orders', 'Stock', 'Vault', 'Analytics']) {
      await openTab(tester, tab);
      await tester.pumpAndSettle();
      final controls = [
        ...find
            .descendant(
              of: find.byWidgetPredicate((w) => w is SegmentedButton),
              matching: find.byWidgetPredicate((w) => w is Material && w.type == MaterialType.button),
            )
            .evaluate(),
        ...find.byType(FilledButton).evaluate(),
      ];
      expect(controls, isNotEmpty);
      for (final c in controls) {
        final height = c.size!.height;
        // The two pay buttons are deliberately larger.
        expect(height, anyOf(48, 56), reason: '$tab: ${c.widget}');
      }
    }
  });

  test('ingredients in use cannot be removed', () {
    final store = CafeStore();
    final count = store.ingredients.length;
    for (final id in ['beans', 'oat', 'cup12']) {
      expect(store.removalBlock(store.ingredient(id)), isNotNull);
      store.removeIngredient(store.ingredient(id));
    }
    expect(store.ingredients.length, count);
    store.removeItem(store.menu.firstWhere((m) => m.id == 'iube'));
    store.removeIngredient(store.ingredient('ube'));
    expect(store.ingredients.length, count - 1);
  });

  test('price changes and removals leave past sales alone', () {
    final store = CafeStore();
    final latte = store.menu.firstWhere((m) => m.id == 'latte');
    int total() => store.buckets(Period.months).fold(0, (s, b) => s + b.sales);
    final before = total();
    store.saveItem(latte, name: 'Latte', price: 99900, category: latte.category, iced: latte.iced);
    expect(total(), before);
    store.addToCart(OrderLine(latte));
    store.removeItem(latte);
    expect(total(), before);
    expect(store.cart, isEmpty);
    expect(store.menu.contains(latte), isFalse);
  });

  test('cannot sell past available stock', () {
    final store = CafeStore();
    MenuItem item(String id) => store.menu.firstWhere((m) => m.id == id);
    expect(store.addToCart(OrderLine(item('matcha'))), isFalse);
    expect(store.addToCart(OrderLine(item('banana'), quantity: 4)), isTrue);
    expect(store.increase(store.cart.single), isFalse);
    expect(store.cart.single.quantity, 4);
  });

  test('a balanced count is recorded without changing the total', () {
    final store = CafeStore();
    final before = store.cashExpected;
    store.saveCount(before);
    expect(store.cashExpected, before);
    expect(store.cashMoves.first.amount, 0);
  });

  testWidgets('clearing an order asks first', (tester) async {
    final store = await start(tester, const Size(1280, 800));
    store.addToCart(OrderLine(store.menu.first));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Keep it'));
    await tester.pumpAndSettle();
    expect(store.cart, hasLength(1));
    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear order'));
    await tester.pumpAndSettle();
    expect(store.cart, isEmpty);
    expect(find.text('Order cleared'), findsOneWidget);
  });

  testWidgets('editing and removing a menu item says so', (tester) async {
    final store = await start(tester, const Size(1280, 800));
    await openTab(tester, 'Menus');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Edit name, price and category'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(find.textContaining(' updated'), findsOneWidget);
    final before = store.menu.length;
    await tester.tap(find.byTooltip('Remove from menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
    await tester.pumpAndSettle();
    expect(store.menu, hasLength(before - 1));
    expect(find.textContaining('removed from the menu'), findsOneWidget);
  });

  testWidgets('removing an add-on and staff says so', (tester) async {
    final store = await start(tester, const Size(1280, 800));
    await openTab(tester, 'Settings');
    await tester.pumpAndSettle();
    final addOn = store.addOns.first.name;
    for (final (section, name, message) in [
      ('Add-ons', addOn, 'Add-on $addOn removed'),
      ('Staff', 'Marvin', 'Marvin removed'),
    ]) {
      await tester.tap(find.text(section).first);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Remove $name'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
      await tester.pumpAndSettle();
      expect(find.text(message), findsOneWidget);
    }
  });

  testWidgets('adding to an order says so out of the way of the total, and buttons under it still work', (tester) async {
    for (final size in const [Size(800, 1280), Size(360, 640), Size(1280, 800)]) {
      final store = await start(tester, size);
      await tester.tap(find.text('Americano').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add ₱110.00'));
      await tester.pumpAndSettle();
      expect(store.cart, hasLength(1));
      expect(find.text('Americano added to the order'), findsOneWidget);
      // At the top of an upright screen, where the order is at the bottom; at the
      // bottom of a tablet held sideways, over the menu.
      final rect = tester.getRect(find.text('Americano added to the order'));
      if (size.height > size.width) {
        expect(rect.bottom, lessThan(size.height / 4));
      } else {
        expect(rect.top, greaterThan(size.height * 3 / 4));
        expect(rect.right, lessThan(tester.getRect(find.text('Current order')).left));
      }
      final pay = size.width < 700 ? 'View order (1)' : 'Pay now';
      await tester.tap(find.text(pay));
      await tester.pumpAndSettle();
      expect(find.text(size.width < 700 ? 'Pay now' : 'Complete sale'), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
      expect(find.text('Americano added to the order'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('marking an order ready and served asks first', (tester) async {
    final store = await start(tester, const Size(1280, 800));
    await openTab(tester, 'Orders');
    await tester.pumpAndSettle();
    int count(OrderStatus s) => store.orders.where((o) => o.status == s).length;
    for (final (button, from) in [('Mark ready', OrderStatus.preparing), ('Mark served', OrderStatus.ready)]) {
      final before = count(from);
      final onTicket = find.widgetWithText(FilledButton, button).first;
      await tester.ensureVisible(onTicket);
      await tester.tap(onTicket);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(count(from), before);
      await tester.tap(onTicket);
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text(button)));
      await tester.pumpAndSettle();
      expect(count(from), before - 1);
      expect(find.textContaining(button == 'Mark ready' ? ' is ready' : ' served'), findsWidgets);
    }
  });

  testWidgets('switching a setting says so', (tester) async {
    final store = await start(tester, const Size(1280, 800));
    await openTab(tester, 'Settings');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ordering').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Allow pay later'));
    await tester.pumpAndSettle();
    expect(store.settings.payLater, isFalse);
    expect(find.text('Allow pay later: off'), findsOneWidget);
  });

  testWidgets('a new menu item can only start from its own category', (tester) async {
    final store = await start(tester, const Size(1280, 1000));
    await openTab(tester, 'Menus');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add menu'));
    await tester.pumpAndSettle();
    final copy = find.byType(DropdownButtonFormField<MenuItem?>);
    List<String> offered() => [
      for (final i in tester
          .widget<DropdownButton<MenuItem?>>(find.descendant(of: copy, matching: find.byType(DropdownButton<MenuItem?>)))
          .items!)
        if (i.value != null) i.value!.name,
    ];
    List<String> inCategory(Category c) => [for (final m in store.menu) if (m.category == c) m.name];

    expect(offered(), inCategory(Category.hot));
    await tester.tap(copy);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cappuccino').last);
    await tester.pumpAndSettle();

    await tester.tap(find.byType(DropdownButtonFormField<Category>));
    await tester.pumpAndSettle();
    await tester.tap(find.text(Category.iced.label).last);
    await tester.pumpAndSettle();
    expect(offered(), inCategory(Category.iced));
    // The choice from the other category is dropped.
    expect(find.descendant(of: copy, matching: find.text('None, start empty')).hitTestable(), findsOneWidget);
  });

  for (final size in const [Size(1280, 800), Size(800, 1280), Size(360, 640)]) {
    testWidgets('cash is added to start the day and counted to close it at $size', (tester) async {
      final store = await start(tester, size, dayStarted: false);
      final sales = store.cashSales;
      final others = store.cashExpected - store.openingCash;
      Finder inDialog(String text) =>
          find.descendant(of: find.byType(AlertDialog).last, matching: find.widgetWithText(FilledButton, text));
      Future<void> tap(Finder f) async {
        await tester.ensureVisible(f);
        await tester.pumpAndSettle();
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      expect(find.text('The day has not started'), findsOneWidget);
      await tap(find.text('Vault').last);
      expect(find.text('End of day'), findsOneWidget);
      await tap(find.text('Start day').hitTestable());

      await tester.enterText(find.byType(TextField).last, '1800.50');
      await tester.pumpAndSettle();
      // On top of the ₱2,000.00 left from the day before.
      expect(find.text('₱3,800.50'), findsOneWidget);
      expect(find.textContaining('Short'), findsNothing);
      await tap(inDialog('Start day'));
      expect(store.dayStarted, isTrue);
      expect(store.openingCash, 380050);
      expect(store.cashSales, sales);
      expect(store.cashExpected, 380050 + others);
      expect(find.text('Start day'), findsNothing);
      expect(find.text('Start day by Mabot'), findsOneWidget);
      expect(find.text('+₱1,800.50'), findsOneWidget);
      expect(find.text('Left from the last day'), findsOneWidget);

      // Closing: the same count, against what should be there.
      final save = find.widgetWithText(FilledButton, 'Save count');
      expect(tester.widget<FilledButton>(save).onPressed, isNull);
      final twenties = find.ancestor(of: find.byTooltip('More ₱20'), matching: find.byType(AmountStepper));
      await tap(find.descendant(of: twenties, matching: find.text('0')));
      await tester.enterText(find.byType(TextField).last, '40');
      await tap(find.text('OK'));
      expect(find.descendant(of: twenties, matching: find.text('40')), findsOneWidget);
      await tap(find.byTooltip('More ₱200'));
      await tap(save);
      await tap(find.text('Count again'));
      expect(store.cashExpected, 380050 + others);
      await tap(save);
      await tap(find.text('Save anyway'));
      expect(store.cashExpected, 100000);
      expect(store.cashMoves.first.label, 'Cash count by Mabot: ₱1,000.00');
      expect(tester.widget<FilledButton>(save).onPressed, isNull, reason: 'emptied for the next count');

      await tap(find.text('Sell').last);
      expect(find.text('The day has not started'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('nothing is sold or paid before the day has started', (tester) async {
    final store = await start(tester, const Size(1280, 800), dayStarted: false);
    Future<void> tap(Finder f) async {
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    await tap(find.text('Americano').first);
    expect(find.text('Start the day first, then you can take orders.'), findsOneWidget);
    await tap(find.text('Cancel'));
    expect(find.byType(AlertDialog), findsNothing);
    expect(store.cart, isEmpty);

    await tap(find.text('Orders'));
    await tap(find.textContaining('Take payment'));
    await tap(find.text('Cancel'));
    expect(find.text('Cash'), findsNothing);

    await tap(find.text('Sell'));
    await tap(find.text('Americano').first);
    await tap(find.widgetWithText(FilledButton, 'Start day'));
    expect(store.dayStarted, isTrue);
    await tap(find.text('Add ₱110.00'));
    expect(store.cart, hasLength(1));
  });

  test('only real income and spending in the vault reach analytics', () {
    final store = CafeStore();
    (int, int) today() {
      final b = store.buckets(Period.days).last;
      return (b.sales, b.expenses);
    }

    final (sales, spent) = today();
    store.startDay(150000);
    store.moveCash('Added change', 20000);
    store.moveCash('Bank deposit', -50000);
    expect(today(), (sales, spent), reason: 'moving your own cash is not income or spending');

    store.addExpense(ExpenseCategory.ingredients, 'Bought milk', 30000, fromVault: true);
    expect(today(), (sales, spent + 30000));

    final cash = store.cashExpected;
    store.addToCart(OrderLine(store.menu.first));
    final order = store.placeOrder();
    expect(today(), (sales, spent + 30000), reason: 'not paid yet');
    store.payOrder(order, method: PayMethod.cash, discount: 0, tendered: order.total);
    expect(today(), (sales + order.total, spent + 30000));
    expect(store.cashExpected, cash + order.total);
  });

  for (final size in const [Size(1280, 800), Size(360, 640)]) {
    testWidgets('the owner sees cash history, a cashier does not, at $size', (tester) async {
      final store = await start(tester, size);
      await openTab(tester, 'Vault');
      await tester.pumpAndSettle();
      await tester.tap(find.text('History'));
      await tester.pumpAndSettle();
      expect(find.text('Not counted yet'), findsOneWidget);
      expect(find.text('Balanced'), findsOneWidget);
      await tester.ensureVisible(find.text('Short by ₱100.00'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Short by ₱100.00'));
      await tester.pumpAndSettle();
      expect(find.text('Cash count by Marvin: ₱6,300.00', skipOffstage: false), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byType(CloseButton));
      await tester.pumpAndSettle();

      expect(store.logIn(store.staff.last, '1111'), isTrue);
      await tester.pumpAndSettle();
      expect(find.text('Cash in'), findsOneWidget);
      expect(find.text('History'), findsNothing);
    });
  }
}
