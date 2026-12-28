// Gym-Bibliothek: Übungen mit Detail, Trainingspläne (Vorschlag, eigener Plan) und KI-Plan ohne Worker.
import 'dart:async';

import 'package:aironludi/data/repositories/gym_repository.dart';
import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/gym/active_workout_screen.dart';
import 'package:aironludi/features/gym/gym_library.dart';
import 'package:aironludi/features/gym/gym_providers.dart';
import 'package:aironludi/features/gym/gym_screen.dart';
import 'package:aironludi/features/gym/gym_session_edit_screen.dart';
import 'package:aironludi/features/gym/workout_parts.dart';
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

  testWidgets('Muskelliste bei 320 pt und großer Schrift: Sätze stehen unter dem Stand', (tester) async {
    await openWithSession(tester, const GymAnalysisScreen());
    tester.view.physicalSize = const Size(960, 2400);
    tester.view.devicePixelRatio = 3;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Trizeps'), 300, scrollable: find.byType(Scrollable).last);
    final row = find.ancestor(of: find.text('Trizeps'), matching: find.byType(ListTile));
    final status = find.descendant(of: row, matching: find.text('nur mitbelastet'));
    final sets = find.descendant(of: row, matching: find.textContaining('Sätze'));
    expect(tester.getTopLeft(sets).dy, greaterThanOrEqualTo(tester.getBottomLeft(status).dy));
  });

  testWidgets('Muskel nur mitbelastet heißt nicht „noch nie“', (tester) async {
    await openWithSession(tester, const GymAnalysisScreen());
    final scrollable = find.byType(Scrollable).last;
    await tester.scrollUntilVisible(find.text('Trizeps'), 300, scrollable: scrollable);
    final row = find.ancestor(of: find.text('Trizeps'), matching: find.byType(ListTile));
    expect(find.descendant(of: row, matching: find.text('nur mitbelastet')), findsOneWidget);
    expect(find.descendant(of: row, matching: find.textContaining('noch nie')), findsNothing);
  });

  for (final (system, assisted) in const [(UnitSystem.metric, '-20 kg × 8'), (UnitSystem.imperial, '-44,1 lb × 8')]) {
    testWidgets('Übungsübersicht: Haltezeit in Sekunden, Unterstützung mit Gewicht (${system.name})', (tester) async {
      final container = await openGym(tester);
      Units.system = system;
      addTearDown(() => Units.system = UnitSystem.metric);
      final gym = container.read(gymControllerProvider)
        ..sessions = [
          GymSession(
            workoutKey: null,
            title: 'Krafttraining',
            start: DateTime.now().subtract(const Duration(days: 3)),
            exercises: [
              for (final (id, set) in [
                ('plank', LoggedSet(reps: 60, weightKg: 0)),
                ('klimmzug', LoggedSet(reps: 8, weightKg: -20)),
              ])
                LoggedExercise(
                  exerciseID: id,
                  name: ExerciseLibrary.byID[id]!.name,
                  group: ExerciseLibrary.byID[id]!.group,
                  sets: [set],
                ),
            ],
          ),
        ];
      final navigator = Navigator.of(tester.element(find.byType(LiquidTabBar)));
      Future<void> openHistory(String id) async {
        unawaited(
          navigator.push(
            MaterialPageRoute<void>(
              builder: (_) => ExerciseDetailScreen(key: ValueKey(id), exerciseID: id, gym: gym),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.descendant(of: find.byKey(ValueKey(id)), matching: find.text('Verlauf')));
        await tester.pumpAndSettle();
      }

      await openHistory('plank');
      expect(find.text('60 s'), findsNWidgets(2));
      expect(find.text('Längste Haltezeit'), findsOneWidget);
      expect(find.textContaining('60 Wdh.'), findsNothing);
      await openHistory('klimmzug');
      expect(find.text(assisted), findsOneWidget);
      expect(find.text('Meiste Wiederholungen'), findsOneWidget);
    });
  }

  GymSession holdAndAssisted() => GymSession(
    workoutKey: null,
    title: 'Halten und Hilfe',
    start: DateTime(2026, 10, 1, 12),
    exercises: [
      for (final (id, reps, weightKg) in const [('klimmzug', 8, -20.0), ('plank', 60, 0.0)])
        LoggedExercise(
          exerciseID: id,
          name: ExerciseLibrary.byID[id]!.name,
          group: ExerciseLibrary.byID[id]!.group,
          sets: [for (var index = 0; index < 2; index++) LoggedSet(reps: reps, weightKg: weightKg, done: false)],
        ),
    ],
  );

  Future<void> show(WidgetTester tester, Widget screen) async {
    unawaited(
      Navigator.of(tester.element(find.byType(LiquidTabBar))).push(MaterialPageRoute<void>(builder: (_) => screen)),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('Fokus-Karte: „Als Nächstes“ und „Danach“ mit Haltezeit und Unterstützung', (tester) async {
    final container = await openGym(tester);
    final gym = container.read(gymControllerProvider)..begin(holdAndAssisted());
    final plank = gym.active!.exercises.last;
    await show(tester, const ActiveWorkoutScreen());
    expect(find.text('Als Nächstes: Satz 2 · -20 kg × 8', skipOffstage: false), findsOneWidget);
    expect(find.text('2 Sätze · 60 s', skipOffstage: false), findsOneWidget);
    gym.focus(plank.id);
    await tester.pump();
    await tester.pump();
    expect(find.text('Als Nächstes: Satz 2 · 60 s', skipOffstage: false), findsOneWidget);
    expect(find.text('2 Sätze · -20 kg × 8', skipOffstage: false), findsOneWidget);
    gym.cancelActive();
    await tester.pump();
  });

  testWidgets('Trainingsvorschau: Haltezeit in Sekunden, Unterstützung mit Gewicht', (tester) async {
    await openGym(tester);
    await show(tester, WorkoutPreviewScreen(draft: holdAndAssisted(), recovered: null));
    expect(find.text('2 Sätze · 60 s'), findsOneWidget);
    expect(find.text('2 Sätze · -20 kg × 8'), findsOneWidget);
  });

  testWidgets('Gespeicherte Einheit: Haltezeit in Sekunden, Unterstützung mit Gewicht', (tester) async {
    await openGym(tester);
    final record = StoredGymSession(session: holdAndAssisted(), savedToHealth: true, uploadedToGarmin: false);
    await show(tester, SessionDetailScreen(record: record));
    expect(find.text('60 s', skipOffstage: false), findsNWidgets(2));
    expect(find.text('-20 kg × 8', skipOffstage: false), findsNWidgets(2));
  });
  testWidgets('Muskel länger ohne Belastung, aber mit Sätzen diese Woche, widerspricht sich nicht', (tester) async {
    GymSession bench(int daysAgo, int sets) {
      final start = DateTime.now().subtract(Duration(days: daysAgo));
      return GymSession(
        workoutKey: null,
        title: 'Push',
        start: start,
        exercises: [
          LoggedExercise(
            exerciseID: 'bankdruecken',
            name: 'Bankdrücken',
            group: MuscleGroup.chest,
            sets: [for (var set = 0; set < sets; set++) LoggedSet(reps: 8, weightKg: 80)..done = true],
          ),
        ],
      )..end = start.add(const Duration(minutes: 40));
    }

    final container = await openGym(tester, stored: bench(20, 6));
    unawaited(container.read(gymRepositoryProvider).save(bench(1, 3)));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump();
    Navigator.of(tester.element(find.byType(GymScreen))).pop();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gym'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
    unawaited(
      Navigator.of(tester.element(find.byType(Scaffold).last))
          .push(MaterialPageRoute<void>(builder: (_) => const GymAnalysisScreen())),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Trizeps'), 300, scrollable: find.byType(Scrollable).last);
    final row = find.ancestor(of: find.text('Trizeps'), matching: find.byType(ListTile));
    expect(find.descendant(of: row, matching: find.textContaining('seither nur mitbelastet')), findsOneWidget);
    expect(find.descendant(of: row, matching: find.textContaining('länger nicht trainiert')), findsNothing);
  });

  testWidgets('Einheit berichtigen: Haltezeit in Sekunden, Unterstützung mit Gewicht', (tester) async {
    await openGym(tester);
    await show(tester, GymSessionEditScreen(session: holdAndAssisted()));
    InputDecoration field(String key) => tester
        .widget<TextField>(find.descendant(of: find.byKey(ValueKey(key)), matching: find.byType(TextField)))
        .decoration!;
    final session = tester.widget<GymSessionEditScreen>(find.byType(GymSessionEditScreen)).session;
    final pullUp = session.exercises.first.sets.first;
    final plank = session.exercises.last.sets.first;
    expect(field('gym:wdh-${pullUp.id}').suffixText, 'Wdh.');
    final assisted = find.descendant(of: find.byKey(ValueKey('gym:kg-${pullUp.id}')), matching: find.text('-20'));
    expect(assisted, findsOneWidget);
    await tester.scrollUntilVisible(
      find.byKey(ValueKey('gym:wdh-${plank.id}')),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    expect(field('gym:wdh-${plank.id}').suffixText, 's');
    expect(find.bySemanticsLabel('Satz 1, Dauer'), findsOneWidget);
  });

  testWidgets('Fortschritt: Halteübungen in Sekunden', (tester) async {
    final container = await openGym(tester);
    final gym = container.read(gymControllerProvider)
      ..progress = [
        ExerciseProgress(
          exerciseID: 'plank',
          name: ExerciseLibrary.byID['plank']!.name,
          group: MuscleGroup.core,
          lastDay: const CalendarDay(2026, 10, 1),
          daysSince: 2,
          weightKg: 0,
          reps: [60, 45],
          target: const IntRange(20, 60),
          sessions: 3,
          status: ProgressStatus.check,
        ),
      ];
    expect(gym.progress, hasLength(1));
    await show(tester, const GymAnalysisScreen());
    final list = find.descendant(of: find.byType(GymAnalysisScreen), matching: find.byType(Scrollable)).first;
    await tester.scrollUntilVisible(find.textContaining('60/45'), 300, scrollable: list);
    expect(find.text('Körpergewicht × 60/45 s · Ziel 20–60 s'), findsOneWidget);
  });
}
