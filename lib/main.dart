import 'dart:async';
import 'dart:math';
import 'dart:ui' show DisplayFeatureType;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api/backup_folder.dart';
import 'api/cafe_api.dart';
import 'api/local_db.dart';
import 'models.dart';
import 'printing/printer_link.dart';
import 'screens/analytics_screen.dart';
import 'screens/ingredients_screen.dart';
import 'screens/login_screen.dart';
import 'screens/menus_screen.dart';
import 'screens/order_screen.dart';
import 'screens/queue_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/vault_screen.dart';
import 'store.dart';
import 'theme.dart';
import 'widgets/common.dart';

/// Set when building: `--dart-define=API_URL=https://example.com`.
/// Empty means no server: the tablet keeps its own records, and the web
/// preview runs on sample data.
const _apiUrl = String.fromEnvironment('API_URL');

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  _fullScreen();
  final android = !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  final ShopApi? api = _apiUrl.isNotEmpty
      ? CafeApi(_apiUrl)
      : kIsWeb
      ? null
      : LocalDb(starter: () => (CafeStore()..clearSamples()).data, folder: android ? TabletFolder() : null);
  final store = CafeStore(api: api, link: android ? BluetoothPrinter() : null);
  // `?fresh` in the preview's address shows what a new install starts with.
  if (api == null && Uri.base.queryParameters.containsKey('fresh')) store.clearSamples();
  runApp(CafeApp(store: store));
}

/// Hides the tablet's status and navigation bars. A swipe from the edge shows
/// them for a moment, then they hide again by themselves.
void _fullScreen() => SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);

class CafeApp extends StatelessWidget {
  const CafeApp({super.key, required this.store});
  final CafeStore store;

  @override
  Widget build(BuildContext context) => Cafe(
    store: store,
    child: MaterialApp(
      title: 'Love & Grace Cafe',
      debugShowCheckedModeBanner: false,
      theme: cafeTheme(),
      // Above the dialogs too, so any touch counts as someone using the tablet.
      builder: (_, child) => Listener(
        onPointerDown: (_) => store.touched(),
        child: _HiddenBars(child: _NarrowDialogs(child: child!)),
      ),
      home: const Shell(),
    ),
  );
}

class Shell extends StatefulWidget {
  const Shell({super.key});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> with WidgetsBindingObserver {
  late final Timer _clock;

  /// Also runs every minute, for a tablet left on past midnight. Waits while a
  /// dialog is open, since a new day replaces the order it is about.
  void _checkDay() {
    if (ModalRoute.of(context)?.isCurrent ?? true) Cafe.read(context).checkDay();
  }

  /// Back to the login screen when the tablet was left alone. The current order
  /// stays in the cart.
  void _checkLock() {
    final store = Cafe.read(context);
    if (!store.leftAlone) return;
    Navigator.of(context).popUntil((r) => r.isFirst);
    store.logOut();
  }

  /// A keyboard plugged into the tablet counts as a touch.
  bool _typed(KeyEvent _) {
    Cafe.read(context).touched();
    return false;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    HardwareKeyboard.instance.addHandler(_typed);
    _clock = Timer.periodic(const Duration(minutes: 1), (_) {
      _checkLock();
      _checkDay();
    });
  }

  @override
  void dispose() {
    _clock.cancel();
    WidgetsBinding.instance.removeObserver(this);
    HardwareKeyboard.instance.removeHandler(_typed);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      if (Cafe.read(context).api case final LocalDb db) unawaited(db.copyIfChanged());
    }
    if (state != AppLifecycleState.resumed) return;
    // Android can bring the bars back while another app was in front.
    _fullScreen();
    _checkLock();
    _checkDay();
    // The date may have been corrected in Android's settings.
    setState(() {});
  }

  /// Menus, Analytics and Settings.
  static const _ownerTabs = {3, 5, 6};

  /// Sell, Orders, Stock and Vault: the tabs that stay in the bar on a phone.
  static const _barTabs = {0, 1, 2, 4};

  static const _tabs = [
    ('Sell', Icons.add_shopping_cart, OrderScreen()),
    ('Orders', Icons.coffee_maker_outlined, QueueScreen()),
    ('Stock', Icons.inventory_2_outlined, IngredientsScreen()),
    ('Menus', Icons.menu_book_outlined, MenusScreen()),
    ('Vault', Icons.payments_outlined, VaultScreen()),
    ('Analytics', Icons.bar_chart, AnalyticsScreen()),
    ('Settings', Icons.settings_outlined, SettingsScreen()),
  ];

  /// `?tab=2` in the web address opens that screen directly.
  int _tab = (int.tryParse(Uri.base.queryParameters['tab'] ?? '') ?? 0).clamp(0, _tabs.length - 1);

  /// Tabs are built the first time they are opened.
  final _opened = <int>{};

  /// Someone has read the warning about the date.
  bool _dateSeen = false;

  /// Going back from here would close the app, and the current order with it.
  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (gone, _) {
      if (!gone) toast(context, 'Use the Home button to leave the app');
    },
    child: _screen(context),
  );

  Widget _screen(BuildContext context) {
    final store = Cafe.of(context);
    if (store.api != null && (store.loading || !store.ready)) return const _Connecting();
    if (store.user == null) return const LoginScreen();
    final tabs = [
      for (var i = 0; i < _tabs.length; i++)
        if (store.isOwner || !_ownerTabs.contains(i)) i,
    ];
    if (!tabs.contains(_tab)) _tab = 0;
    _opened
      ..add(_tab)
      ..retainAll(tabs);
    final size = MediaQuery.sizeOf(context);
    // A phone held sideways keeps its height for the screen: tabs go to the side.
    final sideways = size.width > size.height && size.width >= 560;
    final wide = size.width >= 700 || sideways;
    final short = size.height < 500;
    // On a phone held upright, owners have more tabs than fit in a row: the
    // rest go under More.
    final more = !wide && size.width < 520 && tabs.length > 4;
    final bar = more
        ? [
            for (final i in tabs)
              if (_barTabs.contains(i)) i,
          ]
        : tabs;
    final hidden = [
      for (final i in tabs)
        if (!bar.contains(i)) i,
    ];
    final toMake = store.orders.where((o) => o.isOpen && o.status == OrderStatus.preparing).length;
    final low = store.ingredients.where((i) => i.isLow).length;
    int badge(int i) => switch (i) {
      1 => toMake,
      2 => low,
      6 => store.unsaved,
      _ => 0,
    };

    void open(int i) {
      store.restockFor(null);
      setState(() => _tab = i);
    }

    Widget button({
      required String label,
      required IconData icon,
      required bool on,
      required int count,
      required VoidCallback onTap,
    }) {
      final color = on ? C.pine : const Color(0xFFD5E6DD);
      return Semantics(
        selected: on,
        button: true,
        child: Material(
          color: on ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(4),
          child: InkWell(
            borderRadius: BorderRadius.circular(4),
            onTap: onTap,
            child: SizedBox(
              height: wide && !short ? 66 : 56,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Badge(
                    isLabelVisible: count > 0,
                    label: Text('$count'),
                    backgroundColor: C.mango,
                    textColor: C.ink,
                    child: Icon(icon, size: 23, color: color),
                  ),
                  const SizedBox(height: 4),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      label,
                      maxLines: 1,
                      style: TextStyle(fontSize: wide ? 12 : 11, fontWeight: FontWeight.w600, color: color),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    Widget item(int i) {
      final (label, icon, _) = _tabs[i];
      return button(label: label, icon: icon, on: i == _tab, count: badge(i), onTap: () => open(i));
    }

    Future<void> showMore() async {
      final picked = await showModalBottomSheet<int>(
        context: context,
        backgroundColor: C.surface,
        useSafeArea: true,
        builder: (context) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final i in hidden)
                  ListTile(
                    leading: Badge(
                      isLabelVisible: badge(i) > 0,
                      label: Text('${badge(i)}'),
                      backgroundColor: C.mango,
                      textColor: C.ink,
                      child: Icon(_tabs[i].$2, color: i == _tab ? C.pine : C.ink),
                    ),
                    title: Text(_tabs[i].$1, style: T.strong.copyWith(color: i == _tab ? C.pine : C.ink)),
                    selected: i == _tab,
                    minTileHeight: 56,
                    onTap: () => Navigator.pop(context, i),
                  ),
              ],
            ),
          ),
        ),
      );
      if (picked != null) open(picked);
    }

    final stack = IndexedStack(
      index: _tab,
      children: [
        for (final (i, (_, _, screen)) in _tabs.indexed)
          _opened.contains(i) ? Cafe(store: store, active: i == _tab, child: screen) : const SizedBox(),
      ],
    );

    final ahead = store.recordAhead;
    final body = OpenTab(
      open: (tab) => setState(() => _tab = tab),
      child: Column(
        children: [
          if (store.unsaved > 0) _NotSaved(store),
          if (ahead != null && !_dateSeen)
            _Strip(
              'Check the date of this tablet. It says ${_moment(store.clock())}, but there are records from ${_moment(ahead)}.',
              action: 'Hide',
              onAction: () => setState(() => _dateSeen = true),
            ),
          Expanded(child: stack),
        ],
      ),
    );

    return Scaffold(
      body: SafeArea(
        child: wide
            ? Row(
                children: [
                  Container(
                    width: short ? 80 : 92,
                    color: C.pine,
                    padding: EdgeInsets.symmetric(horizontal: 8, vertical: short ? 6 : 12),
                    child: Column(
                      children: [
                        Expanded(
                          child: SingleChildScrollView(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              spacing: short ? 2 : 6,
                              children: [for (final i in tabs) item(i)],
                            ),
                          ),
                        ),
                        const _LogOut(),
                      ],
                    ),
                  ),
                  Expanded(child: body),
                ],
              )
            : body,
      ),
      bottomNavigationBar: wide
          ? null
          : ColoredBox(
              color: C.pine,
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Row(
                    children: [
                      for (final i in bar) Expanded(child: item(i)),
                      if (hidden.isEmpty)
                        const Expanded(child: _LogOut())
                      else
                        Expanded(
                          child: button(
                            label: 'More',
                            icon: Icons.more_horiz,
                            on: hidden.contains(_tab),
                            count: hidden.fold(0, (sum, i) => sum + badge(i)),
                            onTap: showMore,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}

String _moment(DateTime t) => '${shortDate(t)}, ${t.year}, ${clock(t)}';

/// A problem that matters on every screen and to everyone.
class _Strip extends StatelessWidget {
  const _Strip(this.text, {required this.action, required this.onAction});
  final String text;
  final String action;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Container(
      color: C.red,
      padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
      child: Row(
        children: [
          const Icon(Icons.error_outline, color: Colors.white),
          const SizedBox(width: 12),
          Expanded(
            child: Text(text, style: T.strong.copyWith(color: Colors.white)),
          ),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: Colors.white),
            onPressed: onAction,
            child: Text(action),
          ),
        ],
      ),
    ),
  );
}

/// A sale that is not saved is lost when the app closes.
class _NotSaved extends StatelessWidget {
  const _NotSaved(this.store);
  final CafeStore store;

  @override
  Widget build(BuildContext context) {
    final n = store.unsaved;
    final waits = store.api is CafeApi && store.outbox!.refused.isEmpty;
    return _Strip(
      '$n ${n == 1 ? 'change is' : 'changes are'} not saved. Do not close the app. '
      '${waits ? 'Check the Wi-Fi.' : 'Tell the owner.'}',
      action: 'Try again',
      onAction: store.outbox!.retry,
    );
  }
}

/// Names who is logged in; tapping it goes back to the login screen. An
/// unfinished order stays in the cart.
class _LogOut extends StatelessWidget {
  const _LogOut();

  Future<void> _ask(BuildContext context, CafeStore store) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Log out ${store.user?.name ?? ''}?'),
        content: SizedBox(
          width: 320,
          child: Text(
            store.cart.isEmpty
                ? 'A PIN is needed to use the tablet again.'
                : 'The current order stays here for whoever logs in next.',
            style: T.body,
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Log out')),
        ],
      ),
    );
    if (sure == true) store.logOut();
  }

  @override
  Widget build(BuildContext context) {
    final store = Cafe.of(context);
    const color = Color(0xFFD5E6DD);
    return Tooltip(
      message: 'Log out',
      child: InkWell(
        borderRadius: BorderRadius.circular(4),
        onTap: () => _ask(context, store),
        child: SizedBox(
          height: 56,
          width: double.infinity,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.lock_outline, size: 22, color: color),
              const SizedBox(height: 4),
              Text(
                store.user?.name ?? '',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: color),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Shown until the server has answered for the first time, and on reload.
class _Connecting extends StatelessWidget {
  const _Connecting();

  @override
  Widget build(BuildContext context) {
    final store = Cafe.of(context);
    return Scaffold(
      body: Center(
        child: store.loading
            ? const Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 16),
                  Text('Loading the shop', style: T.body),
                ],
              )
            : Padding(
                padding: const EdgeInsets.all(24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Panel(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text('Cannot open the shop', style: T.heading),
                        const SizedBox(height: 8),
                        Text(store.loadError ?? '', style: T.body),
                        const SizedBox(height: 4),
                        if (store.api is CafeApi) const Text('Check the Wi-Fi, then try again.', style: T.small),
                        const SizedBox(height: 20),
                        FilledButton(onPressed: store.reload, child: const Text('Try again')),
                      ],
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}

/// Dialogs on a phone use nearly the whole width instead of a wide margin.
class _NarrowDialogs extends StatelessWidget {
  const _NarrowDialogs({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.sizeOf(context).width >= 600) return child;
    final theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(
        dialogTheme: theme.dialogTheme.copyWith(insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16)),
      ),
      child: child,
    );
  }
}

/// The tablet's status and navigation bars are hidden (see [_fullScreen]),
/// but Android still reports room for them, which left an empty strip at the
/// top. Only a camera notch keeps its room, so nothing is drawn under it.
class _HiddenBars extends StatelessWidget {
  const _HiddenBars({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return child;
    final media = MediaQuery.of(context);
    final size = media.size;
    var notch = EdgeInsets.zero;
    for (final f in media.displayFeatures) {
      if (f.type != DisplayFeatureType.cutout) continue;
      final b = f.bounds;
      notch = EdgeInsets.fromLTRB(
        b.left <= 0 && b.height > b.width ? max(notch.left, b.right) : notch.left,
        b.top <= 0 && b.width >= b.height ? max(notch.top, b.bottom) : notch.top,
        b.right >= size.width && b.height > b.width ? max(notch.right, size.width - b.left) : notch.right,
        b.bottom >= size.height && b.width >= b.height ? max(notch.bottom, size.height - b.top) : notch.bottom,
      );
    }
    return MediaQuery(
      data: media.copyWith(padding: notch, viewPadding: notch),
      child: child,
    );
  }
}
