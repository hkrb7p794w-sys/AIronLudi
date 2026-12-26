import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'liquid.dart';

/// Hintergrund jeder Seite: ruhiger Verlauf mit weichen Lichtflecken, die unter den Glasflächen durchschimmern.
class LiquidBackground extends StatelessWidget {
  const LiquidBackground({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final liquid = LiquidTheme.of(context);
    // Auf Tablets stehen Seiten als Spalte: Ihre Lichtflecken liegen dort, wo auch die der Grundschicht sind.
    final view = View.of(context);
    final margin = math.max(
      0.0,
      (view.physicalSize.width / view.devicePixelRatio - MediaQuery.sizeOf(context).width) / 2,
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [liquid.base, liquid.baseEnd],
        ),
      ),
      child: CustomPaint(
        painter: _GlowPainter(liquid.glows, margin),
        // Mehrere Glasflächen teilen sich das Lesen des Hintergrunds (günstiger als je ein eigener Filter).
        child: BackdropGroup(child: child),
      ),
    );
  }
}

class _GlowPainter extends CustomPainter {
  _GlowPainter(this.glows, this.margin);

  final List<LiquidGlow> glows;

  /// Rand links und rechts zwischen dieser Seite und dem Fenster.
  final double margin;

  @override
  void paint(Canvas canvas, Size page) {
    final size = Size(page.width + 2 * margin, page.height);
    if (margin > 0) {
      canvas
        ..clipRect(Offset.zero & page)
        ..translate(-margin, 0);
    }
    final extent = math.max(size.width, math.min(size.height, size.width * 1.6));
    for (final glow in glows) {
      final center = glow.center.withinRect(Offset.zero & size);
      final radius = extent * glow.radius;
      final paint = Paint()
        ..shader = ui.Gradient.radial(center, radius, [glow.color, glow.color.withValues(alpha: 0)], [0, 1]);
      canvas.drawCircle(center, radius, paint);
    }
  }

  @override
  bool shouldRepaint(_GlowPainter old) => old.glows != glows || old.margin != margin;
}
