import 'package:cafe_pos/api/cafe_api.dart';
import 'package:cafe_pos/api/shop_data.dart';
import 'package:cafe_pos/main.dart';
import 'package:cafe_pos/models.dart';
import 'package:cafe_pos/store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'open_tab.dart';

class _Api implements ShopApi {
  final loads = <DateTime>[];

  @override
  Future<ShopData> load(DateTime now) async {
    loads.add(now);
    return CafeStore().data;
  }

  @override
  Future<Json> send(Change c) async => {};

  @override
  Future<(int, List<CashMove>)> cashHistory(DateTime from, DateTime to) async => (0, <CashMove>[]);

  @override
  Future<List<Json>> orders(DateTime from, DateTime to) async => [];

  @override
  void close() {}
}

class _Probe extends StatelessWidget {
  const _Probe(this.builds);
  final List<int> builds;

  @override
  Widget build(BuildContext context) {
    builds.add(Cafe.of(context).cashExpected);
    return const SizedBox();
  }
}

void main() {
  testWidgets('a hidden tab waits with changes until it is shown', (tester) async {
    final store = CafeStore();
    final builds = <int>[];
    final probe = _Probe(builds);
    Widget tab({required bool active}) => Cafe(store: store, active: active, child: probe);

    await tester.pumpWidget(tab(active: false));
    final before = store.cashExpected;
    store.moveCash('Change', 5000);
    await tester.pump();
    expect(builds, [before]);

    await tester.pumpWidget(tab(active: true));
    expect(builds, [before, before + 5000]);
    store.moveCash('Change', 5000);
    await tester.pump();
    expect(builds.last, before + 10000);
  });

  testWidgets('a tab shows what was changed on another tab', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final store = CafeStore();
    store.user = store.staff.first;
    await tester.pumpWidget(CafeApp(store: store));
    await openTab(tester, 'Vault');
    await tester.pumpAndSettle();
    await openTab(tester, 'Sell');
    await tester.pumpAndSettle();
    store.moveCash('From the owner', 12300);
    await tester.pumpAndSettle();
    await openTab(tester, 'Vault');
    await tester.pumpAndSettle();
    expect(find.text('From the owner, by Mabot'), findsOneWidget);
    expect(find.text(peso(store.cashExpected)), findsWidgets);
  });

  testWidgets('a new day starts by itself at midnight, but not over an open dialog', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var now = DateTime(2026, 5, 1, 23, 58);
    final api = _Api();
    final store = CafeStore(api: api, clock: () => now);
    await tester.pumpWidget(CafeApp(store: store));
    await tester.pumpAndSettle();
    store.logIn(store.staff.first, '1234');
    await tester.pumpAndSettle();

    await tester.pump(const Duration(minutes: 1));
    expect(api.loads, hasLength(1));

    await tester.tap(find.byTooltip('Log out'));
    await tester.pumpAndSettle();
    now = DateTime(2026, 5, 2, 0, 1);
    await tester.pump(const Duration(minutes: 1));
    expect(api.loads, hasLength(1));

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(minutes: 1));
    await tester.pumpAndSettle();
    expect(api.loads.last.day, 2);
    expect(find.text('New order'), findsOneWidget);
  });
}
