import 'dart:math' as math;

import '../endurance/endurance_plan.dart';
import '../endurance/training_load.dart';
import '../garmin/garmin_workout.dart';
import '../util/enum_codec.dart';

/// Abschnitt eines Rad-Workouts relativ zur FTP, wie Zwift es beschreibt. JSON mit deutschen Schlüsseln wie das
/// Antwortformat der KI: `{"art": "warmup", "min": 10, "ftp": 0.5, "ftp_bis": 0.75}`, Wiederholung
/// `{"n": 3, "schritte": [...]}` (auch `wdh`).
sealed class BikeBlock {
  const BikeBlock();

  Map<String, Object?> toJson();

  /// Dauer in Sekunden.
  int get seconds;

  static BikeBlock? fromJson(Object? json) {
    if (json is! Map) return null;
    final count = _first(json, const ['n', 'wdh', 'wdh_min', 'anzahl', 'repeat', 'repeats', 'count', 'mal']);
    if (count != null) {
      final raw = json['schritte'] ?? json['steps'] ?? json['liste'];
      final times = _number(count);
      if (times == null || raw is! List) return null;
      final steps = <BikeStep>[];
      for (final item in raw) {
        final step = BikeStep.fromJson(item);
        if (step == null) return null;
        steps.add(step);
      }
      return BikeRepeat(times.round(), steps);
    }
    return BikeStep.fromJson(json);
  }

  static Object? _first(Map<dynamic, dynamic> json, List<String> keys) {
    for (final key in keys) {
      if (json[key] case final value?) return value;
    }
    return null;
  }

  /// Zahl aus JSON, großzügig für Antworten der KI: auch als Text („88 %“, „0,88“, „10 min“).
  static num? _number(Object? value) {
    if (value is num) return value;
    if (value is! String) return null;
    final match = RegExp(r'-?\d+(?:[.,]\d+)?').firstMatch(value);
    return match == null ? null : num.tryParse(match.group(0)!.replaceAll(',', '.'));
  }
}

/// Art eines Abschnitts (Rohwerte wie im Antwortformat).
enum BikeStepKind implements RawEnum {
  warmup('warmup', WorkoutStepKind.warmup),
  interval('intervall', WorkoutStepKind.interval),
  recovery('erholung', WorkoutStepKind.recovery),
  cooldown('ausklang', WorkoutStepKind.cooldown);

  const BikeStepKind(this.rawValue, this.workoutKind);

  @override
  final String rawValue;
  final WorkoutStepKind workoutKind;

  /// Wie [fromRaw], dazu englische und deutsche Varianten; Unbekanntes gilt als Belastung.
  static BikeStepKind lenient(Object? raw) {
    if (fromRaw(raw) case final kind?) return kind;
    final text = '$raw'.toLowerCase().replaceAll('ä', 'ae').replaceAll(RegExp('[^a-z]'), '');
    if (text.startsWith('warm') || text.startsWith('aufwaerm') || text.startsWith('einroll')) return warmup;
    if (text.startsWith('cool') || text.startsWith('ausroll') || text.startsWith('ausklang')) return cooldown;
    if (const {'rest', 'off', 'pause', 'easy', 'erholung', 'recovery', 'locker'}.contains(text)) return recovery;
    return interval;
  }

  static BikeStepKind? fromRaw(Object? raw) => switch (raw) {
    'warmup' || 'aufwaermen' || 'einrollen' => warmup,
    'intervall' || 'interval' || 'belastung' || null => interval,
    'erholung' || 'recovery' || 'locker' => recovery,
    'ausklang' || 'cooldown' || 'ausrollen' => cooldown,
    _ => null,
  };
}

/// Ein Abschnitt: Dauer und Leistung als Anteil der FTP ([low] ≤ [high]; Aufwärmen steigt von [low] nach [high],
/// der Ausklang fällt von [high] nach [low]).
final class BikeStep extends BikeBlock {
  const BikeStep(this.kind, this.seconds, this.low, [double? high, this.cadence, this.note = '']) : high = high ?? low;

  final BikeStepKind kind;
  @override
  final int seconds;
  final double low;
  final double high;

  /// Trittfrequenz (U/min), falls vorgegeben.
  final int? cadence;
  final String note;

  /// Mittlere Leistung als Anteil der FTP.
  double get mean => (low + high) / 2;

  @override
  Map<String, Object?> toJson() => {
    'art': kind.rawValue,
    'min': seconds % 60 == 0 ? seconds ~/ 60 : seconds / 60,
    'ftp': low,
    if (high != low) 'ftp_bis': high,
    'kadenz': ?cadence,
    if (note.isNotEmpty) 'notiz': note,
  };

  static BikeStep? fromJson(Object? json) {
    if (json is! Map) return null;
    // Antworten der KI: auch englische Schlüssel, Zahlen als Text und unbekannte Arten (gelten als Belastung).
    final kind = BikeStepKind.lenient(BikeBlock._first(json, const ['art', 'kind', 'type', 'typ']));
    final minutes = BikeBlock._number(BikeBlock._first(json, const ['min', 'minuten', 'minutes', 'dauer_min']));
    final seconds = BikeBlock._number(BikeBlock._first(json, const ['sek', 's', 'sekunden', 'seconds', 'duration']));
    final low = BikeBlock._number(BikeBlock._first(json, const ['ftp', 'power', 'leistung', 'ftp_von', 'power_low']));
    final rawHigh = BikeBlock._first(json, const ['ftp_bis', 'power_high', 'leistung_bis', 'ftp_max']);
    final high = BikeBlock._number(rawHigh);
    final cadence = BikeBlock._number(BikeBlock._first(json, const ['kadenz', 'cadence', 'rpm']));
    final note = json['notiz'] ?? json['note'];
    final duration = minutes != null ? (minutes * 60).round() : seconds?.round();
    if (duration == null || low == null || (rawHigh != null && high == null)) return null;
    // Prozentangaben (88 statt 0,88) großzügig lesen.
    double fraction(num value) => value > 3 ? value / 100 : value.toDouble();
    final first = fraction(low);
    final second = high is num ? fraction(high) : first;
    // Ausklang von hoch nach niedrig: gespeichert wird immer [niedrig, hoch].
    return BikeStep(
      kind,
      duration,
      math.min(first, second),
      math.max(first, second),
      cadence?.round(),
      note is String ? note : '',
    );
  }

  @override
  bool operator ==(Object other) =>
      other is BikeStep &&
      other.kind == kind &&
      other.seconds == seconds &&
      other.low == low &&
      other.high == high &&
      other.cadence == cadence &&
      other.note == note;

  @override
  int get hashCode => Object.hash(kind, seconds, low, high, cadence, note);
}

final class BikeRepeat extends BikeBlock {
  const BikeRepeat(this.count, this.steps);

  final int count;
  final List<BikeStep> steps;

  @override
  int get seconds => count * steps.fold(0, (sum, step) => sum + step.seconds);

  @override
  Map<String, Object?> toJson() => {
    'n': count,
    'schritte': [for (final step in steps) step.toJson()],
  };

  @override
  bool operator ==(Object other) =>
      other is BikeRepeat &&
      other.count == count &&
      other.steps.length == steps.length &&
      Iterable<int>.generate(steps.length).every((index) => other.steps[index] == steps[index]);

  @override
  int get hashCode => Object.hash(count, Object.hashAll(steps));
}

/// Kennzahlen und Umrechnung von Rad-Workouts.
abstract final class BikeWorkouts {
  static int minutes(List<BikeBlock> blocks) => (blocks.fold(0, (sum, block) => sum + block.seconds) / 60).round();

  static Iterable<BikeStep> _flat(List<BikeBlock> blocks) sync* {
    for (final block in blocks) {
      switch (block) {
        case BikeStep():
          yield block;
        case BikeRepeat(:final count, :final steps):
          for (var index = 0; index < count; index++) {
            yield* steps;
          }
      }
    }
  }

  /// Minuten bei mindestens [fraction] der FTP (mittlere Leistung des Abschnitts).
  static double minutesAbove(List<BikeBlock> blocks, double fraction) =>
      _flat(blocks).where((step) => step.mean >= fraction - 1e-9).fold(0, (sum, step) => sum + step.seconds) / 60;

  static double maxPower(List<BikeBlock> blocks) => _flat(blocks).fold(0, (top, step) => math.max(top, step.high));

  static double minPower(List<BikeBlock> blocks) => _flat(blocks).fold(9, (low, step) => math.min(low, step.low));

  static IntensityZone zone(double fraction) {
    for (final zone in IntensityZone.values.reversed) {
      if (fraction >= EnduranceZones.bikePower[zone]!.$1 - 1e-9) return zone;
    }
    return IntensityZone.recovery;
  }

  static EnduranceStep _step(BikeStep step, int ftp) => EnduranceStep(
    kind: step.kind.workoutKind,
    zone: zone(step.mean),
    seconds: step.seconds,
    target: ftp > 0
        ? StepTarget(TargetKind.power, low: (ftp * step.low).round(), high: (ftp * step.high).round())
        : const StepTarget.open(),
    note: [if (step.note.isNotEmpty) step.note, if (step.cadence case final cadence?) '$cadence U/min'].join(' · '),
  );

  /// Als Einheit für Zwift (`.zwo`) und die Uhr; Leistung in Watt aus der FTP.
  static EnduranceWorkout workout(List<BikeBlock> blocks, {required String title, required int ftp, String note = ''}) {
    final steps = [
      for (final block in blocks)
        switch (block) {
          BikeStep() => _step(block, ftp),
          BikeRepeat(:final count, :final steps) => EnduranceRepeat(count, [
            for (final step in steps) _step(step, ftp),
          ]),
        },
    ];
    final thresholds = AthleteThresholds(ftpWatts: ftp > 0 ? ftp : null);
    final hard = minutesAbove(blocks, 0.88) > 0;
    return EnduranceWorkout(
      sport: EnduranceSport.bike,
      type: hard ? EnduranceWorkoutType.threshold : EnduranceWorkoutType.endurance,
      title: title,
      minutes: minutes(blocks),
      steps: steps,
      load: TrainingLoad.planned(steps, EnduranceSport.bike, thresholds),
      note: note,
    );
  }
}

/// Die Zwift-Workouts des Saisonplans (`Z01`–`Z15`) als Abschnitte – gleiche Inhalte wie die Texte in
/// `season-plan.json`, Dauer wie dort angegeben. `RAMP` ist der eingebaute Zwift-Test „FTP Ramp Test Lite“ und wird
/// nicht nachgebaut.
abstract final class ZwiftLibrary {
  static const ramp = 'RAMP';

  static BikeStep _warmup(int minutes) => BikeStep(BikeStepKind.warmup, minutes * 60, 0.50, 0.75);
  static BikeStep _cooldown(int minutes) => BikeStep(BikeStepKind.cooldown, minutes * 60, 0.45, 0.65);
  static BikeStep _on(int minutes, double low, [double? high]) =>
      BikeStep(BikeStepKind.interval, minutes * 60, low, high);
  static BikeStep _easy(int minutes) => BikeStep(BikeStepKind.recovery, minutes * 60, 0.55);
  static BikeStep _z2(int minutes) => BikeStep(BikeStepKind.interval, minutes * 60, 0.65, 0.70);

  static final Map<String, List<BikeBlock>> workouts = {
    'Z01': [
      _warmup(10),
      BikeRepeat(3, [_on(10, 0.88, 0.90), _easy(5)]),
    ],
    'Z02': [
      _warmup(9),
      BikeRepeat(3, [_on(12, 0.88, 0.92), _easy(5)]),
    ],
    'Z03': [
      _warmup(10),
      BikeRepeat(2, [_on(20, 0.88, 0.92), _easy(5)]),
      _cooldown(5),
    ],
    'Z04': [
      _warmup(10),
      BikeRepeat(4, [_z2(9), const BikeStep(BikeStepKind.interval, 60, 0.65, 0.70, 105, 'Hohe Trittfrequenz')]),
      _z2(5),
      _cooldown(5),
    ],
    'Z05': [
      _warmup(15),
      BikeRepeat(3, [_on(15, 0.90, 0.92), _easy(5)]),
    ],
    'Z06': [
      _warmup(10),
      BikeRepeat(2, [_on(20, 0.92, 0.94), _easy(5)]),
      _cooldown(5),
    ],
    'Z07': [
      _warmup(10),
      BikeRepeat(3, [_on(10, 0.95, 1.00), _easy(5)]),
      _cooldown(5),
    ],
    'Z08': [
      _warmup(8),
      BikeRepeat(3, [_on(2, 0.95), _on(1, 1.05), _on(2, 0.95), _on(1, 1.05), _on(2, 0.95), _on(1, 1.05), _easy(5)]),
    ],
    'Z09': [
      _warmup(15),
      BikeRepeat(5, [_on(3, 1.10, 1.15), _easy(3)]),
      _cooldown(15),
    ],
    'Z10': [
      _warmup(15),
      BikeRepeat(2, [_on(30, 0.88, 0.92), _easy(5)]),
    ],
    'Z11': [
      _warmup(15),
      BikeRepeat(2, [_on(30, 0.77), _easy(5)]),
    ],
    'Z12': [
      _warmup(15),
      BikeRepeat(3, [_on(20, 0.78), _easy(5)]),
    ],
    'Z13': [_warmup(10), _z2(75), _cooldown(5)],
    'Z14': [
      _warmup(10),
      BikeRepeat(3, [_on(3, 0.80), _easy(2)]),
      BikeRepeat(3, [const BikeStep(BikeStepKind.interval, 30, 1.10), const BikeStep(BikeStepKind.recovery, 90, 0.55)]),
      _cooldown(4),
    ],
    'Z15': [_warmup(10), _on(40, 0.68), _on(20, 0.77), _on(15, 0.68), _on(20, 0.77), _on(15, 0.68), _cooldown(5)],
  };

  static List<BikeBlock>? blocks(String code) => workouts[code.toUpperCase()];

  static bool isKnown(String code) => code.toUpperCase() == ramp || workouts.containsKey(code.toUpperCase());
}
