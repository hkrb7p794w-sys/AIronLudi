// „Am Wasser“ (neu in AIronLudi): Wegpunkte, die einem Ufer folgen, statt einzelner Punkte einer Runde, die zufällig
// am Wasser liegen.
import 'dart:math' as math;

import 'geo.dart';
import 'route_repeats.dart';
import 'route_tools.dart';
import 'routing_formats.dart';
import 'watch_package.dart' show LocalProjection;

/// Uferpunkte (Knoten von Wegen bis 70 m neben dem Wasser) mit den Gewässerlinien. Von einem Uferpunkt aus geht es
/// Schritt für Schritt (150–450 m) zum nächsten Uferpunkt in Laufrichtung – nie quer übers Wasser: Die Verbindung
/// darf keine Gewässerlinie schneiden, so bleibt die Route am selben Ufer.
final class WaterCourse {
  WaterCourse._(this._projection, this.points, this._xs, this._ys, this._segments, this._grid);

  final LocalProjection _projection;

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
    final course = WaterCourse._(projection, points, xs, ys, segments, grid);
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

  /// Gewässerlinien bekannt (sonst gelten alle Punkte als Ufer).
  bool get hasWater => _segments.isNotEmpty;

  /// Liegt [point] höchstens [within] Meter neben einem Gewässer? Ohne Gewässerlinien: neben einem Uferpunkt.
  bool isNear(GeoPoint point, {double within = 100}) {
    final (x, y) = _projection.project(point);
    if (_segments.isNotEmpty) return _distanceToWater(x, y) <= within;
    for (var index = 0; index < points.length; index++) {
      if (math.pow(_xs[index] - x, 2) + math.pow(_ys[index] - y, 2) <= within * within) return true;
    }
    return false;
  }

  /// Uferpunkt gegenüber von [index]: der nächste auf der anderen Seite des Wassers, höchstens [within] Meter weg.
  int? opposite(int index, {double within = 220}) {
    int? best;
    var bestDistance = within;
    for (var other = 0; other < points.length; other++) {
      final distance = _distance(index, other);
      if (distance >= bestDistance || !crosses(index, other)) continue;
      best = other;
      bestDistance = distance;
    }
    return best;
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

/// Runde am Wasser: vom Start ans Ufer, daran entlang und am anderen Ufer (oder, wenn es dort keinen Weg gibt, am
/// selben) zurück – „den Kanal hoch und runter“. So liegt fast die ganze Strecke am Wasser; ein Rückweg quer durch die
/// Stadt kostete mehr als ein Drittel davon. Einen See, dessen Runde passt, umrundet die Strecke einmal.
final class WaterLoop {
  WaterLoop._(this.course, this.start, this.anchor, this.bearing, {required this.lap, required this.expectedShare});

  final WaterCourse course;
  final GeoPoint start;

  /// Einstieg ans Ufer und Richtung von dort.
  final int anchor;
  final double bearing;

  /// Einmal um den See statt hin und zurück.
  final bool lap;

  /// Geschätzter Anteil der ganzen Runde am Wasser.
  final double expectedShare;

  /// Auf dem anderen Ufer zurück; [stayOnBank] schaltet um, wenn es dort nicht weitergeht (keine Brücke, kein Weg).
  bool get returnsOnOtherBank => !lap && !_sameBank;
  bool _sameBank = false;

  void stayOnBank() => _sameBank = true;

  /// Höchstens so weit (Anteil der Wunschdistanz) darf das Ufer vom Start entfernt sein.
  static const reachShare = 0.3;

  /// Unter diesem geschätzten Anteil am Wasser lohnt die Uferrunde nicht.
  static const minShare = 0.25;

  /// Umweg der Uferwege gegenüber der Luftlinie zwischen den Wegpunkten (klein: Ufer sind gestreckt).
  static const roadFactor = 1.15;

  /// Höchstzahl der Wegpunkte mit Start und Ende: Grenze des Routers (mehr lehnt Valhalla ab, und jede Ablehnung
  /// kürzte die Runde – 6 statt 10 km).
  static const maxWaypoints = ValhallaFormat.maxLocations;

  /// Die besten Uferrunden für [distanceMeters], beste zuerst: verschiedene Einstiege, Richtungen und Gewässer. Leer,
  /// wenn kein Ufer mit genug Länge erreichbar ist.
  static List<WaterLoop> candidates(
    WaterCourse course, {
    required GeoPoint start,
    required double distanceMeters,
    double? bearingDegrees,
    int max = 6,
  }) {
    final length = distanceMeters / roadFactor;
    final found = <(WaterLoop, GeoPoint)>[];
    for (final anchor in course.anchors(start, within: distanceMeters * reachShare, spacing: 350, max: 24)) {
      final axis = course.axis(anchor) ?? (Geo.bearing(start, course.points[anchor]) + 90) % 360;
      final approach = Geo.distance(start, course.points[anchor]);
      for (final bearing in [axis, (axis + 180) % 360]) {
        // Führt der ganze Weg um einen See herum, genügt eine Umrundung.
        final around = [anchor, ...course.walk(anchor, bearing, length - 2 * approach, {})];
        final shore = course.stretch(around);
        final closed = around.length > 5 && course._distance(anchor, around.last) < 450 && shore > 1200;
        final loop = WaterLoop._(
          course,
          start,
          anchor,
          bearing,
          lap: closed && shore > (length - 2 * approach) * 0.6,
          expectedShare: 0,
        );
        final (ahead, behind) = loop._shore(length);
        final covered = loop.lap ? shore : 2 * (course.stretch(ahead) + course.stretch(behind));
        final share = covered / length;
        final far = course.points[ahead.last];
        if (share < minShare) continue;
        if (bearingDegrees != null && ((Geo.bearing(start, far) - bearingDegrees + 540) % 360 - 180).abs() > 75) {
          continue;
        }
        found.add((WaterLoop._(course, start, anchor, bearing, lap: loop.lap, expectedShare: math.min(1, share)), far));
      }
    }
    found.sort((a, b) => b.$1.expectedShare.compareTo(a.$1.expectedShare));
    final result = <(WaterLoop, GeoPoint)>[];
    for (final (loop, far) in found) {
      if (result.isNotEmpty && loop.expectedShare < result.first.$1.expectedShare * 0.75) break;
      // Anderes Ziel als die bisherigen: andere Richtung oder anderes Gewässer.
      if (result.any((other) => Geo.distance(other.$2, far) < length * 0.12)) continue;
      result.add((loop, far));
      if (result.length >= max) break;
    }
    return [for (final (loop, _) in result) loop];
  }

  /// Uferpunkte vom Einstieg in Laufrichtung und, wenn das Ufer dort endet, vom Einstieg in die andere Richtung.
  (List<int> ahead, List<int> behind) _shore(double length) {
    final approach = Geo.distance(start, course.points[anchor]);
    final wanted = lap ? length - 2 * approach : math.max(200.0, length / 2 - approach);
    final used = <int>{};
    final ahead = [anchor, ...course.walk(anchor, bearing, wanted, used)];
    if (lap) return (ahead, const []);
    final rest = wanted - course.stretch(ahead);
    final behind = rest > 300 ? course.walk(anchor, (bearing + 180) % 360, rest, used) : const <int>[];
    return (ahead, behind.isEmpty ? const [] : [anchor, ...behind]);
  }

  /// Wegpunkte für eine Runde von [length] Metern Luftlinie (Start und Ende sind der Start).
  List<GeoPoint> waypoints(double length) {
    final (ahead, behind) = _shore(length);
    List<GeoPoint> located(List<int> indices) => [for (final index in indices) course.points[index]];
    final approach = Geo.distance(start, course.points[anchor]);
    if (lap) {
      final missing = length - 2 * approach - course.stretch(ahead);
      final detour = missing > 300 ? _detour(course.points[ahead.last], missing) : null;
      return [start, ...Geo.thin(located(ahead), maxWaypoints - (detour == null ? 2 : 3)), ?detour, start];
    }
    if (behind.isNotEmpty) {
      // Kurzes Ufer: in beide Richtungen bis ans Ende.
      final missing = length / 2 - approach - course.stretch(ahead) - course.stretch(behind);
      final detour = missing > 150 ? _detour(course.points[behind.last], missing * 2) : null;
      return [start, ...Geo.thin(located(ahead), 3), ...Geo.thin(located(behind), 3).skip(1), ?detour, start];
    }
    final out = Geo.thin([for (final index in ahead) course.points[index]], 4);
    final outIndices = [for (final point in out) ahead.firstWhere((index) => course.points[index] == point)];
    if (returnsOnOtherBank) {
      final back = <int>[];
      for (final index in outIndices.reversed) {
        final other = course.opposite(index);
        if (other != null && !back.contains(other)) back.add(other);
      }
      if (back.length >= math.max(2, out.length - 1)) return [start, ...out, ...located(back), start];
      stayOnBank();
    }
    return [start, ...out, ...out.reversed.skip(1), start];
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

/// Am Ufer in eine Richtung – für „Hin & zurück“: vom Start auf kurzem Weg ans Wasser und daran entlang.
abstract final class WaterOutward {
  /// Wegpunkte vom Start aus über etwa [meters] Weg, die mit dem größten Anteil am Wasser zuerst.
  static List<OutwardLine> candidates(
    WaterCourse course, {
    required GeoPoint start,
    required double meters,
    double? bearingDegrees,
    int max = 6,
  }) {
    final straight = meters / WaterLoop.roadFactor;
    final found = <OutwardLine>[];
    for (final anchor in course.anchors(start, within: straight * 0.7, spacing: 350, max: 24)) {
      final axis = course.axis(anchor) ?? (Geo.bearing(start, course.points[anchor]) + 90) % 360;
      final approach = Geo.distance(start, course.points[anchor]);
      for (final bearing in [axis, (axis + 180) % 360]) {
        // Etwas weiter als nötig: Der Planer kürzt auf die halbe Wunschdistanz.
        final shore = [anchor, ...course.walk(anchor, bearing, straight * 1.1 - approach, {})];
        final far = course.points[shore.last];
        if (bearingDegrees != null && ((Geo.bearing(start, far) - bearingDegrees + 540) % 360 - 180).abs() > 60) {
          continue;
        }
        final share = math.min(course.stretch(shore), straight - approach) / straight;
        if (share < OutwardLine.minShare) continue;
        final line = Geo.thin([for (final index in shore) course.points[index]], WaterLoop.maxWaypoints - 2);
        found.add(OutwardLine([start, ...line], expectedShare: share));
      }
    }
    return OutwardLine.distinct(found, spacing: straight * 0.3, max: max);
  }
}

/// Seen, die mehrfach umrundet werden können.
abstract final class WaterLaps {
  static List<LapRing> candidates(
    WaterCourse course, {
    required GeoPoint start,
    required double distanceMeters,
    int max = 3,
  }) {
    final found = <(LapRing, GeoPoint)>[];
    for (final anchor in course.anchors(start, within: distanceMeters * 0.2, spacing: 350, max: 12)) {
      final axis = course.axis(anchor) ?? (Geo.bearing(start, course.points[anchor]) + 90) % 360;
      final approach = 2 * Geo.distance(start, course.points[anchor]) * WaterLoop.roadFactor / distanceMeters;
      for (final bearing in [axis, (axis + 180) % 360]) {
        final shore = course.walk(anchor, bearing, distanceMeters * 0.45, {});
        // Die Umrundung endet beim ersten Uferpunkt, der wieder nah am Einstieg liegt.
        final end = shore.indexWhere((index) => course._distance(anchor, index) < WaterCourse.maxStep, 4);
        if (end < 0) continue;
        final ring = [anchor, ...shore.take(end + 1), anchor];
        final length = course.stretch(ring);
        if (length < LapRing.minLap || course.crosses(ring[ring.length - 2], anchor)) continue;
        final points = Geo.thin([for (final index in ring) course.points[index]], WaterLoop.maxWaypoints);
        final middle = Geo.midpoint(points.first, points[points.length ~/ 2]);
        if (found.any((other) => Geo.distance(other.$2, middle) < 300)) break;
        found.add((LapRing(expectedShare: 1 - approach, roadFactor: WaterLoop.roadFactor, options: [points]), middle));
        break;
      }
    }
    return [for (final (ring, _) in found.take(max)) ring];
  }
}
