/// Eigene Workouts für AIronQuads (Auftrag vom 13.12.2026): Aufwärmen, Intervalle, Erholung und Ausklang mit Watt,
/// Prozent der FTP oder Pulszone als Ziel, Abschnitte auch wiederholt. Gefahren werden sie als [TrainerWorkout] – ohne
/// Strecke im ERG, auf einer Strecke im ERG oder in der Simulation.
library;

import 'dart:math' as math;

import '../coach/live_heart_rate.dart';
import '../garmin/garmin_workout.dart';
import '../l10n/l10n.dart';
import 'trainer_workout.dart';

/// Woran sich ein Abschnitt hält.
enum CustomTarget {
  /// Feste Watt.
  watts,

  /// Prozent der FTP.
  ftpPercent,

  /// Pulszone 1–5 (nach Prozent der maximalen Herzfrequenz wie auf der Uhr).
  heartRateZone;

  String get label => switch (this) {
    watts => tr('Watt'),
    ftpPercent => '% FTP',
    heartRateZone => tr('Pulszone'),
  };

  /// Kleinster und größter Wert sowie der Schritt für −/+.
  ({int min, int max, int step}) get range => switch (this) {
    watts => (min: 50, max: 1000, step: 5),
    ftpPercent => (min: 30, max: 200, step: 5),
    heartRateZone => (min: 1, max: 5, step: 1),
  };
}

/// Ein Abschnitt: Art, Dauer und Ziel; mit [endValue] eine Rampe (z. B. Aufwärmen von 50 auf 75 % FTP).
final class CustomStep {
  const CustomStep({
    required this.kind,
    required this.seconds,
    this.target = CustomTarget.ftpPercent,
    required this.value,
    this.endValue,
    this.cadence,
  });

  final WorkoutStepKind kind;
  final int seconds;
  final CustomTarget target;

  /// Watt, Prozent der FTP oder Pulszone 1–5.
  final int value;

  /// Ende einer Rampe in derselben Einheit; `null` = gleichbleibend. Bei Pulszonen nie.
  final int? endValue;

  /// Trittfrequenz-Vorgabe in U/min.
  final int? cadence;

  /// Kürzester und längster Abschnitt in Sekunden.
  static const minSeconds = 10;
  static const maxSeconds = 4 * 3600;

  bool get isRamp => target != CustomTarget.heartRateZone && endValue != null && endValue != value;

  CustomStep copyWith({
    WorkoutStepKind? kind,
    int? seconds,
    CustomTarget? target,
    int? value,
    int? Function()? endValue,
    int? Function()? cadence,
  }) => CustomStep(
    kind: kind ?? this.kind,
    seconds: seconds ?? this.seconds,
    target: target ?? this.target,
    value: value ?? this.value,
    endValue: endValue == null ? this.endValue : endValue(),
    cadence: cadence == null ? this.cadence : cadence(),
  );

  /// Gleicher Abschnitt mit anderem Ziel; der Wert wird ungefähr umgerechnet (mit [ftp]).
  CustomStep withTarget(CustomTarget next, {required int ftp}) {
    if (next == target) return this;
    int convert(int value) {
      final percent = switch (target) {
        CustomTarget.watts => value / ftp * 100,
        CustomTarget.ftpPercent => value.toDouble(),
        CustomTarget.heartRateZone => _zonePercent[value.clamp(1, 5) - 1],
      };
      final range = next.range;
      final converted = switch (next) {
        CustomTarget.watts => (ftp * percent / 100 / 5).round() * 5,
        CustomTarget.ftpPercent => percent.round(),
        CustomTarget.heartRateZone => _zoneFor(percent),
      };
      return converted.clamp(range.min, range.max);
    }

    return CustomStep(
      kind: kind,
      seconds: seconds,
      target: next,
      value: convert(value),
      endValue: next == CustomTarget.heartRateZone || endValue == null ? null : convert(endValue!),
      cadence: cadence,
    );
  }

  /// Name der Art, z. B. „Intervall“.
  String get kindLabel => kindName(kind);

  static String kindName(WorkoutStepKind kind) => switch (kind) {
    WorkoutStepKind.warmup => tr('Aufwärmen'),
    WorkoutStepKind.interval => tr('Intervall'),
    WorkoutStepKind.recovery => tr('Erholung'),
    WorkoutStepKind.cooldown => tr('Ausklang'),
  };

  /// Ziel als Text, z. B. „280 W“, „50–75 % FTP“, „Zone 2“.
  String get targetLabel {
    String unit(int value) => switch (target) {
      CustomTarget.watts => '$value W',
      CustomTarget.ftpPercent => '$value % FTP',
      CustomTarget.heartRateZone => tr('Zone {0}', [value]),
    };
    if (!isRamp) return unit(value);
    return switch (target) {
      CustomTarget.watts => '$value–$endValue W',
      _ => '$value–$endValue % FTP',
    };
  }

  /// Watt zu Beginn bzw. am Ende des Abschnitts.
  (int, int) watts(int ftp) {
    int of(int value) => switch (target) {
      CustomTarget.watts => value,
      CustomTarget.ftpPercent => (ftp * value / 100).round(),
      CustomTarget.heartRateZone => (ftp * _zonePercent[value.clamp(1, 5) - 1] / 100).round(),
    };
    return (of(value), of(isRamp ? endValue! : value));
  }

  Map<String, Object?> toJson() => {
    'kind': kind.name,
    'seconds': seconds,
    'target': target.name,
    'value': value,
    if (endValue != null) 'endValue': endValue,
    if (cadence != null) 'cadence': cadence,
  };

  /// `null` bei unlesbaren Daten.
  static CustomStep? fromJson(Object? json) {
    if (json is! Map) return null;
    final kind = WorkoutStepKind.values.where((kind) => kind.name == json['kind']).firstOrNull;
    final target = CustomTarget.values.where((target) => target.name == json['target']).firstOrNull;
    final seconds = json['seconds'];
    final value = json['value'];
    if (kind == null || target == null || seconds is! int || value is! int) return null;
    final range = target.range;
    final endValue = json['endValue'];
    final cadence = json['cadence'];
    return CustomStep(
      kind: kind,
      seconds: seconds.clamp(minSeconds, maxSeconds),
      target: target,
      value: value.clamp(range.min, range.max),
      endValue: endValue is int ? endValue.clamp(range.min, range.max) : null,
      cadence: cadence is int ? cadence.clamp(30, 150) : null,
    );
  }

  /// Leistung je Pulszone in % FTP (Mitte der Zone; Startwert, bevor der Puls nachführt).
  static const _zonePercent = [50.0, 65.0, 82.0, 97.0, 110.0];

  static int _zoneFor(double percent) {
    var zone = 1;
    for (var index = 0; index < _zonePercent.length; index++) {
      if ((percent - _zonePercent[index]).abs() < (percent - _zonePercent[zone - 1]).abs()) zone = index + 1;
    }
    return zone;
  }

  @override
  bool operator ==(Object other) =>
      other is CustomStep &&
      other.kind == kind &&
      other.seconds == seconds &&
      other.target == target &&
      other.value == value &&
      other.endValue == endValue &&
      other.cadence == cadence;

  @override
  int get hashCode => Object.hash(kind, seconds, target, value, endValue, cadence);
}

/// Abschnitte, die [repeat]-mal hintereinander gefahren werden (1 = einmal).
final class CustomBlock {
  const CustomBlock({this.repeat = 1, required this.steps});

  CustomBlock.single(CustomStep step) : repeat = 1, steps = [step];

  final int repeat;
  final List<CustomStep> steps;

  static const maxRepeat = 30;

  int get seconds => repeat * steps.fold(0, (sum, step) => sum + step.seconds);

  CustomBlock copyWith({int? repeat, List<CustomStep>? steps}) =>
      CustomBlock(repeat: repeat ?? this.repeat, steps: steps ?? this.steps);

  Map<String, Object?> toJson() => {
    'repeat': repeat,
    'steps': [for (final step in steps) step.toJson()],
  };

  static CustomBlock? fromJson(Object? json) {
    if (json is! Map) return null;
    final repeat = json['repeat'];
    final steps = [
      for (final step in (json['steps'] is List ? json['steps'] as List : const [])) ?CustomStep.fromJson(step),
    ];
    if (steps.isEmpty) return null;
    return CustomBlock(repeat: repeat is int ? repeat.clamp(1, maxRepeat) : 1, steps: steps);
  }
}

/// Ein eigenes Workout.
final class CustomWorkout {
  const CustomWorkout({required this.id, required this.title, required this.blocks});

  final String id;
  final String title;

  String get label => tr(title);

  final List<CustomBlock> blocks;

  int get totalSeconds => blocks.fold(0, (sum, block) => sum + block.seconds);

  /// Alle Abschnitte in Fahrtreihenfolge (Wiederholungen ausgeschrieben).
  List<CustomStep> get steps => [
    for (final block in blocks)
      for (var round = 0; round < block.repeat; round++) ...block.steps,
  ];

  CustomWorkout copyWith({String? title, List<CustomBlock>? blocks}) =>
      CustomWorkout(id: id, title: title ?? this.title, blocks: blocks ?? this.blocks);

  /// Zum Fahren: Watt aus [ftp]; Pulszonen bekommen mit [maxHeartRate] ihren Bereich in bpm.
  TrainerWorkout toTrainer({required int ftp, int? maxHeartRate}) {
    final segments = <TrainerSegment>[];
    for (final block in blocks) {
      for (var round = 0; round < block.repeat; round++) {
        for (final step in block.steps) {
          final (start, end) = step.watts(ftp);
          final repeatText = block.repeat > 1 ? ' ${round + 1}/${block.repeat}' : '';
          segments.add(
            TrainerSegment(
              seconds: step.seconds,
              startWatts: start,
              endWatts: end,
              kind: step.kind,
              label: '${step.kindLabel}$repeatText',
              cadence: step.cadence,
              target: step.target == CustomTarget.watts ? '' : step.targetLabel,
              heartRate: step.target == CustomTarget.heartRateZone && maxHeartRate != null
                  ? LiveHeartRateZone.range(step.value, maxHeartRate)
                  : null,
            ),
          );
        }
      }
    }
    return TrainerWorkout(title: label, segments: segments);
  }

  /// Mittlere Leistung in % der FTP (zeitgewichtet, Rampen in der Mitte) – für die Liste.
  double averagePercent({int ftp = 100}) {
    final total = totalSeconds;
    if (total == 0 || ftp <= 0) return 0;
    var work = 0.0;
    for (final step in steps) {
      final (start, end) = step.watts(ftp);
      work += (start + end) / 2 * step.seconds;
    }
    return work / total / ftp * 100;
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'blocks': [for (final block in blocks) block.toJson()],
  };

  static CustomWorkout? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final title = json['title'];
    final blocks = [
      for (final block in (json['blocks'] is List ? json['blocks'] as List : const [])) ?CustomBlock.fromJson(block),
    ];
    if (id is! String || id.isEmpty || blocks.isEmpty) return null;
    return CustomWorkout(id: id, title: title is String && title.trim().isNotEmpty ? title : 'Workout', blocks: blocks);
  }

  /// Liste aus den Einstellungen; Unlesbares fällt weg.
  static List<CustomWorkout> listFromJson(Object? json) => [
    if (json is List)
      for (final item in json) ?fromJson(item),
  ];

  static List<Object?> listToJson(List<CustomWorkout> workouts) => [for (final workout in workouts) workout.toJson()];

  /// Vorlagen zum Anfangen (alle in % FTP bzw. Pulszone, passen also zu jeder FTP).
  static List<CustomWorkout> templates() => [
    CustomWorkout(
      id: 'vorlage-sweetspot',
      title: 'Sweet Spot 3 × 10 min',
      blocks: [
        _warmup(),
        const CustomBlock(
          repeat: 3,
          steps: [
            CustomStep(kind: WorkoutStepKind.interval, seconds: 600, value: 90),
            CustomStep(kind: WorkoutStepKind.recovery, seconds: 300, value: 55),
          ],
        ),
        _cooldown(),
      ],
    ),
    CustomWorkout(
      id: 'vorlage-vo2max',
      title: 'VO2max 5 × 3 min',
      blocks: [
        _warmup(),
        const CustomBlock(
          repeat: 5,
          steps: [
            CustomStep(kind: WorkoutStepKind.interval, seconds: 180, value: 115, cadence: 95),
            CustomStep(kind: WorkoutStepKind.recovery, seconds: 180, value: 50),
          ],
        ),
        _cooldown(),
      ],
    ),
    const CustomWorkout(
      id: 'vorlage-grundlage',
      title: 'Grundlage 60 min in Zone 2',
      blocks: [
        CustomBlock(
          steps: [
            CustomStep(kind: WorkoutStepKind.warmup, seconds: 600, target: CustomTarget.heartRateZone, value: 1),
            CustomStep(kind: WorkoutStepKind.interval, seconds: 2700, target: CustomTarget.heartRateZone, value: 2),
            CustomStep(kind: WorkoutStepKind.cooldown, seconds: 300, target: CustomTarget.heartRateZone, value: 1),
          ],
        ),
      ],
    ),
  ];

  static CustomBlock _warmup() =>
      CustomBlock.single(const CustomStep(kind: WorkoutStepKind.warmup, seconds: 600, value: 50, endValue: 75));

  static CustomBlock _cooldown() =>
      CustomBlock.single(const CustomStep(kind: WorkoutStepKind.cooldown, seconds: 600, value: 65, endValue: 45));

  /// Neuer leerer Entwurf mit Aufwärmen, einem Intervall und Ausklang.
  static CustomWorkout draft(String id) => CustomWorkout(
    id: id,
    title: tr('Mein Workout'),
    blocks: [
      _warmup(),
      CustomBlock.single(const CustomStep(kind: WorkoutStepKind.interval, seconds: 1200, value: 85)),
      _cooldown(),
    ],
  );

  /// Lesbare Dauer, z. B. „1:05 h“ oder „45 min“.
  static String durationLabel(int seconds) {
    final minutes = (seconds / 60).round();
    if (minutes < 60) return '$minutes min';
    return '${minutes ~/ 60}:${(minutes % 60).toString().padLeft(2, '0')} h';
  }

  /// Höchste Leistung in % der FTP (für die Höhe des Profils).
  double get peakPercent => steps.fold(0.0, (peak, step) {
    final (start, end) = step.watts(100);
    return math.max(peak, math.max(start, end).toDouble());
  });
}

/// Pulszone im ERG: Der Trainer hält Watt, nicht den Puls. Deshalb führt die App die Watt alle [every] Sekunden um
/// [step] W nach, bis der Puls im Bereich liegt; die erste Minute eines Abschnitts wartet sie ab (der Puls steigt
/// verzögert).
abstract final class HeartRateErg {
  static const settle = 60;
  static const every = 15;
  static const step = 5;
  static const maxOffset = 150;

  /// Neue Verschiebung der Watt nach [secondsIn] Sekunden im Abschnitt; ohne Puls bleibt sie.
  static int adjust({
    required int offset,
    required int secondsIn,
    required int? heartRate,
    required ({int low, int high}) range,
  }) {
    if (heartRate == null || secondsIn < settle || secondsIn % every != 0) return offset;
    if (heartRate > range.high) return math.max(offset - step, -maxOffset);
    if (heartRate < range.low) return math.min(offset + step, maxOffset);
    return offset;
  }
}
