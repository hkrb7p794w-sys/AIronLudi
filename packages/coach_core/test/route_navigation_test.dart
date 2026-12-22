// Sprachnavigation (neu in AIronLudi, keine Swift-Vorlage): Abbiegehinweise aus Valhalla oder der Form der Linie,
// Ansagen in Stufen.
import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

const start = GeoPoint(52.5, 13.4);

/// [legs] gerade Stücke: (Richtung in Grad, Meter), Punkte alle 10 m.
List<GeoPoint> path(List<(double bearing, double meters)> legs) {
  final points = [start];
  for (final (bearing, meters) in legs) {
    for (var at = 10.0; at <= meters; at += 10) {
      points.add(Geo.destination(points.last, bearing, 10));
    }
  }
  return points;
}

Map<String, Object?> maneuver(int type, double km, {String? street, int? exit}) => {
  'type': type,
  'length': km,
  'street_names': ?(street == null ? null : [street]),
  'roundabout_exit_count': ?exit,
};

void main() {
  group('Hinweise', () {
    test('Texte', () {
      expect(
        const RouteManeuver(type: ManeuverType.left, atMeters: 0, street: 'Hauptstraße').instruction,
        'Links abbiegen auf Hauptstraße',
      );
      expect(
        const RouteManeuver(type: ManeuverType.roundabout, atMeters: 0, roundaboutExit: 2).instruction,
        'Im Kreisverkehr die 2. Ausfahrt nehmen',
      );
      expect(ManeuverType.fromValhalla(15), ManeuverType.left);
      expect(ManeuverType.fromValhalla(23), ManeuverType.slightRight);
      expect(ManeuverType.fromValhalla(7), isNull);
    });

    test('Richtungsänderung', () {
      expect(NavigationMath.turnDegrees(350, 80), 90);
      expect(NavigationMath.turnDegrees(80, 350), -90);
      expect(ManeuverType.fromTurn(90), ManeuverType.right);
      expect(ManeuverType.fromTurn(-45), ManeuverType.slightLeft);
      expect(ManeuverType.fromTurn(-130), ManeuverType.sharpLeft);
      expect(ManeuverType.fromTurn(170), ManeuverType.uTurn);
      expect(ManeuverType.fromTurn(20), isNull);
    });

    test('Entfernungen zum Sprechen und Anzeigen', () {
      expect(NavigationMath.spokenDistance(387), '400 Metern');
      expect(NavigationMath.spokenDistance(118), '100 Metern');
      expect(NavigationMath.spokenDistance(43), '40 Metern');
      expect(NavigationMath.spokenDistance(1000), '1 Kilometer');
      expect(NavigationMath.spokenDistance(1540), '1,5 Kilometern');
      expect(NavigationMath.shownDistance(387), '390 m');
      expect(NavigationMath.shownDistance(1540), '1,5 km');
    });
  });

  group('Valhalla trace_route', () {
    test('Anfrage', () {
      final body = ValhallaDirectionsFormat.body([
        start,
        Geo.destination(start, 0, 500),
      ], discipline: RouteDiscipline.roadBike);
      expect(body['language'], 'de-DE');
      expect(body['costing'], 'bicycle');
      expect(body['shape_match'], 'map_snap');
    });

    test('Hinweise an der richtigen Stelle, Namenswechsel weggelassen', () {
      final maneuvers = ValhallaDirectionsFormat.parse({
        'trip': {
          'legs': [
            {
              'maneuvers': [
                maneuver(1, 0.2),
                maneuver(15, 0.3, street: 'Hauptstraße'),
                maneuver(7, 0.1),
                maneuver(26, 0.4, exit: 3),
                maneuver(4, 0),
              ],
            },
          ],
        },
      }, lengthMeters: 2000);
      expect(maneuvers.map((item) => item.type), [
        ManeuverType.depart,
        ManeuverType.left,
        ManeuverType.roundabout,
        ManeuverType.arrive,
      ]);
      // Längen auf 2000 m gestreckt (Faktor 2).
      expect(maneuvers[1].atMeters, closeTo(400, 0.1));
      expect(maneuvers[1].street, 'Hauptstraße');
      expect(maneuvers[2].atMeters, closeTo(1200, 0.1));
      expect(maneuvers[2].roundaboutExit, 3);
      expect(maneuvers.last.atMeters, closeTo(2000, 0.1));
    });

    test('Stücke zusammengesetzt: Start und Ziel nur einmal', () {
      const depart = RouteManeuver(type: ManeuverType.depart, atMeters: 0);
      const arrive = RouteManeuver(type: ManeuverType.arrive, atMeters: 10);
      const left = RouteManeuver(type: ManeuverType.left, atMeters: 5);
      final joined = ValhallaDirectionsFormat.joined([
        [depart, left, arrive],
        [depart, left, arrive],
      ]);
      expect(joined.map((item) => item.type), [
        ManeuverType.depart,
        ManeuverType.left,
        ManeuverType.left,
        ManeuverType.arrive,
      ]);
    });

    test('Fehler beim Map-Matching', () {
      expect(
        () => ValhallaDirectionsFormat.parse({'error_code': 444, 'error': 'x'}, lengthMeters: 1),
        throwsA(isA<NoRouteFound>()),
      );
    });
  });

  test('ohne Straßennetz: Knicke der Linie', () {
    // 300 m Nord, rechts nach Ost 300 m, leicht links nach Nordost 300 m.
    final directions = ManeuverDetector.fromGeometry(path([(0, 300), (90, 300), (45, 300)]));
    expect(directions.fromStreetData, isFalse);
    final turns = directions.maneuvers.where((item) => item.type.isAnnounced).toList();
    expect(turns.map((item) => item.type), [ManeuverType.right, ManeuverType.slightLeft]);
    expect(turns.first.atMeters, closeTo(300, 15));
    expect(turns.last.atMeters, closeTo(600, 15));
    expect(directions.maneuvers.last.type, ManeuverType.arrive);
  });

  group('TurnByTurn', () {
    final directions = RouteDirections(const [
      RouteManeuver(type: ManeuverType.depart, atMeters: 0),
      RouteManeuver(type: ManeuverType.straight, atMeters: 300),
      RouteManeuver(type: ManeuverType.left, atMeters: 1000, street: 'Waldweg'),
      RouteManeuver(type: ManeuverType.right, atMeters: 1040),
      RouteManeuver(type: ManeuverType.arrive, atMeters: 2000),
    ], fromStreetData: true);

    test('Rad: Ansagen bei 400, 120 und 25 m, je einmal, mit „danach“', () {
      final nav = TurnByTurn(directions, discipline: RouteDiscipline.roadBike);
      expect(nav.update(progressMeters: 0).speech, ['Navigation gestartet.']);
      final far = nav.update(progressMeters: 610);
      expect(far.speech, ['In 400 Metern links abbiegen auf Waldweg, danach rechts abbiegen.']);
      expect(far.next!.type, ManeuverType.left);
      expect(far.then!.type, ManeuverType.right);
      expect(nav.update(progressMeters: 650).speech, isEmpty);
      expect(nav.update(progressMeters: 890).speech, [
        'In 100 Metern links abbiegen auf Waldweg, danach rechts abbiegen.',
      ]);
      expect(nav.update(progressMeters: 980).speech, ['Jetzt links abbiegen auf Waldweg, danach rechts abbiegen.']);
      // Der rechte Knick 40 m danach: nur noch „Jetzt“ (die weiten Stufen liegen schon hinter uns).
      final right = nav.update(progressMeters: 1020);
      expect(right.next!.type, ManeuverType.right);
      expect(right.speech, ['Jetzt rechts abbiegen.']);
      expect(nav.update(progressMeters: 1500).next, isNull);
      expect(nav.update(progressMeters: 1990, arrived: true).speech, ['Du hast dein Ziel erreicht.']);
      expect(nav.update(progressMeters: 1995, arrived: true).speech, isEmpty);
    });

    test('zu Fuß später; abseits keine Hinweise, dafür eine Warnung', () {
      final nav = TurnByTurn(directions, discipline: RouteDiscipline.run)..update(progressMeters: 0);
      expect(nav.update(progressMeters: 700).speech, isEmpty);
      expect(nav.update(progressMeters: 860, offRoute: true).speech, ['Du hast die Route verlassen.']);
      expect(nav.update(progressMeters: 870, offRoute: true).speech, isEmpty);
      expect(nav.update(progressMeters: 880).speech, [
        'Zurück auf der Route.',
        'In 100 Metern links abbiegen auf Waldweg, danach rechts abbiegen.',
      ]);
    });
  });

  test('aus dem Straßennetz: leichte Knicke ohne Straßenname und Doppelte fallen weg', () {
    final announced = TurnByTurn.announced(
      const RouteDirections([
        RouteManeuver(type: ManeuverType.depart, atMeters: 0),
        RouteManeuver(type: ManeuverType.slightLeft, atMeters: 50),
        RouteManeuver(type: ManeuverType.slightRight, atMeters: 100, street: 'Ebertstraße'),
        RouteManeuver(type: ManeuverType.left, atMeters: 200),
        RouteManeuver(type: ManeuverType.left, atMeters: 210),
        RouteManeuver(type: ManeuverType.arrive, atMeters: 300),
      ], fromStreetData: true),
    );
    expect(announced.map((item) => item.atMeters), [100, 200]);
    // Aus der Linie geschätzt bleiben leichte Knicke (dort sind es echte Richtungswechsel ab 35°).
    expect(
      TurnByTurn.announced(
        const RouteDirections([RouteManeuver(type: ManeuverType.slightLeft, atMeters: 50)], fromStreetData: false),
      ).length,
      1,
    );
  });
}
