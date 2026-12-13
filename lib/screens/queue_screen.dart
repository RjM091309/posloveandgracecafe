import 'package:flutter/material.dart';

import '../models.dart';
import '../store.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/receipt.dart';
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

  @override
  Widget build(BuildContext context) {
    final store = Cafe.of(context);
    final open = store.orders.where((o) => o.status != OrderStatus.done).toList().reversed.toList();
    final served = store.orders.where((o) => o.status == OrderStatus.done).toList();
    final unpaid = store.unpaidOrders.reversed.toList();
    final (shown, empty) = switch (_view) {
      _View.toMake => (open, 'All caught up. New orders appear here.'),
      _View.unpaid => (unpaid, 'No unpaid orders.'),
      _View.served => (served, 'No served orders yet.'),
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
                  child: Row(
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
                );
              },
            ),
    );
  }
}

class _Ticket extends StatelessWidget {
  const _Ticket(this.order);
  final Order order;

  @override
  Widget build(BuildContext context) {
    final store = Cafe.of(context);
    final minutes = DateTime.now().difference(order.time).inMinutes;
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
          Text(minutes < 1 ? 'Just now' : '$minutes min ago', style: T.small),
          if (order.customer.isNotEmpty) Text(order.customer, style: T.heading),
          const Divider(height: 24),
          for (final l in order.lines)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${l.quantity} x ${l.item.name}', style: T.strong),
                  if (l.details.isNotEmpty) Text(l.details, style: T.small.copyWith(color: C.ink)),
                  if (l.item.isDrink && order.status == OrderStatus.preparing) ...[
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
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => Dialog(
                    backgroundColor: Colors.transparent,
                    elevation: 0,
                    child: SingleChildScrollView(child: Center(child: ReceiptView(order))),
                  ),
                ),
                child: Text(order.isPaid ? 'Receipt' : 'Bill'),
              ),
              if (order.status != OrderStatus.done) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton(
                    onPressed: () => store.advance(order),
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
              onPressed: () => showDialog<void>(
                context: context,
                barrierDismissible: false,
                builder: (_) => CheckoutDialog(order: order),
              ),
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
