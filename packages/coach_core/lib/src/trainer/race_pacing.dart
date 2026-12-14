/// Rennplan auf einer Strecke (Wunsch vom 14.12.2026): wie hart wo fahren, damit die Intensität über die ganze Strecke
/// stimmt. Bergauf etwas mehr, bergab weniger, in der Ebene gleichmäßig – so ist man bei gleicher Belastung schneller
/// als mit gleichbleibenden Watt. Die Grundleistung wird so gewählt, dass die normalisierte Leistung (NP) dem Ziel
/// entspricht (Intensität × FTP). Gerechnet wird in 100-m-Schritten mit dem Tempo aus der Fahrphysik (Gewicht, Luft,
/// Rollwiderstand, Wind) – wie die Fahrt in AIronQuads.
library;

import 'dart:math' as math;

import 'indoor_route.dart';
import 'ride_goal.dart';
import 'ride_wind.dart';
import 'route_climbs.dart';
import 'virtual_shifting.dart';

/// Ein Anstieg der Strecke mit Plan-Watt (zeitgewichtet) und geplanter Dauer.
typedef PacingClimb = ({RouteClimb climb, int watts, int seconds});

/// Plan für eine Fahrt: Watt je 100 m, geplante Zeit bis zu jeder Stelle und die Kennzahlen.
final class PacingPlan {
  PacingPlan._({
    required this.ftp,
    required this.intensity,
    required this.baseWatts,
    required this.meters,
    required this.repeats,
    required this._watts,
    required this._ends,
    required this.averageWatts,
    required this.normalizedWatts,
    required this.climbs,
  });

  final int ftp;

  /// Anteil der FTP für die normalisierte Leistung (0,72 = 72 %).
  final double intensity;

  /// Watt in der Ebene ohne Wind.
  final double baseWatts;

  /// Geplante Strecke in Metern.
  final double meters;

  /// Rundkurs ohne Grenze: geplant ist eine Runde, jede weitere Runde gilt der Plan von vorn.
  final bool repeats;
  final List<int> _watts;

  /// Geplante Sekunden am Ende jedes Schritts (aufsummiert).
  final List<double> _ends;
  final int averageWatts;
  final int normalizedWatts;
  final List<PacingClimb> climbs;

  /// Voraussichtliche Dauer in Sekunden.
  int get seconds => _ends.isEmpty ? 0 : _ends.last.round();

  /// Voraussichtliches Durchschnittstempo in km/h.
  double get speedKmh => seconds > 0 ? meters / seconds * 3.6 : 0;

  /// Trainingsbelastung als TSS (Stunden × IF² × 100).
  int get stress => ftp <= 0 ? 0 : (seconds / 3600 * math.pow(normalizedWatts / ftp, 2) * 100).round();

  /// Arbeit in Kilojoule.
  int get kilojoules => (averageWatts * seconds / 1000).round();

  /// Plan-Watt an der Stelle [distance] (gefahrene Meter seit dem Start); nach dem Ende die des letzten Schritts.
  int wattsAt(double distance) {
    if (_watts.isEmpty) return 0;
    final at = repeats && meters > 0 ? distance % meters : distance;
    return _watts[(at / RacePacing.step).floor().clamp(0, _watts.length - 1)];
  }

  /// Geplante Sekunden bis zur Stelle [distance] (im Schritt gleichmäßig; bei [repeats] über alle Runden).
  double secondsAt(double distance) {
    if (repeats && meters > 0 && distance >= meters && _ends.isNotEmpty) {
      return (distance ~/ meters) * _ends.last + secondsAt(distance % meters);
    }
    if (_ends.isEmpty || distance <= 0) return 0;
    final index = (distance / RacePacing.step).floor();
    if (index >= _ends.length) return _ends.last;
    final before = index == 0 ? 0.0 : _ends[index - 1];
    final share = (distance - index * RacePacing.step) / RacePacing.step;
    return before + (_ends[index] - before) * share.clamp(0, 1);
  }
}

abstract final class RacePacing {
  /// Länge eines Schritts in Metern.
  static const step = 100.0;

  /// Wählbare Intensität (Anteil der FTP).
  static const minIntensity = 0.5;
  static const maxIntensity = 1.0;

  /// Bergauf höchstens so viel mehr als in der Ebene (Anteil).
  static const maxClimbBoost = 0.15;

  /// Vorschlag nach der Länge: Langdistanz (ab 150 km) 72 %, Mitteldistanz (ab 70 km) 80 %, kürzer 85 % der FTP.
  static double suggestedIntensity(double meters) => meters >= 150000
      ? 0.72
      : meters >= 70000
      ? 0.80
      : 0.85;

  /// Faktor zur Grundleistung bei [gradePercent]: je Prozent bergauf 3 % mehr (höchstens 15 %), bis −2 % fast gleich,
  /// darunter weniger, ab −6 % nur noch locker mitrollen (30 %).
  static double factor(double gradePercent) {
    if (gradePercent >= 0) return math.min(1 + 0.03 * gradePercent, 1 + maxClimbBoost);
    if (gradePercent >= -2) return 1 + 0.025 * gradePercent;
    return math.max(0.3, 0.95 - 0.1625 * (-gradePercent - 2));
  }

  /// Plan für [route] mit der Grenze [limit] (Distanz oder Zeit; ohne Grenze bis zum Ziel bzw. eine Runde).
  static PacingPlan plan({
    required IndoorRoute route,
    required RideLimit limit,
    required int ftp,
    required double intensity,
    required RideSetup setup,
    RideWind wind = RideWind.calm,
  }) {
    final share = intensity.clamp(minIntensity, maxIntensity).toDouble();
    final target = ftp * share;
    final steps = _steps(route, limit);
    final seconds = limit.seconds?.toDouble();

    // Normalisierte Leistung steigt mit der Grundleistung: Grundleistung halbieren, bis sie das Ziel trifft.
    var low = 0.0;
    var high = math.max(target * 2, 1.0);
    var run = _run(steps, high, setup, seconds, wind);
    for (var index = 0; index < 40; index++) {
      final middle = (low + high) / 2;
      final candidate = _run(steps, middle, setup, seconds, wind);
      if (candidate.normalized < target) {
        low = middle;
      } else {
        high = middle;
        run = candidate;
      }
    }
    final base = high;
    final climbs = <PacingClimb>[];
    for (final climb in RouteClimbs.find(route)) {
      if (climb.end > run.meters) continue;
      final first = (climb.start / step).floor();
      final last = math.min((climb.end / step).ceil(), run.watts.length);
      var time = 0.0;
      var work = 0.0;
      for (var index = first; index < last; index++) {
        final duration = run.ends[index] - (index == 0 ? 0 : run.ends[index - 1]);
        time += duration;
        work += run.watts[index] * duration;
      }
      if (time > 0) climbs.add((climb: climb, watts: (work / time).round(), seconds: time.round()));
    }
    return PacingPlan._(
      ftp: ftp,
      intensity: share,
      baseWatts: base,
      meters: run.meters,
      repeats: route.isLoop && limit.meters == null && limit.seconds == null,
      watts: run.watts,
      ends: run.ends,
      averageWatts: run.average.round(),
      normalizedWatts: run.normalized.round(),
      climbs: climbs,
    );
  }

  /// Schritte der Fahrt: Länge, Steigung (Prozent) und Gegenwind (m/s); auf Rundkursen über die Runden hinweg.
  static List<({double span, double grade, double heading})> _steps(IndoorRoute route, RideLimit limit) {
    final lap = route.length;
    final double end;
    if (limit.meters case final meters?) {
      end = route.isLoop ? meters : math.min(meters, lap);
    } else if (limit.seconds case final seconds? when route.isLoop) {
      // Bei 25 m/s im Mittel endet jede Fahrt vorher.
      end = seconds * 25.0;
    } else {
      end = lap;
    }
    final steps = <({double span, double grade, double heading})>[];
    for (var from = 0.0; from < end; from += step) {
      final span = math.min(step, end - from);
      final here = route.at(from + span / 2);
      steps.add((span: span, grade: here.slope, heading: here.heading));
    }
    return steps;
  }

  static ({List<int> watts, List<double> ends, double meters, double average, double normalized}) _run(
    List<({double span, double grade, double heading})> steps,
    double base,
    RideSetup setup,
    double? limitSeconds,
    RideWind wind,
  ) {
    final watts = <int>[];
    final ends = <double>[];
    var time = 0.0;
    var meters = 0.0;
    var work = 0.0;
    var fourth = 0.0;
    for (final step in steps) {
      final power = base * factor(step.grade);
      final speed = math.max(
        1.0,
        CyclingPhysics.steadySpeed(power, step.grade / 100, setup, headwind: wind.headwind(step.heading)),
      );
      var span = step.span;
      var duration = span / speed;
      if (limitSeconds != null && time + duration > limitSeconds) {
        duration = math.max(0, limitSeconds - time);
        span = duration * speed;
      }
      if (duration <= 0) break;
      time += duration;
      meters += span;
      work += power * duration;
      fourth += math.pow(power, 4) * duration;
      watts.add(power.round());
      ends.add(time);
    }
    return (
      watts: watts,
      ends: ends,
      meters: meters,
      average: time > 0 ? work / time : 0,
      normalized: time > 0 ? math.pow(fourth / time, 0.25).toDouble() : 0,
    );
  }
}
