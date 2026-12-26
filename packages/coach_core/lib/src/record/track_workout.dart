/// Geführte Einheit unterwegs: Intervalle aus dem Plan oder selbst zusammengestellt, dazu die Zielpace.
library;

import '../endurance/endurance_plan.dart';
import '../garmin/garmin_workout.dart';
import '../l10n/l10n.dart';
import '../trainer/ride_cues.dart';
import '../units/units.dart';
import '../util/german_format.dart';
import 'track_cues.dart';
import 'track_recorder.dart';
import 'track_sport.dart';

/// Tempobereich in m/s.
final class TrackPace {
  const TrackPace({required this.slowest, required this.fastest});

  /// Pace in Sekunden je Kilometer mit [tolerance] nach beiden Seiten: Das Tempo aus der Ortung schwankt um einige
  /// Sekunden, eine engere Vorgabe meldete sich ständig.
  factory TrackPace.perKilometer(int seconds, {int? until, int tolerance = defaultTolerance}) {
    final fast = until == null || until > seconds ? seconds : until;
    final slow = until == null || until < seconds ? seconds : until;
    return TrackPace(slowest: 1000 / (slow + tolerance), fastest: 1000 / (fast - tolerance));
  }

  static const defaultTolerance = 10;
  static const rangeTolerance = 8;

  final double slowest;
  final double fastest;

  static final _pattern = RegExp(r'(\d{1,2}):([0-5]\d)(?:\s*[–-]\s*(\d{1,2}):([0-5]\d))?\s*(?:min)?\s*/\s*km');

  /// Angaben, die nur einen Teil des Schritts meinen („letzte 10 min @ 4:20 /km“).
  static final _partial = RegExp(r'erste|letzte|davon|darin|danach|Steigerung|Endbeschleunigung', caseSensitive: false);

  /// Zielpace aus dem Text eines Schritts; `null`, wenn keine oder keine eindeutige dasteht.
  static TrackPace? parse(String text) {
    final matches = _pattern.allMatches(text).toList();
    if (matches.length != 1 || _partial.hasMatch(text)) return null;
    final match = matches.single;
    int seconds(int minutes) => int.parse(match.group(minutes)!) * 60 + int.parse(match.group(minutes + 1)!);
    final from = seconds(1);
    final until = match.group(3) == null ? null : seconds(3);
    // Außerhalb davon ist es keine Laufpace.
    if ([from, ?until].any((pace) => pace < 120 || pace > 1200)) return null;
    // Ein Bereich bringt einen Teil des Spielraums schon mit.
    return TrackPace.perKilometer(from, until: until, tolerance: until == null ? defaultTolerance : rangeTolerance);
  }

  @override
  bool operator ==(Object other) => other is TrackPace && other.slowest == slowest && other.fastest == fastest;

  @override
  int get hashCode => Object.hash(slowest, fastest);
}

/// Ein Schritt; endet nach Strecke, nach Zeit oder (ohne beides) auf Knopfdruck.
final class TrackStep {
  const TrackStep(this.kind, {this.meters, this.seconds, this.pace, this.note = '', this.number, this.count});

  final WorkoutStepKind kind;
  final int? meters;
  final int? seconds;
  final TrackPace? pace;
  final String note;

  /// Bei Wiederholungen: die wievielte von wie vielen.
  final int? number;
  final int? count;

  String get name => switch (kind) {
    WorkoutStepKind.interval when number != null => tr('Intervall {0} von {1}', [number, count]),
    WorkoutStepKind.interval => tr('Hauptteil'),
    WorkoutStepKind.warmup => tr('Aufwärmen'),
    WorkoutStepKind.recovery => tr('Erholung'),
    WorkoutStepKind.cooldown => tr('Ausklang'),
  };

  /// „1 km“, „90 s“, „12 min“ bzw. „bis zum Knopf“.
  String get length => switch ((meters, seconds)) {
    (final meters?, _) => meters >= 1000 ? '${GermanFormat.number(meters / 1000)} km' : '$meters m',
    (_, final seconds?) => seconds % 60 == 0 ? tr('{0} min', [seconds ~/ 60]) : TrackFormat.clock(seconds),
    _ => tr('bis zum Knopf'),
  };
}

/// Intervalle zum Selbsteinstellen; die letzte Wahl bleibt gespeichert.
final class TrackIntervals {
  const TrackIntervals({
    this.warmupMinutes = 10,
    this.count = 5,
    this.workMeters = 1000,
    this.workSeconds,
    this.restSeconds = 90,
    this.cooldownMinutes = 10,
    this.pace,
  });

  static const minCount = 2;
  static const maxCount = 30;
  static const minuteChoices = [0, 5, 10, 15, 20];
  static const meterChoices = [200, 400, 600, 800, 1000, 1500, 2000, 3000, 5000];
  static const secondChoices = [30, 45, 60, 90, 120, 180, 240, 300, 480, 600, 1200];
  static const restChoices = [30, 45, 60, 90, 120, 180, 240, 300];

  final int warmupMinutes;
  final int count;

  /// Belastung nach Strecke oder, wenn [workSeconds] gesetzt ist, nach Zeit.
  final int workMeters;
  final int? workSeconds;
  final int restSeconds;
  final int cooldownMinutes;

  /// Zielpace der Belastung in Sekunden je Kilometer (nur zu Fuß).
  final int? pace;

  TrackIntervals copyWith({
    int? warmupMinutes,
    int? count,
    int? workMeters,
    int? Function()? workSeconds,
    int? restSeconds,
    int? cooldownMinutes,
    int? Function()? pace,
  }) => TrackIntervals(
    warmupMinutes: warmupMinutes ?? this.warmupMinutes,
    count: count ?? this.count,
    workMeters: workMeters ?? this.workMeters,
    workSeconds: workSeconds == null ? this.workSeconds : workSeconds(),
    restSeconds: restSeconds ?? this.restSeconds,
    cooldownMinutes: cooldownMinutes ?? this.cooldownMinutes,
    pace: pace == null ? this.pace : pace(),
  );

  TrackWorkout workout(TrackSport sport) {
    final target = sport.usesPace && pace != null ? TrackPace.perKilometer(pace!) : null;
    TrackStep work(int number) => TrackStep(
      WorkoutStepKind.interval,
      meters: workSeconds == null ? workMeters : null,
      seconds: workSeconds,
      pace: target,
      number: number,
      count: count,
    );
    return TrackWorkout(
      name: '$count × ${work(1).length}',
      steps: [
        if (warmupMinutes > 0) TrackStep(WorkoutStepKind.warmup, seconds: warmupMinutes * 60),
        for (var number = 1; number <= count; number++) ...[
          work(number),
          // Nach der letzten Belastung geht es direkt in den Ausklang.
          if (number < count) TrackStep(WorkoutStepKind.recovery, seconds: restSeconds),
        ],
        if (cooldownMinutes > 0) TrackStep(WorkoutStepKind.cooldown, seconds: cooldownMinutes * 60),
      ],
    );
  }

  Map<String, Object?> toJson() => {
    'warmup': warmupMinutes,
    'count': count,
    'meters': workMeters,
    'seconds': ?workSeconds,
    'rest': restSeconds,
    'cooldown': cooldownMinutes,
    'pace': ?pace,
  };

  static TrackIntervals fromJson(Object? json) {
    const standard = TrackIntervals();
    if (json is! Map) return standard;
    int among(String key, List<int> choices, int fallback) {
      final value = json[key];
      return value is int && choices.contains(value) ? value : fallback;
    }

    final (count, seconds, pace) = (json['count'], json['seconds'], json['pace']);
    return TrackIntervals(
      warmupMinutes: among('warmup', minuteChoices, standard.warmupMinutes),
      count: count is int ? count.clamp(minCount, maxCount) : standard.count,
      workMeters: among('meters', meterChoices, standard.workMeters),
      workSeconds: seconds is int && secondChoices.contains(seconds) ? seconds : null,
      restSeconds: among('rest', restChoices, standard.restSeconds),
      cooldownMinutes: among('cooldown', minuteChoices, standard.cooldownMinutes),
      pace: pace is int && TrackPaceChoice.values.contains(pace) ? pace : null,
    );
  }
}

/// Zielpace zur Wahl: 3:00 bis 9:00 min/km in 5-s-Schritten.
abstract final class TrackPaceChoice {
  static final List<int> values = [for (var pace = 180; pace <= 540; pace += 5) pace];

  static String label(int? pace) => pace == null ? tr('Ohne') : Units.text('${GermanFormat.minutesSeconds(pace)} /km');
}

/// Geführte Einheit als Folge von Schritten.
final class TrackWorkout {
  const TrackWorkout({required this.name, required this.steps});

  final String name;
  final List<TrackStep> steps;

  /// Einheit aus dem Plan (dieselben Schritte wie für die Uhr); `null`, wenn der Plan nichts Zählbares nennt.
  static TrackWorkout? ofPlan(WorkoutPlan plan) {
    final steps = <TrackStep>[];
    void add(WorkoutStep step, {int? number, int? count}) {
      switch (step) {
        case ExecutableStep(:final kind, :final end, :final note):
          final work = kind == WorkoutStepKind.interval;
          steps.add(
            TrackStep(
              kind,
              meters: end is EndMeters ? end.meters : null,
              seconds: end is EndSeconds ? end.seconds : null,
              pace: work && plan.sport == WorkoutSport.run ? TrackPace.parse(note) : null,
              note: note,
              number: work ? number : null,
              count: work ? count : null,
            ),
          );
        case RestStep(:final seconds):
          steps.add(TrackStep(WorkoutStepKind.recovery, seconds: seconds));
        case RepeatStep(:final count, steps: final inner):
          for (var index = 1; index <= count; index++) {
            for (final step in inner) {
              add(step, number: index, count: count);
            }
          }
      }
    }

    plan.steps.forEach(add);
    if (steps.every((step) => step.meters == null && step.seconds == null)) return null;
    return TrackWorkout(name: plan.name, steps: steps);
  }

  /// Einheit des adaptiven Ausdauerplans mit ihren Pace-Zielen; `null` für Schwimmen und Ruhetage.
  static TrackWorkout? ofEndurance(EnduranceWorkout workout) {
    if (workout.sport == EnduranceSport.swim || workout.steps.isEmpty) return null;
    TrackStep convert(EnduranceStep step, {int? number, int? count}) {
      final work = step.kind == WorkoutStepKind.interval;
      final target = step.target;
      return TrackStep(
        step.kind,
        meters: step.meters,
        seconds: step.seconds,
        // Beim Ein- und Auslaufen redet keiner ins Tempo hinein.
        pace: work && workout.sport == EnduranceSport.run && target.kind == TargetKind.pace && target.low > 0
            ? TrackPace.perKilometer(target.low, until: target.high, tolerance: TrackPace.rangeTolerance)
            : null,
        note: step.note,
        number: work ? number : null,
        count: work ? count : null,
      );
    }

    return TrackWorkout(
      name: workout.title,
      steps: [
        for (final block in workout.steps)
          ...switch (block) {
            EnduranceStep() => [convert(block)],
            EnduranceRepeat(:final count, :final steps) => [
              for (var number = 1; number <= count; number++)
                for (final step in steps) convert(step, number: number, count: count),
            ],
          },
      ],
    );
  }

  /// „10 min · 5 × 1 km · 10 min“: gleiche Wiederholungen zusammengefasst.
  String get summary {
    final parts = <String>[];
    for (final step in steps) {
      if (step.kind == WorkoutStepKind.recovery && step.number == null && steps.any((step) => step.number != null)) {
        continue;
      }
      if (step.number case final number? when number > 1) continue;
      parts.add(step.count == null ? '${step.length} ${step.name}' : '${step.count} × ${step.length}');
    }
    return parts.join(' · ');
  }
}

/// Führt durch die Schritte und meldet Wechsel, Restzeit und Ende.
final class TrackWorkoutRunner {
  TrackWorkoutRunner(this.workout);

  final TrackWorkout workout;
  int _index = 0;
  double _meters = 0;
  double _seconds = 0;
  bool _announcedRest = false;
  int _counted = 0;

  /// Laufender Schritt; `null` nach dem letzten.
  TrackStep? get step => _index < workout.steps.length ? workout.steps[_index] : null;
  TrackStep? get next => _index + 1 < workout.steps.length ? workout.steps[_index + 1] : null;
  bool get isDone => step == null;

  /// Anteil des laufenden Schritts (0–1); `null` ohne Ende.
  double? progress({required num seconds, required double meters}) => switch (step) {
    TrackStep(meters: final target?) => ((meters - _meters) / target).clamp(0.0, 1.0),
    TrackStep(seconds: final target?) => ((seconds - _seconds) / target).clamp(0.0, 1.0),
    _ => null,
  };

  /// „noch 640 m“ bzw. „noch 1:12“; `null` ohne Ende.
  String? remaining({required num seconds, required double meters}) => switch (step) {
    TrackStep(meters: final target?) => _distance(target - (meters - _meters)),
    TrackStep(seconds: final target?) => tr('noch {0}', [
      TrackFormat.clock((target - (seconds - _seconds)).clamp(0, target)),
    ]),
    _ => null,
  };

  static String _distance(double meters) {
    final left = meters < 0 ? 0.0 : meters;
    return Units.isImperial
        ? tr('noch {0}', [Units.distance(left)])
        : left >= 1000
        ? tr('noch {0} km', [TrackFormat.kilometers(left)])
        : tr('noch {0} m', [(left / 10).ceil() * 10]);
  }

  /// Ist der Schritt zu Ende?
  bool isDue({required num seconds, required double meters}) => (progress(seconds: seconds, meters: meters) ?? 0) >= 1;

  /// Nächster Schritt ab jetzt.
  void advance({required num seconds, required double meters}) {
    if (isDone) return;
    _index++;
    _meters = meters;
    _seconds = seconds.toDouble();
    _announcedRest = false;
    _counted = 0;
  }

  /// Ansagen im laufenden Schritt: „Noch eine Minute“, „Noch 200 Meter“ und die letzten drei Sekunden.
  List<RideCue> cues({required num seconds, required double meters}) {
    final step = this.step;
    if (step == null) return const [];
    final cues = <RideCue>[];
    if (step.meters case final target?) {
      final left = target - (meters - _meters);
      if (!_announcedRest && target >= 800 && left <= 200 && left > 50) {
        _announcedRest = true;
        cues.add(RideCue(speech: tr('Noch 200 Meter.')));
      }
    } else if (step.seconds case final target?) {
      final left = (target - (seconds - _seconds)).ceil();
      if (!_announcedRest && target >= RideCues.lastMinuteFrom && left <= 60 && left > 50) {
        _announcedRest = true;
        cues.add(RideCue(speech: tr('Noch eine Minute.')));
      }
      if (left <= 3 && left > 0 && left != _counted && next != null) {
        _counted = left;
        cues.add(const RideCue(tone: CueTone.countdown));
      }
    }
    return cues;
  }

  /// Ansage beim Beginn des laufenden Schritts; [finished]: Werte der Belastung davor.
  RideCue announce(TrackSport sport, {TrackLap? finished}) {
    final step = this.step;
    final result = finished == null
        ? null
        : tr('Geschafft in {0}, {1}', [
            TrackCues.duration(finished.seconds.round()),
            TrackCues.speed(sport, finished.speed) ?? '',
          ]).replaceFirst(RegExp(r', $'), '');
    if (step == null) {
      return RideCue(
        tone: CueTone.done,
        speech: [
          ?result,
          tr('Einheit geschafft'),
          tr('Du kannst weitermachen oder beenden'),
        ].map((part) => '$part.').join(' '),
      );
    }
    final length = switch ((step.meters, step.seconds)) {
      (final meters?, _) => TrackCues.distance(meters.toDouble()),
      (_, final seconds?) => TrackCues.duration(seconds),
      _ => null,
    };
    return RideCue(
      tone: CueTone.change,
      speech: [
        ?result,
        [step.name, ?length].join(': '),
        if (step.pace case final pace?) tr('Ziel {0}', [TrackCues.speed(sport, _middle(pace))]),
      ].map((part) => '$part.').join(' '),
    );
  }

  static double _middle(TrackPace pace) => 2 / (1 / pace.slowest + 1 / pace.fastest);
}

/// Meldet, wenn das Tempo spürbar neben der Vorgabe liegt – mit Geduld, denn an jeder Kurve schwankt die Ortung.
final class TrackPaceGuard {
  /// Nach Beginn oder Wechsel so lange still (s): Erst muss sich das Tempo einpendeln.
  static const settle = 25;

  /// So lange (s) daneben, bis die Ansage kommt, und so viel Abstand zur vorigen.
  static const patience = 12;
  static const gap = 60;

  TrackPace? _target;
  num _since = 0;
  num? _offSince;
  num? _said;
  int _side = 0;

  /// −1 zu langsam, 0 passt, 1 zu schnell.
  static int side(TrackPace? target, double? speed) => switch ((target, speed)) {
    (final target?, final speed?) when speed > 0 && speed < target.slowest => -1,
    (final target?, final speed?) when speed > target.fastest => 1,
    _ => 0,
  };

  RideCue? update({required TrackPace? target, required double? speed, required num seconds}) {
    if (target != _target) {
      _target = target;
      _since = seconds;
      _offSince = _said = null;
      _side = 0;
    }
    if (target == null || speed == null || speed <= 0 || seconds - _since < settle) return null;
    final now = side(target, speed);
    if (now != _side) {
      _side = now;
      _offSince = seconds;
    }
    final off = _offSince;
    if (now == 0 || off == null || seconds - off < patience) return null;
    if (_said case final said? when seconds - said < gap) return null;
    _said = seconds;
    return RideCue(
      tone: CueTone.change,
      speech:
          '${now < 0 ? tr('Etwas schneller') : tr('Etwas langsamer')}. ${TrackCues.speed(TrackSport.run, speed) ?? ''}.',
    );
  }
}
