import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

/// Gerade Strecke nach Norden: [count] Punkte je 0,001° (≈ 111,2 m), gleichmäßig 2 % bergauf.
IndoorRoute line(int count) => IndoorRoute.fromPoints([
  for (var i = 0; i < count; i++) GeoPoint(50 + i * 0.001, 8.5, elevation: 100 + i * 2.224),
], title: 'Linie');

/// Rundkurs im Quadrat (je Seite 10 Abschnitte, ≈ 4,4 km): Norden bergauf, Osten flach, Süden bergab, Westen flach.
IndoorRoute square() {
  final points = <GeoPoint>[];
  var height = 100.0;
  for (var i = 0; i < 10; i++) {
    points.add(GeoPoint(50 + i * 0.001, 8.5, elevation: height));
    height += 5;
  }
  for (var i = 0; i < 10; i++) {
    points.add(GeoPoint(50.01, 8.5 + i * 0.0015, elevation: height));
  }
  for (var i = 0; i < 10; i++) {
    points.add(GeoPoint(50.01 - i * 0.001, 8.515, elevation: height));
    height -= 5;
  }
  for (var i = 0; i <= 10; i++) {
    points.add(GeoPoint(50, 8.515 - i * 0.0015, elevation: height));
  }
  return IndoorRoute.fromPoints(points, title: 'Quadrat');
}

void main() {
  group('Wie weit (RideGoal)', () {
    test('ganze Strecke: unverändert, ohne Grenze', () {
      final route = line(46);
      final plan = const RideGoal.whole().plan(route);
      expect(plan.route, same(route));
      expect(plan.limit, (meters: null, seconds: null));
      expect(const RideGoal.whole().describe(route), 'Ganze Strecke · 5,0 km');
    });

    test('Kilometer ab einem Startpunkt: Teilstück, endet am Ziel der Strecke', () {
      final route = line(46); // ≈ 5 km
      final plan = const RideGoal.distance(start: 1000, meters: 2000).plan(route);
      expect(plan.route.length, closeTo(2000, 230));
      expect(plan.route.points.first.latitude, closeTo(50.009, 0.0011));
      expect(plan.route.title, 'Linie (km 1,0–3,0)');
      expect(plan.limit, (meters: null, seconds: null));
      expect(const RideGoal.distance(start: 1000, meters: 2000).describe(route), 'km 1,0–3,0 · 2,0 km');

      // 25 km gewünscht, aber nach 1 km ist die Strecke zu Ende.
      final short = const RideGoal.distance(start: 4000, meters: 25000);
      expect(short.describe(route), 'km 4,0–5,0 · 1,0 km');
      expect(short.plan(route).route.length, closeTo(route.length - 4000, 230));

      // Ab Start über die ganze Länge: die Strecke selbst.
      expect(const RideGoal.distance(meters: 25000).plan(route).route, same(route));
    });

    test('Startpunkt höchstens so spät, dass ein Teilstück bleibt; Distanz mindestens 500 m', () {
      final route = line(46);
      expect(RideGoal.latestStart(route), closeTo(route.length - 500, 0.01));
      expect(const RideGoal.distance(start: 99999, meters: 100).startOn(route), RideGoal.latestStart(route));
      final plan = const RideGoal.distance(start: 99999, meters: 100).plan(route);
      expect(plan.route.length, greaterThanOrEqualTo(IndoorRoute.minPartLength));
      expect(RideGoal.longest(route, 1000), closeTo(route.length - 1000, 0.01));
    });

    test('Rundkurs: beginnt am Startpunkt, mehr als eine Runde begrenzt die Distanz', () {
      final route = square();
      expect(route.isLoop, isTrue);
      final lap = route.length;
      // Start an der Nordostecke, 10 km = gut zwei Runden.
      final goal = const RideGoal.distance(start: 1112, meters: 10000);
      final plan = goal.plan(route);
      expect(plan.route.isLoop, isTrue);
      expect(plan.route.length, closeTo(lap, 1));
      expect(plan.route.points.first.latitude, closeTo(50.01, 0.0002));
      expect(plan.route.elevationGain, closeTo(route.elevationGain, 1));
      expect(plan.limit, (meters: 10000.0, seconds: null));
      expect(plan.route.title, 'Quadrat (10,0 km ab km 1,1)');
      expect(goal.describe(route), '10,0 km ab km 1,1 · 2,3 Runden');
      expect(RideGoal.longest(route, 1112), RideGoal.maxLoopMeters);

      // Kürzer als eine Runde: ein Teilstück ab dem Startpunkt, das am Ende aufhört.
      final shorter = const RideGoal.distance(start: 1112, meters: 2000).plan(route);
      expect(shorter.route.isLoop, isFalse);
      expect(shorter.route.length, closeTo(2000, 180));
      expect(shorter.limit, (meters: null, seconds: null));
      expect(shorter.route.title, 'Quadrat (2,0 km ab km 1,1)');
    });

    test('Zeit: Strecke ab dem Startpunkt, die Fahrt endet nach der Dauer', () {
      final route = line(46);
      final plan = const RideGoal.time(start: 1000, minutes: 45).plan(route);
      expect(plan.limit, (meters: null, seconds: 2700));
      expect(plan.route.title, 'Linie (45 min ab km 1,0)');
      expect(plan.route.length, closeTo(route.length - 1000, 120));
      expect(const RideGoal.time(minutes: 45).plan(route).route.title, 'Linie (45 min)');
      expect(const RideGoal.time(minutes: 45).describe(route), '45 min');
      // Grenzen: 5 bis 300 Minuten.
      expect(const RideGoal.time(minutes: 1).plan(route).limit.seconds, 300);
      expect(const RideGoal.time(minutes: 999).plan(route).limit.seconds, 18000);
      // Auf einem Rundkurs geht es in Runden weiter, bis die Zeit um ist.
      final loop = const RideGoal.time(start: 1112, minutes: 60).plan(square());
      expect(loop.route.isLoop, isTrue);
      expect(loop.limit, (meters: null, seconds: 3600));
    });

    test('Weiterfahren am Ziel: Strecke beginnt wie das Teilstück und geht bis zum Ende bzw. ohne Ende', () {
      final route = line(46); // ≈ 5 km
      expect(const RideGoal.whole().onward(route), isNull);

      // Kilometer: weiter bis zum Ende der Strecke, gleicher Anfang wie das Teilstück.
      const distance = RideGoal.distance(start: 1000, meters: 2000);
      final part = distance.plan(route).route;
      final onward = distance.onward(route)!;
      expect(onward.title, 'Linie (ab km 1,0)');
      expect(onward.points.first.latitude, part.points.first.latitude);
      expect(onward.length, closeTo(route.length - 1000, 120));
      for (final meters in [0.0, 800.0, 1600.0]) {
        expect(onward.at(meters).latitude, closeTo(part.at(meters).latitude, 1e-9), reason: '$meters m');
      }
      expect(onward.at(part.length + 100).finished, isFalse);
      // Bis zum Ende gewählt: danach kommt nichts mehr.
      expect(const RideGoal.distance(start: 4000, meters: 25000).onward(route), isNull);
      expect(const RideGoal.distance(meters: 25000).onward(route), isNull);

      // Zeit: dieselbe Strecke ohne Grenze; ab Start heißt sie wie die Strecke.
      final timed = const RideGoal.time(start: 1000, minutes: 45);
      expect(timed.onward(route)!.length, closeTo(timed.plan(route).route.length, 1e-9));
      expect(const RideGoal.time(minutes: 45).onward(route)!.title, 'Linie');

      // Rundkurs: weiter in Runden, auch nach einem Teilstück kürzer als eine Runde.
      final loop = square();
      const lap = RideGoal.distance(start: 1112, meters: 2000);
      final loopOnward = lap.onward(loop)!;
      expect(loopOnward.isLoop, isTrue);
      expect(loopOnward.points.first.latitude, lap.plan(loop).route.points.first.latitude);
      expect(loopOnward.at(loop.length * 3).finished, isFalse);
      expect(const RideGoal.time(minutes: 60).onward(loop)!.isLoop, isTrue);
    });

    test('anderer Startpunkt behält die Wahl', () {
      expect(const RideGoal.distance(meters: 25000).withStart(500), const RideGoal.distance(start: 500, meters: 25000));
      expect(const RideGoal.time(minutes: 60).withStart(500), const RideGoal.time(start: 500, minutes: 60));
      expect(const RideGoal.whole().withStart(500), const RideGoal.whole());
    });
  });
}
