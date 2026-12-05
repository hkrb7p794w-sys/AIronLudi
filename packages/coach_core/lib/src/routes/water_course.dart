// „Am Wasser“ (neu in AIronLudi): Wegpunkte, die einem Ufer folgen, statt einzelner Punkte einer Runde, die zufällig
// am Wasser liegen.
import 'dart:math' as math;

import 'geo.dart';
import 'route_tools.dart';
import 'routing_formats.dart';
import 'watch_package.dart' show LocalProjection;

/// Uferpunkte (Knoten von Wegen bis 70 m neben dem Wasser) mit den Gewässerlinien. Von einem Uferpunkt aus geht es
/// Schritt für Schritt (150–450 m) zum nächsten Uferpunkt in Laufrichtung – nie quer übers Wasser: Die Verbindung
/// darf keine Gewässerlinie schneiden, so bleibt die Route am selben Ufer.
final class WaterCourse {
  WaterCourse._(this.points, this._xs, this._ys, this._segments, this._grid);

  /// Uferpunkte; Indizes in [anchors], [walk] und [axis] beziehen sich auf diese Liste.
  final List<GeoPoint> points;
  final List<double> _xs;
  final List<double> _ys;

  /// Gewässerabschnitte, je vier Werte (ax, ay, bx, by) in Metern.
  final List<double> _segments;

  /// Raster der Gewässerabschnitte (Zellen von [cell] m) für schnelle Schnitt- und Abstandstests.
  final Map<(int, int), List<int>> _grid;

  static const cell = 250.0;

  /// Höchstens so weit (m) neben einer Gewässerlinie zählt ein Punkt als Uferpunkt.
  static const shoreDistance = 70.0;
  static const minStep = 150.0;
  static const maxStep = 450.0;

  /// Größte Richtungsänderung je Schritt (Grad).
  static const maxTurn = 70.0;

  /// Höchstzahl der Schritte je Richtung.
  static const maxSteps = 40;

  /// Uferpunkte aus [features]; ohne Gewässerlinien gelten alle Punkte als Ufer (dann ohne Ufer-Prüfung).
  /// `null`, wenn kein Punkt am Wasser liegt.
  static WaterCourse? of(RouteFeatures features, GeoPoint origin) {
    final projection = LocalProjection(origin);
    final segments = <double>[];
    final grid = <(int, int), List<int>>{};
    for (final line in features.water) {
      final projected = [for (final point in line) projection.project(point)];
      for (var index = 1; index < projected.length; index++) {
        final (ax, ay) = projected[index - 1];
        final (bx, by) = projected[index];
        final segment = segments.length ~/ 4;
        segments.addAll([ax, ay, bx, by]);
        for (var cx = _cell(math.min(ax, bx)); cx <= _cell(math.max(ax, bx)); cx++) {
          for (var cy = _cell(math.min(ay, by)); cy <= _cell(math.max(ay, by)); cy++) {
            (grid[(cx, cy)] ??= []).add(segment);
          }
        }
      }
    }
    final points = <GeoPoint>[];
    final xs = <double>[];
    final ys = <double>[];
    final course = WaterCourse._(points, xs, ys, segments, grid);
    for (final attractor in features.attractors) {
      final (x, y) = projection.project(attractor);
      if (segments.isNotEmpty && course._distanceToWater(x, y) > shoreDistance) continue;
      points.add(attractor);
      xs.add(x);
      ys.add(y);
    }
    return points.isEmpty ? null : course;
  }

  static int _cell(double meters) => (meters / cell).floor();

  /// Uferpunkte bis [within] Meter von [start], der nächste zuerst; untereinander mindestens [spacing] Meter
  /// auseinander (verschiedene Einstiege ans Wasser), höchstens [max].
  List<int> anchors(GeoPoint start, {required double within, double spacing = 500, int max = 4}) {
    final order = [
      for (var index = 0; index < points.length; index++)
        if (Geo.distance(start, points[index]) <= within) index,
    ]..sort((a, b) => Geo.distance(start, points[a]).compareTo(Geo.distance(start, points[b])));
    final result = <int>[];
    for (final index in order) {
      if (result.any((other) => _distance(index, other) < spacing)) continue;
      result.add(index);
      if (result.length >= max) break;
    }
    return result;
  }

  /// Richtung des Ufers (Grad, 0 = Nord) um den Punkt [index] aus den Uferpunkten bis 300 m (Hauptachse);
  /// `null`, wenn dort zu wenige liegen.
  double? axis(int index) {
    var count = 0;
    var mx = 0.0, my = 0.0;
    final near = <int>[];
    for (var other = 0; other < points.length; other++) {
      if (_distance(index, other) > 300) continue;
      near.add(other);
      mx += _xs[other];
      my += _ys[other];
      count++;
    }
    if (count < 3) return null;
    mx /= count;
    my /= count;
    var sxx = 0.0, syy = 0.0, sxy = 0.0;
    for (final other in near) {
      final dx = _xs[other] - mx;
      final dy = _ys[other] - my;
      sxx += dx * dx;
      syy += dy * dy;
      sxy += dx * dy;
    }
    // Winkel der Hauptachse gegen Osten (gegen den Uhrzeigersinn) → Kompassrichtung.
    final theta = 0.5 * math.atan2(2 * sxy, sxx - syy);
    return (90 - theta * 180 / math.pi + 360) % 360;
  }

  /// Uferpunkte ab [from] in Richtung [bearing] über etwa [length] Meter (ohne [from]). Bereits verwendete Punkte
  /// ([used]) werden übersprungen und die neuen dort eingetragen – so überschneiden sich zwei Richtungen nicht.
  List<int> walk(int from, double bearing, double length, Set<int> used) {
    used.add(from);
    final result = <int>[];
    var current = from;
    var heading = bearing;
    var walked = 0.0;
    while (walked < length - 40 && result.length < maxSteps) {
      // Der letzte Schritt nur so weit wie nötig, damit die Uferstrecke die Wunschlänge trifft.
      final remaining = length - walked;
      final longest = math.min(maxStep, remaining + 40);
      final shortest = math.min(minStep, longest / 2);
      var best = -1;
      var bestScore = double.negativeInfinity;
      var bestDistance = 0.0;
      var bestBearing = heading;
      for (var index = 0; index < points.length; index++) {
        if (used.contains(index)) continue;
        final dx = _xs[index] - _xs[current];
        final dy = _ys[index] - _ys[current];
        final distance = math.sqrt(dx * dx + dy * dy);
        if (distance < shortest || distance > longest) continue;
        final direction = (math.atan2(dx, dy) * 180 / math.pi + 360) % 360;
        final turn = _turn(direction, heading);
        if (turn > maxTurn) continue;
        // Möglichst weit in Laufrichtung.
        final score = distance * math.cos(turn * math.pi / 180);
        if (score <= bestScore || crosses(current, index)) continue;
        best = index;
        bestScore = score;
        bestDistance = distance;
        bestBearing = direction;
      }
      if (best < 0) break;
      // Punkte rund um den bisherigen gelten als erledigt (nicht zurück).
      for (var index = 0; index < points.length; index++) {
        if (_distance(current, index) < minStep) used.add(index);
      }
      used.add(best);
      walked += bestDistance;
      heading = bestBearing;
      current = best;
      result.add(best);
    }
    return result;
  }

  /// Schneidet die Verbindung der Uferpunkte [a] und [b] eine Gewässerlinie (also übers Wasser)?
  bool crosses(int a, int b) {
    if (_segments.isEmpty) return false;
    final ax = _xs[a], ay = _ys[a], bx = _xs[b], by = _ys[b];
    final checked = <int>{};
    for (var cx = _cell(math.min(ax, bx)); cx <= _cell(math.max(ax, bx)); cx++) {
      for (var cy = _cell(math.min(ay, by)); cy <= _cell(math.max(ay, by)); cy++) {
        for (final segment in _grid[(cx, cy)] ?? const <int>[]) {
          if (!checked.add(segment)) continue;
          final offset = segment * 4;
          if (_intersects(
            ax,
            ay,
            bx,
            by,
            _segments[offset],
            _segments[offset + 1],
            _segments[offset + 2],
            _segments[offset + 3],
          )) {
            return true;
          }
        }
      }
    }
    return false;
  }

  /// Länge (m) der Uferstrecke über die Punkte [indices].
  double stretch(List<int> indices) {
    var total = 0.0;
    for (var index = 1; index < indices.length; index++) {
      total += _distance(indices[index - 1], indices[index]);
    }
    return total;
  }

  double _distance(int a, int b) {
    final dx = _xs[a] - _xs[b];
    final dy = _ys[a] - _ys[b];
    return math.sqrt(dx * dx + dy * dy);
  }

  double _distanceToWater(double x, double y) {
    var best = double.infinity;
    final cx = _cell(x), cy = _cell(y);
    for (var dx = -1; dx <= 1; dx++) {
      for (var dy = -1; dy <= 1; dy++) {
        for (final segment in _grid[(cx + dx, cy + dy)] ?? const <int>[]) {
          final offset = segment * 4;
          best = math.min(
            best,
            _segmentDistance(
              x,
              y,
              _segments[offset],
              _segments[offset + 1],
              _segments[offset + 2],
              _segments[offset + 3],
            ),
          );
        }
      }
    }
    return best;
  }

  static double _turn(double a, double b) => ((a - b + 540) % 360 - 180).abs();

  static double _segmentDistance(double px, double py, double ax, double ay, double bx, double by) {
    final dx = bx - ax, dy = by - ay;
    final length = dx * dx + dy * dy;
    final t = length == 0 ? 0.0 : (((px - ax) * dx + (py - ay) * dy) / length).clamp(0.0, 1.0);
    final x = ax + t * dx - px, y = ay + t * dy - py;
    return math.sqrt(x * x + y * y);
  }

  static bool _intersects(double ax, double ay, double bx, double by, double cx, double cy, double dx, double dy) {
    double orient(double px, double py, double qx, double qy, double rx, double ry) =>
        (qx - px) * (ry - py) - (qy - py) * (rx - px);
    final d1 = orient(cx, cy, dx, dy, ax, ay);
    final d2 = orient(cx, cy, dx, dy, bx, by);
    final d3 = orient(ax, ay, bx, by, cx, cy);
    final d4 = orient(ax, ay, bx, by, dx, dy);
    return ((d1 > 0) != (d2 > 0)) && ((d3 > 0) != (d4 > 0)) && d1 != 0 && d2 != 0 && d3 != 0 && d4 != 0;
  }
}

/// Runde am Wasser: vom Start zum Ufer, [length] Meter am Ufer entlang (in [bearing], bei [split] je zur Hälfte in
/// beide Richtungen), zurück zum Start. Reicht das Ufer nicht, führt der Rückweg über einen Bogen landeinwärts.
final class WaterLoop {
  WaterLoop._(this.course, this.start, this.anchor, this.bearing, {required this.split});

  final WaterCourse course;
  final GeoPoint start;
  final int anchor;
  final double bearing;
  final bool split;

  /// Höchstens so weit (Anteil der Wunschdistanz) darf das Ufer vom Start entfernt sein.
  static const reachShare = 0.35;

  /// Höchstzahl der Wegpunkte mit Start und Ende: Grenze des Routers (mehr lehnt Valhalla ab, und jede Ablehnung
  /// kürzte die Runde – 6 statt 10 km).
  static const maxWaypoints = ValhallaFormat.maxLocations;

  /// Einstieg ans Wasser je Variante und Würfel: [seed] wählt unter den nächsten Einstiegen, die Variante die
  /// Richtung (die dritte geht in beide). `null`, wenn kein Ufer mit genug Länge erreichbar ist.
  static WaterLoop? plan(
    WaterCourse course, {
    required GeoPoint start,
    required double distanceMeters,
    required int variant,
    int seed = 0,
  }) {
    final anchors = course.anchors(start, within: distanceMeters * reachShare);
    final flip = (variant + seed) % 2 == 1;
    for (var offset = 0; offset < anchors.length; offset++) {
      final anchor = anchors[(seed + offset) % anchors.length];
      final axis = course.axis(anchor) ?? (Geo.bearing(start, course.points[anchor]) + 90) % 360;
      final loop = WaterLoop._(course, start, anchor, flip ? (axis + 180) % 360 : axis, split: variant == 2);
      // Nur ein Stückchen Ufer (kleiner Teich, einzelner Punkt): nächster Einstieg, sonst die gewohnte Runde.
      final wanted = loop.initialLength(distanceMeters);
      if (course.stretch(loop._shore(wanted)) >= math.min(1000, wanted * 0.3)) return loop;
    }
    return null;
  }

  /// Erste Schätzung der Uferstrecke: Hin- und Rückweg zählen mit Umwegfaktor 1,3.
  double initialLength(double distanceMeters) =>
      math.max(400, (distanceMeters / 1.3 - Geo.distance(start, course.points[anchor])) / 2);

  /// Wegpunkte für [length] Meter Uferstrecke (Start und Ende sind der Start).
  List<GeoPoint> waypoints(double length) {
    final shore = _shore(length);
    var inner = [for (final index in shore) course.points[index]];
    final missing = length - course.stretch(shore);
    final detour = missing > 300 ? _detour(inner.last, missing) : null;
    // Ausdünnen behält Anfang und Ende der Uferstrecke.
    final room = maxWaypoints - 2 - (detour == null ? 0 : 1);
    if (inner.length > room) inner = Geo.thin(inner, room);
    return [start, ...inner, ?detour, start];
  }

  /// Uferpunkte in Laufrichtung für [length] Meter; endet das Ufer, geht es vom Einstieg aus in die andere Richtung.
  List<int> _shore(double length) {
    final used = <int>{};
    List<int> ahead;
    List<int> behind;
    if (split) {
      ahead = course.walk(anchor, bearing, length / 2, used);
      behind = course.walk(anchor, (bearing + 180) % 360, length / 2, used);
    } else {
      ahead = course.walk(anchor, bearing, length, used);
      final rest = length - course.stretch([anchor, ...ahead]);
      behind = rest > 200 ? course.walk(anchor, (bearing + 180) % 360, rest, used) : const [];
    }
    return [...behind.reversed, anchor, ...ahead];
  }

  /// Bogen landeinwärts auf dem Rückweg vom Ende der Uferstrecke, um [missing] Meter auszugleichen.
  GeoPoint _detour(GeoPoint end, double missing) {
    final middle = Geo.midpoint(end, start);
    final back = Geo.bearing(end, start);
    final water = course.points[anchor];
    // Seite vom Wasser weg: die, die weiter vom Einstieg ans Wasser entfernt ist.
    final left = Geo.destination(middle, (back + 270) % 360, missing / 2);
    final right = Geo.destination(middle, (back + 90) % 360, missing / 2);
    return Geo.distance(left, water) >= Geo.distance(right, water) ? left : right;
  }
}
