import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../api/cafe_api.dart';
import '../api/local_db.dart';
import '../api/shop_data.dart' show dayText;
import '../models.dart';
import '../printing/printer_link.dart';
import '../store.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/gcash_qr.dart';
import '../widgets/item_dialogs.dart';
import '../widgets/receipt.dart';
import '../widgets/staff_dialog.dart';

enum _Section {
  receipt('Shop and receipt'),
  printer('Printer and vault'),
  ordering('Ordering'),
  payment('Payment'),
  addOns('Add-ons'),
  staff('Staff'),
  data('Data');

  const _Section(this.label);
  final String label;
}

/// Every change applies at once; there is nothing to save.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  _Section _section = _Section.receipt;

  @override
  Widget build(BuildContext context) {
    final body = switch (_section) {
      _Section.receipt => const _Receipt(),
      _Section.printer => const _Printer(),
      _Section.ordering => const _Ordering(),
      _Section.payment => const _Payment(),
      _Section.addOns => const _AddOns(),
      _Section.staff => const _Staff(),
      _Section.data => const _Data(),
    };
    return ScreenFrame(
      title: 'Settings',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ChoiceRow(
            options: [for (final s in _Section.values) (s, s.label)],
            selected: _section,
            onSelected: (s) => setState(() => _section = s),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: SingleChildScrollView(
              key: ValueKey(_section),
              padding: const EdgeInsets.only(bottom: 20),
              child: body,
            ),
          ),
        ],
      ),
    );
  }
}

/// Two cards side by side at equal height, or stacked on narrow screens.
class _Pair extends StatelessWidget {
  const _Pair({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => box.maxWidth < 760
        ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children)
        : IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: children.first),
                const SizedBox(width: 14),
                Expanded(child: children.last),
              ],
            ),
          ),
  );
}

class _Card extends StatelessWidget {
  const _Card({required this.title, required this.children});
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Panel(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: T.heading),
          const SizedBox(height: 8),
          ...children,
        ],
      ),
    ),
  );
}

class _Toggle extends StatelessWidget {
  const _Toggle(this.label, this.value, this.onChanged, {this.note});
  final String label;
  final String? note;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => SwitchListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(label, style: T.body),
    subtitle: note == null ? null : Text(note!, style: T.small),
    value: value,
    onChanged: onChanged == null
        ? null
        : (v) {
            onChanged!(v);
            toast(context, '$label: ${v ? 'on' : 'off'}');
          },
  );
}

/// A label on the left with its control on the right.
class _Row extends StatelessWidget {
  const _Row(this.label, this.control, {this.note});
  final String label;
  final String? note;
  final Widget control;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: T.body),
              if (note != null) Text(note!, style: T.small),
            ],
          ),
        ),
        const SizedBox(width: 12),
        control,
      ],
    ),
  );
}

class _Receipt extends StatelessWidget {
  const _Receipt();

  @override
  Widget build(BuildContext context) {
    final store = Cafe.of(context);
    final p = store.printer;
    Widget field(String label, String value, void Function(String) save) => Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(label, style: T.strong),
          const SizedBox(height: 8),
          TextFormField(initialValue: value, onChanged: (v) => store.updatePrinter((_) => save(v))),
        ],
      ),
    );
    final form = _Card(
      title: 'Printed on every receipt',
      children: [
        field('Shop name', p.shopName, (v) => p.shopName = v),
        field('Address', p.address, (v) => p.address = v),
        field('Message at the bottom', p.footer, (v) => p.footer = v),
        const SizedBox(height: 12),
        const Text('Saved as you type.', style: T.small),
      ],
    );
    final preview = Center(
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: ReceiptView(
          store.orders.firstOrNull ??
              Order(
                number: 1,
                time: DateTime.now(),
                lines: [for (final m in store.menu.take(2)) OrderLine(m, size: store.baseSize)],
              ),
        ),
      ),
    );
    return LayoutBuilder(
      builder: (context, box) => box.maxWidth >= 660
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: form),
                const SizedBox(width: 16),
                Expanded(child: preview),
              ],
            )
          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [form, preview]),
    );
  }
}

class _Printer extends StatefulWidget {
  const _Printer();

  @override
  State<_Printer> createState() => _PrinterState();
}

class _PrinterState extends State<_Printer> {
  bool _busy = false;

  /// Shows what [work] answers, or why it failed.
  Future<void> _run(Future<String?> Function() work) async {
    setState(() => _busy = true);
    String? text;
    var bad = false;
    try {
      text = await work();
    } on PrinterException catch (e) {
      text = e.message;
      bad = true;
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (text != null) toast(context, text, bad: bad);
  }

  Future<String?> _choose() async {
    final store = Cafe.of(context);
    final found = await store.link!.paired();
    if (!mounted) return null;
    final picked = await showDialog<PrinterDevice>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Choose the printer'),
        content: SizedBox(
          width: 360,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Not listed? Turn the printer on and pair it in Bluetooth settings first. The PIN is often 0000 or 1234.',
                  style: T.small,
                ),
                const SizedBox(height: 8),
                for (final d in found)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.bluetooth),
                    title: Text(d.name, style: T.strong),
                    subtitle: Text(d.address, style: T.small),
                    onTap: () => Navigator.pop(context, d),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          OutlinedButton(
            onPressed: () {
              Navigator.pop(context);
              _run(() async {
                await store.link!.openBluetoothSettings();
                return null;
              });
            },
            child: const Text('Bluetooth settings'),
          ),
        ],
      ),
    );
    if (picked == null) return null;
    await store.chooseDevice(picked);
    return '${picked.name} chosen. Print a test receipt to check it.';
  }

  @override
  Widget build(BuildContext context) {
    final store = Cafe.of(context);
    final p = store.printer;
    final chosen = store.device;
    Widget device(IconData icon, String name, String note, Widget tag) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Icon(icon, color: C.muted),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: T.strong),
                Text(note, style: T.small),
              ],
            ),
          ),
          const SizedBox(width: 8),
          tag,
        ],
      ),
    );
    return _Pair(
      children: [
        _Card(
          title: 'Devices',
          children: [
            device(
              Icons.print_outlined,
              '${p.paperMm} mm thermal printer',
              store.link == null ? 'Works only in the Android app' : chosen?.name ?? 'Prints receipts over Bluetooth',
              chosen == null ? const Tag.bad('Not set up') : const Tag('Chosen'),
            ),
            device(
              Icons.point_of_sale,
              'MC405 cash vault',
              '5 bill and 5 coin slots. Opens through the printer.',
              chosen == null ? const Tag.bad('Key only') : const Tag('Through printer'),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton(
                  onPressed: store.link == null || _busy ? null : () => _run(_choose),
                  child: Text(chosen == null ? 'Choose printer' : 'Change printer'),
                ),
                OutlinedButton.icon(
                  onPressed: chosen == null || _busy
                      ? null
                      : () => _run(() async {
                          await store.printTest();
                          return 'Test receipt sent to printer';
                        }),
                  icon: const Icon(Icons.print_outlined, size: 20),
                  label: const Text('Print test receipt'),
                ),
                OutlinedButton(
                  onPressed: chosen == null || _busy
                      ? null
                      : () => _run(() async {
                          await store.openDrawer();
                          return 'Open signal sent to the cash vault';
                        }),
                  child: const Text('Test cash vault'),
                ),
              ],
            ),
          ],
        ),
        _Card(
          title: 'Printing',
          children: [
            _Row(
              'Paper width',
              SegmentedButton<int>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: 58, label: Text('58 mm')),
                  ButtonSegment(value: 80, label: Text('80 mm')),
                ],
                selected: {p.paperMm},
                onSelectionChanged: (s) {
                  store.updatePrinter((p) => p.paperMm = s.first);
                  toast(context, 'Paper width: ${s.first} mm');
                },
              ),
            ),
            _Toggle(
              'Print a receipt after every sale',
              p.autoPrint,
              (v) => store.updatePrinter((p) => p.autoPrint = v),
            ),
            _Toggle(
              'Open the cash vault on cash sales',
              p.openDrawer,
              (v) => store.updatePrinter((p) => p.openDrawer = v),
            ),
          ],
        ),
      ],
    );
  }
}

class _Ordering extends StatelessWidget {
  const _Ordering();

  @override
  Widget build(BuildContext context) {
    final store = Cafe.of(context);
    final s = store.settings;
    return _Pair(
      children: [
        _Card(
          title: 'Pay later',
          children: [
            _Toggle(
              'Allow pay later',
              s.payLater,
              (v) => store.updateSettings((s) => s.payLater = v),
              note: 'Shows the Pay later button beside Pay now',
            ),
          ],
        ),
        _Card(
          title: 'Cup sizes',
          children: [
            for (final size in store.sizes)
              Container(
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: const BoxDecoration(
                  border: Border(bottom: BorderSide(color: C.line)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('${size.label}, ${size.volume}', style: T.strong),
                          Text('${qty(store.ingredient(size.cupId).stock)} cups in stock', style: T.small),
                        ],
                      ),
                    ),
                    Text(size.extra == 0 ? 'Menu price' : size.extraText, style: T.money),
                    const SizedBox(width: 8),
                    IconButton(
                      tooltip: 'Edit ${size.label}',
                      onPressed: () => showDialog<void>(
                        context: context,
                        builder: (_) => SizeDialog(size: size),
                      ),
                      icon: const Icon(Icons.edit_outlined),
                    ),
                    IconButton(
                      tooltip: store.sizes.length == 1 ? 'At least one size is needed' : 'Remove ${size.label}',
                      onPressed: store.sizes.length == 1
                          ? null
                          : () async {
                              if (await confirmRemove(
                                context,
                                size.label,
                                'It will no longer be offered, and its cups will be taken out of Stock. Past orders stay the same.',
                              )) {
                                store.removeSize(size);
                                if (context.mounted) toast(context, 'Cup size ${size.label} removed');
                              }
                            },
                      icon: const Icon(Icons.delete_outline),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 16),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.icon(
                onPressed: () => showDialog<void>(context: context, builder: (_) => const SizeDialog()),
                icon: const Icon(Icons.add, size: 20),
                label: const Text('New size'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _Payment extends StatelessWidget {
  const _Payment();

  @override
  Widget build(BuildContext context) {
    final store = Cafe.of(context);
    final s = store.settings;
    void discount(int by) {
      store.updateSettings((s) => s.discountPercent += by);
      toast(context, 'Senior/PWD discount: ${s.discountPercent}%');
    }

    return _Pair(
      children: [
        _Card(
          title: 'Ways to pay',
          children: [
            const _Toggle('Cash', true, null, note: 'Always accepted'),
            for (final m in [PayMethod.gcash, PayMethod.card]) ...[
              _Toggle(
                m.label,
                s.methods.contains(m),
                (v) => store.updateSettings((s) => v ? s.methods.add(m) : s.methods.remove(m)),
              ),
              if (m == PayMethod.gcash && s.methods.contains(m)) const GcashQrSetting(),
            ],
          ],
        ),
        _Card(
          title: 'Senior/PWD discount',
          children: [
            _Toggle(
              'Offer at payment',
              s.discountOn,
              (v) => store.updateSettings((s) => s.discountOn = v),
              note: 'Applies to the whole order when switched on at payment',
            ),
            _Row(
              'Discount',
              AmountStepper(
                width: 52,
                label: '${s.discountPercent}%',
                what: 'discount',
                onMinus: s.discountPercent <= 5 ? null : () => discount(-5),
                onPlus: s.discountPercent >= 50 ? null : () => discount(5),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _AddOns extends StatelessWidget {
  const _AddOns();

  @override
  Widget build(BuildContext context) {
    final store = Cafe.of(context);
    Future<void> edit(AddOn? old) => showDialog<void>(
      context: context,
      builder: (_) => AddOnDialog(addOn: old),
    );
    return _Card(
      title: 'Extras customers can add to a drink',
      children: [
        if (store.addOns.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Text('No add-ons yet.', style: T.small),
          ),
        for (final a in store.addOns)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: C.line)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(a.name, style: T.strong),
                      Text(
                        '${store.ingredient(a.ingredientId).name}, ${exact(a.amount)} ${store.ingredient(a.ingredientId).unit}',
                        style: T.small,
                      ),
                    ],
                  ),
                ),
                Text(peso(a.price), style: T.money),
                const SizedBox(width: 8),
                IconButton(tooltip: 'Edit ${a.name}', onPressed: () => edit(a), icon: const Icon(Icons.edit_outlined)),
                IconButton(
                  tooltip: 'Remove ${a.name}',
                  onPressed: () async {
                    if (await confirmRemove(
                      context,
                      a.name,
                      'It will no longer be offered. Past orders stay the same.',
                    )) {
                      store.saveAddOn(a, null);
                      if (context.mounted) toast(context, 'Add-on ${a.name} removed');
                    }
                  },
                  icon: const Icon(Icons.delete_outline),
                ),
              ],
            ),
          ),
        const SizedBox(height: 16),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.icon(
            onPressed: () => edit(null),
            icon: const Icon(Icons.add, size: 20),
            label: const Text('New add-on'),
          ),
        ),
      ],
    );
  }
}

class _Data extends StatelessWidget {
  const _Data();

  /// Goes back to what is saved. Asked first when that throws changes away.
  Future<void> _reload(BuildContext context, CafeStore store) async {
    // This screen is gone while the shop loads again.
    final overlay = Overlay.of(context, rootOverlay: true);
    final lost = store.outbox!.refused.length;
    if (lost > 0) {
      final sure = await confirm(
        context,
        title: 'Discard $lost ${lost == 1 ? 'change' : 'changes'}?',
        text: 'What could not be saved is lost. The app goes back to what is saved.',
        action: 'Discard',
      );
      if (!sure) return;
    }
    await store.reload();
    toastOn(overlay, store.loadError ?? 'Reloaded what is saved', bad: store.loadError != null);
  }

  @override
  Widget build(BuildContext context) {
    final store = Cafe.of(context);
    final outbox = store.outbox;
    if (outbox == null) {
      return const _Card(
        title: 'Saving',
        children: [
          _Row('Status', Tag.warn('Sample data')),
          Text('This is a preview. Changes are lost on refresh.', style: T.small),
          SizedBox(height: 16),
          Text('On the tablet', style: T.strong),
          SizedBox(height: 4),
          Text(
            'Every change is saved on the tablet at once, without internet. Once a day, and after each cash count, '
            'a copy also goes to Internal storage > Documents > Love and Grace Cafe. '
            'That copy stays even when the app is removed.',
            style: T.small,
          ),
        ],
      );
    }
    final waiting = outbox.waiting.length;
    final refused = outbox.refused;
    final unsent = waiting + refused.length;
    final api = store.api;
    final saving = _Card(
      title: 'Saving',
      children: [
        _Row(
          'Status',
          refused.isNotEmpty
              ? const Tag.bad('Needs attention')
              : outbox.error != null
              ? Tag.warn(api is CafeApi ? 'Not connected' : 'Not saved')
              : Tag(waiting == 0 ? 'Everything saved' : 'Saving'),
          note: outbox.error,
        ),
        if (api is CafeApi)
          _Row(
            'Server',
            Expanded(
              child: Text(api.address, style: T.small, textAlign: TextAlign.end),
            ),
          )
        else
          const _Row('Kept on', Text('This tablet', style: T.small), note: 'Works without internet'),
        if (api case LocalDb(:final file?)) _Path('Saved in', file, note: 'Android lets only this app open this file.'),
        if (unsent > 0) ...[
          _Row('Changes not saved yet', Text('$unsent', style: T.strong)),
          const Text('Keep the app open until these are saved.', style: T.small),
        ],
        for (final (c, reason) in refused)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(c.label, style: T.strong),
                Text(reason, style: T.small.copyWith(color: C.red)),
              ],
            ),
          ),
        if (store.loadError != null) Text(store.loadError!, style: T.small.copyWith(color: C.red)),
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (unsent > 0) FilledButton(onPressed: outbox.retry, child: const Text('Send again now')),
            if (api is CafeApi || refused.isNotEmpty)
              OutlinedButton(
                // Reloading drops what is on the tablet, so saving comes first.
                onPressed: waiting > 0 || store.cart.isNotEmpty ? null : () => _reload(context, store),
                child: Text(refused.isEmpty ? 'Reload from server' : 'Discard these and reload'),
              ),
          ],
        ),
        if ((api is CafeApi || refused.isNotEmpty) && store.cart.isNotEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text('Finish or clear the current order before reloading.', style: T.small),
          ),
      ],
    );
    return api is LocalDb ? _Pair(children: [saving, _Backup(api)]) : saving;
  }
}

class _Staff extends StatelessWidget {
  const _Staff();

  @override
  Widget build(BuildContext context) {
    final store = Cafe.of(context);
    Future<void> edit(Staff? old) => showDialog<void>(
      context: context,
      builder: (_) => StaffDialog(staff: old),
    );
    final lock = _Card(
      title: 'Lock by itself',
      children: [
        const Text(
          'Goes back to the login screen when nobody touches the tablet for this long. An unfinished order stays.',
          style: T.small,
        ),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          child: SegmentedButton<int>(
            showSelectedIcon: false,
            segments: [
              for (final m in {0, 5, 10, 30, store.settings.lockMinutes})
                ButtonSegment(value: m, label: Text(m == 0 ? 'Never' : '$m min')),
            ],
            selected: {store.settings.lockMinutes},
            onSelectionChanged: (s) {
              store.updateSettings((x) => x.lockMinutes = s.first);
              toast(context, s.first == 0 ? 'The tablet stays open' : 'Locks after ${s.first} minutes');
            },
          ),
        ),
      ],
    );
    final people = _Card(
      title: 'Who can log in',
      children: [
        for (final s in store.staff)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: C.line)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(s.name, style: T.strong),
                      Text(s.role.access, style: T.small),
                    ],
                  ),
                ),
                Tag(s.role.label),
                const SizedBox(width: 8),
                IconButton(tooltip: 'Edit ${s.name}', onPressed: () => edit(s), icon: const Icon(Icons.edit_outlined)),
                IconButton(
                  tooltip: s.id == store.user?.id ? 'You cannot remove yourself' : 'Remove ${s.name}',
                  onPressed: s.id == store.user?.id || store.isLastOwner(s)
                      ? null
                      : () async {
                          if (await confirmRemove(context, s.name, 'They can no longer log in. Past orders stay.')) {
                            store.removeStaff(s);
                            if (context.mounted) toast(context, '${s.name} removed');
                          }
                        },
                  icon: const Icon(Icons.delete_outline),
                ),
              ],
            ),
          ),
        const SizedBox(height: 16),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.icon(
            onPressed: () => edit(null),
            icon: const Icon(Icons.add, size: 20),
            label: const Text('Add staff'),
          ),
        ),
      ],
    );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [people, lock]);
  }
}

class _Backup extends StatefulWidget {
  const _Backup(this.db);
  final LocalDb db;

  @override
  State<_Backup> createState() => _BackupState();
}

/// Where a file is, in full. It can be long, so it wraps and can be copied.
class _Path extends StatelessWidget {
  const _Path(this.label, this.path, {this.note});
  final String label;
  final String path;
  final String? note;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label, style: T.body),
        const SizedBox(height: 4),
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: C.sunken, borderRadius: BorderRadius.circular(4)),
          child: SelectableText(path, style: T.small.copyWith(color: C.ink)),
        ),
        if (note != null) ...[const SizedBox(height: 4), Text(note!, style: T.small)],
      ],
    ),
  );
}

class _BackupState extends State<_Backup> {
  bool _busy = false;

  Future<void> _run(Future<String?> Function() work) async {
    // Restoring closes this screen while the shop loads again.
    final overlay = Overlay.of(context, rootOverlay: true);
    setState(() => _busy = true);
    String? message;
    var bad = true;
    try {
      message = await work();
      bad = false;
    } on ApiException catch (e) {
      message = e.message;
    } catch (_) {
      message = 'The file could not be opened or saved.';
    }
    if (mounted) setState(() => _busy = false);
    if (message != null) toastOn(overlay, message, bad: bad);
  }

  Future<String?> _copyNow() async {
    await widget.db.saveCopy();
    if (widget.db.copy.value.problem case final problem?) throw ApiException(problem);
    return 'Copy saved on the tablet';
  }

  Future<String?> _save() async {
    final now = DateTime.now();
    final bytes = utf8.encode(await widget.db.backup());
    final saved = await FilePicker.saveFile(
      fileName: 'cafe-backup-${dayText(now)}.json',
      bytes: bytes,
      mimeType: 'application/json',
    );
    if (saved == null) return null;
    await widget.db.markBackup(now);
    return 'Backup saved';
  }

  Future<String?> _restore() async {
    final store = Cafe.of(context);
    final file = await FilePicker.pickFile();
    if (file == null) return null;
    final text = utf8.decode(await file.xFile.readAsBytes(), allowMalformed: true);
    if (!mounted) return null;
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Replace everything?'),
        content: SizedBox(
          width: 360,
          child: Text(
            'All menus, stock, orders, sales and staff PINs on this tablet will be replaced by ${file.name}.',
            style: T.body,
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: C.red),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Replace'),
          ),
        ],
      ),
    );
    if (sure != true) return null;
    await widget.db.restore(text);
    await store.reload();
    if (store.loadError case final problem?) throw ApiException(problem);
    return 'Backup restored';
  }

  @override
  Widget build(BuildContext context) {
    final last = widget.db.lastBackup;
    final old = last != null && DateTime.now().difference(last).inDays > 7;
    return _Card(
      title: 'Backup',
      children: [
        if (widget.db.folder != null) ...[
          ValueListenableBuilder(
            valueListenable: widget.db.copy,
            builder: (_, copy, _) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Row(
                  'Automatic copy',
                  copy.problem != null
                      ? const Tag.bad('Not saved')
                      : copy.time == null
                      ? const Tag.warn('None yet')
                      : Tag('${shortDate(copy.time!)}, ${clock(copy.time!)}'),
                  note: 'Made once a day, after each cash count, and when the app is closed.',
                ),
                if (copy.problem != null) Text(copy.problem!, style: T.small.copyWith(color: C.red)),
                if (copy.path != null)
                  _Path('Copy saved in', copy.path!, note: 'It stays there even when the app is removed. The last 14 are kept.'),
              ],
            ),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton(onPressed: _busy ? null : () => _run(_copyNow), child: const Text('Make a copy now')),
          ),
          const Divider(height: 32),
        ],
        _Row(
          'Last backup outside the tablet',
          last == null
              ? const Tag.warn('None yet')
              : old
              ? Tag.warn(shortDate(last))
              : Tag(shortDate(last)),
          note: 'If the tablet is lost or broken, only this one brings the records back.',
        ),
        const Text('Save it to Google Drive or a USB drive, at least once a week.', style: T.small),
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: _busy ? null : () => _run(_save),
              icon: const Icon(Icons.save_alt, size: 20),
              label: const Text('Save a backup'),
            ),
            OutlinedButton(
              onPressed: _busy || Cafe.of(context).cart.isNotEmpty ? null : () => _run(_restore),
              child: const Text('Restore a backup'),
            ),
          ],
        ),
        if (Cafe.of(context).cart.isNotEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text('Finish or clear the current order before restoring.', style: T.small),
          ),
      ],
    );
  }
}
