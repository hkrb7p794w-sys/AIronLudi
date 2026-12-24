// „Runden“ und „Hin & zurück“ (neu in AIronLudi): dieselbe Schleife mehrfach laufen bzw. auf demselben Weg zurück.
import 'dart:math' as math;

import 'geo.dart';
import 'route_planner.dart' show RoutingBackend;
import 'route_planning.dart';
import 'route_spurs.dart';
import 'route_tools.dart';
import 'routing_formats.dart';

/// Schleife zum mehrfachen Laufen in mehreren Größen.
final class LapRing {
  const LapRing({required this.options, required this.expectedShare, required this.roadFactor});

  /// Wegpunkte der geschlossenen Schleife (erster = letzter), je Größe eine Liste.
  final List<List<GeoPoint>> options;

  /// Geschätzter Anteil der ganzen Strecke im Wald bzw. am Wasser.
  final double expectedShare;

  /// Geschätzter Umweg der Wege gegenüber der Luftlinie.
  final double roadFactor;

  /// Kürzeste sinnvolle Runde (m).
  static const minLap = 1200.0;

  /// Mehr Runden hintereinander plant der Planer nur, wenn es nicht anders geht.
  static const maxLaps = 7;

  /// Unter diesem Anteil lohnen die Runden dort nicht.
  static const minShare = 0.3;

  /// Runden ab dem Start, wenn weder Wald noch See passen: [lapMeters] lang in Richtung [bearingDegrees].
  static LapRing around(GeoPoint start, {required double lapMeters, required double bearingDegrees, int seed = 0}) =>
      LapRing(
        expectedShare: 0,
        roadFactor: RouteWaypointPlanner.roadFactor,
        options: [
          for (var scale = 0.5; scale <= 1.5; scale += 0.05)
            RouteWaypointPlanner.loop(
              start: start,
              geometricLength: lapMeters / RouteWaypointPlanner.roadFactor * scale,
              bearingDegrees: bearingDegrees,
              seed: seed,
            ),
        ],
      );
}

/// Hinweg für „Hin & zurück“ als Wegpunkte ab dem Start.
final class OutwardLine {
  const OutwardLine(this.points, {required this.expectedShare});

  final List<GeoPoint> points;
  final double expectedShare;

  /// Unter diesem Anteil am Wasser bzw. im Wald ist es keine Strecke dort.
  static const minShare = 0.25;

  /// Beste zuerst; die Wendepunkte liegen mindestens [spacing] Meter auseinander.
  static List<OutwardLine> distinct(List<OutwardLine> found, {required double spacing, required int max}) {
    final sorted = [...found]..sort((a, b) => b.expectedShare.compareTo(a.expectedShare));
    final result = <OutwardLine>[];
    for (final line in sorted) {
      if (result.length >= max || line.expectedShare < sorted.first.expectedShare * 0.5) break;
      if (result.every((other) => Geo.distance(other.points.last, line.points.last) >= spacing)) result.add(line);
    }
    return result;
  }
}

/// Fertige Strecke; bei Runden mit Anzahl und Länge einer Runde.
typedef RepeatedPath = ({RoutedPath path, RouteLaps? laps});

/// Baut „Runden“ und „Hin & zurück“ aus einzelnen Router-Antworten zusammen. Der Router plant nur die Schleife, den Weg
/// dorthin bzw. den Hinweg; Wiederholungen und Rückweg entstehen durch Aneinanderhängen und sind deshalb exakt gleich.
final class RouteRepeater {
  RouteRepeater(this.backend);

  final RoutingBackend backend;

  /// Antworten dieser Planung: Weicht ein Vorschlag auf die Schleife eines anderen aus, fragt er nicht noch einmal.
  final Map<String, RoutedPath> _answers = {};

  static const maxAttempts = 5;

  /// So nah (m) am Start gilt die Schleife als dort beginnend.
  static const _atStart = 40.0;

  Future<RoutedPath> _route(RouteRequest request, RouteVariant variant, List<GeoPoint> waypoints) async {
    final key = '${variant.rawValue} ${Geo.encodePolyline(waypoints)}';
    return _answers[key] ??= await backend.route(
      waypoints,
      discipline: request.discipline,
      variant: variant,
      preferences: request.preferences,
    );
  }

  /// Hinweg bis zur halben Wunschdistanz, dort wenden und denselben Weg zurück. [lines]: Hinwege, der erste zuerst; der
  /// nächste kommt an die Reihe, wenn der vorige zu kurz bleibt oder kaum im Wald bzw. am Wasser verläuft.
  Future<RepeatedPath?> outAndBack(
    RouteRequest request,
    RouteVariant variant,
    List<OutwardLine> lines, {
    double? Function(List<GeoPoint> points)? wishShare,
  }) async {
    final half = request.distanceMeters / 2;
    RoutedPath? best;
    var bestScore = double.infinity;
    for (final line in lines) {
      var waypoints = line.points;
      for (var attempt = 0; attempt < 3; attempt++) {
        final RoutedPath path;
        try {
          path = await _route(request, variant, waypoints);
        } on NoRouteFound {
          break;
        }
        final there = RouteSpurs.remove(path.points);
        final length = Geo.length(there);
        final cut = length > half ? RouteTrim.truncate(there, half) : there;
        final share = wishShare?.call(cut);
        final missing = math.max(0.0, half - length);
        final score = missing / half * 4 - (share ?? 0);
        if (score < bestScore) {
          bestScore = score;
          final points = [...cut, ...cut.reversed.skip(1)];
          best = RoutedPath(points: points, distanceMeters: Geo.length(points), engine: path.engine);
        }
        final wishMissed = share != null && share < line.expectedShare * 0.6;
        if (missing <= half * RouteRequest.tolerance) {
          if (!wishMissed) return (path: best!, laps: null);
          break;
        }
        // Zu kurz: in derselben Richtung weiter.
        final heading = Geo.bearing(waypoints[waypoints.length - 2], waypoints.last);
        final further = Geo.destination(waypoints.last, heading, math.max(300, missing));
        waypoints = [...Geo.thin(waypoints, ValhallaFormat.maxLocations - 1), further];
      }
    }
    return best == null ? null : (path: best, laps: null);
  }

  /// Weg zur Schleife, sie so oft wie nötig und denselben Weg zurück. Größe der Schleife und Anzahl der Runden werden
  /// zusammen gewählt, bis die Distanz stimmt.
  Future<RepeatedPath?> laps(
    RouteRequest request,
    RouteVariant variant,
    List<LapRing> rings, {
    double? Function(List<GeoPoint> points)? wishShare,
    void Function(int attempt)? onAttempt,
  }) async {
    final target = request.distanceMeters;
    RepeatedPath? best;
    var bestScore = double.infinity;
    var bestError = double.infinity;
    var attempts = 0;
    final perRing = rings.length == 1 ? maxAttempts : 3;
    for (final ring in rings) {
      final open = [...ring.options];
      var factor = ring.roadFactor;
      var approach = 2 * Geo.distance(request.start, ring.options.first.first) * ring.roadFactor;
      for (var attempt = 0; attempt < perRing && attempts < maxAttempts && open.isNotEmpty; attempt++) {
        if (attempts++ > 0) onAttempt?.call(attempts - 1);
        double error(List<GeoPoint> waypoints) {
          final lap = Geo.length(waypoints) * factor;
          final count = _count(target - approach, lap);
          return (approach + count * lap - target).abs() + math.max(0, count - LapRing.maxLaps) * target * 0.05;
        }

        final waypoints = open.reduce((a, b) => error(a) <= error(b) ? a : b);
        open.remove(waypoints);
        final ({List<GeoPoint> points, double lap, double approach, double overlap, int count, String engine})? built;
        try {
          built = await _build(request, variant, waypoints);
        } on NoRouteFound {
          continue;
        }
        // Kein geschlossener Rundweg an dieser Stelle: die nächste Schleife versuchen.
        if (built == null) {
          if (rings.length > 1) break;
          continue;
        }
        final straight = Geo.length(waypoints);
        if (straight > 0) factor = (built.lap / straight).clamp(0.6, 2.5);
        approach = built.approach;
        final length = Geo.length(built.points);
        final off = (length - target).abs() / target;
        // Doppelte Abschnitte innerhalb einer Runde sind ungewollt, viele kurze Runden eintönig.
        final score =
            off * 4 -
            (wishShare?.call(built.points) ?? 0) * 0.35 +
            built.overlap * 0.6 +
            math.max(0, built.count - LapRing.maxLaps) * 0.05;
        if (score < bestScore) {
          bestScore = score;
          bestError = off;
          best = (
            path: RoutedPath(points: built.points, distanceMeters: length, engine: built.engine),
            laps: RouteLaps(count: built.count, meters: built.lap),
          );
        }
        // Ab dem zweiten Versuch genügen 4 %: Jede weitere Anfrage dauert bei ausgelastetem Router mehrere Sekunden.
        if (off <= (attempt == 0 ? RouteRequest.tolerance : 0.04)) break;
      }
      if (bestError <= 0.04 || attempts >= maxAttempts) break;
    }
    return best;
  }

  /// Anzahl der Runden für [meters], mindestens zwei.
  static int _count(double meters, double lap) => lap <= 0 ? 2 : math.max(2, (meters / lap).round());

  Future<({List<GeoPoint> points, double lap, double approach, double overlap, int count, String engine})?> _build(
    RouteRequest request,
    RouteVariant variant,
    List<GeoPoint> waypoints,
  ) async {
    final path = await _route(request, variant, waypoints);
    var ring = RouteSpurs.remove(path.points);
    if (ring.length < 4) return null;
    // Auch einen Stich an der Nahtstelle entfernen: von der Mitte aus gesehen liegt sie innen.
    ring = RouteSpurs.remove(_rotated(ring, ring.length ~/ 2));
    if (ring.length < 4) return null;
    var entry = _nearest(ring, request.start);
    final there = <GeoPoint>[];
    if (Geo.distance(request.start, ring[entry]) > _atStart) {
      final way = RouteSpurs.remove((await _route(request, variant, [request.start, ring[entry]])).points);
      // Trifft der Weg die Schleife schon vorher, beginnt sie dort.
      for (final point in way) {
        final near = _nearest(ring, point);
        if (Geo.distance(point, ring[near]) <= 12) {
          entry = near;
          break;
        }
        there.add(point);
      }
    }
    ring = _rotated(ring, entry);
    final lap = Geo.length(ring);
    if (lap < math.min(LapRing.minLap, request.distanceMeters * 0.3)) return null;
    final approach = there.isEmpty ? 0.0 : 2 * Geo.length([...there, ring.first]);
    final count = _count(request.distanceMeters - approach, lap);
    return (
      points: [...there, ring.first, for (var index = 0; index < count; index++) ...ring.skip(1), ...there.reversed],
      lap: lap,
      approach: approach,
      overlap: RouteScore.overlap(ring),
      count: count,
      engine: path.engine,
    );
  }

  /// Geschlossene Schleife, die bei [index] beginnt und endet.
  static List<GeoPoint> _rotated(List<GeoPoint> ring, int index) {
    final open = Geo.distance(ring.first, ring.last) < 1 ? ring.sublist(0, ring.length - 1) : ring;
    final at = index % open.length;
    return [...open.skip(at), ...open.take(at), open[at]];
  }

  static int _nearest(List<GeoPoint> points, GeoPoint to) {
    var best = 0;
    var bestDistance = double.infinity;
    for (final (index, point) in points.indexed) {
      final distance = Geo.distance(point, to);
      if (distance < bestDistance) {
        best = index;
        bestDistance = distance;
      }
    }
    return best;
  }
}
