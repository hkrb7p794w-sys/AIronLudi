// Gym-Reiter: Einstieg über Training, freies Training starten, letzte Einheiten und Auswertung.
import 'dart:async';

import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/activities/activity_parts.dart' show ZoneShareBar;
import 'package:aironludi/features/gym/active_workout_screen.dart';
import 'package:aironludi/features/gym/gym_heart_rate_view.dart';
import 'package:aironludi/features/gym/gym_providers.dart';
import 'package:aironludi/features/gym/gym_screen.dart';
import 'package:aironludi/features/gym/muscle_views.dart';
import 'package:aironludi/features/gym/workout_parts.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../app_test.dart' show app;

/// „Push“ wie aus GymBook übernommen, unter „Trainingspläne“ geändert: Planks raus, Beinheben als letzte Übung.
Routine editedPush() {
  final push = RoutineTemplates.gymBook.firstWhere((routine) => routine.name == WorkoutNames.push);
  push.items
    ..removeWhere((item) => item.exerciseID == 'plank')
    ..add(RoutineItem.fromExercise(ExerciseLibrary.byID['beinheben']!, sets: 2));
  return push;
}

void main() {
  Future<ProviderContainer> openGym(
    WidgetTester tester, {
    List<GymSession> sessions = const [],
    ProfileMode mode = ProfileMode.personal,
    List<Routine>? routines,
  }) async {
    // Bildschirm in iPhone-Größe, damit Ziffernblock und Pausenfeld ganz sichtbar sind.
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(await tester.runAsync(() => app(onboarded: true)) as Widget);
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(tester.element(find.byType(LiquidTabBar)));
    // Im Testzonen-Kontext speichern und echte Zeit vergehen lassen (`runAsync` um die Datenbank blockiert hier).
    for (final session in sessions) {
      unawaited(container.read(gymRepositoryProvider).save(session));
    }
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump();
    final settings = container.read(coachSettingsProvider);
    settings.profile = UserProfile(mode: mode, onboardingDone: true, sports: const [TrainingSport.strength]);
    if (routines != null) settings.gym = settings.gym..routines = routines;
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(LiquidTabBar), matching: find.text('Training')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Gym'), 200, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gym'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
    return container;
  }

  testWidgets('Saisonplan: Push startet mit dem geänderten Trainingsplan, nicht mit der Vorlage', (tester) async {
    final container = await openGym(tester, mode: ProfileMode.season, routines: [editedPush()]);
    expect(find.byType(GymScreen), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Andere Einheit wählen'), 200, scrollable: find.byType(Scrollable).last);
    await tester.tap(find.text('Andere Einheit wählen'));
    await tester.pumpAndSettle();
    // Eintrag im Menü (liegt über der Liste, die heute vielleicht auch „Push“ zeigt).
    await tester.tap(find.text(WorkoutNames.push).last);
    await tester.pumpAndSettle();
    // Erst die Vorschau, noch keine Einheit (Rückmeldung vom 23.12.2026).
    expect(find.byType(WorkoutPreviewScreen), findsOneWidget);
    expect(container.read(gymControllerProvider).active, isNull);
    await tester.tap(find.text('Training starten'));
    await tester.pumpAndSettle();

    expect(find.byType(ActiveWorkoutScreen), findsOneWidget);
    final active = container.read(gymControllerProvider).active!;
    expect(active.workoutKey, 'push');
    expect(active.exercises.map((exercise) => exercise.exerciseID), isNot(contains('plank')));
    expect(active.exercises.last.exerciseID, 'beinheben');
    expect(tester.takeException(), isNull);
    container.read(gymControllerProvider).cancelActive();
    await tester.pumpAndSettle();
  });

  testWidgets('Trainingsplan antippen: Vorschau, Übung nur für heute entfernen, dann starten', (tester) async {
    final push = editedPush();
    final container = await openGym(tester, routines: [push]);
    final gym = container.read(gymControllerProvider);
    final planned = push.items.length;
    await tester.tap(find.text('Trainingspläne'));
    await tester.pumpAndSettle();

    // Zurück aus der Vorschau startet nichts.
    await tester.tap(find.text(push.name));
    await tester.pumpAndSettle();
    expect(find.byType(WorkoutPreviewScreen), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(gym.active, isNull);

    await tester.tap(find.text(push.name));
    await tester.pumpAndSettle();
    final first = push.items.first;
    await tester.tap(find.byTooltip('${first.name} entfernen'));
    await tester.pumpAndSettle();
    expect(find.text(first.name), findsNothing);
    await tester.tap(find.text('Training starten'));
    await tester.pumpAndSettle();
    expect(find.byType(ActiveWorkoutScreen), findsOneWidget);
    expect(gym.active!.exercises, hasLength(planned - 1));
    expect(container.read(coachSettingsProvider).gym.routines.single.items, hasLength(planned));

    // Läuft schon eine Einheit mit erledigtem Satz, ersetzt sie ein anderer Plan nur nach Rückfrage.
    gym.toggleDone(set: 0, of: gym.active!.exercises.first.id);
    gym.skipRest();
    final running = gym.active!.id;
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Ausblenden'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Trainingspläne'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Starten'));
    await tester.pumpAndSettle();
    expect(find.text('Laufende Einheit ersetzen?'), findsOneWidget);
    await tester.tap(find.text('Abbrechen'));
    await tester.pumpAndSettle();
    expect(gym.active!.id, running);
    gym.cancelActive();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('Übungen ordnen: entfernen mit Rückgängig, Supersatz; Menü der Übung ohne Übergeordnetes', (
    tester,
  ) async {
    final container = await openGym(tester);
    await tester.tap(find.text('Freies Training'));
    await tester.pumpAndSettle();
    final gym = container.read(gymControllerProvider);
    for (final id in ['bankdruecken', 'kniebeuge', 'beinheben']) {
      gym.addExercise(ExerciseLibrary.byID[id]!);
    }
    final names = [for (final exercise in gym.active!.exercises) exercise.name];
    await tester.pumpAndSettle();
    await tester.tap(find.text('Liste'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Optionen für ${names.first}'));
    await tester.pumpAndSettle();
    expect(find.text('Ersetzen …'), findsOneWidget);
    expect(find.text('Reihenfolge ändern …'), findsNothing);
    expect(find.textContaining('Supersatz'), findsNothing);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Mehr'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Übungen ordnen …'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('${names[1]} entfernen'));
    await tester.pumpAndSettle();
    expect(gym.active!.exercises.map((exercise) => exercise.name), [names[0], names[2]]);
    await tester.tap(find.text('Rückgängig'));
    await tester.pumpAndSettle();
    expect(gym.active!.exercises.map((exercise) => exercise.name), names);

    await tester.tap(find.byTooltip('Supersatz: ${names[0]} mit ${names[1]}'));
    await tester.pumpAndSettle();
    expect(find.text('0/3 Sätze · Supersatz A1'), findsOneWidget);
    await tester.tap(find.byTooltip('Supersatz mit ${names[0]} auflösen'));
    await tester.pumpAndSettle();
    expect(gym.active!.exercises.every((exercise) => exercise.supersetID == null), isTrue);

    // Am Griff ziehen: erste Übung ans Ende.
    final handle = find.byIcon(Icons.drag_handle).first;
    await tester.timedDrag(handle, const Offset(0, 260), const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    expect(gym.active!.exercises.last.name, names.first);
    await tester.tap(find.text('Fertig'));
    await tester.pumpAndSettle();

    // Tippen auf den Namen öffnet die Übung auf der Fokus-Karte.
    await tester.tap(find.text(names[2]));
    await tester.pumpAndSettle();
    expect(find.text('Satz erledigt'), findsOneWidget);
    expect(gym.focusExerciseID, gym.active!.exercises.firstWhere((exercise) => exercise.name == names[2]).id);
    expect(tester.takeException(), isNull);
    gym.cancelActive();
    await tester.pumpAndSettle();
  });

  testWidgets('laufende Einheit: Satz erledigt, Pause mit RIR, Ziffernblock, Liste, beenden', (tester) async {
    final container = await openGym(tester);
    expect(find.byType(GymScreen), findsOneWidget);
    expect(find.textContaining('Lege unter „Trainingspläne“'), findsOneWidget);
    await tester.tap(find.text('Freies Training'));
    await tester.pumpAndSettle();
    expect(find.byType(ActiveWorkoutScreen), findsOneWidget);
    final gym = container.read(gymControllerProvider);
    expect(gym.active?.title, 'Krafttraining');
    gym.addExercise(ExerciseLibrary.byID['bankdruecken']!);
    await tester.pump();
    expect(find.text('Satz 1 von 3'), findsOneWidget);

    // Gewicht über den Ziffernblock: erste Taste ersetzt den alten Wert.
    await tester.tap(find.bySemanticsLabel(RegExp(r'^Gewicht:')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('6'));
    await tester.tap(find.text('0').last);
    await tester.pump();
    await tester.tap(find.text('Übernehmen'));
    await tester.pumpAndSettle();
    expect(gym.active!.exercises.first.sets.first.weightKg, 60);

    await tester.tap(find.text('Satz erledigt'));
    await tester.pump();
    expect(gym.active!.doneSetCount, 1);
    expect(find.text('Pause'), findsOneWidget);
    expect(find.textContaining('wie viele wären noch gegangen?'), findsOneWidget);
    await tester.tap(find.text('2'));
    await tester.pump();
    expect(gym.active!.exercises.first.sets.first.rir, 2);
    await tester.tap(find.bySemanticsLabel('Pause 15 Sekunden länger'));
    await tester.pump();
    expect(container.read(coachSettingsProvider).gym.restOverrides['bankdruecken'], 135);
    await tester.tap(find.text('Weiter'));
    await tester.pump();
    expect(gym.restEndsAt, isNull);

    await tester.tap(find.text('Liste'));
    await tester.pumpAndSettle();
    expect(find.text('Zuletzt'), findsOneWidget);
    expect(find.text('RIR 2'), findsOneWidget);
    expect(find.byTooltip('Satz abhaken'), findsNWidgets(2));

    await tester.tap(find.text('Beenden'));
    await tester.pumpAndSettle();
    expect(find.text('2 Sätze sind eingetragen, aber nicht abgehakt.'), findsOneWidget);
    await tester.tap(find.text('Nur abgehakte speichern'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pumpAndSettle();
    expect(gym.active, isNull);
    // Unter dem Ergebnis stehen „Mit Freunden teilen“ und „Fertig“.
    await tester.scrollUntilVisible(find.text('Fertig'), 300, scrollable: find.byType(Scrollable).first);
    expect(find.text('Mit Freunden teilen'), findsOneWidget);
    expect(find.text('Fertig'), findsOneWidget);
    await tester.ensureVisible(find.text('Fertig'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fertig'));
    await tester.pumpAndSettle();
    expect(find.byType(GymScreen), findsOneWidget);
  });

  // Puls vom Pulssender (Verbesserung 20): im Abschluss und in der gespeicherten Einheit.
  final pulse = HeartRateSummary(
    averageBpm: 118,
    maximumBpm: 162,
    seconds: 2700,
    maxHeartRate: 190,
    zoneSeconds: const [600, 900, 700, 400, 100, 0],
    minutes: [for (var minute = 0; minute < 45; minute++) minute == 20 ? null : 100 + minute],
  );

  testWidgets('Abschluss zeigt den Puls der Einheit', (tester) async {
    final semantics = tester.ensureSemantics();
    final container = await openGym(tester);
    await tester.tap(find.text('Freies Training'));
    await tester.pumpAndSettle();
    final gym = container.read(gymControllerProvider)
      ..heartRateFor = ((_) async => pulse)
      ..addExercise(ExerciseLibrary.byID['bankdruecken']!);
    await tester.pump();
    await tester.tap(find.text('Satz erledigt'));
    await tester.pump();
    await tester.tap(find.text('Weiter'));
    await tester.pump();
    await tester.tap(find.text('Beenden'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nur abgehakte speichern'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pumpAndSettle();
    expect(gym.active, isNull);
    expect(gym.finished?.heartRate, pulse);
    await tester.scrollUntilVisible(find.text('118 bpm'), 200, scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(find.byType(GymHeartRateView));
    await tester.pumpAndSettle();
    expect(find.text('Puls', skipOffstage: false), findsOneWidget);
    expect(find.text('162 bpm'), findsOneWidget);
    expect(find.text('45 min'), findsOneWidget);
    // Der Puls-Block ist für den Screenreader ein Eintrag: Kennzahlen, Zonen und Verlauf nacheinander.
    expect(
      find.bySemanticsLabel(
        RegExp(
          r'118 bpm\s+Durchschnitt[\s\S]*Zonen: Zone 1 43 Prozent, Zone 2 33 Prozent[\s\S]*'
          r'Pulsverlauf über 45 Minuten: zwischen 100 und 144',
        ),
      ),
      findsOneWidget,
    );
    expect(find.text('Zonen aus maximaler Herzfrequenz 190 bpm. Unter Zone 1: 10 min (Pausen).'), findsOneWidget);
    final saved = await tester.runAsync(() => container.read(gymRepositoryProvider).all());
    expect(saved!.single.session.heartRate, pulse);
    await tester.scrollUntilVisible(find.text('Fertig'), 300, scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(find.text('Fertig'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fertig'));
    await tester.pumpAndSettle();
    semantics.dispose();
  });

  testWidgets('gespeicherte Einheit mit Puls: Abschnitt „Puls“; ohne Puls kein Abschnitt', (tester) async {
    DateTime yesterday(int hour) => DateTime.now().subtract(const Duration(days: 1)).copyWith(hour: hour);
    LoggedExercise bench() => LoggedExercise(
      exerciseID: 'bankdruecken',
      name: 'Bankdrücken',
      group: MuscleGroup.chest,
      sets: [LoggedSet(reps: 10, weightKg: 60)],
    );
    final withPulse = GymSession(
      workoutKey: null,
      title: 'Mit Puls',
      start: yesterday(18),
      end: yesterday(18).add(const Duration(minutes: 45)),
      exercises: [bench()],
      heartRate: HeartRateSummary(averageBpm: 121, maximumBpm: 158, seconds: 2400, minutes: pulse.minutes),
    );
    final without = GymSession(
      workoutKey: null,
      title: 'Ohne Puls',
      start: yesterday(8),
      end: yesterday(8).add(const Duration(minutes: 30)),
      exercises: [bench()],
    );
    await openGym(tester, sessions: [withPulse, without]);
    await tester.tap(find.text('Mit Puls'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('121 bpm'), 200, scrollable: find.byType(Scrollable).last);
    expect(find.text('PULS'), findsOneWidget);
    expect(find.text('158 bpm'), findsOneWidget);
    expect(find.byType(ZoneShareBar), findsNothing, reason: 'ohne maximale Herzfrequenz keine Zonen');
    expect(find.textContaining('Ohne maximale Herzfrequenz keine Zonen'), findsOneWidget);
    Navigator.of(tester.element(find.byType(SessionDetailScreen))).pop();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ohne Puls'));
    await tester.pumpAndSettle();
    expect(find.text('PULS'), findsNothing);
    Navigator.of(tester.element(find.byType(SessionDetailScreen))).pop();
    await tester.pumpAndSettle();
  });

  testWidgets('letzte Einheiten und Auswertung mit Muskelkarte', (tester) async {
    final session = GymSession(
      workoutKey: null,
      title: 'Oberkörper',
      start: DateTime.now().subtract(const Duration(days: 1)),
      end: DateTime.now().subtract(const Duration(days: 1)).add(const Duration(minutes: 45)),
      exercises: [
        LoggedExercise(
          exerciseID: 'bankdruecken',
          name: 'Bankdrücken',
          group: MuscleGroup.chest,
          sets: [LoggedSet(reps: 10, weightKg: 60), LoggedSet(reps: 9, weightKg: 60)],
        ),
      ],
    );
    final container = await openGym(tester, sessions: [session]);
    expect(find.text('Oberkörper'), findsOneWidget);
    await tester.tap(find.text('Oberkörper'));
    await tester.pumpAndSettle();
    expect(find.byType(SessionDetailScreen), findsOneWidget);
    expect(find.text('45 min'), findsOneWidget);
    expect(find.text('60 kg × 10'), findsOneWidget);
    Navigator.of(tester.element(find.byType(SessionDetailScreen))).pop();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Auswertung'));
    await tester.pumpAndSettle();
    expect(find.byType(GymAnalysisScreen), findsOneWidget);
    expect(find.text('1 Woche in Folge trainiert'), findsOneWidget);
    await tester.scrollUntilVisible(find.byType(BodyMap), 200, scrollable: find.byType(Scrollable).first);
    expect(find.bySemanticsLabel(RegExp('Muskelkarte, Vorderseite: Brust')), findsOneWidget);

    // Kraft/Kardio/Dehnen: ohne Ausdauer- und Mobility-Einheiten ein Hinweis, „Erholung“ nur für Kraft.
    // Segmente in die Bildmitte holen (unten liegt die Tab-Leiste darüber).
    Future<void> tapSegment(String label) async {
      await tester.scrollUntilVisible(find.text(label), 200, scrollable: find.byType(Scrollable).first);
      await Scrollable.ensureVisible(tester.element(find.text(label)), alignment: 0.5);
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
    }

    await tapSegment('Kardio');
    await tester.pumpAndSettle();
    expect(find.text('Erholung'), findsNothing);
    await tester.scrollUntilVisible(
      find.text('Keine Lauf-, Rad- oder Schwimmeinheiten in den letzten 7 Tagen.'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.bySemanticsLabel(RegExp('Muskelkarte, .*: keine Muskeln beansprucht')), findsOneWidget);
    container.read(coachSettingsProvider).mobility = MobilitySettings()
      ..log = [
        MobilityLogEntry(day: CalendarDay.today(), minutes: 10, areas: const [MobilityArea.hips]),
      ];
    await tapSegment('Dehnen');
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Hüfte und Gesäß'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('10 min'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Muskelkarte, .*: Gesäß 10 min')), findsOneWidget);
    await tapSegment('Kraft');
    await tester.pumpAndSettle();
    expect(find.text('Erholung'), findsOneWidget);
  });
}
