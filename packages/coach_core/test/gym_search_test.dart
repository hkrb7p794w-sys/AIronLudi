// Suche mit englischen Namen und freier Wortfolge, Live-Bestwerte, letzte Sätze, Plan aus einer Einheit und eigene
// Übungen ändern (Gym-Überarbeitung vom 23.12.2026).
import 'package:coach_core/coach_core.dart';
import 'package:coach_core/src/gym/exercise_synonyms.dart';
import 'package:test/test.dart';

LoggedExercise bench(List<(double, int)> sets, {SetKind kind = SetKind.working, String id = 'bankdruecken'}) =>
    LoggedExercise(
      exerciseID: id,
      name: ExerciseLibrary.byID[id]!.name,
      group: ExerciseLibrary.byID[id]!.group,
      sets: [for (final (weight, reps) in sets) LoggedSet(reps: reps, weightKg: weight, kind: kind)],
      restSeconds: 150,
    );

GymSession session(int day, List<LoggedExercise> exercises) =>
    GymSession(workoutKey: null, title: 'Krafttraining', start: DateTime(2026, 12, day, 18), exercises: exercises);

void main() {
  List<String> ids(String text) => ExerciseLibrary.search(text).map((item) => item.id).toList();

  group('Suche', () {
    test('englische Namen und Abkürzungen', () {
      expect(ids('bench press').first, 'bankdruecken');
      expect(ids('lat pulldown').first, 'latziehen');
      expect(ids('deadlift').first, 'kreuzheben');
      expect(ids('rdl').first, 'rumaenisches_kreuzheben');
      expect(ids('skull crusher'), contains('trizeps_sz_liegend'));
      expect(ids('hip thrust').first, 'hueftstoss');
      expect(ids('Pull-Up').first, 'klimmzug');
      expect(ids('ohp').first, 'schulterdruecken');
    });

    test('Wörter in beliebiger Reihenfolge, Umlaute auch ausgeschrieben, Gerät und Muskel als Wort', () {
      expect(ids('schraegbank curl kurzhantel'), contains('curl_schraegbank'));
      expect(ids('BANKDRUECKEN').first, 'bankdruecken');
      expect(ids('kurzhantel brust'), containsAll(['kurzhantel_bankdruecken', 'fliegende']));
      expect(ids('kurzhantel brust'), isNot(contains('kniebeuge')));
      expect(ids('xyzzy'), isEmpty);
    });

    test('Muskelgruppe meint die Gruppe, nicht „Bankdrücken“', () {
      expect(ids('Rücken'), isNot(contains('bankdruecken')));
      expect(ExerciseLibrary.search('Rücken').where((item) => item.group == MuscleGroup.back), hasLength(57));
    });

    test('Filter nach Muskel und Gerät', () {
      final hits = ExerciseLibrary.search('', group: MuscleGroup.back, tool: Equipment.band);
      expect(hits, isNotEmpty);
      expect(hits.every((item) => item.group == MuscleGroup.back && item.equipment.contains(Equipment.band)), isTrue);
    });

    test('weitere Namen gehören zu vorhandenen Übungen und finden sie', () {
      for (final MapEntry(key: id, value: names) in exerciseSynonyms.entries) {
        expect(ExerciseLibrary.byID[id], isNotNull, reason: id);
        for (final name in names) {
          expect(ids(name), contains(id), reason: name);
        }
      }
    });
  });

  test('jedes Gerät hat Übungen für alle großen Muskeln: Band und Körpergewicht reichen aus', () {
    for (final group in [MuscleGroup.chest, MuscleGroup.back, MuscleGroup.shoulders, MuscleGroup.legs]) {
      expect(
        ExerciseLibrary.search('', group: group, tool: Equipment.band),
        isNotEmpty,
        reason: group.rawValue,
      );
    }
  });

  group('Live-Bestwert', () {
    final before = [
      session(1, [
        bench([(80, 8), (80, 7)]),
      ]),
    ];

    String? record(LoggedExercise exercise, {int set = 0, bool isTime = false}) => GymStats.liveRecord(
      exercise.sets[set],
      of: exercise,
      session: session(8, [exercise]),
      before: before,
      isTime: isTime,
    );

    test('mehr Gewicht, besseres 1RM, sonst nichts', () {
      expect(record(bench([(82.5, 5)])), 'Neues Höchstgewicht: 82,5 kg');
      expect(record(bench([(80, 10)])), 'Bestes geschätztes 1RM: 107 kg');
      expect(record(bench([(80, 8)])), isNull);
    });

    test('ein zweiter gleicher Satz ist kein neuer Rekord', () {
      expect(record(bench([(85, 5), (85, 5)]), set: 1), isNull);
    });

    test('Aufwärmsatz und erste Einheit zählen nicht', () {
      expect(record(bench([(100, 5)], kind: SetKind.warmup)), isNull);
      expect(record(bench([(100, 5)], id: 'kniebeuge')), isNull);
    });

    test('Körpergewicht und Haltezeit', () {
      final plank = bench([(0, 60)], id: 'plank');
      final longer = bench([(0, 75)], id: 'plank');
      expect(
        GymStats.liveRecord(
          longer.sets.first,
          of: longer,
          session: session(8, [longer]),
          before: [
            session(1, [plank]),
          ],
          isTime: true,
        ),
        'Neue Bestzeit: 75 s',
      );
      expect(
        GymStats.newRecords(
          session(8, [longer]),
          before: [
            session(1, [plank]),
          ],
        ),
        ['${longer.name}: 75 Sekunden – Bestwert'],
      );
    });
  });

  test('letzte Sätze, zuletzt trainierte Übungen und Gewicht je Wiederholungszahl', () {
    final sessions = [
      session(1, [
        bench([(80, 8)]),
      ]),
      session(4, [
        bench([(100, 5)], id: 'kniebeuge'),
        bench([(82.5, 6), (80, 8)]),
      ]),
    ];
    expect(GymStats.previousSets('bankdruecken', sessions: sessions).map((set) => set.weightKg), [82.5, 80]);
    expect(GymStats.previousSets('latziehen', sessions: sessions), isEmpty);
    expect(GymStats.recentExercises(sessions), ['kniebeuge', 'bankdruecken']);
    expect(GymStats.recentExercises(sessions, limit: 1), ['kniebeuge']);
    expect(GymStats.weightFor(oneRepMaxKg: 100, reps: 1), 100);
    expect(GymStats.weightFor(oneRepMaxKg: 100, reps: 10), 75);
  });

  test('Trainingsplan aus einer Einheit: Satzzahl, Bereich, Pause, Gewicht und Supersatz', () {
    final first = bench([(80, 8), (82.5, 7)])..supersetID = 'A';
    final second = bench([(0, 12)], id: 'liegestuetze')..supersetID = 'A';
    final heavy = bench([(140, 1), (140, 1)], id: 'kniebeuge');
    final skipped = bench([(50, 10)], id: 'latziehen')..sets.first.done = false;
    final routine = Routine.fromSession(session(1, [first, second, skipped, heavy]));
    expect(routine.items.map((item) => item.exerciseID), ['bankdruecken', 'liegestuetze', 'kniebeuge']);
    final [bankdruecken, liegestuetze, kniebeuge] = routine.items;
    expect((bankdruecken.sets, bankdruecken.weightKg, bankdruecken.restSeconds), (2, 82.5, 150));
    expect(bankdruecken.repRange, ExerciseLibrary.byID['bankdruecken']!.repRange);
    expect(bankdruecken.supersetWithNext, isTrue);
    expect(liegestuetze.supersetWithNext, isFalse);
    expect(liegestuetze.weightKg, isNull);
    // Einer-Wiederholungen liegen außerhalb des Bereichs der Bibliothek.
    expect((kniebeuge.lowerReps, kniebeuge.upperReps), (1, 1));
    expect(Routine.fromJson(routine.toJson()), routine);
  });

  test('eigene Übung ändern behält die Kennung, löschen räumt Pläne auf', () {
    final own = ExerciseInfo.custom(
      name: 'Zugmaschine',
      group: MuscleGroup.back,
      equipment: Equipment.machine,
      tracking: ExerciseTracking.weightReps,
    );
    final gym = GymSettings()
      ..addCustom(own)
      ..notes[own.id] = 'Sitz 4';
    gym.routines.add(
      Routine(
        name: 'Pull',
        items: [RoutineItem.fromExercise(own), RoutineItem.fromExercise(ExerciseLibrary.byID['latziehen']!)],
      ),
    );
    gym.updateCustom(
      ExerciseInfo.custom(
        id: own.id,
        name: 'High Row',
        group: MuscleGroup.back,
        equipment: Equipment.machine,
        tracking: ExerciseTracking.weightReps,
      ),
    );
    expect(gym.customExercises.single.id, 'eigen_zugmaschine');
    expect(gym.exercise(own.id)?.name, 'High Row');
    expect(gym.routines.single.items.first.name, 'High Row');
    expect(gym.routinesWith(own.id), hasLength(1));
    gym.removeCustom(own.id);
    expect(gym.exercise(own.id), isNull);
    expect(gym.routines.single.items.map((item) => item.exerciseID), ['latziehen']);
    expect(gym.notes, isEmpty);
  });
}
