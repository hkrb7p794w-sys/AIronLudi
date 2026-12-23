// AIronQuads (Auftrag vom 23.12.2026): Strecke weiterfahren, geschätzte Zeit, Leistungsband.
import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

/// Strecke nach Norden: [count] Punkte je ≈ 111,2 m, [percent] % bergauf.
IndoorRoute line(int count, {double percent = 0}) => IndoorRoute.fromPoints([
  for (var i = 0; i < count; i++) GeoPoint(50 + i * 0.001, 8.5, elevation: 100 + i * 1.112 * percent),
], title: 'Linie');

/// Rundkurs, je Seite 10 Abschnitte (≈ 4,4 km).
IndoorRoute loop() => IndoorRoute.fromPoints([
  for (var i = 0; i < 10; i++) GeoPoint(50 + i * 0.001, 8.5, elevation: 100.0 + i * 5),
  for (var i = 0; i < 10; i++) GeoPoint(50.01, 8.5 + i * 0.0015, elevation: 150),
  for (var i = 0; i < 10; i++) GeoPoint(50.01 - i * 0.001, 8.515, elevation: 150.0 - i * 5),
  for (var i = 0; i <= 10; i++) GeoPoint(50, 8.515 - i * 0.0015, elevation: 100),
], title: 'Runde');

void main() {
  final now = DateTime(2026, 12, 23, 18);

  group('Weiterfahren', () {
    test('Punkt-zu-Punkt: Stelle, Rest und Höhenmeter; der nächste Teil schließt an', () {
      final route = line(91, percent: 2);
      final first = RouteOrigin.at(route, id: 'a', title: 'A', wanted: 0).progress(4000, date: now);
      expect(first.at, 4000);
      expect(first.remaining, closeTo(route.length - 4000, 1));
      expect(first.gain, closeTo(first.remaining * 0.02, 2));
      expect(first.open, isTrue);

      // Ziel aus dem Stand: ab dort bis zum Ende, die Fahrt beginnt am Punkt davor.
      expect(first.goal.start, 4000);
      expect(first.goal.plan(route).route.length, closeTo(route.length - route.snapped(4000), 0.01));
      final origin = RouteOrigin.at(route, id: 'a', title: 'A', wanted: 4000, progress: first);
      expect(origin.start, lessThanOrEqualTo(4000));
      expect(origin.start, greaterThan(3880));
      expect(origin.covered, 4000);
      final second = origin.progress(route.length - origin.start, date: now);
      expect(second.remaining, 0);
      expect(second.open, isFalse);
    });

    test('Rundkurs: über den Start hinweg, bis die Runde voll ist', () {
      final route = loop();
      final begin = RouteOrigin.at(route, id: 'r', title: 'R', wanted: 3000);
      final first = begin.progress(2000, date: now);
      expect(first.at, closeTo(begin.start + 2000 - route.length, 0.01));
      expect(first.remaining, closeTo(route.length - 2000, 0.01));
      final next = RouteOrigin.at(route, id: 'r', title: 'R', wanted: first.at, progress: first);
      expect(next.progress(route.length - 2000, date: now).open, isFalse);
      // Von vorn begonnen zählt das Alte nicht.
      expect(RouteOrigin.at(route, id: 'r', title: 'R', wanted: 3000, progress: first).covered, 0);
    });

    test('Liste: neueste vorn, fertige weg, nach wenigen Metern bleibt der alte Stand', () {
      final route = line(91);
      RouteProgress at(String id, double meters) =>
          RouteOrigin.at(route, id: id, title: id, wanted: 0).progress(meters, date: now);
      var list = RouteProgress.updated(const [], at('a', 3000));
      list = RouteProgress.updated(list, at('b', 1000));
      expect([for (final entry in list) entry.id], ['b', 'a']);
      expect(RouteProgress.updated(list, at('a', 100)).last.at, 3000);
      expect([for (final entry in RouteProgress.updated(list, at('a', route.length))) entry.id], ['b']);
      for (var index = 0; index < 8; index++) {
        list = RouteProgress.updated(list, at('x$index', 1000));
      }
      expect(list, hasLength(RouteProgress.maxEntries));

      final restored = RouteProgress.listFromJson([list.first.toJson(), 'kaputt', const <String, Object?>{}]);
      expect(restored.single.id, 'x7');
      expect(restored.single.at, 1000);
      expect(restored.single.date, now);
    });
  });

  group('Geschätzte Zeit', () {
    const setup = RideSetup();

    test('flach wie die Fahrphysik; bergauf länger; mehr FTP kürzer', () {
      final flat = RouteEstimate.ofRoute(line(181), ftp: 250, setup: setup);
      final speed = CyclingPhysics.steadySpeed(187.5, 0, setup);
      expect(flat, closeTo(line(181).length / speed, 2));
      expect(RouteEstimate.ofFacts(length: line(181).length, gain: 0, ftp: 250, setup: setup), closeTo(flat, 2));
      expect(RouteEstimate.ofRoute(line(181, percent: 4), ftp: 250, setup: setup), greaterThan(flat * 1.8));
      expect(RouteEstimate.ofRoute(line(181), ftp: 300, setup: setup), lessThan(flat));
    });

    test('Länge und Höhenmeter treffen eine hügelige Strecke ungefähr', () {
      final hills = IndoorRoute.fromPoints([
        for (var i = 0; i <= 400; i++)
          GeoPoint(50 + i * 0.001, 8.5, elevation: 100 + 80.0 * ((i % 40) < 20 ? i % 40 : 40 - i % 40) / 20),
      ], title: 'Hügel');
      final exact = RouteEstimate.ofRoute(hills, ftp: 230, setup: setup);
      final rough = RouteEstimate.ofFacts(length: hills.length, gain: hills.elevationGain, ftp: 230, setup: setup);
      expect(rough / exact, closeTo(1, 0.1));
      expect(RouteEstimate.ofFacts(length: 1000, gain: 900, ftp: 200, setup: setup), greaterThan(0));
      expect(RouteEstimate.ofFacts(length: 0, gain: 0, ftp: 200, setup: setup), 0);
    });

    test('Text gerundet', () {
      expect(RouteEstimate.label(20), '≈ 1 min');
      expect(RouteEstimate.label(12 * 60), '≈ 12 min');
      expect(RouteEstimate.label(58 * 60), '≈ 1:00 h');
      expect(RouteEstimate.label(86 * 60), '≈ 1:25 h');
    });
  });

  group('Leistungsband', () {
    test('Zonen nach Anteil der FTP', () {
      expect(
        [
          for (final watts in [100, 150, 170, 200, 230, 280, 400]) PowerZones.zone(watts, 200),
        ],
        [1, 2, 3, 4, 5, 6, 7],
      );
      expect(PowerZones.zone(200, 0), 1);
      expect(PowerZones.name(4), 'Schwelle');
    });

    test('Balken je 5 s, höchstens fünf Minuten, Lücken bleiben leer', () {
      RideSample sample(int? power) => RideSample(power: power, cadence: 90, heartRate: null, speed: 8, distance: 0);
      expect(PowerBand.of(const []), isEmpty);
      expect(PowerBand.of([for (var i = 0; i < 7; i++) sample(i < 5 ? 100 : 200)]), [100, 200]);
      expect(PowerBand.of([for (var i = 0; i < 5; i++) sample(null)]), [null]);
      final long = PowerBand.of([for (var i = 0; i < 1000; i++) sample(i)]);
      expect(long, hasLength(PowerBand.bars));
      expect(long.last, 997);
    });
  });

  test('Verpflegung: ohne Ende am Workout zählt die ganze Strecke', () {
    final route = line(361);
    const workout = TrainerWorkout(
      title: 'Kurz',
      segments: [TrainerSegment(seconds: 1200, startWatts: 200, kind: WorkoutStepKind.interval)],
    );
    int minutes({required bool ends, IndoorRoute? on}) => RideFuel.estimateMinutes(
      route: on ?? route,
      limit: (meters: null, seconds: null),
      ftp: 250,
      setup: const RideSetup(),
      workout: workout,
      workoutEnds: ends,
    );
    expect(minutes(ends: true), 20);
    expect(minutes(ends: false), greaterThan(60));
    expect(minutes(ends: false, on: loop()), 20);
  });
}
