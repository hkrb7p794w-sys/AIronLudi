import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'liquid.dart';

// Designsystem-Tokens (Roast 24.11.2026, docs/roast/design-konzept.md Abschnitt 3). In `lib/features` keine rohen
// Farben (`Colors.*`, `Color(0x…)`) und keine festen Schriftgrößen (`fontSize:`) mehr, sondern diese Rollen. Abstände:
// `LiquidSpacing`, Radien: `LiquidRadii` (lib/ui/liquid.dart). Ein Test (test/ui/ui_tokens_test.dart) achtet darauf,
// dass der Bestand an Rohwerten nur schrumpft.

/// Farben mit Bedeutung. Rot heißt „handeln“, Grün „gut“, Orange „eingeschränkt/Hinweis“, Akzent „Interaktion“.
/// Werte wie die iOS-Systemfarben, hell und dunkel.
@immutable
final class AppColors {
  const AppColors._({
    required this.good,
    required this.caution,
    required this.alert,
    required this.info,
    required this.goodText,
    required this.cautionText,
    required this.alertText,
  });

  /// Gut, erledigt, im Zielbereich.
  final Color good;

  /// Eingeschränkt, Hinweis, Aufmerksamkeit.
  final Color caution;

  /// Handeln: Pause, Fehler, Löschen, über dem Limit.
  final Color alert;

  /// Neutral hervorgehoben, Information (= Akzent).
  final Color info;

  final Color goodText;
  final Color cautionText;
  final Color alertText;

  /// Fläche für Knöpfe mit weißer Schrift in der Bedeutung von [good] („Satz erledigt“): Das Ampelgrün erreicht mit
  /// Weiß nur 2,0–2,2 : 1, dieses dunklere Grün 5,3 : 1 – hell wie dunkel (`accessibility_data_test.dart`).
  Color get goodFill => const Color(0xFF1E7B34);

  /// Fläche für Knöpfe und Zähler mit weißer Schrift in der Bedeutung von [alert] („Löschen“): das kontrastreiche
  /// Systemrot (5,4 : 1); das dunkle Ampelrot erreicht mit Weiß nur 3,4 : 1.
  Color get alertFill => const Color(0xFFD70015);

  static const light = AppColors._(
    good: Color(0xFF34C759),
    caution: Color(0xFFFF9500),
    // Kontrastreiches Systemrot (iOS „Kontrast erhöhen“): #FF3B30 erreicht auf Weiß nur ~3,5 : 1, als Text zu wenig.
    alert: Color(0xFFD70015),
    info: Color(0xFF007AFF),
    goodText: Color(0xFF1E7B34),
    cautionText: Color(0xFFA84B00),
    alertText: Color(0xFFC00012),
  );

  static const dark = AppColors._(
    good: Color(0xFF30D158),
    caution: Color(0xFFFF9F0A),
    alert: Color(0xFFFF453A),
    info: Color(0xFF1A8CFF),
    goodText: Color(0xFF30D158),
    cautionText: Color(0xFFFF9F0A),
    alertText: Color(0xFFFF7A72),
  );

  static AppColors of(BuildContext context) => Theme.of(context).brightness == Brightness.dark ? dark : light;

  /// Nebeninformation (Fußtexte, Unterzeilen) mit ausreichendem Kontrast.
  static Color muted(BuildContext context) => Theme.of(context).colorScheme.onSurfaceVariant;

  static const double badgeTint = 0.15;

  static Color textOn(BuildContext context, Color color) {
    final roles = of(context);
    if (color == roles.good) return roles.goodText;
    if (color == roles.caution) return roles.cautionText;
    if (color == roles.alert) return roles.alertText;
    final liquid = LiquidTheme.of(context);
    final card = Color.alphaBlend(liquid.glassFill, liquid.base);
    return _readable(
      color,
      on: [
        card,
        Color.alphaBlend(color.withValues(alpha: badgeTint), card),
      ],
    );
  }

  static Color _readable(Color color, {required List<Color> on}) {
    bool readable(Color text) => on.every((ground) => contrast(Color.alphaBlend(text, ground), ground) >= 4.6);
    if (readable(color)) return color;
    final towardsWhite = on.first.computeLuminance() < 0.18;
    final opaque = HSLColor.fromColor(color.withValues(alpha: 1));
    for (var step = 0.01; step < 1; step += 0.01) {
      final lightness = opaque.lightness + (towardsWhite ? step : -step);
      final shade = opaque.withLightness(lightness.clamp(0, 1)).toColor();
      if (readable(shade)) return shade;
    }
    return towardsWhite ? Colors.white : Colors.black;
  }

  static double contrast(Color a, Color b) {
    final first = a.computeLuminance(), second = b.computeLuminance();
    return (math.max(first, second) + 0.05) / (math.min(first, second) + 0.05);
  }
}

/// Stil für `FilledButton.tonal` (getönte Fläche, Akzent als Schrift). Die Farben stehen ausdrücklich darin, weil das
/// Theme gefüllte Knöpfe im Dunkelmodus dunkler füllt (weiße Schrift auf #1A8CFF ergäbe nur 3,4 : 1) und tonale
/// Knöpfe dieselbe Vorgabe erben. [style] ergänzt eigene Maße; `test/ui/tonal_button_test.dart` achtet darauf.
ButtonStyle tonalButtonStyle(BuildContext context, [ButtonStyle? style]) {
  final scheme = Theme.of(context).colorScheme;
  final colors = FilledButton.styleFrom(
    backgroundColor: scheme.secondaryContainer,
    foregroundColor: scheme.onSecondaryContainer,
  );
  return style?.merge(colors) ?? colors;
}

/// Textrollen (iOS-Größen bei Dynamic Type „Groß“). Alle skalieren mit der Systemschrift; nichts unter 12 pt.
abstract final class AppText {
  static TextTheme _t(BuildContext context) => Theme.of(context).textTheme;

  /// 34, fett – Reiter-Titel.
  static TextStyle largeTitle(BuildContext context) => _t(context).headlineLarge!;

  /// 22, halbfett – Seitentitel, große Kennzahl.
  static TextStyle title(BuildContext context) => _t(context).headlineSmall!;

  /// 17, halbfett – Kartentitel.
  static TextStyle headline(BuildContext context) => _t(context).titleMedium!;

  /// 17 – Fließtext, Zeilen.
  static TextStyle body(BuildContext context) => _t(context).bodyLarge!;

  /// 15 – Unterzeilen.
  static TextStyle callout(BuildContext context) => _t(context).bodyMedium!;

  /// 13 – Fußtexte, Quellen.
  static TextStyle footnote(BuildContext context) => _t(context).bodySmall!;

  /// 12 – Achsen, Abzeichen; die Untergrenze.
  static TextStyle caption(BuildContext context) => _t(context).labelSmall!;
}

/// Benannte Kategorie- und Zierfarben (Sportarten, Lebensmittel-Arten, Abzeichen, Chips, Zonen). Gleiche Werte wie
/// die Material-Farben, die vorher direkt in `lib/features` standen – an einem Ort, damit sie sich gemeinsam ändern
/// lassen. Für Bewertungen (gut/eingeschränkt/handeln) gilt `AppColors`, nicht diese Palette.
abstract final class AppPalette {
  static const green = Colors.green;
  static const orange = Colors.orange;
  static const red = Colors.red;
  static const blue = Colors.blue;
  static const teal = Colors.teal;
  static const tealLight = Color(0xFF4DB6AC); // Colors.teal.shade300
  static const amber = Colors.amber;
  static const pink = Colors.pink;
  static const purple = Colors.purple;
  static const indigo = Colors.indigo;
  static const cyan = Colors.cyan;
  static const deepOrange = Colors.deepOrange;
  static const lightBlue = Colors.lightBlue;
  static const brown = Colors.brown;
  static const grey = Colors.grey;

  // Stufen der Trophäen; dunkel genug für weiße Symbole.
  static const trophyBronze = Color(0xFFA8623A);
  static const trophySilver = Color(0xFF74808F);
  static const trophyGold = Color(0xFFB98200);
  static const trophyPlatinum = Color(0xFF3A8FB0);

  /// Schrift und Symbole auf farbigen Flächen (Sport-Symbole, Löschen-Hintergrund, gefüllte Knöpfe).
  static const onColor = Colors.white;

  // Karten: Routenvarianten, Orte, eigener Standort und Schatten der Marker (bleiben auf jeder Karte gleich).
  static const mapBlue = Color(0xFF0A84FF);
  static const mapOrange = Color(0xFFFF6B35);
  static const mapGreen = Color(0xFF30C26B);
  static const mapGrey = Color(0xFF8E8E93);
  static const mapShadow = Color(0x33000000);
  static const mapShadowStrong = Color(0x40000000);

  /// Abdunkelung hinter einem Foto (Kühlschrank-Foto).
  static const scrim = Color(0x33000000);

  // Drei Reihen in Diagrammen (Verpflegung: Kohlenhydrate, Flüssigkeit, Natrium), hell und dunkel.
  static const seriesBlueLight = Color(0xFF2A78D6);
  static const seriesBlueDark = Color(0xFF3987E5);
  static const seriesOrangeLight = Color(0xFFEB6834);
  static const seriesOrangeDark = Color(0xFFD95926);
  static const seriesGreenLight = Color(0xFF1BAF7A);
  static const seriesGreenDark = Color(0xFF199E70);

  // 3D-Figur der Kraftübungen: Körper, Kleidung und Geräte, hell und dunkel; arbeitende Muskeln in [figureEffort].
  static const figureEffort = Color(0xFFF2542D);
  static const figureBodyLight = Color(0xFFC9CED8);
  static const figureBodyDark = Color(0xFFB4BBC8);
  static const figureShortsLight = Color(0xFF6E7A90);
  static const figureShortsDark = Color(0xFF66738A);
  static const figureHairLight = Color(0xFF3C4454);
  static const figureHairDark = Color(0xFF4A5468);
  static const figureSteel = Color(0xFFA9B0BA);
  static const figureIronLight = Color(0xFF3A3F49);
  static const figureIronDark = Color(0xFF555C69);
  static const figurePadLight = Color(0xFF4C566A);
  static const figurePadDark = Color(0xFF4A5570);
  static const figureFrameLight = Color(0xFF9AA3B2);
  static const figureFrameDark = Color(0xFF6B7484);
  static const figureCableLight = Color(0xFF2E3440);
  static const figureCableDark = Color(0xFFC3C9D4);
  static const figureBall = Color(0xFF5B8DEF);
  static const figureWoodLight = Color(0xFFC9B089);
  static const figureWoodDark = Color(0xFF8E7A5B);
  static const figureShadow = Color(0xFF000000);
}
