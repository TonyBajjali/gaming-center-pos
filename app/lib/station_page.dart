import 'package:flutter/material.dart';

import 'app_state.dart';
import 'format.dart';
import 'sales_page.dart';
import 'session_dialogs.dart';
import 'widgets.dart';

/// The VIP rooms. A VIP station belongs to one of them.
const List<String> vipRooms = ['VIP 1', 'VIP 2'];

/// Customers on the left, the stations of one [kind] on the right.
class StationPage extends StatefulWidget {
  final AppState appState;
  final StationKind kind;

  /// Only for VIP: show this room first. Null shows all rooms.
  final String? initialRoom;

  const StationPage({
    super.key,
    required this.appState,
    required this.kind,
    this.initialRoom,
  });

  @override
  State<StationPage> createState() => _StationPageState();
}

class _StationPageState extends State<StationPage> {
  final _runningScroll = ScrollController();
  late String? _room = widget.initialRoom;

  AppState get _state => widget.appState;
  StationKind get _kind => widget.kind;

  @override
  void initState() {
    super.initState();
    _state.ensureCustomersLoaded();
    _state.ensureStationsLoaded();
    _state.ensureSessionsLoaded();
  }

  @override
  void dispose() {
    _runningScroll.dispose();
    super.dispose();
  }

  Future<void> _editStation([Station? station]) async {
    final message = await showDialog<String>(
      context: context,
      builder: (_) => _StationDialog(
        appState: _state,
        kind: _kind,
        station: station,
        room: _room,
      ),
    );
    if (message != null && mounted) showSnack(context, message);
  }

  @override
  Widget build(BuildContext context) => EverySecond(
    builder: (context) => SalesPage(
      appState: _state,
      title: _kind.label,
      searchHint: 'Search ${_kind.label} name...',
      actions: [
        if (_state.isCurrentUserAdmin)
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: ElevatedButton.icon(
              onPressed: _editStation,
              icon: const Icon(Icons.add),
              label: Text('Add ${_kind.label}'),
            ),
          ),
        if (_kind == StationKind.vip)
          for (final room in [null, ...vipRooms])
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ChoiceChip(
                label: Text(room ?? 'All'),
                selected: _room == room,
                onSelected: (_) => setState(() => _room = room),
              ),
            ),
      ],
      gridBuilder: _grid,
    ),
  );

  Widget _grid(BuildContext context, String query, int columns) {
    final stations = _state
        .stations(_kind)
        .where(
          (s) =>
              s.name.toLowerCase().contains(query) &&
              (_room == null || s.platformName == _room),
        )
        .toList();
    final selected = _state.selectedCustomer;
    final running = selected == null
        ? const <StationSession>[]
        : _state.sessionsOfCustomer(selected.id, _kind);
    return Column(
      children: [
        if (running.isNotEmpty) _runningPanel(running),
        Expanded(
          child: SalesGrid(
            columns: columns,
            itemCount: stations.length,
            emptyText: 'No ${_kind.plural} found.',
            itemBuilder: (context, i) => _card(stations[i]),
          ),
        ),
      ],
    );
  }

  Widget _card(Station station) {
    final sessions = _state.sessionsOnStation(station.id);
    final inUse = sessions.isNotEmpty;
    final room = _kind == StationKind.vip ? '${station.platformName} • ' : '';
    return SalesCard(
      icon: _kind.icon,
      iconColor: inUse
          ? Colors.orangeAccent
          : _kind.color.withValues(alpha: .85),
      name: station.name,
      onTap: () => startSessionDialog(context, _state, station),
      onEdit: _state.isCurrentUserAdmin ? () => _editStation(station) : null,
      details: [
        CardLine('$room${fmtMoney(station.pricePerHour)} / hour'),
        const SizedBox(height: 6),
        if (inUse) ...[
          CardLine(
            'IN USE'
            '${station.capacity > 1 ? ' • ${sessions.length}/${station.capacity}' : ''}'
            ' • ${fmtElapsed(sessions.first.startedAt)}',
            color: Colors.orangeAccent,
          ),
          CardLine(
            '${_state.customerNameOf(sessions.first)}'
            '${sessions.length > 1 ? ' + ${sessions.length - 1} more' : ''}',
          ),
        ] else
          const CardLine('Tap to start', color: Colors.white54),
      ],
    );
  }

  Widget _runningPanel(List<StationSession> sessions) => Panel(
    margin: const EdgeInsets.only(bottom: 12),
    color: Colors.green.withValues(alpha: .12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'RUNNING (${sessions.length})',
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 10),
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 130),
          child: Scrollbar(
            controller: _runningScroll,
            thumbVisibility: true,
            child: SingleChildScrollView(
              controller: _runningScroll,
              child: Column(
                children: [
                  for (final s in sessions)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8, right: 12),
                      child: Row(
                        children: [
                          Icon(_kind.icon, color: Colors.greenAccent, size: 18),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              '${_state.stationNameOf(s)} • since ${fmtDateTime(s.startedAt)}'
                              ' • ${fmtElapsed(s.startedAt)} • ${fmtMoney(s.pricePerHour)}/hr',
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 10),
                          ElevatedButton(
                            onPressed: () =>
                                stopSessionDialog(context, _state, s),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.green,
                              foregroundColor: Colors.black,
                            ),
                            child: const Text('Stop'),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

/// Adds or edits a station. Closes with the message to show, or null.
class _StationDialog extends StatefulWidget {
  final AppState appState;
  final StationKind kind;
  final Station? station;
  final String? room;

  const _StationDialog({
    required this.appState,
    required this.kind,
    required this.station,
    required this.room,
  });

  @override
  State<_StationDialog> createState() => _StationDialogState();
}

class _StationDialogState extends State<_StationDialog> {
  late final _name = TextEditingController(text: widget.station?.name);
  late final _price = TextEditingController(
    text:
        widget.station?.pricePerHour.toString() ??
        (widget.kind == StationKind.vip ? '25' : '20'),
  );
  late String _platformName =
      widget.station?.platformName ??
      (widget.kind == StationKind.vip
          ? widget.room ?? vipRooms.first
          : widget.kind.label);
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _price.dispose();
    super.dispose();
  }

  Future<void> _run(Future<String?> Function() action, String done) async {
    setState(() => _busy = true);
    final error = await action();
    if (!mounted) return;
    if (error == null) return Navigator.pop(context, done);
    setState(() {
      _busy = false;
      _error = error;
    });
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    final price = parseMoney(_price.text);
    if (name.isEmpty) return setState(() => _error = 'A name is required.');
    if (price == null || price <= 0) {
      return setState(() => _error = 'Enter a valid price per hour.');
    }
    final station = widget.station;
    await _run(
      () => station == null
          ? widget.appState.addStation(
              platformName: _platformName,
              name: name,
              pricePerHour: price,
            )
          : widget.appState.updateStation(
              station,
              platformName: _platformName,
              name: name,
              pricePerHour: price,
            ),
      'Saved "$name" (${fmtMoney(price)}/hour)',
    );
  }

  Future<void> _delete(Station station) async {
    final ok = await confirm(
      context,
      title: 'Delete ${station.name}?',
      message:
          'It disappears from this page. Past bills keep it.\n\n'
          'A station with running sessions cannot be deleted.',
      action: 'Delete',
    );
    if (ok && mounted) {
      await _run(
        () => widget.appState.deleteStation(station),
        'Deleted "${station.name}"',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final station = widget.station;
    return AlertDialog(
      title: Text('${station == null ? 'Add' : 'Edit'} ${widget.kind.label}'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _name,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Name'),
            ),
            const SizedBox(height: 12),
            if (widget.kind == StationKind.vip) ...[
              DropdownButtonFormField<String>(
                initialValue: _platformName,
                decoration: const InputDecoration(labelText: 'Room'),
                items: [
                  for (final room in {...vipRooms, _platformName})
                    DropdownMenuItem(value: room, child: Text(room)),
                ],
                onChanged: (room) => _platformName = room!,
              ),
              const SizedBox(height: 12),
            ],
            TextField(
              controller: _price,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Price per hour',
                helperText:
                    'Running sessions keep the price they started with.',
              ),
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
        if (station != null)
          TextButton.icon(
            onPressed: _busy ? null : () => _delete(station),
            icon: const Icon(Icons.delete, color: Colors.redAccent),
            label: const Text(
              'Delete',
              style: TextStyle(color: Colors.redAccent),
            ),
          ),
        ElevatedButton(
          onPressed: _busy ? null : _save,
          child: Text(station == null ? 'Add' : 'Save'),
        ),
      ],
    );
  }
}
