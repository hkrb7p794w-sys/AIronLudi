import 'dart:math' as math;

import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

/// Strecke nach Norden, je Punkt 0,001° (≈ 111 m), Höhen aus [heights].
IndoorRoute _route(List<double> heights, {String title = 'Test'}) => IndoorRoute.fromPoints([
  for (final (index, height) in heights.indexed) GeoPoint(50 + index * 0.001, 8, elevation: height),
], title: title);

/// Flache Runde von gut 3 km.
IndoorRoute _circle() => IndoorRoute.fromPoints([
  for (var i = 0; i <= 60; i++)
    GeoPoint(
      50 + 0.0045 * math.sin(i / 60 * 2 * math.pi),
      8 + 0.007 * (math.cos(i / 60 * 2 * math.pi) - 1),
      elevation: 100,
    ),
], title: 'Runde');

/// Rennplan (Wunsch vom 14.12.2026): Watt je Steigung, Grundleistung über die normalisierte Leistung.
void main() {
  const setup = RideSetup(riderKg: 70);

  test('Faktor je Steigung: bergauf mehr (höchstens +15 %), bergab weniger, steil bergab nur rollen', () {
    expect(RacePacing.factor(0), 1);
    expect(RacePacing.factor(3), closeTo(1.09, 1e-9));
    expect(RacePacing.factor(5), closeTo(1.15, 1e-9));
    expect(RacePacing.factor(12), closeTo(1.15, 1e-9));
    expect(RacePacing.factor(-2), closeTo(0.95, 1e-9));
    expect(RacePacing.factor(-4), closeTo(0.625, 1e-9));
    expect(RacePacing.factor(-6), closeTo(0.3, 1e-9));
    expect(RacePacing.factor(-10), 0.3);
  });

  test('Vorschlag nach der Länge: Langdistanz, Mitteldistanz, kürzer', () {
    expect(RacePacing.suggestedIntensity(180000), 0.72);
    expect(RacePacing.suggestedIntensity(90000), 0.80);
    expect(RacePacing.suggestedIntensity(40000), 0.85);
  });

  test('Flache Strecke: gleichmäßige Watt, NP = Intensität × FTP, Zeit aus der Fahrphysik', () {
    final route = _route(List.filled(91, 100.0));
    final plan = RacePacing.plan(
      route: route,
      limit: (meters: null, seconds: null),
      ftp: 250,
      intensity: 0.8,
      setup: setup,
    );
    expect(plan.normalizedWatts, 200);
    expect(plan.averageWatts, 200);
    expect(plan.wattsAt(0), 200);
    expect(plan.wattsAt(9000), 200);
    expect(plan.meters, closeTo(route.length, 1));
    final speed = CyclingPhysics.steadySpeed(200, 0, setup);
    expect(plan.seconds, closeTo(route.length / speed, 2));
    expect(plan.speedKmh, closeTo(speed * 3.6, 0.1));
    expect(plan.secondsAt(route.length / 2), closeTo(plan.seconds / 2, 2));
    expect(plan.stress, (plan.seconds / 3600 * 0.64 * 100).round());
    expect(plan.kilojoules, (200 * plan.seconds / 1000).round());
  });

  test('Hügel: bergauf mehr, bergab weniger, NP bleibt beim Ziel; schneller als gleichmäßige Watt', () {
    // 3 km flach, 3 km mit 5 %, 3 km mit −5 %, 3 km flach.
    final heights = <double>[
      for (var i = 0; i < 27; i++) 100,
      for (var i = 1; i <= 27; i++) 100 + i * 5.55,
      for (var i = 1; i <= 27; i++) 250 - i * 5.55,
      for (var i = 0; i < 27; i++) 100,
    ];
    final route = _route(heights);
    final plan = RacePacing.plan(
      route: route,
      limit: (meters: null, seconds: null),
      ftp: 250,
      intensity: 0.75,
      setup: setup,
    );
    expect(plan.normalizedWatts, closeTo(187.5, 1));
    final flat = plan.wattsAt(1000);
    final climbing = plan.wattsAt(4500);
    final descending = plan.wattsAt(7500);
    expect(climbing, greaterThan(flat));
    expect(climbing, lessThanOrEqualTo((flat * 1.15).round() + 1));
    expect(descending, lessThan(flat));
    expect(plan.averageWatts, lessThan(plan.normalizedWatts));

    // Gleichmäßige Watt mit derselben NP brauchen länger.
    var even = 0.0;
    for (var from = 0.0; from < route.length; from += RacePacing.step) {
      final span = (route.length - from).clamp(0, RacePacing.step).toDouble();
      final grade = route.at(from + span / 2).slope / 100;
      even += span / CyclingPhysics.steadySpeed(plan.normalizedWatts.toDouble(), grade, setup);
    }
    expect(plan.seconds, lessThan(even));

    // Der Anstieg mit seinen Plan-Watt.
    expect(plan.climbs, hasLength(1));
    expect(plan.climbs.single.climb.averageGrade, closeTo(5, 0.5));
    expect(plan.climbs.single.watts, closeTo(climbing, 5));
    expect(plan.climbs.single.seconds, greaterThan(0));
  });

  test('Grenzen: nach Distanz kürzer, nach Zeit auf dem Rundkurs genau so lange', () {
    final byMeters = RacePacing.plan(
      route: _route(List.filled(91, 100.0)),
      limit: (meters: 4000, seconds: null),
      ftp: 200,
      intensity: 0.7,
      setup: setup,
    );
    expect(byMeters.meters, closeTo(4000, 1));

    final circle = _circle();
    expect(circle.isLoop, isTrue);
    final byTime = RacePacing.plan(
      route: circle,
      limit: (meters: null, seconds: 1800),
      ftp: 200,
      intensity: 0.7,
      setup: setup,
    );
    expect(byTime.seconds, 1800);
    expect(byTime.meters, greaterThan(circle.length * 2), reason: 'mehrere Runden');
    expect(byTime.wattsAt(byTime.meters + 5000), byTime.wattsAt(byTime.meters - 50));
    expect(byTime.secondsAt(byTime.meters + 5000), closeTo(1800, 0.5));
  });

  test('Rundkurs ohne Grenze: der Plan gilt Runde für Runde', () {
    final circle = _circle();
    final plan = RacePacing.plan(
      route: circle,
      limit: (meters: null, seconds: null),
      ftp: 200,
      intensity: 0.7,
      setup: setup,
    );
    expect(plan.repeats, isTrue);
    expect(plan.meters, closeTo(circle.length, 1));
    expect(plan.wattsAt(plan.meters + 50), plan.wattsAt(50));
    expect(plan.secondsAt(plan.meters * 2 + 500), closeTo(plan.seconds * 2 + plan.secondsAt(500), 1));

    final limited = RacePacing.plan(
      route: circle,
      limit: (meters: 5000, seconds: null),
      ftp: 200,
      intensity: 0.7,
      setup: setup,
    );
    expect(limited.repeats, isFalse);
  });

  test('Verpflegung: Intensität aus der NP des Plans', () {
    final route = _route(List.filled(91, 100.0));
    PacingPlan at(double intensity) => RacePacing.plan(
      route: route,
      limit: (meters: null, seconds: null),
      ftp: 250,
      intensity: intensity,
      setup: setup,
    );
    expect(RideFuel.pacingIntensity(at(0.7)), FuelIntensity.easy);
    expect(RideFuel.pacingIntensity(at(0.8)), FuelIntensity.tempo);
    expect(RideFuel.pacingIntensity(at(0.95)), FuelIntensity.threshold);
  });

  test('Gegenwind macht langsamer bei gleicher Leistung', () {
    final route = _route(List.filled(91, 100.0));
    final calm = RacePacing.plan(
      route: route,
      limit: (meters: null, seconds: null),
      ftp: 250,
      intensity: 0.8,
      setup: setup,
    );
    // Wind aus Nord: Die Strecke führt nach Norden, also Gegenwind.
    final windy = RacePacing.plan(
      route: route,
      limit: (meters: null, seconds: null),
      ftp: 250,
      intensity: 0.8,
      setup: setup,
      wind: const RideWind(speedKmh: 30, fromDegrees: 0),
    );
    expect(windy.normalizedWatts, calm.normalizedWatts);
    expect(windy.seconds, greaterThan(calm.seconds));
  });
}
