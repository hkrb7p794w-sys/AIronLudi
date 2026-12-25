/// Strukturierte Einheiten in AIronQuads im ERG: der Trainer hält die Wattzahl des aktuellen Abschnitts, egal wie
/// schnell getreten wird – dafür braucht es keinen Gang.
library;

import 'dart:math' as math;

import '../endurance/endurance_plan.dart';
import '../endurance/training_load.dart';
import '../garmin/garmin_workout.dart';
import '../l10n/l10n.dart';

/// Ein Abschnitt mit fester Dauer; Leistung von [startWatts] gleichmäßig bis [endWatts] (Aufwärmen, Ausklang,
/// Rampentest) oder konstant.
final class TrainerSegment {
  const TrainerSegment({
    required this.seconds,
    required this.startWatts,
    int? endWatts,
    required this.kind,
    this.label = '',
    this.cadence,
    this.target = '',
    this.heartRate,
  }) : endWatts = endWatts ?? startWatts;

  final int seconds;
  final int startWatts;
  final int endWatts;
  final WorkoutStepKind kind;
  final String label;

  /// Trittfrequenz-Vorgabe in U/min, falls die Einheit eine nennt.
  final int? cadence;

  /// Vorgabe, wie sie im Workout steht, z. B. „95 % FTP“ oder „Zone 2“; leer = die Watt.
  final String target;

  /// Pulsbereich in bpm (Pulszone als Ziel): Im ERG führt die App die Watt so nach, dass der Puls darin bleibt.
  final ({int low, int high})? heartRate;

  TrainerSegment _with({int? seconds, int? startWatts, int? endWatts, String? target}) => TrainerSegment(
    seconds: seconds ?? this.seconds,
    startWatts: startWatts ?? this.startWatts,
    endWatts: endWatts ?? this.endWatts,
    kind: kind,
    label: label,
    cadence: cadence,
    target: target ?? this.target,
    heartRate: heartRate,
  );

  bool get isRamp => startWatts != endWatts;

  /// Zielleistung [second] Sekunden nach Beginn des Abschnitts.
  int wattsAt(int second) {
    if (!isRamp || seconds <= 1) return startWatts;
    final share = (second / (seconds - 1)).clamp(0.0, 1.0);
    return (startWatts + (endWatts - startWatts) * share).round();
  }
}

/// Stand in einer laufenden Einheit.
final class TrainerPosition {
  const TrainerPosition({
    required this.index,
    required this.segment,
    required this.secondsIn,
    required this.elapsed,
    required this.totalSeconds,
    this.next,
  });

  final int index;
  final TrainerSegment segment;
  final int secondsIn;
  final int elapsed;
  final int totalSeconds;
  final TrainerSegment? next;

  int get remainingInSegment => segment.seconds - secondsIn;

  int get remaining => totalSeconds - elapsed;

  int get targetWatts => segment.wattsAt(secondsIn);

  /// Fortschritt der ganzen Einheit (0–1).
  double get progress => totalSeconds == 0 ? 1 : (elapsed / totalSeconds).clamp(0.0, 1.0);
}

/// Einheit für AIronQuads.
final class TrainerWorkout {
  const TrainerWorkout({required this.title, required this.segments});

  final String title;
  final List<TrainerSegment> segments;

  int get totalSeconds => segments.fold(0, (sum, segment) => sum + segment.seconds);

  /// Abschnitt nach [elapsed] Sekunden; `null`, wenn die Einheit vorbei ist.
  TrainerPosition? at(int elapsed) {
    var start = 0;
    for (var index = 0; index < segments.length; index++) {
      final segment = segments[index];
      if (elapsed < start + segment.seconds) {
        return TrainerPosition(
          index: index,
          segment: segment,
          secondsIn: elapsed - start,
          elapsed: elapsed,
          totalSeconds: totalSeconds,
          next: index + 1 < segments.length ? segments[index + 1] : null,
        );
      }
      start += segment.seconds;
    }
    return null;
  }

  /// Leistung während der Fahrt anpassen: höchstens halb so viel weniger oder mehr, in Schritten von 5 %.
  static const intensityStep = 5;
  static const minimumIntensity = 50;
  static const maximumIntensity = 150;

  /// Einheit ohne den Rest des Abschnitts, der nach [elapsed] Sekunden läuft: Er endet dort, der nächste beginnt. Nach
  /// dem letzten Abschnitt kommt nichts mehr; dann bleibt alles, wie es ist.
  TrainerWorkout skipping(int elapsed) {
    final position = at(elapsed);
    if (position == null || position.next == null) return this;
    final current = position.segment;
    return TrainerWorkout(
      title: title,
      segments: [
        ...segments.take(position.index),
        if (position.secondsIn > 0)
          current._with(seconds: position.secondsIn, endWatts: current.wattsAt(position.secondsIn - 1)),
        ...segments.skip(position.index + 1),
      ],
    );
  }

  /// Diese Einheit ab Abschnitt [from] mit [percent] % der Watt aus [base] (gleiche Abschnitte, ursprüngliche Watt);
  /// davor bleibt sie, wie sie gefahren wurde.
  TrainerWorkout withIntensity(int percent, {required TrainerWorkout base, required int from}) => TrainerWorkout(
    title: title,
    segments: [
      for (final (index, segment) in segments.indexed)
        if (index < from)
          segment
        else if (percent == 100)
          base.segments[index]
        else
          base.segments[index]._with(
            startWatts: (base.segments[index].startWatts * percent / 100).round(),
            endWatts: (base.segments[index].endWatts * percent / 100).round(),
            // „95 % FTP“ stimmt nicht mehr; ein Pulsbereich gilt weiter.
            target: base.segments[index].heartRate == null ? '' : null,
          ),
    ],
  );

  /// Rad-Einheit aus dem Ausdauerplan mit Watt aus der FTP. `null` für andere Sportarten, Ruhetage oder Einheiten ohne
  /// Zeitangaben. Aufwärmen und Ausklang steigen bzw. fallen wie im Zwift-Export (`ZwiftWorkoutFile`).
  static TrainerWorkout? fromEndurance(EnduranceWorkout workout, {required int ftp}) {
    if (workout.sport != EnduranceSport.bike || workout.isRest || ftp <= 0) return null;
    final segments = <TrainerSegment>[];
    void add(EnduranceStep step) {
      final seconds = step.seconds;
      if (seconds == null || seconds <= 0) return;
      final (low, high) = _range(step, ftp);
      final cadence = RegExp(r'(\d+) (?:U/min|rpm)').firstMatch(step.note)?.group(1);
      segments.add(
        TrainerSegment(
          seconds: seconds,
          startWatts: switch (step.kind) {
            WorkoutStepKind.warmup => (ftp * 0.45).round(),
            WorkoutStepKind.cooldown => high,
            _ => ((low + high) / 2).round(),
          },
          endWatts: switch (step.kind) {
            WorkoutStepKind.warmup => high,
            WorkoutStepKind.cooldown => (ftp * 0.45).round(),
            _ => ((low + high) / 2).round(),
          },
          kind: step.kind,
          label: _label(step),
          cadence: cadence == null ? null : int.parse(cadence),
        ),
      );
    }

    for (final block in workout.steps) {
      switch (block) {
        case EnduranceStep():
          add(block);
        case EnduranceRepeat(:final count, :final steps):
          for (var round = 0; round < count; round++) {
            steps.forEach(add);
          }
      }
    }
    return segments.isEmpty ? null : TrainerWorkout(title: tr(workout.title), segments: segments);
  }

  /// Wattbereich eines Schritts: eigene Watt-Vorgabe, sonst die Zone aus der FTP.
  static (int, int) _range(EnduranceStep step, int ftp) {
    if (step.target.kind == TargetKind.power && step.target.high > 0) {
      return (math.max(step.target.low, 0), step.target.high);
    }
    final (low, high) = EnduranceZones.bikePower[step.zone]!;
    return ((ftp * low).round(), (ftp * high).round());
  }

  static String _label(EnduranceStep step) {
    if (step.note.isNotEmpty) return tr(step.note);
    return switch (step.kind) {
      WorkoutStepKind.warmup => tr('Aufwärmen'),
      WorkoutStepKind.cooldown => tr('Ausklang'),
      WorkoutStepKind.recovery => tr('Erholung'),
      WorkoutStepKind.interval => step.zone.label,
    };
  }
}
