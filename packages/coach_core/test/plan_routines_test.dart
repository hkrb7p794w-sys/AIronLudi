// Angepasste Trainingspläne ersetzen gleichnamige Einheiten des Saisonplans (siehe decisions.md, 07.12.2026).
import 'dart:io';

import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

/// „Push“ wie aus GymBook übernommen, ohne Planks und mit Beinheben als letzter Übung.
Routine editedPush({String name = WorkoutNames.push}) {
  final push = RoutineTemplates.gymBook.firstWhere((routine) => routine.name == WorkoutNames.push);
  push.items
    ..removeWhere((item) => item.exerciseID == 'plank')
    ..add(RoutineItem.fromExercise(ExerciseLibrary.byID['beinheben']!, sets: 2));
  return push..name = name;
}

void main() {
  final plan = GymPlan.standard;
  final push = plan.workout('push')!;

  test('Vorlage enthält Planks, der angepasste Plan nicht', () {
    expect(push.exercises.map((exercise) => exercise.name), contains('Planks'));
    final routine = editedPush();
    expect(routine.items.map((item) => item.exerciseID), isNot(contains('plank')));
    expect(routine.items.last.exerciseID, 'beinheben');
  });

  test('Zuordnung über den Namen, auch mit anderer Schreibweise und früheren Namen', () {
    final pull = RoutineTemplates.gymBook.firstWhere((routine) => routine.name == WorkoutNames.pull);
    expect([pull, editedPush()].forWorkout(push)?.name, WorkoutNames.push);
    expect([editedPush(name: ' push ')].forWorkout(push), isNotNull);
    expect([editedPush(name: 'Push A')].forWorkout(push), isNotNull);
    expect([pull].forWorkout(plan.workout('pull')!), same(pull));
    expect([pull].forWorkout(push), isNull);
    expect(<Routine>[].forWorkout(push), isNull);
    // Andere Namen gelten nicht als Ersatz.
    expect([editedPush(name: 'Push (Brust, Schultern, Trizeps)')].forWorkout(push), isNull);
  });

  test('ohne Übungen zählt ein Plan nicht, der erste passende gilt', () {
    final empty = Routine(name: WorkoutNames.push, items: []);
    final first = editedPush();
    final second = editedPush();
    expect([empty].forWorkout(push), isNull);
    expect([empty, first, second].forWorkout(push), same(first));
  });

  test('Saisonplan zeigt die Übungen des angepassten Plans', () {
    final schedule = SeasonSchedule.load(File('assets/season-plan.json').readAsStringSync())!;
    final week = schedule.weeks.firstWhere((week) => week.w == '2026-10-26');
    PlannedUnit pushUnit(List<Routine> routines) => schedule
        .units(week, config: SeasonConfig.standard, routines: routines)
        .firstWhere((unit) => unit.kind == PlannedUnitKind.gym && unit.title == WorkoutNames.push);

    final standard = pushUnit(const []);
    expect(standard.detail, contains('Planks'));
    expect(standard.gymRoutine, isNull);

    final routine = editedPush();
    final edited = pushUnit([routine]);
    expect(edited.detail, isNot(contains('Planks')));
    expect(edited.detail, endsWith('Beinheben'));
    expect(edited.gymRoutine, same(routine));
    expect(edited.gymWorkout?.key, 'push');
    expect(edited.copy().gymRoutine, same(routine));
  });
}
