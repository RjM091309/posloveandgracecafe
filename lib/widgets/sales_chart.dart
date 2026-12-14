import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models.dart';
import '../theme.dart';

/// Checked for color-blind separation on white.
abstract final class ChartColors {
  static const sales = Color(0xFF1F8A63);
  static const expenses = Color(0xFFE0912A);
}

class LegendKey extends StatelessWidget {
  const LegendKey(this.label, this.color, {super.key});
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 12,
        height: 12,
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3)),
      ),
      const SizedBox(width: 6),
      Text(label, style: T.small.copyWith(color: C.ink)),
    ],
  );
}

/// Sales and expenses side by side on one peso axis. Hover, tap or focus a
/// group to read its exact amounts.
class SalesExpenseChart extends StatefulWidget {
  const SalesExpenseChart(this.buckets, {super.key});
  final List<Bucket> buckets;

  @override
  State<SalesExpenseChart> createState() => _SalesExpenseChartState();
}

class _SalesExpenseChartState extends State<SalesExpenseChart> {
  static const _plot = 220.0, _axis = 46.0, _labels = 28.0, _tip = 178.0;
  int? _active;

  @override
  void didUpdateWidget(SalesExpenseChart old) {
    super.didUpdateWidget(old);
    if (old.buckets.length != widget.buckets.length) _active = null;
  }

  /// A round step that splits [max] pesos into at most five parts.
  static int _step(double max) {
    final rough = math.max(max / 5, 1);
    final power = math.pow(10, (math.log(rough) / math.ln10).floor());
    for (final m in [1, 2, 2.5, 5, 10]) {
      if (m * power >= rough) return math.max(1, (m * power).round());
    }
    return (10 * power).round();
  }

  /// Beside the bars so they stay visible: right if it fits, otherwise left.
  static double _tipLeft(double center, double bar, double width) {
    final right = center + bar + 10;
    final left = right + _tip <= width ? right : center - bar - 10 - _tip;
    return left.clamp(0.0, math.max(0.0, width - _tip));
  }

  static String _tick(int pesos) => pesos == 0
      ? '0'
      : pesos >= 1000
      ? '${qty(pesos / 1000)}K'
      : '$pesos';

  @override
  Widget build(BuildContext context) {
    final buckets = widget.buckets;
    final most = buckets.fold(0, (m, b) => math.max(m, math.max(b.sales, b.expenses))) / 100;
    final step = _step(most.toDouble());
    final ticks = math.max(1, (most / step).ceil());
    final top = ticks * step * 100;

    // The room for the labels is fixed, so very large text stays a little smaller.
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: LayoutBuilder(
        builder: (context, box) {
          final slot = (box.maxWidth - _axis) / buckets.length;
          final bar = (slot * .3).clamp(4.0, 24.0);
          final active = _active;
          return SizedBox(
            height: _plot + _labels + 10,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                for (var i = 0; i <= ticks; i++)
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 2 + _plot * (1 - i / ticks),
                    child: Row(
                      children: [
                        SizedBox(
                          width: _axis - 8,
                          child: Text(
                            _tick(i * step),
                            textAlign: TextAlign.right,
                            style: T.small.copyWith(height: 1.2, fontSize: 12, fontFeatures: tabular),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(child: Container(height: 1, color: i == 0 ? const Color(0xFFB5B1A6) : C.line)),
                      ],
                    ),
                  ),
                for (final (i, b) in buckets.indexed)
                  Positioned(left: _axis + slot * i, width: slot, top: 9, bottom: 0, child: _group(i, b, bar, top)),
                if (active != null && active < buckets.length)
                  Positioned(
                    left: _tipLeft(_axis + slot * (active + .5), bar, box.maxWidth),
                    top: 8,
                    width: _tip,
                    child: IgnorePointer(child: _Tooltip(buckets[active])),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _group(int i, Bucket b, double bar, int top) {
    Widget column(int value, Color color) => Container(
      width: bar,
      height: _plot * value / top,
      decoration: BoxDecoration(
        color: color,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
      ),
    );
    void show(bool on) => setState(() => _active = on ? i : (_active == i ? null : _active));
    return Semantics(
      label: '${b.fullLabel}: sales ${peso(b.sales)}, expenses ${peso(b.expenses)}, profit ${peso(b.profit)}',
      excludeSemantics: true,
      child: FocusableActionDetector(
        onShowFocusHighlight: show,
        child: MouseRegion(
          onEnter: (_) => show(true),
          onExit: (_) => show(false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => show(true),
            child: Column(
              children: [
                Container(
                  height: _plot,
                  color: _active == i ? const Color(0x0F17513D) : null,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      column(b.sales, ChartColors.sales),
                      const SizedBox(width: 2),
                      column(b.expenses, ChartColors.expenses),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  b.label,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.visible,
                  style: T.small.copyWith(fontSize: 12, color: _active == i ? C.ink : C.muted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Tooltip extends StatelessWidget {
  const _Tooltip(this.b);
  final Bucket b;

  @override
  Widget build(BuildContext context) {
    Widget row(String label, int value, [Color? color]) => Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        children: [
          SizedBox(
            width: 16,
            child: color == null
                ? null
                : Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                      width: 9,
                      height: 9,
                      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2)),
                    ),
                  ),
          ),
          Expanded(child: Text(label, style: T.small)),
          Text(peso(value), style: T.money.copyWith(fontSize: 12.5)),
        ],
      ),
    );
    return Material(
      color: C.surface,
      elevation: 6,
      shadowColor: const Color(0x6614231C),
      borderRadius: BorderRadius.circular(4),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(b.fullLabel, style: T.strong.copyWith(fontSize: 13)),
            row('Sales', b.sales, ChartColors.sales),
            row('Expenses', b.expenses, ChartColors.expenses),
            row('Profit', b.profit),
          ],
        ),
      ),
    );
  }
}

/// Ranked horizontal bars with the amount at the end of each row.
class RankedBars extends StatelessWidget {
  const RankedBars(this.rows, {super.key, required this.color});
  final List<(String, int)> rows;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final most = rows.fold(1, (m, r) => math.max(m, r.$2));
    return Column(
      children: [
        for (final (label, value) in rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                MoneyLine(label, peso(value)),
                const SizedBox(height: 5),
                FractionallySizedBox(
                  widthFactor: math.max(.004, value / most),
                  child: Container(
                    height: 10,
                    decoration: BoxDecoration(
                      color: color,
                      borderRadius: const BorderRadius.horizontal(right: Radius.circular(4)),
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class MoneyLine extends StatelessWidget {
  const MoneyLine(this.label, this.value, {super.key});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(child: Text(label, style: T.body)),
      Text(value, style: T.money),
    ],
  );
}
