part of 'gym_controller.dart';

/// Einheiten aus Plan und eigenen Trainingsplänen vorbereiten und starten.
extension GymControllerDrafts on GymController {
  /// Eigener Trainingsplan, der die Einheit des Plans ersetzt (gleicher Name, siehe `PlanRoutines`): Wer z. B. „Push“
  /// unter „Trainingspläne“ anpasst, trainiert genau diesen Plan, nicht die Vorlage.
  Routine? routineFor(Workout workout) => gym.routines.forWorkout(workout);

  /// Startet eine Einheit aus dem Plan, vorbefüllt mit den letzten Werten bzw. der Progression. Gibt es einen
  /// angepassten Trainingsplan gleichen Namens, startet dieser (Übungen, Sätze, Pausen, Supersätze); der Schlüssel
  /// bleibt der des Plans, damit der Vergleich mit der letzten gleichen Einheit weiter passt.
  void startWorkout(Workout workout, {DateTime? now}) => begin(draftWorkout(workout, now: now), now: now);

  /// Einheit aus dem Plan vorbereiten, ohne sie zu starten (Vorschau).
  GymSession draftWorkout(Workout workout, {DateTime? now}) {
    if (routineFor(workout) case final routine?) {
      return draftRoutine(routine, now: now, workoutKey: workout.key);
    }
    final ids = [for (final planned in workout.exercises) planned.rule.id];
    final exercises = [
      for (final planned in workout.exercises)
        () {
          final rule = planned.rule;
          final suggestion = prefillPlanned(rule.id, planned: planned, adjusts: suggestsProgress(rule.id, ids));
          return LoggedExercise(
            exerciseID: rule.id,
            name: planned.name,
            group: rule.group,
            sets: [
              for (var index = 0; index < math.max(planned.sets, 1); index++)
                LoggedSet(
                  reps: _at(suggestion.reps, index) ?? suggestion.reps.lastOrNull ?? 0,
                  weightKg: suggestion.weight,
                  done: false,
                ),
            ],
            restSeconds: gym.rest(
              rule.id,
              compound: gym.exercise(rule.id)?.compound ?? false,
              planned: planned.restSeconds,
            ),
          );
        }(),
    ];
    return GymSession(workoutKey: workout.key, title: workout.name, start: _now(now), exercises: exercises);
  }

  /// Startet eine eigene Routine, vorbefüllt mit den letzten Werten bzw. der Progression ([prefillRoutine]).
  /// [workoutKey]: Schlüssel der Einheit, wenn die Routine eine Einheit des Plans ersetzt (sonst der der Routine).
  void startRoutine(Routine routine, {DateTime? now, String? workoutKey}) => begin(
    draftRoutine(routine, now: now, workoutKey: workoutKey),
    now: now,
  );

  /// Eigene Routine vorbereiten, ohne sie zu starten (Vorschau).
  GymSession draftRoutine(Routine routine, {DateTime? now, String? workoutKey}) {
    final ids = [for (final item in routine.items) item.exerciseID];
    final exercises = [
      for (final item in routine.items)
        () {
          final info = gym.exercise(item.exerciseID);
          final suggestion = prefillRoutine(item, adjusts: suggestsProgress(item.exerciseID, ids));
          return LoggedExercise(
            exerciseID: item.exerciseID,
            name: item.name,
            group: info?.group ?? MuscleGroup.other,
            sets: [
              for (var index = 0; index < item.sets; index++)
                LoggedSet(
                  reps: _at(suggestion.reps, index) ?? suggestion.reps.lastOrNull ?? item.upperReps,
                  weightKg: suggestion.weight,
                  done: false,
                ),
            ],
            restSeconds: gym.rest(item.exerciseID, compound: info?.compound ?? false, planned: item.restSeconds),
          );
        }(),
    ];
    // „Supersatz mit nächster Übung“ aus der Routine: Ketten bekommen eine gemeinsame Kennung.
    String? group;
    for (final (index, item) in routine.items.indexed) {
      if (index >= exercises.length) break;
      final linked = index > 0 && routine.items[index - 1].supersetWithNext;
      if (item.supersetWithNext || linked) {
        if (!linked) group = newUuid();
        exercises[index].supersetID = group;
      } else {
        group = null;
      }
    }
    return GymSession(
      workoutKey: workoutKey ?? RoutineRotation.key(routine),
      title: routine.name,
      start: _now(now),
      exercises: exercises,
    );
  }

  /// Gespeicherte Einheit noch einmal: gleiche Übungen und Satzzahl, Gewichte und Wiederholungen aus der Progression.
  /// Der Schlüssel bleibt, damit der Vergleich mit dem letzten Mal passt.
  GymSession draftRepeat(GymSession session, {DateTime? now}) =>
      draftRoutine(Routine.fromSession(session, custom: gym.customExercises), now: now)
        ..workoutKey = session.workoutKey;

  static int? _at(List<int> values, int index) => index < values.length ? values[index] : null;
}
