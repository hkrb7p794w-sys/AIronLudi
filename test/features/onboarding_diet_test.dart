import 'package:aironludi/features/onboarding/onboarding_screen.dart';
import 'package:aironludi/services/providers.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../app_test.dart' show app;

/// Ernährungsweise in der Einrichtung (Verbesserung 16): eigene Frage mit „Alles“ als Vorauswahl für neue Benutzer;
/// bestehende Benutzer sehen beim Bearbeiten ihren bisherigen Wert.
void main() {
  Diet? selectedDiet(WidgetTester tester) => tester.widget<RadioGroup<Diet>>(find.byType(RadioGroup<Diet>)).groupValue;

  Future<void> next(WidgetTester tester) async {
    await tester.tap(find.widgetWithText(FilledButton, 'Weiter'));
    await tester.pumpAndSettle();
  }

  testWidgets('erster Start: Frage „Wie isst du?“, Vorauswahl Alles, Wahl wird gespeichert', (tester) async {
    final root = await tester.runAsync(() => app(onboarded: false)) as UncontrolledProviderScope;
    await tester.pumpWidget(root);
    await tester.pumpAndSettle();
    expect(find.text('Was trainierst du?'), findsOneWidget);

    // Sportarten (vorausgewählt), Ziel, Prioritäten, Fokus, Erfahrung.
    for (var step = 0; step < 5; step++) {
      await next(tester);
    }
    expect(find.text('Über dich'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Gewicht in kg'), '70');
    await tester.enterText(find.widgetWithText(TextField, 'Größe in cm'), '175');
    await tester.enterText(find.widgetWithText(TextField, 'Alter'), '35');
    await tester.pump();

    final vegetarian = find.byKey(const ValueKey('ernaehrung:vegetarisch'));
    await tester.scrollUntilVisible(vegetarian, 200, scrollable: find.byType(Scrollable).first);
    // Gebaut heißt nicht sichtbar (Vorlauf der Liste): ganz in den Sichtbereich holen, sonst trifft das Tippen die
    // untere Leiste.
    await tester.ensureVisible(vegetarian);
    await tester.pumpAndSettle();
    expect(find.text('Wie isst du?'.toUpperCase()), findsOneWidget);
    expect(selectedDiet(tester), Diet.omnivore);
    await tester.tap(vegetarian);
    await tester.pump();
    expect(selectedDiet(tester), Diet.vegetarian);
    await next(tester);

    // Wochenplan beginnt oben, obwohl der vorige Schritt nach unten gescrollt war (vorher blieb die Position stehen
    // und die Tagesauswahl lag außerhalb des Bildes). Ein Tag genügt, „Weiter“ schlägt den Plan vor.
    expect(find.text('Dein Wochenplan'), findsOneWidget);
    expect(find.text('An welchen Tagen hast du Zeit?'.toUpperCase()), findsOneWidget);
    await tester.tap(find.text('Mo'));
    await tester.pump();
    await next(tester);
    expect(find.text('Fitness-Tracker'), findsOneWidget);
    await next(tester);

    expect(find.text('Alles bereit'), findsOneWidget);
    expect(find.text('Ernährung'), findsOneWidget);
    expect(find.text('Vegetarisch'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Los geht’s'));
    await tester.pumpAndSettle();

    final settings = root.container.read(coachSettingsProvider);
    expect(settings.profile.onboardingDone, isTrue);
    expect(settings.nutrition.diet, Diet.vegetarian);
  });

  testWidgets('Profil bearbeiten: bestehender Benutzer ohne gespeicherte Wahl behält „Pescetarisch“', (tester) async {
    final root = await tester.runAsync(() => app(onboarded: true)) as UncontrolledProviderScope;
    await tester.pumpWidget(root);
    await tester.pumpAndSettle();
    final settings = root.container.read(coachSettingsProvider);
    // Ohne gespeicherten Wert gilt wie bisher (und wie in alten Sicherungen) „Pescetarisch“.
    expect(settings.nutrition.diet, Diet.pescetarian);

    final profile = settings.profile.copy()..sports = [TrainingSport.run];
    Navigator.of(tester.element(find.byType(Scaffold).first))
        .push(MaterialPageRoute<void>(builder: (_) => OnboardingScreen(isEditing: true, initial: profile)));
    await tester.pumpAndSettle();
    for (var step = 0; step < 5; step++) {
      await next(tester);
    }
    expect(find.text('Über dich'), findsOneWidget);
    expect(selectedDiet(tester), Diet.pescetarian);
  });
}
