import 'package:coach_core/coach_core.dart' show tr;
import 'package:flutter/material.dart';

import '../services/account/sso_sign_in.dart';
import 'tokens.dart';

/// Knopf „Mit Apple anmelden“ bzw. „Mit Google anmelden“. Farben und Zeichen geben die Anbieter vor (Apple: schwarz auf
/// hell, weiß auf dunkel; Google: farbiges G auf Weiß bzw. Fast-Schwarz), deshalb folgen sie nicht dem Design der App.
class SsoButton extends StatelessWidget {
  const SsoButton({super.key, required this.provider, required this.onPressed});

  final SsoProvider provider;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final (background, foreground, border) = switch (provider) {
      SsoProvider.apple when dark => (Colors.white, Colors.black, Colors.white),
      SsoProvider.apple => (Colors.black, Colors.white, Colors.black),
      SsoProvider.google when dark => (const Color(0xFF131314), const Color(0xFFE3E3E3), const Color(0xFF8E918F)),
      SsoProvider.google => (Colors.white, const Color(0xFF1F1F1F), const Color(0xFF747775)),
    };
    return Opacity(
      opacity: onPressed == null ? 0.5 : 1,
      child: FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: background,
          foregroundColor: foreground,
          disabledBackgroundColor: background,
          disabledForegroundColor: foreground,
          side: BorderSide(color: border),
          minimumSize: const Size.fromHeight(50),
          // Ohne den Glanz des Designs: Die Anbieter verlangen eine einfarbige Fläche.
          backgroundBuilder: (_, _, child) => child ?? const SizedBox.shrink(),
        ),
        onPressed: onPressed,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          spacing: 10,
          children: [
            if (provider == SsoProvider.apple)
              const Icon(Icons.apple, size: 24)
            else
              const CustomPaint(size: Size.square(20), painter: _GoogleMark()),
            Flexible(
              child: Text(
                tr('Mit {0} anmelden', [provider.title]),
                textAlign: TextAlign.center,
                style: AppText.body(context).copyWith(color: foreground, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Das G von Google (48 × 48) in den vorgegebenen Farben.
class _GoogleMark extends CustomPainter {
  const _GoogleMark();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 48);
    final red = Path()
      ..moveTo(24, 9.5)
      ..relativeCubicTo(3.54, 0, 6.71, 1.22, 9.21, 3.6)
      ..relativeLineTo(6.85, -6.85)
      ..cubicTo(35.9, 2.38, 30.47, 0, 24, 0)
      ..cubicTo(14.62, 0, 6.51, 5.38, 2.56, 13.22)
      ..relativeLineTo(7.98, 6.19)
      ..cubicTo(12.43, 13.72, 17.74, 9.5, 24, 9.5)
      ..close();
    final blue = Path()
      ..moveTo(46.98, 24.55)
      ..relativeCubicTo(0, -1.57, -0.15, -3.09, -0.38, -4.55)
      ..lineTo(24, 20)
      ..relativeLineTo(0, 9.02)
      ..relativeLineTo(12.94, 0)
      ..relativeCubicTo(-0.58, 2.96, -2.26, 5.48, -4.78, 7.18)
      ..relativeLineTo(7.73, 6)
      ..relativeCubicTo(4.51, -4.18, 7.09, -10.36, 7.09, -17.65)
      ..close();
    final yellow = Path()
      ..moveTo(10.53, 28.59)
      ..relativeCubicTo(-0.48, -1.45, -0.76, -2.99, -0.76, -4.59)
      ..relativeCubicTo(0, -1.6, 0.27, -3.14, 0.76, -4.59)
      ..relativeLineTo(-7.98, -6.19)
      ..cubicTo(0.92, 16.46, 0, 20.12, 0, 24)
      ..relativeCubicTo(0, 3.88, 0.92, 7.54, 2.56, 10.78)
      ..close();
    final green = Path()
      ..moveTo(24, 48)
      ..relativeCubicTo(6.48, 0, 11.93, -2.13, 15.89, -5.81)
      ..relativeLineTo(-7.73, -6)
      ..relativeCubicTo(-2.15, 1.45, -4.92, 2.3, -8.16, 2.3)
      ..relativeCubicTo(-6.26, 0, -11.57, -4.22, -13.47, -9.91)
      ..relativeLineTo(-7.98, 6.19)
      ..cubicTo(6.51, 42.62, 14.62, 48, 24, 48)
      ..close();
    canvas
      ..drawPath(red, Paint()..color = const Color(0xFFEA4335))
      ..drawPath(blue, Paint()..color = const Color(0xFF4285F4))
      ..drawPath(yellow, Paint()..color = const Color(0xFFFBBC05))
      ..drawPath(green, Paint()..color = const Color(0xFF34A853));
  }

  @override
  bool shouldRepaint(_GoogleMark oldDelegate) => false;
}
