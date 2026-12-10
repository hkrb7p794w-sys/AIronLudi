import 'dart:math' as math;

import '../calendar/calendar_day.dart';
import '../garmin/daily_metrics.dart';
import '../integration/data_provider.dart';
import '../integration/source_merge.dart';

/// HRV-Messung am Morgen mit Pulssender (Verbesserung 23): RMSSD aus den RR-Intervallen eines Brustgurts, für alle
/// ohne nächtliche HRV von Garmin, WHOOP oder Health.
///
/// Ablauf wie bei Kurzmessungen am Morgen üblich: ruhig liegen oder sitzen, [HrvRecorder.settle] einpendeln (der Puls
/// beruhigt sich nach dem Hinlegen), dann [HrvRecorder.measure] messen. RMSSD aus 60 s stimmt für den Vergleich von
/// Tag zu Tag gut mit längeren Messungen überein (Esco & Flatt 2014, J Sports Sci Med 13:535–541; Plews et al. 2017,
/// Int J Sports Physiol Perform 12:1324–1328, Brustgurt als Referenz).
final class HrvMeasurement {
  const HrvMeasurement({
    required this.at,
    required this.rmssd,
    required this.heartRate,
    required this.intervals,
    required this.artifactShare,
  });

  /// Ende der Messung.
  final DateTime at;

  /// RMSSD in ms (eine Nachkommastelle).
  final double rmssd;

  /// Mittlerer Puls während der Messung (bpm).
  final int heartRate;

  /// Gültige RR-Intervalle der Messphase.
  final int intervals;

  /// Anteil verworfener Intervalle (0–1).
  final double artifactShare;

  CalendarDay get day => CalendarDay.fromDate(at);

  Map<String, Object?> toJson() => {
    'at': at.toUtc().toIso8601String(),
    'rmssd': rmssd,
    'heartRate': heartRate,
    'intervals': intervals,
    'artifactShare': artifactShare,
  };

  /// Tolerant: `null` bei fehlenden oder unplausiblen Werten.
  static HrvMeasurement? fromJson(Object? json) {
    if (json is! Map) return null;
    final at = json['at'] is String ? DateTime.tryParse(json['at'] as String)?.toLocal() : null;
    final rmssd = json['rmssd'];
    final heartRate = json['heartRate'];
    final intervals = json['intervals'];
    final artifacts = json['artifactShare'];
    if (at == null || rmssd is! num || heartRate is! int || intervals is! int || artifacts is! num) return null;
    if (rmssd <= 0 || rmssd > 400 || heartRate < 25 || heartRate > 220 || artifacts < 0 || artifacts > 1) return null;
    return HrvMeasurement(
      at: at,
      rmssd: rmssd.toDouble(),
      heartRate: heartRate,
      intervals: intervals,
      artifactShare: artifacts.toDouble(),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is HrvMeasurement &&
      other.at == at &&
      other.rmssd == rmssd &&
      other.heartRate == heartRate &&
      other.intervals == intervals &&
      other.artifactShare == artifactShare;

  @override
  int get hashCode => Object.hash(at, rmssd, heartRate, intervals, artifactShare);
}

/// Phase der laufenden Messung.
enum HrvPhase { settling, measuring, done }

/// Warum eine Messung nichts ergab (je mit eigenem Text und Ausweg in der Oberfläche).
enum HrvProblem {
  /// Der Sender liefert keine RR-Intervalle (viele Uhren beim Übertragen der Herzfrequenz).
  noIntervals,

  /// Zu wenige gültige Intervalle (Verbindung unterbrochen, Gurt verrutscht).
  tooFew,

  /// Zu viele verworfene Intervalle (Bewegung, Extraschläge).
  unsteady,
}

/// Sammelt RR-Intervalle und rechnet RMSSD.
///
/// Fehlschläge werden verworfen: Intervalle außerhalb 300–2000 ms (über 200 bzw. unter 30 bpm) und solche, die mehr als
/// 20 % vom letzten gültigen abweichen (Extraschlag mit Pause danach, verlorener Schlag). Verglichen wird mit dem
/// letzten gültigen, damit nach einem Extraschlag nicht auch der folgende normale Schlag verloren geht. Differenzen
/// zählen nur zwischen zwei direkt aufeinanderfolgenden gültigen Intervallen der Messphase. Weichen fünf Intervalle in
/// Folge ab, gilt das letzte als neue Bezugsgröße (der Puls hat sich wirklich verändert).
final class HrvRecorder {
  HrvRecorder({
    required this.start,
    this.settle = const Duration(seconds: 60),
    this.measure = const Duration(seconds: 60),
  });

  static const minimumInterval = 300.0;
  static const maximumInterval = 2000.0;
  static const maximumJump = 0.2;
  static const maximumArtifactShare = 0.2;
  static const minimumIntervals = 40;
  static const _resetAfter = 5;

  final DateTime start;
  final Duration settle;
  final Duration measure;

  DateTime get end => start.add(settle).add(measure);

  double? _reference;
  bool _previousValid = false;
  bool _previousCounted = false;
  int _rejectedInRow = 0;
  int _received = 0;
  int _valid = 0;
  int _total = 0;
  double _sum = 0;
  double _squares = 0;
  int _differences = 0;

  /// Es kamen überhaupt RR-Intervalle an (auch beim Einpendeln).
  bool get hasIntervals => _received > 0;

  HrvPhase phase(DateTime now) {
    if (now.isBefore(start.add(settle))) return HrvPhase.settling;
    if (now.isBefore(end)) return HrvPhase.measuring;
    return HrvPhase.done;
  }

  /// Fortschritt der ganzen Messung (0–1).
  double progress(DateTime now) {
    final total = settle + measure;
    final elapsed = now.difference(start);
    if (elapsed <= Duration.zero) return 0;
    if (elapsed >= total) return 1;
    return elapsed.inMilliseconds / total.inMilliseconds;
  }

  Duration remaining(DateTime now) {
    final rest = end.difference(now);
    return rest.isNegative ? Duration.zero : rest;
  }

  /// RR-Intervalle (ms) einer Benachrichtigung des Senders, empfangen um [at]. Beim Einpendeln dienen sie nur als
  /// Bezug für den Filter; nach dem Ende zählen sie nicht mehr.
  void add(List<double> intervals, {required DateTime at}) {
    final phase = this.phase(at);
    if (phase == HrvPhase.done || at.isBefore(start)) return;
    final counts = phase == HrvPhase.measuring;
    for (final interval in intervals) {
      _received += 1;
      if (counts) _total += 1;
      final inRange = interval >= minimumInterval && interval <= maximumInterval;
      final reference = _reference;
      final steady = reference == null || (interval - reference).abs() <= reference * maximumJump;
      if (!inRange) {
        _previousValid = false;
        _previousCounted = false;
        continue;
      }
      if (!steady) {
        _previousValid = false;
        _previousCounted = false;
        _rejectedInRow += 1;
        if (_rejectedInRow >= _resetAfter) {
          _reference = interval;
          _rejectedInRow = 0;
        }
        continue;
      }
      if (counts) {
        if (_previousValid && _previousCounted && reference != null) {
          final difference = interval - reference;
          _squares += difference * difference;
          _differences += 1;
        }
        _valid += 1;
        _sum += interval;
      }
      _reference = interval;
      _previousValid = true;
      _previousCounted = counts;
      _rejectedInRow = 0;
    }
  }

  /// Ergebnis nach der Messung; [at] = Ende (Zeitpunkt der Messung).
  ({HrvMeasurement? measurement, HrvProblem? problem}) finish({required DateTime at}) {
    if (!hasIntervals) return (measurement: null, problem: HrvProblem.noIntervals);
    // Erst „zu wenige“ (Verbindung weg), dann „zu unruhig“, dann wieder „zu wenige“ gültige Paare.
    if (_total < minimumIntervals) return (measurement: null, problem: HrvProblem.tooFew);
    final artifacts = 1 - _valid / _total;
    if (artifacts > maximumArtifactShare) return (measurement: null, problem: HrvProblem.unsteady);
    if (_valid < minimumIntervals || _differences < minimumIntervals - 1) {
      return (measurement: null, problem: HrvProblem.tooFew);
    }
    final rmssd = math.sqrt(_squares / _differences);
    return (
      measurement: HrvMeasurement(
        at: at,
        rmssd: (rmssd * 10).round() / 10,
        heartRate: (60000 / (_sum / _valid)).round(),
        intervals: _valid,
        artifactShare: (artifacts * 1000).round() / 1000,
      ),
      problem: null,
    );
  }
}

/// Wie liegt eine Messung gegenüber den bisherigen?
enum HrvStanding { below, usual, above }

/// Vergleich mit den eigenen Messungen: Mittel und Streuung von ln(RMSSD) der letzten [window] Tage vor dem Tag der
/// Messung, wie beim HRV-Trend (`HrvTrend`, Plews et al. 2013). Außerhalb von Mittel ± 1 SD gilt als auffällig.
final class HrvComparison {
  const HrvComparison({required this.usual, required this.low, required this.high, required this.standing});

  static const window = 30;
  static const minimumCount = 5;

  /// Üblicher Wert (ms, zurückgerechnet aus ln).
  final double usual;
  final double low;
  final double high;
  final HrvStanding standing;

  /// `null` mit weniger als [minimumCount] früheren Messungen.
  static HrvComparison? of(HrvMeasurement measurement, List<HrvMeasurement> history) {
    final day = measurement.day;
    final earlier = [
      for (final entry in history)
        if (entry.day.daysUntil(day) > 0 && entry.day.daysUntil(day) <= window && entry.rmssd > 0)
          math.log(entry.rmssd),
    ];
    if (earlier.length < minimumCount) return null;
    final mean = earlier.reduce((a, b) => a + b) / earlier.length;
    final sd = math.sqrt(
      earlier.map((value) => (value - mean) * (value - mean)).reduce((a, b) => a + b) / (earlier.length - 1),
    );
    final value = math.log(measurement.rmssd);
    return HrvComparison(
      usual: math.exp(mean),
      low: math.exp(mean - sd),
      high: math.exp(mean + sd),
      standing: value < mean - sd
          ? HrvStanding.below
          : value > mean + sd
          ? HrvStanding.above
          : HrvStanding.usual,
    );
  }
}

/// Gespeicherte Messungen (eine je Tag, die neueste des Tages gilt), höchstens [limit] Tage.
final class HrvMeasurementLog {
  HrvMeasurementLog([List<HrvMeasurement> entries = const []]) : entries = _normalized(entries);

  static const limit = 120;

  /// Älteste zuerst.
  final List<HrvMeasurement> entries;

  HrvMeasurement? on(CalendarDay day) {
    for (final entry in entries) {
      if (entry.day == day) return entry;
    }
    return null;
  }

  HrvMeasurement? get latest => entries.isEmpty ? null : entries.last;

  /// Neue Messung; ersetzt eine frühere vom selben Tag.
  HrvMeasurementLog adding(HrvMeasurement measurement) => HrvMeasurementLog([
    for (final entry in entries)
      if (entry.day != measurement.day) entry,
    measurement,
  ]);

  List<Map<String, Object?>> toJson() => [for (final entry in entries) entry.toJson()];

  /// Tolerant: unlesbare Einträge fallen weg.
  static HrvMeasurementLog fromJson(Object? json) =>
      HrvMeasurementLog(json is List ? [for (final item in json) ?HrvMeasurement.fromJson(item)] : const []);

  static List<HrvMeasurement> _normalized(List<HrvMeasurement> entries) {
    final byDay = <CalendarDay, HrvMeasurement>{};
    for (final entry in entries) {
      final known = byDay[entry.day];
      if (known == null || !entry.at.isBefore(known.at)) byDay[entry.day] = entry;
    }
    final sorted = byDay.values.toList()..sort((a, b) => a.at.compareTo(b.at));
    return List.unmodifiable(sorted.length > limit ? sorted.sublist(sorted.length - limit) : sorted);
  }
}

/// Morgenmessung als HRV des Tages, wenn keine Quelle eine liefert (Garmin, WHOOP und Health haben Vorrang: Sie messen
/// die ganze Nacht).
abstract final class MorningHrv {
  /// Setzt `hrvLastNightAverage` aus [measurement], falls [metrics] keine HRV hat; gibt zurück, ob sich etwas änderte.
  static bool fill(DailyMetrics metrics, HrvMeasurement? measurement) {
    if (measurement == null || measurement.day != metrics.day) return false;
    if (MetricsMerge.hasValues(DataKind.hrv, metrics)) return false;
    metrics.hrvLastNightAverage = measurement.rmssd;
    return true;
  }
}
