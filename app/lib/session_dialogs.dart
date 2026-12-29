import 'package:flutter/material.dart';

import 'app_state.dart';
import 'format.dart';
import 'widgets.dart';

/// How far back a forgotten session may be started. The server checks it too.
const _maxBackdating = Duration(hours: 24);

DateTime _dateOnly(DateTime dt) => DateTime(dt.year, dt.month, dt.day);

Future<DateTime?> _pickDate(
  BuildContext context,
  DateTime current,
  DateTime first,
) async {
  final now = DateTime.now();
  final date = await showDatePicker(
    context: context,
    initialDate: current,
    firstDate: _dateOnly(first),
    lastDate: _dateOnly(now),
  );
  return date == null
      ? null
      : DateTime(date.year, date.month, date.day, current.hour, current.minute);
}

Future<DateTime?> _pickTime(BuildContext context, DateTime current) async {
  final time = await showTimePicker(
    context: context,
    initialTime: TimeOfDay.fromDateTime(current),
  );
  return time == null
      ? null
      : DateTime(
          current.year,
          current.month,
          current.day,
          time.hour,
          time.minute,
        );
}

/// Asks for the start and starts a session for the selected customer.
Future<void> startSessionDialog(
  BuildContext context,
  AppState appState,
  Station station,
) async {
  final blocked = appState.startBlockedReason(station);
  if (blocked != null) return showSnack(context, blocked);
  final customer = appState.selectedCustomer!;

  final start = await showDialog<_Moment>(
    context: context,
    builder: (_) => _StartDialog(customer: customer, station: station),
  );
  if (start == null) return;

  final error = await appState.startSession(station, startAt: start.at);
  if (!context.mounted) return;
  showSnack(context, error ?? 'Started ${station.name} for ${customer.name}.');
}

/// Asks for the end, stops the session and puts it on the customer's order.
Future<void> stopSessionDialog(
  BuildContext context,
  AppState appState,
  StationSession session,
) async {
  final name = appState.stationNameOf(session);
  final end = await showDialog<_Moment>(
    context: context,
    builder: (_) => _StopDialog(
      stationName: name,
      customerName: appState.customerNameOf(session),
      startedAt: session.startedAt,
    ),
  );
  if (end == null) return;

  final error = await appState.stopSession(session.id, endAt: end.at);
  if (!context.mounted) return;
  showSnack(context, error ?? '$name stopped and added to the order.');
}

/// A moment the user chose. Null means "now", which the server then sets.
class _Moment {
  final DateTime? at;
  const _Moment(this.at);
}

class _StartDialog extends StatefulWidget {
  final Customer customer;
  final Station station;

  const _StartDialog({required this.customer, required this.station});

  @override
  State<_StartDialog> createState() => _StartDialogState();
}

class _StartDialogState extends State<_StartDialog> {
  DateTime? _picked;

  String? get _error {
    final start = _picked;
    if (start == null) return null;
    final now = DateTime.now();
    if (start.isAfter(now)) return "The start can't be in the future.";
    if (now.difference(start) > _maxBackdating) {
      return 'The start can be at most 24 hours ago.';
    }
    return null;
  }

  Future<void> _change(Future<DateTime?> picker) async {
    final value = await picker;
    if (value != null && mounted) setState(() => _picked = value);
  }

  @override
  Widget build(BuildContext context) {
    final start = _picked ?? DateTime.now();
    final station = widget.station;
    return AlertDialog(
      title: Text('Start ${station.kind.label} session'),
      content: SizedBox(
        width: 600,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Panel(
              child: LabeledRow(
                'Customer',
                '${widget.customer.name} (${widget.customer.phone})',
              ),
            ),
            const SizedBox(height: 10),
            Panel(
              child: LabeledRow(
                'Station',
                '${station.name}  •  ${fmtMoney(station.pricePerHour)}/hour',
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: Panel(child: LabeledRow('Start', fmtDateTime(start))),
                ),
                const SizedBox(width: 10),
                TextButton(
                  onPressed: () => setState(() => _picked = null),
                  child: const Text('Now'),
                ),
                const SizedBox(width: 6),
                ElevatedButton(
                  onPressed: () => _change(
                    _pickDate(
                      context,
                      start,
                      DateTime.now().subtract(_maxBackdating),
                    ),
                  ),
                  child: const Text('Pick date'),
                ),
                const SizedBox(width: 6),
                ElevatedButton(
                  onPressed: () => _change(_pickTime(context, start)),
                  child: const Text('Pick time'),
                ),
              ],
            ),
            ErrorLine(_error),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.green,
            foregroundColor: Colors.black,
          ),
          onPressed: _error != null
              ? null
              : () => Navigator.pop(context, _Moment(_picked)),
          child: const Text('Start'),
        ),
      ],
    );
  }
}

class _StopDialog extends StatefulWidget {
  final String stationName;
  final String customerName;
  final DateTime startedAt;

  const _StopDialog({
    required this.stationName,
    required this.customerName,
    required this.startedAt,
  });

  @override
  State<_StopDialog> createState() => _StopDialogState();
}

class _StopDialogState extends State<_StopDialog> {
  /// Null while "Stop now" is chosen.
  DateTime? _picked;

  String? get _error => _picked != null && !_picked!.isAfter(widget.startedAt)
      ? 'The end must be after the start (${fmtDateTime(widget.startedAt)}).'
      : null;

  /// A later time than now means now.
  Future<void> _change(Future<DateTime?> picker) async {
    final value = await picker;
    if (value == null || !mounted) return;
    final now = DateTime.now();
    setState(() => _picked = value.isAfter(now) ? now : value);
  }

  @override
  Widget build(BuildContext context) => EverySecond(
    builder: (context) {
      final now = DateTime.now();
      final end = _picked ?? now;
      return AlertDialog(
        title: Text('Stop ${widget.stationName}'),
        content: SizedBox(
          width: 560,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Panel(
                child: Column(
                  children: [
                    LabeledRow('Customer', widget.customerName),
                    const SizedBox(height: 6),
                    LabeledRow('Started', fmtDateTime(widget.startedAt)),
                    const SizedBox(height: 6),
                    LabeledRow('Running', fmtElapsed(widget.startedAt)),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              RadioGroup<bool>(
                groupValue: _picked != null,
                onChanged: (manual) => setState(
                  () => _picked = manual == true ? DateTime.now() : null,
                ),
                child: Panel(
                  padding: EdgeInsets.zero,
                  child: Column(
                    children: [
                      RadioListTile<bool>(
                        value: false,
                        title: const Text('Stop now'),
                        subtitle: Text(fmtDateTime(now)),
                      ),
                      const Divider(color: Colors.white12, height: 1),
                      const RadioListTile<bool>(
                        value: true,
                        title: Text('Stop manually'),
                        subtitle: Text('Pick the end date and time'),
                      ),
                      if (_picked != null)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                          child: Row(
                            children: [
                              Expanded(
                                child: LabeledRow('End', fmtDateTime(end)),
                              ),
                              ElevatedButton(
                                onPressed: () => _change(
                                  _pickDate(context, end, widget.startedAt),
                                ),
                                child: const Text('Pick date'),
                              ),
                              const SizedBox(width: 8),
                              ElevatedButton(
                                onPressed: () =>
                                    _change(_pickTime(context, end)),
                                child: const Text('Pick time'),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              ErrorLine(_error),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.green,
              foregroundColor: Colors.black,
            ),
            onPressed: _error != null
                ? null
                : () => Navigator.pop(context, _Moment(_picked)),
            child: const Text('Stop'),
          ),
        ],
      );
    },
  );
}
