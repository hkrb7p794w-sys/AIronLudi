// Nachträglich ändern: Gym-Einheit berichtigen, Notiz je Aktivität, eigene Lebensmittel.
import 'dart:async';

import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/activities/activity_detail_screen.dart';
import 'package:aironludi/features/gym/gym_screen.dart';
import 'package:aironludi/features/nutrition/own_foods_screen.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../app_test.dart' show app;

/// Datenbank (echte Zeit) und Oberfläche wechseln sich ab.
Future<void> _settle(WidgetTester tester) async {
  for (var round = 0; round < 3; round++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
    await tester.pumpAndSettle();
  }
}

void main() {
  late ProviderContainer container;

  Future<T> stored<T>(WidgetTester tester, Future<T> future) async {
    late T result;
    unawaited(future.then((value) => result = value));
    await _settle(tester);
    return result;
  }

  Future<void> start(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(await tester.runAsync(() => app(onboarded: true)) as Widget);
    await tester.pumpAndSettle();
    container = ProviderScope.containerOf(tester.element(find.byType(LiquidTabBar)));
  }

  Future<void> push(WidgetTester tester, Widget screen) async {
    final navigator = Navigator.of(tester.element(find.byType(LiquidTabBar)), rootNavigator: true);
    unawaited(navigator.push(MaterialPageRoute<void>(builder: (_) => screen)));
    await _settle(tester);
  }

  testWidgets('Gym-Einheit berichtigen: Gewicht, Satz dazu, Satz weg; Prüfung und Rückfrage', (tester) async {
    await start(tester);
    final sets = [LoggedSet(reps: 8, weightKg: 800), LoggedSet(reps: 6, weightKg: 82.5)];
    final session = GymSession(
      workoutKey: null,
      title: 'Push',
      start: DateTime(2026, 12, 1, 18),
      end: DateTime(2026, 12, 1, 19),
      exercises: [
        LoggedExercise(exerciseID: 'bankdruecken', name: 'Bankdrücken', group: MuscleGroup.chest, sets: sets),
      ],
    );
    final repository = container.read(gymRepositoryProvider);
    unawaited(repository.save(session, savedToHealth: true));
    final record = (await stored(tester, repository.byID(session.id)))!;
    await push(tester, SessionDetailScreen(record: record));
    await tester.tap(find.byKey(const ValueKey('gym:berichtigen')));
    await tester.pumpAndSettle();

    final save = find.byKey(const ValueKey('gym:sichern'));
    bool canSave() => tester.widget<TextButton>(save).onPressed != null;
    expect(canSave(), isFalse, reason: 'noch nichts geändert');
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    final weight = find.descendant(of: find.byKey(ValueKey('gym:kg-${sets[0].id}')), matching: find.byType(TextField));
    await tester.enterText(weight, '');
    await tester.pumpAndSettle();
    expect(find.text('Bitte überall eine Zahl eintragen.'), findsOneWidget);
    expect(canSave(), isFalse);
    await tester.enterText(weight, '80,5');
    await tester.pumpAndSettle();
    expect(canSave(), isTrue);

    // „Zurück“ fragt nach.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Änderungen verwerfen?'), findsOneWidget);
    await tester.tap(find.text('Weiter bearbeiten'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Satz 2 entfernen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Satz hinzufügen'));
    await tester.pumpAndSettle();
    await tester.tap(save);
    await _settle(tester);
    expect(find.text('Einheit berichtigen'), findsNothing);
    expect(find.text('80,5 kg × 8'), findsNWidgets(2));
    final after = (await stored(tester, repository.byID(session.id)))!;
    expect([for (final set in after.session.exercises.single.sets) set.weightKg], [80.5, 80.5]);
    expect(after.savedToHealth, isTrue);
    expect(after.session.end!.isAtSameMomentAs(session.end!), isTrue);
  });

  testWidgets('Aktivität: Notiz anlegen, ändern, löschen', (tester) async {
    await start(tester);
    final activity = GarminActivity(-77)
      ..name = 'Dauerlauf'
      ..typeKey = 'running'
      ..startLocal = '2026-12-01 08:00:00'
      ..durationSeconds = 3600;
    await push(tester, ActivityDetailScreen(activity: activity));
    final note = find.byKey(const ValueKey('aktivitaet:notiz'));
    final settings = container.read(coachSettingsProvider);
    await tester.tap(note);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '  Knie zwickt ab km 8 ');
    await tester.tap(find.text('Sichern'));
    await tester.pumpAndSettle();
    expect(find.text('Knie zwickt ab km 8'), findsOneWidget);
    expect(settings.activityNotes, {'-77': 'Knie zwickt ab km 8'});
    settings.reload();
    expect(settings.activityNotes, {'-77': 'Knie zwickt ab km 8'});
    await tester.tap(note);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Löschen'));
    await tester.pumpAndSettle();
    expect(settings.activityNotes, isEmpty);
    expect(find.text('Notiz hinzufügen'), findsOneWidget);
  });

  testWidgets('Eigene Lebensmittel: suchen, umbenennen, löschen', (tester) async {
    await start(tester);
    final meals = container.read(mealRepositoryProvider);
    MealItem item(String name, double kcal) =>
        MealItem(name: name, grams: 100, source: MealItemSource.manual, per100g: NutrientValues({Nutrient.kcal: kcal}));
    unawaited(meals.rememberFoods([item('Quark', 67), item('Haferflocken', 370)]));
    unawaited(meals.rememberFoods([item('Quark', 67)]));
    await _settle(tester);
    await push(tester, const OwnFoodsScreen());
    expect(find.text('67 kcal je 100 g · 2-mal eingetragen'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'hafer');
    await tester.pumpAndSettle();
    expect(find.text('Quark'), findsNothing);
    await tester.enterText(find.byType(TextField), '');
    await tester.pumpAndSettle();

    await tester.tap(find.text('Quark'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Magerquark');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fertig'));
    await _settle(tester);
    expect(find.text('Magerquark'), findsOneWidget);
    expect(find.text('Quark'), findsNothing);
    expect(find.text('67 kcal je 100 g · 2-mal eingetragen'), findsOneWidget);

    await tester.tap(find.byTooltip('Haferflocken löschen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Löschen'));
    await _settle(tester);
    final foods = await stored(tester, meals.foods());
    expect([for (final food in foods) food.name], ['Magerquark']);
  });

  testWidgets('Eigene Lebensmittel auf Englisch: Suche nach angezeigtem und gespeichertem Namen', (tester) async {
    await start(tester);
    final meals = container.read(mealRepositoryProvider);
    MealItem item(String name) =>
        MealItem(name: name, grams: 100, source: MealItemSource.manual, per100g: NutrientValues({Nutrient.kcal: 90}));
    unawaited(meals.rememberFoods([item('Banane'), item('Quark')]));
    await _settle(tester);
    L10n.language = AppLanguage.english;
    addTearDown(() => L10n.language = AppLanguage.german);
    await push(tester, const OwnFoodsScreen());
    for (final query in ['banana', 'banane']) {
      await tester.enterText(find.byType(TextField), query);
      await tester.pumpAndSettle();
      expect(find.text('Banana'), findsOneWidget, reason: query);
      expect(find.text('Quark'), findsNothing, reason: query);
    }
  });

  testWidgets('Eigene Lebensmittel: Datenbankfehler als Satz statt SQL', (tester) async {
    await start(tester);
    await stored(tester, container.read(databaseProvider).customStatement('DROP TABLE food_records'));
    await push(tester, const OwnFoodsScreen());
    expect(find.text('Das hat nicht geklappt. Bitte versuche es noch einmal.'), findsOneWidget);
    expect(find.textContaining(RegExp('SqliteException|SELECT|food_records')), findsNothing);
  });
}
