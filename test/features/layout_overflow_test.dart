// Kleines Android-Gerät (360 × 640 dp) mit großer Schrift (1,3): Ernährung und Einrichtung laufen nicht über
// (Roast B-28, gefunden mit dem Screenshot-Prüfstand).
import 'package:aironludi/features/nutrition/nutrition_goal_screen.dart';
import 'package:aironludi/features/onboarding/onboarding_screen.dart';
import 'package:aironludi/features/social/social_views.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../app_test.dart' show app;

void _smallDeviceLargeText(WidgetTester tester, {double scale = 1.3}) {
  tester.view.physicalSize = const Size(720, 1280);
  tester.view.devicePixelRatio = 2;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(() {
    tester.view.reset();
    tester.platformDispatcher.clearAllTestValues();
  });
}

void main() {
  testWidgets('Ernährung: Makro-Zeilen passen auf 360 dp bei großer Schrift', (tester) async {
    _smallDeviceLargeText(tester);
    await tester.pumpWidget(await tester.runAsync(() => app(onboarded: true)) as Widget);
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(tester.element(find.byType(LiquidTabBar)));
    container.read(coachSettingsProvider).nutrition = NutritionSettings()
      ..weightKilograms = 74
      ..heightCentimeters = 180
      ..age = 34
      ..isFemale = false;
    await tester.tap(find.descendant(of: find.byType(LiquidTabBar), matching: find.text('Ernährung')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
    expect(find.text('Kohlenhydrate'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Einrichtung: „Sicherung einspielen“ läuft bei großer Schrift nicht über', (tester) async {
    _smallDeviceLargeText(tester);
    await tester.pumpWidget(await tester.runAsync(() => app(onboarded: false)) as Widget);
    await tester.pumpAndSettle();
    expect(find.text('Sicherung einspielen'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Alle Reiter mit doppelt großer Schrift: nichts läuft über, die Leiste bleibt einzeilig', (tester) async {
    _smallDeviceLargeText(tester, scale: 2);
    await tester.pumpWidget(await tester.runAsync(() => app(onboarded: true)) as Widget);
    await tester.pumpAndSettle();
    final bar = find.byType(LiquidTabBar);
    for (final tab in ['Training', 'Verlauf', 'Ernährung', 'Ich', 'Heute']) {
      await tester.tap(find.descendant(of: bar, matching: find.text(tab)));
      // „Training“ zeigt beim Laden einen Kreisel, der nie zur Ruhe kommt.
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(tester.takeException(), isNull, reason: tab);
    }
    final heights = {
      for (final label in ['Heute', 'Ernährung'])
        tester.getRect(find.descendant(of: bar, matching: find.text(label))).height.round(),
    };
    expect(heights.reduce((a, b) => a > b ? a : b), lessThan(20));
  });

  testWidgets('Wettkampf in der Einrichtung passt bei doppelt großer Schrift', (tester) async {
    _smallDeviceLargeText(tester, scale: 2);
    final root = await tester.runAsync(() => app(onboarded: true)) as UncontrolledProviderScope;
    await tester.pumpWidget(root);
    await tester.pumpAndSettle();
    final profile = UserProfile()
      ..sports = [TrainingSport.run]
      ..event = EventGoal(name: 'Lauf', date: const CalendarDay(2099, 1, 1), kind: EventKind.other);
    Navigator.of(
      tester.element(find.byType(LiquidTabBar)),
      rootNavigator: true,
    ).push(MaterialPageRoute<void>(builder: (_) => OnboardingScreen(isEditing: true, initial: profile)));
    await tester.pumpAndSettle();
    for (var step = 0; step < 3; step++) {
      await tester.tap(find.widgetWithText(FilledButton, 'Weiter'));
      await tester.pumpAndSettle();
    }
    await tester.scrollUntilVisible(find.text('Datum'), 100, scrollable: find.byType(Scrollable).last);
    expect(tester.takeException(), isNull);
    expect(
      tester.getTopLeft(find.textContaining('2099')).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(find.text('Datum')).dy),
    );
  });

  testWidgets('Zielgewicht bricht bei doppelt großer Schrift nicht im Wort um', (tester) async {
    _smallDeviceLargeText(tester, scale: 2);
    await tester.pumpWidget(await tester.runAsync(() => app(onboarded: true)) as Widget);
    await tester.pumpAndSettle();
    Navigator.of(
      tester.element(find.byType(LiquidTabBar)),
      rootNavigator: true,
    ).push(MaterialPageRoute<void>(builder: (_) => const NutritionGoalScreen()));
    await tester.pumpAndSettle();
    final list = find.descendant(of: find.byType(NutritionGoalScreen), matching: find.byType(Scrollable)).first;
    await tester.scrollUntilVisible(find.text('Abnehmen'), 100, scrollable: list);
    await tester.ensureVisible(find.text('Abnehmen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Abnehmen'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Zielgewicht'), 100, scrollable: list);
    expect(tester.takeException(), isNull);
    expect(
      tester.getTopLeft(find.byType(TextField)).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(find.text('Zielgewicht')).dy),
    );
    expect(tester.getSize(find.byType(TextField)).width, greaterThan(200));
  });

  testWidgets('Leerer Zustand lässt sich bei doppelt großer Schrift bis zum Knopf rollen', (tester) async {
    _smallDeviceLargeText(tester, scale: 2);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SignInPrompt(title: 'Freunde brauchen ein Konto', text: 'Mit einem eigenen Konto geht das. ' * 6),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(find.text('Konto erstellen'), 200);
    expect(find.text('Konto erstellen').hitTestable(), findsOneWidget);
  });
}
