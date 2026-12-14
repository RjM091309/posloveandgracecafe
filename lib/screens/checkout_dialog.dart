import 'package:flutter/material.dart';

import '../models.dart';
import '../printing/printer_link.dart';
import '../store.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/gcash_qr.dart';
import '../widgets/receipt.dart';

/// Two steps: take payment, then show change and the receipt. Charges the cart,
/// or [order] when it was sent earlier as pay later.
class CheckoutDialog extends StatefulWidget {
  const CheckoutDialog({super.key, this.order});
  final Order? order;

  @override
  State<CheckoutDialog> createState() => _CheckoutDialogState();
}

class _CheckoutDialogState extends State<CheckoutDialog> {
  PayMethod _method = PayMethod.cash;
  bool _discounted = false;

  /// Whole pesos typed on the keypad.
  int _cash = 0;

  /// True when [_cash] came from a button, so the next digit starts over.
  bool _quick = false;
  Order? _paid;

  bool _printing = false;

  /// Why the last try failed.
  String? _problem;
  bool _receiptSent = false;
  bool _drawerSent = false;

  Future<void> _print(Order order, {required bool receipt, required bool drawer}) async {
    final store = Cafe.of(context);
    final overlay = Overlay.of(context, rootOverlay: true);
    setState(() {
      _printing = true;
      _problem = null;
    });
    String? problem;
    try {
      await switch ((receipt, drawer)) {
        (true, true) => store.openDrawerAndPrint(order),
        (true, false) => store.printReceipt(order),
        _ => store.openDrawer(),
      };
    } on PrinterException catch (e) {
      problem = e.message;
    }
    if (!mounted) {
      // The cashier has moved on to the next order but still needs to know.
      if (problem != null) toastOn(overlay, 'Order #${order.number}: $problem', bad: true);
      return;
    }
    setState(() {
      _printing = false;
      _problem = problem;
      if (problem == null) {
        _receiptSent |= receipt;
        _drawerSent |= drawer;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    // On a phone the payment fills the screen, with its button always in view.
    if (MediaQuery.sizeOf(context).width < 600) {
      final paid = _paid;
      return Dialog.fullscreen(
        child: SafeArea(
          child: paid != null
              ? SingleChildScrollView(padding: const EdgeInsets.all(16), child: _done(context, false, paid))
              : Builder(
                  builder: (context) {
                    final (head, body, pay) = _parts(context, false);
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(padding: const EdgeInsets.fromLTRB(16, 8, 8, 0), child: head),
                        Expanded(
                          child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 16), child: body),
                        ),
                        const Divider(),
                        Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 16), child: pay),
                      ],
                    );
                  },
                ),
        ),
      );
    }
    return _dialog(context);
  }

  Widget _dialog(BuildContext context) => Dialog(
    insetPadding: const EdgeInsets.all(16),
    clipBehavior: Clip.antiAlias,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 760),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: LayoutBuilder(
          builder: (context, box) {
            final wide = box.maxWidth >= 600;
            return _paid == null ? _payment(context, wide) : _done(context, wide, _paid!);
          },
        ),
      ),
    ),
  );

  Widget _split(bool wide, Widget a, Widget b) => wide
      ? Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: a),
            const SizedBox(width: 24),
            Expanded(child: b),
          ],
        )
      : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [a, const SizedBox(height: 20), b]);

  Widget _payment(BuildContext context, bool wide) {
    final (head, body, pay) = _parts(context, wide);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [head, const SizedBox(height: 12), body, const SizedBox(height: 20), pay],
    );
  }

  /// The title, what is paid and how, and the button that records it.
  (Widget, Widget, Widget) _parts(BuildContext context, bool wide) {
    final store = Cafe.of(context);
    final lines = widget.order?.lines ?? store.cart;
    final subtotal = lines.fold(0, (s, l) => s + l.total);
    final discount = _discounted ? (subtotal * store.settings.discountPercent / 100).round() : 0;
    final total = subtotal - discount;
    final isCash = _method == PayMethod.cash;
    final methods = [PayMethod.cash, ...PayMethod.values.where(store.settings.methods.contains)];
    final tendered = isCash ? _cash * 100 : total;
    final enough = tendered >= total;

    final summary = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('Amount due', style: T.small),
        Text(peso(total), style: T.bigMoney),
        const SizedBox(height: 12),
        for (final l in lines) MoneyRow('${l.quantity} x ${l.name}', peso(l.total)),
        if (_discounted) MoneyRow('Senior/PWD ${store.settings.discountPercent}%', peso(-discount)),
        const Divider(height: 24),
        if (store.settings.discountOn)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Senior/PWD discount', style: T.body),
            value: _discounted,
            onChanged: (v) => setState(() => _discounted = v),
          ),
        const SizedBox(height: 12),
        if (methods.length > 1)
          SegmentedButton<PayMethod>(
            showSelectedIcon: false,
            segments: [for (final m in methods) ButtonSegment(value: m, label: Text(m.label))],
            selected: {_method},
            onSelectionChanged: (s) => setState(() => _method = s.first),
          ),
      ],
    );

    final exact = (total / 100).ceil();
    final quick = {
      exact,
      for (final b in [100, 200, 500, 1000])
        if (b > exact) b,
    }.take(4);
    final entry = isCash
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: _Figure('Cash received', peso(tendered))),
                  Expanded(
                    child: enough
                        ? _Figure('Change', peso(tendered - total), color: C.pine)
                        : _Figure('Still due', peso(total - tendered), color: C.red),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final q in quick)
                    OutlinedButton(
                      onPressed: () => setState(() {
                        _cash = q;
                        _quick = true;
                      }),
                      child: Text(q == exact ? 'Exact' : '₱$q'),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              _Keypad(
                onDigits: (d) => setState(() {
                  final next = int.parse(_quick ? d : '$_cash$d');
                  if (next <= 999999) _cash = next;
                  _quick = false;
                }),
                onBack: () => setState(() {
                  _cash = _quick ? 0 : _cash ~/ 10;
                  _quick = false;
                }),
              ),
            ],
          )
        : Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(color: C.sunken, borderRadius: BorderRadius.circular(4)),
            child: Column(
              children: [
                if (_method == PayMethod.gcash && store.gcashQr != null)
                  GcashQr(store.gcashQr!)
                else
                  // Not a QR code: a customer would try to scan it.
                  Icon(_method == PayMethod.gcash ? Icons.phone_android : _method.icon, size: 88, color: C.ink),
                const SizedBox(height: 12),
                Text(
                  _method == PayMethod.card
                      ? 'Charge the card on the terminal, then confirm here.'
                      : store.gcashQr != null
                      ? 'The customer scans this. Confirm once the payment arrives. Tap the QR to make it bigger.'
                      : 'The customer scans the shop\'s printed GCash QR. Confirm once the payment arrives.\n\n'
                            'An owner can add the QR in Settings, under Payment, to show it here.',
                  textAlign: TextAlign.center,
                  style: T.small,
                ),
              ],
            ),
          );

    final head = Row(
      children: [
        Expanded(
          child: Text(
            widget.order == null ? 'Payment' : 'Payment for #${widget.order!.number} ${widget.order!.customer}',
            style: T.title,
          ),
        ),
        IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close), tooltip: 'Close'),
      ],
    );
    final pay = FilledButton(
      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
      onPressed: enough && lines.isNotEmpty
          ? () {
              // A second, very quick tap would sell an empty order.
              if (_paid != null) return;
              final order = widget.order ?? store.placeOrder();
              store.payOrder(order, method: _method, discount: discount, tendered: tendered);
              setState(() => _paid = order);
              toast(context, 'Order #${order.number} paid: ${peso(order.total)}');
              final p = store.printer;
              final drawer = isCash && p.openDrawer;
              if (store.device != null && (p.autoPrint || drawer)) {
                _print(order, receipt: p.autoPrint, drawer: drawer);
              }
            }
          : null,
      child: Text(isCash ? 'Complete sale' : 'Payment received'),
    );
    return (head, _split(wide, summary, entry), pay);
  }

  Widget _done(BuildContext context, bool wide, Order order) {
    final store = Cafe.of(context);
    final p = store.printer;
    final cash = order.method == PayMethod.cash;
    Widget status(IconData icon, String text) => Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        children: [
          Icon(icon, size: 20, color: C.muted),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: T.body)),
        ],
      ),
    );

    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Order #${order.number} paid', style: T.heading),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: C.pineSoft, borderRadius: BorderRadius.circular(4)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(cash ? 'Give change' : 'Paid with ${order.method!.label}', style: T.strong),
              Text(peso(cash ? order.change : order.total), style: T.bigMoney),
            ],
          ),
        ),
        const SizedBox(height: 8),
        if (_printing) status(Icons.print_outlined, 'Sending to the printer'),
        if (_problem != null) ...[const SizedBox(height: 10), Warning('The printer did not work', _problem!)],
        if (store.device == null) status(Icons.print_disabled_outlined, 'No printer is set up'),
        if (cash && p.openDrawer && !_printing)
          status(
            Icons.point_of_sale,
            _drawerSent ? 'Open signal sent to the cash vault' : 'Open the vault with its key',
          ),
        if (_receiptSent && !_printing && _problem == null)
          status(Icons.receipt_long_outlined, 'Receipt sent to printer'),
        if (widget.order == null) status(Icons.coffee_outlined, 'Sent to the barista queue'),
        const SizedBox(height: 24),
        FilledButton(onPressed: () => Navigator.pop(context), child: Text(widget.order == null ? 'New order' : 'Done')),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: store.device == null || _printing ? null : () => _print(order, receipt: true, drawer: false),
          icon: const Icon(Icons.print_outlined, size: 20),
          label: Text(_receiptSent ? 'Print another copy' : 'Print receipt'),
        ),
      ],
    );

    return _split(
      wide,
      info,
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: C.bg, borderRadius: BorderRadius.circular(4)),
        child: Center(child: ReceiptView(order)),
      ),
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure(this.label, this.value, {this.color = C.ink});
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: T.small),
      FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          value,
          style: T.title.copyWith(color: color, fontFeatures: tabular),
        ),
      ),
    ],
  );
}

class _Keypad extends StatelessWidget {
  const _Keypad({required this.onDigits, required this.onBack});
  final ValueChanged<String> onDigits;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    Widget key(String k) => Expanded(
      child: Padding(
        padding: const EdgeInsets.all(3),
        child: Material(
          color: C.sunken,
          borderRadius: BorderRadius.circular(4),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => k == '<' ? onBack() : onDigits(k),
            child: SizedBox(
              height: 52,
              child: Center(
                child: k == '<'
                    ? const Icon(Icons.backspace_outlined, size: 20, semanticLabel: 'Delete')
                    : Text(k, style: T.heading.copyWith(fontSize: 19)),
              ),
            ),
          ),
        ),
      ),
    );
    return Column(
      children: [
        for (final row in const [
          ['1', '2', '3'],
          ['4', '5', '6'],
          ['7', '8', '9'],
          ['00', '0', '<'],
        ])
          Row(children: [for (final k in row) key(k)]),
      ],
    );
  }
}
