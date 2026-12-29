// Gym-Überarbeitung vom 23.12.2026: letztes Mal je Satz, Bestwert sofort, Werte für folgende Sätze, Filter und leere
// Suche, eigene Übung ändern und löschen, Einheit wiederholen und als Trainingsplan speichern.
import 'dart:async';

import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/gym/active_workout_screen.dart';
import 'package:aironludi/features/gym/gym_library.dart';
import 'package:aironludi/features/gym/gym_providers.dart';
import 'package:aironludi/features/gym/gym_screen.dart';
import 'package:aironludi/features/gym/workout_parts.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../app_test.dart' show app;

GymSession earlier({int daysAgo = 3}) {
  final start = DateTime.now().subtract(Duration(days: daysAgo));
  return GymSession(
    workoutKey: null,
    title: 'Krafttraining',
    start: start,
    exercises: [
      LoggedExercise(
        exerciseID: 'bankdruecken',
        name: 'Bankdrücken',
        group: MuscleGroup.chest,
        sets: [LoggedSet(reps: 8, weightKg: 80), LoggedSet(reps: 6, weightKg: 77.5)],
      ),
    ],
  )..end = start.add(const Duration(minutes: 40));
}

void main() {
  Future<ProviderContainer> openGym(WidgetTester tester, {List<GymSession> sessions = const []}) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(await tester.runAsync(() => app(onboarded: true)) as Widget);
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(tester.element(find.byType(LiquidTabBar)));
    for (final session in sessions) {
      unawaited(container.read(gymRepositoryProvider).save(session));
    }
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump();
    container.read(coachSettingsProvider).profile = UserProfile(
      mode: ProfileMode.personal,
      onboardingDone: true,
      sports: const [TrainingSport.strength],
    );
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(LiquidTabBar), matching: find.text('Training')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gym'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
    return container;
  }

  testWidgets('Live-Einheit: letztes Mal je Satz, übernehmen, folgende Sätze, Bestwert sofort', (tester) async {
    final semantics = tester.ensureSemantics();
    final container = await openGym(tester, sessions: [earlier()]);
    await tester.tap(find.text('Freies Training'));
    await tester.pumpAndSettle();
    final gym = container.read(gymControllerProvider)..addExercise(ExerciseLibrary.byID['bankdruecken']!);
    await tester.pump();
    // Fokus: das Ziel vom letzten Mal steht direkt über der Eingabe.
    expect(find.text('Zuletzt 80 kg × 8').hitTestable(), findsOneWidget);

    await tester.tap(find.text('Liste'));
    await tester.pumpAndSettle();
    expect(find.text('80 × 8'), findsOneWidget);
    expect(find.text('77,5 × 6'), findsOneWidget);
    gym.setWeight(50, set: 1, of: gym.active!.exercises.first.id);
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Zuletzt 77,5 kg × 6'));
    await tester.pump();
    final sets = gym.active!.exercises.first.sets;
    expect((sets[1].weightKg, sets[1].reps), (77.5, 6));

    // Ziffernblock: 85 kg auch für die folgenden Sätze; die Wiederholungen bleiben je Satz.
    await tester.tap(find.bySemanticsLabel(RegExp(r'^Gewicht:')).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('8').last);
    await tester.tap(find.text('5').last);
    await tester.pump();
    await tester.tap(find.text('Auch für die 2 folgenden Sätze'));
    await tester.pump();
    await tester.tap(find.text('Übernehmen'));
    await tester.pumpAndSettle();
    expect(gym.active!.exercises.first.sets.map((set) => set.weightKg), [85, 85, 85]);
    expect(gym.active!.exercises.first.sets[1].reps, 6);

    await tester.tap(find.byTooltip('Satz abhaken').first);
    await tester.pump();
    expect(find.text('Neues Höchstgewicht: 85 kg'), findsOneWidget);
    expect(find.bySemanticsLabel('Satz 1, Bestwert'), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    expect(find.byType(RecordToast), findsNothing);
    expect(tester.takeException(), isNull);
    gym.cancelActive();
    await tester.pump();
    semantics.dispose();
  });

  testWidgets('Übungen: englischer Name, Gerätefilter, leere Suche mit Ausweg', (tester) async {
    final container = await openGym(tester, sessions: [earlier()]);
    await tester.tap(find.text('Übungen'));
    await tester.pumpAndSettle();
    expect(find.text('ZULETZT TRAINIERT'), findsOneWidget);
    final search = find.byType(TextField);
    await tester.enterText(search, 'bench press');
    await tester.pump();
    expect(find.descendant(of: find.byType(ListTile).first, matching: find.text('Bankdrücken')), findsOneWidget);
    expect(find.text('Bankdrücken'), findsOneWidget);

    // Nur mit Kurzhanteln zu Hause: Beinpresse fehlt, ein Tipp zeigt sie trotzdem.
    final settings = container.read(coachSettingsProvider);
    settings.gym = settings.gym..equipment = {...Equipment.homeDumbbells};
    await tester.enterText(search, 'leg press');
    await tester.pump();
    expect(find.text('Keine Übung für „leg press“ gefunden.'), findsOneWidget);
    await tester.tap(find.textContaining('Ohne Filter:'));
    await tester.pump();
    expect(find.textContaining('TREFFER'), findsOneWidget);
    await tester.tap(find.byTooltip('Suche leeren'));
    await tester.pump();
    expect(find.text('ZULETZT TRAINIERT'), findsOneWidget);
  });

  testWidgets('eigene Übung: anlegen, umbenennen, löschen', (tester) async {
    final container = await openGym(tester);
    final settings = container.read(coachSettingsProvider);
    await tester.tap(find.text('Übungen'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Eigene Übung'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Zugmaschine');
    await tester.pump();
    await tester.tap(find.text('Sichern'));
    await tester.pumpAndSettle();
    expect(find.text('EIGENE ÜBUNGEN'), findsOneWidget);
    await tester.tap(find.text('Zugmaschine'));
    await tester.pumpAndSettle();
    expect(find.byType(ExerciseDetailScreen), findsOneWidget);
    await tester.tap(find.byTooltip('Übung bearbeiten'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Name'), 'High Row');
    await tester.pump();
    await tester.tap(find.text('Sichern'));
    await tester.pumpAndSettle();
    expect(find.text('High Row'), findsOneWidget);
    expect(settings.gym.customExercises.single.id, 'eigen_zugmaschine');

    await tester.tap(find.byTooltip('Übung bearbeiten'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Übung löschen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Löschen'));
    await tester.pumpAndSettle();
    expect(settings.gym.customExercises, isEmpty);
    expect(find.byType(ExerciseLibraryScreen), findsOneWidget);
  });

  testWidgets('gespeicherte Einheit: als Trainingsplan speichern und erneut trainieren', (tester) async {
    final container = await openGym(tester, sessions: [earlier()]);
    final settings = container.read(coachSettingsProvider);
    await tester.scrollUntilVisible(find.text('Krafttraining'), 200, scrollable: find.byType(Scrollable).last);
    await tester.ensureVisible(find.text('Krafttraining'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Krafttraining'));
    await tester.pumpAndSettle();
    expect(find.byType(SessionDetailScreen), findsOneWidget);
    await tester.tap(find.text('Als Trainingsplan speichern'));
    await tester.pumpAndSettle();
    expect(find.byType(RoutineEditor), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Brusttag');
    await tester.pump();
    await tester.tap(find.text('Sichern'));
    await tester.pumpAndSettle();
    expect(settings.gym.routines.single.name, 'Brusttag');
    expect(settings.gym.routines.single.items.single.sets, 2);
    expect(find.text('„Brusttag“ steht jetzt unter „Trainingspläne“.'), findsOneWidget);

    await tester.tap(find.text('Erneut trainieren'));
    await tester.pumpAndSettle();
    expect(find.byType(WorkoutPreviewScreen), findsOneWidget);
    await tester.tap(find.text('Training starten'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(ActiveWorkoutScreen), findsOneWidget);
    final gym = container.read(gymControllerProvider);
    expect(gym.active!.exercises.single.exerciseID, 'bankdruecken');
    expect(gym.active!.exercises.single.sets, hasLength(2));
    expect(gym.active!.doneSetCount, 0);
    gym.cancelActive();
    await tester.pump();
  });

  testWidgets('Verlauf ohne Einheiten: Hinweis und Weg zurück', (tester) async {
    await openGym(tester);
    unawaited(
      Navigator.of(tester.element(find.byType(GymScreen)))
          .push(MaterialPageRoute<void>(builder: (_) => const GymHistoryScreen())),
    );
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pumpAndSettle();
    expect(find.textContaining('Hier stehen deine Einheiten'), findsOneWidget);
    await tester.tap(find.text('Zum Training'));
    await tester.pumpAndSettle();
    expect(find.byType(GymHistoryScreen), findsNothing);
  });
}
