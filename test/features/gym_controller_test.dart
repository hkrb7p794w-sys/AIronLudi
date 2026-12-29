// Port von `GymViewModelTests`.
import 'dart:async';

import 'package:aironludi/data/db/database.dart';
import 'package:aironludi/data/repositories/gym_repository.dart';
import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/features/gym/active_workout_screen.dart';
import 'package:aironludi/features/gym/gym_controller.dart';
import 'package:aironludi/services/gym/rest_alarm.dart';
import 'package:aironludi/services/health/health_writer.dart';
import 'package:coach_core/coach_core.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

final class StubWriter implements WorkoutSaving {
  bool available = true;
  final List<GymSession> saved = [];
  Object? error;

  @override
  Future<bool> get isAvailable async => available;

  @override
  Future<void> save(GymSession session) async {
    if (error case final error?) throw error;
    saved.add(session);
  }
}

final class SlowWriter implements WorkoutSaving {
  final started = Completer<void>();
  final release = Completer<void>();

  @override
  Future<bool> get isAvailable async => true;

  @override
  Future<void> save(GymSession session) {
    started.complete();
    return release.future;
  }
}

void main() {
  late CoachDatabase db;
  late SettingsStore store;
  late GymRepository repository;
  late FakeRestAlarm alarm;

  /// Donnerstag, 22.10.2026: laut Plan flexible Beineinheit (Di/Do), wenn Dienstag nichts geloggt ist.
  final now = DateTime(2026, 10, 22, 12);

  setUpAll(() => initializeDateFormatting('de_DE'));

  setUp(() async {
    db = CoachDatabase(NativeDatabase.memory());
    store = await SettingsStore.open(db);
    repository = GymRepository(db);
    alarm = FakeRestAlarm();
  });

  tearDown(() async {
    await store.close();
    await db.close();
  });

  GymController controller() => GymController(store: store, alarm: alarm, sound: alarm, clock: () => now);

  group('Gym-Überarbeitung vom 23.12.2026', () {
    final earlier = GymSession(
      workoutKey: null,
      title: 'Krafttraining',
      start: now.subtract(const Duration(days: 3)),
      exercises: [
        LoggedExercise(
          exerciseID: 'bankdruecken',
          name: 'Bankdrücken',
          group: MuscleGroup.chest,
          sets: [LoggedSet(reps: 8, weightKg: 80), LoggedSet(reps: 8, weightKg: 80)],
        ),
      ],
    );

    GymController running() => controller()
      ..update(sessions: [earlier], activities: const [], days: const [], gym: GymSettings(), now: now)
      ..startEmpty(now: now)
      ..addExercises([ExerciseLibrary.byID['bankdruecken']!, ExerciseLibrary.byID['klimmzug']!]);

    test('mehrere Übungen auf einmal, Werte für die folgenden offenen Sätze', () {
      final gym = running();
      expect(gym.active!.exercises.map((exercise) => exercise.exerciseID), ['bankdruecken', 'klimmzug']);
      final bench = gym.active!.exercises.first;
      gym
        ..setWeight(70, set: 2, of: bench.id)
        ..complete(set: 1, of: bench.id)
        ..setWeight(82.5, set: 0, of: bench.id);
      final before = gym.active!.exercises.first.sets[1].weightKg;
      expect(gym.followingOpenSets(set: 0, of: bench.id), [2]);
      gym.copyToFollowing(set: 0, of: bench.id, reps: false);
      final sets = gym.active!.exercises.first.sets;
      expect(sets[1].weightKg, before, reason: 'erledigte Sätze bleiben');
      expect(sets[2].weightKg, 82.5);
      gym.dispose();
    });

    test('Bestwert beim Abhaken, weg beim Zurücknehmen und in der nächsten Einheit', () {
      final gym = running();
      final id = gym.active!.exercises.first.id;
      gym
        ..setWeight(85, set: 0, of: id)
        ..complete(set: 0, of: id);
      expect(gym.recordLabel, 'Neues Höchstgewicht: 85 kg');
      expect(gym.recordSets, hasLength(1));
      gym.toggleDone(set: 0, of: id);
      expect(gym.recordLabel, isNull);
      expect(gym.recordSets, isEmpty);
      gym
        ..complete(set: 0, of: id)
        ..startEmpty(now: now);
      expect(gym.recordLabel, isNull);
      expect(gym.recordSets, isEmpty);
      gym.dispose();
    });

    test('erneut trainieren: gleiche Übungen und Sätze, nichts abgehakt, eigene Einheit', () {
      final gym = running();
      final draft = gym.draftRepeat(earlier);
      expect(draft.id, isNot(earlier.id));
      expect(draft.exercises.single.exerciseID, 'bankdruecken');
      expect(draft.exercises.single.sets, hasLength(2));
      expect(draft.doneSetCount, 0);
      gym.dispose();
    });
  });

  test('Plan wählt Beine und befüllt aus der Progression', () {
    final gym = controller();
    const monday = CalendarDay(2026, 10, 19);
    final press = LoggedExercise(
      exerciseID: 'beinpresse',
      name: 'Beinpresse',
      group: MuscleGroup.legs,
      sets: [LoggedSet(reps: 12, weightKg: 149), LoggedSet(reps: 12, weightKg: 149)],
    );
    final old = GymSession(
      workoutKey: 'legs',
      title: 'Lower',
      start: monday.adding(-6).referenceDate,
      exercises: [press],
    );
    gym.update(sessions: [old], activities: const [], days: const [], now: now);

    expect(gym.todayWorkout?.key, 'legs');
    gym.startWorkout(gym.todayWorkout!, now: now);
    final active = gym.active!;
    final legPress = active.exercises.firstWhere((exercise) => exercise.exerciseID == 'beinpresse');
    expect(legPress.sets.length, 2);
    expect(legPress.sets.every((set) => set.weightKg == 154 && set.reps == 8 && !set.done), isTrue);
    final curl = active.exercises.firstWhere((exercise) => exercise.exerciseID == 'beinbeugen');
    expect(curl.sets.first.weightKg, 110);
    expect(curl.sets.first.reps, 12);
  });

  test('angepasster Trainingsplan ersetzt die Vorlage beim Start (Push ohne Planks, mit Beinheben)', () {
    // Montag, 19.10.2026: laut Plan Push.
    final monday = DateTime(2026, 10, 19, 12);
    final gym = controller();
    gym.update(sessions: const [], activities: const [], days: const [], now: monday);
    final workout = gym.todayWorkout!;
    expect(workout.key, 'push');

    // Ohne eigenen Plan: Vorlage mit Planks.
    gym.startWorkout(workout, now: monday);
    expect(gym.active!.exercises.map((exercise) => exercise.exerciseID), contains('plank'));
    gym.cancelActive();

    // Push unter „Trainingspläne“ geändert: Planks raus, Beinheben als letzte Übung.
    final push = RoutineTemplates.gymBook.firstWhere((routine) => routine.name == WorkoutNames.push);
    push.items
      ..removeWhere((item) => item.exerciseID == 'plank')
      ..add(RoutineItem.fromExercise(ExerciseLibrary.byID['beinheben']!, sets: 2));
    final pull = RoutineTemplates.gymBook.firstWhere((routine) => routine.name == WorkoutNames.pull);
    final settings = GymSettings()..routines = [pull, push];
    gym.update(sessions: const [], activities: const [], days: const [], gym: settings, now: monday);
    expect(gym.routineFor(workout), same(push));

    gym.startWorkout(gym.todayWorkout!, now: monday);
    final active = gym.active!;
    expect(active.exercises.map((exercise) => exercise.exerciseID), [for (final item in push.items) item.exerciseID]);
    expect(active.exercises.map((exercise) => exercise.exerciseID), isNot(contains('plank')));
    expect(active.exercises.last.exerciseID, 'beinheben');
    expect(active.exercises.last.sets, hasLength(2));
    // Schlüssel des Plans: Vergleich mit dem letzten Push und Wochenplan passen weiter.
    expect(active.workoutKey, 'push');
    expect(active.title, WorkoutNames.push);
    gym.cancelActive();

    // Andere Einheiten ohne eigenen Plan gleichen Namens bleiben die Vorlage.
    gym.startWorkout(gym.plan.workout('legs')!, now: monday);
    expect(gym.active!.workoutKey, 'legs');
    expect(gym.active!.exercises.first.exerciseID, 'beinbeugen');
  });

  test('Beenden speichert erledigte Sätze und trägt in Health ein', () async {
    final gym = controller();
    gym.update(sessions: const [], activities: const [], days: const [], now: now);
    gym.startEmpty(now: now);
    gym.addExercise(ExerciseLibrary.byID['bankdruecken']!);
    final exercise = gym.active!.exercises.first;
    gym.setWeight(50, set: 0, of: exercise.id);
    // Nur dieser Satz (WorkoutEdits.setWeight); der Swift-Test erwartete noch das frühere Mitziehen, siehe decisions.md.
    expect([for (final set in gym.active!.exercises.first.sets) set.weightKg], [50, 0, 0]);
    gym.toggleDone(set: 0, of: exercise.id, now: now);
    expect(gym.restEndsAt, now.add(const Duration(seconds: 120)));
    expect(alarm.scheduled.last, now.add(const Duration(seconds: 120)));

    final writer = StubWriter();
    await gym.finish(repository: repository, writer: writer, now: now.add(const Duration(minutes: 30)));

    expect(gym.active, isNull);
    final records = await repository.all();
    expect(records.length, 1);
    expect(records.first.savedToHealth, isTrue);
    expect(records.first.session.exercises.first.sets.length, 1);
    expect(writer.saved.length, 1);
    expect(gym.message?.startsWith('Gespeichert und in Apple Health eingetragen.'), isTrue);
  });

  test('laufende Einheit übersteht den Neustart', () async {
    final first = controller()..startEmpty(now: now);
    await Future<void>.delayed(Duration.zero);
    expect(controller().active?.title, 'Krafttraining');
    first.cancelActive();
    await Future<void>.delayed(Duration.zero);
    expect(controller().active, isNull);
  });

  test('ohne erledigten Satz nichts zu speichern', () async {
    final gym = controller()..startEmpty(now: now);
    await gym.finish(repository: repository, writer: StubWriter(), now: now);
    expect(gym.message, contains('Noch kein Satz'));
    expect(gym.active, isNotNull);
  });

  test('Routine startet mit den letzten Werten und speichert RIR', () {
    final gym = controller();
    final last = GymSession(
      workoutKey: null,
      title: 'Ganzkörper A',
      start: now.subtract(const Duration(days: 3)),
      exercises: [
        LoggedExercise(
          exerciseID: 'goblet_squat',
          name: 'Goblet Squat',
          group: MuscleGroup.legs,
          sets: [LoggedSet(reps: 10, weightKg: 16), LoggedSet(reps: 9, weightKg: 16)],
        ),
      ],
    );
    final routine = Routine(
      name: 'Ganzkörper A',
      items: [
        RoutineItem(
          exerciseID: 'goblet_squat',
          name: 'Goblet Squat',
          sets: 3,
          lowerReps: 8,
          upperReps: 12,
          restSeconds: 120,
        ),
      ],
    );
    final settings = GymSettings()..routines = [routine];
    gym.update(sessions: [last], activities: const [], days: const [], gym: settings, now: now);
    expect(gym.lastTime('goblet_squat'), startsWith('Zuletzt am '));

    gym.startRoutine(routine, now: now);
    final exercise = gym.active!.exercises.first;
    expect(exercise.sets.length, 3);
    expect(exercise.sets.every((set) => set.weightKg == 16), isTrue);
    // Der dritte Satz hat beim letzten Mal gefehlt.
    expect(gym.previousSets(exercise).map((set) => set?.reps), [10, 9, null]);
    expect(exercise.group, MuscleGroup.legs);
    expect(exercise.restSeconds, 120);
    gym.toggleDone(set: 0, of: exercise.id, now: now);
    gym.setRIR(2, set: 0, of: exercise.id);
    expect(gym.active!.exercises.first.sets.first.rir, 2);
    expect(gym.hints, isNotEmpty);
  });

  test('Gewichte automatisch anpassen lässt sich abschalten', () {
    LoggedExercise squat(double weight) => LoggedExercise(
      exerciseID: 'goblet_squat',
      name: 'Goblet Squat',
      group: MuscleGroup.legs,
      sets: [
        LoggedSet(reps: 10, weightKg: weight),
        LoggedSet(reps: 9, weightKg: weight),
      ],
    );
    RoutineItem item({double? weightKg}) => RoutineItem(
      exerciseID: 'goblet_squat',
      name: 'Goblet Squat',
      sets: 2,
      lowerReps: 8,
      upperReps: 12,
      restSeconds: 90,
      weightKg: weightKg,
    );
    // Letzte Einheit vor 30 Tagen: mit Anpassung Wiedereinstieg mit etwa 10 % weniger.
    final old = GymSession(
      workoutKey: null,
      title: 'Ganzkörper A',
      start: now.subtract(const Duration(days: 30)),
      exercises: [squat(20)],
    );
    final planned = Routine(name: 'Ganzkörper A', items: [item(weightKg: 22)]);
    final unplanned = Routine(name: 'Ganzkörper B', items: [item()]);

    final gym = controller();
    final settings = GymSettings();
    gym.update(sessions: [old], activities: const [], days: const [], gym: settings, now: now);
    gym.startRoutine(planned, now: now);
    expect(gym.active!.exercises.first.sets.first.weightKg, 17.5);
    gym.cancelActive();

    // Aus: Gewicht aus der Routine, ohne eines wie beim letzten Mal.
    settings.adjustsWeights = false;
    gym.update(sessions: [old], activities: const [], days: const [], gym: settings, now: now);
    gym.startRoutine(planned, now: now);
    expect(gym.active!.exercises.first.sets.map((set) => set.weightKg), [22, 22]);
    gym.cancelActive();
    gym.startRoutine(unplanned, now: now);
    expect(gym.active!.exercises.first.sets.map((set) => (set.weightKg, set.reps)), [(20, 10), (20, 9)]);
  });

  test('Im Plan eingetragenes Startgewicht gilt vor dem Verlauf, bis die Übung damit trainiert wurde', () {
    // Rückmeldung vom 15.12.2026: neuer Plan mit Bankdrücken 15 kg startete mit 52,5 kg aus dem Verlauf.
    GymSession bench(double weight, DateTime start) => GymSession(
      workoutKey: null,
      title: 'Push',
      start: start,
      exercises: [
        LoggedExercise(
          exerciseID: 'bankdruecken',
          name: 'Bankdrücken',
          group: MuscleGroup.chest,
          sets: [
            LoggedSet(reps: 10, weightKg: weight),
            LoggedSet(reps: 9, weightKg: weight),
          ],
        ),
      ],
    );
    RoutineItem item({DateTime? setAt}) => RoutineItem(
      exerciseID: 'bankdruecken',
      name: 'Bankdrücken',
      sets: 2,
      lowerReps: 6,
      upperReps: 10,
      restSeconds: 120,
      weightKg: 15,
      weightSetAt: setAt,
    );
    final history = bench(52.5, now.subtract(const Duration(days: 3)));
    final edited = Routine(
      name: 'Jana',
      items: [item(setAt: now.subtract(const Duration(hours: 1)))],
    );
    final template = Routine(name: 'Vorlage', items: [item()]);

    final gym = controller();
    gym.update(sessions: [history], activities: const [], days: const [], gym: GymSettings(), now: now);
    gym.startRoutine(edited, now: now);
    expect(gym.active!.exercises.first.sets.map((set) => (set.weightKg, set.reps)), [(15, 10), (15, 10)]);
    gym.cancelActive();

    // Ohne Zeitpunkt (Vorlage, KI, ältere Daten) wie bisher aus dem Verlauf.
    gym.startRoutine(template, now: now);
    expect(gym.active!.exercises.first.sets.first.weightKg, 52.5);
    gym.cancelActive();

    // Nach einer Einheit mit der Übung rechnet wieder die Progression mit dem Verlauf.
    final trained = bench(15, now.subtract(const Duration(minutes: 30)));
    gym.update(sessions: [history, trained], activities: const [], days: const [], gym: GymSettings(), now: now);
    gym.startRoutine(edited, now: now);
    expect(gym.active!.exercises.first.sets.first.weightKg, 15);
    expect(edited.items.single.pendingStartWeight([history, trained]), isNull);
  });

  test('Ent-Haken lässt die Pause laufen und lässt sich rückgängig machen', () {
    final gym = controller();
    gym.update(sessions: const [], activities: const [], days: const [], now: now);
    gym.startEmpty(now: now);
    gym.addExercise(ExerciseLibrary.byID['bankdruecken']!);
    final exercise = gym.active!.exercises.first;
    gym.complete(set: 0, of: exercise.id, now: now);
    gym.complete(set: 1, of: exercise.id, now: now);
    final rest = gym.restEndsAt;
    expect(rest, isNotNull);

    // Versehentlich den ersten Satz ent-haken: Pause läuft weiter, Rückgängig stellt ihn wieder her.
    gym.toggleDone(set: 0, of: exercise.id, now: now);
    expect(gym.restEndsAt, rest);
    expect(gym.active!.exercises.first.sets[0].done, isFalse);
    expect(gym.undoLabel, 'Satz 1 wieder offen');
    gym.undo();
    expect(gym.active!.exercises.first.sets[0].done, isTrue);
    expect(gym.undoLabel, isNull);
  });

  test('Beenden kann vergessene Sätze abhaken', () async {
    final gym = controller();
    gym.update(sessions: const [], activities: const [], days: const [], now: now);
    gym.startEmpty(now: now);
    gym.addExercise(ExerciseLibrary.byID['bankdruecken']!);
    final exercise = gym.active!.exercises.first;
    gym.complete(set: 0, of: exercise.id, now: now);
    await gym.finish(
      repository: repository,
      writer: StubWriter(),
      completingOpenSets: true,
      now: now.add(const Duration(minutes: 30)),
    );
    expect(gym.active, isNull);
    expect(gym.finished?.summary.doneSets, 3);
    expect(gym.finished?.summary.minutes, 30);
  });

  test('Vergessen zu beenden: Ende ist der letzte Satz, auch aus einer älteren Version', () async {
    for (final known in [true, false]) {
      final gym = controller();
      gym.update(sessions: const [], activities: const [], days: const [], now: now);
      gym.startEmpty(now: now);
      gym.addExercise(ExerciseLibrary.byID['bankdruecken']!);
      final exercise = gym.active!.exercises.first;
      gym.complete(set: 0, of: exercise.id, now: now.add(const Duration(minutes: 40)));
      if (!known) gym.active!.lastSetAt = null;
      final saved = await gym.finish(
        repository: repository,
        writer: StubWriter(),
        now: now.add(const Duration(hours: 20)),
      );
      final minutes = known ? 40 : 3;
      expect(saved!.end, now.add(Duration(minutes: minutes)));
      expect(gym.finished?.summary.minutes, minutes);
    }
  });

  test('Rückgängig gibt es nur bis zum nächsten Satz, sonst ginge er verloren', () {
    final gym = controller();
    gym.update(sessions: const [], activities: const [], days: const [], now: now);
    gym.startEmpty(now: now);
    gym.addExercise(ExerciseLibrary.byID['bankdruecken']!);
    final id = gym.active!.exercises.first.id;
    gym.complete(set: 0, of: id, now: now);
    gym.toggleDone(set: 0, of: id, now: now);
    expect(gym.undoLabel, isNotNull);
    gym.complete(set: 1, of: id, now: now);
    expect(gym.undoLabel, isNull);
    gym.undo();
    expect(gym.active!.exercises.first.sets[1].done, isTrue);
  });

  test('Doppelt „Beenden“ speichert die Einheit einmal', () async {
    final gym = controller();
    gym.update(sessions: const [], activities: const [], days: const [], now: now);
    gym.startEmpty(now: now);
    gym.addExercise(ExerciseLibrary.byID['bankdruecken']!);
    gym.complete(set: 0, of: gym.active!.exercises.first.id, now: now);
    final writer = StubWriter();
    await Future.wait([for (var tap = 0; tap < 2; tap++) gym.finish(repository: repository, writer: writer, now: now)]);
    expect(writer.saved, hasLength(1));
  });

  test('Körpergewicht: mit dem Ziel erreicht bleiben die letzten Wiederholungen stehen', () {
    final gym = controller();
    final item = ExerciseLibrary.byID.values.firstWhere((item) => item.id == 'klimmzug');
    GymSession old(int days) => GymSession(
      workoutKey: null,
      title: 'Pull',
      start: now.subtract(Duration(days: days)),
      exercises: [
        LoggedExercise(
          exerciseID: item.id,
          name: item.name,
          group: item.group,
          sets: [for (var set = 0; set < 3; set++) LoggedSet(reps: 20, weightKg: 0, done: true)],
        ),
      ],
    );
    gym.update(sessions: [old(3), old(7)], activities: const [], days: const [], now: now);
    gym.startEmpty(now: now);
    gym.addExercise(item);
    expect(gym.active!.exercises.first.sets.map((set) => set.reps), everyElement(20));
  });

  test('Pause: ±15 s, Ende mit Ton nur pünktlich, Stoppuhr für Halteübungen', () {
    final gym = controller();
    gym.update(sessions: const [], activities: const [], days: const [], now: now);
    gym.startEmpty(now: now);
    gym.addExercise(ExerciseLibrary.byID['bankdruecken']!);
    final exercise = gym.active!.exercises.first;
    gym.complete(set: 0, of: exercise.id, now: now);
    final remembered = gym.adjustRestAndRemember(15, now: now);
    expect(remembered?.seconds, 135);
    expect(gym.restEndsAt, now.add(const Duration(seconds: 135)));
    gym.restFinished(now.add(const Duration(seconds: 135)), now: now.add(const Duration(seconds: 200)));
    expect(alarm.played, isEmpty);
    expect(gym.restEndsAt, isNull);

    gym.startHold(set: 1, of: exercise.id, now: now);
    gym.stopHold(now: now.add(const Duration(seconds: 42)));
    expect(gym.active!.exercises.first.sets[1].reps, 42);
    expect(gym.active!.exercises.first.sets[1].done, isTrue);
    gym.correctHold(-2);
    expect(gym.active!.exercises.first.sets[1].reps, 40);
    gym.restFinished(gym.restEndsAt!, now: gym.restEndsAt);
    expect(alarm.played, [RestSound.chime]);
  });

  group('Laufende Einheit', () {
    GymController benchPress() => controller()
      ..update(sessions: const [], activities: const [], days: const [], gym: GymSettings(), now: now)
      ..startEmpty(now: now)
      ..addExercise(ExerciseLibrary.byID['bankdruecken']!);

    test('Supersatz mit übersprungener Partnerübung: Pause statt Sprung', () {
      final gym = benchPress()..addExercise(ExerciseLibrary.byID['klimmzug']!);
      final [bench, pullUp] = gym.active!.exercises;
      gym
        ..toggleSuperset(bench.id)
        ..skip(pullUp.id)
        ..complete(set: 0, of: bench.id, now: now);
      expect(gym.focusExerciseID, bench.id);
      expect(gym.restEndsAt, isNotNull);
      gym.dispose();
    });

    test('neue Einheit ohne alte Meldung', () async {
      final gym = benchPress();
      await gym.finish(repository: repository, writer: StubWriter(), now: now);
      expect(gym.message, isNotNull);
      gym.startEmpty(now: now);
      expect(gym.message, isNull);
      gym.dispose();
    });

    test('Abgleich der alten Einheit meldet sich nicht in der neuen', () async {
      final gym = benchPress();
      gym.complete(set: 0, of: gym.active!.exercises.first.id, now: now);
      final writer = SlowWriter();
      final finishing = gym.finish(repository: repository, writer: writer, now: now);
      await writer.started.future;
      final summary = gym.finished!;
      gym.startEmpty(now: now);
      writer.release.complete();
      await finishing;
      expect(gym.message, isNull);
      expect(summary.status, startsWith('Gespeichert und in Apple Health eingetragen.'));
      gym.dispose();
    });

    test('Satz löschen: RIR-Frage folgt dem erledigten Satz oder verschwindet', () {
      final gym = benchPress();
      final id = gym.active!.exercises.first.id;
      gym
        ..complete(set: 1, of: id, now: now)
        ..removeSet(0, from: id);
      expect(gym.lastDone, (exercise: id, set: 0));
      gym.removeSet(0, from: id);
      expect(gym.lastDone, isNull);
      gym.undo();
      expect(gym.lastDone, (exercise: id, set: 0));
      gym.dispose();
    });

    test('Aufwärmsätze und Löschen: die Haltezeit landet im gestarteten Satz', () {
      final gym = benchPress();
      final exercise = gym.active!.exercises.first;
      for (var set = 0; set < 3; set++) {
        gym.setWeight(80, set: set, of: exercise.id);
      }
      final held = exercise.sets.first;
      gym
        ..startHold(set: 0, of: exercise.id, now: now)
        ..insertWarmUp(exercise.id, level: null);
      final position = gym.active!.exercises.first.sets.indexWhere((set) => set.id == held.id);
      expect(position, greaterThan(0));
      expect(gym.hold, (exercise: exercise.id, set: position, start: now));
      gym.stopHold(now: now.add(const Duration(seconds: 42)));
      final sets = gym.active!.exercises.first.sets;
      expect((sets[position].reps, sets[position].done), (42, true));
      expect(sets.where((set) => set.done), hasLength(1));

      gym
        ..startHold(set: position + 1, of: exercise.id, now: now)
        ..removeSet(position + 1, from: exercise.id);
      expect(gym.hold, isNull);
      gym.stopHold(now: now.add(const Duration(seconds: 50)));
      expect(gym.active!.exercises.first.sets.where((set) => set.done), hasLength(1));
      gym.dispose();
    });

    test('Haltesatz nach Aufwärmsätzen: Live-Aktivität und Fokus-Karte meinen denselben Satz', () {
      final gym = benchPress();
      final exercise = gym.active!.exercises.first;
      for (var set = 0; set < 3; set++) {
        gym.setWeight(80, set: set, of: exercise.id);
      }
      final held = exercise.sets.first;
      gym
        ..startHold(set: 0, of: exercise.id, now: now)
        ..insertWarmUp(exercise.id, level: null);
      final session = gym.active!;
      final position = session.exercises.first.sets.indexWhere((set) => set.id == held.id);
      expect(position, greaterThan(0));
      gym.complete(set: position + 1, of: exercise.id, now: now);
      final focused = focusTarget(session, gym.focusExerciseID, holding: gym.holding)!;
      expect(focused.set, position);
      expect(gym.currentPosition!.set, position);
      expect(gym.liveState(now: now)!.setNumber, position + 1);
      gym.completeCurrent(now: now);
      expect(gym.active!.exercises.first.sets[position].done, isTrue);
      expect(gym.hold, isNull);
      gym.dispose();
    });

    test('„Satz erledigt“ der Live-Aktivität übernimmt beim Haltesatz die gemessene Zeit', () {
      final gym = benchPress();
      final exercise = gym.active!.exercises.first;
      gym
        ..startHold(set: 0, of: exercise.id, now: now)
        ..completeCurrent(now: now.add(const Duration(seconds: 37)));
      final set = gym.active!.exercises.first.sets.first;
      expect((set.reps, set.done), (37, true));
      expect(gym.hold, isNull);
      gym.dispose();
    });

    test('eigene Zeit-Übung: die geteilte Einheit kennzeichnet sie', () async {
      final custom = ExerciseInfo.custom(
        name: 'Wandsitz',
        group: MuscleGroup.legs,
        equipment: Equipment.bodyweight,
        tracking: ExerciseTracking.time,
      );
      final gym = controller()..startEmpty(now: now);
      gym.gym = GymSettings()..addCustom(custom);
      gym.addExercise(custom);
      gym.complete(set: 0, of: gym.active!.exercises.single.id, now: now);
      await gym.finish(repository: repository, writer: StubWriter(), now: now.add(const Duration(minutes: 5)));
      expect(gym.finished!.share!.detail!.exercises.single.timed, isTrue);
      gym.dispose();
    });
  });
}
