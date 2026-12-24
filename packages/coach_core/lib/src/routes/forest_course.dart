// „Wald & Natur“ (neu in AIronLudi): Runden, die **im** Wald verlaufen, statt einer Runde durchs Wohngebiet, die den
// Waldrand streift.
import 'dart:math' as math;

import 'geo.dart';
import 'route_tools.dart';
import 'watch_package.dart' show LocalProjection;

/// Waldflächen als Raster (Zellen von [cell] m) mit den Wegpunkten darin. Die Waldtiefe ([depth]) unterscheidet echten
/// Wald von Baumstreifen an Autobahnen und Bahndämmen, die in OSM ebenfalls als Wald eingetragen sind.
final class ForestCourse {
  ForestCourse._(this.start, this._projection, this._size, this._cells, this._sums);

  final GeoPoint start;
  final LocalProjection _projection;

  /// Zellen je Seite; der Start liegt in der Mitte.
  final int _size;
  final List<bool> _cells;

  /// Summentabelle der Waldzellen für [depth] (Zeilen und Spalten um eins größer).
  final List<int> _sums;

  final List<GeoPoint> points = [];
  final List<double> _xs = [];
  final List<double> _ys = [];
  final List<double> _depths = [];
  final Map<(int, int), List<int>> _grid = {};

  static const cell = 50.0;
  static const _pointCell = 250.0;

  /// Umkreis (Zellen) für die Waldtiefe: 4 Zellen = 200 m in jede Richtung.
  static const _depthReach = 4;

  /// Ab dieser Waldtiefe zählt ein Wegpunkt als „im Wald“.
  static const minDepth = 0.45;

  /// `null`, wenn im Umkreis [radius] kein Weg durch einen größeren Wald führt.
  static ForestCourse? of(RouteFeatures features, GeoPoint start, {required double radius}) {
    if (features.forest.isEmpty) return null;
    final projection = LocalProjection(start);
    final size = (radius.clamp(1000, 2 * OverpassFormat.maxRadius) * 2 / cell).ceil();
    final cells = List<bool>.filled(size * size, false);
    for (final area in features.forest) {
      _fill(area, projection, size, cells);
    }
    final sums = List<int>.filled((size + 1) * (size + 1), 0);
    for (var row = 0; row < size; row++) {
      var line = 0;
      for (var column = 0; column < size; column++) {
        if (cells[row * size + column]) line++;
        sums[(row + 1) * (size + 1) + column + 1] = sums[row * (size + 1) + column + 1] + line;
      }
    }
    final course = ForestCourse._(start, projection, size, cells, sums);
    for (final point in features.attractors) {
      final (x, y) = projection.project(point);
      final depth = course._depth(x, y);
      if (depth < minDepth || !course._inside(x, y)) continue;
      (course._grid[((x / _pointCell).floor(), (y / _pointCell).floor())] ??= []).add(course.points.length);
      course.points.add(point);
      course._xs.add(x);
      course._ys.add(y);
      course._depths.add(depth);
    }
    return course.points.length < 3 ? null : course;
  }

  /// Zeilenweise füllen mit der Gerade-ungerade-Regel über **alle** Linien einer Fläche: Innenringe (Lichtungen) und in
  /// Stücke geteilte Außenringe brauchen so keine Sonderbehandlung.
  static void _fill(List<List<GeoPoint>> area, LocalProjection projection, int size, List<bool> cells) {
    final half = size / 2;
    final crossings = <int, List<double>>{};
    for (final line in area) {
      for (var index = 1; index < line.length; index++) {
        final (ax, ay) = projection.project(line[index - 1]);
        final (bx, by) = projection.project(line[index]);
        if (ay == by) continue;
        // Zeilenmitten zwischen den beiden Enden (halb offen, damit Eckpunkte nur einmal zählen).
        final low = math.min(ay, by), high = math.max(ay, by);
        final first = math.max(0, (low / cell + half - 0.5).ceil());
        final last = math.min(size - 1, (high / cell + half - 0.5).ceil() - 1);
        for (var row = first; row <= last; row++) {
          final y = (row + 0.5 - half) * cell;
          (crossings[row] ??= []).add(ax + (bx - ax) * (y - ay) / (by - ay));
        }
      }
    }
    for (final MapEntry(key: row, value: xs) in crossings.entries) {
      xs.sort();
      for (var index = 0; index + 1 < xs.length; index += 2) {
        final first = math.max(0, (xs[index] / cell + half - 0.5).ceil());
        final last = math.min(size - 1, (xs[index + 1] / cell + half - 0.5).floor());
        for (var column = first; column <= last; column++) {
          cells[row * size + column] = true;
        }
      }
    }
  }

  bool _cellAt(int column, int row) =>
      column >= 0 && row >= 0 && column < _size && row < _size && _cells[row * _size + column];

  /// Im Wald oder höchstens eine Zelle daneben (Wege am Waldrand sind oft die Grenze der Fläche).
  bool _inside(double x, double y) {
    final column = (x / cell + _size / 2).floor();
    final row = (y / cell + _size / 2).floor();
    return _cellAt(column, row) ||
        _cellAt(column - 1, row) ||
        _cellAt(column + 1, row) ||
        _cellAt(column, row - 1) ||
        _cellAt(column, row + 1);
  }

  bool contains(GeoPoint point) {
    final (x, y) = _projection.project(point);
    return _inside(x, y);
  }

  /// Anteil Wald (0…1) im Umkreis von 200 m.
  double depth(GeoPoint point) {
    final (x, y) = _projection.project(point);
    return _depth(x, y);
  }

  double _depth(double x, double y) {
    final column = (x / cell + _size / 2).floor();
    final row = (y / cell + _size / 2).floor();
    final left = math.max(0, column - _depthReach), right = math.min(_size, column + _depthReach + 1);
    final top = math.max(0, row - _depthReach), bottom = math.min(_size, row + _depthReach + 1);
    if (left >= right || top >= bottom) return 0;
    final width = _size + 1;
    final sum =
        _sums[bottom * width + right] -
        _sums[top * width + right] -
        _sums[bottom * width + left] +
        _sums[top * width + left];
    return sum / ((2 * _depthReach + 1) * (2 * _depthReach + 1));
  }

  /// Wegpunkt im Wald nahe ([x], [y]), höchstens [within] Meter entfernt, tief im Wald bevorzugt; −1, wenn keiner.
  int _nearest(double x, double y, double within, {Set<int> used = const {}}) {
    var best = -1;
    var bestCost = double.infinity;
    final reach = (within / _pointCell).ceil();
    final cx = (x / _pointCell).floor(), cy = (y / _pointCell).floor();
    for (var dx = -reach; dx <= reach; dx++) {
      for (var dy = -reach; dy <= reach; dy++) {
        for (final index in _grid[(cx + dx, cy + dy)] ?? const <int>[]) {
          if (used.contains(index)) continue;
          final distance = math.sqrt(math.pow(_xs[index] - x, 2) + math.pow(_ys[index] - y, 2));
          if (distance > within) continue;
          final cost = distance + (1 - _depths[index]) * 250;
          if (cost < bestCost) {
            best = index;
            bestCost = cost;
          }
        }
      }
    }
    return best;
  }
}

/// Runde im Wald: vom Start zum Wald, dort eine Schleife (Kreis oder gestreckte Ellipse) über Waldwege und an einer
/// anderen Stelle wieder hinaus.
final class ForestLoop {
  ForestLoop._(this.course, this._cx, this._cy, this._stretch, this._angle, this.expectedShare);

  final ForestCourse course;
  final double _cx;
  final double _cy;

  /// Verhältnis der Achsen (1 = Kreis) und Richtung der langen Achse (Bogenmaß).
  final double _stretch;
  final double _angle;

  /// Geschätzter Anteil der ganzen Runde im Wald.
  final double expectedShare;

  /// Umweg der Wege gegenüber der Luftlinie zwischen den Wegpunkten.
  static const roadFactor = 1.3;

  /// Unter diesem geschätzten Waldanteil lohnt die Waldrunde nicht.
  static const minShare = 0.2;

  /// Halbachsen (lang, kurz) einer Schleife mit Umfang [circumference].
  static (double, double) _axes(double circumference, double stretch) {
    // Näherung für den Umfang einer Ellipse: 2π·√((a² + b²)/2).
    final b = circumference / (2 * math.pi) / math.sqrt((stretch * stretch + 1) / 2);
    return (b * stretch, b);
  }

  (double, double) _at(double t, double a, double b) {
    final px = a * math.cos(t), py = b * math.sin(t);
    return (_cx + px * math.cos(_angle) - py * math.sin(_angle), _cy + px * math.sin(_angle) + py * math.cos(_angle));
  }

  /// Umfang der Schleife, wenn die Runde samt Hin- und Rückweg [length] Meter (Luftlinie) lang sein soll, dazu die
  /// Entfernung vom Start zur Schleife und deren startnächster Winkel.
  ({double ring, double approach, double angle}) _fit(double length) {
    var ring = length * 0.8;
    var approach = 0.0;
    var angle = 0.0;
    for (var round = 0; round < 4; round++) {
      final (a, b) = _axes(ring, _stretch);
      approach = double.infinity;
      for (var step = 0; step < 36; step++) {
        final (x, y) = _at(step * math.pi / 18, a, b);
        final distance = math.sqrt(x * x + y * y);
        if (distance < approach) {
          approach = distance;
          angle = step * math.pi / 18;
        }
      }
      ring = math.max(length * 0.1, length - 2 * approach);
    }
    return (ring: ring, approach: approach, angle: angle);
  }

  /// Die besten Waldrunden für [distanceMeters], beste zuerst und untereinander verschieden (andere Stelle).
  static List<ForestLoop> candidates(
    ForestCourse course, {
    required double distanceMeters,
    double? bearingDegrees,
    int max = 9,
  }) {
    final length = distanceMeters / roadFactor;
    final found = <ForestLoop>[];
    // Mittelpunkte auf einem Raster um den Start; ab der halben Rundenlänge ist jeder Wald zu weit weg.
    final step = math.max(100.0, length / 40);
    final reach = length / 2;
    for (var x = -reach; x <= reach; x += step) {
      for (var y = -reach; y <= reach; y += step) {
        if (x * x + y * y > reach * reach) continue;
        if (bearingDegrees != null) {
          final direction = math.atan2(x, y) * 180 / math.pi;
          if (((direction - bearingDegrees + 540) % 360 - 180).abs() > 60) continue;
        }
        for (final (stretch, angle) in _shapes) {
          final loop = ForestLoop._(course, x, y, stretch, angle, 0);
          final fit = loop._fit(length);
          // Mehr Hin- und Rückweg als Runde: kein Waldlauf.
          if (fit.ring < length * 0.4) continue;
          // Leicht für runde Schleifen: weniger parallele Wege.
          final share = loop._share(length) - (stretch - 1) * 0.02;
          if (share >= minShare) found.add(ForestLoop._(course, x, y, stretch, angle, share));
        }
      }
    }
    found.sort((a, b) => b.expectedShare.compareTo(a.expectedShare));
    final result = <ForestLoop>[];
    // Erst deutlich verschiedene Runden, dann für „Neu würfeln“ auch näher beieinander liegende.
    for (final share in const [0.7, 0.35]) {
      final spacing = length / (2 * math.pi) * share;
      for (final loop in found) {
        // Deutlich schlechter als die beste: lieber dieselbe Gegend noch einmal.
        if (result.length >= max || loop.expectedShare < found.first.expectedShare * 0.65) break;
        if (result.every(
          (other) => math.sqrt(math.pow(other._cx - loop._cx, 2) + math.pow(other._cy - loop._cy, 2)) >= spacing,
        )) {
          result.add(loop);
        }
      }
    }
    return result;
  }

  /// Waldanteil der Luftlinien über die Wegpunkte; Runden, die dabei deutlich zu kurz oder zu lang werden, zählen
  /// weniger.
  double _share(double length) {
    final line = _indices(length);
    if (line.length < 3) return 0;
    var total = 0.0;
    var inside = 0.0;
    var x = 0.0, y = 0.0;
    for (final index in [...line, -1]) {
      final nx = index < 0 ? 0.0 : course._xs[index], ny = index < 0 ? 0.0 : course._ys[index];
      final distance = math.sqrt(math.pow(nx - x, 2) + math.pow(ny - y, 2));
      final steps = math.max(1, (distance / 100).round());
      for (var step = 0; step < steps; step++) {
        final t = (step + 0.5) / steps;
        final px = x + (nx - x) * t, py = y + (ny - y) * t;
        if (course._inside(px, py)) inside += distance / steps * math.min(1, course._depth(px, py) / 0.4);
      }
      total += distance;
      x = nx;
      y = ny;
    }
    if (total <= 0) return 0;
    final off = (total / length - 1).abs();
    return inside / total - math.max(0, off - 0.15);
  }

  static const _shapes = [(1.0, 0.0), (2.0, 0.0), (2.0, math.pi / 4), (2.0, math.pi / 2), (2.0, 3 * math.pi / 4)];

  /// Wegpunkte für eine Runde von [length] Metern Luftlinie (Start und Ende sind der Start).
  List<GeoPoint> waypoints(double length) => [
    course.start,
    for (final index in _indices(length)) course.points[index],
    course.start,
  ];

  List<int> _indices(double length) {
    final fit = _fit(length);
    final (a, b) = _axes(fit.ring, _stretch);
    final count = (fit.ring / 1300).round().clamp(4, 7);
    // Liegt der Start abseits, bleibt die ihm zugewandte Seite offen: hinein und hinaus an verschiedenen Stellen.
    final gap = fit.approach > 250 ? math.pi / 5 : 2 * math.pi / (count + 1);
    final within = math.max(150.0, fit.ring / count * 0.45);
    final result = <int>[];
    for (var index = 0; index < count; index++) {
      final angle = fit.angle + gap + (2 * math.pi - 2 * gap) * index / (count - 1);
      final (x, y) = _at(angle, a, b);
      final nearest = course._nearest(x, y, within, used: {...result});
      if (nearest < 0) continue;
      // Zu nah am vorigen Wegpunkt: ergäbe nur Zickzack.
      if (result.isNotEmpty &&
          math.pow(course._xs[result.last] - course._xs[nearest], 2) +
                  math.pow(course._ys[result.last] - course._ys[nearest], 2) <
              200 * 200) {
        continue;
      }
      result.add(nearest);
    }
    return result;
  }
}
