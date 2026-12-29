import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Neutral branding drawn in code, so the app ships no image files.
class Brand {
  static const String name = 'Gaming Center POS';

  /// Shown before every amount. Another one is set when building, with
  /// `--dart-define=CURRENCY=€`.
  static const String currency = String.fromEnvironment(
    'CURRENCY',
    defaultValue: r'$',
  );

  static const Color accent = Color(0xFF4F46E5);
  static const Color glow = Color(0xFF22D3EE);
}

class BrandLogo extends StatelessWidget {
  final double size;

  const BrandLogo({super.key, required this.size});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: Brand.name,
      image: true,
      child: Container(
        width: size,
        height: size,
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF1E1B4B), Brand.accent, Color(0xFF0E7490)],
          ),
        ),
        child: Icon(
          Icons.sports_esports,
          color: Colors.white,
          size: size * .56,
        ),
      ),
    );
  }
}

/// Dark backdrop with two soft lights and a faint grid.
class BrandBackdrop extends StatelessWidget {
  const BrandBackdrop({super.key});

  @override
  Widget build(BuildContext context) => const RepaintBoundary(
    child: CustomPaint(painter: _BackdropPainter(), size: Size.infinite),
  );
}

class _BackdropPainter extends CustomPainter {
  const _BackdropPainter();

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final area = Offset.zero & size;
    canvas.drawRect(area, Paint()..color = const Color(0xFF0B0D17));

    void light(Offset center, Color color) {
      final radius = math.max(size.width, size.height) * .6;
      canvas.drawRect(
        area,
        Paint()
          ..shader = RadialGradient(
            colors: [color.withValues(alpha: .38), color.withValues(alpha: 0)],
          ).createShader(Rect.fromCircle(center: center, radius: radius)),
      );
    }

    light(Offset(size.width * .12, size.height * .1), Brand.accent);
    light(Offset(size.width * .92, size.height * .95), Brand.glow);

    final line = Paint()..color = Colors.white.withValues(alpha: .035);
    for (double x = 0; x < size.width; x += 48) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), line);
    }
    for (double y = 0; y < size.height; y += 48) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), line);
    }
  }

  @override
  bool shouldRepaint(_BackdropPainter oldDelegate) => false;
}
