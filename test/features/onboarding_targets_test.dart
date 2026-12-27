import 'package:aironludi/features/onboarding/onboarding_screen.dart';
import 'package:aironludi/services/providers.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../app_test.dart' show app;

Future<ProviderContainer> _edit(WidgetTester tester, UserProfile profile) async {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final root = await tester.runAsync(() => app(onboarded: true)) as UncontrolledProviderScope;
  await tester.pumpWidget(root);
  await tester.pumpAndSettle();
  root.container.read(coachSettingsProvider).nutrition = NutritionSettings()
    ..weightKilograms = 72.56
    ..heightCentimeters = 180
    ..age = 30
    ..isFemale = false;
  Navigator.of(tester.element(find.byType(Scaffold).first))
      .push(MaterialPageRoute<void>(builder: (_) => OnboardingScreen(isEditing: true, initial: profile)));
  await tester.pumpAndSettle();
  return root.container;
}

Finder get _next => find.widgetWithText(FilledButton, 'Weiter');

Future<void> _continue(WidgetTester tester, int steps) async {
  for (var step = 0; step < steps; step++) {
    await tester.tap(_next);
    await tester.pumpAndSettle();
  }
}

Future<void> _finish(WidgetTester tester) async {
  while (find.widgetWithText(FilledButton, 'Los geht’s').evaluate().isEmpty) {
    await _continue(tester, 1);
  }
  await tester.tap(find.widgetWithText(FilledButton, 'Los geht’s'));
  await tester.pumpAndSettle();
}

UserProfile _profile(EventKind kind) {
  final profile = UserProfile()
    ..sports = [TrainingSport.run]
    ..event = EventGoal(name: 'Lauf', date: CalendarDay.today().adding(90), kind: kind);
  profile.schedule = SchedulePlanner.suggest(profile: profile, availableDays: [Weekday.monday]);
  return profile;
}

void main() {
  for (final (kind, text, seconds) in [
    (EventKind.halfMarathon, '1:45', 6300),
    (EventKind.marathon, '3:30', 12600),
    (EventKind.triathlon, '11:30', 41400),
    (EventKind.other, '10:15', 36900),
    (EventKind.run5k, '22:30', 1350),
    (EventKind.run10k, '1:05', 3900),
    (EventKind.run10k, '0:48:10', 2890),
  ]) {
    testWidgets('Zielzeit „$text“ bei ${kind.name} sind $seconds s', (tester) async {
      final container = await _edit(tester, _profile(kind));
      await _continue(tester, 3);
      await tester.enterText(find.widgetWithText(TextField, 'Zielzeit (optional, z. B. 1:45:00)'), text);
      await tester.pumpAndSettle();
      await _finish(tester);
      expect(container.read(coachSettingsProvider).profile.event?.targetSeconds, seconds);
    });
  }

  for (final (kind, text, hint) in [
    (EventKind.marathon, '45', 'Zielzeit bitte als h:mm angeben (z. B. 1:45).'),
    (EventKind.marathon, '1:75', 'Zielzeit bitte als h:mm angeben (z. B. 1:45).'),
    (EventKind.run5k, 'schnell', 'Zielzeit bitte als mm:ss angeben (z. B. 22:30).'),
    (EventKind.marathon, '210:00', 'Zielzeit bitte als h:mm angeben (z. B. 1:45).'),
  ]) {
    testWidgets('unlesbare Zielzeit „$text“ meldet das Feld und sperrt „Weiter“', (tester) async {
      await _edit(tester, _profile(kind));
      await _continue(tester, 3);
      final field = find.widgetWithText(TextField, 'Zielzeit (optional, z. B. 1:45:00)');
      await tester.enterText(field, text);
      await tester.pumpAndSettle();
      expect(find.text(hint), findsOneWidget);
      expect(tester.widget<FilledButton>(_next).onPressed, isNull);
      await tester.enterText(field, '');
      await tester.pumpAndSettle();
      expect(find.text(hint), findsNothing);
      expect(tester.widget<FilledButton>(_next).onPressed, isNotNull);
    });
  }

  for (final (label, text, hint) in [
    ('Strecke am Stück in km (z. B. 10)', 'zehn', 'Bitte die Strecke als Zahl angeben.'),
    ('Wunschtempo in min/km (z. B. 5:45)', '545', 'Bitte die Pace als Minuten:Sekunden angeben.'),
    ('Zielgewicht in kg', '7o', 'Bitte 30–250 kg eingeben.'),
    ('Zielgewicht in kg', '20', 'Bitte 30–250 kg eingeben.'),
    ('Ruhepuls senken auf … bpm', '5o', 'Bitte eine ganze Zahl ab 1 angeben.'),
    ('In wie vielen Wochen? (optional)', '8,5', 'Bitte eine ganze Zahl ab 1 angeben.'),
    ('Ruhepuls senken auf … bpm', '0', 'Bitte eine ganze Zahl ab 1 angeben.'),
    ('In wie vielen Wochen? (optional)', '0', 'Bitte eine ganze Zahl ab 1 angeben.'),
  ]) {
    testWidgets('unlesbare Eingabe „$text“ in „$label“ meldet das Feld und sperrt „Weiter“', (tester) async {
      final profile = _profile(EventKind.other)
        ..event = null
        ..goal = FitnessGoal.loseWeight;
      await _edit(tester, profile);
      await _continue(tester, 3);
      final field = find.widgetWithText(TextField, label);
      await tester.enterText(field, text);
      await tester.pumpAndSettle();
      expect(find.text(hint), findsOneWidget);
      expect(find.text('Bitte prüfe die markierte Eingabe.'), findsOneWidget);
      expect(tester.widget<FilledButton>(_next).onPressed, isNull);
      await tester.enterText(field, '');
      await tester.pumpAndSettle();
      expect(find.text(hint), findsNothing);
      expect(find.text('Bitte prüfe die markierte Eingabe.'), findsNothing);
      expect(tester.widget<FilledButton>(_next).onPressed, isNotNull);
    });
  }

  testWidgets('unlesbare Wochenkilometer melden das Feld und sperren „Weiter“', (tester) async {
    await _edit(tester, _profile(EventKind.other));
    await _continue(tester, 4);
    await tester.enterText(find.widgetWithText(TextField, 'Kilometer pro Woche'), '2o');
    await tester.pumpAndSettle();
    expect(find.text('Bitte die Strecke als Zahl angeben.'), findsOneWidget);
    expect(tester.widget<FilledButton>(_next).onPressed, isNull);
    await tester.enterText(find.widgetWithText(TextField, 'Kilometer pro Woche'), '0');
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(_next).onPressed, isNotNull);
  });

  testWidgets('gespeichertes Zielgewicht von 20 kg wird gemeldet und sperrt „Weiter“', (tester) async {
    final profile = _profile(EventKind.other)
      ..event = null
      ..goal = FitnessGoal.loseWeight
      ..targets = const ImprovementTargets(targetWeightKilograms: 20);
    await _edit(tester, profile);
    await _continue(tester, 3);
    expect(find.text('Bitte 30–250 kg eingeben.'), findsOneWidget);
    expect(tester.widget<FilledButton>(_next).onPressed, isNull);
  });

  testWidgets('gespeichertes Zielgewicht 0 gilt als leer', (tester) async {
    final profile = _profile(EventKind.other)
      ..event = null
      ..goal = FitnessGoal.loseWeight
      ..targets = const ImprovementTargets(targetWeightKilograms: 0, restingHeartRate: 0);
    await _edit(tester, profile);
    await _continue(tester, 3);
    expect(tester.widget<FilledButton>(_next).onPressed, isNotNull);
  });

  testWidgets('unlesbares Zielgewicht geht beim Wechsel auf Wettkampf nicht verloren', (tester) async {
    final profile = _profile(EventKind.other)
      ..event = null
      ..goal = FitnessGoal.loseWeight
      ..targets = const ImprovementTargets(targetWeightKilograms: 68.4);
    final container = await _edit(tester, profile);
    await _continue(tester, 3);
    await tester.enterText(find.widgetWithText(TextField, 'Zielgewicht in kg'), '68,4,');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Wettkampf oder Lauf'));
    await tester.pumpAndSettle();
    await _finish(tester);
    expect(container.read(coachSettingsProvider).profile.targets.targetWeightKilograms, 68.4);
  });

  for (final system in UnitSystem.values) {
    testWidgets('Profil bearbeiten ohne Änderung rundet nichts (${system.code})', (tester) async {
      addTearDown(() => Units.system = UnitSystem.metric);
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final profile = _profile(EventKind.other)
        ..event = null
        ..goal = FitnessGoal.loseWeight
        ..currentRunKilometersPerWeek = 21.0975
        ..targets = const ImprovementTargets(
          runDistanceKilometers: 21.0975,
          runPaceSecondsPerKilometer: 341,
          targetWeightKilograms: 68.37,
        );
      final root = await tester.runAsync(() => app(onboarded: true)) as UncontrolledProviderScope;
      await tester.pumpWidget(root);
      await tester.pumpAndSettle();
      Units.system = system;
      root.container.read(coachSettingsProvider).nutrition = NutritionSettings()
        ..weightKilograms = 72.56
        ..heightCentimeters = 180
        ..age = 30
        ..isFemale = false;
      Navigator.of(tester.element(find.byType(Scaffold).first))
          .push(MaterialPageRoute<void>(builder: (_) => OnboardingScreen(isEditing: true, initial: profile)));
      await tester.pumpAndSettle();
      await _finish(tester);
      final settings = root.container.read(coachSettingsProvider);
      expect(settings.profile.targets.runDistanceKilometers, 21.0975);
      expect(settings.profile.targets.runPaceSecondsPerKilometer, 341);
      expect(settings.profile.targets.targetWeightKilograms, 68.37);
      expect(settings.profile.currentRunKilometersPerWeek, 21.0975);
      expect(settings.nutrition.weightKilograms, 72.56);
      expect(settings.nutrition.heightCentimeters, 180);
    });
  }
}
