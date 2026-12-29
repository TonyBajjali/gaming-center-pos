import 'package:flutter/material.dart';

import 'app_state.dart';
import 'brand.dart';
import 'game_zone_card.dart';
import 'station_page.dart';

/// The start page: how busy each zone is.
class HomePage extends StatefulWidget {
  final AppState appState;
  final void Function(StationKind kind, [String? room]) onOpenStations;
  final VoidCallback onOpenFood;

  const HomePage({
    super.key,
    required this.appState,
    required this.onOpenStations,
    required this.onOpenFood,
  });

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  @override
  void initState() {
    super.initState();
    widget.appState.ensureOrdersLoaded();
  }

  Widget _zone(
    StationKind kind,
    String title,
    String subtitle, {
    String? room,
    Color? color,
    bool large = false,
  }) {
    final stations = widget.appState
        .stations(kind)
        .where((s) => room == null || s.platformName == room);
    return GameZoneCard(
      title: title,
      subtitle: subtitle,
      current: stations
          .where((s) => widget.appState.sessionsOnStation(s.id).isNotEmpty)
          .length,
      total: stations.length,
      color: color ?? kind.color,
      icon: kind.icon,
      large: large,
      onTap: () => widget.onOpenStations(kind, room),
    );
  }

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      const Positioned.fill(child: BrandBackdrop()),
      ListenableBuilder(
        listenable: widget.appState,
        builder: (context, _) => Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            children: [
              _row([
                (
                  3,
                  _zone(StationKind.consoleA, 'Console A', 'Next-gen gaming'),
                ),
                (
                  3,
                  _zone(
                    StationKind.consoleB,
                    'Console B',
                    'Ultimate performance',
                  ),
                ),
                (
                  2,
                  _zone(
                    StationKind.vip,
                    vipRooms[0],
                    'Exclusive experience',
                    room: vipRooms[0],
                  ),
                ),
                (
                  2,
                  _zone(
                    StationKind.vip,
                    vipRooms[1],
                    'Private gaming',
                    room: vipRooms[1],
                    color: Colors.deepPurpleAccent,
                  ),
                ),
              ]),
              const Spacer(),
              _row([
                (
                  6,
                  _zone(
                    StationKind.pc,
                    'PC Arena',
                    'High-performance rigs',
                    large: true,
                  ),
                ),
                (
                  4,
                  GameZoneCard(
                    title: 'Food & Drinks',
                    subtitle: 'Snacks & beverages',
                    current: 0,
                    total: 0,
                    color: Colors.orangeAccent,
                    icon: Icons.restaurant,
                    large: true,
                    showStats: false,
                    onTap: widget.onOpenFood,
                  ),
                ),
              ]),
            ],
          ),
        ),
      ),
    ],
  );

  /// Cards of 220 pixels, less when the window is low.
  Widget _row(List<(int, Widget)> cards) => Flexible(
    flex: 100,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 220),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, (flex, card)) in cards.indexed) ...[
            if (i > 0) const SizedBox(width: 12),
            Expanded(flex: flex, child: card),
          ],
        ],
      ),
    ),
  );
}
