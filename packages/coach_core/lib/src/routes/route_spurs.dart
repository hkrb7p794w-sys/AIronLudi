// Stichwege aus geplanten Strecken entfernen (neu in AIronLudi): „150 m in einen Weg hinein und denselben Weg wieder
// zurück“ entsteht, wenn ein Wegpunkt abseits der Runde liegt.
import 'dart:math' as math;

import 'geo.dart';

abstract final class RouteSpurs {
  /// So nah (m) müssen Hin- und Rückweg beieinander liegen, um als derselbe Weg zu gelten (gegenüberliegende Gehwege).
  static const width = 15.0;

  /// Kürzere Stiche (Armlänge) bleiben: kleine Haken an Kreuzungen.
  static const minArm = 25.0;

  /// Bis zu dieser Länge (m) zählt eine Schleife am Ende eines Stichs mit („einmal um den Block und zurück“).
  static const maxTipLoop = 400.0;

  /// Größte Lücke (m), die ein Schnitt überbrücken darf.
  static const _maxGap = 8.0;

  /// Schneidet jeden Stich heraus, dessen Arm höchstens [maxArm] Meter lang ist; an der Abzweigung geht es direkt
  /// weiter. [keep]: Punkte, die auf der Strecke bleiben müssen (Hundewiese). Start und Ende bleiben immer.
  static List<GeoPoint> remove(
    List<GeoPoint> points, {
    double maxArm = double.infinity,
    List<GeoPoint> keep = const [],
  }) {
    var current = points;
    // Nach dem Schnitt kann der Rest wieder ein Stich sein (Abzweigung an einem Stich): wenige Durchgänge genügen.
    for (var round = 0; round < 6; round++) {
      final next = _pass(current, maxArm, keep);
      if (next.length == current.length) return next;
      current = next;
    }
    return current;
  }

  static List<GeoPoint> _pass(List<GeoPoint> points, double maxArm, List<GeoPoint> keep) {
    if (points.length < 4) return points;
    final cumulative = Geo.cumulative(points);
    // Mehr als 40 % der Strecke je Arm wäre „hin und zurück“ insgesamt: dann bliebe nichts übrig.
    final limit = math.min(maxArm, cumulative.last * 0.4);
    final result = <GeoPoint>[];
    var from = 0;
    for (var tip = 1; tip < points.length - 1; tip++) {
      if (tip <= from) continue;
      final cut = _spur(points, cumulative, tip, tip, limit, from) ?? _loopSpur(points, cumulative, tip, limit, from);
      if (cut == null) continue;
      final (left, right) = cut;
      if (keep.any((target) => _onlyInside(points, left, right, target))) continue;
      result.addAll(points.sublist(from, left + 1));
      // Sind beide Enden derselbe Knoten, steht die Abzweigung schon da.
      from = Geo.distance(points[left], points[right]) < 1 ? right + 1 : right;
      tip = math.max(tip, right);
    }
    if (from == 0) return points;
    return result..addAll(points.sublist(math.min(from, points.length)));
  }

  /// Stich mit kleiner Schleife am Ende: Ab dem Punkt [index] kommt die Strecke bald an dieselbe Stelle zurück.
  static (int, int)? _loopSpur(List<GeoPoint> points, List<double> cumulative, int index, double limit, int from) {
    for (var other = index + 2; other < points.length - 1; other++) {
      final length = cumulative[other] - cumulative[index];
      if (length > maxTipLoop) return null;
      if (Geo.distance(points[index], points[other]) <= 3) {
        return _spur(points, cumulative, index, other, limit, from);
      }
    }
    return null;
  }

  /// Von der Spitze ([tipLeft], [tipRight]) nach beiden Seiten gehen, solange Hin- und Rückweg aufeinander liegen.
  static (int, int)? _spur(
    List<GeoPoint> points,
    List<double> cumulative,
    int tipLeft,
    int tipRight,
    double limit,
    int from,
  ) {
    // Schnelltest: Ohne Schleife muss die Strecke hier deutlich abknicken.
    if (tipLeft == tipRight && _turn(points, tipLeft) < 60) return null;
    double before(int index) => cumulative[tipLeft] - cumulative[index];
    double after(int index) => cumulative[index] - cumulative[tipRight];
    var left = tipLeft;
    var right = tipRight;
    (int, int)? best;
    while (true) {
      final canLeft = left > from, canRight = right < points.length - 1;
      if (!canLeft && !canRight) break;
      // Den kürzeren Arm verlängern; der andere muss dort nah vorbeiführen.
      if (canLeft && (!canRight || before(left - 1) <= after(right + 1))) {
        left--;
        if (_toArm(points, points[left], before(left), tipRight, 1, after) > width) break;
      } else {
        right++;
        if (_toArm(points, points[right], after(right), tipLeft, -1, before) > width) break;
      }
      final arm = math.max(before(left), after(right));
      // Liegen Hin- und Rückweg noch länger aufeinander, ist es kein Stich, sondern so gewollt (am Kanal hin und zurück).
      if (arm > limit) return null;
      if (arm >= minArm && Geo.distance(points[left], points[right]) <= _maxGap) best = (left, right);
    }
    return best;
  }

  /// Abstand von [point] (Armlänge [reach]) zum anderen Arm, der bei [tip] in Richtung [side] beginnt; verglichen wird
  /// nur mit Stellen ähnlicher Armlänge.
  static double _toArm(
    List<GeoPoint> points,
    GeoPoint point,
    double reach,
    int tip,
    int side,
    double Function(int index) armLength,
  ) {
    var best = double.infinity;
    for (var other = tip; other + side >= 0 && other + side < points.length; other += side) {
      if (armLength(other) > reach + 60) break;
      if (armLength(other + side) >= reach - 60) {
        best = math.min(best, Geo.distanceToSegment(point, points[other], points[other + side]));
      }
    }
    return best;
  }

  static double _turn(List<GeoPoint> points, int index) {
    final a = Geo.bearing(points[index - 1], points[index]);
    final b = Geo.bearing(points[index], points[index + 1]);
    return ((b - a + 540) % 360 - 180).abs();
  }

  /// Läge [target] nach dem Schnitt nicht mehr an der Strecke?
  static bool _onlyInside(List<GeoPoint> points, int left, int right, GeoPoint target) {
    const reach = 80.0;
    bool near(int from, int to) {
      for (var index = from; index < to; index++) {
        if (Geo.distanceToSegment(target, points[index], points[index + 1]) <= reach) return true;
      }
      return false;
    }

    return near(left, right) && !near(0, left) && !near(right, points.length - 1);
  }
}
