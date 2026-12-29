import 'package:flutter/material.dart';

import 'app_state.dart';
import 'format.dart';
import 'order_dialog.dart';
import 'widgets.dart';

enum _Filter {
  all('All'),
  unpaid('Unpaid'),
  paid('Paid'),
  removed('Removed');

  const _Filter(this.label);
  final String label;

  bool matches(Order o) => switch (this) {
    all => true,
    unpaid => o.isOpen,
    paid => o.isPaid,
    removed => o.isRemoved,
  };
}

/// All orders, newest first. Workers see open orders and those of the last
/// 24 hours; administrators see everything.
class HistoryPage extends StatefulWidget {
  final AppState appState;

  const HistoryPage({super.key, required this.appState});

  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  final _search = TextEditingController();
  _Filter _filter = _Filter.all;
  DateTime? _from;
  DateTime? _to;

  @override
  void initState() {
    super.initState();
    widget.appState.ensureOrdersLoaded();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  static String _digits(String s) => s.replaceAll(RegExp(r'\D'), '');

  bool _matchesSearch(Order o) {
    final q = _search.text.trim().toLowerCase();
    if (q.isEmpty) return true;
    final digits = _digits(q);
    return o.customerName.toLowerCase().contains(q) ||
        o.customerPhone.contains(q) ||
        o.id == q ||
        digits.isNotEmpty && _digits(o.customerPhone).contains(digits);
  }

  List<Order> _visibleOrders() {
    final admin = widget.appState.isCurrentUserAdmin;
    final yesterday = DateTime.now().subtract(const Duration(hours: 24));
    return widget.appState.orders
        .where(
          (o) =>
              _filter.matches(o) &&
              (admin || o.isOpen || o.createdAt.isAfter(yesterday)) &&
              (_from == null || !o.createdAt.isBefore(_from!)) &&
              // The end is a whole minute.
              (_to == null ||
                  o.createdAt.isBefore(_to!.add(const Duration(minutes: 1)))) &&
              _matchesSearch(o),
        )
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  Future<void> _pick({required bool from}) async {
    final now = DateTime.now();
    final base = (from ? _from : _to) ?? now;
    final date = await showDatePicker(
      context: context,
      initialDate: base,
      firstDate: DateTime(2020),
      lastDate: now,
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(base),
    );
    if (time == null || !mounted) return;
    final value = DateTime(
      date.year,
      date.month,
      date.day,
      time.hour,
      time.minute,
    );
    setState(() {
      if (from) {
        _from = value;
      } else {
        _to = value;
      }
      if (_from != null && _to != null && _from!.isAfter(_to!)) {
        final from = _to;
        _to = _from;
        _from = from;
      }
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.appState,
    builder: (context, _) {
      final orders = _visibleOrders();
      return Container(
        color: Colors.black.withValues(alpha: .85),
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Text(
                  'History',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 26,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(width: 14),
                SizedBox(
                  width: 360,
                  child: SearchField(
                    controller: _search,
                    hint: 'Search name / phone / order id...',
                    onChanged: () => setState(() {}),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final filter in _Filter.values)
                  ChoiceChip(
                    label: Text(filter.label),
                    selected: _filter == filter,
                    onSelected: (_) => setState(() => _filter = filter),
                  ),
                const SizedBox(width: 8),
                ActionChip(
                  avatar: const Icon(Icons.date_range),
                  label: Text(
                    _from == null
                        ? 'From (any)'
                        : 'From: ${fmtDateTime(_from!)}',
                  ),
                  onPressed: () => _pick(from: true),
                ),
                ActionChip(
                  avatar: const Icon(Icons.event),
                  label: Text(
                    _to == null ? 'To (any)' : 'To: ${fmtDateTime(_to!)}',
                  ),
                  onPressed: () => _pick(from: false),
                ),
                if (_from != null || _to != null)
                  ActionChip(
                    label: const Text(
                      'Clear dates',
                      style: TextStyle(color: Colors.redAccent),
                    ),
                    onPressed: () => setState(() => _from = _to = null),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            Expanded(
              child: orders.isEmpty
                  ? const Center(
                      child: Text(
                        'No orders.',
                        style: TextStyle(color: Colors.white70, fontSize: 18),
                      ),
                    )
                  : ListView.builder(
                      itemCount: orders.length,
                      itemBuilder: (context, i) => _orderTile(orders[i]),
                    ),
            ),
            if (_from != null && _to != null) _sum(orders),
          ],
        ),
      );
    },
  );

  Widget _orderTile(Order o) {
    final (icon, color, status) = o.isRemoved
        ? (Icons.cancel, Colors.redAccent, 'REMOVED')
        : o.isPaid
        ? (Icons.check_circle, Colors.greenAccent, 'PAID')
        : (Icons.receipt_long, Colors.orangeAccent, 'UNPAID');
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => showOrderDialog(context, widget.appState, o.id),
        child: Panel(
          child: Row(
            children: [
              Icon(icon, color: color),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      o.customerName,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w900,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '#${o.id}  •  ${fmtDateTime(o.createdAt)}  •  $status',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 12,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (o.discount > 0)
                    Text(
                      '${fmtMoney(o.total)}  −${fmtMoney(o.discount)}',
                      style: const TextStyle(
                        color: Colors.orangeAccent,
                        fontSize: 12,
                      ),
                    ),
                  Text(
                    fmtMoney(o.finalTotal),
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w900,
                      fontSize: 16,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Only paid orders are income.
  Widget _sum(List<Order> orders) => Panel(
    margin: const EdgeInsets.only(top: 10),
    child: Row(
      children: [
        const Icon(Icons.summarize, color: Colors.white70),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            'Paid orders created ${fmtDateTime(_from!)} → ${fmtDateTime(_to!)}',
            style: const TextStyle(color: Colors.white70),
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: 10),
        Text(
          fmtMoney(
            roundCents(
              orders
                  .where((o) => o.isPaid)
                  .fold(0.0, (sum, o) => sum + o.finalTotal),
            ),
          ),
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w900,
            fontSize: 16,
          ),
        ),
      ],
    ),
  );
}
