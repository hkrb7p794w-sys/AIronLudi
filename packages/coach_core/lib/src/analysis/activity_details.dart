import '../app/app_terms.dart';
import '../fit/fit_decoder.dart';
import '../garmin/garmin_activity.dart';
import '../l10n/l10n.dart';
import '../units/units.dart';
import '../util/german_format.dart';

final class DetailRow {
  const DetailRow(this.label, this.value);

  final String label;
  final String value;

  String get id => label;

  @override
  bool operator ==(Object other) => other is DetailRow && other.label == label && other.value == value;

  @override
  int get hashCode => Object.hash(label, value);

  @override
  String toString() => '$label: $value';
}

final class DetailSection {
  const DetailSection(this.title, this.rows);

  final String title;
  final List<DetailRow> rows;

  String get id => title;
}

/// Aufbereitung einer Aktivität für die Detailansicht, gegliedert wie in Garmin Connect: Übersicht, Zeit, Tempo,
/// Herzfrequenz, Höhe, Laufdynamik, Leistung, Schwimmen, Trainingseffekt. Nur vorhandene Werte erscheinen.
abstract final class ActivityDetails {
  static List<DetailSection> sections(GarminActivity activity) {
    final sport = activity.sport;
    final sections = <DetailSection>[];
    void add(String title, List<DetailRow?> rows) {
      final present = rows.nonNulls.toList();
      if (present.isNotEmpty) sections.add(DetailSection(title, present));
    }

    DetailRow? row(String label, double? value, String Function(double value) format) {
      if (value == null || !value.isFinite || value <= 0) return null;
      return DetailRow(label, format(value));
    }

    String bpm(double value) => tr('{0} bpm', [value.round()]);
    String meters(double value) => Units.elevation(value);
    String rounded(double value) => '${value.round()}';

    add(tr('Übersicht'), [
      row(tr('Distanz'), activity.distanceMeters, (value) => distance(value, sport)),
      row(tr('Zeit'), activity.durationSeconds, duration),
      row(speedLabel(sport), activity.averageSpeed, (value) => speed(value, sport)),
      row(tr('Ø Herzfrequenz'), activity.averageHeartRate, bpm),
      row(tr('Kalorien'), activity.calories, (value) => tr('{0} kcal', [GermanFormat.grouped(value)])),
      row(tr('Anstieg'), activity.elevationGain, meters),
    ]);
    add(tr('Zeit'), [
      row(tr('Zeit'), activity.durationSeconds, duration),
      row(tr('Bewegungszeit'), activity.movingSeconds, duration),
      row(tr('Verstrichene Zeit'), activity.elapsedSeconds, duration),
    ]);
    add(sport == ActivitySport.run || sport == ActivitySport.swim ? tr('Pace') : tr('Geschwindigkeit'), [
      row(speedLabel(sport), activity.averageSpeed, (value) => speed(value, sport)),
      row(
        sport == ActivitySport.run ? tr('Beste Pace') : tr('Max. Geschwindigkeit'),
        activity.maxSpeed,
        (value) => speed(value, sport),
      ),
      row(tr('Ø bewegt'), movingSpeed(activity), (value) => speed(value, sport)),
    ]);
    add(tr('Herzfrequenz'), [
      row(tr('Ø Herzfrequenz'), activity.averageHeartRate, bpm),
      row(tr('Max. Herzfrequenz'), activity.maxHeartRate, bpm),
      ...zoneRows(activity.secondsInZones),
    ]);
    add(tr('Höhe'), [
      row(tr('Anstieg'), activity.elevationGain, meters),
      row(tr('Abstieg'), activity.elevationLoss, meters),
      row(tr('Min. Höhe'), activity.minElevation, meters),
      row(tr('Max. Höhe'), activity.maxElevation, meters),
    ]);
    final cadenceUnit = sport == ActivitySport.bike ? tr('U/min') : 'spm';
    add(sport == ActivitySport.run ? tr('Laufdynamik') : tr('Kadenz'), [
      row(tr('Ø Kadenz'), activity.averageCadence, (value) => '${value.round()} $cadenceUnit'),
      row(tr('Max. Kadenz'), activity.maxCadence, (value) => '${value.round()} $cadenceUnit'),
      row(
        tr('Ø Schrittlänge'),
        activity.strideLength,
        (value) => Units.isImperial
            ? '${GermanFormat.decimal(value / 100 * Units.feetPerMeter)} ft'
            : '${GermanFormat.number(value.roundToDouble() / 100)} m',
      ),
      row(tr('Ø Bodenkontaktzeit'), activity.groundContactTime, (value) => '${value.round()} ms'),
      row(
        tr('Ø Vertikale Bewegung'),
        activity.verticalOscillation,
        (value) => Units.text('${GermanFormat.decimal(value)} cm'),
      ),
      row(
        tr('Ø Vertikales Verhältnis'),
        activity.verticalRatio,
        (value) => GermanFormat.percent(GermanFormat.decimal(value)),
      ),
      row(tr('Schritte'), activity.steps, rounded),
    ]);
    add(tr('Leistung'), [
      row(tr('Ø Leistung'), activity.averagePower, (value) => '${value.round()} W'),
      row(tr('Max. Leistung'), activity.maxPower, (value) => '${value.round()} W'),
      row(
        AppTerms.pick(tr('Normalized Power'), tr('Gewichtete Leistung')),
        activity.normalizedPower,
        (value) => '${value.round()} W',
      ),
    ]);
    add(tr('Schwimmen'), [
      row(tr('Bahnlänge'), activity.poolLength, (value) => '${GermanFormat.number(value)} m'),
      row(tr('Bahnen'), activity.lengths, rounded),
      row(tr('Züge gesamt'), activity.strokes, rounded),
      row(tr('Ø Zugfrequenz'), activity.strokeRate, (value) => tr('{0} Züge/min', [value.round()])),
      row(GermanFormat.average('SWOLF'), activity.swolf, rounded),
    ]);
    add(tr('Trainingseffekt'), [
      row(tr('Aerob'), activity.aerobicTrainingEffect, GermanFormat.decimal),
      row(tr('Anaerob'), activity.anaerobicTrainingEffect, GermanFormat.decimal),
      if (activity.trainingEffectLabel case final label?) DetailRow(tr('Schwerpunkt'), effectLabel(label)),
      row(tr('Trainingsbelastung'), activity.trainingLoad, rounded),
      row('VO2max', activity.vo2Max, GermanFormat.decimal),
    ]);
    add(tr('Sonstiges'), [
      row(tr('Aktive Kalorien'), activity.activeKilocalories, (value) => tr('{0} kcal', [GermanFormat.grouped(value)])),
      if (activity.minTemperature case final value?)
        DetailRow(tr('Min. Temperatur'), Units.text('${value.round()} °C')),
      if (activity.maxTemperature case final value?)
        DetailRow(tr('Max. Temperatur'), Units.text('${value.round()} °C')),
      row(tr('Runden'), activity.lapCount, rounded),
      if (activity.locationName case final name?) DetailRow(tr('Ort'), name),
    ]);
    return sections;
  }

  static List<DetailRow> zoneRows(List<double>? zones) {
    if (zones == null || zones.length != 5) return const [];
    final total = zones.fold<double>(0, (sum, value) => sum + value);
    if (total <= 0) return const [];
    return [
      for (var index = 0; index < 5; index++)
        DetailRow(tr('Zone {0}', [index + 1]), '${duration(zones[index])} (${(zones[index] / total * 100).round()} %)'),
    ];
  }

  static double? movingSpeed(GarminActivity activity) {
    final distance = activity.distanceMeters;
    final moving = activity.movingSeconds;
    if (distance == null || moving == null || moving <= 0) return null;
    return distance / moving;
  }

  static String speedLabel(ActivitySport sport) =>
      sport == ActivitySport.run || sport == ActivitySport.swim ? 'Ø Pace' : tr('Ø Geschwindigkeit');

  /// Laufen: min/km, Schwimmen: min/100 m, sonst km/h.
  static String speed(double metersPerSecond, ActivitySport sport) {
    if (metersPerSecond <= 0) return '–';
    return switch (sport) {
      ActivitySport.run => '${clock(Units.splitMeters / metersPerSecond)} ${Units.paceUnit}',
      ActivitySport.swim => '${clock(100 / metersPerSecond)} /100 m',
      _ => '${GermanFormat.decimal(Units.fromKilometers(metersPerSecond * 3.6))} ${Units.speedUnit}',
    };
  }

  static String distance(double meters, ActivitySport sport) => sport == ActivitySport.swim
      ? '${meters.round()} m'
      : '${GermanFormat.number((meters / Units.splitMeters * 100).roundToDouble() / 100)} ${Units.distanceUnit}';

  /// „1:05:30“ bzw. „42:10“.
  static String duration(double seconds) {
    final total = seconds.round();
    final hours = total ~/ 3600;
    final minutes = total % 3600 ~/ 60;
    final rest = total % 60;
    String two(int value) => value.toString().padLeft(2, '0');
    return hours > 0 ? '$hours:${two(minutes)}:${two(rest)}' : '$minutes:${two(rest)}';
  }

  static String clock(double seconds) {
    final total = seconds.round();
    return '${total ~/ 60}:${(total % 60).toString().padLeft(2, '0')}';
  }

  static String effectLabel(String key) => switch (key.toUpperCase()) {
    'RECOVERY' => tr('Erholung'),
    'AEROBIC_BASE' => tr('Grundlage'),
    'TEMPO' => 'Tempo',
    'LACTATE_THRESHOLD' => tr('Laktatschwelle'),
    'SPEED' => tr('Schnelligkeit'),
    'VO2MAX' => 'VO2max',
    'ANAEROBIC_CAPACITY' => tr('Anaerobe Kapazität'),
    'SPRINT' => tr('Sprint'),
    _ => _capitalized(key),
  };

  /// Wie `String.capitalized` in Swift: jedes durch Leerraum getrennte Wort groß, der Rest klein.
  static String _capitalized(String text) => text
      .toLowerCase()
      .split(RegExp(r'(?<=\s)|(?=\s)'))
      .map((part) => part.isEmpty ? part : part[0].toUpperCase() + part.substring(1))
      .join();

  /// Höchstens [maxPoints] gemittelte Punkte für Diagramme. Laufkadenz wird auf Schritte pro Minute verdoppelt.
  static List<DetailSample> samples(FitActivity fit, ActivitySport sport, {int maxPoints = 300}) {
    final records = fit.records;
    if (records.isEmpty) return const [];
    final first = records.first;
    final byDistance = records.any((record) => (record.distance ?? 0) > 0);
    final bucket = records.length ~/ maxPoints > 1 ? records.length ~/ maxPoints : 1;
    final result = <DetailSample>[];
    double? mean(Iterable<double> values) =>
        values.isEmpty ? null : values.fold<double>(0, (sum, value) => sum + value) / values.length;
    for (var index = 0; index < records.length; index += bucket) {
      final slice = records.sublist(index, index + bucket < records.length ? index + bucket : records.length);
      final last = slice.last;
      final x = byDistance ? (last.distance ?? 0) / 1000 : (last.timestamp - first.timestamp) / 60;
      final speed = mean(slice.map((record) => record.speed).nonNulls.where((value) => value > 0.3));
      final pace = speed == null
          ? null
          : switch (sport) {
              ActivitySport.run => 1000 / speed,
              ActivitySport.swim => 100 / speed,
              _ => speed * 3.6,
            };
      final cadence = mean(slice.map((record) => record.cadence).nonNulls.where((value) => value > 0));
      result.add(
        DetailSample(
          x: (x * 1000).roundToDouble() / 1000,
          heartRate: mean(slice.map((record) => record.heartRate).nonNulls),
          pace: pace,
          altitude: mean(slice.map((record) => record.altitude).nonNulls),
          cadence: cadence == null ? null : (sport == ActivitySport.run ? cadence * 2 : cadence),
          power: mean(slice.map((record) => record.power).nonNulls),
        ),
      );
    }
    return result;
  }

  /// GPS-Strecke (höchstens [maxPoints] Punkte).
  static List<({double latitude, double longitude})> route(FitActivity fit, {int maxPoints = 1500}) {
    final points = [
      for (final record in fit.records)
        if ((record.latitude, record.longitude) case (final latitude?, final longitude?))
          (latitude: latitude, longitude: longitude),
    ];
    final step = points.length ~/ maxPoints > 1 ? points.length ~/ maxPoints : 1;
    return [for (var index = 0; index < points.length; index += step) points[index]];
  }
}

/// Punkt des Verlaufs aus der FIT-Datei.
final class DetailSample {
  const DetailSample({required this.x, this.heartRate, this.pace, this.altitude, this.cadence, this.power});

  /// km seit Start (oder Minuten, wenn keine Distanz vorliegt)
  final double x;
  final double? heartRate;

  /// Laufen: s/km, Schwimmen: s/100 m, sonst km/h
  final double? pace;
  final double? altitude;
  final double? cadence;
  final double? power;

  double get id => x;

  Map<String, Object?> toJson() => {
    'x': x,
    'heartRate': ?heartRate,
    'pace': ?pace,
    'altitude': ?altitude,
    'cadence': ?cadence,
    'power': ?power,
  };
}
