import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';

import 'liquid.dart';

/// Farben des gewählten Designs (`AppDesign`) als Theme-Erweiterung. „Schlicht“ nutzt die iOS-Farben aus
/// `lib/app/theme.dart`; die sportlichen Designs sind immer dunkel und bringen Akzent, Hintergrund und Kopfbild mit
/// (docs/decisions.md, „Designs zur Auswahl“).
@immutable
class DesignTheme extends ThemeExtension<DesignTheme> {
  const DesignTheme({
    required this.design,
    required this.accent,
    required this.accentFill,
    required this.accentText,
    required this.heroBase,
    required this.heroGlow,
  });

  final AppDesign design;

  /// Akzent für Symbole, Links und gewählte Reiter (≥ 4,5 : 1 auf dem dunklen Glas).
  final Color accent;

  /// Fläche gefüllter Knöpfe mit weißer Schrift (≥ 4,5 : 1 mit Weiß).
  final Color accentFill;

  /// Text auf getönten Flächen (Akzent mit 15 % Deckkraft).
  final Color accentText;

  /// Grundton und Leuchten des Kopfbilds auf „Heute“.
  final Color heroBase;
  final Color heroGlow;

  bool get isSporty => design.isSporty;

  static const clean = DesignTheme(
    design: AppDesign.clean,
    accent: Color(0xFF1A8CFF),
    accentFill: Color(0xFF0066D6),
    accentText: Color(0xFF409CFF),
    heroBase: Color(0xFF070A12),
    heroGlow: Color(0xFF2C6BFF),
  );

  static const athletic = DesignTheme(
    design: AppDesign.athletic,
    // Helles Signalrot: 6,5 : 1 auf Schwarz, 5,5 : 1 auf dem Kartenglas.
    accent: Color(0xFFFF5A5F),
    // Tiefes Rot für Knöpfe: 5,9 : 1 mit weißer Schrift.
    accentFill: Color(0xFFC8102E),
    accentText: Color(0xFFFF8589),
    heroBase: Color(0xFF0B0B0D),
    heroGlow: Color(0xFFE0101E),
  );

  static const endurance = DesignTheme(
    design: AppDesign.endurance,
    accent: Color(0xFFFF9F0A),
    // Gebranntes Orange für Knöpfe: 5,0 : 1 mit weißer Schrift.
    accentFill: Color(0xFFC04A00),
    accentText: Color(0xFFFFB84D),
    heroBase: Color(0xFF0D0A07),
    heroGlow: Color(0xFFFF7A00),
  );

  static DesignTheme forDesign(AppDesign design) => switch (design) {
    AppDesign.clean => clean,
    AppDesign.athletic => athletic,
    AppDesign.endurance => endurance,
  };

  static DesignTheme of(BuildContext context) => Theme.of(context).extension<DesignTheme>() ?? clean;

  /// Hintergrund der sportlichen Designs: fast schwarz mit gedämpftem Leuchten in der Akzentfarbe.
  LiquidTheme get liquid => LiquidTheme(
    brightness: Brightness.dark,
    base: Color.lerp(heroBase, const Color(0xFF000000), 0.1)!,
    baseEnd: const Color(0xFF040404),
    glows: [
      LiquidGlow(heroGlow.withValues(alpha: 0.28), const Alignment(-1.1, -1.0), 0.9),
      LiquidGlow(heroGlow.withValues(alpha: 0.14), const Alignment(1.2, -0.2), 0.8),
      LiquidGlow(heroGlow.withValues(alpha: 0.08), const Alignment(-0.6, 0.9), 0.9),
    ],
    glassFill: const Color(0xF217171A),
    glassFillStrong: const Color(0xD9111113),
    edgeTop: const Color(0x33FFFFFF),
    edgeBottom: const Color(0x08FFFFFF),
    shadow: const Color(0x66000000),
    track: const Color(0x33FFFFFF),
    blurSigma: 28,
  );

  @override
  DesignTheme copyWith() => this;

  @override
  DesignTheme lerp(DesignTheme? other, double t) => other == null || t < 0.5 ? this : other;
}
