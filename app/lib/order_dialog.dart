import 'dart:async';

import 'package:flutter/material.dart';

import 'app_state.dart';
import 'brand.dart';
import 'format.dart';
import 'session_dialogs.dart';
import 'widgets.dart';

/// How long an order can still be removed as "added by mistake".
const _mistakeWindow = Duration(minutes: 20);

Future<void> showOrderDialog(
  BuildContext context,
  AppState appState,
  String orderId,
) => showDialog<void>(
  context: context,
  builder: (_) => OrderDialog(appState: appState, orderId: orderId),
);

/// One order: its running sessions, lines, discount and payment.
class OrderDialog extends StatefulWidget {
  final AppState appState;
  final String orderId;

  const OrderDialog({super.key, required this.appState, required this.orderId});

  @override
  State<OrderDialog> createState() => _OrderDialogState();
}

class _OrderDialogState extends State<OrderDialog> {
  final _runningScroll = ScrollController();
  final _linesScroll = ScrollController();
  late final TextEditingController _discountText;

  /// The typed discount. Null while the text is not an amount.
  double? _discount;
  Timer? _discountTimer;
  bool _busy = false;

  AppState get _state => widget.appState;

  @override
  void initState() {
    super.initState();
    _discount = _state.orderById(widget.orderId)?.discount ?? 0;
    _discountText = TextEditingController(
      text: _discount == 0 ? '' : fmtMoney(_discount!).substring(1),
    );
  }

  @override
  void dispose() {
    // Closing right after typing must not lose the discount.
    if (_discountTimer?.isActive ?? false) {
      _discountTimer!.cancel();
      _state.setOrderDiscount(widget.orderId, _discount!);
    }
    _runningScroll.dispose();
    _linesScroll.dispose();
    _discountText.dispose();
    super.dispose();
  }

  String? _discountError(Order o) {
    final discount = _discount;
    if (discount == null) return 'Enter an amount, for example 5 or 2.50.';
    if (discount > o.total) return "The discount can't exceed the total.";
    return null;
  }

  void _onDiscountChanged(Order o, String text) {
    _discountTimer?.cancel();
    setState(() => _discount = text.trim().isEmpty ? 0 : parseMoney(text));
    if (_discountError(o) != null) return;
    // Saved when typing pauses, not on every key.
    _discountTimer = Timer(const Duration(milliseconds: 350), () async {
      final error = await _state.setOrderDiscount(o.id, _discount!);
      if (error != null && mounted) showSnack(context, error);
    });
  }

  /// Runs one change at a time, so that a double click acts once.
  Future<bool> _run(Future<String?> Function() action, [String? done]) async {
    if (_busy) return false;
    setState(() => _busy = true);
    final error = await action();
    if (!mounted) return false;
    setState(() => _busy = false);
    final message = error ?? done;
    if (message != null) showSnack(context, message);
    return error == null;
  }

  bool _blockedByTimers(Order o, String action) {
    if (_state.sessionsOfCustomer(o.customerId).isEmpty) return false;
    showSnack(context, 'Stop all running sessions before $action.');
    return true;
  }

  Future<void> _removeSessionLine(Order o, OrderLine line) async {
    final ok = await confirm(
      context,
      title: 'Take this session off the order?',
      message:
          '${line.name}\n${fmtMoney(line.lineTotal)}\n\n'
          'The customer will not be charged for it.',
      action: 'Take off',
    );
    if (ok && mounted) {
      await _run(
        () =>
            _state.cancelSessionLine(orderId: o.id, sessionId: line.sessionId!),
        'Session taken off the order.',
      );
    }
  }

  Future<void> _removeOrder(Order o) async {
    if (_blockedByTimers(o, 'removing the order')) return;
    final ok = await confirm(
      context,
      title: 'Remove this order?',
      message:
          'It will be marked as removed (added by mistake).\n\n'
          'Customer: ${o.customerName}\nTotal: ${fmtMoney(o.total)}',
      action: 'Remove',
    );
    if (!ok || !mounted) return;
    _discountTimer?.cancel();
    final done = await _run(() => _state.cancelOrder(o.id), 'Order removed.');
    if (done && mounted) Navigator.pop(context);
  }

  Future<void> _pay(Order o) async {
    if (_blockedByTimers(o, 'marking the order as paid')) return;
    // Checkout sends the discount itself.
    _discountTimer?.cancel();
    final discount = _discount!;
    final toPay = o.totalAfter(discount);
    final payment = toPay == 0
        ? const Payment('cash', 0)
        : await showDialog<Payment>(
            context: context,
            builder: (_) => PaymentDialog(
              customerName: o.customerName,
              total: o.total,
              discount: discount,
              toPay: toPay,
            ),
          );
    if (!mounted) return;
    if (payment == null) return _onDiscountChanged(o, _discountText.text);
    final done = await _run(
      () => _state.checkoutOrder(
        o.id,
        paymentMethod: payment.method,
        amountGiven: payment.amountGiven,
        discount: discount,
      ),
      'Paid ${fmtMoney(toPay)}.',
    );
    if (done && mounted) Navigator.pop(context);
  }

  Future<void> _undoPayment(Order o) async {
    await _run(() async {
      final reasons = await _state.undoBlockReasons(o);
      return reasons.isEmpty
          ? _state.undoPaid(o.id)
          : "Can't undo the payment. ${reasons.join(' ')}";
    }, 'Payment undone. The order is open again.');
  }

  @override
  Widget build(BuildContext context) => EverySecond(
    builder: (context) => ListenableBuilder(
      listenable: _state,
      builder: (context, _) {
        final order = _state.orderById(widget.orderId);
        return Dialog(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: SizedBox(
              width: 680,
              child: order == null ? _notFound() : _content(order),
            ),
          ),
        );
      },
    ),
  );

  Widget _notFound() => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      const Text(
        'This order no longer exists.',
        style: TextStyle(fontSize: 18),
      ),
      const SizedBox(height: 14),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Close'),
      ),
    ],
  );

  Widget _content(Order o) {
    final running = o.isOpen
        ? _state.sessionsOfCustomer(o.customerId)
        : const <StationSession>[];
    final height = MediaQuery.sizeOf(context).height;
    final error = o.isOpen ? _discountError(o) : null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              o.isOpen ? 'Ongoing Order' : 'Order',
              style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
            ),
            const Spacer(),
            Panel(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              color:
                  (o.isRemoved
                          ? Colors.redAccent
                          : o.isPaid
                          ? Colors.green
                          : Colors.orange)
                      .withValues(alpha: .18),
              child: Text(
                o.isRemoved
                    ? 'REMOVED'
                    : o.isPaid
                    ? 'PAID'
                    : 'UNPAID',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: LabeledRow('Customer', o.customerName)),
                  Expanded(child: LabeledRow('Phone', o.customerPhone)),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(child: LabeledRow('Order ID', o.id)),
                  Expanded(
                    child: LabeledRow('Created', fmtDateTime(o.createdAt)),
                  ),
                ],
              ),
              if (o.closedAt != null) ...[
                const SizedBox(height: 8),
                LabeledRow(
                  o.isPaid ? 'Paid' : 'Removed',
                  '${fmtDateTime(o.closedAt!)}'
                  '${o.paymentMethod == null ? '' : ' (${o.paymentMethod})'}',
                ),
              ],
              if (running.isNotEmpty)
                _scrollArea(_runningScroll, (height * .14).clamp(90, 200), [
                  for (final s in running) _runningSession(s, o),
                ]),
            ],
          ),
        ),
        const SizedBox(height: 14),
        const Text(
          'Items',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 10),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (o.lines.isEmpty)
                const Text('No items', style: TextStyle(color: Colors.white70))
              else
                _scrollArea(_linesScroll, (height * .22).clamp(120, 320), [
                  for (final line in o.lines)
                    line.isSession ? _sessionLine(line, o) : _foodLine(line, o),
                ]),
              const Divider(color: Colors.white12),
              _amount('Total', o.total),
              const SizedBox(height: 10),
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Discount',
                      style: TextStyle(
                        color: Colors.white70,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 140,
                    child: TextField(
                      controller: _discountText,
                      enabled: o.isOpen && !_busy,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      onChanged: (text) => _onDiscountChanged(o, text),
                      decoration: InputDecoration(
                        hintText: '0',
                        prefixText: '${Brand.currency} ',
                        isDense: true,
                        filled: true,
                        fillColor: Colors.white10,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              ErrorLine(error),
              const SizedBox(height: 10),
              _amount(
                'To Pay',
                o.totalAfter(_discount ?? 0),
                color: Colors.greenAccent,
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            if (o.isOpen) _mistakeButton(o),
            if (_state.undoTimeLeft(o) case final left?)
              TextButton.icon(
                onPressed: _busy ? null : () => _undoPayment(o),
                icon: const Icon(Icons.undo, color: Colors.greenAccent),
                label: Text(
                  'Undo payment  ${fmtCountdown(left)}',
                  style: const TextStyle(
                    color: Colors.greenAccent,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            const Spacer(),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
            const SizedBox(width: 10),
            if (o.isOpen)
              ElevatedButton.icon(
                onPressed: !_busy && error == null && o.lines.isNotEmpty
                    ? () => _pay(o)
                    : null,
                icon: const Icon(Icons.check_circle),
                label: const Text('Mark Paid'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.green,
                  foregroundColor: Colors.black,
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _scrollArea(
    ScrollController controller,
    double maxHeight,
    List<Widget> children,
  ) => ConstrainedBox(
    constraints: BoxConstraints(maxHeight: maxHeight),
    child: Scrollbar(
      controller: controller,
      thumbVisibility: true,
      child: SingleChildScrollView(
        controller: controller,
        padding: const EdgeInsets.only(right: 12),
        child: Column(children: children),
      ),
    ),
  );

  Widget _amount(String label, double value, {Color color = Colors.white}) =>
      Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
          ),
          Text(
            fmtMoney(value),
            style: TextStyle(
              color: color,
              fontSize: 16,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      );

  Widget _runningSession(StationSession s, Order o) {
    final station = _state.stationOf(s);
    final color = station?.kind.color ?? Colors.white70;
    return Panel(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      color: color.withValues(alpha: .12),
      child: Row(
        children: [
          Icon(station?.kind.icon ?? Icons.timer, color: color, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '${_state.stationNameOf(s)} • ${fmtDateTime(s.startedAt)} • '
              '${fmtElapsed(s.startedAt)} • ${fmtMoney(s.pricePerHour)}/hr',
              style: const TextStyle(fontWeight: FontWeight.w800),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          TextButton(
            onPressed: o.isOpen && !_busy
                ? () => stopSessionDialog(context, _state, s)
                : null,
            child: Text(
              'Stop',
              style: TextStyle(color: color, fontWeight: FontWeight.w900),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sessionLine(OrderLine line, Order o) {
    final kind = line.stationKind;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Icon(
            kind?.icon ?? Icons.timer,
            color: kind?.color ?? Colors.white70,
            size: 18,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  line.name,
                  style: const TextStyle(fontWeight: FontWeight.w900),
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  sessionDetails(line),
                  style: const TextStyle(color: Colors.white54, fontSize: 12),
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            fmtMoney(line.lineTotal),
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          if (o.isOpen)
            IconButton(
              tooltip: 'Take off the order',
              icon: const Icon(Icons.cancel_outlined, color: Colors.redAccent),
              onPressed: _busy ? null : () => _removeSessionLine(o, line),
            ),
        ],
      ),
    );
  }

  Widget _foodLine(OrderLine line, Order o) {
    Widget button(String tooltip, IconData icon, int delta) => IconButton(
      tooltip: tooltip,
      icon: Icon(icon),
      onPressed: o.isOpen && !_busy
          ? () => _run(
              () => _state.changeProductQty(
                orderId: o.id,
                productId: line.productId!,
                delta: delta,
              ),
            )
          : null,
    );

    return Row(
      children: [
        button('Decrease', Icons.remove_circle_outline, -1),
        Text(
          '${line.qty}x',
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        button('Increase', Icons.add_circle_outline, 1),
        const SizedBox(width: 6),
        const Icon(Icons.restaurant, size: 16, color: Colors.white70),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            line.name,
            style: const TextStyle(fontWeight: FontWeight.w700),
            overflow: TextOverflow.ellipsis,
          ),
        ),
        Text(
          fmtMoney(line.lineTotal),
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
      ],
    );
  }

  Widget _mistakeButton(Order o) {
    final left = _mistakeWindow - DateTime.now().difference(o.createdAt);
    if (left <= Duration.zero) return const SizedBox.shrink();
    return TextButton.icon(
      onPressed: _busy ? null : () => _removeOrder(o),
      icon: const Icon(Icons.cancel, color: Colors.redAccent),
      label: Text(
        'Added by mistake  ${fmtCountdown(left)}',
        style: const TextStyle(
          color: Colors.redAccent,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

/// "$20/hr • 2026-01-05 18:00→19:30 • 1h 30m".
String sessionDetails(OrderLine line) => [
  if (line.pricePerHour != null) '${fmtMoney(line.pricePerHour!)}/hr',
  if (line.startAt != null && line.endAt != null)
    fmtRange(line.startAt!, line.endAt!),
  if (line.totalMinutes != null) fmtMinutes(line.totalMinutes!),
].join(' • ');

class Payment {
  /// 'cash' or 'card'.
  final String method;
  final double amountGiven;

  const Payment(this.method, this.amountGiven);
}

/// Asks how the customer pays and works out the change.
class PaymentDialog extends StatefulWidget {
  final String customerName;
  final double total;
  final double discount;
  final double toPay;

  const PaymentDialog({
    super.key,
    required this.customerName,
    required this.total,
    required this.discount,
    required this.toPay,
  });

  @override
  State<PaymentDialog> createState() => _PaymentDialogState();
}

class _PaymentDialogState extends State<PaymentDialog> {
  final _given = TextEditingController();
  String _method = 'cash';

  @override
  void dispose() {
    _given.dispose();
    super.dispose();
  }

  void _confirm() {
    final cash = _method == 'cash';
    final given = cash ? parseMoney(_given.text) ?? 0 : widget.toPay;
    if (given >= widget.toPay) Navigator.pop(context, Payment(_method, given));
  }

  @override
  Widget build(BuildContext context) {
    final cash = _method == 'cash';
    final change = roundCents((parseMoney(_given.text) ?? 0) - widget.toPay);
    final enough = !cash || change >= 0;
    final changeColor = change >= 0 ? Colors.greenAccent : Colors.orangeAccent;

    Widget row(String label, double value, [Color color = Colors.white]) => Row(
      children: [
        Expanded(
          child: Text(label, style: const TextStyle(color: Colors.white70)),
        ),
        Text(
          fmtMoney(value),
          style: TextStyle(color: color, fontWeight: FontWeight.w900),
        ),
      ],
    );

    return AlertDialog(
      title: const Text('Payment'),
      content: SizedBox(
        width: 520,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.customerName,
                    style: const TextStyle(fontWeight: FontWeight.w900),
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 8),
                  row('Total', widget.total),
                  const SizedBox(height: 4),
                  row('Discount', widget.discount),
                  const Divider(color: Colors.white12),
                  row('To Pay', widget.toPay, Colors.greenAccent),
                ],
              ),
            ),
            const SizedBox(height: 12),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(
                  value: 'cash',
                  icon: Icon(Icons.payments),
                  label: Text('Cash'),
                ),
                ButtonSegment(
                  value: 'card',
                  icon: Icon(Icons.credit_card),
                  label: Text('Card'),
                ),
              ],
              selected: {_method},
              onSelectionChanged: (s) => setState(() => _method = s.first),
            ),
            const SizedBox(height: 12),
            if (cash) ...[
              TextField(
                controller: _given,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => _confirm(),
                decoration: InputDecoration(
                  hintText: 'How much did the customer pay?',
                  prefixText: '${Brand.currency} ',
                  filled: true,
                  fillColor: Colors.white10,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Panel(
                child: row(
                  change >= 0 ? 'Change to return' : 'Remaining to pay',
                  change.abs(),
                  changeColor,
                ),
              ),
            ] else
              const Text(
                'Take the payment on the card terminal first, then confirm here.',
                style: TextStyle(color: Colors.white70),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        ElevatedButton.icon(
          onPressed: enough ? _confirm : null,
          icon: const Icon(Icons.check_circle),
          label: const Text('Confirm & Mark Paid'),
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.green,
            foregroundColor: Colors.black,
          ),
        ),
      ],
    );
  }
}
