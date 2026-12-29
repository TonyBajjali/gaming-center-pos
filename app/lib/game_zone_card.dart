import 'package:flutter/material.dart';

class GameZoneCard extends StatefulWidget {
  final String title;
  final String subtitle;
  final int current;
  final int total;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;
  final bool large;
  final bool showStats;

  const GameZoneCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.current,
    required this.total,
    required this.icon,
    required this.color,
    required this.onTap,
    this.large = false,
    this.showStats = true,
  });

  @override
  State<GameZoneCard> createState() => _GameZoneCardState();
}

class _GameZoneCardState extends State<GameZoneCard> {
  bool isHovered = false;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(16);

    // 0/0 should be EMPTY (not FULL)
    final bool noDevices = widget.total <= 0;
    final bool isOpen = !noDevices && widget.current < widget.total;

    final double progress = noDevices
        ? 0.0
        : (widget.current / widget.total).clamp(0.0, 1.0);

    final Color badgeColor = noDevices
        ? Colors.grey
        : (isOpen ? Colors.green : Colors.red);

    final String badgeText = noDevices ? "EMPTY" : (isOpen ? "OPEN" : "FULL");

    return MouseRegion(
      onEnter: (_) => setState(() => isHovered = true),
      onExit: (_) => setState(() => isHovered = false),
      cursor: SystemMouseCursors.click,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: widget.onTap,
          borderRadius: radius,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOut,
            transform: Matrix4.diagonal3Values(
              isHovered ? 1.015 : 1,
              isHovered ? 1.015 : 1,
              1,
            ),
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: const Color(0xFF13131A),
              borderRadius: radius,
              border: Border.all(
                color: isHovered
                    ? widget.color.withValues(alpha: 0.8)
                    : widget.color.withValues(alpha: 0.4),
                width: isHovered ? 2 : 1.2,
              ),
              boxShadow: [
                BoxShadow(
                  color: widget.color.withValues(
                    alpha: isHovered ? 0.35 : 0.15,
                  ),
                  blurRadius: isHovered ? 30 : 14,
                  spreadRadius: isHovered ? 4 : 1,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  widget.icon,
                  color: widget.color,
                  size: widget.large ? 40 : 30,
                ),
                const SizedBox(height: 10),
                Text(
                  widget.title,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: widget.large ? 26 : 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  widget.subtitle,
                  style: TextStyle(
                    color: Colors.grey.shade400,
                    fontSize: widget.large ? 16 : 13,
                  ),
                ),
                if (widget.showStats) ...[
                  const SizedBox(height: 12),
                  LinearProgressIndicator(
                    value: progress,
                    backgroundColor: Colors.white12,
                    color: widget.color,
                    minHeight: 5,
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Text(
                        "${widget.current} / ${widget.total}",
                        style: TextStyle(color: widget.color, fontSize: 14),
                      ),
                      const Spacer(),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: badgeColor,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          badgeText,
                          style: const TextStyle(color: Colors.white),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
