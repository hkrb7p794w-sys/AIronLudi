/// Bestzeiten und Ghost für AIronQuads: Ergebnis je Strecke und Ziel („Wie weit?“), Bestwerte an Anstiegen und der
/// Vergleich mit der besten früheren Fahrt während der Fahrt.
library;

import 'dart:math' as math;

import '../l10n/l10n.dart';
import '../units/units.dart';
import '../util/enum_codec.dart';
import '../util/german_format.dart';
import 'indoor_route.dart';
import 'ride_goal.dart';
import 'ride_summary.dart';
import 'route_climbs.dart';

/// Ergebnis einer bis zum Ziel gefahrenen Strecke.
final class RideResult {
  const RideResult({
    required this.key,
    required this.title,
    required this.date,
    required this.seconds,
    required this.meters,
    this.byTime = false,
    this.averageWatts,
    this.elevationGain = 0,
    this.track = const [],
    this.workout,
  });

  /// Strecke und Ziel (`RideRecords.keyOf`).
  final String key;
  final String title;
  final DateTime date;

  /// Fahrzeit in Sekunden (ohne Pausen).
  final int seconds;
  final double meters;

  /// Ziel nach Zeit: Bestwert ist die weiteste Strecke, sonst die kürzeste Zeit.
  final bool byTime;
  final int? averageWatts;
  final double elevationGain;

  /// Sekunden bei jedem vollen [RideRecords.trackStep] Meter (für den Ghost).
  final List<int> track;

  /// Workout, mit dem gefahren wurde.
  final String? workout;

  double get speedKmh => seconds <= 0 ? 0 : meters / seconds * 3.6;

  /// Besser als [other] (gleiche Strecke und gleiches Ziel)?
  bool beats(RideResult other) => byTime ? meters > other.meters + 0.5 : seconds < other.seconds;

  /// Wo der Ghost nach [elapsed] Sekunden ist (Meter); nach dem Ende am Ende.
  double metersAt(num elapsed) {
    if (elapsed <= 0) return 0;
    if (track.isEmpty) return math.min(meters, meters * elapsed / math.max(1, seconds));
    var previous = 0;
    for (final (index, second) in track.indexed) {
      if (second >= elapsed) {
        final span = second - previous;
        final from = index * RideRecords.trackStep;
        return from + (span <= 0 ? 0 : (elapsed - previous) / span * RideRecords.trackStep);
      }
      previous = second;
    }
    // Hinter der letzten Marke: gleichmäßig bis zum Ende.
    final rest = meters - track.length * RideRecords.trackStep;
    final restSeconds = seconds - previous;
    if (rest <= 0 || restSeconds <= 0) return meters;
    return math.min(meters, track.length * RideRecords.trackStep + (elapsed - previous) / restSeconds * rest);
  }

  /// Wann der Ghost bei [at] Metern war (Sekunden); `null` hinter seinem Ende.
  double? secondsAt(double at) {
    if (at <= 0) return 0;
    if (at > meters) return null;
    final index = at ~/ RideRecords.trackStep;
    final from = index == 0 ? 0 : (index - 1 < track.length ? track[index - 1] : null);
    final to = index < track.length ? track[index] : seconds;
    if (from == null) return null;
    final spanMeters = index < track.length ? RideRecords.trackStep : meters - index * RideRecords.trackStep;
    if (spanMeters <= 0) return to.toDouble();
    return from + (to - from) * (at - index * RideRecords.trackStep) / spanMeters;
  }

  RideResult withoutTrack() => RideResult(
    key: key,
    title: title,
    date: date,
    seconds: seconds,
    meters: meters,
    byTime: byTime,
    averageWatts: averageWatts,
    elevationGain: elevationGain,
    workout: workout,
  );

  Map<String, Object?> toJson() => {
    'key': key,
    'title': title,
    'date': date.toIso8601String(),
    'seconds': seconds,
    'meters': (meters * 10).round() / 10,
    if (byTime) 'byTime': true,
    'watts': ?averageWatts,
    'gain': elevationGain.round(),
    if (track.isNotEmpty) 'track': track,
    'workout': ?workout,
  };

  static RideResult? fromJson(Object? json) {
    if (json is! Map) return null;
    final key = json['key'];
    final date = DateTime.tryParse(json['date']?.toString() ?? '');
    final seconds = jsonInt(json['seconds']);
    final meters = jsonDouble(json['meters']);
    if (key is! String || date == null || seconds == null || seconds <= 0 || meters == null) return null;
    final track = json['track'];
    return RideResult(
      key: key,
      title: json['title']?.toString() ?? L10n.pick(german: 'Strecke', english: 'Route'),
      date: date,
      seconds: seconds,
      meters: meters,
      byTime: json['byTime'] == true,
      averageWatts: jsonInt(json['watts']),
      elevationGain: jsonDouble(json['gain']) ?? 0,
      track: [
        if (track is List)
          for (final value in track) ?jsonInt(value),
      ],
      workout: json['workout']?.toString(),
    );
  }
}

/// Bestwert an einem Anstieg; gleich, auf welcher Strecke oder in welchem Teilstück er gefahren wurde.
final class ClimbRecord {
  const ClimbRecord({
    required this.key,
    required this.length,
    required this.grade,
    required this.seconds,
    required this.date,
    this.averageWatts,
  });

  /// Lage von Anfang und Ende (`RideRecords.climbKey`).
  final String key;
  final double length;

  /// Mittlere Steigung in Prozent.
  final double grade;
  final int seconds;
  final DateTime date;
  final int? averageWatts;

  /// „1,2 km mit 6,1 %“.
  String get label => tr('{0} km mit {1} %', [
    GermanFormat.decimal((length / 100).round() / 10),
    GermanFormat.decimal((grade * 10).round() / 10),
  ]);

  Map<String, Object?> toJson() => {
    'key': key,
    'length': length.round(),
    'grade': (grade * 10).round() / 10,
    'seconds': seconds,
    'date': date.toIso8601String(),
    'watts': ?averageWatts,
  };

  static ClimbRecord? fromJson(Object? json) {
    if (json is! Map) return null;
    final key = json['key'];
    final date = DateTime.tryParse(json['date']?.toString() ?? '');
    final seconds = jsonInt(json['seconds']);
    if (key is! String || date == null || seconds == null || seconds <= 0) return null;
    return ClimbRecord(
      key: key,
      length: jsonDouble(json['length']) ?? 0,
      grade: jsonDouble(json['grade']) ?? 0,
      seconds: seconds,
      date: date,
      averageWatts: jsonInt(json['watts']),
    );
  }
}

/// Bestzeiten eines Benutzers.
final class RideRecords {
  const RideRecords({this.best = const {}, this.strongest = const {}, this.climbs = const {}});

  /// Abstand der Marken für den Ghost (Meter).
  static const trackStep = 100.0;

  /// Schnellste (bei Zeit: weiteste) Fahrt je Strecke und Ziel, mit Spur für den Ghost.
  final Map<String, RideResult> best;

  /// Fahrt mit den meisten Watt im Mittel je Strecke und Ziel (ohne Spur).
  final Map<String, RideResult> strongest;

  /// Schnellste Fahrt je Anstieg.
  final Map<String, ClimbRecord> climbs;

  bool get isEmpty => best.isEmpty && climbs.isEmpty;

  /// Schlüssel aus der gefahrenen Strecke (schon nach „Wie weit?“ zugeschnitten) und der Grenze.
  static String keyOf(IndoorRoute route, RideLimit limit) =>
      '${route.hash}|${limit.meters?.round() ?? ''}|${limit.seconds ?? ''}';

  /// Schlüssel eines Anstiegs aus der Lage von Anfang und Ende (auf ≈ 10 m genau).
  static String climbKey(IndoorRoute route, RouteClimb climb) {
    String at(double meters) {
      final position = route.at(meters);
      return '${position.latitude.toStringAsFixed(4)},${position.longitude.toStringAsFixed(4)}';
    }

    return 'climb:${at(climb.start)}-${at(climb.end)}';
  }

  /// Ergebnis aus den Messwerten einer Fahrt (ein Messwert je Sekunde, Strecke kumuliert).
  static RideResult result({
    required IndoorRoute route,
    required RideLimit limit,
    required List<RideSample> samples,
    required DateTime date,
    double elevationGain = 0,
    String? workout,
  }) {
    final meters = samples.isEmpty ? 0.0 : samples.last.distance;
    final powers = [for (final sample in samples) ?sample.power];
    return RideResult(
      key: keyOf(route, limit),
      title: route.title,
      date: date,
      seconds: samples.length,
      meters: meters,
      byTime: limit.seconds != null,
      averageWatts: powers.isEmpty ? null : (powers.reduce((a, b) => a + b) / powers.length).round(),
      elevationGain: elevationGain,
      track: [for (var mark = trackStep; mark <= meters; mark += trackStep) _secondAt(samples, mark).round()],
      workout: workout,
    );
  }

  /// Zeitpunkt (Sekunden ab Start), an dem die Fahrt [meters] erreichte; Messwert i gilt am Ende der Sekunde i + 1.
  static double _secondAt(List<RideSample> samples, double meters) {
    var previous = 0.0;
    for (final (index, sample) in samples.indexed) {
      if (sample.distance >= meters) {
        final span = sample.distance - previous;
        return index + (span <= 0 ? 1 : (meters - previous) / span);
      }
      previous = sample.distance;
    }
    return samples.length.toDouble();
  }

  /// Anstiege, die vollständig gefahren wurden (bei Runden die schnellste Runde). Mit [after] nur die, die erst nach so
  /// vielen Metern oben waren – die davor sind schon gewertet (Weiterfahren nach dem Ziel).
  static List<ClimbRecord> climbResults({
    required IndoorRoute route,
    required List<RouteClimb> climbs,
    required List<RideSample> samples,
    required DateTime date,
    double after = 0,
  }) {
    if (samples.isEmpty) return const [];
    final total = samples.last.distance;
    final results = <ClimbRecord>[];
    for (final climb in climbs) {
      ClimbRecord? fastest;
      for (var lap = 0; ; lap++) {
        final offset = lap * route.length;
        if (offset + climb.end > total || (lap > 0 && !route.isLoop)) break;
        if (offset + climb.end <= after) continue;
        final from = _secondAt(samples, offset + climb.start);
        final to = _secondAt(samples, offset + climb.end);
        final seconds = (to - from).round();
        if (seconds <= 0) continue;
        final powers = [
          for (var index = from.floor(); index < math.min(samples.length, to.ceil()); index++) ?samples[index].power,
        ];
        final record = ClimbRecord(
          key: climbKey(route, climb),
          length: climb.length,
          grade: climb.averageGrade,
          seconds: seconds,
          date: date,
          averageWatts: powers.isEmpty ? null : (powers.reduce((a, b) => a + b) / powers.length).round(),
        );
        if (fastest == null || record.seconds < fastest.seconds) fastest = record;
      }
      if (fastest != null) results.add(fastest);
    }
    return results;
  }

  /// Nimmt eine Fahrt auf und meldet neue Bestwerte. [completed]: bis zum Ziel gefahren – nur dann zählt sie für
  /// Strecke und Ziel; Anstiege zählen immer, wenn sie ganz gefahren wurden.
  ({RideRecords records, List<String> news}) add(
    RideResult? result, {
    List<ClimbRecord> climbs = const [],
    bool completed = true,
  }) {
    final news = <String>[];
    final best = {...this.best};
    final strongest = {...this.strongest};
    if (result != null && completed && result.seconds > 0) {
      final previous = best[result.key];
      if (previous == null) {
        best[result.key] = result;
        news.add(tr('Erste Fahrt auf dieser Strecke – ab jetzt fährt dein Ghost mit.'));
      } else if (result.beats(previous)) {
        best[result.key] = result;
        news.add(
          result.byTime
              ? tr(
                  'Neuer Bestwert: {0} '
                  '({1} weiter)',
                  [_kilometers(result.meters), _kilometers(result.meters - previous.meters)],
                )
              : tr('Neue Bestzeit: {0} ({1} schneller)', [
                  clock(result.seconds),
                  clock(previous.seconds - result.seconds),
                ]),
        );
      }
      final watts = result.averageWatts;
      final strongestBefore = strongest[result.key];
      if (watts != null && (strongestBefore?.averageWatts ?? 0) < watts) {
        strongest[result.key] = result.withoutTrack();
        if (strongestBefore?.averageWatts case final before?) {
          news.add(tr('Meiste Leistung: {0} W im Mittel (+{1} W)', [watts, watts - before]));
        }
      }
    }
    final climbRecords = {...this.climbs};
    for (final climb in climbs) {
      final previous = climbRecords[climb.key];
      if (previous == null || climb.seconds < previous.seconds) {
        climbRecords[climb.key] = climb;
        if (previous != null) {
          news.add(
            tr('Anstieg {0}: {1} ({2} schneller)', [
              climb.label,
              clock(climb.seconds),
              clock(previous.seconds - climb.seconds),
            ]),
          );
        }
      }
    }
    return (records: RideRecords(best: best, strongest: strongest, climbs: climbRecords), news: news);
  }

  /// „1:02:13“ bzw. „4:05“.
  static String clock(int seconds) {
    final value = seconds.abs();
    String two(int part) => part.toString().padLeft(2, '0');
    return value >= 3600
        ? '${value ~/ 3600}:${two(value % 3600 ~/ 60)}:${two(value % 60)}'
        : '${value ~/ 60}:${two(value % 60)}';
  }

  static String _kilometers(double meters) => Units.text('${GermanFormat.decimal((meters / 100).round() / 10)} km');

  /// Abstand zum Ghost: bei Zeitzielen in Metern (positiv = voraus), sonst in Sekunden (positiv = voraus); `null`
  /// ohne Ghost oder hinter seinem Ende.
  static ({double? meters, double? seconds})? ghostGap(
    RideResult? ghost, {
    required int elapsed,
    required double meters,
  }) {
    if (ghost == null) return null;
    if (ghost.byTime) return (meters: meters - ghost.metersAt(elapsed), seconds: null);
    final at = ghost.secondsAt(meters);
    if (at == null) return null;
    return (meters: null, seconds: at - elapsed);
  }

  Map<String, Object?> toJson() => {
    'best': [for (final result in best.values) result.toJson()],
    'strongest': [for (final result in strongest.values) result.toJson()],
    'climbs': [for (final climb in climbs.values) climb.toJson()],
  };

  static RideRecords fromJson(Object? json) {
    if (json is! Map) return const RideRecords();
    Map<String, RideResult> results(Object? list) {
      final found = [
        if (list is List)
          for (final item in list) ?RideResult.fromJson(item),
      ];
      return {for (final result in found) result.key: result};
    }

    final climbs = json['climbs'];
    final found = [
      if (climbs is List)
        for (final item in climbs) ?ClimbRecord.fromJson(item),
    ];
    return RideRecords(
      best: results(json['best']),
      strongest: results(json['strongest']),
      climbs: {for (final climb in found) climb.key: climb},
    );
  }
}
