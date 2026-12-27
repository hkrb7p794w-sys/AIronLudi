// Ernährungsziel: Richtung, Tempo oder Zieldatum, Vorschau und Sichern (Rückmeldung vom 06.12.2026: Ziel
// „Zunehmen“, aber Prognose mit Abnahme).
import 'package:aironludi/features/nutrition/nutrition_goal_screen.dart';
import 'package:aironludi/features/settings/nutrition_settings_screen.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../app_test.dart' show app;

/// Startet die App mit Körperwerten und öffnet das Ernährungsziel über die Kopfzeile des Reiters Ernährung.
Future<ProviderContainer> _openGoal(WidgetTester tester) async {
  await tester.pumpWidget(await tester.runAsync(() => app(onboarded: true)) as Widget);
  await tester.pumpAndSettle();
  final container = ProviderScope.containerOf(tester.element(find.byType(LiquidTabBar)));
  container.read(coachSettingsProvider).nutrition = NutritionSettings()
    ..weightKilograms = 85
    ..heightCentimeters = 185
    ..age = 30
    ..isFemale = false;
  await tester.tap(find.descendant(of: find.byType(LiquidTabBar), matching: find.text('Ernährung')));
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
  await tester.pumpAndSettle();
  await tester.tap(find.byTooltip('Ernährungsziel anpassen'));
  await tester.pumpAndSettle();
  // Aktivitäten für die Vorschau laden.
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
  await tester.pumpAndSettle();
  expect(find.byType(NutritionGoalScreen), findsOneWidget);
  return container;
}

void _storeTarget(ProviderContainer container, double kilograms) {
  final settings = container.read(coachSettingsProvider);
  settings.profile = settings.profile.copy()
    ..nutritionGoal = NutritionGoal.lose
    ..targets = ImprovementTargets(targetWeightKilograms: kilograms, weightPace: WeightPace.moderate);
}

Future<void> _reopen(WidgetTester tester) async {
  await tester.tap(find.byType(BackButton).last);
  await tester.pumpAndSettle();
  await tester.tap(find.byTooltip('Ernährungsziel anpassen'));
  await tester.pumpAndSettle();
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
  await tester.pumpAndSettle();
}

final _list = find.descendant(of: find.byType(NutritionGoalScreen), matching: find.byType(Scrollable)).first;

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(finder, 150, scrollable: _list);
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Zunehmen langsam: Vorschau mit Überschuss, Sichern speichert Richtung und Tempo', (tester) async {
    final container = await _openGoal(tester);
    await _tap(tester, find.text('Zunehmen'));
    await _tap(tester, find.text('Langsam'));
    final surplus = find.text('Überschuss');
    await tester.scrollUntilVisible(surplus, 150, scrollable: _list);
    expect(surplus, findsOneWidget);
    expect(find.textContaining('Etwa +'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Sichern'));
    await tester.pumpAndSettle();
    final settings = container.read(coachSettingsProvider);
    expect(settings.nutrition.goal, NutritionGoal.gain);
    expect(settings.nutrition.weeklyWeightChangePercent, 0.25);
    expect(settings.profile.nutritionGoal, NutritionGoal.gain);
    expect(settings.profile.targets.weightPace, WeightPace.slow);
    // Zurück im Reiter: Das Tagesziel liegt über dem Bedarf.
    expect(find.byType(NutritionGoalScreen), findsNothing);
    expect(find.textContaining('über deinem Bedarf'), findsOneWidget);
  });

  testWidgets('Zieldatum zu knapp: Hinweis mit realistischem Datum, das sich übernehmen lässt', (tester) async {
    final container = await _openGoal(tester);
    await _tap(tester, find.text('Abnehmen'));
    await tester.enterText(find.widgetWithText(TextField, 'optional'), '75');
    await tester.pump();
    await _tap(tester, find.text('Zieldatum'));
    await _tap(tester, find.text('8 Wochen'));
    expect(find.textContaining('Realistisch sind etwa 25 Wochen'), findsOneWidget);
    await _tap(tester, find.textContaining('Realistisches Datum übernehmen'));
    // Der Hinweis steht über der Vorschau: zurückblättern.
    final fine = find.textContaining('Passt: etwa');
    await tester.scrollUntilVisible(fine, -150, scrollable: _list);
    expect(fine, findsOneWidget);
    await _tap(tester, find.widgetWithText(FilledButton, 'Sichern'));
    final settings = container.read(coachSettingsProvider);
    expect(settings.nutrition.goal, NutritionGoal.lose);
    expect(settings.nutrition.weeklyWeightChangePercent!, closeTo(-0.5, 0.01));
    expect(settings.profile.targets.targetWeightKilograms, 75);
    expect(settings.profile.targets.targetWeightDate, CalendarDay.today().adding(25 * 7));
  });

  testWidgets('hoher Aktivitätsfaktor: Hinweis auf doppelt gezähltes Training', (tester) async {
    await _openGoal(tester);
    final more = find.byTooltip('Mehr');
    for (var step = 0; step < 3; step++) {
      await _tap(tester, more);
    }
    expect(find.textContaining('zählt das Training doppelt'), findsOneWidget);
  });

  testWidgets('Aktivitätsfaktor von der Unterseite bleibt beim Sichern erhalten', (tester) async {
    final container = await _openGoal(tester);
    await _tap(tester, find.text('Makroziele, Protein und Körperwerte'));
    final more = find.descendant(of: find.byType(NutritionSettingsScreen), matching: find.byTooltip('Mehr'));
    final list = find.descendant(of: find.byType(NutritionSettingsScreen), matching: find.byType(Scrollable)).first;
    await tester.scrollUntilVisible(more, 150, scrollable: list);
    await tester.ensureVisible(more);
    await tester.pumpAndSettle();
    await tester.tap(more);
    await tester.pump();
    await tester.tap(more);
    await tester.pumpAndSettle();
    expect(container.read(coachSettingsProvider).nutrition.activityFactor, 1.6);
    await tester.tap(find.byType(BackButton).last);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Sichern'));
    await tester.pumpAndSettle();
    expect(container.read(coachSettingsProvider).nutrition.activityFactor, 1.6);
  });

  testWidgets('ungültiges Zielgewicht sperrt „Sichern“, der Hinweis steht am Feld, das alte Ziel bleibt', (
    tester,
  ) async {
    final container = await _openGoal(tester);
    _storeTarget(container, 75);
    await _reopen(tester);
    await tester.enterText(find.widgetWithText(TextField, '75'), '7');
    await tester.pumpAndSettle();
    expect(find.text('Bitte 30–250 kg eingeben.'), findsOneWidget);
    expect(tester.widget<TextButton>(find.widgetWithText(TextButton, 'Sichern')).onPressed, isNull);
    final bottom = find.widgetWithText(FilledButton, 'Sichern');
    await tester.scrollUntilVisible(bottom, 150, scrollable: _list);
    expect(tester.widget<FilledButton>(bottom).onPressed, isNull);
    expect(container.read(coachSettingsProvider).profile.targets.targetWeightKilograms, 75);
  });

  testWidgets('gespeichertes Zielgewicht von 20 kg wird gemeldet und sperrt „Sichern“', (tester) async {
    final container = await _openGoal(tester);
    _storeTarget(container, 20);
    await _reopen(tester);
    expect(find.text('Bitte 30–250 kg eingeben.'), findsOneWidget);
    expect(tester.widget<TextButton>(find.widgetWithText(TextButton, 'Sichern')).onPressed, isNull);
    final note = find.text('Bitte prüfe die markierte Eingabe.');
    await tester.scrollUntilVisible(note, 150, scrollable: _list);
    expect(note, findsOneWidget);
    expect(container.read(coachSettingsProvider).profile.targets.targetWeightKilograms, 20);
  });

  testWidgets('auf der Unterseite gesichertes Ziel bleibt beim äußeren Sichern', (tester) async {
    final container = await _openGoal(tester);
    _storeTarget(container, 75);
    await _reopen(tester);
    await _tap(tester, find.text('Makroziele, Protein und Körperwerte'));
    await tester.tap(
      find.descendant(
        of: find.byType(NutritionSettingsScreen),
        matching: find.widgetWithText(ListTile, 'Ernährungsziel'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
    await _tap(tester, find.text('Zunehmen'));
    await tester.enterText(find.widgetWithText(TextField, '75'), '95');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Sichern'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(BackButton).last);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Sichern'));
    await tester.pumpAndSettle();
    final settings = container.read(coachSettingsProvider);
    expect(settings.nutrition.goal, NutritionGoal.gain);
    expect(settings.profile.targets.targetWeightKilograms, 95);
  });

  testWidgets('auf der Unterseite zurückgesetzte Anpassung bleibt beim äußeren Sichern zurückgesetzt', (tester) async {
    final container = await _openGoal(tester);
    _storeTarget(container, 75);
    final settings = container.read(coachSettingsProvider);
    settings.nutrition = settings.nutrition.copy()
      ..goal = NutritionGoal.lose
      ..weeklyWeightChangePercent = -0.5
      ..energyAdjustmentKilocalories = -200;
    await _reopen(tester);
    await _tap(tester, find.text('Makroziele, Protein und Körperwerte'));
    await tester.tap(
      find.descendant(
        of: find.byType(NutritionSettingsScreen),
        matching: find.widgetWithText(ListTile, 'Ernährungsziel'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
    await _tap(tester, find.text('Zurücksetzen'));
    await tester.tap(find.widgetWithText(TextButton, 'Sichern'));
    await tester.pumpAndSettle();
    expect(container.read(coachSettingsProvider).nutrition.energyAdjustmentKilocalories, 0);
    await tester.tap(find.byType(BackButton).last);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Sichern'));
    await tester.pumpAndSettle();
    expect(container.read(coachSettingsProvider).nutrition.energyAdjustmentKilocalories, 0);
  });

  testWidgets('unverändertes Zielgewicht bleibt in Pfund auf das Gramm gleich', (tester) async {
    Units.system = UnitSystem.imperial;
    addTearDown(() => Units.system = UnitSystem.metric);
    final container = await _openGoal(tester);
    Units.system = UnitSystem.imperial;
    _storeTarget(container, 75);
    await _reopen(tester);
    await tester.tap(find.widgetWithText(TextButton, 'Sichern'));
    await tester.pumpAndSettle();
    expect(container.read(coachSettingsProvider).profile.targets.targetWeightKilograms, 75);
  });

  testWidgets('kleines Gerät mit großer Schrift: nichts läuft über', (tester) async {
    tester.view.physicalSize = const Size(720, 1280);
    tester.view.devicePixelRatio = 2;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(() {
      tester.view.reset();
      tester.platformDispatcher.clearAllTestValues();
    });
    await _openGoal(tester);
    await _tap(tester, find.text('Zunehmen'));
    await _tap(tester, find.text('Zieldatum'));
    expect(tester.takeException(), isNull);
  });
}
