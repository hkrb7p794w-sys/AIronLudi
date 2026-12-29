import 'package:coach_core/coach_core.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../ui/design_theme.dart';
import '../ui/liquid.dart';

/// iOS-Systemfarben wie in der Swift-App (UIKit-Standard, ohne eigene Akzentfarbe → `systemBlue`).
/// Quelle: Apple Human Interface Guidelines, „Color“ (Systemfarben und Hintergründe für gruppierte Listen).
@immutable
final class IOSColors {
  const IOSColors._({
    required this.accent,
    required this.groupedBackground,
    required this.secondaryGroupedBackground,
    required this.tertiaryGroupedBackground,
    required this.label,
    required this.secondaryLabel,
    required this.tertiaryLabel,
    required this.separator,
    required this.opaqueSeparator,
    required this.fill,
    required this.tabBar,
    required this.red,
    required this.green,
    required this.orange,
  });

  final Color accent;

  /// Hintergrund von Listen und Formularen (`systemGroupedBackground`).
  final Color groupedBackground;

  /// Zeilen und Karten auf dem Hintergrund (`secondarySystemGroupedBackground`).
  final Color secondaryGroupedBackground;

  /// Flächen in Karten (`tertiarySystemGroupedBackground`).
  final Color tertiaryGroupedBackground;
  final Color label;
  final Color secondaryLabel;
  final Color tertiaryLabel;
  final Color separator;
  final Color opaqueSeparator;

  /// Füllung für Felder und Marken (`tertiarySystemFill`, deckend auf dem Hintergrund).
  final Color fill;
  final Color tabBar;
  final Color red;
  final Color green;
  final Color orange;

  static const light = IOSColors._(
    // Etwas dunkler als systemBlue (#007AFF), damit Link-Text auf dem hellen Glas 4,5 : 1 erreicht.
    accent: Color(0xFF0066D6),
    groupedBackground: Color(0xFFF2F2F7),
    secondaryGroupedBackground: Color(0xFFFFFFFF),
    tertiaryGroupedBackground: Color(0xFFF2F2F7),
    label: Color(0xFF000000),
    secondaryLabel: Color(0x993C3C43),
    tertiaryLabel: Color(0x4D3C3C43),
    separator: Color(0x4A3C3C43),
    opaqueSeparator: Color(0xFFC6C6C8),
    fill: Color(0xFFE3E3E8),
    tabBar: Color(0xF0F9F9F9),
    // Wie `AppColors.light.alert`: kontrastreiches Systemrot, damit roter Text 4,5 : 1 erreicht.
    red: Color(0xFFD70015),
    green: Color(0xFF34C759),
    orange: Color(0xFFFF9500),
  );

  static const dark = IOSColors._(
    accent: Color(0xFF1A8CFF),
    groupedBackground: Color(0xFF000000),
    secondaryGroupedBackground: Color(0xFF1C1C1E),
    tertiaryGroupedBackground: Color(0xFF2C2C2E),
    label: Color(0xFFFFFFFF),
    secondaryLabel: Color(0x99EBEBF5),
    tertiaryLabel: Color(0x4DEBEBF5),
    separator: Color(0x99545458),
    opaqueSeparator: Color(0xFF38383A),
    fill: Color(0xFF2C2C2E),
    tabBar: Color(0xF0161616),
    red: Color(0xFFFF453A),
    green: Color(0xFF30D158),
    orange: Color(0xFFFF9F0A),
  );

  static IOSColors of(BuildContext context) => Theme.of(context).brightness == Brightness.dark ? dark : light;

  /// Gleiche Farben mit eigenem Akzent (sportliche Designs).
  IOSColors withAccent(Color accent) => IOSColors._(
    accent: accent,
    groupedBackground: groupedBackground,
    secondaryGroupedBackground: secondaryGroupedBackground,
    tertiaryGroupedBackground: tertiaryGroupedBackground,
    label: label,
    secondaryLabel: secondaryLabel,
    tertiaryLabel: tertiaryLabel,
    separator: separator,
    opaqueSeparator: opaqueSeparator,
    fill: fill,
    tabBar: tabBar,
    red: red,
    green: green,
    orange: orange,
  );
}

/// Designsystem der App: „Clean Liquid Design“ (docs/decisions.md, 18.11.2026) – transluzente Glasflächen mit
/// Lichtkante über einem ruhigen Hintergrund mit weichen Lichtflecken, große Radien, Pillen-Knöpfe, iOS-Schriftgrößen,
/// Akzent `systemBlue`, keine Material-Wellen. Werte für Radien, Bewegung und Glas: `lib/ui/liquid.dart`.
abstract final class AppTheme {
  /// Helles Theme; sportliche Designs sind immer dunkel und liefern hier dasselbe wie [dark].
  static ThemeData light([AppDesign design = AppDesign.clean]) =>
      _theme(design.isSporty ? Brightness.dark : Brightness.light, design);

  static ThemeData dark([AppDesign design = AppDesign.clean]) => _theme(Brightness.dark, design);

  static ThemeData _theme(Brightness brightness, AppDesign design) {
    final designTheme = DesignTheme.forDesign(design);
    final sporty = design.isSporty;
    final systemColors = brightness == Brightness.dark ? IOSColors.dark : IOSColors.light;
    final ios = sporty ? systemColors.withAccent(designTheme.accent) : systemColors;
    final liquid = sporty ? designTheme.liquid : (brightness == Brightness.dark ? LiquidTheme.dark : LiquidTheme.light);
    final dark = brightness == Brightness.dark;
    // Deckende Fläche für Menüs und Dialoge (ohne eigene Unschärfe), leicht kühl getönt wie das Glas.
    final floating = dark ? const Color(0xF21A1E28) : const Color(0xF7FAFBFD);
    final scheme = ColorScheme(
      brightness: brightness,
      primary: ios.accent,
      onPrimary: Colors.white,
      primaryContainer: ios.accent.withValues(alpha: 0.15),
      // Text auf getönten Flächen (z. B. „+250 ml“, gewählter Reiter): hell dunkler, dunkel heller als der Akzent
      // (Apples Blau für erhöhten Kontrast), sonst < 4,5 : 1 (dunkel vorher 3,7 : 1, `accessibility_dark_test.dart`).
      onPrimaryContainer: sporty ? designTheme.accentText : (dark ? const Color(0xFF409CFF) : const Color(0xFF00509E)),
      secondary: ios.accent,
      onSecondary: Colors.white,
      secondaryContainer: ios.accent.withValues(alpha: 0.18),
      onSecondaryContainer: sporty
          ? designTheme.accentText
          : (dark ? const Color(0xFF409CFF) : const Color(0xFF00509E)),
      tertiary: ios.green,
      onTertiary: Colors.white,
      error: ios.red,
      onError: Colors.white,
      errorContainer: ios.red.withValues(alpha: 0.15),
      onErrorContainer: ios.red,
      surface: liquid.base,
      onSurface: ios.label,
      // Nebentexte: iOS-„secondaryLabel“ (60 % Deckkraft) erreicht auf dem hellen Glas nur ~3,3 : 1. 78 % ergeben
      // ≥ 4,5 : 1 auch direkt auf den getönten Lichtflecken des Hintergrunds (74 % lagen dort knapp darunter). Im
      // Dunkeln reicht der iOS-Wert.
      onSurfaceVariant: dark ? ios.secondaryLabel : const Color(0xC73C3C43),
      surfaceContainerLowest: liquid.glassFill,
      surfaceContainerLow: liquid.glassFill,
      surfaceContainer: liquid.glassFill,
      surfaceContainerHigh: floating,
      // Füllung für Felder, Spuren und Marken: transluzent, damit das Glas durchscheint.
      surfaceContainerHighest: dark ? const Color(0x24FFFFFF) : const Color(0x143C4B66),
      surfaceTint: Colors.transparent,
      outline: dark ? const Color(0x40FFFFFF) : const Color(0x333C4B66),
      outlineVariant: dark ? const Color(0x1FFFFFFF) : const Color(0x1F3C4B66),
      shadow: Colors.black,
      scrim: Colors.black,
      inverseSurface: brightness == Brightness.dark ? Colors.white : const Color(0xFF1C1C1E),
      onInverseSurface: brightness == Brightness.dark ? Colors.black : Colors.white,
      inversePrimary: ios.accent,
    );
    // Textknöpfe und Symbole stehen oft direkt auf dem Hintergrund, etwa in der Navigationsleiste: Auf den
    // Lichtflecken oben erreicht der Akzent nur 4,1 : 1 (hell) bzw. 3,7 : 1 (dunkel), dieser Ton mindestens 4,7 : 1.
    // Die sportlichen Akzente genügen dort selbst.
    final action = sporty ? ios.accent : scheme.onPrimaryContainer;
    final base = ThemeData(colorScheme: scheme, brightness: brightness, useMaterial3: true);
    final text = _textTheme(base.textTheme, ios, sporty: sporty);
    final cardShape = RoundedRectangleBorder(
      borderRadius: LiquidRadii.cardAll,
      side: BorderSide(color: liquid.edgeTop.withValues(alpha: liquid.edgeTop.a * 0.6), width: 1),
    );
    const buttonShape = StadiumBorder();
    // Knöpfe leuchten beim Drücken sanft auf statt Tintenwellen.
    final pressGlow = WidgetStateProperty.resolveWith<Color?>(
      (states) => states.contains(WidgetState.pressed) ? Colors.white.withValues(alpha: dark ? 0.12 : 0.22) : null,
    );
    // Schriftfamilie aus dem Theme: ohne sie fällt der Knopftext auf die Standardschrift der Engine zurück.
    final buttonText = TextStyle(
      fontFamily: text.labelLarge?.fontFamily,
      fontFamilyFallback: text.labelLarge?.fontFamilyFallback,
      fontSize: 17,
      fontWeight: FontWeight.w600,
      letterSpacing: -0.4,
    );
    final plainButtonText = buttonText.copyWith(fontWeight: FontWeight.w400);
    return base.copyWith(
      extensions: [liquid, designTheme],
      // Seiten sind durchsichtig: den Hintergrund mit Lichtflecken malt der Seitenübergang (LiquidBackground).
      scaffoldBackgroundColor: Colors.transparent,
      canvasColor: liquid.base,
      textTheme: text,
      // Keine Tintenwellen: Tippen hebt nur leicht hervor, wie bei iOS.
      splashFactory: NoSplash.splashFactory,
      splashColor: Colors.transparent,
      highlightColor: ios.label.withValues(alpha: dark ? 0.08 : 0.05),
      hoverColor: Colors.transparent,
      dividerColor: liquid.track,
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: LiquidPageTransitionsBuilder(),
          TargetPlatform.iOS: LiquidPageTransitionsBuilder(),
          TargetPlatform.linux: LiquidPageTransitionsBuilder(),
          TargetPlatform.macOS: LiquidPageTransitionsBuilder(),
          TargetPlatform.windows: LiquidPageTransitionsBuilder(),
          TargetPlatform.fuchsia: LiquidPageTransitionsBuilder(),
        },
      ),
      cupertinoOverrideTheme: CupertinoThemeData(
        brightness: brightness,
        primaryColor: ios.accent,
        scaffoldBackgroundColor: liquid.base,
        barBackgroundColor: liquid.glassFillStrong,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        foregroundColor: action,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        iconTheme: IconThemeData(color: action),
        actionsIconTheme: IconThemeData(color: action),
        titleTextStyle: text.titleMedium?.copyWith(color: ios.label, fontWeight: FontWeight.w600),
      ),
      cardTheme: CardThemeData(
        color: liquid.glassFill,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shadowColor: Colors.transparent,
        shape: cardShape,
        margin: const EdgeInsets.symmetric(horizontal: LiquidSpacing.page, vertical: 8),
      ),
      listTileTheme: ListTileThemeData(
        tileColor: Colors.transparent,
        iconColor: ios.accent,
        titleTextStyle: text.bodyLarge,
        subtitleTextStyle: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
        leadingAndTrailingTextStyle: text.bodyLarge?.copyWith(color: scheme.onSurfaceVariant),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16),
        minTileHeight: 44,
        minVerticalPadding: 10,
        horizontalTitleGap: 14,
        minLeadingWidth: 28,
      ),
      dividerTheme: DividerThemeData(color: liquid.track, thickness: 0.5, space: 0.5),
      iconTheme: IconThemeData(color: ios.accent),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          // Weiß auf dem dunklen Akzent (#1A8CFF) ergibt nur 3,4 : 1; das Blau des hellen Modus 5,4 : 1. Als Textfarbe
          // bleibt der helle Akzent, auf Schwarz liest er sich besser (`accessibility_pulse_test.dart`, iPhoneDark).
          backgroundColor: sporty ? designTheme.accentFill : (dark ? IOSColors.light.accent : null),
          shape: buttonShape,
          textStyle: buttonText,
          minimumSize: const Size(44, 50),
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
          elevation: 0,
        ).copyWith(overlayColor: pressGlow, backgroundBuilder: _sheen),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          shape: buttonShape,
          textStyle: buttonText,
          backgroundColor: ios.accent.withValues(alpha: 0.15),
          // Auf der getönten Fläche dunkler als der Akzent (4,5 : 1), wie `onPrimaryContainer`.
          foregroundColor: scheme.onPrimaryContainer,
          elevation: 0,
          shadowColor: Colors.transparent,
          minimumSize: const Size(44, 44),
        ).copyWith(overlayColor: pressGlow),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        // SwiftUI `.bordered`: getönte Fläche statt Rahmen.
        style: OutlinedButton.styleFrom(
          shape: buttonShape,
          textStyle: plainButtonText,
          backgroundColor: ios.accent.withValues(alpha: 0.15),
          foregroundColor: scheme.onPrimaryContainer,
          side: BorderSide.none,
          minimumSize: const Size(44, 44),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
        ).copyWith(overlayColor: pressGlow),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(textStyle: plainButtonText, foregroundColor: action),
      ),
      iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(foregroundColor: action)),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: sporty ? designTheme.accentFill : ios.accent,
        foregroundColor: Colors.white,
        elevation: 0,
        focusElevation: 0,
        hoverElevation: 0,
        highlightElevation: 0,
        shape: const StadiumBorder(),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: dark ? const Color(0x1AFFFFFF) : const Color(0x99FFFFFF),
        selectedColor: ios.accent.withValues(alpha: dark ? 0.32 : 0.2),
        side: WidgetStateBorderSide.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? BorderSide(color: ios.accent, width: 1.5, strokeAlign: BorderSide.strokeAlignOutside)
              : BorderSide.none,
        ),
        shape: const StadiumBorder(),
        labelStyle: text.bodyMedium,
        showCheckmark: false,
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        // Wie `Picker(.segmented)`: graue Leiste, gewähltes Segment hell abgesetzt.
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? (dark ? const Color(0x47FFFFFF) : Colors.white)
                : liquid.segmentTrack,
          ),
          foregroundColor: WidgetStatePropertyAll(ios.label),
          side: WidgetStatePropertyAll(BorderSide(color: dark ? const Color(0x2EFFFFFF) : const Color(0x523C4B66))),
          shape: const WidgetStatePropertyAll(StadiumBorder()),
          animationDuration: LiquidMotion.medium,
          textStyle: WidgetStatePropertyAll(text.bodyMedium?.copyWith(fontWeight: FontWeight.w500)),
          visualDensity: const VisualDensity(horizontal: -2, vertical: -1),
          // Tap-Fläche mindestens 44 pt (iOS-Richtlinie); kompakt war sie 40 pt hoch.
          minimumSize: const WidgetStatePropertyAll(Size(0, 44)),
        ),
      ),
      switchTheme: SwitchThemeData(
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? ios.green
              : (dark ? const Color(0x33FFFFFF) : const Color(0x293C4B66)),
        ),
        thumbColor: const WidgetStatePropertyAll(Colors.white),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
      checkboxTheme: CheckboxThemeData(
        shape: const CircleBorder(),
        fillColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? ios.accent : Colors.transparent,
        ),
        side: BorderSide(color: ios.tertiaryLabel, width: 1.5),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: ios.accent,
        linearTrackColor: liquid.track,
        circularTrackColor: Colors.transparent,
        linearMinHeight: 6,
        borderRadius: const BorderRadius.all(Radius.circular(3)),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: ios.accent,
        inactiveTrackColor: liquid.track,
        thumbColor: Colors.white,
        trackHeight: 4,
        overlayColor: Colors.transparent,
      ),
      inputDecorationTheme: InputDecorationTheme(
        border: InputBorder.none,
        hintStyle: TextStyle(color: dark ? ios.secondaryLabel.withValues(alpha: 0.68) : scheme.onSurfaceVariant),
        labelStyle: TextStyle(color: scheme.onSurfaceVariant),
        floatingLabelStyle: TextStyle(color: scheme.onSurfaceVariant),
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: ios.accent,
        selectionColor: ios.accent.withValues(alpha: 0.3),
        selectionHandleColor: ios.accent,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: floating,
        surfaceTintColor: Colors.transparent,
        barrierColor: Colors.black.withValues(alpha: dark ? 0.45 : 0.22),
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.all(Radius.circular(LiquidRadii.sheet)),
          side: BorderSide(color: liquid.edgeTop.withValues(alpha: liquid.edgeTop.a * 0.5)),
        ),
        titleTextStyle: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
        contentTextStyle: text.bodyMedium,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: floating,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: ios.tertiaryLabel,
        dragHandleSize: const Size(36, 5),
        modalBarrierColor: Colors.black.withValues(alpha: dark ? 0.45 : 0.2),
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(LiquidRadii.sheet)),
          side: BorderSide(color: liquid.edgeTop.withValues(alpha: liquid.edgeTop.a * 0.5)),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: floating,
        surfaceTintColor: Colors.transparent,
        elevation: 6,
        shadowColor: liquid.shadow,
        shape: const RoundedRectangleBorder(borderRadius: LiquidRadii.innerAll),
        textStyle: text.bodyLarge,
      ),
      menuTheme: MenuThemeData(
        style: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(floating),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
          shape: const WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: LiquidRadii.innerAll)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: dark ? const Color(0xF22A2F3A) : const Color(0xF21C1F27),
        contentTextStyle: text.bodyMedium?.copyWith(color: Colors.white),
        // Die Leiste ist in beiden Modi dunkel: Aktionen („Rückgängig“) in hellem Blau, sonst nur 2,7 : 1.
        actionTextColor: const Color(0xFF7CC4FF),
        elevation: 0,
        shape: const RoundedRectangleBorder(borderRadius: LiquidRadii.innerAll),
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: ios.accent,
        unselectedLabelColor: ios.secondaryLabel,
        indicatorColor: ios.accent,
        indicatorSize: TabBarIndicatorSize.label,
        dividerColor: Colors.transparent,
      ),
      badgeTheme: BadgeThemeData(backgroundColor: ios.red, textColor: Colors.white),
      expansionTileTheme: ExpansionTileThemeData(
        iconColor: ios.tertiaryLabel,
        collapsedIconColor: ios.tertiaryLabel,
        shape: const Border(),
        collapsedShape: const Border(),
      ),
    );
  }

  /// Glanz auf gefüllten Knöpfen: oben ein Hauch Weiß, wie Licht auf einer gewölbten Fläche, in der Form des Knopfs.
  /// `FilledButton` schneidet von sich aus nicht zu (`clipBehavior: Clip.none`), der Glanz stünde sonst über die Ecken.
  static Widget _sheen(BuildContext context, Set<WidgetState> states, Widget? child) => Builder(
    builder: (context) => DecoratedBox(
      decoration: ShapeDecoration(
        shape: context.findAncestorWidgetOfExactType<Material>()?.shape ?? const RoundedRectangleBorder(),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: states.contains(WidgetState.disabled) ? 0 : 0.22),
            Colors.white.withValues(alpha: 0),
          ],
          stops: const [0, 0.6],
        ),
      ),
      child: child,
    ),
  );

  /// Schriftgrößen von iOS (Dynamic Type „Groß“): Fließtext 17, Unterzeile 15, Fußnote 13, Beschriftung 12.
  /// Sportliche Designs setzen die großen Titel schwerer und kursiv (wie Startnummern und Trikots).
  static TextTheme _textTheme(TextTheme base, IOSColors ios, {bool sporty = false}) {
    TextStyle? style(TextStyle? from, double size, FontWeight weight, double spacing) =>
        from?.copyWith(fontSize: size, fontWeight: weight, letterSpacing: spacing, height: 1.25, color: ios.label);
    return base.copyWith(
      // Große Zahlen und Titel eng gesetzt wie SF Pro Display.
      displayLarge: style(base.displayLarge, 48, FontWeight.w700, -1.2),
      displayMedium: style(base.displayMedium, 40, FontWeight.w700, -1),
      displaySmall: style(base.displaySmall, 34, FontWeight.w700, -0.8),
      headlineLarge: sporty
          ? style(base.headlineLarge, 34, FontWeight.w900, 0.4)?.copyWith(fontStyle: FontStyle.italic)
          : style(base.headlineLarge, 34, FontWeight.w700, -0.6),
      headlineMedium: style(base.headlineMedium, 28, FontWeight.w700, -0.5),
      headlineSmall: style(base.headlineSmall, 22, FontWeight.w700, -0.3),
      titleLarge: style(base.titleLarge, 20, FontWeight.w600, -0.4),
      titleMedium: style(base.titleMedium, 17, FontWeight.w600, -0.4),
      titleSmall: style(base.titleSmall, 15, FontWeight.w600, -0.2),
      bodyLarge: style(base.bodyLarge, 17, FontWeight.w400, -0.4),
      bodyMedium: style(base.bodyMedium, 15, FontWeight.w400, -0.2),
      bodySmall: style(base.bodySmall, 13, FontWeight.w400, -0.1),
      labelLarge: style(base.labelLarge, 15, FontWeight.w500, -0.2),
      labelMedium: style(base.labelMedium, 13, FontWeight.w500, -0.1),
      labelSmall: style(base.labelSmall, 12, FontWeight.w500, 0),
    );
  }
}
