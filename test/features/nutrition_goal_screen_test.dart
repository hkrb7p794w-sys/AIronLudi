// Ernährungsziel: Richtung, Tempo oder Zieldatum, Vorschau und Übernehmen (Rückmeldung vom 06.12.2026: Ziel
// „Zunehmen“, aber Prognose mit Abnahme).
import 'package:aironludi/features/nutrition/nutrition_goal_screen.dart';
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

final _list = find.descendant(of: find.byType(NutritionGoalScreen), matching: find.byType(Scrollable)).first;

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(finder, 150, scrollable: _list);
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Zunehmen langsam: Vorschau mit Überschuss, Übernehmen speichert Richtung und Tempo', (tester) async {
    final container = await _openGoal(tester);
    await _tap(tester, find.text('Zunehmen'));
    await _tap(tester, find.text('Langsam'));
    final surplus = find.text('Überschuss');
    await tester.scrollUntilVisible(surplus, 150, scrollable: _list);
    expect(surplus, findsOneWidget);
    expect(find.textContaining('Etwa +'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Übernehmen'));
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
    await _tap(tester, find.widgetWithText(FilledButton, 'Übernehmen'));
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
