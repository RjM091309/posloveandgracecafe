import 'package:flutter/material.dart';

import '../models.dart';
import '../store.dart';

/// On-screen copy of the thermal receipt, at the chosen paper width.
class ReceiptView extends StatelessWidget {
  const ReceiptView(this.order, {super.key});
  final Order order;

  @override
  Widget build(BuildContext context) {
    final p = Cafe.of(context).printer;
    const ink = Color(0xFF1B1B1B);
    final style = TextStyle(fontFamily: 'PlexMono', fontSize: p.paperMm == 58 ? 11.5 : 12.5, height: 1.45, color: ink);
    final bold = style.copyWith(fontWeight: FontWeight.w600);
    Widget row(String a, String b, [TextStyle? s]) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: Text(a, style: s ?? style)),
        const SizedBox(width: 8),
        Text(b, style: s ?? style),
      ],
    );
    final rule = Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: CustomPaint(painter: _Dashes(), size: const Size(double.infinity, 1)),
    );

    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: p.paperMm == 58 ? 250 : 330),
      child: PhysicalShape(
        clipper: _TornEdge(),
        color: Colors.white,
        elevation: 2,
        shadowColor: const Color(0x5514231C),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 22, 16, 26),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(p.shopName, textAlign: TextAlign.center, style: bold.copyWith(fontSize: 16)),
              if (p.address.isNotEmpty) Text(p.address, textAlign: TextAlign.center, style: style),
              rule,
              Text('Order #${order.number}', style: bold),
              row(dateText(order.paidAt ?? order.time), clock(order.paidAt ?? order.time)),
              if (order.customer.isNotEmpty) Text(order.customer, style: style),
              if (order.cashier.isNotEmpty) Text('Cashier: ${order.cashier}', style: style),
              rule,
              for (final l in order.lines) ...[
                row('${l.quantity} x ${l.name}', plainPeso(l.total)),
                if (l.details.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(left: 14),
                    child: Text(l.details, style: style.copyWith(color: const Color(0xFF555555))),
                  ),
              ],
              rule,
              if (order.discount > 0) ...[
                row('Subtotal', plainPeso(order.subtotal)),
                row('Senior/PWD discount', plainPeso(-order.discount)),
              ],
              row('TOTAL', plainPeso(order.total), bold.copyWith(fontSize: 15)),
              if (order.isPaid)
                row(order.method!.label, plainPeso(order.tendered))
              else if (!order.isVoid)
                Text('NOT YET PAID', textAlign: TextAlign.center, style: bold),
              if (order.method == PayMethod.cash) row('Change', plainPeso(order.change)),
              if (order.isVoid) Text('VOID', textAlign: TextAlign.center, style: bold.copyWith(fontSize: 16)),
              rule,
              if (p.footer.isNotEmpty) Text(p.footer, textAlign: TextAlign.center, style: style),
              Text('Not an official receipt', textAlign: TextAlign.center, style: style),
            ],
          ),
        ),
      ),
    );
  }
}

class _Dashes extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = const Color(0xFF888888);
    for (var x = 0.0; x < size.width; x += 7) {
      canvas.drawRect(Rect.fromLTWH(x, 0, 4, 1), paint);
    }
  }

  @override
  bool shouldRepaint(_Dashes old) => false;
}

class _TornEdge extends CustomClipper<Path> {
  @override
  Path getClip(Size size) {
    final teeth = (size.width / 9).round();
    final step = size.width / teeth;
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width, size.height - 5);
    for (var i = 0; i < teeth; i++) {
      final x = size.width - i * step;
      path
        ..lineTo(x - step / 2, size.height)
        ..lineTo(x - step, size.height - 5);
    }
    return path..close();
  }

  @override
  bool shouldReclip(_TornEdge old) => false;
}
