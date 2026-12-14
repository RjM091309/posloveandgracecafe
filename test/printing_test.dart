import 'dart:typed_data';

import 'package:cafe_pos/main.dart';
import 'package:cafe_pos/models.dart';
import 'package:cafe_pos/printing/escpos.dart';
import 'package:cafe_pos/printing/printer_link.dart';
import 'package:cafe_pos/store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'open_tab.dart';

class FakePrinter implements PrinterLink {
  FakePrinter([this.device]);
  static const jk = PrinterDevice('JK-5802H', '00:11:22:33:44:55');
  PrinterDevice? device;
  String? broken;
  final sent = <Uint8List>[];

  @override
  Future<List<PrinterDevice>> paired() async => [const PrinterDevice('Speaker', '1'), jk];
  @override
  Future<PrinterDevice?> chosen() async => device;
  @override
  Future<void> choose(PrinterDevice d) async => device = d;
  @override
  Future<void> openBluetoothSettings() async {}
  @override
  Future<void> send(PrinterDevice d, Uint8List bytes) async {
    if (broken != null) throw PrinterException(broken!);
    sent.add(bytes);
  }
}

/// The printed lines, without the style commands in front of each.
List<String> linesOf(Uint8List bytes) {
  final text = String.fromCharCodes(bytes).replaceAll(RegExp('\x1B@|\x1BE[\x00\x01]|\x1D![\x00\x01]|\x1Bp\x00\x19\xFA|\x1Bd\x04'), '');
  return text.split('\n')..removeLast();
}

bool hasKick(Uint8List b) => String.fromCharCodes(b).contains(String.fromCharCodes(drawerKick));

Future<CafeStore> sell(WidgetTester tester, FakePrinter printer, {String? method, void Function(CafeStore)? setUp}) async {
  tester.view.physicalSize = const Size(1280, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final store = CafeStore(link: printer);
  store.user = store.staff.first;
  store.startDay(0);
  setUp?.call(store);
  await tester.pumpWidget(CafeApp(store: store));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Americano').first);
  await tester.pumpAndSettle();
  await tester.tap(find.text('Add ₱110.00'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Pay now'));
  await tester.pumpAndSettle();
  if (method == null) {
    await tester.tap(find.text('Exact'));
  } else {
    await tester.tap(find.text(method));
  }
  await tester.pumpAndSettle();
  await tester.tap(find.text(method == null ? 'Complete sale' : 'Payment received'));
  await tester.pumpAndSettle();
  return store;
}

void main() {
  test('every receipt line fits the paper and is plain text', () {
    final store = CafeStore();
    store.printer.footer = 'Salamat po, Niño! Balik kayo sa susunod na linggo, may bago kaming inumin.';
    final order = Order(
      number: 1045,
      time: DateTime(2026, 12, 13, 9, 5),
      customer: 'Peña',
      cashier: 'Marvin',
      lines: [for (final m in store.menu) OrderLine(m, quantity: 12, sweetness: 50, addOns: store.addOns)],
    )
      ..paidAt = DateTime(2026, 12, 13, 9, 6)
      ..method = PayMethod.cash
      ..discount = 1000
      ..tendered = 10000000;
    for (final (mm, width) in [(58, 32), (80, 48)]) {
      store.printer.paperMm = mm;
      final lines = linesOf(receiptBytes(order, store.printer));
      for (final l in lines) {
        expect(l.length, lessThanOrEqualTo(width), reason: l);
        expect(l, matches(RegExp(r'^[ -~]*$')));
      }
      final total = lines.singleWhere((l) => l.startsWith('TOTAL'));
      expect(total, endsWith(' ${plainPeso(order.total)}'));
      expect(total.length, width);
      expect(lines, contains('Pena'));
      expect(lines.join(), isNot(contains('P${plainPeso(order.total)}')));
      expect(lines.join(' '), contains('Nino'));
    }
  });

  test('an unpaid bill says so', () {
    final store = CafeStore();
    final lines = linesOf(receiptBytes(store.unpaidOrders.firstOrNull ?? Order(number: 1, time: DateTime(2026), lines: [OrderLine(store.menu.first)]), store.printer));
    expect(lines.map((l) => l.trim()), contains('NOT YET PAID'));
  });

  testWidgets('a cash sale opens the vault and prints once', (tester) async {
    final printer = FakePrinter(FakePrinter.jk);
    await sell(tester, printer);
    expect(printer.sent, hasLength(1));
    expect(hasKick(printer.sent.single), isTrue);
    expect(linesOf(printer.sent.single).join(), contains('Americano'));
    expect(find.text('Receipt sent to printer'), findsOneWidget);

    await tester.tap(find.text('Print another copy'));
    await tester.pumpAndSettle();
    expect(printer.sent, hasLength(2));
    expect(hasKick(printer.sent.last), isFalse);
  });

  testWidgets('a GCash sale leaves the vault closed', (tester) async {
    final printer = FakePrinter(FakePrinter.jk);
    await sell(tester, printer, method: 'GCash');
    expect(hasKick(printer.sent.single), isFalse);
  });

  testWidgets('without automatic receipts a cash sale only opens the vault', (tester) async {
    final printer = FakePrinter(FakePrinter.jk);
    await sell(tester, printer, setUp: (s) => s.printer.autoPrint = false);
    expect(printer.sent.single, drawerKick);
    expect(find.text('Receipt sent to printer'), findsNothing);
  });

  testWidgets('a printer that is off does not stop the sale', (tester) async {
    final printer = FakePrinter(FakePrinter.jk)..broken = 'Cannot reach the printer.';
    final store = await sell(tester, printer);
    expect(store.orders.first.isPaid, isTrue);
    expect(find.text('Cannot reach the printer.'), findsOneWidget);
    expect(find.text('Open the vault with its key'), findsOneWidget);
    expect(find.text('Receipt sent to printer'), findsNothing);

    printer.broken = null;
    await tester.tap(find.text('Print receipt'));
    await tester.pumpAndSettle();
    expect(find.text('Cannot reach the printer.'), findsNothing);
    expect(find.text('Receipt sent to printer'), findsOneWidget);
  });

  for (final size in const [Size(1280, 800), Size(360, 640)]) {
    testWidgets('choose a printer in settings at $size', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final printer = FakePrinter();
      final store = CafeStore(link: printer);
      store.user = store.staff.first;
      await tester.pumpWidget(CafeApp(store: store));
      await tester.pumpAndSettle();
      await openTab(tester, 'Settings');
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Printer and vault').first);
      await tester.tap(find.text('Printer and vault').first);
      await tester.pumpAndSettle();
      expect(find.text('Not set up'), findsOneWidget);
      await tester.ensureVisible(find.text('Choose printer'));
      await tester.tap(find.text('Choose printer'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('JK-5802H'));
      await tester.pumpAndSettle();
      expect(store.device, FakePrinter.jk);
      expect(printer.device, FakePrinter.jk);
      await tester.ensureVisible(find.text('Print test receipt'));
      await tester.tap(find.text('Print test receipt'));
      await tester.pumpAndSettle();
      expect(linesOf(printer.sent.single).map((l) => l.trim()), contains('The printer works.'));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('cash in and cash out open the vault once saved', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final printer = FakePrinter(FakePrinter.jk);
    final store = CafeStore(link: printer);
    store.user = store.staff.first;
    await tester.pumpWidget(CafeApp(store: store));
    await tester.pumpAndSettle();
    await openTab(tester, 'Vault');
    await tester.pumpAndSettle();
    Future<void> move(String button) async {
      await tester.tap(find.text(button));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(0), '200');
      await tester.enterText(find.byType(TextField).at(1), 'Change');
      await tester.pumpAndSettle();
      if (button == 'Cash out') {
        await tester.tap(find.text('Choose one'));
        await tester.pumpAndSettle();
        await tester.tap(find.text(ExpenseCategory.ingredients.label).last);
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('Record ${button.toLowerCase()}'));
      await tester.pumpAndSettle();
    }

    final before = store.cashExpected;
    await tester.tap(find.text('Cash in'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(printer.sent, isEmpty);

    await move('Cash in');
    expect(printer.sent.single, drawerKick);
    expect(store.cashExpected, before + 20000);
    await move('Cash out');
    expect(printer.sent, hasLength(2));

    printer.broken = 'Cannot reach the printer.';
    await move('Cash in');
    expect(store.cashExpected, before + 20000, reason: 'recorded even when the vault stays shut');
    expect(find.textContaining('Open the vault with its key.'), findsOneWidget);
  });

  for (final (typed, opens) in const [('1500', 1), ('', 0)]) {
    testWidgets('starting the day with "$typed" opens the vault $opens times', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final printer = FakePrinter(FakePrinter.jk);
      final store = CafeStore(link: printer);
      store.user = store.staff.first;
      await tester.pumpWidget(CafeApp(store: store));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start day'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, typed);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Start day'));
      await tester.pumpAndSettle();
      expect(store.dayStarted, isTrue);
      expect(printer.sent, hasLength(opens));
    });
  }
}
