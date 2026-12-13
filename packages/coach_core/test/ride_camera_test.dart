import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

/// Gerade nach Osten (≈ 1 km), dann nach Norden (≈ 1 km).
IndoorRoute _corner({int perLeg = 50, bool loop = false}) {
  final points = <GeoPoint>[
    for (var index = 0; index <= perLeg; index++) GeoPoint(49.0, 11.0 + index * 0.0137 / perLeg, elevation: 400),
    for (var index = 1; index <= perLeg; index++)
      GeoPoint(49.0 + index * 0.009 / perLeg, 11.0137, elevation: 400 + index.toDouble()),
  ];
  if (loop) points.add(points.first);
  return IndoorRoute.fromPoints(points, title: 'Ecke');
}

void main() {
  group('RideCamera', () {
    test('Blick voraus: auf der Geraden nach Osten, vor der Kurve schon nach Nordosten', () {
      final route = _corner();
      final start = RideCamera.at(route, 0);
      expect(start.latitude, closeTo(49.0, 1e-9));
      expect(start.longitude, closeTo(11.0, 1e-9));
      expect(start.bearing, closeTo(90, 0.5));
      expect(start.lapDistance, 0);

      // 40 m vor der Ecke liegt der Blickpunkt schon 40 m im Norden: Richtung dazwischen.
      final corner = route.points[50].distance;
      final before = RideCamera.at(route, corner - 40);
      expect(before.bearing, greaterThan(10));
      expect(before.bearing, lessThan(80));

      final after = RideCamera.at(route, corner + 200);
      expect(after.bearing, anyOf(closeTo(0, 0.5), closeTo(360, 0.5)));
    });

    test('Im Ziel bleibt die letzte Richtung; auf der Runde geht der Blick über den Start hinaus', () {
      final route = _corner();
      final end = RideCamera.at(route, route.length);
      expect(end.bearing, anyOf(closeTo(0, 1), closeTo(360, 1)));
      expect(end.bearing, greaterThanOrEqualTo(0));
      expect(end.bearing, lessThan(360));

      final loop = _corner(loop: true);
      final lap = RideCamera.at(loop, loop.length + 10);
      expect(lap.lapDistance, closeTo(10, 0.5));
      expect(lap.bearing, closeTo(90, 1));
    });

    test('Drehen auf dem kürzeren Weg', () {
      expect(RideCamera.turn(350, 10, 0.5), closeTo(0, 1e-9));
      expect(RideCamera.turn(10, 350, 0.5), closeTo(0, 1e-9));
      expect(RideCamera.turn(0, 90, 0.5), closeTo(45, 1e-9));
      expect(RideCamera.turn(90, 270, 0), closeTo(90, 1e-9));
      expect(RideCamera.turn(90, 270, 1), closeTo(270, 1e-9));
      expect(RideCamera.turn(-30, 30, 0.5), closeTo(0, 1e-9));
      expect(RideCamera.normalized(-90), 270);
      expect(RideCamera.normalized(720), 0);
    });
  });
}
