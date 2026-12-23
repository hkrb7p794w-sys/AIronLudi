import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

/// Strecke nach Norden, je Punkt ≈ 111 m, [grade] Prozent bergauf.
IndoorRoute _route(int count, {double grade = 0}) => IndoorRoute.fromPoints(
  [for (var i = 0; i < count; i++) GeoPoint(50 + i * 0.001, 8, elevation: 100 + i * 111.195 * grade / 100)],
  title: 'Test',
  smoothing: 0,
);

void main() {
  const setup = RideSetup();
  final date = DateTime.utc(2026, 12, 23);

  group('Voraussichtliche Fahrzeit', () {
    test('flach: Länge durch das Tempo bei 75 % der FTP', () {
      final route = _route(361);
      final speed = CyclingPhysics.steadySpeed(150, 0, setup);
      expect(GradeProfile.of(route).seconds(ftp: 200, setup: setup), closeTo(route.length / speed, 2));
    });

    test('bergauf langsamer, mehr FTP schneller, nahe am Rennplan mit gleichen Watt', () {
      final flat = GradeProfile.of(_route(200));
      final climb = _route(200, grade: 5);
      final profile = GradeProfile.of(climb);
      expect(profile.seconds(ftp: 200, setup: setup), greaterThan(2 * flat.seconds(ftp: 200, setup: setup)));
      expect(profile.seconds(ftp: 300, setup: setup), lessThan(profile.seconds(ftp: 200, setup: setup)));
      // Der Rennplan hält die NP, die Schätzung die Watt in der Ebene: bergauf entsprechend 15 % mehr.
      final plan = RacePacing.plan(
        route: climb,
        limit: (meters: null, seconds: null),
        ftp: 200,
        intensity: 0.75 * 1.15,
        setup: setup,
      );
      expect(profile.seconds(ftp: 200, setup: setup), closeTo(plan.seconds, plan.seconds * 0.02));
    });

    test('Teilstück und Rest ergeben die ganze Strecke', () {
      final route = _route(200, grade: 3);
      final whole = GradeProfile.of(route).seconds(ftp: 220, setup: setup);
      final first = GradeProfile.of(route, to: 5050).seconds(ftp: 220, setup: setup);
      final rest = GradeProfile.of(route, from: 5050).seconds(ftp: 220, setup: setup);
      expect(first + rest, closeTo(whole, 2));
      expect(GradeProfile.of(route, from: 5050).length, closeTo(route.length - 5050, 0.01));
    });

    test('nur Länge und Höhenmeter: gleiche Länge, mit Bergen länger als flach', () {
      final hilly = GradeProfile.approximate(length: 90000, gain: 1200);
      final flat = GradeProfile.approximate(length: 90000, gain: 0);
      expect(hilly.length, closeTo(90000, 0.01));
      expect(hilly.seconds(ftp: 200, setup: setup), greaterThan(flat.seconds(ftp: 200, setup: setup)));
      // Unmögliche Angaben sprengen nichts.
      expect(GradeProfile.approximate(length: 1000, gain: 5000).length, closeTo(1000, 0.01));
    });

    test('JSON hin und zurück, Unlesbares ergibt null', () {
      final profile = GradeProfile.of(_route(100, grade: 2));
      expect(
        GradeProfile.fromJson(profile.toJson())!.seconds(ftp: 200, setup: setup),
        closeTo(profile.seconds(ftp: 200, setup: setup), 1),
      );
      expect(GradeProfile.fromJson([1, 2]), isNull);
      expect(GradeProfile.fromJson('x'), isNull);
    });
  });

  group('Später weiterfahren', () {
    final route = _route(271); // ≈ 30 km
    RouteProgress? ride(RouteProgress? previous, double start, double distance) =>
        RouteProgress.after(previous, origin: (id: 'a', route: route, start: start), distance: distance, date: date);

    test('Aufhören merkt den Stand, Weiterfahren führt ihn fort, am Ziel ist er weg', () {
      final first = ride(null, 0, 12000)!;
      expect(first.meters, 12000);
      expect(first.share, closeTo(0.4, 0.01));
      expect(first.goal, RideGoal.distance(start: 12000, meters: route.length - 12000));
      expect(first.rest!.length, closeTo(first.remaining, 0.01));
      final second = ride(first, 12000, 5000)!;
      expect(second.meters, 17000);
      expect(ride(second, 17000, route.length - 17000), isNull);
      // Fast am Ziel gilt als geschafft: Ein so kurzes Stück ließe sich nicht mehr fahren.
      expect(ride(second, 17000, route.length - 17000 - 300), isNull);
    });

    test('kurze Fahrten und Teilstücke mitten auf der Strecke zählen nicht', () {
      expect(ride(null, 0, 900), isNull);
      expect(ride(null, 15000, 8000), isNull);
      final saved = ride(null, 0, 12000);
      expect(ride(saved, 0, 5000), same(saved));
      expect(ride(saved, 20000, 5000), same(saved));
      // Etwas früher begonnen und darüber hinaus gefahren: zählt.
      expect(ride(saved, 10000, 6000)!.meters, 16000);
    });

    test('Das Ziel zum Weiterfahren endet am Ende der Strecke, auch auf Rundkursen', () {
      final progress = ride(null, 0, 12000)!;
      final plan = progress.goal.plan(route);
      expect(plan.route.length, closeTo(route.length - 12000, 120));
      expect(plan.limit, (meters: null, seconds: null));
      final loop = IndoorRoute.fromPoints(
        [
          for (var i = 0; i < 40; i++) GeoPoint(50 + i * 0.001, 8, elevation: 100),
          for (var i = 0; i < 40; i++) GeoPoint(50.039, 8 + i * 0.001, elevation: 100),
          for (var i = 0; i < 40; i++) GeoPoint(50.039 - i * 0.001, 8.039, elevation: 100),
          for (var i = 0; i <= 39; i++) GeoPoint(50, 8.039 - i * 0.001, elevation: 100),
        ],
        title: 'Runde',
        smoothing: 0,
      );
      expect(loop.isLoop, isTrue);
      final half = RouteProgress.after(null, origin: (id: 'r', route: loop, start: 0), distance: 7000, date: date)!;
      final rest = half.goal.plan(loop);
      expect(rest.route.length, closeTo(loop.length - 7000, 150));
      // Über die Runde hinaus: geschafft.
      expect(RouteProgress.after(half, origin: (id: 'r', route: loop, start: 0), distance: 20000, date: date), isNull);
    });

    test('JSON hin und zurück', () {
      final map = {'a': ride(null, 0, 12000)!};
      final read = RouteProgress.mapFromJson(RouteProgress.mapToJson(map))['a']!;
      expect(read.meters, 12000);
      expect(read.date, date);
      expect(read.rest, isNotNull);
      expect(
        RouteProgress.mapFromJson({
          'a': 1,
          'b': {'meters': 5, 'length': 3},
        }),
        isEmpty,
      );
      expect(RouteProgress.mapFromJson(null), isEmpty);
    });
  });

  group('Leistungsverlauf', () {
    test('Zonen nach Anteil der FTP', () {
      expect(PowerZone.of(100, 200), PowerZone.recovery);
      expect(PowerZone.of(150, 200), PowerZone.endurance);
      expect(PowerZone.of(151, 200), PowerZone.tempo);
      expect(PowerZone.of(200, 200), PowerZone.threshold);
      expect(PowerZone.of(230, 200), PowerZone.vo2max);
      expect(PowerZone.of(300, 200), PowerZone.anaerobic);
      expect(PowerZone.of(300, 0), PowerZone.recovery);
    });

    test('Balken liegen auf vollen 10 s und bleiben beim Weiterlaufen gleich', () {
      final power = <int?>[for (var i = 0; i < 700; i++) i < 650 ? 150 : 250];
      List<PowerBar> at(int elapsed) =>
          PowerHistory.bars(power.sublist(elapsed > 600 ? elapsed - 600 : 0, elapsed), elapsed: elapsed, ftp: 200);
      expect(at(0), isEmpty);
      expect(at(25).map((bar) => bar.watts), [150, 150, 150]);
      expect(at(700), hasLength(60));
      expect(at(655), hasLength(61));
      expect(at(655).last.zone, PowerZone.anaerobic);
      expect(at(700).where((bar) => bar.zone == PowerZone.anaerobic), hasLength(5));
      expect(PowerHistory.mostly(at(700)), PowerZone.endurance);
      expect(PowerHistory.mostly(const []), isNull);
    });
  });

  test('FTP für diese Fahrt: Anteil in Grenzen', () {
    expect(RideFtp.watts(240, 100), 240);
    expect(RideFtp.watts(240, 90), 216);
    expect(RideFtp.watts(240, 10), 168);
  });
}
