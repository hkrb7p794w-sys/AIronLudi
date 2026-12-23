import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

void main() {
  final now = DateTime(2026, 12, 22, 20);
  GymSession draft({List<LoggedSet>? sets}) => GymSession(
    workoutKey: 'push',
    title: 'Push',
    start: DateTime(2026, 12, 21, 18),
    end: DateTime(2026, 12, 21, 19),
    lastSetAt: DateTime(2026, 12, 21, 18, 58),
    exercises: [
      LoggedExercise(
        exerciseID: 'bankdruecken',
        name: 'Bankdrücken',
        group: MuscleGroup.chest,
        sets: sets ?? [LoggedSet(reps: 8, weightKg: 80)],
      ),
      LoggedExercise(exerciseID: 'dips', name: 'Dips', group: MuscleGroup.chest, sets: []),
    ],
  );

  test('Beginn verschieben behält die Dauer; leere Übungen fallen weg', () {
    final session = draft();
    GymSessionEdit.moveStart(session, DateTime(2026, 12, 20, 9));
    expect(session.end, DateTime(2026, 12, 20, 10));
    final cleaned = GymSessionEdit.cleaned(session);
    expect(cleaned.exercises.single.name, 'Bankdrücken');
    expect(cleaned.lastSetAt, cleaned.end);
    expect(cleaned.id, session.id);
    expect(cleaned.day.iso, '2026-12-20');
  });

  test('neuer Satz wie der letzte', () {
    final session = draft();
    final next = GymSessionEdit.nextSet(session.exercises.first);
    expect((next.reps, next.weightKg, next.done), (8, 80, true));
    expect(next.id, isNot(session.exercises.first.sets.first.id));
    expect(GymSessionEdit.nextSet(session.exercises.last).reps, 10);
  });

  test('Prüfung', () {
    expect(GymSessionEdit.problem(draft(), now: now), isNull);
    expect(GymSessionEdit.problem(draft(sets: []), now: now), contains('Mindestens ein Satz'));
    expect(GymSessionEdit.problem(draft(sets: [LoggedSet(reps: 0, weightKg: 1)]), now: now), contains('Wiederholung'));
    expect(GymSessionEdit.problem(draft(sets: [LoggedSet(reps: 5, weightKg: 1500)]), now: now), contains('zu hoch'));
    expect(GymSessionEdit.problem(draft(sets: [LoggedSet(reps: 5, weightKg: -20)]), now: now), isNull);
    expect(GymSessionEdit.problem(draft()..start = DateTime(2026, 12, 23), now: now), contains('Zukunft'));
    expect(GymSessionEdit.problem(draft()..end = DateTime(2026, 12, 21, 18), now: now), contains('1 Minute'));
    expect(GymSessionEdit.problem(draft()..end = DateTime(2026, 12, 22, 5), now: now), contains('10 Stunden'));
  });
}
