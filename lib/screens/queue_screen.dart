import 'dart:async';

import 'package:flutter/material.dart';

import '../models.dart';
import '../store.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/order_dialogs.dart';
import '../widgets/vault_cash.dart';
import 'checkout_dialog.dart';

/// Barista tickets: what to make and which ingredients each item takes.
class QueueScreen extends StatefulWidget {
  const QueueScreen({super.key});

  @override
  State<QueueScreen> createState() => _QueueScreenState();
}

enum _View { toMake, unpaid, served }

class _QueueScreenState extends State<QueueScreen> {
  _View _view = _View.toMake;

  /// Served orders pile up through the day, so only the newest show at first.
  static const _shortList = 24;
  bool _allServed = false;
  late final Timer _clock;

  @override
  void initState() {
    super.initState();
    // Keeps the minutes on the tickets right while nothing else changes.
    _clock = Timer.periodic(const Duration(seconds: 30), (_) {
      if (Visibility.of(context)) setState(() {});
    });
  }

  @override
  void dispose() {
    _clock.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = Cafe.of(context);
    final open = store.orders.where((o) => o.isOpen).toList().reversed.toList();
    final served = store.orders.where((o) => o.status == OrderStatus.done && !o.isVoid).toList();
    final unpaid = store.unpaidOrders.reversed.toList();
    final (shown, empty) = switch (_view) {
      _View.toMake => (open, 'All caught up. New orders appear here.'),
      _View.unpaid => (unpaid, 'No unpaid orders.'),
      _View.served => (_allServed ? served : served.take(_shortList).toList(), 'No served orders yet.'),
    };

    return ScreenFrame(
      title: 'Orders',
      actions: [
        SegmentedButton<_View>(
          showSelectedIcon: false,
          style: SegmentedButton.styleFrom(backgroundColor: C.surface),
          segments: [
            ButtonSegment(value: _View.toMake, label: Text('To make (${open.length})')),
            ButtonSegment(value: _View.unpaid, label: Text('Unpaid (${unpaid.length})')),
            ButtonSegment(value: _View.served, label: Text('Served (${served.length})')),
          ],
          selected: {_view},
          onSelectionChanged: (s) => setState(() => _view = s.first),
        ),
        OutlinedButton(onPressed: () => showPastOrders(context), child: const Text('Past orders')),
      ],
      child: shown.isEmpty
          ? Center(child: Text(empty, style: T.small))
          : LayoutBuilder(
              builder: (context, box) {
                // Tickets differ in height, so deal them into columns.
                final fits = (box.maxWidth / 340).floor().clamp(1, 4);
                // Few tickets share the full width; a lone one still stays readable.
                final columns = fits.clamp(1, shown.length < 2 ? 2 : shown.length);
                return SingleChildScrollView(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (var c = 0; c < columns; c++) ...[
                            if (c > 0) const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                children: [
                                  for (var i = c; i < shown.length; i += columns)
                                    Padding(padding: const EdgeInsets.only(bottom: 12), child: _Ticket(shown[i])),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                      if (_view == _View.served && served.length > _shortList)
                        TextButton(
                          onPressed: () => setState(() => _allServed = !_allServed),
                          child: Text(_allServed ? 'Show fewer' : 'Show all ${served.length}'),
                        ),
                    ],
                  ),
                );
              },
            ),
    );
  }
}

class _Ticket extends StatelessWidget {
  const _Ticket(this.order);
  final Order order;

  Future<void> _takePayment(BuildContext context) async {
    if (!await ensureDayStarted(context) || !context.mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => CheckoutDialog(order: order),
    );
  }

  /// Asks first, since an order cannot go back a step.
  Future<void> _advance(BuildContext context, CafeStore store) async {
    final number = '#${order.number}';
    final from = order.status;
    final ready = from == OrderStatus.preparing;
    final sure = await confirm(
      context,
      title: ready ? 'Is order $number ready?' : 'Was order $number served?',
      text: ready
          ? [for (final l in order.lines) '${l.quantity} x ${l.name}'].join('\n')
          : order.isPaid
          ? 'It moves to Served.'
          : 'It moves to Served, but ${peso(order.total)} is still unpaid. You can find it under Unpaid.',
      action: ready ? 'Mark ready' : 'Mark served',
    );
    if (!sure || order.status != from || order.isVoid) return;
    store.advance(order);
    if (context.mounted) toast(context, 'Order $number ${ready ? 'is ready' : 'served'}');
  }

  @override
  Widget build(BuildContext context) {
    final store = Cafe.of(context);
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text('#${order.number}', style: T.title)),
              if (!order.isPaid) ...[const Tag.bad('Unpaid'), const SizedBox(width: 6)],
              order.status == OrderStatus.preparing ? Tag.warn(order.status.label) : Tag(order.status.label),
            ],
          ),
          Text(agoText(order.time, DateTime.now()), style: T.small),
          if (order.customer.isNotEmpty) Text(order.customer, style: T.heading),
          const Divider(height: 24),
          for (final l in order.lines)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${l.quantity} x ${l.name}', style: T.strong),
                  if (l.details.isNotEmpty) Text(l.details, style: T.small.copyWith(color: C.ink)),
                  if (l.isDrink && order.status == OrderStatus.preparing) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final e in l.needs.entries)
                          if (!e.key.startsWith('cup')) _Dose(store.ingredient(e.key), e.value),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          Row(
            children: [
              OutlinedButton(
                onPressed: () => showOrder(context, order),
                child: Text(order.isPaid ? 'Receipt' : 'Bill'),
              ),
              if (order.status != OrderStatus.done) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton(
                    onPressed: () => _advance(context, store),
                    child: Text(order.status == OrderStatus.preparing ? 'Mark ready' : 'Mark served'),
                  ),
                ),
              ],
            ],
          ),
          if (!order.isPaid) ...[
            const SizedBox(height: 8),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: C.mango, foregroundColor: C.ink),
              onPressed: () => _takePayment(context),
              child: Text('Take payment ${peso(order.total)}'),
            ),
          ],
        ],
      ),
    );
  }
}

class _Dose extends StatelessWidget {
  const _Dose(this.ingredient, this.amount);
  final Ingredient ingredient;
  final double amount;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
    decoration: BoxDecoration(color: C.sunken, borderRadius: BorderRadius.circular(4)),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: ingredient.color,
            borderRadius: BorderRadius.circular(3),
            border: Border.all(color: const Color(0x2214231C)),
          ),
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text('${ingredient.name} ${qty(amount)} ${ingredient.unit}', style: T.small.copyWith(color: C.ink)),
        ),
      ],
    ),
  );
}
