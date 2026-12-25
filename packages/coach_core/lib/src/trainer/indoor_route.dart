/// Strecke für AIronQuads: Abstände, Steigung, Höhenmeter, Runden und Position auf der Strecke.
///
/// Nach Incyclist (`services/src/routes/base/parsers/gpx.ts`, `utils/route.ts`, MIT, © Incyclist; siehe
/// THIRD_PARTY_NOTICES.md): Punkte unter 1 m Abstand fallen weg, eine Strecke mit höchstens 50 m zwischen Start und
/// Ziel ist eine Runde, deren Höhe so geneigt wird, dass sie sich schließt; die Steigung eines Punkts gilt bis zum
/// nächsten. Abstände nach Haversine mit dem mittleren Erdradius (`Geo.distance`).
library;

import 'dart:convert';
import 'dart:math' as math;

import '../l10n/l10n.dart';
import '../routes/geo.dart';
import '../util/german_format.dart';
import 'gpx_reader.dart';
import 'route_smoothing.dart';

/// Ein Punkt der Strecke.
final class RoutePoint {
  const RoutePoint({
    required this.latitude,
    required this.longitude,
    required this.elevation,
    required this.distance,
    required this.slope,
    required this.gain,
  });

  final double latitude;
  final double longitude;

  /// Höhe in Metern.
  final double elevation;

  /// Meter ab Start.
  final double distance;

  /// Steigung in Prozent bis zum nächsten Punkt.
  final double slope;

  /// Höhenmeter bergauf bis hier.
  final double gain;

  GeoPoint get geo => GeoPoint(latitude, longitude, elevation: elevation);
}

/// Wo man auf der Strecke ist.
final class RoutePosition {
  const RoutePosition({
    required this.lap,
    required this.lapDistance,
    required this.latitude,
    required this.longitude,
    required this.elevation,
    required this.slope,
    required this.gain,
    required this.finished,
    this.heading = 0,
  });

  /// Runde ab 1.
  final int lap;

  /// Meter in der aktuellen Runde.
  final double lapDistance;
  final double latitude;
  final double longitude;
  final double elevation;

  /// Steigung in Prozent an dieser Stelle.
  final double slope;

  /// Höhenmeter bergauf seit dem Start (alle Runden).
  final double gain;

  /// Ziel erreicht (nur bei Strecken, die keine Runde sind).
  final bool finished;

  /// Fahrtrichtung in Grad (0 = Nord, 90 = Ost), für den Gegenwind.
  final double heading;
}

/// Eine Strecke zum Nachfahren in AIronQuads.
final class IndoorRoute {
  IndoorRoute._({
    required this.title,
    required this.description,
    required this.points,
    required this.isLoop,
    required this.hasElevation,
    required this.smoothing,
    required this._raw,
  });

  /// Höchstens so weit dürfen Start und Ziel einer Runde auseinanderliegen (Incyclist: `MAX_LAPMODE_DISTANCE`).
  static const loopDistance = 50.0;

  /// Kürzere Strecken sind nie eine Runde (Abweichung von Incyclist: dort ist jede Strecke unter 50 m eine Runde).
  static const minLoopLength = 500.0;

  /// Näher beieinander liegende Punkte werden übersprungen (Incyclist: `MIN_DISTANCE`).
  static const minDistance = 1.0;

  /// Steigung, mit der AIronQuads den Trainer höchstens ansteuert (Ausreißer in GPS-Höhen).
  static const maxSlope = 25.0;

  /// Baut die Strecke aus Punkten in Fahrtrichtung; fehlende Höhen übernehmen die vorige (sonst 0 m).
  factory IndoorRoute.fromPoints(List<GeoPoint> raw, {required String title, String? description, int smoothing = 0}) {
    final latitudes = <double>[];
    final longitudes = <double>[];
    final elevations = <double>[];
    final distances = <double>[];
    final hasElevation = raw.any((point) => point.elevation != null);
    final firstElevation = raw.map((point) => point.elevation).nonNulls.firstOrNull ?? 0;
    GeoPoint? previous;
    var total = 0.0;
    for (final point in raw) {
      if (!point.isValid) continue;
      if (previous != null) {
        final step = Geo.distance(previous, point);
        if (step < minDistance) continue;
        total += step;
      }
      latitudes.add(point.latitude);
      longitudes.add(point.longitude);
      elevations.add(point.elevation ?? (elevations.isEmpty ? firstElevation : elevations.last));
      distances.add(total);
      previous = point;
    }
    if (distances.length < 2) throw GpxFormatException(tr('Die Strecke ist zu kurz'));
    final isLoop =
        total >= minLoopLength &&
        Geo.distance(GeoPoint(latitudes.first, longitudes.first), GeoPoint(latitudes.last, longitudes.last)) <=
            loopDistance;
    final level = smoothing.clamp(0, RouteSmoothing.maxLevel);
    var heights = _closeLoop(isLoop, latitudes, longitudes, elevations, distances);
    if (hasElevation && level > 0) {
      heights = RouteSmoothing.smooth(distances, heights, RouteSmoothing.profile(level), isLoop: isLoop);
      // Die Glättung kann die geschlossene Runde wieder öffnen; deshalb noch einmal schließen (wie Incyclist).
      heights = _closeLoop(isLoop, latitudes, longitudes, heights, distances);
    }
    final points = _points(isLoop, latitudes, longitudes, heights, distances);
    return IndoorRoute._(
      raw: [
        for (var i = 0; i < distances.length; i++)
          GeoPoint(latitudes[i], longitudes[i], elevation: hasElevation ? elevations[i] : null),
      ],
      title: title,
      description: description,
      points: points,
      isLoop: isLoop,
      hasElevation: hasElevation,
      smoothing: hasElevation ? level : 0,
    );
  }

  /// Liest eine GPX-Datei; ohne Namen in der Datei gilt [fallbackTitle].
  factory IndoorRoute.fromGpx(String text, {required String fallbackTitle, int smoothing = 0}) {
    final track = GpxReader.parse(text);
    return IndoorRoute.fromPoints(
      track.points,
      title: track.name ?? fallbackTitle,
      description: track.description,
      smoothing: smoothing,
    );
  }

  final String title;
  final String? description;
  final List<RoutePoint> points;

  /// Start und Ziel liegen zusammen: nach dem Ziel geht es in die nächste Runde.
  final bool isLoop;

  /// Die Datei hatte Höhen; sonst ist die Strecke flach.
  final bool hasElevation;

  /// Angewandte Glättungsstufe (0 = aus).
  final int smoothing;

  /// Punkte wie gelesen (ohne Glättung), für eine andere Glättungsstufe.
  final List<GeoPoint> _raw;

  /// Länge einer Runde bzw. der Strecke in Metern.
  double get length => points.last.distance;

  /// Höhenmeter bergauf einer Runde bzw. der Strecke.
  double get elevationGain => points.last.gain;

  /// Steilste Stelle in Prozent (Betrag; bergab zählt wie bergauf).
  double get steepest => points.fold(0, (steepest, point) => math.max(steepest, point.slope.abs()));

  /// Gleiche Strecke mit anderer Glättung.
  IndoorRoute withSmoothing(int level) =>
      IndoorRoute.fromPoints(_raw, title: title, description: description, smoothing: level);

  /// Punkte wie gelesen, ohne Glättung (zum Speichern als GPX).
  List<GeoPoint> get rawPoints => List.unmodifiable(_raw);

  /// Teilstück von [from] bis [to] Meter (innerhalb der Strecke, mindestens zwei Punkte), mit gleicher Glättung; der
  /// Titel nennt die Kilometer. `null`, wenn das Stück zu kurz wäre.
  IndoorRoute? part(double from, double to) {
    final start = from.clamp(0.0, length);
    final end = to.clamp(0.0, length);
    if (end - start < minPartLength) return null;
    final first = _segment(start);
    var last = _segment(end) + 1;
    if (end <= points[last - 1].distance) last -= 1;
    if (last - first < 1) return null;
    String km(double meters) => GermanFormat.mark((meters / 1000).toStringAsFixed(1));
    try {
      return IndoorRoute.fromPoints(
        _raw.sublist(first, last + 1),
        title: '$title (km ${km(start)}–${km(end)})',
        description: description,
        smoothing: smoothing,
      );
    } on GpxFormatException {
      return null;
    }
  }

  /// Kürzestes Teilstück in Metern.
  static const minPartLength = 500.0;

  /// Rundkurs, der bei [from] Metern beginnt (danach weiter über das Ziel bis wieder zu [from]); bei einer Strecke
  /// ohne Runde das Stück ab [from] bis zum Ziel. Ohne Versatz die Strecke selbst.
  IndoorRoute startingAt(double from) {
    final start = from.clamp(0.0, length);
    if (start <= 0) return this;
    if (!isLoop) return part(start, length) ?? this;
    final index = _segment(start);
    try {
      return IndoorRoute.fromPoints(
        [..._raw.sublist(index), ..._raw.sublist(0, index + 1)],
        title: title,
        description: description,
        smoothing: smoothing,
      );
    } on GpxFormatException {
      return this;
    }
  }

  /// Punkt der Strecke, an dem ein Stück ab [from] Metern tatsächlich beginnt ([part], [startingAt]).
  double snapped(double from) => from <= 0 ? 0 : points[_segment(from.clamp(0.0, length))].distance;

  /// Gleiche Strecke mit anderem Titel.
  IndoorRoute withTitle(String title) => IndoorRoute._(
    title: title,
    description: description,
    points: points,
    isLoop: isLoop,
    hasElevation: hasElevation,
    smoothing: smoothing,
    raw: _raw,
  );

  /// Kennung aus den Koordinaten (FNV-1a, 64 Bit, hex): gleiche Strecke, gleiche Kennung.
  String get hash {
    final text = jsonEncode([
      for (final point in points) [point.latitude.toStringAsFixed(6), point.longitude.toStringAsFixed(6)],
    ]);
    var hash = BigInt.parse('cbf29ce484222325', radix: 16);
    final prime = BigInt.parse('100000001b3', radix: 16);
    final mask = (BigInt.one << 64) - BigInt.one;
    for (final unit in utf8.encode(text)) {
      hash = ((hash ^ BigInt.from(unit)) * prime) & mask;
    }
    return hash.toRadixString(16).padLeft(16, '0');
  }

  /// Position nach [meters] Metern ab Start (bei Runden über mehrere Runden).
  RoutePosition at(double meters) {
    final distance = meters.isFinite && meters > 0 ? meters : 0.0;
    final lapLength = length;
    var lap = 1;
    var inLap = distance;
    var finished = false;
    if (isLoop && lapLength > 0) {
      lap = (distance ~/ lapLength) + 1;
      inLap = distance - (lap - 1) * lapLength;
    } else if (distance >= lapLength) {
      inLap = lapLength;
      finished = true;
    }
    final index = _segment(inLap);
    final from = points[index];
    final to = points[math.min(index + 1, points.length - 1)];
    final span = to.distance - from.distance;
    final t = span > 0 ? ((inLap - from.distance) / span).clamp(0.0, 1.0) : 0.0;
    final elevation = from.elevation + (to.elevation - from.elevation) * t;
    final gainInLap = from.gain + math.max(0, to.elevation - from.elevation) * t;
    return RoutePosition(
      lap: lap,
      lapDistance: inLap,
      latitude: from.latitude + (to.latitude - from.latitude) * t,
      longitude: from.longitude + (to.longitude - from.longitude) * t,
      elevation: elevation,
      slope: from.slope.clamp(-maxSlope, maxSlope),
      gain: (lap - 1) * elevationGain + gainInLap,
      finished: finished,
      heading: Geo.bearing(GeoPoint(from.latitude, from.longitude), GeoPoint(to.latitude, to.longitude)),
    );
  }

  /// Index des Punkts, ab dem der Abschnitt mit [distance] beginnt (binäre Suche).
  int _segment(double distance) {
    var low = 0;
    var high = points.length - 1;
    while (low < high) {
      final middle = (low + high + 1) ~/ 2;
      if (points[middle].distance <= distance) {
        low = middle;
      } else {
        high = middle - 1;
      }
    }
    return math.min(low, points.length - 2);
  }

  /// Höhenprofil mit höchstens [maxPoints] Punkten (jeder n-te, letzter immer dabei).
  List<({double distance, double elevation})> profile({int maxPoints = 300}) {
    final step = math.max(1, (points.length / maxPoints).ceil());
    return [
      for (var i = 0; i < points.length; i += step) (distance: points[i].distance, elevation: points[i].elevation),
      if ((points.length - 1) % step != 0) (distance: points.last.distance, elevation: points.last.elevation),
    ];
  }

  /// Bei einer Runde die Höhen so neigen, dass das Ende mit der Steigung des letzten Abschnitts auf den Start trifft
  /// (Incyclist `updateSlopes`): der Versatz wächst linear mit dem Weg.
  static List<double> _closeLoop(
    bool isLoop,
    List<double> latitudes,
    List<double> longitudes,
    List<double> elevations,
    List<double> distances,
  ) {
    final heights = [...elevations];
    if (!isLoop) return heights;
    final n = heights.length;
    final gap = Geo.distance(GeoPoint(latitudes.last, longitudes.last), GeoPoint(latitudes.first, longitudes.first));
    final double shift;
    if (gap == 0) {
      shift = heights.first - heights.last;
    } else {
      final last = distances[n - 1] - distances[n - 2];
      final slopeLast = last > 0 ? (heights[n - 1] - heights[n - 2]) / last * 100 : 0.0;
      final target = heights.first - slopeLast * gap / 100;
      shift = target - heights.last;
    }
    final total = distances.last;
    if (total <= 0) return heights;
    for (var i = 0; i < n; i++) {
      heights[i] += shift * distances[i] / total;
    }
    return heights;
  }

  static List<RoutePoint> _points(
    bool isLoop,
    List<double> latitudes,
    List<double> longitudes,
    List<double> heights,
    List<double> distances,
  ) {
    final n = heights.length;
    final slopes = List<double>.filled(n, 0);
    for (var i = 0; i < n - 1; i++) {
      final span = distances[i + 1] - distances[i];
      slopes[i] = span > 0 ? (heights[i + 1] - heights[i]) / span * 100 : (i > 0 ? slopes[i - 1] : 0);
    }
    // Letzter Punkt: wie der Abschnitt davor; bei einer Runde die Steigung zurück zum Start.
    slopes[n - 1] = slopes[n - 2];
    if (isLoop) {
      final gap = Geo.distance(GeoPoint(latitudes.last, longitudes.last), GeoPoint(latitudes.first, longitudes.first));
      slopes[n - 1] = gap == 0 ? slopes.first : (heights.first - heights.last) / gap * 100;
    }
    final gains = List<double>.filled(n, 0);
    for (var i = 1; i < n; i++) {
      gains[i] = gains[i - 1] + math.max(0, heights[i] - heights[i - 1]);
    }
    return [
      for (var i = 0; i < n; i++)
        RoutePoint(
          latitude: latitudes[i],
          longitude: longitudes[i],
          elevation: heights[i],
          distance: distances[i],
          slope: slopes[i],
          gain: gains[i],
        ),
    ];
  }
}
