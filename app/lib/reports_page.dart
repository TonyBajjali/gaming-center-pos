import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'brand.dart';
import 'format.dart';
import 'services/api_client.dart';
import 'widgets.dart';

const _surface = Color(0xFF191919);
const _bar = Color(0xFF3987E5);
const _barHover = Color(0xFF6DA7EC);
const _grid = Color(0xFF383838);
const _muted = TextStyle(color: Colors.white60, fontSize: 12);

/// Sales statistics and the cash drawer. Administrators only.
class ReportsPage extends StatefulWidget {
  const ReportsPage({super.key});

  @override
  State<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends State<ReportsPage> {
  int _days = 30;
  bool _asTable = false;
  Map<String, dynamic>? _summary;
  Map<String, dynamic>? _drawer;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// The shown days, oldest first, today included.
  static List<String> _dayList(int days) {
    final now = DateTime.now();
    return [
      for (var i = days - 1; i >= 0; i--)
        fmtDate(DateTime(now.year, now.month, now.day - i)),
    ];
  }

  Future<void> _load() async {
    final days = _days;
    final list = _dayList(days);
    try {
      final results = await Future.wait([
        ApiClient.getJson(
          '/reports/summary?from=${list.first}&to=${list.last}',
        ),
        ApiClient.getJson('/cash/drawer'),
      ]);
      // A slower answer for another period must not replace the newer one.
      if (!mounted || days != _days) return;
      setState(() {
        _summary = results[0] as Map<String, dynamic>;
        _drawer = results[1] as Map<String, dynamic>;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(
        () => _error = apiErrorMessage(e, 'The reports could not be loaded.'),
      );
    }
  }

  Future<void> _cashDialog(_CashAction action) async {
    final message = await showDialog<String>(
      context: context,
      builder: (_) => _CashDialog(
        action: action,
        balance: (_drawer!['balance'] as num).toDouble(),
      ),
    );
    if (message == null || !mounted) return;
    showSnack(context, message);
    await _load();
  }

  static double _num(Object? value) => (value as num).toDouble();

  static List<Map<String, dynamic>> _rows(Object? value) =>
      (value as List).cast<Map<String, dynamic>>();

  @override
  Widget build(BuildContext context) {
    final summary = _summary;
    final drawer = _drawer;
    return Container(
      color: Colors.black.withValues(alpha: .85),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 14,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text(
                'Reports & cash',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 26,
                  fontWeight: FontWeight.bold,
                ),
              ),
              SegmentedButton<int>(
                segments: const [
                  ButtonSegment(value: 7, label: Text('7 days')),
                  ButtonSegment(value: 30, label: Text('30 days')),
                  ButtonSegment(value: 90, label: Text('90 days')),
                ],
                selected: {_days},
                onSelectionChanged: (s) {
                  setState(() => _days = s.first);
                  _load();
                },
              ),
              IconButton(
                tooltip: 'Refresh',
                onPressed: _load,
                icon: const Icon(Icons.refresh, color: Colors.white70),
              ),
            ],
          ),
          ErrorLine(_error),
          const SizedBox(height: 14),
          if (summary != null && drawer != null)
            Expanded(
              child: SingleChildScrollView(
                child: LayoutBuilder(
                  builder: (context, c) {
                    final half = c.maxWidth >= 900
                        ? (c.maxWidth - 14) / 2
                        : c.maxWidth;
                    Widget sized(double width, Widget child) =>
                        SizedBox(width: width, child: child);
                    return Wrap(
                      spacing: 14,
                      runSpacing: 14,
                      children: [
                        _tiles(summary),
                        sized(c.maxWidth, _salesPerDay(summary)),
                        sized(half, _stations(summary)),
                        sized(half, _products(summary)),
                        sized(half, _cash(drawer)),
                        sized(half, _movements(drawer)),
                      ],
                    );
                  },
                ),
              ),
            )
          else if (_error == null)
            const Expanded(child: Center(child: CircularProgressIndicator())),
        ],
      ),
    );
  }

  Widget _tiles(Map<String, dynamic> s) {
    Widget tile(String label, String value, [String? note]) => Panel(
      color: _surface,
      padding: const EdgeInsets.fromLTRB(16, 12, 28, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: _muted),
          const SizedBox(height: 4),
          Text(
            value,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 26,
              fontWeight: FontWeight.w600,
            ),
          ),
          Text(note ?? '', style: _muted),
        ],
      ),
    );

    return Wrap(
      spacing: 14,
      runSpacing: 14,
      children: [
        tile(
          'Net sales',
          fmtMoney(_num(s['net_sales'])),
          '${fmtMoney(_num(s['gross_sales']))} before discounts',
        ),
        tile('Paid orders', '${s['orders']}'),
        tile('Average order', fmtMoney(_num(s['average_order']))),
        tile('Discounts', fmtMoney(_num(s['discounts']))),
        for (final row in _rows(s['by_payment_method']))
          tile(
            'Paid by ${row['method']}',
            fmtMoney(_num(row['net'])),
            '${row['orders']} orders',
          ),
      ],
    );
  }

  Widget _section(
    String title,
    String subtitle,
    Widget child, {
    Widget? action,
  }) => Panel(
    color: _surface,
    padding: const EdgeInsets.all(16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(subtitle, style: _muted),
                ],
              ),
            ),
            ?action,
          ],
        ),
        const SizedBox(height: 14),
        child,
      ],
    ),
  );

  Widget _salesPerDay(Map<String, dynamic> s) {
    final byDay = {for (final row in _rows(s['by_day'])) row['day']: row};
    // Days without sales are shown as empty, not left out.
    final days = [
      for (final day in _dayList(_days))
        DaySales(
          day,
          _num(byDay[day]?['net'] ?? 0),
          (byDay[day]?['orders'] ?? 0) as int,
        ),
    ];
    return _section(
      'Net sales per day',
      'Paid orders by day of payment, after discounts',
      _asTable
          ? _table(
              const ['Day', 'Orders', 'Net sales'],
              [
                for (final d in days.reversed)
                  [d.day, '${d.orders}', fmtMoney(d.net)],
              ],
              maxHeight: 240,
            )
          : SizedBox(height: 240, child: DailySalesChart(days: days)),
      action: TextButton.icon(
        onPressed: () => setState(() => _asTable = !_asTable),
        icon: Icon(_asTable ? Icons.bar_chart : Icons.table_rows),
        label: Text(_asTable ? 'Chart' : 'Table'),
      ),
    );
  }

  Widget _stations(Map<String, dynamic> s) {
    final rows = _rows(s['by_station_type']);
    final highest = rows.fold(0.0, (m, r) => math.max(m, _num(r['gross'])));
    return _section(
      'Play time by station type',
      'Session charges before discounts',
      Column(
        children: [
          if (rows.isEmpty) const Text('No sessions yet.', style: _muted),
          for (final r in rows)
            Tooltip(
              message:
                  '${r['station_type']}: ${r['sessions']} sessions, '
                  '${fmtMinutes(r['minutes'] as int)}, ${fmtMoney(_num(r['gross']))}',
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: Row(
                  children: [
                    SizedBox(
                      width: 90,
                      child: Text(
                        '${r['station_type']}',
                        style: const TextStyle(color: Colors.white70),
                      ),
                    ),
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, c) {
                          // Room for the amount beside the longest bar.
                          final width =
                              math.max(0.0, c.maxWidth - 90) *
                              (highest == 0 ? 0 : _num(r['gross']) / highest);
                          return Row(
                            children: [
                              Container(
                                width: math.max(2, width),
                                height: 18,
                                decoration: const BoxDecoration(
                                  color: _bar,
                                  borderRadius: BorderRadius.horizontal(
                                    right: Radius.circular(4),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                fmtMoney(_num(r['gross'])),
                                style: const TextStyle(color: Colors.white),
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
        ],
      ),
    );
  }

  Widget _products(Map<String, dynamic> s) => _section(
    'Best-selling products',
    'Before discounts',
    _table(
      const ['Product', 'Units', 'Sales'],
      [
        for (final r in _rows(s['top_products']).take(6))
          ['${r['name']}', '${r['quantity']}', fmtMoney(_num(r['gross']))],
      ],
    ),
  );

  Widget _cash(Map<String, dynamic> d) {
    Widget line(String label, double value, {bool strong = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(color: strong ? Colors.white : Colors.white70),
            ),
          ),
          Text(
            fmtMoney(value),
            style: TextStyle(
              color: Colors.white,
              fontWeight: strong ? FontWeight.w900 : FontWeight.normal,
            ),
          ),
        ],
      ),
    );

    return _section(
      'Cash drawer',
      'Shift ${d['shift_id']}, open since '
          '${fmtDateTime(DateTime.parse(d['opened_at'].toString()).toLocal())}',
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          line('Opening balance', _num(d['opening_balance'])),
          line('+ Cash sales', _num(d['cashSales'])),
          line('+ Put in', _num(d['totalIn'])),
          line('− Taken out', _num(d['totalOut'])),
          const Divider(color: _grid),
          line('Expected in the drawer', _num(d['balance']), strong: true),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final action in _CashAction.values)
                ElevatedButton.icon(
                  onPressed: () => _cashDialog(action),
                  icon: Icon(action.icon),
                  label: Text(action.label),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _movements(Map<String, dynamic> d) {
    final events = _rows(d['events']).reversed;
    return _section(
      'Drawer movements',
      'This shift, without sales',
      events.isEmpty
          ? const Text('No movements in this shift.', style: _muted)
          : _table(
              const ['Time', 'Note', 'Amount'],
              [
                for (final e in events)
                  [
                    fmtDateTime(
                      DateTime.parse(e['created_at'].toString()).toLocal(),
                    ),
                    '${e['note'] ?? ''}',
                    '${e['type'] == 'in' ? '+' : '−'}${fmtMoney(_num(e['amount']))}',
                  ],
              ],
              maxHeight: 220,
            ),
    );
  }

  /// First column left, amounts right.
  Widget _table(
    List<String> head,
    List<List<String>> rows, {
    double maxHeight = double.infinity,
  }) {
    TableRow row(List<String> cells, TextStyle style) => TableRow(
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: _grid)),
      ),
      children: [
        for (final (i, cell) in cells.indexed)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text(
              cell,
              style: style,
              textAlign: i == cells.length - 1
                  ? TextAlign.right
                  : TextAlign.left,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
    );
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: SingleChildScrollView(
        child: Table(
          children: [
            row(head, _muted),
            for (final cells in rows)
              row(cells, const TextStyle(color: Colors.white)),
          ],
        ),
      ),
    );
  }
}

class DaySales {
  /// YYYY-MM-DD
  final String day;
  final double net;
  final int orders;

  const DaySales(this.day, this.net, this.orders);
}

/// One column per day. Hovering anywhere above a day shows its numbers.
class DailySalesChart extends StatefulWidget {
  final List<DaySales> days;

  const DailySalesChart({super.key, required this.days});

  @override
  State<DailySalesChart> createState() => _DailySalesChartState();

  /// The smallest of 1, 2, 5, 10, 20, 50, ... that covers [highest] in at
  /// most four steps.
  static double axisStep(double highest) {
    var step = 1.0;
    for (var i = 0; step * 4 < highest; i++) {
      step *= i % 3 == 1 ? 2.5 : 2;
    }
    return step;
  }
}

class _DailySalesChartState extends State<DailySalesChart> {
  static const double _axisWidth = 56;
  static const double _labelHeight = 24;

  int? _hovered;

  @override
  Widget build(BuildContext context) {
    final days = widget.days;
    final highest = days.fold(0.0, (m, d) => math.max(m, d.net));
    final step = DailySalesChart.axisStep(highest);
    final steps = math.max(1, (highest / step).ceil());
    final top = step * steps;
    return LayoutBuilder(
      builder: (context, c) {
        final height = c.maxHeight - _labelHeight;
        final band = (c.maxWidth - _axisWidth) / days.length;
        // Enough distance for "12-31".
        final labelEvery = (48 / band).ceil();
        return Stack(
          children: [
            for (var i = 0; i <= steps; i++)
              Positioned(
                left: 0,
                right: 0,
                top: (height - 8) * (1 - i / steps),
                height: 16,
                child: Row(
                  children: [
                    SizedBox(
                      width: _axisWidth,
                      child: Text(fmtMoney(step * i), style: _muted),
                    ),
                    const Expanded(
                      child: ColoredBox(
                        color: _grid,
                        child: SizedBox(height: 1),
                      ),
                    ),
                  ],
                ),
              ),
            for (final (i, d) in days.indexed)
              Positioned(
                left: _axisWidth + band * i,
                width: band,
                top: 8,
                height: height - 8,
                child: Tooltip(
                  message: '${d.day}\n${fmtMoney(d.net)} • ${d.orders} orders',
                  child: MouseRegion(
                    onEnter: (_) => setState(() => _hovered = i),
                    onExit: (_) => setState(() => _hovered = null),
                    child: Container(
                      color: Colors.transparent,
                      alignment: Alignment.bottomCenter,
                      child: Container(
                        width: math.min(24, math.max(1, band - 2)),
                        height: (height - 8) * d.net / top,
                        decoration: BoxDecoration(
                          color: _hovered == i ? _barHover : _bar,
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(4),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            for (var i = days.length - 1; i >= 0; i -= labelEvery)
              Positioned(
                left: _axisWidth + band * (i + .5) - 24,
                width: 48,
                bottom: 0,
                child: Text(
                  days[i].day.substring(5),
                  textAlign: TextAlign.center,
                  style: _muted,
                ),
              ),
          ],
        );
      },
    );
  }
}

enum _CashAction {
  putIn('Put cash in', Icons.add, '/cash/drawer-in', 'amount'),
  takeOut('Take cash out', Icons.remove, '/cash/drawer-out', 'amount'),
  close('Close shift', Icons.lock_clock, '/cash/close-shift', 'counted_amount');

  const _CashAction(this.label, this.icon, this.path, this.field);
  final String label;
  final IconData icon;
  final String path;
  final String field;
}

/// Books a drawer movement or closes the shift.
class _CashDialog extends StatefulWidget {
  final _CashAction action;
  final double balance;

  const _CashDialog({required this.action, required this.balance});

  @override
  State<_CashDialog> createState() => _CashDialogState();
}

class _CashDialogState extends State<_CashDialog> {
  final _amount = TextEditingController();
  final _note = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final action = widget.action;
    final amount = parseMoney(_amount.text);
    if (amount == null) return setState(() => _error = 'Enter an amount.');
    setState(() => _busy = true);
    try {
      final result = await ApiClient.postJson(action.path, {
        action.field: amount,
        'note': _note.text.trim(),
      });
      if (!mounted) return;
      final message = action == _CashAction.close
          ? 'Shift closed. Difference: ${fmtSigned((result['difference'] as num).toDouble())}.'
          : '${action.label}: ${fmtMoney(amount)}.';
      Navigator.pop(context, message);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = apiErrorMessage(e, 'The cash movement could not be saved.');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final closing = widget.action == _CashAction.close;
    return AlertDialog(
      title: Text(widget.action.label),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              closing
                  ? 'Expected in the drawer: ${fmtMoney(widget.balance)}. '
                        'Count the cash; the next shift starts with that amount.'
                  : 'In the drawer now: ${fmtMoney(widget.balance)}.',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _amount,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: closing ? 'Counted cash' : 'Amount',
                prefixText: '${Brand.currency} ',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _note,
              decoration: const InputDecoration(labelText: 'Note (optional)'),
              onSubmitted: (_) => _save(),
            ),
            ErrorLine(_error),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: _busy ? null : _save,
          child: Text(closing ? 'Close shift' : 'Save'),
        ),
      ],
    );
  }
}
