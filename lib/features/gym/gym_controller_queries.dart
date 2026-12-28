part of 'gym_controller.dart';

int? heldSetOn(LoggedExercise exercise, ({String exercise, int set})? holding) =>
    holding != null && exercise.id == holding.exercise && !exercise.sets[holding.set].done ? holding.set : null;

/// Was der Abschluss-Bildschirm nach dem Speichern zeigt.
final class FinishedWorkout {
  FinishedWorkout({
    required this.title,
    required this.summary,
    required this.records,
    required this.status,
    this.exerciseIDs = const [],
    this.muscles = const {},
    this.volumeChange,
    this.share,
    this.shareKeys = const [],
    this.shareText,
    this.heartRate,
    this.session,
  });

  final String title;
  final FlowSummary summary;
  final List<String> records;
  String status;

  /// Für „Nächstes Mal“ (Progression nach dem Speichern).
  final List<String> exerciseIDs;

  /// Effektive Sätze je Muskel dieser Einheit (Heatmap im Abschluss).
  final Map<Muscle, double> muscles;

  /// Volumen gegenüber der letzten gleichen Einheit in %.
  final int? volumeChange;

  /// Was „Mit Freunden teilen“ senden würde (mit allen Sätzen, sofern „Alle Werte teilen“ an ist).
  final WorkoutShare? share;

  /// Schlüssel der Einheit im Reiter „Aktivitäten“ (`SocialTimeline.keys`).
  final List<String> shareKeys;

  /// Text mit Link für „Teilen …“ über das System (`GymShareText`).
  final String? shareText;

  /// Puls vom Pulssender (Verbesserung 20).
  final HeartRateSummary? heartRate;

  /// Die gespeicherte Einheit, um ein freies Training als Trainingsplan zu sichern.
  final GymSession? session;
}

/// Abfragen ohne Zustandsänderung: Vorbelegung, Aufwärmen, letzte Leistungen, Live-Aktivität, Verlauf.
extension GymControllerQueries on GymController {
  ({String exercise, int set})? get lastDone => _locate(_lastDone);

  ({String exercise, int set})? get holding => _locate(_hold?.set);

  ({String exercise, int set, DateTime start})? get hold => switch ((holding, _hold)) {
    (final position?, final hold?) => (exercise: position.exercise, set: position.set, start: hold.start),
    _ => null,
  };

  ({String exercise, int set})? _locate(_SetReference? reference) {
    if (reference == null) return null;
    final exercise = active?.exercises.where((exercise) => exercise.id == reference.exercise).firstOrNull;
    final index = exercise?.sets.indexWhere((set) => set.id == reference.set) ?? -1;
    return index < 0 ? null : (exercise: reference.exercise, set: index);
  }

  /// Gewicht und Wiederholungen für den nächsten Besuch: Steigerung nur, wenn die Regel es sagt und die Tagesampel
  /// nicht dagegen spricht; sonst wie beim letzten Mal; ohne Verlauf wie im Plan. Ist „Gewichte automatisch anpassen“
  /// aus, gilt das Gewicht aus dem Plan.
  ({double weight, List<int> reps}) prefillPlanned(String exerciseID, {PlannedExercise? planned, bool adjusts = true}) {
    final range =
        planned?.planRepRange ?? ranges[exerciseID] ?? gym.exercise(exerciseID)?.repRange ?? const IntRange(8, 12);
    return prefill(
      exerciseID,
      range: range,
      startWeight: planned?.weightKg,
      plannedReps: planned?.reps,
      adjusts: adjusts,
    );
  }

  /// Vorbelegung einer Übung aus einem eigenen Trainingsplan; ein dort neu eingetragenes Startgewicht geht vor
  /// (`RoutineItem.pendingStartWeight`).
  ({double weight, List<int> reps}) prefillRoutine(RoutineItem item, {bool adjusts = true}) => prefill(
    item.exerciseID,
    range: item.repRange,
    startWeight: item.weightKg,
    startWeightFirst: item.pendingStartWeight(sessions) != null,
    adjusts: adjusts,
  );

  ({double weight, List<int> reps}) prefill(
    String exerciseID, {
    required IntRange range,
    required double? startWeight,
    int? plannedReps,
    bool startWeightFirst = false,
    bool adjusts = true,
  }) {
    // Im Trainingsplan gerade eingetragenes Startgewicht (`RoutineItem.pendingStartWeight`): gilt vor Verlauf und
    // Progression, bis die Übung damit trainiert wurde.
    if (startWeightFirst && startWeight != null && startWeight > 0) {
      return (weight: startWeight, reps: [plannedReps ?? range.upper]);
    }
    // Mit Unterstützung (negatives Gewicht) wie beim letzten Mal; die Progression rechnet nur mit Last.
    final last = GymStats.history(exerciseID, sessions: sessions).lastOrNull;
    if (last != null) {
      if (last.sets.where((set) => set.weightKg < 0).firstOrNull case final assisted?) {
        return (weight: assisted.weightKg, reps: [for (final set in last.sets) set.reps]);
      }
    }
    // Ohne Steigerung für diese Übung (kostenlose Fassung): wie beim letzten Mal.
    if (!adjusts && gym.adjustsWeights) {
      final working = [
        for (final set in last?.sets ?? <LoggedSet>[])
          if (set.kind != SetKind.warmup) set,
      ];
      if (working.isNotEmpty) {
        return (
          weight: working.map((set) => set.weightKg).reduce(math.max),
          reps: [for (final set in working) set.reps],
        );
      }
      return (weight: startWeight ?? 0, reps: [plannedReps ?? range.upper]);
    }
    // Automatische Anpassung aus: Gewicht aus Plan bzw. Routine, ohne eines wie beim letzten Mal – keine Steigerung,
    // kein Wiedereinstieg mit weniger Gewicht.
    if (!gym.adjustsWeights) {
      if (startWeight != null && startWeight > 0) {
        return (weight: startWeight, reps: [plannedReps ?? range.upper]);
      }
      final working = [
        for (final set in last?.sets ?? <LoggedSet>[])
          if (set.kind != SetKind.warmup) set,
      ];
      if (working.isNotEmpty) {
        return (
          weight: working.map((set) => set.weightKg).reduce(math.max),
          reps: [for (final set in working) set.reps],
        );
      }
      return (weight: startWeight ?? 0, reps: [plannedReps ?? range.upper]);
    }
    if (progress.where((item) => item.exerciseID == exerciseID).firstOrNull case final item?) {
      switch (item.status) {
        // Ohne nächstes Gewicht (Körpergewicht) bleiben die Wiederholungen: Unten neu anzufangen wäre leichter.
        case ProgressStatus.increase when recovered != false && item.nextWeightKg != null:
          return (weight: item.nextWeightKg!, reps: [range.lower]);
        case ProgressStatus.restart:
          return (weight: item.nextWeightKg ?? item.weightKg, reps: [range.lower]);
        default:
          return (weight: item.weightKg, reps: item.reps);
      }
    }
    return (weight: startWeight ?? 0, reps: [plannedReps ?? range.upper]);
  }

  /// Bekommt diese Übung in einer Einheit mit [exerciseIDs] einen Steigerungsvorschlag? Kostenlos nur die ersten, bei
  /// denen sich überhaupt etwas ändert.
  bool suggestsProgress(String exerciseID, Iterable<String> exerciseIDs) {
    if (access.hasEverything) return true;
    final changing = {
      for (final item in progress)
        if (item.status == ProgressStatus.increase || item.status == ProgressStatus.restart) item.exerciseID,
    };
    return access.progressionExercises(exerciseIDs.where(changing.contains)).contains(exerciseID);
  }

  /// Aufwärmvorschlag für eine Übung; berücksichtigt Niveau und ob der Muskel heute schon gearbeitet hat.
  List<WarmUpStep> warmUpSteps(LoggedExercise exercise, {required ExperienceLevel? level}) {
    final session = active;
    final info = gym.exercise(exercise.exerciseID);
    if (!gym.suggestsWarmUp || session == null || info == null) return const [];
    return WarmUp.suggestion(
      exercise,
      info: info,
      bar: gym.bar(info.id),
      level: level,
      warmedUp: WarmUp.isWarmedUp(exercise, info: info, session: session),
    );
  }

  /// „Zuletzt am Mo., 12.10.“; die Werte stehen je Satz in der Spalte „Zuletzt“.
  String? lastTime(String exerciseID) {
    final point = GymStats.history(exerciseID, sessions: sessions).lastOrNull;
    if (point == null) return null;
    return tr('Zuletzt am {0}', [dateFormat('EEE, d.M.').format(point.day.referenceDate)]);
  }

  /// Je Satz, was beim letzten Mal dort stand (n-ter Arbeitssatz zu n-tem Arbeitssatz); `null` ohne Verlauf, bei
  /// Aufwärmsätzen und wenn es damals weniger Sätze waren.
  List<LoggedSet?> previousSets(LoggedExercise exercise) {
    final before = GymStats.previousSets(exercise.exerciseID, sessions: sessions);
    var position = 0;
    return [
      for (final set in exercise.sets)
        set.kind == SetKind.warmup || position >= before.length ? null : before[position++],
    ];
  }

  /// Folgende offene Sätze derselben Art (für „auch für die nächsten Sätze“).
  List<int> followingOpenSets({required int set, required String of}) {
    final sets = active?.exercises.where((exercise) => exercise.id == of).firstOrNull?.sets ?? const <LoggedSet>[];
    return [
      for (var index = set + 1; index < sets.length; index++)
        if (!sets[index].done && sets[index].kind == sets[set].kind) index,
    ];
  }

  /// Stillstand, Volumen und Häufigkeit je Muskel aus dem Verlauf (Regeln, ohne KI).
  List<String> get observations => GymCoach.observations(sessions: sessions, today: today);

  /// Die letzten Leistungen einer Übung als Orientierung unter der Eingabe (neueste zuerst).
  List<GymPerformance> recentPerformances(String exerciseID, {int limit = 5}) =>
      GymStats.recentPerformances(exerciseID, sessions: sessions, limit: limit);

  /// Nächster offener Satz wie auf der Fokus-Karte.
  FlowPosition? get currentPosition {
    final session = active;
    if (session == null) return null;
    final position = WorkoutFlow.current(session, preferring: focusExerciseID);
    if (position == null) return null;
    final held = heldSetOn(session.exercises[position.exercise], holding);
    return held == null ? position : FlowPosition(exercise: position.exercise, set: held);
  }

  /// Stand der Live-Aktivität (Port von `GymViewModel.liveState`). Keine Live-Aktivität, solange nur geöffnet und noch
  /// kein Satz gemacht ist.
  WorkoutLiveState? liveState({DateTime? now}) {
    final session = active;
    if (session == null || !sessionState(now: now).showsLiveActivity) return null;
    final position = currentPosition;
    if (position == null) {
      return WorkoutLiveState(
        exercise: tr('Plan geschafft'),
        detail: tr('{0} Sätze – beenden oder fortsetzen', [session.doneSetCount]),
        restEndsAt: restEndsAt,
        doneSets: session.doneSetCount,
        allDone: true,
        layout: gym.liveActivityLayout,
      );
    }
    final exercise = session.exercises[position.exercise];
    final set = exercise.sets[position.set];
    final info = gym.exercise(exercise.exerciseID);
    final isTime = info?.tracking == ExerciseTracking.time;
    final weight = ExerciseUnits.weightText(set.weightKg, info: info);
    final step = ExerciseLibrary.rule(exercise.exerciseID, name: exercise.name, custom: gym.customExercises).step;
    final following = WorkoutFlow.nextExercise(position.exercise, session);
    // Immer nur der Name der Übung: „Pause“ bzw. „Jetzt“ und der Satz stehen in eigenen Zeilen der Karte.
    return WorkoutLiveState(
      exercise: tr(exercise.name),
      detail: tr('Satz {0} von {1}', [position.set + 1, exercise.sets.length]),
      restEndsAt: restEndsAt,
      doneSets: session.doneSetCount,
      allDone: false,
      weight: weight.unit.isEmpty ? weight.value : '${weight.value} ${tr(weight.unit)}',
      reps: isTime ? '${set.reps} s' : tr('{0} Wdh.', [set.reps]),
      weightStep: GermanFormat.number(Units.fromKilograms(step)),
      repsStep: isTime ? '5 s' : '1',
      next: following == null ? null : tr('Danach: {0}', [tr(session.exercises[following].name)]),
      layout: gym.liveActivityLayout,
      setNumber: position.set + 1,
      setCount: exercise.sets.length,
      // In der Pause beginnt der Satz mit ihrem Ende – so zählt die Uhr auch ohne neuen Stand danach weiter.
      setStartedAt: restEndsAt ?? activeSince ?? session.start,
    );
  }

  /// Verlauf einer Übung je Tag (Höchstgewicht, geschätztes 1RM, Sätze).
  List<GymStatsPoint> history(String exerciseID) => GymStats.history(exerciseID, sessions: sessions);

  /// Regelbasierter Ersatz für die KI-Hinweise (ohne Benachrichtigung).
  void _showFallbackHints() {
    hints = GymHints.fallback(progress, observations: observations);
    hintSource = tr('Regeln (ohne KI)');
    hintEvidence = const ['gym.progression', 'gym.rir'];
  }
}
