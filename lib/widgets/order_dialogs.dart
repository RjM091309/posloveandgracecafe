import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/cafe_api.dart';
import '../models.dart';
import '../printing/printer_link.dart';
import '../screens/login_screen.dart' show pinLength;
import '../store.dart';
import '../theme.dart';
import 'common.dart';
import 'receipt.dart';
import 'vault_cash.dart';

/// The receipt or bill of [order], to print again or to void.
Future<void> showOrder(BuildContext context, Order order) =>
    showDialog<void>(context: context, builder: (_) => _OrderDialog(order));

/// Orders of any day, to find an old receipt.
Future<void> showPastOrders(BuildContext context) =>
    showDialog<void>(context: context, builder: (_) => const _PastOrders());

class _OrderDialog extends StatefulWidget {
  const _OrderDialog(this.order);
  final Order order;

  @override
  State<_OrderDialog> createState() => _OrderDialogState();
}

class _OrderDialogState extends State<_OrderDialog> {
  bool _printing = false;

  Future<void> _print() async {
    final store = Cafe.of(context);
    final overlay = Overlay.of(context, rootOverlay: true);
    final number = '#${widget.order.number}';
    setState(() => _printing = true);
    try {
      await store.printReceipt(widget.order);
      toastOn(overlay, '${widget.order.isPaid ? 'Receipt' : 'Bill'} of $number sent to printer');
    } on PrinterException catch (e) {
      toastOn(overlay, e.message, bad: true);
    }
    if (mounted) setState(() => _printing = false);
  }

  Future<void> _void() async {
    final done = await showDialog<bool>(context: context, builder: (_) => _VoidDialog(widget.order));
    if (done != true || !mounted) return;
    final text = 'Order #${widget.order.number} voided';
    toast(context, text);
    if (widget.order.voided!.refund > 0) await openVaultFor(context, text);
  }

  @override
  Widget build(BuildContext context) {
    final store = Cafe.of(context);
    final o = widget.order;
    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text('${o.isPaid ? 'Receipt' : 'Bill'} #${o.number}', style: T.title.copyWith(fontSize: 19)),
                  ),
                  const CloseButton(),
                ],
              ),
            ),
            Flexible(
              child: Container(
                color: C.bg,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Center(child: ReceiptView(o)),
                ),
              ),
            ),
            if (o.voided case final v?)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                child: Text(
                  '${v.reason}. Voided ${shortDate(v.time)}, ${clock(v.time)}${v.by.isEmpty ? '' : ', by ${v.by}'}.'
                  '${v.refund > 0 ? ' ${peso(v.refund)} was taken out of the vault.' : ''}',
                  style: T.small,
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.spaceBetween,
                children: [
                  OutlinedButton.icon(
                    onPressed: store.device == null || _printing ? null : _print,
                    icon: const Icon(Icons.print_outlined, size: 20),
                    label: Text(store.device == null ? 'No printer is set up' : 'Print'),
                  ),
                  if (!o.isVoid)
                    TextButton(
                      style: TextButton.styleFrom(foregroundColor: C.red, minimumSize: const Size(48, 48)),
                      onPressed: _void,
                      child: const Text('Void order'),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Cancels an order. Only with an owner's PIN, whoever is logged in.
class _VoidDialog extends StatefulWidget {
  const _VoidDialog(this.order);
  final Order order;

  @override
  State<_VoidDialog> createState() => _VoidDialogState();
}

class _VoidDialogState extends State<_VoidDialog> {
  static const _reasons = ['Wrong order', 'Customer cancelled', 'Entered twice', 'Other reason'];
  final _pin = TextEditingController();
  String? _reason;
  String? _error;
  bool _inCash = false;

  /// What is not made yet is still on the shelf.
  late bool _putBack = widget.order.status == OrderStatus.preparing;

  @override
  void dispose() {
    _pin.dispose();
    super.dispose();
  }

  void _save() {
    final store = Cafe.of(context);
    final owner = store.ownerWith(_pin.text);
    if (owner == null) {
      setState(() {
        _pin.clear();
        _error = store.lockedFor > 0
            ? 'Too many wrong tries. Wait ${store.lockedFor} seconds.'
            : 'That is not the PIN of an owner.';
      });
      return;
    }
    store.voidOrder(widget.order, by: owner, reason: _reason!, putBack: _putBack, inCash: _inCash);
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final store = Cafe.of(context);
    final o = widget.order;
    final total = peso(o.total);
    final tooMuch = store.refundFor(o, inCash: _inCash) > store.cashExpected;
    return AlertDialog(
      scrollable: true,
      insetPadding: const EdgeInsets.all(16),
      title: Text('Void order #${o.number}?'),
      content: SizedBox(
        width: 360,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('It will no longer count as a sale. This cannot be undone.', style: T.body),
            const SizedBox(height: 16),
            const Text('Reason', style: T.strong),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final r in _reasons)
                  ChoiceChip(
                    label: Text(r),
                    selected: r == _reason,
                    showCheckmark: false,
                    onSelected: (_) => setState(() => _reason = r),
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 12),
                    backgroundColor: C.surface,
                    selectedColor: C.pineSoft,
                    side: BorderSide(color: r == _reason ? C.pine : C.line),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
                    labelStyle: T.strong.copyWith(
                      fontFamily: 'BeVietnamPro',
                      color: r == _reason ? C.pine : C.ink,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Put the ingredients back in stock', style: T.body),
              subtitle: const Text('Only when it was not made yet', style: T.small),
              value: _putBack,
              onChanged: (v) => setState(() => _putBack = v),
            ),
            if (o.isPaid && o.method != PayMethod.cash)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Pay the customer back in cash', style: T.body),
                subtitle: Text(
                  _inCash
                      ? '$total comes out of the vault.'
                      : 'If not, send $total back yourself with ${o.method!.label}. The app cannot do that.',
                  style: T.small,
                ),
                value: _inCash,
                onChanged: (v) => setState(() => _inCash = v),
              )
            else if (o.isPaid)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text('$total comes out of the vault. Give it back to the customer.', style: T.body),
              ),
            if (tooMuch)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  'Only ${peso(store.cashExpected)} is in the vault.',
                  style: T.strong.copyWith(color: C.red),
                ),
              ),
            const SizedBox(height: 8),
            const Text('PIN of an owner', style: T.strong),
            const SizedBox(height: 8),
            TextField(
              controller: _pin,
              obscureText: true,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(pinLength)],
              decoration: InputDecoration(errorText: _error, errorMaxLines: 2),
              onChanged: (_) => setState(() => _error = null),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep order')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: C.red),
          onPressed: _reason == null || tooMuch || _pin.text.length < pinLength ? null : _save,
          child: const Text('Void order'),
        ),
      ],
    );
  }
}

class _PastOrders extends StatefulWidget {
  const _PastOrders();

  @override
  State<_PastOrders> createState() => _PastOrdersState();
}

class _PastOrdersState extends State<_PastOrders> {
  late DateTime _day = _today;
  List<Order>? _shown;
  String? _problem;

  static DateTime get _today {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_shown == null && _problem == null) _open(_day);
  }

  Future<void> _open(DateTime day) async {
    setState(() {
      _day = day;
      _shown = null;
      _problem = null;
    });
    List<Order>? found;
    String? problem;
    try {
      found = await Cafe.of(context).ordersOn(day);
    } on ApiException catch (e) {
      problem = e.message;
    } catch (_) {
      problem = 'The orders of this day could not be opened.';
    }
    // Another day may have been chosen while this one was loading.
    if (!mounted || _day != day) return;
    setState(() {
      _shown = found;
      _problem = problem;
    });
  }

  Future<void> _pickDay() async {
    final day = await showDatePicker(
      context: context,
      initialDate: _day,
      firstDate: DateTime(2025),
      lastDate: _today,
    );
    if (day != null && mounted) await _open(day);
  }

  Widget _order(Order o) => InkWell(
    onTap: () async {
      await showOrder(context, o);
      if (mounted) setState(() {});
    },
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('#${o.number}${o.customer.isEmpty ? '' : ' ${o.customer}'}', style: T.strong),
                Text(
                  '${clock(o.time)}, ${[for (final l in o.lines) '${l.quantity} x ${l.name}'].join(', ')}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: T.small,
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                peso(o.total),
                style: o.isVoid ? T.money.copyWith(decoration: TextDecoration.lineThrough, color: C.muted) : T.money,
              ),
              const SizedBox(height: 4),
              o.isVoid
                  ? const Tag.bad('Void')
                  : o.isPaid
                  ? Tag(o.method!.label)
                  : const Tag.warn('Unpaid'),
            ],
          ),
          const Icon(Icons.chevron_right, color: C.muted),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final orders = _shown;
    final today = _day == _today;
    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 700),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.only(left: 20, right: 12),
                child: Row(
                  children: [
                    Expanded(child: Text('Past orders', style: T.title.copyWith(fontSize: 19))),
                    const CloseButton(),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: 'Day before',
                      onPressed: () => _open(DateTime(_day.year, _day.month, _day.day - 1)),
                      icon: const Icon(Icons.chevron_left),
                    ),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _pickDay,
                        icon: const Icon(Icons.calendar_today_outlined, size: 18),
                        label: Text(today ? 'Today' : '${weekdayName(_day)}, ${shortDate(_day)} ${_day.year}'),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Day after',
                      onPressed: today ? null : () => _open(DateTime(_day.year, _day.month, _day.day + 1)),
                      icon: const Icon(Icons.chevron_right),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              const Divider(),
              Expanded(
                child: _problem != null
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(_problem!, textAlign: TextAlign.center, style: T.body),
                            const SizedBox(height: 12),
                            OutlinedButton(onPressed: () => _open(_day), child: const Text('Try again')),
                          ],
                        ),
                      )
                    : orders == null
                    ? const Center(child: CircularProgressIndicator())
                    : orders.isEmpty
                    ? const Center(child: Text('No orders on this day.', style: T.small))
                    : ListView.separated(
                        itemCount: orders.length,
                        separatorBuilder: (_, _) => const Divider(),
                        itemBuilder: (_, i) => _order(orders[i]),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
