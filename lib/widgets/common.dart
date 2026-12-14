import 'dart:async';

import 'package:flutter/material.dart';

import '../theme.dart';

class Panel extends StatelessWidget {
  const Panel({super.key, required this.child, this.padding = const EdgeInsets.all(16)});
  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => RaisedCard(
    child: Padding(padding: padding, child: child),
  );
}

/// Square card lifted off the page by a soft shadow under its bottom edge.
/// With [onTap] it settles down while pressed.
class RaisedCard extends StatefulWidget {
  const RaisedCard({super.key, required this.child, this.onTap, this.color = C.surface, this.border});
  final Widget child;
  final VoidCallback? onTap;
  final Color color;

  /// Outline, for cards on a surface of the same color.
  final BorderSide? border;

  @override
  State<RaisedCard> createState() => _RaisedCardState();
}

class _RaisedCardState extends State<RaisedCard> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final border = widget.border;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 90),
      transform: Matrix4.translationValues(0, _pressed ? 3 : 0, 0),
      decoration: BoxDecoration(
        // Negative spread keeps the shadow below the card, not around it.
        boxShadow: _pressed
            ? const [BoxShadow(color: Color(0x4014231C), offset: Offset(0, 2), blurRadius: 3, spreadRadius: -1)]
            : const [
                BoxShadow(color: Color(0x5214231C), offset: Offset(0, 9), blurRadius: 10, spreadRadius: -6),
                BoxShadow(color: Color(0x2414231C), offset: Offset(0, 2), blurRadius: 3, spreadRadius: -1),
              ],
      ),
      child: Material(
        color: widget.color,
        shape: border == null ? null : Border.fromBorderSide(border),
        clipBehavior: Clip.antiAlias,
        child: widget.onTap == null
            ? widget.child
            : InkWell(
                onTap: widget.onTap,
                onHighlightChanged: (on) => setState(() => _pressed = on),
                child: widget.child,
              ),
      ),
    );
  }
}

/// Screen title, optional actions, and a body that fills the rest.
class ScreenFrame extends StatelessWidget {
  const ScreenFrame({super.key, required this.title, this.actions = const [], required this.child});
  final String title;
  final List<Widget> actions;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 4,
          children: [
            SizedBox(
              height: 48,
              child: Align(
                alignment: Alignment.centerLeft,
                widthFactor: 1,
                child: Semantics(header: true, child: Text(title, style: T.title)),
              ),
            ),
            if (actions.isNotEmpty) Wrap(spacing: 8, runSpacing: 8, children: actions),
          ],
        ),
        const SizedBox(height: 12),
        Expanded(child: child),
      ],
    ),
  );
}

/// One row of choices that scrolls sideways when it does not fit.
class ChoiceRow<V> extends StatelessWidget {
  const ChoiceRow({super.key, required this.options, required this.selected, required this.onSelected});
  final List<(V, String)> options;
  final V selected;
  final ValueChanged<V> onSelected;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      children: [
        for (final (value, label) in options)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              label: Text(label),
              selected: value == selected,
              showCheckmark: false,
              onSelected: (_) => onSelected(value),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
              backgroundColor: C.surface,
              selectedColor: C.pine,
              side: BorderSide.none,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
              labelStyle: T.strong.copyWith(
                fontFamily: 'BeVietnamPro',
                color: value == selected ? Colors.white : C.ink,
              ),
            ),
          ),
      ],
    ),
  );
}

class Tag extends StatelessWidget {
  const Tag(this.text, {super.key}) : color = C.pine, background = C.pineSoft;
  const Tag.warn(this.text, {super.key}) : color = C.mangoInk, background = C.mangoSoft;
  const Tag.bad(this.text, {super.key}) : color = C.red, background = C.redSoft;
  final String text;
  final Color color;
  final Color background;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(4)),
    child: Text(
      text,
      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: color),
    ),
  );
}

/// Minus, value, plus.
class AmountStepper extends StatelessWidget {
  const AmountStepper({
    super.key,
    required this.label,
    required this.what,
    required this.onMinus,
    required this.onPlus,
    this.onEdit,
    this.width = 34,
  });
  final String label;
  final String what;
  final VoidCallback? onMinus;
  final VoidCallback? onPlus;

  /// Makes the value tappable, for typing an exact number.
  final VoidCallback? onEdit;
  final double width;

  @override
  Widget build(BuildContext context) {
    Widget button(IconData icon, String tip, VoidCallback? onTap) => IconButton(
      onPressed: onTap,
      icon: Icon(icon, size: 18),
      tooltip: tip,
      style: IconButton.styleFrom(
        backgroundColor: C.sunken,
        foregroundColor: C.ink,
        fixedSize: const Size(40, 40),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
      ),
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        button(Icons.remove, 'Less $what', onMinus),
        SizedBox(
          width: width,
          child: onEdit == null
              ? Text(label, textAlign: TextAlign.center, style: T.money)
              : Tooltip(
                  message: 'Type amount',
                  child: InkWell(
                    onTap: onEdit,
                    borderRadius: BorderRadius.circular(4),
                    child: SizedBox(
                      height: 40,
                      child: Center(
                        child: Text(
                          label,
                          style: T.money.copyWith(
                            decoration: TextDecoration.underline,
                            decorationColor: C.muted,
                            decorationStyle: TextDecorationStyle.dotted,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
        ),
        button(Icons.add, 'More $what', onPlus),
      ],
    );
  }
}

class MoneyRow extends StatelessWidget {
  const MoneyRow(this.label, this.value, {super.key, this.style = T.body});
  final String label;
  final String value;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      children: [
        Expanded(child: Text(label, style: style)),
        const SizedBox(width: 8),
        // As wide as the value, but never so wide that it runs off the edge.
        ConstrainedBox(
          constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .4),
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: style.copyWith(fontFeatures: tabular),
          ),
        ),
      ],
    ),
  );
}

/// Says briefly what just happened. [bad] when it did not work.
void toast(BuildContext context, String text, {bool bad = false}) =>
    toastOn(Overlay.of(context, rootOverlay: true), text, bad: bad);

OverlayEntry? _shownToast;

/// For when the screen that started the work may be gone by now.
void toastOn(OverlayState overlay, String text, {bool bad = false}) {
  if (!overlay.mounted) return;
  _shownToast?.remove();
  // With a dialog or sheet open, its total and buttons are at the bottom.
  final above = overlay.context.findAncestorStateOfType<NavigatorState>()?.canPop() ?? false;
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => _Toast(
      text,
      bad: bad,
      above: above,
      onDone: () {
        entry.remove();
        if (_shownToast == entry) _shownToast = null;
      },
    ),
  );
  _shownToast = entry;
  overlay.insert(entry);
}

/// At the bottom of a tablet held sideways, over the menu and above the
/// keyboard. At the top of an upright screen, and over a dialog or sheet,
/// where the order's total and buttons are at the bottom. Taps go through it
/// to the buttons below, so it never holds up the next order.
class _Toast extends StatefulWidget {
  const _Toast(this.text, {required this.bad, required this.above, required this.onDone});
  final String text;
  final bool bad;

  /// A dialog or sheet was open when it was shown.
  final bool above;
  final VoidCallback onDone;

  @override
  State<_Toast> createState() => _ToastState();
}

class _ToastState extends State<_Toast> {
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(Duration(seconds: widget.bad ? 5 : 3), widget.onDone);
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final top = widget.above || size.height > size.width;
    return IgnorePointer(
      child: SafeArea(
        child: Align(
          alignment: top ? Alignment.topCenter : Alignment.bottomCenter,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              12,
              12,
              12,
              top ? 12 : MediaQuery.viewInsetsOf(context).bottom + (size.width >= 700 ? 16 : 76),
            ),
            child: TweenAnimationBuilder(
              tween: Tween(begin: 0.0, end: 1.0),
              duration: const Duration(milliseconds: 150),
              builder: (_, v, child) => Opacity(
                opacity: v,
                child: Transform.translate(offset: Offset(0, (top ? -12 : 12) * (1 - v)), child: child),
              ),
              child: Semantics(
                liveRegion: true,
                child: Material(
                  color: C.ink,
                  elevation: 6,
                  borderRadius: BorderRadius.circular(4),
                  child: Container(
                    constraints: const BoxConstraints(maxWidth: 400),
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          widget.bad ? Icons.error_outline : Icons.check_circle_outline,
                          size: 20,
                          color: widget.bad ? C.mango : const Color(0xFF8FD3B0),
                        ),
                        const SizedBox(width: 12),
                        Flexible(
                          child: Text(widget.text, style: T.body.copyWith(color: Colors.white)),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Asks before something that cannot be undone. True only when [action] is tapped.
Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String text,
  required String action,
  String cancel = 'Cancel',
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: SizedBox(width: 340, child: Text(text, style: T.body)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(cancel)),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(action)),
        ],
      ),
    ) ??
    false;

/// Lets a screen send the user to another tab.
class OpenTab extends InheritedWidget {
  const OpenTab({super.key, required this.open, required super.child});
  final void Function(int tab) open;

  static void sell(BuildContext context) => context.getInheritedWidgetOfExactType<OpenTab>()!.open(0);
  static void stock(BuildContext context) => context.getInheritedWidgetOfExactType<OpenTab>()!.open(2);

  @override
  bool updateShouldNotify(OpenTab oldWidget) => false;
}

/// Something is wrong and needs doing, said above the content it affects.
/// All of it can be tapped when there is an [action].
class Warning extends StatelessWidget {
  const Warning(this.title, this.text, {super.key, this.action, this.onAction})
    : color = C.red,
      background = C.redSoft,
      icon = Icons.error_outline;

  /// The same strip, once the problem is solved.
  const Warning.solved(this.title, this.text, {super.key, this.action, this.onAction})
    : color = C.pine,
      background = C.pineSoft,
      icon = Icons.check_circle_outline;

  final Color color;
  final Color background;
  final IconData icon;
  final String title;
  final String text;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Material(
      color: background,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: color.withValues(alpha: .35)),
        borderRadius: BorderRadius.circular(4),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onAction,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: LayoutBuilder(
            builder: (context, box) => Row(
              children: [
                Icon(icon, color: color),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: T.strong.copyWith(color: color)),
                      Text(text, style: T.small.copyWith(color: C.ink)),
                    ],
                  ),
                ),
                if (action != null) ...[
                  const SizedBox(width: 12),
                  if (box.maxWidth >= 420) Text(action!, style: T.strong.copyWith(color: color)),
                  Icon(Icons.chevron_right, color: color),
                ],
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
