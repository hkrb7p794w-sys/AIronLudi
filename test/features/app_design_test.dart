// Designs zur Auswahl: Schlicht (bisher), Athletisch und Ausdauer mit Kopfbild zum Training des Tages.
import 'dart:io';
import 'dart:math' as math;

import 'package:aironludi/app/theme.dart';
import 'package:aironludi/data/settings/appearance.dart';
import 'package:aironludi/data/settings/preferences.dart';
import 'package:aironludi/features/settings/settings_sections.dart';
import 'package:aironludi/ui/design_theme.dart';
import 'package:aironludi/ui/large_title.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:aironludi/ui/training_hero.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../app_test.dart' show app;

/// Kontrast nach WCAG zwischen zwei deckenden Farben.
double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

void main() {
  testWidgets('Schlicht bleibt wie bisher: großer Titel ohne Kopfbild', (tester) async {
    await tester.pumpWidget(await tester.runAsync(() => app(onboarded: true)) as Widget);
    await tester.pumpAndSettle();
    expect(find.byType(TrainingHeroHeader), findsNothing);
    expect(find.byType(LargeTitleHeader), findsOneWidget);
  });

  testWidgets('Athletisch: dunkel, roter Akzent und Kopfbild auf „Heute“', (tester) async {
    await tester.pumpWidget(await tester.runAsync(() => app(onboarded: true)) as Widget);
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(tester.element(find.byType(LiquidTabBar)));
    await tester.runAsync(() => container.read(appDesignProvider.notifier).select(AppDesign.athletic));
    await tester.pumpAndSettle();

    final context = tester.element(find.byType(LiquidTabBar));
    expect(Theme.of(context).brightness, Brightness.dark);
    expect(Theme.of(context).colorScheme.primary, DesignTheme.athletic.accent);
    expect(find.byType(TrainingHeroHeader), findsOneWidget);
    expect(find.text('HEUTE'), findsOneWidget);
    expect(container.read(preferencesProvider).getString(AppDesign.storageKey), 'athletic');
  });

  testWidgets('Einstellungen: Design wählen, Darstellung ist dann fest dunkel', (tester) async {
    await tester.pumpWidget(await tester.runAsync(() => app(onboarded: true)) as Widget);
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(tester.element(find.byType(LiquidTabBar)));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const Scaffold(body: SingleChildScrollView(child: AppearanceSettingsSection())),
        ),
      ),
    );
    expect(find.text('Schlicht'), findsOneWidget);
    await tester.tap(find.text('Ausdauer'));
    await tester.pumpAndSettle();
    expect(container.read(appDesignProvider), AppDesign.endurance);
    expect(find.textContaining('ist immer dunkel'), findsOneWidget);
    final segmented = tester.widget<SegmentedButton<AppAppearance>>(find.byType(SegmentedButton<AppAppearance>));
    expect(segmented.onSelectionChanged, isNull);
  });

  test('Akzentfarben der sportlichen Designs: ≥ 4,5 : 1 auf Glas und mit weißer Schrift', () {
    for (final design in [DesignTheme.athletic, DesignTheme.endurance]) {
      final glass = Color.alphaBlend(design.liquid.glassFill, design.liquid.base);
      expect(_contrast(design.accent, glass), greaterThanOrEqualTo(4.5), reason: '${design.design} Akzent');
      expect(_contrast(design.accentFill, Colors.white), greaterThanOrEqualTo(4.5), reason: '${design.design} Knopf');
      final tinted = Color.alphaBlend(design.accent.withValues(alpha: 0.15), glass);
      expect(_contrast(design.accentText, tinted), greaterThanOrEqualTo(4.5), reason: '${design.design} getönt');
    }
  });

  test('jedes Motiv hat ein Foto in assets/hero', () {
    for (final hero in TrainingHero.values) {
      expect(File('assets/hero/${hero.name}.jpg').existsSync(), isTrue, reason: hero.name);
    }
  });

  for (final hero in TrainingHero.values) {
    testWidgets('Kopfbild „${hero.title}“ bei großer Schrift ohne Überlauf', (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(AppDesign.athletic),
          home: MediaQuery(
            data: const MediaQueryData(size: Size(320, 640), textScaler: TextScaler.linear(2)),
            child: Scaffold(
              body: ListView(children: [TrainingHeroHeader(hero: hero)]),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.bySemanticsLabel('Heute, ${hero.title}'), findsOneWidget);
    });
  }

  testWidgets('Kopfbild wächst auf Tablets mit, damit den Motiven nicht der Kopf fehlt', (tester) async {
    for (final (width, height) in [(393.0, 220.0), (840.0, 340.0)]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(AppDesign.athletic),
          home: MediaQuery(
            data: MediaQueryData(size: Size(width, 800)),
            child: const Scaffold(
              body: Column(children: [TrainingHeroHeader(hero: TrainingHero.run)]),
            ),
          ),
        ),
      );
      expect(tester.getSize(find.byType(TrainingHeroHeader)).height, height);
    }
  });
}
