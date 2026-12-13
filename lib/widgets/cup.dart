import 'package:flutter/material.dart';

import '../models.dart';
import '../store.dart';
import '../theme.dart';

/// Draws a drink from its recipe: each ingredient is a layer sized by volume.
class CupView extends StatelessWidget {
  const CupView(this.item, {super.key, this.addOns = const [], this.faded = false});

  final MenuItem item;
  final List<AddOn> addOns;
  final bool faded;

  @override
  Widget build(BuildContext context) {
    final store = Cafe.of(context);
    final Widget child;
    if (!item.isDrink) {
      final id = item.recipe.firstOrNull?.ingredientId ?? 'cookie';
      child = FittedBox(
        child: Padding(
          padding: const EdgeInsets.all(3),
          child: Icon(item.icon, color: Color.lerp(store.ingredient(id).color, C.ink, .12)),
        ),
      );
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
      child = CustomPaint(
        painter: _CupPainter([for (final l in layers) (l.key.color, l.value)], iced: item.iced, foam: item.foam),
        size: Size.infinite,
      );
    }
    return ExcludeSemantics(
      child: Opacity(
        opacity: faded ? .35 : 1,
        child: AspectRatio(aspectRatio: .9, child: child),
      ),
    );
  }
}

class _CupPainter extends CustomPainter {
  _CupPainter(this.layers, {required this.iced, required this.foam});

  final List<(Color, double)> layers;
  final bool iced;
  final bool foam;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final top = iced ? h * .14 : h * .24;
    final bottom = h * .96;
    final cx = iced ? w * .5 : w * .45;
    final halfTop = iced ? w * .29 : w * .34;
    final halfBottom = iced ? w * .22 : w * .25;
    final r = w * (iced ? .05 : .12);

    final cup = Path()
      ..moveTo(cx - halfTop, top)
      ..lineTo(cx - halfBottom, bottom - r)
      ..quadraticBezierTo(cx - halfBottom, bottom, cx - halfBottom + r, bottom)
      ..lineTo(cx + halfBottom - r, bottom)
      ..quadraticBezierTo(cx + halfBottom, bottom, cx + halfBottom, bottom - r)
      ..lineTo(cx + halfTop, top)
      ..close();

    if (iced) {
      canvas.drawLine(
        Offset(cx + w * .06, bottom - h * .1),
        Offset(cx + w * .17, h * .02),
        Paint()
          ..strokeWidth = w * .045
          ..strokeCap = StrokeCap.round
          ..color = C.pine,
      );
    } else {
      canvas.drawArc(
        Rect.fromCenter(
          center: Offset(cx + halfTop * .93, top + (bottom - top) * .4),
          width: w * .3,
          height: (bottom - top) * .48,
        ),
        -1.5,
        3,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = w * .05
          ..color = const Color(0xFFB9C7BF),
      );
    }

    canvas.drawPath(cup, Paint()..color = const Color(0xFFF7FAF8));
    canvas.save();
    canvas.clipPath(cup);
    final total = layers.fold(0.0, (s, l) => s + l.$2);
    if (total > 0) _paintDrink(canvas, size, cx, top, bottom, total);
    canvas.restore();

    canvas.drawPath(
      cup,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * .022
        ..strokeJoin = StrokeJoin.round
        ..color = const Color(0xFF8FA198),
    );
  }

  void _paintDrink(Canvas canvas, Size size, double cx, double top, double bottom, double total) {
    final w = size.width, h = size.height;
    final fill = ((iced ? total + 70 : total) / 340).clamp(.25, .9);
    final surface = bottom - (bottom - top) * fill;
    final colors = <Color>[], stops = <double>[];
    var at = 0.0;
    for (final (color, volume) in layers) {
      final share = volume / total;
      final soft = share * .16;
      colors.addAll([color, color]);
      stops.addAll([at + soft, at + share - soft]);
      at += share;
    }
    final rect = Rect.fromLTRB(0, surface, w, bottom);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: colors,
          stops: stops,
        ).createShader(rect),
    );

    if (iced) {
      final s = w * .155;
      for (final (dx, dy, turn) in [(-.14, .02, -.25), (.07, .05, .3), (-.04, .2, .12)]) {
        canvas.save();
        canvas.translate(cx + w * dx, surface + h * dy + s * .3);
        canvas.rotate(turn);
        final cube = RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset.zero, width: s, height: s),
          Radius.circular(s * .2),
        );
        canvas.drawRRect(cube, Paint()..color = const Color(0x66FFFFFF));
        canvas.drawRRect(
          cube,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = w * .01
            ..color = const Color(0xAAFFFFFF),
        );
        canvas.restore();
      }
    }
    if (foam) {
      final depth = h * .075;
      final edge = surface + depth * .6;
      canvas.drawRect(Rect.fromLTRB(0, surface - depth * .4, w, edge), Paint()..color = const Color(0xFFFFF8EC));
      canvas.drawLine(
        Offset(0, edge),
        Offset(w, edge),
        Paint()
          ..strokeWidth = h * .012
          ..color = const Color(0x55B98B5B),
      );
    }
  }

  // Recipes are edited in place, so always repaint with the current amounts.
  @override
  bool shouldRepaint(_CupPainter old) => true;
}
