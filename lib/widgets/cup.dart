import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../models.dart';
import '../store.dart';
import '../theme.dart';

/// Draws a drink from its recipe, each ingredient a layer sized by volume, and
/// a pastry from its kind and the color of its ingredient.
class CupView extends StatelessWidget {
  const CupView(this.item, {super.key, this.addOns = const [], this.faded = false});

  final MenuItem item;
  final List<AddOn> addOns;
  final bool faded;

  @override
  Widget build(BuildContext context) {
    final store = Cafe.of(context);
    final _Drawing painter;
    final String key;
    if (!item.isDrink) {
      final id = item.recipe.firstOrNull?.ingredientId ?? 'cookie';
      final color = store.ingredient(id).color;
      painter = _PastryPainter(item.icon, color, faded: faded);
      key = 'p${item.icon.codePoint} ${color.toARGB32()} $faded';
    } else {
      final volumes = <Ingredient, double>{};
      void add(String id, double n) {
        final i = store.ingredient(id);
        if (i.layer != Layer.none) volumes[i] = (volumes[i] ?? 0) + n * i.volume;
      }

      for (final r in item.recipe) {
        add(r.ingredientId, r.amount);
      }
      for (final a in addOns) {
        add(a.ingredientId, a.amount);
      }
      final layers = volumes.entries.toList()..sort((a, b) => a.key.layer.index.compareTo(b.key.layer.index));
      key =
          'd${item.iced} ${item.foam} $faded ${[for (final l in layers) '${l.key.color.toARGB32()}:${l.value}'].join(',')}';
      painter = _CupPainter(
        [for (final l in layers) (l.key.color, l.value)],
        iced: item.iced,
        foam: item.foam,
        faded: faded,
      );
    }
    return ExcludeSemantics(child: AspectRatio(aspectRatio: .9, child: _Picture(painter, key)));
  }
}

/// A finished drawing, kept as a picture. The menu shows a dozen cups at once,
/// and drawing their clipped layers again on every frame of a dialog or a
/// scroll was too slow for the tablet; a picture is cheap to show again.
class _Picture extends StatelessWidget {
  const _Picture(this.painter, this.name);
  final _Drawing painter;
  final String name;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(painter: _PicturePainter(painter, name, MediaQuery.devicePixelRatioOf(context)), size: Size.infinite);
}

class _PicturePainter extends CustomPainter {
  _PicturePainter(this.drawing, this.name, this.ratio);
  final _Drawing drawing;
  final String name;
  final double ratio;

  static final _kept = <String, ui.Image>{};

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final width = (size.width * ratio).ceil();
    final height = (size.height * ratio).ceil();
    final key = '$name $width $height';
    var image = _kept[key];
    if (image == null) {
      final recorder = ui.PictureRecorder();
      drawing.paint(Canvas(recorder)..scale(width / size.width, height / size.height), size);
      final picture = recorder.endRecording();
      image = picture.toImageSync(width, height);
      picture.dispose();
      // Old pictures are let go, not disposed: one may still be on screen.
      if (_kept.length > 300) _kept.remove(_kept.keys.first);
      _kept[key] = image;
    }
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      Offset.zero & size,
      Paint()..filterQuality = FilterQuality.medium,
    );
  }

  @override
  bool shouldRepaint(_PicturePainter old) => name != old.name || ratio != old.ratio;
}

/// Draws on a 90 by 100 board, scaled to the space there is.
abstract class _Drawing extends CustomPainter {
  const _Drawing({required this.faded});

  /// Pale, for what cannot be sold. Mixing in white is much cheaper to draw
  /// than making a finished picture see-through.
  final bool faded;

  Color tone(Color c) => faded ? Color.lerp(c, Colors.white.withValues(alpha: c.a), .62)! : c;

  Paint fill(Color c) => Paint()..color = tone(c);

  Paint line(Color c, double width) => Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..color = tone(c);

  Paint blend(Rect r, List<Color> colors, {bool across = false}) => Paint()
    ..shader = LinearGradient(
      begin: across ? Alignment.centerLeft : Alignment.topCenter,
      end: across ? Alignment.centerRight : Alignment.bottomCenter,
      colors: [for (final c in colors) tone(c)],
    ).createShader(r);

  void draw(Canvas canvas);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 90, size.height / 100);
    draw(canvas);
    canvas.restore();
  }
}

Rect _oval(double x, double y, double rx, double ry) =>
    Rect.fromCenter(center: Offset(x, y), width: rx * 2, height: ry * 2);

/// A glass seen slightly from above: round at the rim and at the base.
class _Glass {
  const _Glass(this.x, this.top, this.bottom, this.topR, this.bottomR, this.corner);
  final double x, top, bottom, topR, bottomR, corner;

  static const tilt = .2;

  double radius(double y) => topR + (bottomR - topR) * ((y - top) / (bottom - top));

  Path get path => Path()
    ..moveTo(x - topR, top)
    ..lineTo(x - radius(bottom - corner), bottom - corner)
    ..quadraticBezierTo(x - bottomR, bottom, x - bottomR + corner, bottom + bottomR * tilt * .6)
    ..quadraticBezierTo(x, bottom + bottomR * tilt * 1.2, x + bottomR - corner, bottom + bottomR * tilt * .6)
    ..quadraticBezierTo(x + bottomR, bottom, x + radius(bottom - corner), bottom - corner)
    ..lineTo(x + topR, top)
    ..arcTo(_oval(x, top, topR, topR * tilt), 0, -math.pi, false)
    ..close();

  Rect ring(double y) => _oval(x, y, radius(y), radius(y) * tilt);

  /// Everything below height [y], with the round edge a liquid has in a glass.
  Path below(double y) => Path()
    ..moveTo(x - topR - 2, y)
    ..lineTo(x - radius(y), y)
    ..arcTo(ring(y), math.pi, -math.pi, false)
    ..lineTo(x + topR + 2, y)
    ..lineTo(x + topR + 2, 100)
    ..lineTo(x - topR - 2, 100)
    ..close();
}

class _CupPainter extends _Drawing {
  const _CupPainter(this.layers, {required this.iced, required this.foam, required super.faded});

  /// Color and volume, from the bottom up.
  final List<(Color, double)> layers;
  final bool iced;
  final bool foam;

  static const _edge = Color(0xFF9FB3A9);
  static const _cream = Color(0xFFFFF9EE);
  static const _crema = Color(0xFFC08A4E);

  static const _mug = _Glass(40, 30, 84, 27, 19.5, 9);
  static const _mugInside = _Glass(40, 30, 79.5, 24.4, 16.8, 7.5);
  static const _tumbler = _Glass(44, 20, 91, 24, 17.5, 4);
  static const _tumblerInside = _Glass(44, 20, 87.5, 21.8, 15.6, 3.5);

  @override
  void draw(Canvas canvas) {
    final glass = iced ? _tumbler : _mug;
    final inside = iced ? _tumblerInside : _mugInside;

    if (iced) {
      canvas.drawOval(_oval(44, 94.5, 23, 3.6), fill(const Color(0xFFE6EBE7)));
    } else {
      _saucer(canvas);
      _handle(canvas);
    }

    final rect = Rect.fromLTRB(glass.x - glass.topR, glass.top, glass.x + glass.topR, glass.bottom);
    canvas.drawPath(
      glass.path,
      blend(rect, const [Color(0xFFDDE7E1), Color(0xFFF8FBF9), Color(0xFFF8FBF9), Color(0xFFDDE7E1)], across: true),
    );
    canvas.drawOval(glass.ring(glass.top), fill(const Color(0xFFEDF3EF)));

    final total = layers.fold(0.0, (s, l) => s + l.$2);
    double? surface;
    if (total > 0) {
      final full = iced ? ((total + 70) / 310).clamp(.35, .85) : (total / 330).clamp(.3, .78);
      surface = inside.bottom - (inside.bottom - inside.top) * full;
      _liquid(canvas, inside, surface, total);
    }
    if (iced) {
      _straw(canvas, surface ?? glass.bottom - 8);
      if (surface != null) _ice(canvas, inside, surface);
    }

    // Light along the glass.
    canvas.save();
    canvas.clipPath(glass.path);
    final x = glass.x, r = glass.topR;
    canvas.drawPath(
      Path()
        ..moveTo(x - r * .78, glass.top + 9)
        ..lineTo(x - r * .56, glass.top + 10)
        ..lineTo(x - glass.bottomR * .58, glass.bottom - 8)
        ..lineTo(x - glass.bottomR * .76, glass.bottom - 10)
        ..close(),
      fill(const Color(0x4DFFFFFF)),
    );
    canvas.drawLine(
      Offset(x + r * .78, glass.top + 10),
      Offset(x + glass.bottomR * .82, glass.bottom - 12),
      line(const Color(0x59FFFFFF), 1.5),
    );
    canvas.restore();

    canvas.drawPath(glass.path, line(_edge, 1.5));
    canvas.drawOval(glass.ring(glass.top), line(_edge, 1.5));
    canvas.drawArc(glass.ring(glass.top + .9), math.pi * .55, math.pi * .3, false, line(const Color(0xCCFFFFFF), 1));

    if (iced) {
      for (final (dx, y, s) in const [(-18.0, 47.0, 1.1), (-15.5, 63.0, 1.4), (16.5, 55.0, 1.3), (14.0, 74.0, 1.0)]) {
        canvas.drawOval(_oval(x + dx, y, s, s * 1.35), fill(const Color(0xB3FFFFFF)));
      }
    } else {
      _steam(canvas);
    }
  }

  void _saucer(Canvas canvas) {
    canvas.drawOval(_oval(41, 91.5, 35, 6), fill(const Color(0xFFD3DED7)));
    canvas.drawOval(_oval(41, 89.5, 35, 6), fill(const Color(0xFFF1F6F3)));
    canvas.drawOval(_oval(41, 89.5, 35, 6), line(const Color(0xFFC3D1C9), .9));
    canvas.drawOval(_oval(41, 88.8, 24, 3.6), fill(const Color(0xFFDCE6E0)));
  }

  void _handle(Canvas canvas) {
    final path = Path()
      ..moveTo(64, 40)
      ..cubicTo(79, 35, 84, 47, 78, 57)
      ..cubicTo(74, 64, 67, 67, 61, 68);
    canvas.drawPath(path, line(_edge, 6));
    canvas.drawPath(path, line(const Color(0xFFEFF5F1), 3.4));
  }

  void _steam(Canvas canvas) {
    for (final (x, y, h) in const [(32.0, 19.0, 12.0), (41.0, 17.0, 15.0), (50.0, 19.0, 11.0)]) {
      canvas.drawPath(
        Path()
          ..moveTo(x, y)
          ..cubicTo(x - 4, y - h * .35, x + 4, y - h * .6, x, y - h),
        line(const Color(0x66A9BAB1), 1.7),
      );
    }
  }

  void _liquid(Canvas canvas, _Glass inside, double surface, double total) {
    canvas.save();
    canvas.clipPath(inside.path);
    final height = inside.bottom + inside.bottomR * _Glass.tilt - surface;

    // From the top layer down, each blending a little into the one above it.
    canvas.drawPath(inside.below(surface), fill(layers.last.$1));
    var at = 1.0;
    for (var i = layers.length - 1; i > 0; i--) {
      final share = layers[i].$2 / total;
      at -= share;
      final soft = math.min(math.min(share, layers[i - 1].$2 / total) * .3, .07) * height;
      final y = surface + (1 - at) * height;
      const steps = 6;
      for (var n = 1; n <= steps; n++) {
        final mixed = Color.lerp(layers[i].$1, layers[i - 1].$1, n / steps)!;
        canvas.drawPath(inside.below(y - soft + soft * 2 * n / steps), fill(mixed));
      }
    }

    if (foam) {
      final band = Path.combine(PathOperation.difference, inside.below(surface), inside.below(surface + 5));
      canvas.drawPath(band, fill(_cream));
    }

    // Darker toward the sides, so the glass looks round.
    final rect = Rect.fromLTRB(inside.x - inside.topR, surface, inside.x + inside.topR, 92);
    canvas.drawPath(
      inside.below(surface),
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0x2E1B0E06), Color(0x00000000), Color(0x00000000), Color(0x381B0E06)],
          stops: [0, .3, .68, 1],
        ).createShader(rect),
    );
    canvas.restore();

    final ring = inside.ring(surface);
    final top = layers.last.$1;
    if (!foam) {
      canvas.drawOval(ring, fill(Color.lerp(top, _crema, .55)!));
      canvas.drawOval(ring.deflate(1.3), fill(Color.lerp(top, Colors.white, .1)!));
      return;
    }
    canvas.drawOval(ring, fill(_cream));
    final hasCoffee = layers.last.$1.computeLuminance() < .1;
    canvas.drawOval(ring.deflate(1.5), fill(hasCoffee ? _crema : Color.lerp(layers.first.$1, _cream, .45)!));
    _heart(canvas, ring.center, ring.width * .27, ring.height * .34);
  }

  /// Latte art.
  void _heart(Canvas canvas, Offset c, double rx, double ry) {
    canvas.drawPath(
      Path()
        ..moveTo(c.dx, c.dy + ry)
        ..cubicTo(c.dx - rx * 1.5, c.dy + ry * .1, c.dx - rx, c.dy - ry * 1.3, c.dx, c.dy - ry * .45)
        ..cubicTo(c.dx + rx, c.dy - ry * 1.3, c.dx + rx * 1.5, c.dy + ry * .1, c.dx, c.dy + ry)
        ..close(),
      fill(_cream),
    );
  }

  void _straw(Canvas canvas, double surface) {
    final from = Offset(50 - (surface - 30) * .07, surface + 3);
    const to = Offset(58, 3);
    canvas.drawLine(from, to, line(const Color(0xFF0F3D2D), 4.6));
    canvas.drawLine(from, to, line(C.pine, 3.4));
    canvas.drawLine(from.translate(-.8, 0), to.translate(-.8, 0), line(const Color(0x73FFFFFF), .9));
  }

  void _ice(Canvas canvas, _Glass inside, double surface) {
    canvas.save();
    canvas.clipPath(inside.path);
    const s = 12.5;
    for (final (dx, dy, turn) in const [(5.0, 21.0, .5), (-10.0, 15.0, .2), (10.5, 6.0, .3), (-8.0, 1.5, -.28)]) {
      canvas.save();
      canvas.translate(inside.x + dx, surface + dy);
      canvas.rotate(turn);
      final box = Rect.fromCenter(center: Offset.zero, width: s, height: s);
      final cube = RRect.fromRectAndRadius(box, const Radius.circular(2.8));
      canvas.drawRRect(cube, blend(box, const [Color(0xB8FFFFFF), Color(0x47EAF5FA)]));
      canvas.drawRRect(cube, line(const Color(0xCCFFFFFF), .9));
      canvas.drawLine(const Offset(-3.6, -3.4), const Offset(1.6, -3.4), line(const Color(0xE6FFFFFF), 1.2));
      canvas.restore();
    }
    canvas.restore();
  }

  // The layers are a copy, so an edited recipe does show up as a difference.
  @override
  bool shouldRepaint(_CupPainter old) =>
      iced != old.iced || foam != old.foam || faded != old.faded || !listEquals(layers, old.layers);
}

class _PastryPainter extends _Drawing {
  const _PastryPainter(this.icon, this.color, {required super.faded});

  /// Which pastry to draw; anything unknown is drawn as a croissant.
  final IconData icon;
  final Color color;

  Color get _dark => Color.lerp(color, const Color(0xFF6B3410), .5)!;
  Color get _light => Color.lerp(color, const Color(0xFFFFF3D6), .5)!;

  @override
  void draw(Canvas canvas) {
    canvas.drawOval(_oval(45, 87, 38, 7), fill(const Color(0xFFD3DED7)));
    canvas.drawOval(_oval(45, 85, 38, 7), fill(const Color(0xFFF1F6F3)));
    canvas.drawOval(_oval(45, 85, 38, 7), line(const Color(0xFFC3D1C9), .9));
    canvas.drawOval(_oval(45, 84.5, 27, 4), fill(const Color(0xFFDCE6E0)));
    if (icon == Icons.donut_large) {
      _ensaymada(canvas);
    } else if (icon == Icons.cookie) {
      _cookie(canvas);
    } else if (icon == Icons.breakfast_dining) {
      _loafSlice(canvas);
    } else {
      _croissant(canvas);
    }
  }

  void _ensaymada(Canvas canvas) {
    // One long roll coiled into a low bun, its middle a little higher.
    final bun = _oval(45, 63, 33, 19);
    canvas.drawOval(_oval(45, 69, 32, 17), fill(_dark));
    canvas.drawOval(bun, blend(bun, [_light, color]));
    canvas.drawOval(bun, line(_dark, 1));
    Path coil(double lift) {
      final path = Path();
      for (var i = 0; i <= 90; i++) {
        final left = 1 - i / 90;
        final turn = math.pi * .2 + i / 90 * math.pi * 4.6;
        final r = 3 + 30 * left;
        final p = Offset(45 + math.cos(turn) * r, 63 - (1 - left) * 8 - lift + math.sin(turn) * r * .57);
        i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
      }
      return path;
    }

    canvas.drawPath(coil(-1.8), line(const Color(0x8CFFFFFF), 1.6));
    canvas.drawPath(coil(0), line(_dark, 1.6));
    // Grated cheese.
    for (final (x, y, turn) in const [
      (38.0, 51.0, .5),
      (50.0, 49.0, -.4),
      (45.0, 56.0, .1),
      (31.0, 56.0, -.6),
      (59.0, 55.0, .7),
      (24.0, 63.0, .3),
      (38.0, 63.0, -.3),
      (52.0, 63.0, .4),
      (66.0, 64.0, -.5),
      (33.0, 71.0, .6),
      (48.0, 73.0, -.2),
      (60.0, 71.0, .2),
    ]) {
      final d = Offset(math.cos(turn), math.sin(turn)) * 3;
      canvas.drawLine(Offset(x, y) - d, Offset(x, y) + d, line(const Color(0xFFDE9A22), 2.4));
      canvas.drawLine(Offset(x, y) - d, Offset(x, y) + d, line(const Color(0xFFFFE9A8), 1.5));
    }
  }

  void _croissant(Canvas canvas) {
    // Puffed segments along a curve, the tips first and the middle on top.
    const center = Offset(45, 84);
    for (final (turn, width, length) in const [
      (-1.16, 9.0, 15.0),
      (1.16, 9.0, 15.0),
      (-.8, 13.0, 22.0),
      (.8, 13.0, 22.0),
      (-.42, 16.0, 28.0),
      (.42, 16.0, 28.0),
      (0.0, 18.0, 32.0),
    ]) {
      canvas.save();
      canvas.translate(center.dx, center.dy);
      canvas.rotate(turn);
      final box = Rect.fromCenter(center: const Offset(0, -28), width: width, height: length);
      final piece = RRect.fromRectAndRadius(box, Radius.circular(width * .48));
      canvas.drawRRect(piece, blend(box, [_light, color, _dark]));
      canvas.drawRRect(piece, line(_dark, 1));
      canvas.drawLine(
        Offset(-width * .2, -28 - length * .28),
        Offset(-width * .2, -28 + length * .05),
        line(const Color(0x80FFFFFF), 1.6),
      );
      canvas.restore();
    }
  }

  void _cookie(Canvas canvas) {
    final edge = Path();
    for (var i = 0; i <= 72; i++) {
      final a = i * math.pi / 36;
      final r = 28.5 + math.sin(a * 6) * .45 + math.sin(a * 11 + 1) * .35;
      final p = Offset(45 + math.cos(a) * r, 53 + math.sin(a) * r);
      i == 0 ? edge.moveTo(p.dx, p.dy) : edge.lineTo(p.dx, p.dy);
    }
    edge.close();
    canvas.drawPath(edge.shift(const Offset(0, 2.5)), fill(_dark));
    canvas.drawPath(edge, blend(const Rect.fromLTRB(16, 24, 74, 82), [_light, color]));
    canvas.drawPath(edge, line(_dark, 1));
    for (final (x, y) in const [(31.0, 66.0), (50.0, 70.0), (62.0, 46.0), (38.0, 35.0), (25.0, 50.0), (46.0, 55.0)]) {
      canvas.drawCircle(Offset(x, y), 1.1, fill(_dark));
    }
    for (final (x, y, s) in const [
      (34.0, 43.0, 4.6),
      (52.0, 37.0, 4.2),
      (58.0, 58.0, 4.8),
      (41.0, 62.0, 4.4),
      (27.0, 58.0, 3.4),
      (47.0, 49.0, 3.6),
      (53.0, 72.0, 3.2),
      (66.0, 49.0, 2.8),
    ]) {
      canvas.drawOval(_oval(x, y, s, s * .86), fill(const Color(0xFF4A2618)));
      canvas.drawOval(_oval(x - s * .3, y - s * .32, s * .34, s * .22), fill(const Color(0x80FFFFFF)));
    }
  }

  void _loafSlice(Canvas canvas) {
    Path slice(double inset) => Path()
      ..moveTo(20 + inset, 82 - inset)
      ..lineTo(20 + inset, 50)
      ..cubicTo(11 + inset, 42, 18 + inset, 27 + inset, 45, 27 + inset)
      ..cubicTo(72 - inset, 27 + inset, 79 - inset, 42, 70 - inset, 50)
      ..lineTo(70 - inset, 82 - inset)
      ..close();
    const box = Rect.fromLTRB(15, 27, 80, 82);
    final crust = Color.lerp(color, const Color(0xFF6B3410), .7)!;
    canvas.drawPath(slice(0).shift(const Offset(5, -1.5)), fill(Color.lerp(crust, Colors.black, .18)!));
    canvas.drawPath(slice(0), fill(crust));
    canvas.drawPath(slice(3), blend(box, [_light, Color.lerp(color, _light, .45)!]));
    for (final (x, y) in const [
      (33.0, 43.0),
      (57.0, 41.0),
      (64.0, 52.0),
      (27.0, 60.0),
      (45.0, 50.0),
      (35.0, 74.0),
      (60.0, 72.0),
      (48.0, 38.0),
    ]) {
      canvas.drawOval(_oval(x, y, 1.5, 1.1), fill(crust));
    }
    // Banana pieces.
    for (final (x, y, s) in const [(37.0, 57.0, 6.4), (54.0, 62.0, 5.8)]) {
      canvas.drawOval(_oval(x, y, s, s * .9), fill(const Color(0xFFFFEFB5)));
      canvas.drawOval(_oval(x, y, s, s * .9), line(const Color(0xFFD9B25A), 1));
      for (var i = 0; i < 3; i++) {
        final a = i * math.pi * 2 / 3 - .5;
        canvas.drawCircle(Offset(x + math.cos(a) * 1.9, y + math.sin(a) * 1.7), .75, fill(const Color(0xFF7A4A1C)));
      }
    }
  }

  @override
  bool shouldRepaint(_PastryPainter old) => icon != old.icon || color != old.color || faded != old.faded;
}
