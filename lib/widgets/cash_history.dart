import 'package:flutter/material.dart';

import '../api/cafe_api.dart';
import '../models.dart';
import '../store.dart';
import '../theme.dart';
import 'common.dart';
import 'vault_cash.dart';

Future<void> showCashHistory(BuildContext context) =>
    showDialog<void>(context: context, builder: (_) => const _CashHistory());

/// The vault day by day, newest first. Tapping a day lists its cash movements.
class _CashHistory extends StatefulWidget {
  const _CashHistory();

  @override
  State<_CashHistory> createState() => _CashHistoryState();
}

class _CashHistoryState extends State<_CashHistory> {
  static const _more = 31;
  static const _side = 20.0;

  /// Days whose cash movements are shown.
  final _open = <DateTime>{};
  int _days = _more;
  List<CashDay>? _shown;
  String? _problem;
  bool _loading = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_shown == null && _problem == null && !_loading) _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _problem = null;
    });
    List<CashDay>? found;
    String? problem;
    try {
      found = await Cafe.of(context).cashHistory(_days);
    } on ApiException catch (e) {
      problem = e.message;
    } catch (_) {
      problem = 'The cash history could not be opened.';
    }
    if (!mounted) return;
    setState(() {
      _loading = false;
      _shown = found ?? _shown;
      _problem = problem;
    });
  }

  Widget _result(CashDay d, bool today) => d.counted == null
      ? Tag.warn(today ? 'Not counted yet' : 'Not counted')
      : d.difference == 0
      ? const Tag('Balanced')
      : d.difference < 0
      ? Tag.bad('Short by ${peso(-d.difference)}')
      : Tag.warn('Over by ${peso(d.difference)}');

  static List<(String, String)> _figures(CashDay d) => [
    ('Opening', peso(d.opening)),
    ('Cash sales', peso(d.sales)),
    ('In and out', peso(d.other)),
    ('Counted', d.counted == null ? '-' : peso(d.counted!)),
  ];

  /// One line of the table, for a day or for the headings.
  static Widget _columns(Widget day, List<Widget> figures, Widget result, Widget arrow) => Row(
    children: [
      SizedBox(width: 100, child: day),
      for (final f in figures) Expanded(child: Align(alignment: Alignment.centerRight, child: f)),
      const SizedBox(width: 24),
      SizedBox(
        width: 148,
        child: Align(
          alignment: Alignment.centerLeft,
          child: FittedBox(fit: BoxFit.scaleDown, child: result),
        ),
      ),
      SizedBox(width: 24, child: arrow),
    ],
  );

  Widget _day(CashDay d, bool today, bool wide) {
    final open = _open.contains(d.day);
    final date = Text(today ? 'Today' : '${weekdayName(d.day)}, ${shortDate(d.day)}', style: T.strong);
    final arrow = Icon(open ? Icons.expand_less : Icons.expand_more, color: C.muted);
    final figures = _figures(d);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: () => setState(() => open ? _open.remove(d.day) : _open.add(d.day)),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: _side, vertical: wide ? 16 : 14),
            child: wide
                ? _columns(
                    date,
                    [
                      for (final (_, value) in figures)
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(value, style: T.body.copyWith(fontFeatures: tabular)),
                        ),
                    ],
                    _result(d, today),
                    arrow,
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(child: date),
                          _result(d, today),
                          const SizedBox(width: 8),
                          arrow,
                        ],
                      ),
                      const SizedBox(height: 8),
                      for (final (label, value) in figures) MoneyRow(label, value, style: T.small),
                    ],
                  ),
          ),
        ),
        if (open)
          Container(
            color: C.sunken,
            padding: const EdgeInsets.symmetric(horizontal: _side, vertical: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final m in d.moves.reversed) CashMoveLine(m),
                const Divider(height: 20),
                MoneyRow(today ? 'Cash now' : 'Cash at the end', peso(d.closing), style: T.strong),
              ],
            ),
          ),
        const Divider(),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final days = _shown;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 860, maxHeight: 700),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.only(left: _side, right: 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Cash history', style: T.title.copyWith(fontSize: 19)),
                          Text('Last $_days days. Tap a day to see its cash movements.', style: T.small),
                        ],
                      ),
                    ),
                    const CloseButton(),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              const Divider(),
              Expanded(
                child: _problem != null
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(_problem!, textAlign: TextAlign.center, style: T.body),
                            const SizedBox(height: 12),
                            OutlinedButton(onPressed: _load, child: const Text('Try again')),
                          ],
                        ),
                      )
                    : days == null
                    ? const Center(child: CircularProgressIndicator())
                    : LayoutBuilder(
                        builder: (context, box) {
                          final wide = box.maxWidth >= 680;
                          Widget heading(String t) => Text(t, style: T.small);
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (wide) ...[
                                Container(
                                  color: C.sunken,
                                  padding: const EdgeInsets.symmetric(horizontal: _side, vertical: 10),
                                  child: _columns(
                                    heading('Day'),
                                    [for (final (label, _) in _figures(days.first)) heading(label)],
                                    heading('Result'),
                                    const SizedBox(),
                                  ),
                                ),
                                const Divider(),
                              ],
                              Expanded(
                                child: ListView(
                                  children: [
                                    for (final d in days) _day(d, d.day == today, wide),
                                    Padding(
                                      padding: const EdgeInsets.symmetric(vertical: 8),
                                      child: Center(
                                        child: TextButton(
                                          onPressed: _loading
                                              ? null
                                              : () {
                                                  _days += _more;
                                                  _load();
                                                },
                                          child: const Text('Show older'),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
