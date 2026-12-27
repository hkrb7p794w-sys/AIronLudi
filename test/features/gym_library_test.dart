// Gym-Bibliothek: Übungen mit Detail, Trainingspläne (Vorschlag, eigener Plan) und KI-Plan ohne Worker.
import 'dart:async';

import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/gym/active_workout_screen.dart';
import 'package:aironludi/features/gym/gym_library.dart';
import 'package:aironludi/features/gym/gym_providers.dart';
import 'package:aironludi/features/gym/gym_screen.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/ui/components.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../app_test.dart' show app;

void main() {
  Future<ProviderContainer> openGym(WidgetTester tester, {GymSession? stored}) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(await tester.runAsync(() => app(onboarded: true)) as Widget);
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(tester.element(find.byType(LiquidTabBar)));
    container.read(coachSettingsProvider).profile = UserProfile(
      mode: ProfileMode.personal,
      onboardingDone: true,
      sports: const [TrainingSport.strength],
    );
    await tester.pumpAndSettle();
    if (stored != null) {
      unawaited(container.read(gymRepositoryProvider).save(stored));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
    }
    await tester.tap(find.descendant(of: find.byType(LiquidTabBar), matching: find.text('Training')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gym'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
    return container;
  }

  testWidgets('Übungen: suchen und Anleitung öffnen', (tester) async {
    await openGym(tester);
    await tester.tap(find.text('Übungen'));
    await tester.pumpAndSettle();
    expect(find.byType(ExerciseLibraryScreen), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Bankdrücken');
    await tester.pump();
    await tester.tap(find.text('Bankdrücken').first);
    await tester.pumpAndSettle();
    expect(find.byType(ExerciseDetailScreen), findsOneWidget);
    expect(find.text('BEANSPRUCHTE MUSKELN'), findsOneWidget);
    await tester.tap(find.descendant(of: find.byType(SegmentedButton<bool>), matching: find.text('Verlauf')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Noch keine Sätze erfasst.'), findsOneWidget);
  });

  testWidgets('Trainingspläne: Vorschlag übernehmen, eigenen Plan anlegen und starten', (tester) async {
    final container = await openGym(tester);
    await tester.tap(find.text('Trainingspläne'));
    await tester.pumpAndSettle();
    expect(find.byType(RoutinesScreen), findsOneWidget);
    final settings = container.read(coachSettingsProvider);
    await tester.ensureVisible(find.widgetWithText(TextButton, 'Übernehmen').first);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Übernehmen').first);
    await tester.pumpAndSettle();
    expect(settings.gym.routines, hasLength(1));

    await tester.ensureVisible(find.text('Neuen Trainingsplan anlegen', skipOffstage: false));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Neuen Trainingsplan anlegen'));
    await tester.pumpAndSettle();
    expect(find.byType(RoutineEditor), findsOneWidget);
    expect(tester.widget<TextButton>(find.widgetWithText(TextButton, 'Sichern')).onPressed, isNull);
    await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Oberkörper');
    await tester.tap(find.text('Übungen hinzufügen'));
    await tester.pumpAndSettle();
    // Mehrere Übungen auf einmal (Rückmeldung vom 15.12.2026): antippen, dann „Hinzufügen“.
    expect(find.text('Übungen wählen'), findsOneWidget);
    expect(tester.widget<TextButton>(find.widgetWithText(TextButton, 'Hinzufügen')).onPressed, isNull);
    final search = find.widgetWithText(TextField, 'Übung suchen');
    await tester.enterText(search, 'Bankdrücken');
    await tester.pump();
    await tester.tap(find.descendant(of: find.byType(ListTile), matching: find.text('Bankdrücken')).first);
    await tester.pump();
    await tester.enterText(search, 'Kniebeuge');
    await tester.pump();
    await tester.tap(find.descendant(of: find.byType(ListTile), matching: find.text('Kniebeuge')).first);
    await tester.pump();
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
    expect(find.text('2 gewählt: Bankdrücken, Kniebeuge'), findsOneWidget);
    await tester.tap(find.text('Hinzufügen'));
    await tester.pumpAndSettle();
    expect(find.text('1. Bankdrücken'.toUpperCase()), findsOneWidget);
    expect(find.text('2. Kniebeuge'.toUpperCase()), findsOneWidget);
    await tester.tap(find.byTooltip('3 Sätze erhöhen').first);
    await tester.pump();
    expect(find.text('4 Sätze'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextFormField, 'Startgewicht').first, '15');
    await tester.pump();
    await tester.tap(find.text('Sichern'));
    await tester.pumpAndSettle();
    expect(settings.gym.routines.map((routine) => routine.name), contains('Oberkörper'));
    final saved = settings.gym.routines.last.items;
    expect(saved.map((item) => item.exerciseID), ['bankdruecken', 'kniebeuge']);
    expect(saved.first.sets, 4);
    expect(saved.first.weightKg, 15);
    expect(saved.first.weightSetAt, isNotNull);
    expect(saved.last.weightSetAt, isNull);

    await tester.tap(find.byTooltip('Starten').last);
    await tester.pumpAndSettle();
    expect(find.byType(ActiveWorkoutScreen), findsOneWidget);
    expect(container.read(gymControllerProvider).active?.title, 'Oberkörper');
  });

  testWidgets('KI-Trainingsplan ohne Worker: Regel-Vorschlag übernehmen', (tester) async {
    final container = await openGym(tester);
    await tester.tap(find.text('Trainingspläne'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('KI-Trainingsplan erstellen'));
    await tester.pumpAndSettle();
    expect(find.byType(GymPlanScreen), findsOneWidget);
    final create = find.text('Plan erstellen');
    await tester.scrollUntilVisible(create, 300, scrollable: find.byType(Scrollable).first);
    // Oben ausrichten, damit die Reiterleiste den Eintrag nicht verdeckt.
    await tester.ensureVisible(create);
    await tester.pumpAndSettle();
    await tester.tap(create);
    await tester.pumpAndSettle();
    expect(find.text('Vorschlag'), findsOneWidget);
    expect(find.textContaining('Regeln (ohne KI)'), findsOneWidget);
    final adopt = find.text('Plan übernehmen');
    await tester.scrollUntilVisible(adopt, 300, scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(adopt);
    await tester.pumpAndSettle();
    await tester.tap(adopt);
    await tester.pumpAndSettle();
    expect(container.read(coachSettingsProvider).gym.routines, isNotEmpty);
    expect(find.byType(RoutinesScreen), findsOneWidget);
  });
  Future<void> openWithSession(WidgetTester tester, Widget screen) async {
    final start = DateTime.now().subtract(const Duration(days: 1));
    await openGym(
      tester,
      stored: GymSession(
        workoutKey: null,
        title: 'Push',
        start: start,
        exercises: [
          LoggedExercise(
            exerciseID: 'bankdruecken',
            name: 'Bankdrücken',
            group: MuscleGroup.chest,
            sets: [for (var set = 0; set < 3; set++) LoggedSet(reps: 8, weightKg: 80)..done = true],
          ),
        ],
      )..end = start.add(const Duration(minutes: 40)),
    );
    unawaited(
      Navigator.of(tester.element(find.byType(Scaffold).last)).push(MaterialPageRoute<void>(builder: (_) => screen)),
    );
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
  }

  testWidgets('Gym-Verlauf steht in einer Karte', (tester) async {
    await openWithSession(tester, const GymHistoryScreen());
    expect(find.ancestor(of: find.byType(SessionRow), matching: find.byType(FormSection)), findsOneWidget);
  });

  testWidgets('Muskel nur mitbelastet heißt nicht „noch nie“', (tester) async {
    await openWithSession(tester, const GymAnalysisScreen());
    final scrollable = find.byType(Scrollable).last;
    await tester.scrollUntilVisible(find.text('Trizeps'), 300, scrollable: scrollable);
    final row = find.ancestor(of: find.text('Trizeps'), matching: find.byType(ListTile));
    expect(find.descendant(of: row, matching: find.textContaining('nur mitbelastet')), findsOneWidget);
    expect(find.descendant(of: row, matching: find.textContaining('noch nie')), findsNothing);
  });
}
