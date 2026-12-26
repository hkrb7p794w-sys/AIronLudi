import 'dart:math' as math;

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';

import 'design_theme.dart';
import 'liquid.dart';

/// Kopfbild auf „Heute“ in den sportlichen Designs: Foto zur Einheit des Tages (Schwimmen, Rad, Laufen, Kraft,
/// Bewegung, Ruhetag) in Schwarz-Weiß, darüber Streifen in der Akzentfarbe.
/// Wechselt das Motiv (Einheit erledigt, nächste dran), blendet es weich über.
class TrainingHeroHeader extends StatelessWidget {
  const TrainingHeroHeader({super.key, required this.hero, this._title});

  final TrainingHero hero;
  final String? _title;
  String get title => _title ?? tr('Heute');

  /// Höhe des Bildes unterhalb der Statusleiste und der Navigationsleiste.
  static const double height = 220;

  /// Auf Tablets wächst das Bild mit der Breite, sonst fehlt den Motiven der Kopf.
  static double heightFor(double width) => (width * 0.42).clamp(height, 340).toDouble();

  @override
  Widget build(BuildContext context) {
    final design = DesignTheme.of(context);
    final top = MediaQuery.paddingOf(context).top;
    final width = MediaQuery.sizeOf(context).width;
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return SizedBox(
      height: top + heightFor(width),
      child: Stack(
        fit: StackFit.expand,
        children: [
          ExcludeSemantics(
            child: AnimatedSwitcher(
              duration: reduceMotion ? Duration.zero : LiquidMotion.slow,
              child: _HeroArt(key: ValueKey(hero), hero: hero, design: design),
            ),
          ),
          Positioned(
            left: LiquidSpacing.xl,
            right: LiquidSpacing.xl,
            bottom: LiquidSpacing.l,
            child: _HeroTitle(title: title, hero: hero, design: design),
          ),
        ],
      ),
    );
  }
}

class _HeroTitle extends StatelessWidget {
  const _HeroTitle({required this.title, required this.hero, required this.design});

  final String title;
  final TrainingHero hero;
  final DesignTheme design;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final large = textTheme.headlineLarge!;
    return Semantics(
      header: true,
      label: '$title, ${hero.title}',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              title.toUpperCase(),
              maxLines: 1,
              style: large.copyWith(
                color: Colors.white,
                fontSize: (large.fontSize ?? 34) * 1.45,
                fontWeight: FontWeight.w900,
                fontStyle: FontStyle.italic,
                letterSpacing: 0.5,
                height: 1,
                shadows: const [Shadow(color: Color(0x99000000), blurRadius: 12)],
              ),
            ),
          ),
          const SizedBox(height: LiquidSpacing.s),
          Container(
            width: 56,
            height: 4,
            decoration: BoxDecoration(color: design.accent, borderRadius: BorderRadius.circular(2)),
          ),
          const SizedBox(height: LiquidSpacing.s),
          Text(
            hero.tagline.toUpperCase(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: textTheme.labelMedium?.copyWith(
              color: const Color(0xE6FFFFFF),
              letterSpacing: 2.4,
              fontWeight: FontWeight.w600,
              shadows: const [Shadow(color: Color(0x99000000), blurRadius: 8)],
            ),
          ),
        ],
      ),
    );
  }
}

/// Foto zum Motiv (`assets/hero/<motiv>.jpg`, mit KI erzeugt), darüber Abdunklung und Streifen. Fehlt ein Bild,
/// springt die gezeichnete Fassung ein (Verlauf, Linienmotiv, großes Sportsymbol).
class _HeroArt extends StatelessWidget {
  const _HeroArt({super.key, required this.hero, required this.design});

  final TrainingHero hero;
  final DesignTheme design;

  static String assetFor(TrainingHero hero) => 'assets/hero/${hero.name}.jpg';

  static IconData iconFor(TrainingHero hero) => switch (hero) {
    TrainingHero.swim => Icons.pool,
    TrainingHero.bike => Icons.directions_bike,
    TrainingHero.run => Icons.directions_run,
    TrainingHero.strength => Icons.fitness_center,
    TrainingHero.other => Icons.self_improvement,
    TrainingHero.rest => Icons.bedtime,
  };

  @override
  Widget build(BuildContext context) => ShaderMask(
    // Unten weich in den Seitenhintergrund übergehen (ohne Kante zum Leuchten darunter).
    blendMode: BlendMode.dstIn,
    shaderCallback: (bounds) => const LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [Color(0xFFFFFFFF), Color(0xFFFFFFFF), Color(0x00FFFFFF)],
      stops: [0, 0.6, 1],
    ).createShader(bounds),
    child: Stack(
      fit: StackFit.expand,
      children: [
        Image.asset(
          assetFor(hero),
          fit: BoxFit.cover,
          // Motive stehen rechts im Bild; links bleibt Platz für den Titel.
          alignment: Alignment(0.4, MediaQuery.sizeOf(context).width < 600 ? -0.2 : -0.7),
          gaplessPlayback: true,
          errorBuilder: (_, _, _) => Stack(
            fit: StackFit.expand,
            children: [
              CustomPaint(
                painter: _HeroPainter(hero: hero, design: design, layer: _HeroLayer.drawn),
              ),
              Positioned(
                right: -24,
                bottom: -12,
                child: Icon(iconFor(hero), size: 230, color: Colors.white.withValues(alpha: 0.16)),
              ),
            ],
          ),
        ),
        CustomPaint(
          painter: _HeroPainter(hero: hero, design: design, layer: _HeroLayer.overlay),
        ),
      ],
    ),
  );
}

/// Ebenen des Kopfbilds: gezeichneter Ersatz für das Foto bzw. Abdunklung und Streifen darüber.
enum _HeroLayer { drawn, overlay }

class _HeroPainter extends CustomPainter {
  _HeroPainter({required this.hero, required this.design, required this.layer});

  final TrainingHero hero;
  final DesignTheme design;
  final _HeroLayer layer;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    if (layer == _HeroLayer.overlay) {
      // Links abdunkeln (Titel lesbar), oben ein Hauch für die Statusleiste, dazu ein Schimmer der Akzentfarbe.
      canvas
        ..drawRect(
          rect,
          Paint()
            ..shader = const LinearGradient(
              colors: [Color(0xD9000000), Color(0x66000000), Color(0x00000000)],
              stops: [0, 0.45, 0.8],
            ).createShader(rect),
        )
        ..drawRect(
          rect,
          Paint()
            ..shader = const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0x80000000), Color(0x00000000)],
              stops: [0, 0.35],
            ).createShader(rect),
        )
        ..drawRect(
          rect,
          Paint()
            ..shader = RadialGradient(
              center: const Alignment(0.75, -0.2),
              radius: 0.9,
              colors: [design.heroGlow.withValues(alpha: 0.22), design.heroGlow.withValues(alpha: 0)],
            ).createShader(rect),
        );
      _paintStripes(canvas, size);
      return;
    }
    // Grund: dunkler Verlauf mit Leuchten der Akzentfarbe rechts oben.
    canvas
      ..drawRect(
        rect,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color.lerp(design.heroBase, Colors.white, 0.06)!, design.heroBase],
          ).createShader(rect),
      )
      ..drawRect(
        rect,
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(0.75, -0.2),
            radius: 0.9,
            colors: [design.heroGlow.withValues(alpha: 0.35), design.heroGlow.withValues(alpha: 0)],
          ).createShader(rect),
      );
    _paintMotif(canvas, size);
  }

  /// Schräge Streifen links in der Akzentfarbe (Startnummer, Trikot).
  void _paintStripes(Canvas canvas, Size size) {
    const slant = 0.55;
    final widths = [22.0, 9.0, 4.0];
    final alphas = [0.85, 0.55, 0.3];
    var x = -60.0;
    for (var i = 0; i < widths.length; i++) {
      final w = widths[i];
      final path = Path()
        ..moveTo(x + size.height * slant, 0)
        ..lineTo(x + size.height * slant + w, 0)
        ..lineTo(x + w, size.height)
        ..lineTo(x, size.height)
        ..close();
      canvas.drawPath(path, Paint()..color = design.accent.withValues(alpha: alphas[i]));
      x += w + 10;
    }
  }

  /// Motiv je Sportart in feinen Linien hinter dem Symbol.
  void _paintMotif(Canvas canvas, Size size) {
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..color = Colors.white.withValues(alpha: 0.08);
    final accentLine = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = design.accent.withValues(alpha: 0.35);
    switch (hero) {
      case TrainingHero.swim:
        // Wellen über die ganze Breite.
        for (var row = 0; row < 7; row++) {
          final y = size.height * (0.25 + row * 0.1);
          final path = Path()..moveTo(0, y);
          for (var x = 0.0; x <= size.width; x += 8) {
            path.lineTo(x, y + math.sin(x / 28 + row) * 5);
          }
          canvas.drawPath(path, row == 3 ? accentLine : line);
        }
      case TrainingHero.bike:
        // Zwei Laufräder mit Speichen.
        for (final cx in [size.width * 0.55, size.width * 0.9]) {
          final center = Offset(cx, size.height * 0.62);
          final r = size.height * 0.3;
          canvas.drawCircle(center, r, cx > size.width * 0.6 ? accentLine : line);
          canvas.drawCircle(center, r * 0.85, line);
          for (var a = 0; a < 12; a++) {
            final angle = a * math.pi / 6;
            canvas.drawLine(center, center + Offset(math.cos(angle), math.sin(angle)) * r * 0.85, line);
          }
        }
      case TrainingHero.run:
        // Tempostreifen nach links.
        final random = math.Random(7);
        for (var i = 0; i < 16; i++) {
          final y = size.height * (0.15 + random.nextDouble() * 0.75);
          final start = size.width * (0.35 + random.nextDouble() * 0.4);
          final length = 40 + random.nextDouble() * 120;
          canvas.drawLine(Offset(start, y), Offset(start + length, y), i % 5 == 0 ? accentLine : line);
        }
      case TrainingHero.strength:
        // Hantelscheiben als Ringe.
        final center = Offset(size.width * 0.8, size.height * 0.5);
        for (var i = 0; i < 6; i++) {
          canvas.drawCircle(center, 30.0 + i * 22, i == 2 ? accentLine : line);
        }
      case TrainingHero.other:
        // Punkteraster.
        final dot = Paint()..color = Colors.white.withValues(alpha: 0.1);
        for (var x = size.width * 0.4; x < size.width; x += 18) {
          for (var y = 16.0; y < size.height; y += 18) {
            canvas.drawCircle(Offset(x, y), 1.4, dot);
          }
        }
      case TrainingHero.rest:
        // Sterne und ein Mondbogen.
        final random = math.Random(3);
        final star = Paint()..color = Colors.white.withValues(alpha: 0.35);
        for (var i = 0; i < 28; i++) {
          canvas.drawCircle(
            Offset(size.width * (0.35 + random.nextDouble() * 0.65), size.height * random.nextDouble() * 0.8),
            random.nextDouble() * 1.4 + 0.4,
            star,
          );
        }
        canvas.drawArc(
          Rect.fromCircle(center: Offset(size.width * 0.82, size.height * 0.35), radius: 40),
          -math.pi * 0.2,
          math.pi * 1.2,
          false,
          accentLine,
        );
    }
  }

  @override
  bool shouldRepaint(_HeroPainter old) => old.hero != hero || old.design != design || old.layer != layer;
}
