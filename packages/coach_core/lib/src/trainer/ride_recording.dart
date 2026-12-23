/// Aufzeichnung einer Fahrt in AIronQuads oder unterwegs mit dem Telefon (`TrackRecorder`): FIT-Datei für Garmin
/// Connect, intervals.icu und andere Dienste sowie der Eintrag im Verlauf.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import '../fit/fit_decoder.dart';
import '../fit/fit_encoder.dart';
import '../garmin/garmin_activity.dart';
import '../garmin/garmin_workout.dart';
import '../profile/session_match.dart';
import '../record/track_sport.dart';
import '../routes/geo.dart';
import 'ride_summary.dart';
import 'trainer_workout.dart';

/// Beginn einer Runde: ab Messwert [start] (Index in den Messwerten); [kind] bei Einheiten die Art des Abschnitts.
typedef RideLapMark = ({int start, WorkoutStepKind? kind});

/// Eine aufgezeichnete Fahrt. Jeder Messwert steht für eine Sekunde und trägt die Uhrzeit am Ende dieser Sekunde;
/// Lücken über 1,5 s sind Pausen. [route]: Fahrt auf einer Strecke (mit Position, „virtuelle Radfahrt“), sonst
/// Indoor-Radfahren ohne Position.
final class RideRecording {
  RideRecording({
    required this.title,
    required List<RideSample> samples,
    this.route = false,
    List<RideLapMark> laps = const [],
    this.ftp,
    this.sport,
    this.weight,
    this._kilocalories,
  }) : samples = [
         for (final sample in samples)
           if (sample.time != null) sample,
       ],
       laps = _cleanLaps(laps, samples.length);

  /// Kürzere Fahrten werden nicht gespeichert (Ausprobieren, versehentlich gestartet).
  static const minSeconds = 60;

  /// FIT: Sportart Rad, Unterart Indoor-Radfahren bzw. virtuelle Aktivität.
  static const fitSportCycling = 2;
  static const fitIndoorCycling = 6;
  static const fitVirtualActivity = 58;

  /// Eigener Bereich der Kennung im Bereich nachgetragener Aktivitäten (`ManualActivity`, dort 0–1279).
  static const idRangeStart = 1536;

  /// Fahrt aus AIronQuads (gilt auch für früher gespeicherte, die kein eigenes Merkmal tragen).
  static bool isRide(int id) =>
      ManualActivity.isManual(id) && (-id - ManualActivity.idOffset - 1) % 2048 >= idRangeStart;

  final String title;
  final List<RideSample> samples;
  final bool route;
  final List<RideLapMark> laps;

  /// Draußen mit dem Telefon aufgezeichnet; `null` = Fahrt in AIronQuads.
  final TrackSport? sport;

  /// Körpergewicht in kg für die Energie ohne Leistungsmesser; `null` = unbekannt.
  final double? weight;
  final int? _kilocalories;

  bool get isOutdoor => sport != null;

  /// Unterwegs misst nichts die Leistung; 0 Watt wären falsch.
  late final bool _hasPower = !isOutdoor || samples.any((sample) => sample.power != null);
  late final ClimbCounter _outdoorClimb = ClimbCounter.of(samples.map((sample) => sample.altitude));

  /// FTP zum Zeitpunkt der Fahrt (für IF und TSS); `null` = unbekannt.
  final int? ftp;

  bool get isWorthSaving => samples.length >= minSeconds;

  /// Beginn der ersten Sekunde.
  DateTime get start => samples.first.time!.subtract(const Duration(seconds: 1));

  /// Ende der letzten Sekunde.
  DateTime get end => samples.last.time!;

  late final RideSummary summary = _summaryOf(samples);

  RideSummary _summaryOf(List<RideSample> samples) {
    final summary = RideSummary.of(samples);
    return _hasPower ? summary : summary.withoutPower();
  }

  /// Gefahrene Sekunden ohne Pausen.
  int get timerSeconds => samples.length;

  /// Sekunden vom Start bis zum Ende inklusive Pausen.
  int get elapsedSeconds => samples.isEmpty ? 0 : end.difference(start).inSeconds;

  /// Intensität (NP / FTP).
  double? get intensityFactor {
    final np = summary.normalizedPower;
    final threshold = ftp;
    if (np == null || threshold == null || threshold <= 0) return null;
    return np / threshold;
  }

  /// Training Stress Score: Stunden × IF² × 100.
  double? get trainingStress {
    final factor = intensityFactor;
    if (factor == null) return null;
    return timerSeconds / 3600 * factor * factor * 100;
  }

  /// Höhenmeter bergauf: aus den Höhen der Strecke, unterwegs aus denen des Telefons (mit Schwelle gegen Rauschen).
  double get elevationGain => isOutdoor ? _outdoorClimb.ascent : _climb(samples, up: true);

  double get elevationLoss => isOutdoor ? _outdoorClimb.descent : _climb(samples, up: false);

  /// Kilokalorien ≈ Arbeit in kJ (Wirkungsgrad um 24 % gleicht den Faktor 4,184 aus); unterwegs geschätzt.
  int get calories {
    final sport = this.sport;
    if (sport == null || _hasPower) return summary.kilojoules;
    return _kilocalories ??
        TrackEnergy.kilocalories(
          sport: sport,
          meters: summary.distanceMeters,
          seconds: timerSeconds,
          ascent: elevationGain,
          weight: weight,
        );
  }

  String get typeKey => sport?.typeKey ?? (route ? 'virtual_ride' : 'indoor_cycling');

  /// Bestes Tempo in m/s; unterwegs über fünf Sekunden gemittelt, damit ein Ausreißer der Ortung nicht zählt.
  double? get maxSpeed {
    if (samples.isEmpty) return null;
    if (!isOutdoor || samples.length < 6) return samples.map((sample) => sample.speed).reduce(math.max);
    var best = 0.0;
    for (var index = 5; index < samples.length; index++) {
      if (samples[index].time!.difference(samples[index - 5].time!).inSeconds > 6) continue;
      best = math.max(best, (samples[index].distance - samples[index - 5].distance) / 5);
    }
    return best;
  }

  /// Runden aus den Abschnitten einer Einheit (jeder Abschnitt eine Runde).
  static List<RideLapMark> workoutLaps(TrainerWorkout workout) {
    final marks = <RideLapMark>[];
    var start = 0;
    for (final segment in workout.segments) {
      marks.add((start: start, kind: segment.kind));
      start += segment.seconds;
    }
    return marks;
  }

  /// Fahrt aus ihrer FIT-Datei ([fit]); `null` ohne Messpunkte. Der Titel steht nicht in der Datei.
  static RideRecording? fromFit(FitActivity activity, {required String title}) {
    if (activity.records.isEmpty) return null;
    final indoor = activity.subSport == fitIndoorCycling || activity.subSport == fitVirtualActivity;
    final outdoor = indoor ? null : TrackSport.ofFit(activity.sport);
    var distance = 0.0;
    final samples = [
      for (final record in activity.records)
        RideSample(
          power: record.power?.round(),
          cadence: record.cadence,
          heartRate: record.heartRate?.round(),
          speed: record.speed ?? 0,
          distance: distance = record.distance ?? distance,
          time: FitEncoder.date(record.timestamp),
          latitude: record.latitude,
          longitude: record.longitude,
          altitude: record.altitude,
        ),
    ];
    final laps = <RideLapMark>[];
    for (final lap in activity.laps) {
      final start = lap.startTime;
      if (start == null) continue;
      // Der erste Messpunkt einer Runde trägt das Ende ihrer ersten Sekunde.
      final index = activity.records.indexWhere((record) => record.timestamp > start);
      if (index < 0) continue;
      laps.add((
        start: index,
        kind: switch (lap.intensity) {
          FitLapIntensity.warmup => WorkoutStepKind.warmup,
          FitLapIntensity.cooldown => WorkoutStepKind.cooldown,
          FitLapIntensity.recovery => WorkoutStepKind.recovery,
          _ => activity.laps.length > 1 ? WorkoutStepKind.interval : null,
        },
      ));
    }
    return RideRecording(
      title: title,
      samples: samples,
      route: activity.records.any((record) => record.latitude != null),
      laps: laps,
      ftp: activity.thresholdPower?.round(),
      sport: outdoor,
      kilocalories: outdoor == null ? null : activity.calories?.round(),
    );
  }

  static List<RideLapMark> _cleanLaps(List<RideLapMark> laps, int count) {
    final kept = <RideLapMark>[];
    for (final lap in [...laps]..sort((a, b) => a.start.compareTo(b.start))) {
      if (lap.start <= 0 || lap.start >= count) continue;
      if (kept.isNotEmpty && kept.last.start == lap.start) continue;
      kept.add(lap);
    }
    final first = laps.where((lap) => lap.start <= 0).lastOrNull;
    return [(start: 0, kind: first?.kind), ...kept];
  }

  static double _climb(List<RideSample> samples, {required bool up}) {
    var total = 0.0;
    RideSample? previous;
    for (final sample in samples) {
      final altitude = sample.altitude;
      if (altitude == null) continue;
      if (previous != null && !_isJump(previous, sample)) {
        final delta = altitude - previous.altitude!;
        if (up ? delta > 0 : delta < 0) total += delta.abs();
      }
      previous = sample;
    }
    return total;
  }

  /// Zu Freunden im Squad gesprungen: Die Stelle liegt viel weiter weg, als gefahren wurde. Der Höhenunterschied
  /// dazwischen zählt nicht als Höhenmeter.
  static bool _isJump(RideSample a, RideSample b) {
    final (fromLat, fromLon, toLat, toLon) = (a.latitude, a.longitude, b.latitude, b.longitude);
    if (fromLat == null || fromLon == null || toLat == null || toLon == null) return false;
    final apart = Geo.distance(GeoPoint(fromLat, fromLon), GeoPoint(toLat, toLon));
    return apart > 50 && apart > 3 * (b.distance - a.distance).abs();
  }

  /// Dateiname wie `aironludi-lauf-2026-12-23-0705.fit` bzw. `aironludi-rolle-2026-12-13-1805.fit`.
  String get fileName {
    final local = start.toLocal();
    String two(int value) => value.toString().padLeft(2, '0');
    final kind = switch (sport) {
      null => 'rolle',
      TrackSport.run => 'lauf',
      TrackSport.walk => 'gehen',
      TrackSport.bike => 'rad',
    };
    return 'aironludi-$kind-${local.year}-${two(local.month)}-${two(local.day)}-${two(local.hour)}${two(local.minute)}.fit';
  }

  /// Eintrag für den Verlauf (Kennung im Bereich nachgetragener Aktivitäten; eine spätere Kopie aus Garmin Connect
  /// erkennt die Zusammenführung an Sportart und Startzeit). Die Kennung folgt aus dem Beginn: Dieselbe Fahrt noch
  /// einmal zu speichern ersetzt den Eintrag, statt ihn zu verdoppeln.
  /// [id]: vorhandene Kennung behalten (aus der FIT-Datei wiederhergestellt; sie kennt nur ganze Sekunden).
  GarminActivity activity({int? id}) {
    final summary = this.summary;
    final milliseconds = start.millisecondsSinceEpoch;
    final unique = idRangeStart + (milliseconds % 60000) * (2048 - idRangeStart) ~/ 60000;
    id ??= -ManualActivity.idOffset - (milliseconds ~/ 60000) * 2048 - unique - 1;
    final local = start.toLocal();
    String two(int value) => value.toString().padLeft(2, '0');
    final cadences = [
      for (final sample in samples)
        if (sample.cadence case final cadence? when cadence > 0) cadence,
    ];
    final altitudes = [for (final sample in samples) ?sample.altitude];
    return GarminActivity(id)
      ..name = title
      ..typeKey = typeKey
      ..startLocal =
          '${local.year.toString().padLeft(4, '0')}-${two(local.month)}-${two(local.day)} '
          '${two(local.hour)}:${two(local.minute)}:${two(local.second)}'
      ..durationSeconds = timerSeconds.toDouble()
      ..movingSeconds = timerSeconds.toDouble()
      ..elapsedSeconds = elapsedSeconds.toDouble()
      ..distanceMeters = summary.distanceMeters
      ..averageSpeed = timerSeconds == 0 ? null : summary.distanceMeters / timerSeconds
      ..maxSpeed = maxSpeed
      ..averagePower = summary.averagePower?.toDouble()
      ..normalizedPower = summary.normalizedPower?.toDouble()
      ..maxPower = summary.maxPower?.toDouble()
      ..averageHeartRate = summary.averageHeartRate?.toDouble()
      ..maxHeartRate = summary.maxHeartRate?.toDouble()
      ..averageCadence = summary.averageCadence?.toDouble()
      ..maxCadence = cadences.isEmpty ? null : cadences.reduce(math.max).roundToDouble()
      ..calories = calories.toDouble()
      ..activeKilocalories = calories.toDouble()
      ..trainingLoad = trainingStress == null ? null : (trainingStress! * 10).round() / 10
      ..elevationGain = altitudes.isEmpty ? null : elevationGain
      ..elevationLoss = altitudes.isEmpty ? null : elevationLoss
      ..minElevation = altitudes.isEmpty ? null : altitudes.reduce(math.min)
      ..maxElevation = altitudes.isEmpty ? null : altitudes.reduce(math.max)
      ..lapCount = laps.length.toDouble();
  }

  /// FIT-Aktivität (Protokoll 2.0): Datei-Kennung, Start/Stopp je Pause, ein Messpunkt je Sekunde, Runden, Sitzung und
  /// Aktivität. Feldnummern laut FIT-SDK-Profil 21.x.
  Uint8List fit() {
    if (samples.isEmpty) throw StateError('Keine Messwerte');
    final encoder = FitEncoder();
    final startStamp = FitEncoder.timestamp(start);
    final endStamp = FitEncoder.timestamp(end);
    int stamp(RideSample sample) => FitEncoder.timestamp(sample.time!);
    int u32(double value) => value.round().clamp(0, 0xFFFFFFFE);
    int u16(num? value) => value == null ? 0xFFFF : value.round().clamp(0, 0xFFFE);
    int u8(num? value) => value == null ? 0xFF : value.round().clamp(0, 0xFE);
    int semicircles(double degrees) => (degrees * 2147483648 / 180).round();
    final subSport = isOutdoor ? 0 : (route ? fitVirtualActivity : fitIndoorCycling);

    encoder
      ..add(
        global: 0,
        fields: [
          const FitField(0, FitBaseType.enumeration, 4), // Typ: Aktivität
          const FitField(1, FitBaseType.uint16, 255), // Hersteller: development
          const FitField(2, FitBaseType.uint16, 2),
          const FitField(3, FitBaseType.uint32z, 20261213),
          FitField(4, FitBaseType.uint32, startStamp),
        ],
      )
      ..add(global: 21, fields: _event(startStamp, type: 0));

    // Messpunkte; Felder nur, wenn die Fahrt sie überhaupt hat (gleicher Aufbau für alle Punkte).
    final hasPower = samples.any((sample) => sample.power != null);
    final hasCadence = samples.any((sample) => sample.cadence != null);
    final hasHeart = samples.any((sample) => (sample.heartRate ?? 0) > 0);
    final hasPosition = samples.any((sample) => sample.latitude != null && sample.longitude != null);
    final hasAltitude = samples.any((sample) => sample.altitude != null);
    for (final (index, sample) in samples.indexed) {
      if (index > 0 && sample.time!.difference(samples[index - 1].time!).inMilliseconds > 1500) {
        // Pause: Stopp nach der letzten Sekunde davor, Start zu Beginn der nächsten.
        encoder
          ..add(global: 21, fields: _event(stamp(samples[index - 1]), type: 4))
          ..add(global: 21, fields: _event(stamp(sample) - 1, type: 0));
      }
      final latitude = sample.latitude;
      final longitude = sample.longitude;
      encoder.add(
        global: 20,
        fields: [
          FitField(253, FitBaseType.uint32, stamp(sample)),
          if (hasPosition) ...[
            FitField(0, FitBaseType.sint32, latitude == null ? 0x7FFFFFFF : semicircles(latitude)),
            FitField(1, FitBaseType.sint32, longitude == null ? 0x7FFFFFFF : semicircles(longitude)),
          ],
          if (hasAltitude)
            FitField(2, FitBaseType.uint16, sample.altitude == null ? 0xFFFF : u16((sample.altitude! + 500) * 5)),
          if (hasHeart) FitField(3, FitBaseType.uint8, (sample.heartRate ?? 0) > 0 ? u8(sample.heartRate) : 0xFF),
          if (hasCadence) FitField(4, FitBaseType.uint8, u8(sample.cadence)),
          FitField(5, FitBaseType.uint32, u32(sample.distance * 100)),
          FitField(6, FitBaseType.uint16, u16(sample.speed * 1000)),
          if (hasPower) FitField(7, FitBaseType.uint16, u16(sample.power)),
        ],
      );
    }
    encoder.add(global: 21, fields: _event(endStamp, type: 4));

    for (final (index, lap) in laps.indexed) {
      final last = index == laps.length - 1;
      final until = last ? samples.length : laps[index + 1].start;
      encoder.add(
        global: 19,
        fields: _lap(index, lap, until, last: last, subSport: subSport),
      );
    }

    final summary = this.summary;
    final cadences = [for (final sample in samples) sample.cadence ?? 0];
    final firstPosition = samples.where((sample) => sample.latitude != null && sample.longitude != null).firstOrNull;
    final factor = intensityFactor;
    final stress = trainingStress;
    encoder
      ..add(
        global: 18,
        fields: [
          FitField(253, FitBaseType.uint32, endStamp),
          const FitField(0, FitBaseType.enumeration, 8), // Ereignis: Sitzung
          const FitField(1, FitBaseType.enumeration, 1), // Stopp
          FitField(2, FitBaseType.uint32, startStamp),
          if (firstPosition != null) ...[
            FitField(3, FitBaseType.sint32, semicircles(firstPosition.latitude!)),
            FitField(4, FitBaseType.sint32, semicircles(firstPosition.longitude!)),
          ],
          FitField(5, FitBaseType.enumeration, sport?.fitSport ?? fitSportCycling),
          FitField(6, FitBaseType.enumeration, subSport),
          FitField(7, FitBaseType.uint32, u32(elapsedSeconds * 1000.0)),
          FitField(8, FitBaseType.uint32, u32(timerSeconds * 1000.0)),
          FitField(9, FitBaseType.uint32, u32(summary.distanceMeters * 100)),
          FitField(11, FitBaseType.uint16, u16(calories)),
          FitField(14, FitBaseType.uint16, u16(summary.distanceMeters / timerSeconds * 1000)),
          FitField(15, FitBaseType.uint16, u16(maxSpeed! * 1000)),
          if (summary.averageHeartRate != null) FitField(16, FitBaseType.uint8, u8(summary.averageHeartRate)),
          if (summary.maxHeartRate != null) FitField(17, FitBaseType.uint8, u8(summary.maxHeartRate)),
          if (summary.averageCadence != null) FitField(18, FitBaseType.uint8, u8(summary.averageCadence)),
          if (hasCadence) FitField(19, FitBaseType.uint8, u8(cadences.reduce(math.max))),
          if (summary.averagePower != null) FitField(20, FitBaseType.uint16, u16(summary.averagePower)),
          if (summary.maxPower != null) FitField(21, FitBaseType.uint16, u16(summary.maxPower)),
          if (hasAltitude) ...[
            FitField(22, FitBaseType.uint16, u16(elevationGain)),
            FitField(23, FitBaseType.uint16, u16(elevationLoss)),
          ],
          const FitField(25, FitBaseType.uint16, 0),
          FitField(26, FitBaseType.uint16, laps.length),
          if (summary.normalizedPower != null) FitField(34, FitBaseType.uint16, u16(summary.normalizedPower)),
          if (stress != null) FitField(35, FitBaseType.uint16, u16(stress * 10)),
          if (factor != null) FitField(36, FitBaseType.uint16, u16(factor * 1000)),
          if (ftp case final threshold? when threshold > 0) FitField(45, FitBaseType.uint16, u16(threshold)),
          if (_hasPower) FitField(48, FitBaseType.uint32, u32(summary.kilojoules * 1000.0)),
        ],
      )
      ..add(
        global: 34,
        fields: [
          FitField(253, FitBaseType.uint32, endStamp),
          FitField(0, FitBaseType.uint32, u32(timerSeconds * 1000.0)),
          const FitField(1, FitBaseType.uint16, 1),
          const FitField(2, FitBaseType.enumeration, 0), // manuell
          const FitField(3, FitBaseType.enumeration, 26), // Ereignis: Aktivität
          const FitField(4, FitBaseType.enumeration, 1),
          FitField(5, FitBaseType.uint32, (endStamp + end.toLocal().timeZoneOffset.inSeconds) & 0xFFFFFFFF),
        ],
      );
    return encoder.data();
  }

  /// Zeitnehmer-Ereignis: [type] 0 = Start, 4 = Stopp (alles).
  static List<FitField> _event(int timestamp, {required int type}) => [
    FitField(253, FitBaseType.uint32, timestamp),
    const FitField(0, FitBaseType.enumeration, 0),
    FitField(1, FitBaseType.enumeration, type),
  ];

  List<FitField> _lap(int index, RideLapMark lap, int until, {required bool last, required int subSport}) {
    final part = samples.sublist(lap.start, until);
    final before = lap.start == 0 ? 0.0 : samples[lap.start - 1].distance;
    final startTime = part.first.time!.subtract(const Duration(seconds: 1));
    final elapsed = part.last.time!.difference(startTime).inSeconds;
    final summary = _summaryOf(part);
    final distance = part.last.distance - before;
    final speeds = [for (final sample in part) sample.speed];
    final cadences = [for (final sample in part) sample.cadence ?? 0];
    final hasAltitude = part.any((sample) => sample.altitude != null);
    final climb = isOutdoor ? ClimbCounter.of(part.map((sample) => sample.altitude)) : null;
    int u16(num value) => value.round().clamp(0, 0xFFFE);
    int u8(num value) => value.round().clamp(0, 0xFE);
    // FIT `intensity`: 0 aktiv, 2 Aufwärmen, 3 Ausklang, 4 Erholung.
    final intensity = switch (lap.kind) {
      WorkoutStepKind.warmup => 2,
      WorkoutStepKind.cooldown => 3,
      WorkoutStepKind.recovery => 4,
      WorkoutStepKind.interval || null => 0,
    };
    return [
      FitField(253, FitBaseType.uint32, FitEncoder.timestamp(part.last.time!)),
      FitField(254, FitBaseType.uint16, index),
      const FitField(0, FitBaseType.enumeration, 9), // Ereignis: Runde
      const FitField(1, FitBaseType.enumeration, 1),
      FitField(2, FitBaseType.uint32, FitEncoder.timestamp(startTime)),
      FitField(7, FitBaseType.uint32, elapsed * 1000),
      FitField(8, FitBaseType.uint32, part.length * 1000),
      FitField(9, FitBaseType.uint32, (distance * 100).round().clamp(0, 0xFFFFFFFE)),
      if (_hasPower) FitField(11, FitBaseType.uint16, u16(summary.kilojoules)),
      FitField(13, FitBaseType.uint16, u16(distance / part.length * 1000)),
      FitField(14, FitBaseType.uint16, u16(speeds.reduce(math.max) * 1000)),
      if (summary.averageHeartRate case final heart?) FitField(15, FitBaseType.uint8, u8(heart)),
      if (summary.maxHeartRate case final heart?) FitField(16, FitBaseType.uint8, u8(heart)),
      if (summary.averageCadence case final cadence?) ...[
        FitField(17, FitBaseType.uint8, u8(cadence)),
        FitField(18, FitBaseType.uint8, u8(cadences.reduce(math.max))),
      ],
      if (summary.averagePower case final power?) FitField(19, FitBaseType.uint16, u16(power)),
      if (summary.maxPower case final power?) FitField(20, FitBaseType.uint16, u16(power)),
      if (hasAltitude) ...[
        FitField(21, FitBaseType.uint16, u16(climb?.ascent ?? _climb(part, up: true))),
        FitField(22, FitBaseType.uint16, u16(climb?.descent ?? _climb(part, up: false))),
      ],
      FitField(23, FitBaseType.enumeration, intensity),
      FitField(24, FitBaseType.enumeration, last ? 7 : 0), // Auslöser: Ende der Sitzung bzw. manuell
      FitField(25, FitBaseType.enumeration, sport?.fitSport ?? fitSportCycling),
      FitField(39, FitBaseType.enumeration, subSport),
    ];
  }
}
