import 'dart:typed_data';

import '../models.dart';

/// Opens the cash drawer plugged into the printer (pin 2, the usual one).
const drawerKick = [0x1B, 0x70, 0x00, 0x19, 0xFA];

/// The receipt in ESC/POS, the language of most thermal printers. It says the
/// same as ReceiptView; change both together.
Uint8List receiptBytes(Order order, PrinterSettings p) {
  final out = _Paper(p.paperMm == 58 ? 32 : 48);
  final at = order.paidAt ?? order.time;
  out
    ..center(p.shopName, big: true)
    ..center(p.address)
    ..rule()
    ..text('Order #${order.number}', bold: true)
    ..row(dateText(at), clock(at))
    ..text(order.customer)
    ..text(order.cashier.isEmpty ? '' : 'Cashier: ${order.cashier}')
    ..rule();
  for (final l in order.lines) {
    out
      ..row('${l.quantity} x ${l.name}', plainPeso(l.total))
      ..text(l.details, indent: 2);
  }
  out.rule();
  if (order.discount > 0) {
    out
      ..row('Subtotal', plainPeso(order.subtotal))
      ..row('Senior/PWD discount', plainPeso(-order.discount));
  }
  out.row('TOTAL', plainPeso(order.total), big: true);
  if (order.isPaid) {
    out.row(order.method!.label, plainPeso(order.tendered));
  } else if (!order.isVoid) {
    out.center('NOT YET PAID', big: true);
  }
  if (order.method == PayMethod.cash) out.row('Change', plainPeso(order.change));
  if (order.isVoid) out.center('VOID', big: true);
  out
    ..rule()
    ..center(p.footer)
    ..center('Not an official receipt');
  return out.finish();
}

Uint8List testBytes(PrinterSettings p) =>
    (_Paper(p.paperMm == 58 ? 32 : 48)
          ..center(p.shopName, big: true)
          ..center(p.address)
          ..rule()
          ..center('Printer test')
          ..row('Left edge', 'Right edge')
          ..rule()
          ..center('The printer works.'))
        .finish();

/// These printers have no peso sign, and differ in how they print accents.
String plain(String s) {
  s = s.replaceAll('₱', '');
  const from = 'áàâäãåéèêëíìîïóòôöõúùûüñçÁÀÂÄÃÅÉÈÊËÍÌÎÏÓÒÔÖÕÚÙÛÜÑÇ‘’“”–—';
  const to = 'aaaaaaeeeeiiiiooooouuuuncAAAAAAEEEEIIIIOOOOOUUUUNC\'\'""--';
  return s.split('').map((c) {
    final i = from.indexOf(c);
    if (i >= 0) return to[i];
    final code = c.codeUnitAt(0);
    return code >= 0x20 && code < 0x7F ? c : (c.trim().isEmpty ? ' ' : '?');
  }).join();
}

class _Paper {
  _Paper(this.width) {
    _bytes.add(const [0x1B, 0x40]); // Reset
  }

  /// Letters that fit on one line.
  final int width;
  final _bytes = BytesBuilder();

  void _line(String s, {bool bold = false, bool big = false}) {
    _bytes
      ..add([0x1B, 0x45, bold || big ? 1 : 0])
      // Twice as tall but not wider, so lines hold the same number of letters.
      ..add([0x1D, 0x21, big ? 1 : 0])
      ..add(s.trimRight().codeUnits)
      ..addByte(0x0A);
  }

  static List<String> _wrap(String s, int width) {
    final lines = <String>[];
    var line = '';
    for (var word in plain(s).split(' ').where((w) => w.isNotEmpty)) {
      if (line.isNotEmpty && line.length + 1 + word.length > width) {
        lines.add(line);
        line = '';
      }
      while (word.length > width) {
        lines.add(word.substring(0, width));
        word = word.substring(width);
      }
      line = line.isEmpty ? word : '$line $word';
    }
    if (line.isNotEmpty) lines.add(line);
    return lines;
  }

  /// Prints nothing when [s] is empty.
  void text(String s, {bool bold = false, int indent = 0}) {
    for (final l in _wrap(s, width - indent)) {
      _line(' ' * indent + l, bold: bold);
    }
  }

  void center(String s, {bool big = false}) {
    for (final l in _wrap(s, width)) {
      _line(' ' * ((width - l.length) ~/ 2) + l, big: big);
    }
  }

  void row(String a, String b, {bool big = false}) {
    final right = plain(b);
    final left = _wrap(a, width - right.length - 1);
    _line((left.firstOrNull ?? '').padRight(width - right.length) + right, big: big);
    for (final l in left.skip(1)) {
      _line(l, big: big);
    }
  }

  void rule() => _line('-' * width);

  /// Feeds the last line past the tear bar.
  Uint8List finish() => (_bytes..add(const [0x1B, 0x64, 4])).toBytes();
}
