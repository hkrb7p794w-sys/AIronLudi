/// FTP-Rampentest, Aufzeichnung und Auswertung einer Fahrt in AIronQuads.
library;

import 'dart:math' as math;

import '../garmin/garmin_workout.dart';
import '../l10n/l10n.dart';
import 'auto_pause.dart';
import 'trainer_workout.dart';
import 'zwift_protocol.dart';

abstract final class RampTest {
  static const warmupSeconds = 300;
  static const stepSeconds = 60;
  static const stepWatts = 20;
  static const smallStepWatts = 10;
  static const smallFtp = 150;
  static const minStartWatts = 50;

  static const minSteps = 3;

  static const exhaustedSeconds = 10;
  static const exhaustedPowerShare = 0.5;
  static const exhaustedCadence = 50;

  /// Anteil der besten Minute, der als FTP gilt.
  static const ftpShare = 0.75;

  /// Mehr Stufen schafft niemand; die Einheit endet vorher mit „Ich kann nicht mehr“ oder dem Abbruch.
  static const maxSteps = 50;

  static bool _isSmall(int? ftp) => ftp != null && ftp > 0 && ftp < smallFtp;

  static int stepWattsFor(int? ftp) => _isSmall(ftp) ? smallStepWatts : stepWatts;

  static int startWatts(int? ftp) {
    if (ftp == null || ftp <= 0) return 100;
    final half = (ftp * 0.5 / 10).round() * 10;
    return _isSmall(ftp) ? math.max(half, minStartWatts) : half.clamp(80, 200);
  }

  static TrainerWorkout workout({int? ftp}) {
    final start = startWatts(ftp);
    final increase = stepWattsFor(ftp);
    return TrainerWorkout(
      title: tr('FTP-Rampentest'),
      segments: [
        TrainerSegment(
          seconds: warmupSeconds,
          startWatts: (start * 0.6).round(),
          endWatts: start,
          kind: WorkoutStepKind.warmup,
          label: tr('Einfahren'),
        ),
        for (var step = 0; step < maxSteps; step++)
          TrainerSegment(
            seconds: stepSeconds,
            startWatts: start + step * increase,
            kind: WorkoutStepKind.interval,
            label: tr('Stufe {0}', [step + 1]),
          ),
      ],
    );
  }

  /// FTP aus den Watt je Sekunde: 75 % der besten 60 Sekunden. `null` bei weniger als einer Minute.
  static int? ftp(List<int> wattsPerSecond) {
    final best = RideSummary.bestAverage(wattsPerSecond, 60);
    return best == null ? null : (best * ftpShare).round();
  }

  static int? ftpOfRide(List<int> wattsPerSecond) {
    if (wattsPerSecond.length <= warmupSeconds) return null;
    final test = wattsPerSecond.sublist(warmupSeconds);
    if (test.where((watts) => watts > 0).length < minSteps * stepSeconds) return null;
    return ftp(test);
  }

  static bool exhausted({required int elapsed, required List<RideSample> recent, required int targetWatts}) {
    if (elapsed < warmupSeconds + stepSeconds || recent.length < exhaustedSeconds) return false;
    return recent.sublist(recent.length - exhaustedSeconds).every((sample) => _gaveUp(sample, targetWatts));
  }

  static bool _gaveUp(RideSample sample, int targetWatts) {
    final power = sample.power;
    if (power == null) return false;
    if (power < AutoPause.minWatts) return true;
    return power < targetWatts * exhaustedPowerShare && (sample.cadence ?? 0) < exhaustedCadence;
  }
}

/// 20-Minuten-FTP-Test (Wunsch vom 21.12.2026): für Ausdauertypen meist genauer als die Rampe, und der Trainer muss
/// keine sehr hohen Stufen halten. Einfahren, kurzer Öffner, locker, dann 20 Minuten so gleichmäßig hart wie möglich,
/// Ausfahren. FTP = 95 % des besten 20-Minuten-Schnitts (übliche Auswertung; die Zahlen nur hier und in den Tests
/// ändern). Im Testblock hält der Trainer im ERG die bisherige FTP; mit dem Controller geht es in 5-W-Schritten hoch
/// oder runter.
abstract final class TwentyMinuteTest {
  static const warmupSeconds = 600;
  static const openerSeconds = 180;
  static const easySeconds = 300;
  static const testSeconds = 1200;
  static const cooldownSeconds = 300;

  /// Anteil des 20-Minuten-Schnitts, der als FTP gilt.
  static const ftpShare = 0.95;

  /// Ohne bekannte FTP rechnet die App mit 200 W.
  static const defaultFtp = 200;

  static TrainerWorkout workout({int? ftp}) {
    final base = ftp == null || ftp <= 0 ? defaultFtp : ftp;
    int share(double value) => (base * value).round();
    return TrainerWorkout(
      title: tr('FTP-Test 20 Minuten'),
      segments: [
        TrainerSegment(
          seconds: warmupSeconds,
          startWatts: share(0.5),
          endWatts: share(0.75),
          kind: WorkoutStepKind.warmup,
          label: tr('Einfahren'),
        ),
        TrainerSegment(
          seconds: openerSeconds,
          startWatts: share(1.0),
          kind: WorkoutStepKind.interval,
          label: tr('Öffner'),
        ),
        TrainerSegment(
          seconds: easySeconds,
          startWatts: share(0.55),
          kind: WorkoutStepKind.recovery,
          label: tr('Locker'),
        ),
        TrainerSegment(
          seconds: testSeconds,
          startWatts: base,
          kind: WorkoutStepKind.interval,
          label: tr('20 Minuten so hart wie möglich'),
        ),
        TrainerSegment(
          seconds: cooldownSeconds,
          startWatts: share(0.6),
          endWatts: share(0.4),
          kind: WorkoutStepKind.cooldown,
          label: tr('Ausfahren'),
        ),
      ],
    );
  }

  /// FTP aus den Watt je Sekunde: 95 % des besten 20-Minuten-Schnitts. `null`, solange keine 20 Minuten gefahren sind.
  static int? ftp(List<int> wattsPerSecond) {
    final best = RideSummary.bestAverage(wattsPerSecond, testSeconds);
    return best == null ? null : (best * ftpShare).round();
  }

  /// FTP aus der Aufzeichnung eines Tests: nur mit vollständig gefahrenem Testblock (Einfahren zählt nicht mit).
  static int? ftpOfRide(List<int> wattsPerSecond) {
    const start = warmupSeconds + openerSeconds + easySeconds;
    return ftp(wattsPerSecond.length <= start ? const [] : wattsPerSecond.sublist(start));
  }
}

/// Messwerte einer Sekunde.
final class RideSample {
  const RideSample({
    this.power,
    this.cadence,
    this.heartRate,
    this.speed = 0,
    this.distance = 0,
    this.time,
    this.latitude,
    this.longitude,
    this.altitude,
  });

  final int? power;
  final double? cadence;
  final int? heartRate;

  /// Tempo in m/s.
  final double speed;

  /// Strecke seit dem Start in Metern.
  final double distance;

  /// Uhrzeit der Messung (für die Aufzeichnung; Lücken sind Pausen).
  final DateTime? time;

  /// Stelle auf der Strecke (nur beim Nachfahren einer Strecke), Höhe in Metern.
  final double? latitude;
  final double? longitude;
  final double? altitude;
}

/// Auswertung einer Fahrt.
final class RideSummary {
  const RideSummary({
    required this.seconds,
    required this.distanceMeters,
    required this.kilojoules,
    this.averagePower,
    this.maxPower,
    this.normalizedPower,
    this.bestMinutePower,
    this.averageHeartRate,
    this.maxHeartRate,
    this.averageCadence,
  });

  final int seconds;
  final double distanceMeters;
  final int kilojoules;
  final int? averagePower;
  final int? maxPower;

  /// Normalisierte Leistung (gleitender 30-s-Schnitt, vierte Potenz) – bildet harte Intervalle besser ab als der
  /// Schnitt.
  final int? normalizedPower;
  final int? bestMinutePower;
  final int? averageHeartRate;
  final int? maxHeartRate;
  final int? averageCadence;

  /// Ohne Leistungsmesser (Aufzeichnung unterwegs) gibt es keine Watt und keine gemessene Arbeit.
  RideSummary withoutPower() => RideSummary(
    seconds: seconds,
    distanceMeters: distanceMeters,
    kilojoules: 0,
    averageHeartRate: averageHeartRate,
    maxHeartRate: maxHeartRate,
    averageCadence: averageCadence,
  );

  static RideSummary of(List<RideSample> samples) {
    final watts = [for (final sample in samples) sample.power ?? 0];
    final hearts = [
      for (final sample in samples)
        if (sample.heartRate case final heart? when heart > 0) heart,
    ];
    final cadences = [
      for (final sample in samples)
        if (sample.cadence case final cadence? when cadence > 0) cadence,
    ];
    int? average(List<num> values) =>
        values.isEmpty ? null : (values.fold<num>(0, (sum, value) => sum + value) / values.length).round();
    return RideSummary(
      seconds: samples.length,
      distanceMeters: samples.isEmpty ? 0 : samples.last.distance,
      kilojoules: (watts.fold(0, (sum, value) => sum + value) / 1000).round(),
      averagePower: samples.isEmpty ? null : average(watts),
      maxPower: watts.isEmpty ? null : watts.reduce(math.max),
      normalizedPower: normalized(watts),
      bestMinutePower: bestAverage(watts, 60)?.round(),
      averageHeartRate: average(hearts),
      maxHeartRate: hearts.isEmpty ? null : hearts.reduce(math.max),
      averageCadence: average(cadences),
    );
  }

  /// Bester Schnitt über [window] Sekunden; `null`, wenn kürzer.
  static double? bestAverage(List<int> watts, int window) {
    if (watts.length < window || window <= 0) return null;
    var sum = 0;
    for (var index = 0; index < window; index++) {
      sum += watts[index];
    }
    var best = sum;
    for (var index = window; index < watts.length; index++) {
      sum += watts[index] - watts[index - window];
      best = math.max(best, sum);
    }
    return best / window;
  }

  static int? normalized(List<int> watts) {
    if (watts.length < 30) return null;
    var sum = 0;
    for (var index = 0; index < 30; index++) {
      sum += watts[index];
    }
    var total = 0.0;
    var count = 0;
    for (var index = 30; index <= watts.length; index++) {
      if (index > 30) sum += watts[index - 1] - watts[index - 31];
      total += math.pow(sum / 30, 4);
      count++;
    }
    return math.pow(total / count, 0.25).round();
  }
}

/// Gekoppeltes Gerät (Trainer oder Controller); die Kennung gilt nur auf diesem Telefon. [zwiftKind]: Art des
/// Zwift-Controllers (bestimmt den Verbindungsgruß).
final class PairedTrainerDevice {
  const PairedTrainerDevice({required this.id, required this.name, this.zwiftKind});

  final String id;
  final String name;
  final ZwiftDeviceKind? zwiftKind;

  Map<String, Object?> toJson() => {'id': id, 'name': name, 'kind': ?zwiftKind?.code};

  static PairedTrainerDevice? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final name = json['name'];
    final kind = json['kind'];
    if (id is! String || id.isEmpty) return null;
    return PairedTrainerDevice(
      id: id,
      name: name is String && name.trim().isNotEmpty ? name : tr('Gerät'),
      zwiftKind: ZwiftDeviceKind.values.where((value) => value.code == kind).firstOrNull,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is PairedTrainerDevice && other.id == id && other.name == name && other.zwiftKind == zwiftKind;

  @override
  int get hashCode => Object.hash(id, name, zwiftKind);
}
