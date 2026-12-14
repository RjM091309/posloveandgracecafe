import 'package:flutter_test/flutter_test.dart';

/// Opens a tab by its name: scrolls the side tabs to it, or opens More on a
/// phone held upright when the tab is kept there.
Future<void> openTab(WidgetTester tester, String name) async {
  if (find.text(name).evaluate().isEmpty) {
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
  }
  final tab = find.text(name).last;
  await tester.ensureVisible(tab);
  await tester.pumpAndSettle();
  await tester.tap(tab);
  await tester.pumpAndSettle();
}
