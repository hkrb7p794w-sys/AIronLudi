// Routenplaner und Gebiete (neu in AIronLudi, keine Swift-Vorlage): Geometrie, Wegpunkte, Router-Formate, Planer mit
// Test-Router, Export (GPX, FIT-Kurs) und Erkundung je Benutzer.
import 'dart:convert';
import 'dart:math' as math;

import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

const berlin = GeoPoint(52.5200, 13.4050);
const hamburg = GeoPoint(53.5511, 9.9937);

/// Test-Router: läuft die Wegpunkte ab und tut so, als wäre das Wegenetz um [factor] länger als die Luftlinie.
final class FakeBackend implements RoutingBackend {
  FakeBackend({this.factor = 1.4, this.failFirst = 0, this.unavailable = false, this.hill = 0, this.engines});

  /// Router je Anfrage der Reihe nach (sonst „Test“), z. B. erst Valhalla, dann BRouter.
  final List<String>? engines;

  final double factor;
  int failFirst;
  final bool unavailable;

  /// Höhe = Breitengrad-Abweichung × [hill] (für Höhenmeter).
  final double hill;
  final List<List<GeoPoint>> calls = [];
  final List<RouteVariant> variants = [];
  final List<Set<RoutePreference>> preferences = [];
  int heightCalls = 0;

  @override
  Future<RoutedPath> route(
    List<GeoPoint> waypoints, {
    required RouteDiscipline discipline,
    required RouteVariant variant,
    double? elevationGain,
    double? distanceMeters,
    Set<RoutePreference> preferences = const {},
  }) async {
    calls.add(waypoints);
    this.preferences.add(preferences);
    variants.add(variant);
    if (unavailable) throw const RoutingUnavailable('Dienst gestört');
    // Wie Valhalla (FOSSGIS): mehr Wegpunkte lehnt der Server ab.
    if (waypoints.length > ValhallaFormat.maxLocations) throw const NoRouteFound('Exceeded max locations: 10');
    if (failFirst > 0) {
      failFirst--;
      throw const NoRouteFound('Punkt im See');
    }
    final points = <GeoPoint>[];
    for (var index = 1; index < waypoints.length; index++) {
      final a = waypoints[index - 1];
      final b = waypoints[index];
      for (var step = 0; step < 20; step++) {
        final t = step / 20;
        points.add(GeoPoint(a.latitude + (b.latitude - a.latitude) * t, a.longitude + (b.longitude - a.longitude) * t));
      }
    }
    points.add(waypoints.last);
    final engine = engines == null ? 'Test' : engines![math.min(calls.length - 1, engines!.length - 1)];
    return RoutedPath(points: points, distanceMeters: Geo.length(points) * factor, engine: engine);
  }

  @override
  Future<List<double?>> elevations(List<GeoPoint> points) async {
    heightCalls++;
    return [for (final point in points) 100 + (point.latitude - berlin.latitude).abs() * hill];
  }
}

/// Rundweg-Ausweich: Kreis um den Start, 8 % länger als angefragt.
final class FakeRoundTrips implements RoundTripSource {
  final List<double> lengths = [];

  @override
  Future<RoutedPath> roundTrip(
    GeoPoint start, {
    required RouteDiscipline discipline,
    required double lengthMeters,
    required int seed,
  }) async {
    lengths.add(lengthMeters);
    final radius = lengthMeters * 1.08 / (2 * math.pi);
    final center = Geo.destination(start, seed * 40.0 % 360, radius);
    final points = [
      for (var step = 0; step <= 72; step++) Geo.destination(center, (seed * 40.0 + 180 + step * 5) % 360, radius),
    ];
    return RoutedPath(points: points, distanceMeters: Geo.length(points), engine: 'openrouteservice');
  }
}

final class FakeFeatures implements RouteFeatureSource {
  FakeFeatures(this.points, {this.fails = false, this.water = const [], this.forest = const []});

  final List<GeoPoint> points;
  final List<List<GeoPoint>> water;
  final List<List<List<GeoPoint>>> forest;
  final bool fails;
  int requests = 0;

  @override
  Future<RouteFeatures> features(
    GeoPoint center,
    double radiusMeters,
    Set<RoutePreference> preferences, {
    RouteDiscipline discipline = RouteDiscipline.run,
  }) async {
    requests++;
    if (fails) throw const RoutingUnavailable('Overpass gestört');
    return RouteFeatures(points, water: water, forest: forest);
  }
}

/// Router, dessen Umwegfaktor mit der Größe der Runde wächst (nichtlinear wie echte Wegenetze).
final class CurvedBackend extends FakeBackend {
  double lastDistance = 0;

  @override
  Future<RoutedPath> route(
    List<GeoPoint> waypoints, {
    required RouteDiscipline discipline,
    required RouteVariant variant,
    double? elevationGain,
    double? distanceMeters,
    Set<RoutePreference> preferences = const {},
  }) async {
    final path = await super.route(waypoints, discipline: discipline, variant: variant);
    final straight = Geo.length(path.points);
    final factor = 1.2 + 0.4 * (straight / 20000).clamp(0, 1);
    lastDistance = straight * factor;
    return RoutedPath(points: path.points, distanceMeters: lastDistance, engine: 'Test');
  }
}

void main() {
  group('Geo', () {
    test('Abstand, Richtung und Zielpunkt', () {
      expect(Geo.distance(berlin, hamburg), closeTo(255000, 2000));
      expect(Geo.bearing(berlin, const GeoPoint(53.52, 13.405)), closeTo(0, 0.01));
      expect(Geo.bearing(berlin, const GeoPoint(52.52, 14.0)), closeTo(90, 0.5));
      final target = Geo.destination(berlin, 135, 5000);
      expect(Geo.distance(berlin, target), closeTo(5000, 1));
      expect(Geo.bearing(berlin, target), closeTo(135, 0.1));
    });

    test('Polylinie wie Google (Genauigkeit 5) und Valhalla (6)', () {
      final decoded = Geo.decodePolyline('_p~iF~ps|U_ulLnnqC_mqNvxq`@', precision: 5);
      expect(decoded.map((point) => [point.latitude, point.longitude]), [
        [38.5, -120.2],
        [40.7, -120.95],
        [43.252, -126.453],
      ]);
      expect(Geo.encodePolyline(decoded, precision: 5), '_p~iF~ps|U_ulLnnqC_mqNvxq`@');
      final line = [berlin, const GeoPoint(52.523456, 13.401234), hamburg];
      final round = Geo.decodePolyline(Geo.encodePolyline(line));
      for (final (index, point) in round.indexed) {
        expect(point.latitude, closeTo(line[index].latitude, 1e-6));
        expect(point.longitude, closeTo(line[index].longitude, 1e-6));
      }
    });

    test('Fläche, Punkt im Polygon, Vereinfachung', () {
      final north = Geo.destination(berlin, 0, 1000);
      final northEast = Geo.destination(north, 90, 1000);
      final east = Geo.destination(berlin, 90, 1000);
      final square = [berlin, north, northEast, east];
      expect(Geo.area(square), closeTo(1e6, 1e4));
      expect(Geo.contains(square, Geo.destination(Geo.destination(berlin, 0, 500), 90, 500)), isTrue);
      expect(Geo.contains(square, Geo.destination(berlin, 180, 200)), isFalse);
      // Fast gerade Linie mit 2 m Ausschlag: auf Anfang und Ende vereinfacht.
      final straight = [
        for (var index = 0; index <= 10; index++)
          Geo.destination(Geo.destination(berlin, 90, index * 100.0), 0, index.isEven ? 0 : 2),
      ];
      expect(Geo.simplify(straight, 5), [straight.first, straight.last]);
      expect(Geo.simplify(straight, 1).length, straight.length);
      expect(Geo.thin(straight, 3), [straight.first, straight[5], straight.last]);
    });

    test('Punkt als JSON', () {
      const point = GeoPoint(52.1234567, 13.7654321, elevation: 34.56);
      expect(point.toJson(), [52.123457, 13.765432, 34.6]);
      expect(GeoPoint.fromJson([52.1, 13.2]), const GeoPoint(52.1, 13.2));
      expect(GeoPoint.fromJson([95, 13]), isNull);
      expect(GeoPoint.fromJson('x'), isNull);
    });
  });

  group('Vorgaben und Wegpunkte', () {
    RouteRequest loop({double distance = 10000, double? gain}) => RouteRequest(
      discipline: RouteDiscipline.run,
      shape: RouteShape.loop,
      start: berlin,
      distanceMeters: distance,
      elevationGainMeters: gain,
    );

    test('Prüfung der Eingaben', () {
      expect(loop().problem, isNull);
      expect(loop(distance: 500).problem, contains('mindestens 1 km'));
      expect(loop(distance: 70000).problem, contains('Höchstens 60 km'));
      expect(
        const RouteRequest(
          discipline: RouteDiscipline.roadBike,
          shape: RouteShape.toDestination,
          start: berlin,
          distanceMeters: 40000,
        ).problem,
        contains('Zielpunkt'),
      );
      expect(
        const RouteRequest(
          discipline: RouteDiscipline.gravel,
          shape: RouteShape.direction,
          start: berlin,
          distanceMeters: 40000,
        ).problem,
        contains('Himmelsrichtung'),
      );
      expect(loop().withinTolerance(10240), isTrue);
      expect(loop().withinTolerance(10300), isFalse);
      expect(
        RouteRequest.fromJson(jsonDecode(jsonEncode(loop(gain: 200).toJson())))!.toJson(),
        loop(gain: 200).toJson(),
      );
    });

    test('Rundweg beginnt und endet am Start und hat etwa die geplante Größe', () {
      final points = RouteWaypointPlanner.loop(start: berlin, geometricLength: 8000, bearingDegrees: 45, seed: 3);
      expect(points.length, 5);
      expect(points.first, berlin);
      expect(points.last, berlin);
      expect(Geo.length(points), inInclusiveRange(8000 * 0.75, 8000 * 1.15));
      // Gleicher Startwert: gleiche Punkte (Neu würfeln nur mit neuem Startwert).
      expect(RouteWaypointPlanner.loop(start: berlin, geometricLength: 8000, bearingDegrees: 45, seed: 3), points);
    });

    test('Zum Ziel: direkt, wenn weit genug; sonst Umweg auf der gewählten Seite', () {
      final destination = Geo.destination(berlin, 90, 5000);
      expect(RouteWaypointPlanner.toDestination(start: berlin, destination: destination, geometricLength: 4000), [
        berlin,
        destination,
      ]);
      final detour = RouteWaypointPlanner.toDestination(start: berlin, destination: destination, geometricLength: 8000);
      expect(detour.length, 3);
      expect(Geo.length(detour), closeTo(8000, 50));
      // Rechts von Ost = Süden.
      expect(detour[1].latitude, lessThan(berlin.latitude));
      final left = RouteWaypointPlanner.toDestination(
        start: berlin,
        destination: destination,
        geometricLength: 8000,
        side: -1,
      );
      expect(left[1].latitude, greaterThan(berlin.latitude));
    });

    test('Richtung: Endpunkt liegt in der gewählten Himmelsrichtung', () {
      final points = RouteWaypointPlanner.direction(start: berlin, geometricLength: 6000, bearingDegrees: 270);
      expect(Geo.distance(berlin, points.last), closeTo(6000, 1));
      expect(Geo.bearing(berlin, points.last), closeTo(270, 0.5));
      expect(CompassDirection.nearest(100), CompassDirection.east);
      expect(CompassDirection.nearest(350), CompassDirection.north);
    });

    test('Varianten zeigen in verschiedene Richtungen', () {
      final bearings = {
        for (final variant in RouteVariant.values) RouteWaypointPlanner.bearingFor(seed: 7, variant: variant).round(),
      };
      expect(bearings.length, 3);
      expect(RouteWaypointPlanner.bearingFor(seed: 7, variant: RouteVariant.balanced, preferred: 90), 90);
      expect(
        RouteWaypointPlanner.rescale(geometricLength: 8000, routedMeters: 12000, targetMeters: 10000),
        closeTo(6666.7, 0.1),
      );
      expect(RouteWaypointPlanner.rescale(geometricLength: 8000, routedMeters: 100, targetMeters: 10000), 20000);
    });
  });

  group('Höhe, Dauer, Bewertung', () {
    test('Anstieg mit Rauschschwelle', () {
      List<GeoPoint> line(List<double> heights, {double spacing = 100}) => [
        for (final (index, height) in heights.indexed)
          Geo.destination(berlin, 90, index * spacing).withElevation(height),
      ];
      // Punkte weiter auseinander als das Glättungsfenster: nur die Schwelle wirkt.
      final stats = RouteStats.of(line([100, 101, 102, 101, 110, 120, 118, 119, 100], spacing: 400));
      expect(stats.ascentMeters, 20);
      expect(stats.descentMeters, 20);
      expect(stats.minElevation, 100);
      expect(stats.maxElevation, 120);
      expect(stats.distanceMeters, closeTo(3200, 2));
      // Rauschen des Geländemodells (±4 m alle 20 m) auf flacher Strecke: kaum Höhenmeter.
      final noisy = line([for (var index = 0; index < 250; index++) 40 + (index.isEven ? 4.0 : -4.0)], spacing: 20);
      expect(RouteStats.of(noisy).ascentMeters, lessThan(5));
      // Echter Anstieg (100 m auf 2 km) bleibt erhalten.
      final climb = line([for (var index = 0; index <= 100; index++) 50 + index.toDouble()], spacing: 20);
      expect(RouteStats.of(climb).ascentMeters, closeTo(100, 12));
      expect(RouteStats.of([berlin, hamburg]).hasElevation, isFalse);
      final profile = RouteStats.profile(line(List.filled(300, 50)), samples: 50);
      expect(profile.length, lessThanOrEqualTo(51));
      expect(profile.last.kilometers, closeTo(29.9, 0.01));
    });

    test('Dauer: Laufen mit Steigungszuschlag, Rad nach Geschwindigkeit', () {
      expect(
        RouteDuration.estimate(discipline: RouteDiscipline.run, distanceMeters: 10000, ascentMeters: 0),
        const Duration(minutes: 60),
      );
      // 4:00 Schwelle → 5:00 locker; 100 hm ≙ 800 m.
      expect(
        RouteDuration.estimate(
          discipline: RouteDiscipline.run,
          distanceMeters: 10000,
          ascentMeters: 100,
          runThresholdPace: 240,
        ),
        const Duration(seconds: 3240),
      );
      expect(
        RouteDuration.estimate(discipline: RouteDiscipline.roadBike, distanceMeters: 50000, ascentMeters: 0),
        const Duration(hours: 2),
      );
      expect(
        RouteDuration.estimate(discipline: RouteDiscipline.gravel, distanceMeters: 19000, ascentMeters: 550),
        const Duration(minutes: 90),
      );
    });

    test('Hin und zurück zählt als Doppelung, eine Runde nicht', () {
      final out = [for (var index = 0; index <= 40; index++) Geo.destination(berlin, 0, index * 50.0)];
      final outAndBack = [...out, ...out.reversed.skip(1)];
      expect(RouteScore.overlap(outAndBack), greaterThan(0.35));
      final ring = [
        for (var angle = 0; angle <= 360; angle += 5)
          Geo.destination(Geo.destination(berlin, 0, 1000), angle + 180.0, 1000),
      ];
      expect(RouteScore.overlap(ring), lessThan(0.05));
    });

    test('Bewertung: Toleranz, Höhenvorgabe, Höhenmeter-Fokus', () {
      const request = RouteRequest(
        discipline: RouteDiscipline.run,
        shape: RouteShape.loop,
        start: berlin,
        distanceMeters: 10000,
        elevationGainMeters: 200,
      );
      RouteStats stats(double distance, double ascent) => RouteStats(
        distanceMeters: distance,
        ascentMeters: ascent,
        descentMeters: ascent,
        minElevation: 0,
        maxElevation: 1,
      );
      double score(double distance, double ascent, {RouteVariant variant = RouteVariant.balanced}) =>
          RouteScore.of(request: request, variant: variant, stats: stats(distance, ascent), overlap: 0);
      expect(score(10200, 200), lessThan(score(11500, 200)));
      expect(score(10000, 190), lessThan(score(10000, 60)));
      expect(score(10000, 60, variant: RouteVariant.hilly), greaterThan(score(10000, 60)));
    });
  });

  group('Router-Formate', () {
    test('Valhalla: Anfrage je Disziplin und Variante', () {
      final body = ValhallaFormat.routeBody(
        [berlin, const GeoPoint(52.53, 13.41), berlin],
        discipline: RouteDiscipline.roadBike,
        variant: RouteVariant.green,
      );
      expect(body['costing'], 'bicycle');
      final locations = body['locations']! as List<Object?>;
      expect([for (final location in locations) (location! as Map)['type']], ['break', 'through', 'break']);
      final options = (body['costing_options']! as Map)['bicycle'] as Map;
      expect(options['bicycle_type'], 'Road');
      expect(options['use_roads'], 0.1);
      expect(ValhallaFormat.costing(RouteDiscipline.run, RouteVariant.balanced).costing, 'pedestrian');
      expect(ValhallaFormat.costing(RouteDiscipline.gravel, RouteVariant.balanced).options['bicycle_type'], 'Cross');
      // Flache Vorgabe (50 hm auf 20 km): Hügel meiden, auch beim Höhenmeter-Fokus.
      final flat = ValhallaFormat.costing(
        RouteDiscipline.run,
        RouteVariant.hilly,
        elevationGain: 50,
        distanceMeters: 20000,
      );
      expect(flat.options['use_hills'], closeTo(0.125, 1e-9));
      expect(ValhallaFormat.costing(RouteDiscipline.run, RouteVariant.hilly).options['use_hills'], 1.0);
    });

    test('Valhalla: Antwort, Fehler und Höhen', () {
      final line = [berlin, const GeoPoint(52.53, 13.41), const GeoPoint(52.54, 13.42)];
      final path = ValhallaFormat.parseRoute({
        'trip': {
          'legs': [
            {'shape': Geo.encodePolyline(line.sublist(0, 2))},
            {'shape': Geo.encodePolyline(line.sublist(1))},
          ],
          'summary': {'length': 2.5},
        },
      });
      expect(path.points.length, 3);
      expect(path.distanceMeters, 2500);
      expect(path.hasElevation, isFalse);
      expect(
        () => ValhallaFormat.parseRoute({'error_code': 442, 'error': 'No path could be found for input'}),
        throwsA(isA<NoRouteFound>()),
      );
      expect(() => ValhallaFormat.parseRoute({'error_code': 503, 'error': 'busy'}), throwsA(isA<RoutingUnavailable>()));
      expect(() => ValhallaFormat.parseRoute('kaputt'), throwsA(isA<RoutingUnavailable>()));
      expect(ValhallaFormat.heightBody(line)['encoded_polyline'], Geo.encodePolyline(line));
      expect(
        ValhallaFormat.parseHeight({
          'height': [34, 35.5, -32768],
        }, 3),
        [34, 35.5, null],
      );
      expect(
        () => ValhallaFormat.parseHeight({
          'height': [1],
        }, 3),
        throwsA(isA<RoutingUnavailable>()),
      );
    });

    test('BRouter: Anfrage, GeoJSON mit Höhe, Klartext-Fehler', () {
      final uri = BRouterFormat.uri(
        [berlin, hamburg],
        discipline: RouteDiscipline.gravel,
        variant: RouteVariant.balanced,
      );
      expect(uri.host, 'brouter.de');
      expect(uri.queryParameters['lonlats'], '13.405000,52.520000|9.993700,53.551100');
      expect(uri.queryParameters['profile'], 'gravel');
      final path = BRouterFormat.parse(
        jsonEncode({
          'type': 'FeatureCollection',
          'features': [
            {
              'type': 'Feature',
              'properties': {'track-length': '1234', 'filtered ascend': '12'},
              'geometry': {
                'type': 'LineString',
                'coordinates': [
                  [13.405, 52.52, 34.0],
                  [13.41, 52.53, 41.5],
                ],
              },
            },
          ],
        }),
      );
      expect(path.distanceMeters, 1234);
      expect(path.hasElevation, isTrue);
      expect(path.points.last.elevation, 41.5);
      expect(() => BRouterFormat.parse('target island detected for section 0'), throwsA(isA<NoRouteFound>()));
    });
  });

  group('Planer', () {
    var counter = 0;
    RoutePlanner planner(RoutingBackend backend) =>
        RoutePlanner(backend, newID: () => 'id${counter++}', now: () => DateTime.utc(2026, 11, 21, 8));

    test('Natur-Wunsch: Valhalla-Antwort (BRouter gebremst) beendet die Suche nicht, BRouter-Route gewinnt', () async {
      const request = RouteRequest(
        discipline: RouteDiscipline.run,
        shape: RouteShape.loop,
        start: berlin,
        distanceMeters: 10000,
        preferences: {RoutePreference.nature},
      );
      const valhalla = ValhallaFormat.engineName;
      final mixed = FakeBackend(engines: [valhalla, BRouterFormat.engineName]);
      final routes = await planner(mixed).generate(request, username: 'anna', variants: [RouteVariant.balanced]);
      expect(routes.single.engine, BRouterFormat.engineName);
      // Nur Valhalla erreichbar: nach höchstens drei Versuchen genügt die passende Länge.
      final only = FakeBackend(engines: [valhalla]);
      final fallback = await planner(only).generate(request, username: 'anna', variants: [RouteVariant.balanced]);
      expect(fallback.single.engine, valhalla);
      expect(only.calls.length, lessThanOrEqualTo(RoutePlanner.maxAttempts));
    });

    test('Rundweg: drei Varianten in der Toleranz, mit Höhen und Benutzer', () async {
      final backend = FakeBackend(hill: 3000);
      const request = RouteRequest(
        discipline: RouteDiscipline.run,
        shape: RouteShape.loop,
        start: berlin,
        distanceMeters: 10000,
      );
      final routes = await planner(backend).generate(request, username: 'anna', seed: 4);
      expect(routes.length, 3);
      expect(routes.map((route) => route.variant), RouteVariant.values);
      for (final route in routes) {
        expect(route.username, 'anna');
        expect(route.points.first.latitude, closeTo(berlin.latitude, 1e-6));
        expect(route.stats.hasElevation, isTrue);
        // Gespeicherte Linie ist die geroutete (ohne Umwegfaktor des Test-Routers); der Router meldet 10 km ± 7 %.
        expect(route.stats.distanceMeters * 1.4, inInclusiveRange(9750, 10250));
      }
      // Höchstens sechs Router-Anfragen je Variante.
      expect(backend.calls.length, lessThanOrEqualTo(18));
      // Gleicher Startwert: gleiche Wegpunkte.
      final again = FakeBackend(hill: 3000);
      await planner(again).generate(request, username: 'anna', seed: 4);
      expect(again.calls.first, backend.calls.first);
      // Neu würfeln: andere Wegpunkte.
      final other = FakeBackend(hill: 3000);
      await planner(other).generate(request, username: 'anna', seed: 5);
      expect(other.calls.first, isNot(backend.calls.first));
    });

    test('Vorschläge kommen einzeln, sobald sie fertig sind', () async {
      final seen = <RouteVariant>[];
      final routes = await planner(FakeBackend()).generate(
        const RouteRequest(
          discipline: RouteDiscipline.run,
          shape: RouteShape.loop,
          start: berlin,
          distanceMeters: 8000,
        ),
        username: 'anna',
        onRoute: (route) => seen.add(route.variant),
      );
      expect(seen, RouteVariant.values);
      expect(routes.map((route) => route.variant), seen);
    });

    test('Kein Weg am Wegpunkt: gedreht neu versucht', () async {
      final backend = FakeBackend(failFirst: 1);
      final routes = await planner(backend).generate(
        const RouteRequest(
          discipline: RouteDiscipline.gravel,
          shape: RouteShape.loop,
          start: berlin,
          distanceMeters: 30000,
        ),
        username: 'ben',
        variants: const [RouteVariant.balanced],
      );
      expect(routes.single.variant, RouteVariant.balanced);
      expect(backend.calls.length, greaterThanOrEqualTo(2));
    });

    test('Zum Ziel, das schon weiter liegt: direkte Strecke, keine Schleifen', () async {
      final destination = Geo.destination(berlin, 90, 9000);
      final backend = FakeBackend();
      final routes = await planner(backend).generate(
        RouteRequest(
          discipline: RouteDiscipline.roadBike,
          shape: RouteShape.toDestination,
          start: berlin,
          destination: destination,
          distanceMeters: 5000,
        ),
        username: 'anna',
        variants: const [RouteVariant.balanced],
      );
      expect(backend.calls.single, [berlin, destination]);
      expect(routes.single.points.last.longitude, closeTo(destination.longitude, 1e-6));
    });

    test('Zum Ziel mit Wunschdistanz: Umweg bis in die Toleranz', () async {
      final destination = Geo.destination(berlin, 90, 3000);
      final backend = FakeBackend(factor: 1.0);
      await planner(backend).generate(
        RouteRequest(
          discipline: RouteDiscipline.run,
          shape: RouteShape.toDestination,
          start: berlin,
          destination: destination,
          distanceMeters: 8000,
        ),
        username: 'anna',
        variants: const [RouteVariant.balanced],
      );
      expect(backend.calls.last.length, 3);
      expect(Geo.length(backend.calls.last), closeTo(8000, 8000 * RouteRequest.tolerance));
    });

    test('Dienst gestört: Fehler wird gemeldet', () async {
      expect(
        planner(FakeBackend(unavailable: true)).generate(
          const RouteRequest(
            discipline: RouteDiscipline.run,
            shape: RouteShape.loop,
            start: berlin,
            distanceMeters: 5000,
          ),
          username: 'anna',
        ),
        throwsA(isA<RoutingUnavailable>()),
      );
      expect(
        planner(FakeBackend()).generate(
          const RouteRequest(
            discipline: RouteDiscipline.run,
            shape: RouteShape.loop,
            start: berlin,
            distanceMeters: 50,
          ),
          username: 'anna',
        ),
        throwsArgumentError,
      );
    });

    test('Höhen werden über die Strecke interpoliert', () {
      final points = [for (var index = 0; index < 5; index++) Geo.destination(berlin, 90, index * 100.0)];
      final filled = ElevationFill.interpolate(points, [0, 4], [100, 140]);
      expect([for (final point in filled) point.elevation!.round()], [100, 110, 120, 130, 140]);
      expect(ElevationFill.interpolate(points, [0, 2, 4], [10, null, 30])[1].elevation, closeTo(15, 0.01));
    });
  });

  group('Gespeicherte Routen und Export', () {
    PlannedRoute route({String username = 'anna'}) => PlannedRoute(
      id: 'r1',
      username: username,
      name: 'Rundweg 5,0 km · Grün & <verkehrsarm>',
      request: const RouteRequest(
        discipline: RouteDiscipline.roadBike,
        shape: RouteShape.loop,
        start: berlin,
        distanceMeters: 5000,
      ),
      variant: RouteVariant.green,
      points: [
        for (var index = 0; index <= 10; index++)
          Geo.destination(berlin, 0, index * 250.0).withElevation(40 + index * 2.0),
      ],
      engine: ValhallaFormat.engineName,
      createdAt: DateTime.utc(2026, 11, 21, 8),
      plannedDay: CalendarDay(2026, 11, 22),
      slotID: 'slot-1',
      slotTitle: 'Lockere Ausfahrt',
    );

    test('JSON hin und zurück; fremde Routen werden nicht geladen', () {
      final original = route();
      final json = jsonDecode(jsonEncode(original.toJson()));
      final restored = PlannedRoute.fromJson(json, username: 'anna')!;
      expect(restored.toJson(), original.toJson());
      expect(restored.stats.ascentMeters, 20);
      expect(restored.plannedDay, CalendarDay(2026, 11, 22));
      expect(PlannedRoute.fromJson(json, username: 'ben'), isNull);
    });

    test('Ablage je Benutzer', () {
      final library = RouteLibrary(username: 'anna')..save(route());
      expect(() => library.save(route(username: 'ben')), throwsStateError);
      expect(library.plannedOn(CalendarDay(2026, 11, 22)).single.id, 'r1');
      final json = jsonDecode(jsonEncode(library.toJson()));
      expect(RouteLibrary.fromJson(json, username: 'anna')!.routes.single.id, 'r1');
      expect(RouteLibrary.fromJson(json, username: 'ben'), isNull);
      library.delete('r1');
      expect(library.routes, isEmpty);
    });

    test('GPX mit Höhe und maskiertem Namen', () {
      final xml = GpxExport.xml(route());
      expect(RegExp('<trkpt ').allMatches(xml).length, 11);
      expect(xml, contains('<ele>60.0</ele>'));
      expect(xml, contains('Grün &amp; &lt;verkehrsarm&gt;'));
      expect(xml, contains('<type>cycling</type>'));
      expect(GpxExport.fileName(route()), 'route-2026-11-21-rundweg-5-0-km-gruen-verkehrsarm.gpx');
    });

    test('FIT-Kurs lässt sich wieder lesen', () {
      final bytes = FitCourseFile.bytes(route(), created: DateTime.utc(2026, 11, 21, 8));
      final fit = FitDecoder.decode(bytes);
      expect(fit.records.length, 11);
      expect(fit.records.first.latitude, closeTo(berlin.latitude, 1e-6));
      expect(fit.records.first.longitude, closeTo(berlin.longitude, 1e-6));
      expect(fit.records.last.distance, closeTo(2500, 1));
      expect(fit.records.last.altitude, closeTo(60, 0.2));
      expect(fit.laps.single.distanceMeters, closeTo(2500, 1));
      // Westlich von Greenwich: negative Koordinaten (Zweierkomplement).
      expect(FitCourseFile.semicircles(-1), -11930465);
    });
  });

  group('Gebiete', () {
    List<GeoPoint> ring(double radius) => [
      for (var angle = 0; angle <= 360; angle += 5)
        Geo.destination(Geo.destination(berlin, 0, radius), angle + 180.0, radius),
    ];

    test('Kacheln: Schlüssel und Lage', () {
      final tile = ExplorationTile.at(berlin);
      expect(ExplorationTile.fromKey(tile.key), tile);
      expect(berlin.latitude, inInclusiveRange(tile.south, tile.north));
      expect(berlin.longitude, inInclusiveRange(tile.west, tile.east));
      // Zoom 17 in Berlin: etwa 186 m Kantenlänge.
      expect(math.sqrt(tile.areaSquareMeters), closeTo(186, 5));
    });

    test('Geschlossene Runde erobert die Fläche, hin und zurück nicht', () {
      final loop = ring(1000);
      expect(ExplorationRules.isClosed(loop), isTrue);
      expect(Geo.area(ExplorationRules.polygon(loop)!), closeTo(math.pi * 1e6, 0.05 * math.pi * 1e6));
      final out = [for (var index = 0; index <= 40; index++) Geo.destination(berlin, 0, index * 50.0)];
      expect(ExplorationRules.polygon([...out, ...out.reversed]), isNull);
      expect(ExplorationRules.polygon(out), isNull);
    });

    test('Stand je Benutzer: Kacheln, Gebiete, jede Quelle nur einmal', () {
      final state = ExplorationState(username: 'anna');
      final gain = state.add(
        ExplorationTrack(sourceID: 'a1', name: 'Runde', day: CalendarDay(2026, 11, 20), points: ring(1000)),
      );
      expect(gain.territory, isNotNull);
      expect(gain.newTiles, greaterThan(20));
      expect(gain.newCapturedTiles, greaterThan(60));
      expect(state.capturedSquareKilometers, closeTo(math.pi, 0.6));
      expect(state.largestCluster, state.tileCount);
      expect(
        state
            .add(ExplorationTrack(sourceID: 'a1', name: 'Runde', day: CalendarDay(2026, 11, 20), points: ring(1000)))
            .isEmpty,
        isTrue,
      );
      final second = state.add(
        ExplorationTrack(sourceID: 'a2', name: 'Runde', day: CalendarDay(2026, 11, 21), points: ring(1000)),
      );
      expect(second.newTiles, 0);
      expect(second.newCapturedTiles, 0);
      expect(state.visits.values.every((count) => count >= 2), isTrue);
      final json = jsonDecode(jsonEncode(state.toJson()));
      final restored = ExplorationState.fromJson(json, username: 'anna')!;
      expect(restored.tileCount, state.tileCount);
      expect(restored.captured, state.captured);
      expect(restored.territories.length, 2);
      expect(restored.processed, {'a1', 'a2'});
      expect(ExplorationState.fromJson(json, username: 'ben'), isNull);
    });
  });

  group('Wegarten, Pfeile, Zeichnen', () {
    test('Auswahl: Natur und Asphalt schließen sich aus, leer ist der Mix', () {
      var selection = <RoutePreference>{};
      expect(RoutePreference.describe(selection), 'Ausgewogener Mix');
      selection = RoutePreference.toggle(selection, RoutePreference.nature);
      selection = RoutePreference.toggle(selection, RoutePreference.water);
      expect(selection, {RoutePreference.nature, RoutePreference.water});
      selection = RoutePreference.toggle(selection, RoutePreference.paved);
      expect(selection, {RoutePreference.water, RoutePreference.paved});
      expect(RoutePreference.describe(selection), 'Am Wasser + Straße & Asphalt');
      selection = RoutePreference.toggle(selection, RoutePreference.water);
      expect(selection, {RoutePreference.paved});
      const request = RouteRequest(
        discipline: RouteDiscipline.run,
        shape: RouteShape.loop,
        start: berlin,
        distanceMeters: 8000,
        preferences: {RoutePreference.water, RoutePreference.nature},
      );
      final restored = RouteRequest.fromJson(jsonDecode(jsonEncode(request.toJson())))!;
      expect(restored.preferences, request.preferences);
      expect(RouteShape.generated, isNot(contains(RouteShape.drawn)));
    });

    test('Router-Gewichtung je Wegart', () {
      final nature = ValhallaFormat.costing(
        RouteDiscipline.run,
        RouteVariant.balanced,
        preferences: {RoutePreference.nature},
      ).options;
      expect(nature['use_tracks'], 1.0);
      expect(nature['sidewalk_factor'], greaterThan(1));
      final paved = ValhallaFormat.costing(
        RouteDiscipline.run,
        RouteVariant.green,
        preferences: {RoutePreference.paved},
      ).options;
      expect(paved['use_tracks'], 0.0);
      final gravelNature = ValhallaFormat.costing(
        RouteDiscipline.gravel,
        RouteVariant.balanced,
        preferences: {RoutePreference.nature},
      ).options;
      expect(gravelNature['bicycle_type'], 'Mountain');
      expect(gravelNature['use_roads'], 0.0);
      final roadPaved = ValhallaFormat.costing(
        RouteDiscipline.roadBike,
        RouteVariant.green,
        preferences: {RoutePreference.paved},
      ).options;
      expect(roadPaved['avoid_bad_surfaces'], 1.0);
      expect(
        BRouterFormat.profile(RouteDiscipline.gravel, RouteVariant.balanced, preferences: {RoutePreference.nature}),
        'trekking-noferries',
      );
      expect(BRouterFormat.profile(RouteDiscipline.gravel, RouteVariant.balanced), 'gravel');
      expect(
        BRouterFormat.profile(RouteDiscipline.roadBike, RouteVariant.balanced, preferences: {RoutePreference.water}),
        'fastbike-lowtraffic',
      );
    });

    test('BRouter mit Natur-Bewertung: Wald, Wasser, Verkehr je nach Wunsch und Variante', () {
      expect(BRouterFormat.prefersNature(RouteVariant.balanced, const {}), isFalse);
      expect(BRouterFormat.prefersNature(RouteVariant.balanced, {RoutePreference.water}), isTrue);
      expect(BRouterFormat.prefersNature(RouteVariant.green, const {}), isTrue);
      expect(BRouterFormat.prefersNature(RouteVariant.green, {RoutePreference.paved}), isFalse);
      // Asphalt und Wasser zusammen: am Wasser, aber auf Rennrad-Profil.
      expect(
        BRouterFormat.prefersNature(RouteVariant.balanced, {RoutePreference.paved, RoutePreference.water}),
        isTrue,
      );
      expect(BRouterFormat.profileOptions(RouteDiscipline.run, RouteVariant.balanced), isEmpty);
      expect(
        BRouterFormat.profileOptions(RouteDiscipline.run, RouteVariant.balanced, preferences: {RoutePreference.water}),
        {'consider_river': '1', 'consider_noise': '1', 'path_preference': '2'},
      );
      expect(BRouterFormat.profileOptions(RouteDiscipline.roadBike, RouteVariant.green), {
        'consider_forest': '1',
        'consider_river': '1',
        'consider_noise': '1',
        'consider_traffic': '1',
        'allow_ferries': '0',
      });
      expect(
        BRouterFormat.profileOptions(RouteDiscipline.walk, RouteVariant.hilly, preferences: {RoutePreference.nature}),
        {'consider_forest': '1', 'consider_noise': '1', 'path_preference': '2', 'consider_elevation': '0'},
      );
      final uri = BRouterFormat.uri(
        [berlin, hamburg],
        discipline: RouteDiscipline.run,
        variant: RouteVariant.balanced,
        preferences: {RoutePreference.nature},
      );
      expect(uri.queryParameters['profile'], 'hiking-mountain');
      expect(uri.queryParameters['profile:consider_forest'], '1');
      expect(
        BRouterFormat.profile(RouteDiscipline.run, RouteVariant.balanced, preferences: {RoutePreference.paved}),
        'shortest',
      );
      expect(BRouterFormat.isBusy(403, ''), isTrue);
      expect(BRouterFormat.isBusy(400, 'operation killed by thread-priority-watchdog after 0 seconds'), isTrue);
      expect(BRouterFormat.isBusy(400, 'target island detected for section 0'), isFalse);
    });

    test('Overpass: Abfrage für Wasser und Natur, Antwort mit Punkten und Gewässerlinien', () {
      final query = OverpassFormat.query(berlin, 3000, {RoutePreference.water, RoutePreference.nature});
      expect(query, startsWith('[out:json]'));
      expect(query, contains('waterway'));
      expect(query, contains('around:3000,52.52000,13.40500'));
      expect(query, contains('leisure'));
      // Am Wasser: Seen und breite Flüsse auch als Multipolygon, ohne Teiche und Becken.
      expect(query, contains('relation["natural"="water"]'));
      expect(query, contains('way(r.wr)'));
      expect(query, contains('["water"!~"^(pond|basin|'));
      // Erster Schritt am Wasser: nur die Gewässer als Linien; die Wege daneben holt der zweite Schritt. Der Abstand
      // zu einer Menge von Wegen (`around.w`) ist auf den Servern zu langsam (Abbruch nach über 90 s).
      expect(query, isNot(contains('around.w')));
      // Knoten auf den Wegen statt Mittelpunkt des Rechtecks (der läge bei Flussbiegungen im Wasser); ohne `qt`, sonst
      // schnitte die Höchstzahl eine Ecke des Gebiets ab. Gewässer als Linien.
      expect(query, contains('(.n0;);out skel 16000;.f out geom;.w out geom;'));
      expect(OverpassFormat.query(berlin, 3000, {RoutePreference.water}), endsWith('(.wa;.wm;)->.w;.w out geom;'));
      expect(query, isNot(contains('out center')));
      expect(query, isNot(contains(' qt')));
      expect(OverpassFormat.query(berlin, 3000, {RoutePreference.nature}), isNot(contains('.w out')));
      expect(query, contains('relation["landuse"="forest"]'));
      expect(OverpassFormat.query(berlin, 50000, {RoutePreference.water}), contains('around:12000,'));
      expect(OverpassFormat.needed({RoutePreference.paved}, RouteDiscipline.run), isFalse);
      expect(OverpassFormat.needed({RoutePreference.paved}, RouteDiscipline.roadBike), isTrue);
      expect(OverpassFormat.needed(const {}, RouteDiscipline.gravel), isFalse);
      final found = OverpassFormat.parse({
        'elements': [
          {
            'type': 'way',
            'id': 1,
            'center': {'lat': 52.5, 'lon': 13.4},
          },
          {'type': 'node', 'id': 2, 'lat': 52.6, 'lon': 13.5},
          {'type': 'way', 'id': 3},
          {
            'type': 'way',
            'id': 4,
            'nodes': [5, 6],
            'geometry': [
              {'lat': 52.51, 'lon': 13.41},
              {'lat': 52.51, 'lon': 13.43},
            ],
          },
        ],
      });
      expect(found.attractors, [const GeoPoint(52.5, 13.4), const GeoPoint(52.6, 13.5)]);
      // Zeitüberschreitung auf dem Server: Fehler statt „nichts gefunden“.
      expect(
        () => OverpassFormat.parse({
          'elements': <Object?>[],
          'remark': 'runtime error: Query timed out in "query" at line 1 after 26 seconds.',
        }),
        throwsA(isA<RoutingUnavailable>()),
      );
      expect(found.water, [
        [const GeoPoint(52.51, 13.41), const GeoPoint(52.51, 13.43)],
      ]);
      // Teiche zählen nicht als „am Wasser“ (in OSM oft ohne eigenes Merkmal), lange Seen und jeder Kanal schon; Wald
      // kommt als Fläche, bei Relationen mit allen Teilen des Randes.
      Map<String, Object?> way(Map<String, String> tags, double meters) => {
        'type': 'way',
        'tags': tags,
        'geometry': [
          for (final point in [berlin, Geo.destination(berlin, 90, meters)])
            {'lat': point.latitude, 'lon': point.longitude},
        ],
      };
      final areas = OverpassFormat.parse({
        'elements': [
          way({'natural': 'water'}, 400),
          way({'natural': 'water'}, 1500),
          way({'waterway': 'canal'}, 100),
          way({'landuse': 'forest'}, 500),
          {
            'type': 'relation',
            'tags': {'natural': 'wood'},
            'members': [way(const {}, 500), way(const {}, 100)],
          },
        ],
      });
      expect(areas.water.map((line) => Geo.length(line).round()), [1500, 100]);
      expect(areas.forest.map((area) => area.length), [1, 2]);
      // Dicht liegende Knoten werden ausgedünnt: höchstens einer je 80 m.
      final dense = [for (var index = 0; index < 100; index++) Geo.destination(berlin, 90, index * 10.0)];
      final spread = OverpassFormat.spread(dense);
      expect(spread.length, inInclusiveRange(12, 14));
      expect(OverpassFormat.spread(dense, max: 5).length, 5);
    });

    test('Overpass am Wasser: zweiter Schritt holt Wege an den Ufern, nächstes Ufer zuerst, begrenzt', () async {
      // Kanal 300 m nördlich (ost-west), dazu ein Stück weit außerhalb des Umkreises.
      final canal = [
        for (var meters = -2000.0; meters <= 2000; meters += 20)
          Geo.destination(Geo.destination(berlin, 0, 300), 90, meters),
      ];
      final far = [Geo.destination(berlin, 180, 9000), Geo.destination(berlin, 180, 9500)];
      expect(OverpassFormat.shoreQuery(const [], berlin, 3000), isNull);
      expect(OverpassFormat.shoreQuery([far], berlin, 3000), isNull);
      final shore = OverpassFormat.shoreQuery([far, canal], berlin, 3000)!;
      // Gerade Linie: auf Anfang und Ende vereinfacht, als Linienzug in `around`.
      final ends = [
        canal.first,
        canal.last,
      ].map((point) => '${point.latitude.toStringAsFixed(5)},${point.longitude.toStringAsFixed(5)}').join(',');
      expect(shore, contains('(node(around:70,$ends);)->.s;'));
      expect(shore, contains('[!"bridge"]'));
      expect(shore, contains('|service|'));
      expect(shore, contains('(bn.s)->.ws;node.s(w.ws);out skel 16000;'));
      expect(shore, isNot(contains('around.w')));
      // Gerader Kanal, nur mit Punkten 8 km links und rechts: läuft trotzdem am Start vorbei.
      final straight = [
        Geo.destination(Geo.destination(berlin, 0, 300), 270, 8000),
        Geo.destination(Geo.destination(berlin, 0, 300), 90, 8000),
      ];
      final passing = OverpassFormat.shoreQuery([straight], berlin, 3000)!;
      final corners = RegExp(r'(\d+\.\d{5}),(\d+\.\d{5})')
          .allMatches(passing)
          .map((match) => GeoPoint(double.parse(match[1]!), double.parse(match[2]!)));
      expect(corners.length, 2);
      for (final corner in corners) {
        expect(Geo.distance(berlin, corner), lessThan(3150));
      }
      // Viele Gewässer: nur das nächste bis zur Höchstzahl an Punkten.
      final wiggly = [
        for (var row = 0; row < 40; row++)
          [
            for (var step = 0; step < 60; step++)
              Geo.destination(
                Geo.destination(berlin, 0, 200.0 + row * 60),
                90,
                -1500.0 + step * 50 + (step.isEven ? 0 : 30),
              ),
          ],
      ];
      final limited = OverpassFormat.shoreQuery(wiggly, berlin, 3000)!;
      final points = RegExp(r'\d+\.\d{5},\d+\.\d{5}').allMatches(limited).length;
      expect(points, lessThanOrEqualTo(OverpassFormat.maxShorePoints));
      expect(limited, contains(Geo.destination(berlin, 0, 200).latitude.toStringAsFixed(5)));

      // Laden: erst Gewässer (und andere Wegarten), dann die Ufer; Uferpunkte zuerst.
      final asked = <String>[];
      Future<RouteFeatures> ask(String query) async {
        asked.add(query);
        if (query.contains('->.ws;')) return RouteFeatures([canal[100]]);
        return RouteFeatures([berlin], water: [canal]);
      }

      final found = await OverpassFormat.load(ask, berlin, 3000, {RoutePreference.water, RoutePreference.nature});
      expect(asked.length, 2);
      expect(asked.first, contains('.w out geom;'));
      expect(found.attractors, [canal[100], berlin]);
      expect(found.water, [canal]);
      // Ohne Wasser oder ohne Gewässer im Umkreis: eine Abfrage.
      asked.clear();
      await OverpassFormat.load(ask, berlin, 3000, {RoutePreference.nature});
      expect(asked.length, 1);
      asked.clear();
      final none = await OverpassFormat.load(
        (query) async {
          asked.add(query);
          return RouteFeatures.empty;
        },
        berlin,
        3000,
        {RoutePreference.water},
      );
      expect(asked.length, 1);
      expect(none.attractors, isEmpty);
    });

    test('Nie übers Wasser: Routen mit Fähre werden verworfen', () {
      expect(
        () => ValhallaFormat.parseRoute({
          'trip': {
            'legs': [
              {
                'shape': Geo.encodePolyline([berlin, hamburg]),
              },
            ],
            'summary': {'length': 255, 'has_ferry': true},
          },
        }),
        throwsA(isA<NoRouteFound>()),
      );
      Map<String, Object?> brouter(String tags) => {
        'features': [
          {
            'properties': {
              'track-length': '1000',
              'messages': [
                ['Longitude', 'Latitude', 'Elevation', 'Distance', 'WayTags'],
                ['13405000', '52520000', '34', '500', tags],
              ],
            },
            'geometry': {
              'coordinates': [
                [13.405, 52.52, 34.0],
                [13.41, 52.53, 35.0],
              ],
            },
          },
        ],
      };
      expect(
        () => BRouterFormat.parse(jsonEncode(brouter('route=ferry highway=service'))),
        throwsA(isA<NoRouteFound>()),
      );
      expect(BRouterFormat.parse(jsonEncode(brouter('highway=path surface=gravel'))).distanceMeters, 1000);
    });

    test('Wegpunkte auf passende Wege ziehen und Anteil messen', () {
      final waypoints = [berlin, Geo.destination(berlin, 0, 1000), Geo.destination(berlin, 90, 1000), berlin];
      final near = Geo.destination(waypoints[1], 90, 200);
      final far = Geo.destination(waypoints[2], 180, 3000);
      final snapped = PreferenceSnapper.snap(waypoints, [near, far], maxShift: 400);
      expect(snapped[1], near);
      expect(snapped[2], waypoints[2]);
      expect(snapped.first, berlin);
      expect(snapped.last, berlin);
      final line = [for (var index = 0; index <= 10; index++) Geo.destination(berlin, 0, index * 100.0)];
      expect(PreferenceSnapper.coverage(line, [Geo.destination(berlin, 0, 250)]), closeTo(3 / 11, 0.01));
      expect(PreferenceSnapper.coverage(line, const []), 0);
    });

    test('Richtungspfeile in gleichen Abständen mit Fahrtrichtung', () {
      final line = [
        berlin,
        Geo.destination(berlin, 90, 1000),
        Geo.destination(Geo.destination(berlin, 90, 1000), 0, 1000),
      ];
      final arrows = RouteArrows.along(line, 500);
      expect(arrows.length, 4);
      expect(arrows.first.bearing, closeTo(90, 0.5));
      expect(arrows.last.bearing, closeTo(0, 0.5));
      expect(Geo.distance(berlin, arrows.first.point), closeTo(250, 1));
      expect(RouteArrows.along(line, 1, maxArrows: 10).length, 10);
      expect(RouteArrows.metersPerPixel(0, 0), closeTo(156543, 1));
    });

    test('Kürzen auf exakte Länge mit Höhe', () {
      final line = [
        berlin.withElevation(10),
        Geo.destination(berlin, 0, 1000).withElevation(20),
        Geo.destination(berlin, 0, 2000).withElevation(30),
      ];
      final trimmed = RouteTrim.truncate(line, 1500);
      expect(Geo.length(trimmed), closeTo(1500, 0.5));
      expect(trimmed.last.elevation, closeTo(25, 0.01));
      expect(RouteTrim.truncate(line, 5000).length, 3);
    });

    test('Gezeichneter Strich wird zu wenigen Wegpunkten', () {
      final stroke = [for (var index = 0; index <= 200; index++) Geo.destination(berlin, 45, index * 25.0)];
      final points = FreehandStroke.waypoints(stroke);
      expect(points.length, lessThanOrEqualTo(FreehandStroke.maxWaypoints));
      expect(points.first, stroke.first);
      expect(points.last, stroke.last);
      expect(FreehandStroke.waypoints([berlin, Geo.destination(berlin, 0, 50)]).length, 2);
    });

    test('Herkunft: gezeichnet oder aus einer GPX-Datei, auch nach dem Speichern', () {
      PlannedRoute route({required String engine, required bool imported}) => PlannedRoute(
        id: 'r',
        username: 'anna',
        name: 'Runde',
        request: const RouteRequest(
          discipline: RouteDiscipline.run,
          shape: RouteShape.drawn,
          start: berlin,
          distanceMeters: 1000,
        ),
        variant: RouteVariant.balanced,
        points: [berlin, Geo.destination(berlin, 0, 1000)],
        engine: engine,
        createdAt: DateTime.utc(2026, 12, 28),
        heightsRefined: imported,
      );
      String label(PlannedRoute route) => PlannedRoute.fromJson(route.toJson(), username: 'anna')!.originLabel;
      expect(label(route(engine: '', imported: false)), 'Gezeichnet');
      expect(label(route(engine: 'Valhalla', imported: true)), 'Gezeichnet');
      expect(label(route(engine: '', imported: true)), 'GPX');
    });

    test('Frei geplante Route: Abschnitte, Rückgängig, Rundweg schließen', () {
      final route = DrawnRoute();
      expect(route.isEmpty, isTrue);
      route.setStart(berlin);
      expect(route.points, [berlin]);
      final a = Geo.destination(berlin, 0, 1000);
      final b = Geo.destination(a, 90, 1000);
      route
        ..add([berlin, a])
        ..add([a, b]);
      expect(route.points, [berlin, a, b]);
      expect(route.stats.distanceMeters, closeTo(2000, 2));
      expect(route.canClose, isTrue);
      route.add([b, berlin]);
      expect(route.isClosed, isTrue);
      expect(route.canClose, isFalse);
      route.undo();
      expect(route.end, b);
      route
        ..undo()
        ..undo();
      expect(route.points, [berlin]);
      route.undo();
      expect(route.isEmpty, isTrue);
    });

    test('Frei geplante Route bearbeiten: verschieben, löschen, einfügen, rückgängig', () {
      final a = Geo.destination(berlin, 0, 1000);
      final b = Geo.destination(a, 90, 1000);
      final c = Geo.destination(b, 180, 1000);
      final route = DrawnRoute()
        ..setStart(berlin)
        ..add([berlin, a])
        ..add([a, b])
        ..add([b, c]);
      expect(route.waypoints, [berlin, a, b, c]);
      expect(route.unrouted, isEmpty);

      // Mittleren Punkt verschieben: die beiden angrenzenden Abschnitte müssen neu geroutet werden.
      final moved = Geo.destination(a, 90, 300);
      expect(route.moveWaypoint(1, moved), [0, 1]);
      expect(route.waypoints[1], moved);
      expect(route.unrouted, [0, 1]);
      expect(route.request(1), [moved, b]);
      route
        ..setRouted(0, [berlin, moved])
        ..setRouted(1, [moved, b]);
      expect(route.unrouted, isEmpty);

      // Start verschieben: nur der erste Abschnitt.
      expect(route.moveWaypoint(0, Geo.destination(berlin, 180, 200)), [0]);
      route.undo();
      expect(route.start, berlin);

      // Mittleren Punkt löschen: Nachbarn direkt verbunden.
      expect(route.removeWaypoint(2), [1]);
      expect(route.waypoints, [berlin, moved, c]);
      route.undo();
      expect(route.waypoints, [berlin, moved, b, c]);

      // Letzten Punkt löschen: kein Neu-Routen; Start löschen: erstes Ziel wird Start.
      expect(route.removeWaypoint(3), isEmpty);
      expect(route.end, b);
      expect(route.removeWaypoint(0), isEmpty);
      expect(route.start, moved);
      route
        ..undo()
        ..undo();

      // Auf der Linie einfügen: Abschnitt wird geteilt.
      final onLine = Geo.destination(b, 180, 500);
      final segment = route.nearestSegment(Geo.destination(onLine, 90, 20))!;
      expect(segment, 2);
      expect(route.insertWaypoint(segment, onLine), [2, 3]);
      expect(route.waypoints, [berlin, moved, b, onLine, c]);
      expect(route.nearestSegment(Geo.destination(berlin, 270, 2000)), isNull);
      expect(route.nearestWaypoint(Geo.destination(b, 0, 10)), 2);
      expect(route.nearestWaypoint(Geo.destination(b, 0, 500)), isNull);

      // Zurücksetzen lässt sich ebenfalls zurücknehmen.
      route.reset();
      expect(route.isEmpty, isTrue);
      route.undo();
      expect(route.waypoints.length, 5);
    });

    test('Sekantenverfahren zwischen zu kurz und zu lang', () {
      expect(RouteSizing.next(length: 8000, routed: 9000, target: 10000), closeTo(8888.9, 0.1));
      expect(
        RouteSizing.next(length: 8000, routed: 9000, target: 10000, below: (8000, 9000), above: (9000, 11000)),
        closeTo(8500, 0.1),
      );
    });
  });

  group('Am Wasser: dem Ufer folgen', () {
    // Gerader Kanal 600 m nördlich des Starts (Ost–West, 50 m breit), Wege an beiden Ufern alle 80 m; dazu ein
    // Punkt eines Weges, der 400 m vom Wasser entfernt liegt (der Weg berührt das Wasser nur einmal).
    final projection = LocalProjection(berlin);
    final canal = [for (var x = -6000; x <= 6000; x += 500) projection.unproject(x, 600)];
    final south = [for (var x = -4000; x <= 4000; x += 80) projection.unproject(x, 575)];
    final north = [for (var x = -4000; x <= 4000; x += 80) projection.unproject(x, 625)];
    final inland = projection.unproject(300, 200);
    final features = RouteFeatures([...south, ...north, inland], water: [canal]);
    double y(GeoPoint point) => projection.project(point).$2;

    test('Uferpunkte nur nahe am Wasser; Schritte am selben Ufer, nie übers Wasser', () {
      final course = WaterCourse.of(features, berlin)!;
      expect(course.points, isNot(contains(inland)));
      expect(course.points.length, south.length + north.length);
      final anchors = course.anchors(berlin, within: 3500);
      expect(anchors.first, course.points.indexOf(projection.unproject(0, 575)));
      // Ufer verläuft Ost–West.
      final axis = course.axis(anchors.first)!;
      expect(math.min((axis - 90).abs(), (axis - 270).abs()), lessThan(5));
      final east = course.walk(anchors.first, 90, 3000, {});
      expect(course.stretch([anchors.first, ...east]), inInclusiveRange(2800, 3500));
      for (final index in east) {
        expect(y(course.points[index]), closeTo(575, 1), reason: 'am südlichen Ufer geblieben');
      }
      // Ohne Gewässerlinien gibt es keine Ufer-Prüfung (alle Punkte zählen).
      expect(WaterCourse.of(RouteFeatures([inland]), berlin)!.points, [inland]);
      expect(WaterCourse.of(RouteFeatures([inland], water: [canal]), berlin), isNull);
    });

    test('Rundweg folgt dem Kanal statt nur einen Punkt am Wasser zu berühren', () async {
      // Umwegfaktor 1: Die gespeicherte Strecke ist so lang wie die vom Router gemeldete.
      final backend = FakeBackend(factor: 1);
      final routes = await RoutePlanner(backend, features: FakeFeatures(features.attractors, water: [canal])).generate(
        const RouteRequest(
          discipline: RouteDiscipline.run,
          shape: RouteShape.loop,
          start: berlin,
          distanceMeters: 10000,
          preferences: {RoutePreference.water},
        ),
        username: 'anna',
      );
      expect(routes, isNotEmpty);
      for (final route in routes) {
        expect(route.request.withinTolerance(route.stats.distanceMeters), isTrue);
        // Gut die Hälfte der Runde am Wasser (Hin- und Rückweg zum Kanal zählen nicht).
        expect(route.preferenceShare, greaterThan(0.45));
      }
      // Nie mehr Wegpunkte, als der Router annimmt (jede Ablehnung kürzte die Runde).
      expect(backend.calls.map((call) => call.length), everyElement(lessThanOrEqualTo(ValhallaFormat.maxLocations)));
      // Hin am einen, zurück am anderen Ufer; weiter weg vom Kanal liegt nur der Start.
      expect(backend.calls.first.map(y).where((value) => value > 600), hasLength(4));
      for (final call in backend.calls) {
        expect(call.skip(1).take(call.length - 2).map(y), everyElement(inInclusiveRange(570, 630)));
      }
      expect(routes.first.preferenceShare, greaterThan(0.75));
    });

    test('Ohne Weg am anderen Ufer: am selben Ufer hin und zurück, der Rückweg bleibt', () async {
      final routes = await RoutePlanner(FakeBackend(factor: 1), features: FakeFeatures(south, water: [canal])).generate(
        const RouteRequest(
          discipline: RouteDiscipline.run,
          shape: RouteShape.loop,
          start: berlin,
          distanceMeters: 8000,
          preferences: {RoutePreference.water},
        ),
        username: 'anna',
        variants: const [RouteVariant.balanced],
      );
      expect(routes.single.request.withinTolerance(routes.single.stats.distanceMeters), isTrue);
      expect(routes.single.points.map(y), everyElement(lessThan(600)));
      expect(routes.single.preferenceShare, greaterThan(0.75));
    });

    test('Ufer zu weit weg: Hinweis und Runde wie bisher', () async {
      final far = RouteFeatures([for (final point in south) Geo.destination(point, 0, 5000)]);
      final notices = <String>[];
      final routes = await RoutePlanner(FakeBackend(factor: 1), features: FakeFeatures(far.attractors)).generate(
        const RouteRequest(
          discipline: RouteDiscipline.run,
          shape: RouteShape.loop,
          start: berlin,
          distanceMeters: 5000,
          preferences: {RoutePreference.water},
        ),
        username: 'anna',
        variants: const [RouteVariant.balanced],
        onNotice: notices.add,
      );
      expect(routes.single.request.withinTolerance(routes.single.stats.distanceMeters), isTrue);
      expect(notices.single, contains('In der Nähe liegt kein Ufer, das für 5 km lang und nah genug ist'));
    });
  });

  group('Wald & Natur: Runde im Wald', () {
    final projection = LocalProjection(berlin);
    List<GeoPoint> square(double x, double y, double size) => [
      for (final (dx, dy) in [(0, 0), (1, 0), (1, 1), (0, 1), (0, 0)])
        projection.unproject(x + dx * size, y + dy * size),
    ];
    // Wald 2,4 × 2,4 km, 800 m östlich des Starts, mit einer Lichtung; Wege alle 100 m. Dazu ein 40 m breiter
    // Baumstreifen im Westen und Feldwege rundherum.
    final wood = [square(800, -1200, 2400), square(1800, -200, 400)];
    final strip = [
      [
        for (final (x, y) in [
          (-600.0, -1500.0),
          (-560.0, -1500.0),
          (-560.0, 1500.0),
          (-600.0, 1500.0),
          (-600.0, -1500.0),
        ])
          projection.unproject(x, y),
      ],
    ];
    final paths = [
      for (var x = -3000; x <= 3200; x += 100)
        for (var y = -2000; y <= 2000; y += 100) projection.unproject(x, y),
    ];
    final features = RouteFeatures(paths, forest: [wood, strip]);
    const request = RouteRequest(
      discipline: RouteDiscipline.run,
      shape: RouteShape.loop,
      start: berlin,
      distanceMeters: 8000,
      preferences: {RoutePreference.nature},
    );

    test('Fläche mit Lichtung; Baumstreifen zählen nicht als Wald', () {
      final course = ForestCourse.of(features, berlin, radius: 4000)!;
      expect(course.contains(projection.unproject(1200, 0)), isTrue);
      expect(course.contains(projection.unproject(2000, 0)), isFalse);
      expect(course.contains(berlin), isFalse);
      expect(course.depth(projection.unproject(1200, -700)), 1);
      expect(course.points.map((point) => projection.project(point).$1), everyElement(greaterThan(700)));
      expect(ForestCourse.of(RouteFeatures(paths, forest: [strip]), berlin, radius: 4000), isNull);
      expect(ForestCourse.of(RouteFeatures(paths), berlin, radius: 4000), isNull);
    });

    test('Alle Wegpunkte im Wald, hinein und hinaus an verschiedenen Stellen, Mehrheit der Strecke im Wald', () async {
      final backend = FakeBackend(factor: 1);
      final routes = await RoutePlanner(
        backend,
        features: FakeFeatures(paths, forest: features.forest),
      ).generate(request, username: 'anna');
      expect(routes, isNotEmpty);
      for (final route in routes) {
        expect((route.stats.distanceMeters - 8000).abs(), lessThan(8000 * 0.05));
        expect(route.preferenceShare, greaterThan(0.55));
        expect(RouteScore.overlap(route.points), lessThan(0.1));
      }
      for (final call in backend.calls) {
        final inner = call.sublist(1, call.length - 1);
        expect(inner.map((point) => projection.project(point).$1), everyElement(greaterThan(700)));
        expect(Geo.distance(inner.first, inner.last), greaterThan(200));
      }
    });

    test('Wald zu weit weg für die Distanz: Hinweis, Runde über andere Wege', () async {
      final notices = <String>[];
      final far = [square(2600, -1200, 2400)];
      final routes = await RoutePlanner(FakeBackend(factor: 1), features: FakeFeatures(paths, forest: [far])).generate(
        const RouteRequest(
          discipline: RouteDiscipline.run,
          shape: RouteShape.loop,
          start: berlin,
          distanceMeters: 3000,
          preferences: {RoutePreference.nature},
        ),
        username: 'anna',
        variants: const [RouteVariant.balanced],
        onNotice: notices.add,
      );
      expect(routes, hasLength(1));
      expect(notices.single, contains('kein Wald nah genug'));
    });
  });

  group('Runden und Hin & zurück', () {
    final projection = LocalProjection(berlin);
    List<GeoPoint> square(double x, double y, double size) => [
      for (final (dx, dy) in [(0, 0), (1, 0), (1, 1), (0, 1), (0, 0)])
        projection.unproject(x + dx * size, y + dy * size),
    ];
    final paths = [
      for (var x = -3000; x <= 3200; x += 100)
        for (var y = -2000; y <= 2000; y += 100) projection.unproject(x, y),
    ];
    final wood = [square(800, -1200, 2400)];
    // Kanal 1 km nördlich, von Westen nach Osten, mit Wegen an beiden Ufern.
    final canal = [for (var x = -20000.0; x <= 20000; x += 250) projection.unproject(x, 1000)];
    final banks = [
      for (var x = -20000.0; x <= 20000; x += 100)
        for (final y in [980.0, 1020.0]) projection.unproject(x, y),
    ];

    RouteRequest request(RouteShape shape, double km, RoutePreference wish, {double? bearing}) => RouteRequest(
      discipline: RouteDiscipline.run,
      shape: shape,
      start: berlin,
      distanceMeters: km * 1000,
      preferences: {wish},
      bearingDegrees: bearing,
    );

    test('15 km im Wald: mehrere gleiche Runden, Distanz passt, Mehrheit im Wald', () async {
      final routes = await RoutePlanner(
        FakeBackend(factor: 1),
        features: FakeFeatures(paths, forest: [wood]),
      ).generate(request(RouteShape.laps, 15, RoutePreference.nature), username: 'anna');
      expect(routes, isNotEmpty);
      for (final route in routes) {
        final laps = route.laps!;
        expect(laps.count, inInclusiveRange(2, LapRing.maxLaps));
        expect(laps.meters, greaterThanOrEqualTo(LapRing.minLap));
        expect((route.stats.distanceMeters - 15000).abs(), lessThan(15000 * 0.05));
        expect(route.preferenceShare, greaterThan(0.5));
        expect(route.headline, laps.label);
        expect(route.headline, startsWith('${laps.count} Runden à '));
        expect(route.isLoop, isTrue);
        expect(Geo.distance(route.points.first, berlin), lessThan(50));
        expect(Geo.distance(route.points.last, berlin), lessThan(50));
      }
    });

    test('Runden ohne Wald in der Nähe: Runden ab dem Start und Hinweis', () async {
      final notices = <String>[];
      final routes = await RoutePlanner(FakeBackend(factor: 1), features: FakeFeatures(paths)).generate(
        request(RouteShape.laps, 10, RoutePreference.nature),
        username: 'anna',
        variants: const [RouteVariant.balanced],
        onNotice: notices.add,
      );
      expect(routes.single.laps!.count, greaterThanOrEqualTo(2));
      expect(notices, isNotEmpty);
    });

    test('Hin & zurück am Kanal: genau 15 km, Rückweg gleich Hinweg, Wende nach der Hälfte', () async {
      final routes = await RoutePlanner(
        FakeBackend(factor: 1),
        features: FakeFeatures(banks, water: [canal]),
      ).generate(request(RouteShape.outAndBack, 15, RoutePreference.water), username: 'anna');
      expect(routes, isNotEmpty);
      for (final route in routes) {
        expect(route.stats.distanceMeters, closeTo(15000, 150));
        expect(route.preferenceShare, greaterThan(0.6));
        final points = route.points;
        for (var index = 0; index < points.length ~/ 2; index += 5) {
          expect(Geo.distance(points[index], points[points.length - 1 - index]), lessThan(1));
        }
        expect(route.headline, startsWith('Wende nach 7,5 km im '));
        expect(route.laps, isNull);
      }
    });

    test('Hin & zurück nach Westen: Wendepunkt liegt im Westen', () async {
      final routes = await RoutePlanner(FakeBackend(factor: 1), features: FakeFeatures(banks, water: [canal])).generate(
        request(RouteShape.outAndBack, 10, RoutePreference.water, bearing: 270),
        username: 'anna',
        variants: const [RouteVariant.balanced],
      );
      final turn = projection.project(routes.single.points[routes.single.points.length ~/ 2]);
      expect(turn.$1, lessThan(-3000));
    });

    test('Speichern und Laden behält die Runden; ohne Runden fehlt das Feld', () async {
      final planner = RoutePlanner(FakeBackend(factor: 1), features: FakeFeatures(paths, forest: [wood]));
      final route = (await planner.generate(
        request(RouteShape.laps, 12, RoutePreference.nature),
        username: 'anna',
        variants: const [RouteVariant.balanced],
      )).single;
      final copy = PlannedRoute.fromJson(jsonDecode(jsonEncode(route.toJson())), username: 'anna')!;
      expect(copy.laps!.count, route.laps!.count);
      expect(copy.laps!.meters, closeTo(route.laps!.meters, 1));
      expect(copy.request.shape, RouteShape.laps);
      expect(copy.headline, route.headline);
    });

    test('Einstellung der Karte: nur gespeichert, wenn die bisherige gewünscht ist', () {
      expect(RoutePlannerSettings().toJson().containsKey('classicMap'), isFalse);
      expect(RoutePlannerSettings.fromJson(RoutePlannerSettings(classicMap: true).toJson())!.classicMap, isTrue);
      expect(RoutePlannerSettings.fromJson(<String, Object?>{})!.classicMap, isFalse);
    });
  });

  group('Stichwege herausschneiden', () {
    final projection = LocalProjection(berlin);
    List<GeoPoint> line(List<(double, double)> corners) {
      final result = [projection.unproject(corners.first.$1, corners.first.$2)];
      for (var index = 1; index < corners.length; index++) {
        final (ax, ay) = corners[index - 1];
        final (bx, by) = corners[index];
        for (var step = 1; step <= 10; step++) {
          result.add(projection.unproject(ax + (bx - ax) * step / 10, ay + (by - ay) * step / 10));
        }
      }
      return result;
    }

    const square = [(0.0, 0.0), (1000.0, 0.0), (1000.0, 1000.0), (0.0, 1000.0), (0.0, 0.0)];

    test('150 m hinein und zurück verschwindet, auch über die andere Straßenseite und mit Schleife am Ende', () {
      final clean = line(square);
      expect(RouteSpurs.remove(clean), clean);
      for (final spur in [
        [(1000.0, 500.0), (1150.0, 500.0), (1000.0, 500.0)],
        [(1000.0, 500.0), (1150.0, 500.0), (1150.0, 507.0), (1000.0, 507.0)],
        [(1000.0, 500.0), (1150.0, 500.0), (1200.0, 550.0), (1200.0, 450.0), (1150.0, 500.0), (1000.0, 500.0)],
      ]) {
        final route = line([...square.take(2), ...spur, ...square.skip(2)]);
        final cut = RouteSpurs.remove(route);
        expect(Geo.length(route), greaterThan(4250));
        expect(Geo.length(cut), closeTo(4000, 20));
        expect(cut.first, route.first);
        expect(cut.last, route.last);
      }
    });

    test('Hin und zurück insgesamt, langer Rückweg am Ufer und Pflichtpunkte bleiben', () {
      final there = line([(0, 0), (3000, 0), (0, 0)]);
      expect(RouteSpurs.remove(there), there);
      final route = line([...square.take(2), (1000, 500), (1600, 500), (1000, 500), ...square.skip(2)]);
      expect(Geo.length(RouteSpurs.remove(route)), closeTo(4000, 20));
      expect(Geo.length(RouteSpurs.remove(route, maxArm: 400)), closeTo(5200, 20));
      expect(Geo.length(RouteSpurs.remove(route, keep: [projection.unproject(1600, 510)])), closeTo(5200, 20));
      expect(RouteSpurs.remove(const [berlin]), const [berlin]);
    });
  });

  group('Planer mit Wegarten und exakter Distanz', () {
    test('Wegarten: Router bekommt die Auswahl, Wegpunkte liegen auf passenden Wegen', () async {
      // Ufer rund um den Start (alle 20° in 1–2 km Entfernung).
      final water = [
        for (var angle = 0; angle < 360; angle += 20)
          for (final distance in [1000.0, 2000.0]) Geo.destination(berlin, angle.toDouble(), distance),
      ];
      final features = FakeFeatures(water);
      final backend = FakeBackend(hill: 1000);
      final routes = await RoutePlanner(backend, features: features).generate(
        const RouteRequest(
          discipline: RouteDiscipline.run,
          shape: RouteShape.loop,
          start: berlin,
          distanceMeters: 8000,
          preferences: {RoutePreference.water},
        ),
        username: 'anna',
        variants: const [RouteVariant.balanced],
      );
      expect(features.requests, 1);
      expect(backend.preferences.first, {RoutePreference.water});
      expect(backend.calls.first.where(water.contains), isNotEmpty);
      expect(routes.single.preferenceShare, isNotNull);
      expect(routes.single.preferenceShare, greaterThan(0));
    });

    test('Ohne passende Auswahl keine Overpass-Abfrage; Abfragefehler stört nicht', () async {
      final features = FakeFeatures(const []);
      await RoutePlanner(FakeBackend(), features: features).generate(
        const RouteRequest(
          discipline: RouteDiscipline.run,
          shape: RouteShape.loop,
          start: berlin,
          distanceMeters: 5000,
        ),
        username: 'anna',
        variants: const [RouteVariant.balanced],
      );
      expect(features.requests, 0);
      final routes = await RoutePlanner(FakeBackend(), features: FakeFeatures(const [], fails: true)).generate(
        const RouteRequest(
          discipline: RouteDiscipline.gravel,
          shape: RouteShape.loop,
          start: berlin,
          distanceMeters: 20000,
          preferences: {RoutePreference.nature},
        ),
        username: 'anna',
        variants: const [RouteVariant.balanced],
      );
      expect(routes.single.preferenceShare, isNull);
    });

    test('Hinweis, wenn die Wegart nicht berücksichtigt werden konnte', () async {
      const request = RouteRequest(
        discipline: RouteDiscipline.run,
        shape: RouteShape.loop,
        start: berlin,
        distanceMeters: 6000,
        preferences: {RoutePreference.water},
      );
      final notices = <String>[];
      await RoutePlanner(
        FakeBackend(),
        features: FakeFeatures(const [], fails: true),
      ).generate(request, username: 'anna', variants: const [RouteVariant.balanced], onNotice: notices.add);
      expect(notices.single, contains('„Am Wasser“ sind gerade nicht erreichbar'));
      notices.clear();
      await RoutePlanner(
        FakeBackend(),
        features: FakeFeatures(const []),
      ).generate(request, username: 'anna', variants: const [RouteVariant.balanced], onNotice: notices.add);
      expect(notices.single, contains('kaum passende Wege für „Am Wasser“'));
      notices.clear();
      await RoutePlanner(
        FakeBackend(),
        features: FakeFeatures([Geo.destination(berlin, 0, 900)]),
      ).generate(request, username: 'anna', variants: const [RouteVariant.balanced], onNotice: notices.add);
      // Ein einzelner Punkt am Wasser ist keine Uferrunde.
      expect(notices.single, contains('kein Ufer'));
    });

    test('Ungleichmäßiges Wegenetz: trotzdem auf ±2,5 % genau', () async {
      // Umwegfaktor wächst mit der Größe (1,2 bei kleinen, bis 1,6 bei großen Runden).
      final backend = CurvedBackend();
      final routes = await RoutePlanner(backend).generate(
        const RouteRequest(
          discipline: RouteDiscipline.run,
          shape: RouteShape.loop,
          start: berlin,
          distanceMeters: 12000,
        ),
        username: 'anna',
        variants: const [RouteVariant.balanced],
      );
      expect(backend.lastDistance, inInclusiveRange(12000 * 0.975, 12000 * 1.025));
      expect(routes, hasLength(1));
    });

    test('Offenes Ziel wird exakt auf die Wunschdistanz gekürzt', () async {
      final routes = await RoutePlanner(FakeBackend(factor: 1.0)).generate(
        const RouteRequest(
          discipline: RouteDiscipline.roadBike,
          shape: RouteShape.direction,
          start: berlin,
          distanceMeters: 30000,
          bearingDegrees: 90,
        ),
        username: 'anna',
        variants: const [RouteVariant.balanced],
      );
      expect(routes.single.stats.distanceMeters, closeTo(30000, 30000 * 0.005));
    });

    test('Frei gezeichnete Routen erzeugt der Planer nicht', () {
      expect(
        RoutePlanner(FakeBackend()).generate(
          const RouteRequest(
            discipline: RouteDiscipline.run,
            shape: RouteShape.drawn,
            start: berlin,
            distanceMeters: 0,
          ),
          username: 'anna',
        ),
        throwsArgumentError,
      );
    });
  });

  group('Adresssuche', () {
    test('Photon: Anfrage mit Nähe, Antwort mit Straße, Ort und Land', () {
      final uri = GeocodingFormat.photonUri('Hauptstraße 5', near: berlin);
      expect(uri.host, 'photon.komoot.io');
      expect(uri.queryParameters, containsPair('q', 'Hauptstraße 5'));
      expect(uri.queryParameters, containsPair('lat', '52.5200'));
      expect(uri.queryParameters, containsPair('lang', 'de'));
      final places = GeocodingFormat.parsePhoton({
        'features': [
          {
            'geometry': {
              'coordinates': [13.35, 52.49],
            },
            'properties': {
              'street': 'Hauptstraße',
              'housenumber': '5',
              'postcode': '10827',
              'city': 'Berlin',
              'countrycode': 'DE',
              'country': 'Deutschland',
            },
          },
          {
            'geometry': {
              'coordinates': [9.99, 53.55],
            },
            'properties': {'name': 'Alster', 'city': 'Hamburg', 'countrycode': 'DE'},
          },
          {
            'geometry': {
              'coordinates': [16.37, 48.21],
            },
            'properties': {'name': 'Prater', 'city': 'Wien', 'countrycode': 'AT', 'country': 'Österreich'},
          },
          {
            'geometry': {
              'coordinates': [1, 2],
            },
            'properties': <String, Object?>{},
          },
        ],
      });
      expect(places.map((place) => place.label), [
        'Hauptstraße 5, 10827 Berlin',
        'Alster, Hamburg',
        'Prater, Wien, Österreich',
      ]);
      expect(places.first.point, const GeoPoint(52.49, 13.35));
      expect(() => GeocodingFormat.parsePhoton('kaputt'), throwsA(isA<RoutingUnavailable>()));
    });

    test('Nominatim: Anfrage und Antwort', () {
      final uri = GeocodingFormat.nominatimUri('Tempelhofer Feld');
      expect(uri.host, 'nominatim.openstreetmap.org');
      expect(uri.queryParameters['format'], 'jsonv2');
      final places = GeocodingFormat.parseNominatim([
        {
          'lat': '52.4731',
          'lon': '13.4013',
          'name': 'Tempelhofer Feld',
          'display_name': 'Tempelhofer Feld, Tempelhof, Tempelhof-Schöneberg, Berlin, 12101, Deutschland',
        },
        {'lat': 'x', 'lon': '1', 'display_name': 'kaputt'},
      ]);
      expect(places.single.label, 'Tempelhofer Feld, Tempelhof, Tempelhof-Schöneberg, Berlin');
      expect(places.single.point, const GeoPoint(52.4731, 13.4013));
    });

    test('Eingabe: Mindestlänge, Koordinaten, Entfernung', () {
      expect(GeocodingFormat.normalized('  ab '), isNull);
      expect(GeocodingFormat.normalized(' Haupt   straße '), 'Haupt straße');
      expect(GeocodingFormat.coordinates('52.52, 13.405'), const GeoPoint(52.52, 13.405));
      expect(GeocodingFormat.coordinates('52,52 13,405'), const GeoPoint(52.52, 13.405));
      expect(GeocodingFormat.coordinates('95, 13'), isNull);
      expect(GeocodingFormat.coordinates('Berlin'), isNull);
      final place = Place(title: 'Ziel', detail: '', point: Geo.destination(berlin, 0, 2400));
      expect(GeocodingFormat.distanceLabel(place, berlin), '2,4 km');
      expect(GeocodingFormat.distanceLabel(place, null), isNull);
      expect(place.label, 'Ziel');
    });
  });

  group('Favoriten und Spazieren', () {
    test('Favoriten je Benutzer: speichern, gleiche Stelle ersetzen, umbenennen, suchen', () {
      final favorites = FavoritePlaces(username: 'anna');
      final home = FavoritePlace(
        id: 'f1',
        name: 'Zuhause',
        point: berlin,
        createdAt: DateTime.utc(2026, 11, 22),
        address: 'Hauptstraße 5, 10827 Berlin',
      );
      favorites
        ..save(home)
        ..save(FavoritePlace(id: 'f2', name: 'Hundewiese', point: hamburg, createdAt: DateTime.utc(2026, 11, 22)));
      expect(favorites.places.map((place) => place.name), ['Hundewiese', 'Zuhause']);
      // Gleiche Stelle (10 m daneben): ersetzt statt doppelt.
      favorites.save(
        FavoritePlace(
          id: 'f3',
          name: 'Daheim',
          point: Geo.destination(berlin, 0, 10),
          createdAt: DateTime.utc(2026, 11, 22),
        ),
      );
      expect(favorites.places.length, 2);
      expect(favorites.near(berlin)!.name, 'Daheim');
      favorites.rename('f3', '  Zuhause  ');
      expect(favorites.near(berlin)!.name, 'Zuhause');
      expect(favorites.matching('hunde').single.id, 'f2');
      expect(favorites.matching('').length, 2);
      expect(home.place.label, 'Zuhause, Hauptstraße 5, 10827 Berlin');
      final json = jsonDecode(jsonEncode(favorites.toJson()));
      expect(FavoritePlaces.fromJson(json, username: 'anna')!.places.map((place) => place.id), ['f3', 'f2']);
      expect(FavoritePlaces.fromJson(json, username: 'ben'), isNull);
      favorites.delete('f2');
      expect(favorites.places.single.id, 'f3');
    });

    test('Spazieren: Fußwege-Profil, Gehtempo, eigene Grenzen und Export', () {
      expect(RouteDiscipline.walk.onFoot, isTrue);
      expect(RouteDiscipline.walk.isBike, isFalse);
      expect(RouteDiscipline.gravel.label, 'Gravel');
      expect(ValhallaFormat.costing(RouteDiscipline.walk, RouteVariant.balanced).costing, 'pedestrian');
      expect(ValhallaFormat.costing(RouteDiscipline.walk, RouteVariant.balanced).options['use_hills'], 0.2);
      expect(
        ValhallaFormat.costing(
          RouteDiscipline.walk,
          RouteVariant.balanced,
          preferences: {RoutePreference.nature},
        ).options['use_tracks'],
        1.0,
      );
      expect(BRouterFormat.profile(RouteDiscipline.walk, RouteVariant.green), 'hiking-mountain');
      // 4,5 km/h: 3 km in 40 min; 60 hm kosten 6 min.
      expect(
        RouteDuration.estimate(discipline: RouteDiscipline.walk, distanceMeters: 3000, ascentMeters: 60),
        const Duration(minutes: 46),
      );
      expect(RouteRequest.maxDistance(RouteDiscipline.walk), 30000);
      final route = PlannedRoute(
        id: 'w',
        username: 'anna',
        name: 'Gassi',
        request: const RouteRequest(
          discipline: RouteDiscipline.walk,
          shape: RouteShape.loop,
          start: berlin,
          distanceMeters: 3000,
        ),
        variant: RouteVariant.green,
        points: [berlin, Geo.destination(berlin, 0, 500), berlin],
        engine: 'Test',
        createdAt: DateTime.utc(2026, 11, 22),
      );
      expect(GpxExport.xml(route), contains('<type>walking</type>'));
      expect(FitDecoder.decode(FitCourseFile.bytes(route, created: DateTime.utc(2026, 11, 22))).records.length, 3);
    });
  });

  group('Archiv und Kilometermarken', () {
    PlannedRoute planned({RouteDiscipline discipline = RouteDiscipline.run, CalendarDay? day}) => PlannedRoute(
      id: 'p-${discipline.rawValue}',
      username: 'anna',
      name: 'Runde',
      request: RouteRequest(discipline: discipline, shape: RouteShape.loop, start: berlin, distanceMeters: 10000),
      variant: RouteVariant.balanced,
      points: [berlin, Geo.destination(berlin, 0, 5000), berlin],
      engine: 'Test',
      createdAt: DateTime.utc(2026, 11, 20),
      plannedDay: day ?? CalendarDay(2026, 11, 22),
    );

    GarminActivity activity(int id, String type, double? meters, {String day = '2026-11-22 07:30:00'}) =>
        GarminActivity(id)
          ..typeKey = type
          ..startLocal = day
          ..distanceMeters = meters;

    test('Aktivität am geplanten Tag mit passender Sportart und Distanz schließt die Route ab', () {
      final route = planned();
      final activities = [
        activity(1, 'cycling', 10000),
        activity(2, 'running', 3000),
        activity(3, 'running', 9600),
        activity(4, 'running', 10100, day: '2026-11-21 07:30:00'),
      ];
      expect(RouteCompletion.match(route, activities)!.id, 3);
      expect(RouteCompletion.match(route, activities, taken: {3}), isNull);
      expect(RouteCompletion.match(planned(discipline: RouteDiscipline.gravel), activities)!.id, 1);
      expect(RouteCompletion.match(planned(discipline: RouteDiscipline.walk), [activity(5, 'walking', null)])!.id, 5);
      expect(RouteCompletion.match(planned(day: CalendarDay(2026, 11, 23)), activities), isNull);
    });

    test('Archiv: abgeschlossen raus aus „heute“, eigene Liste, JSON', () {
      final library = RouteLibrary(username: 'anna');
      final route = planned();
      library.save(route);
      expect(library.plannedOn(CalendarDay(2026, 11, 22)).single.id, route.id);
      route
        ..completedAt = DateTime.utc(2026, 11, 22, 9)
        ..activityID = 3;
      library.save(route);
      expect(library.plannedOn(CalendarDay(2026, 11, 22)), isEmpty);
      expect(library.open, isEmpty);
      expect(library.archive.single.activityID, 3);
      final restored = RouteLibrary.fromJson(jsonDecode(jsonEncode(library.toJson())), username: 'anna')!;
      expect(restored.archive.single.completedAt, DateTime.utc(2026, 11, 22, 9));
      expect(restored.archive.single.isCompleted, isTrue);
    });

    test('Kilometermarken: jeder Kilometer, ohne Marke direkt am Ziel, Schritt je Zoom', () {
      final line = [berlin, Geo.destination(berlin, 0, 3050)];
      final marks = KilometerMarks.along(line);
      expect(marks.map((mark) => mark.kilometer), [1, 2]);
      expect(Geo.distance(berlin, marks.first.point), closeTo(1000, 1));
      expect(KilometerMarks.along([berlin, Geo.destination(berlin, 0, 3500)]).map((mark) => mark.kilometer), [1, 2, 3]);
      expect(KilometerMarks.along(line, stepKm: 2).map((mark) => mark.kilometer), [2]);
      expect(KilometerMarks.step(400), 1);
      expect(KilometerMarks.step(1500), 2);
      expect(KilometerMarks.step(7000), 10);
      expect(KilometerMarks.step(1e9), 50);
    });
  });

  test('Wunschdistanz aus einer Einheit des Ausdauerplans', () {
    // 60 min locker bei 4:00-Schwelle (5:00 /km) → 12 km.
    expect(RouteForWorkout.suggest(isBike: false, isRun: true, minutes: 60, runThresholdPace: 240)?.kilometers, 12);
    // Ohne Schwelle 6:00 /km: 45 min → 7,5 km.
    expect(RouteForWorkout.suggest(isBike: false, isRun: true, minutes: 45)?.kilometers, 7.5);
    // Geplante Strecke hat Vorrang.
    expect(RouteForWorkout.suggest(isBike: false, isRun: true, minutes: 90, meters: 21100)?.kilometers, 21);
    final bike = RouteForWorkout.suggest(isBike: true, isRun: false, minutes: 120)!;
    expect(bike.discipline, RouteDiscipline.roadBike);
    expect(bike.kilometers, 50);
    expect(RouteForWorkout.suggest(isBike: false, isRun: false, minutes: 60), isNull);
    expect(RouteForWorkout.suggest(isBike: false, isRun: true, minutes: 0), isNull);
  });

  group('Gassi-Extras', () {
    test('Hundewiese nur beim Spazieren, als fester Wegpunkt', () async {
      expect(RoutePreference.available(RouteDiscipline.walk), contains(RoutePreference.dogPark));
      expect(RoutePreference.available(RouteDiscipline.run), isNot(contains(RoutePreference.dogPark)));
      expect(OverpassFormat.needed({RoutePreference.dogPark}, RouteDiscipline.walk), isTrue);
      expect(OverpassFormat.query(berlin, 2000, {RoutePreference.dogPark}), contains('"leisure"="dog_park"'));
      final park = Geo.destination(berlin, 60, 700);
      final backend = FakeBackend();
      final notices = <String>[];
      await RoutePlanner(backend, features: FakeFeatures([park])).generate(
        const RouteRequest(
          discipline: RouteDiscipline.walk,
          shape: RouteShape.loop,
          start: berlin,
          distanceMeters: 3000,
          preferences: {RoutePreference.dogPark},
        ),
        username: 'anna',
        variants: const [RouteVariant.balanced],
        onNotice: notices.add,
      );
      expect(backend.calls.every((waypoints) => waypoints.contains(park)), isTrue);
      expect(notices, isEmpty);
      await RoutePlanner(FakeBackend(), features: FakeFeatures(const [])).generate(
        const RouteRequest(
          discipline: RouteDiscipline.walk,
          shape: RouteShape.loop,
          start: berlin,
          distanceMeters: 3000,
          preferences: {RoutePreference.dogPark},
        ),
        username: 'anna',
        variants: const [RouteVariant.balanced],
        onNotice: notices.add,
      );
      expect(notices.single, contains('keine Hundewiese'));
      // Zwei Punkte (zum Ziel, direkt): Hundewiese wird eingefügt.
      expect(PreferenceSnapper.force([berlin, hamburg], [park]), [berlin, park, hamburg]);
    });

    test('Punkte unterwegs: Abfrage, Lesen mit Merkmalen, nur nahe der Strecke, Zusammenfassung', () {
      final route = [berlin, Geo.destination(berlin, 90, 2000)];
      final query = PoiFormat.query(route, PoiFormat.kindsFor(walk: true));
      expect(query, contains('drinking_water'));
      expect(query, contains('excrement_bags'));
      expect(query, contains('out center tags'));
      expect(PoiFormat.query(route, PoiFormat.kindsFor(walk: false)), isNot(contains('dog_park')));
      final near = Geo.destination(Geo.destination(berlin, 90, 500), 0, 50);
      final far = Geo.destination(berlin, 0, 1000);
      final pois = PoiFormat.parse({
        'elements': [
          {
            'type': 'node',
            'lat': near.latitude,
            'lon': near.longitude,
            'tags': {'amenity': 'drinking_water'},
          },
          {
            'type': 'node',
            'lat': near.latitude + 0.0001,
            'lon': near.longitude,
            'tags': {'amenity': 'drinking_water'},
          },
          {
            'type': 'way',
            'center': {'lat': far.latitude, 'lon': far.longitude},
            'tags': {'leisure': 'dog_park', 'name': 'Hundeauslauf'},
          },
          {
            'type': 'node',
            'lat': near.latitude,
            'lon': near.longitude + 0.003,
            'tags': {'vending': 'excrement_bags'},
          },
          {
            'type': 'node',
            'lat': 1,
            'lon': 1,
            'tags': {'shop': 'bakery'},
          },
        ],
      });
      expect(pois.length, 4);
      expect(pois[2].name, 'Hundeauslauf');
      final along = PoiFormat.along(route, pois);
      // Doppelter Trinkbrunnen zusammengefasst, Hundewiese zu weit weg.
      expect(along.map((poi) => poi.kind), [PoiKind.water, PoiKind.bags]);
      expect(PoiFormat.summary(along), '1 Trinkbrunnen · 1 Kotbeutel');
    });

    test('Vorlagen je Benutzer', () {
      const template = RouteTemplate(
        id: 't1',
        name: 'Gassi ab Zuhause',
        discipline: RouteDiscipline.walk,
        shape: RouteShape.loop,
        kilometers: 3,
        start: berlin,
        startLabel: 'Zuhause',
        preferences: {RoutePreference.dogPark},
      );
      expect(template.summary, 'Spazieren · 3 km · Rundweg · Hundewiese');
      final templates = RouteTemplates(username: 'anna')..save(template);
      final json = jsonDecode(jsonEncode(templates.toJson()));
      final restored = RouteTemplates.fromJson(json, username: 'anna')!;
      expect(restored.templates.single.toJson(), template.toJson());
      expect(RouteTemplates.fromJson(json, username: 'ben'), isNull);
      restored.delete('t1');
      expect(restored.templates, isEmpty);
    });
  });

  group('Route folgen', () {
    // Rundweg: 1 km nach Norden, 1 km nach Osten, zurück.
    final north = Geo.destination(berlin, 0, 1000);
    final east = Geo.destination(north, 90, 1000);
    final loop = [berlin, north, east, berlin];

    test('Fortschritt entlang der Linie, Rundweg gilt am Start nicht als fertig', () {
      final follower = RouteFollower(loop);
      final atStart = follower.update(berlin);
      expect(atStart.progressMeters, closeTo(0, 1));
      expect(atStart.arrived, isFalse);
      final halfway = follower.update(Geo.destination(berlin, 0, 500));
      expect(halfway.progressMeters, closeTo(500, 5));
      expect(halfway.remainingMeters, closeTo(follower.totalMeters - 500, 5));
      expect(halfway.isOffRoute, isFalse);
      final corner = follower.update(Geo.destination(north, 90, 300));
      expect(corner.progressMeters, closeTo(1300, 10));
      // GPS-Rücksprung: Fortschritt bleibt.
      expect(follower.update(Geo.destination(north, 90, 250)).progressMeters, closeTo(1300, 10));
    });

    // Strecken, auf denen die Linie mehrfach vorbeiführt; dazu GPS-Rauschen wie im Freien.
    List<GeoPoint> route(List<(double, double)> corners) => [
      for (final (east, north) in corners) Geo.destination(Geo.destination(berlin, 0, north), 90, east),
    ];
    final cases = {
      'kurze Quadratrunde': route([(0, 0), (0, 300), (300, 300), (300, 0), (0, 0)]),
      'hin und zurück': route([(0, 0), (0, 1500), (0, 0)]),
      'hin und zurück, 3 m daneben': route([(0, 0), (0, 2000), (3, 2000), (3, 0)]),
      'Stiel mit Schleife': route([(0, 0), (0, 600), (300, 600), (300, 900), (0, 900), (0, 600), (0, 0)]),
      'kreuzt sich selbst': route([(0, 0), (0, 800), (600, 800), (600, 400), (-600, 400), (-600, 0), (0, 0)]),
    };
    for (final MapEntry(key: name, value: line) in cases.entries) {
      test('Rauschen: $name', () {
        for (var seed = 0; seed < 5; seed++) {
          final random = math.Random(seed);
          double noise() => (random.nextDouble() + random.nextDouble() + random.nextDouble() - 1.5) * 4;
          final follower = RouteFollower(line);
          final cumulative = Geo.cumulative(line);
          var (east, north) = (0.0, 0.0);
          for (var meters = 0.0; meters <= follower.totalMeters; meters += 4) {
            final index = cumulative.lastIndexWhere((value) => value <= meters).clamp(0, line.length - 2);
            final on = Geo.destination(
              line[index],
              Geo.bearing(line[index], line[index + 1]),
              meters - cumulative[index],
            );
            east = east * 0.8 + noise();
            north = north * 0.8 + noise();
            final state = follower.update(Geo.destination(Geo.destination(on, 90, east), 0, north));
            expect(state.progressMeters, closeTo(meters, 60), reason: 'Lauf $seed bei $meters m');
            expect(state.isOffRoute, isFalse, reason: 'Lauf $seed bei $meters m');
            if (meters < follower.totalMeters - 100) expect(state.arrived, isFalse, reason: 'Lauf $seed, $meters m');
          }
          expect(follower.update(line.last).arrived, isTrue);
        }
      });
    }

    test('Ein GPS-Ausreißer auf einen späteren Teil der Route ändert nichts, eine Abkürzung schon', () {
      final follower = RouteFollower(route([(0, 0), (0, 1000), (300, 1000), (300, 0)]));
      GeoPoint at(double east, double north) => route([(east, north)]).single;
      for (var north = 0.0; north <= 500; north += 10) {
        follower.update(at(0, north));
      }
      expect(follower.update(at(300, 700)).progressMeters, closeTo(500, 15));
      expect(follower.update(at(0, 510)).progressMeters, closeTo(510, 15));
      // Quer hinüber auf die andere Seite: nach kurzer Zeit gilt der spätere Teil.
      for (var east = 0.0; east <= 300; east += 10) {
        follower.update(at(east, 510));
      }
      late FollowState state;
      for (var north = 500.0; north >= 400; north -= 10) {
        state = follower.update(at(300, north));
      }
      expect(state.isOffRoute, isFalse);
      expect(state.progressMeters, closeTo(1000 + 300 + 600, 20));
    });

    test('Speichern behält Hügel auf gerader Straße', () {
      final points = [
        for (var index = 0; index <= 250; index++)
          Geo.destination(
            berlin,
            0,
            index * 20.0,
          ).withElevation(50 + 12 * (1 - math.cos(index * 20 / 1250 * 2 * math.pi))),
      ];
      final stored = PlannedRoute.storable(points);
      expect(stored.length, lessThan(80));
      double climb(List<GeoPoint> line) {
        var sum = 0.0;
        for (var index = 1; index < line.length; index++) {
          sum += math.max(0, line[index].elevation! - line[index - 1].elevation!);
        }
        return sum;
      }

      expect(climb(points), closeTo(96, 1));
      expect(climb(stored), closeTo(96, 4));
    });

    test('Abseits erst nach zwei Messungen, Ankunft am Ende', () {
      final follower = RouteFollower(loop);
      follower.update(Geo.destination(berlin, 0, 400));
      final away = Geo.destination(Geo.destination(berlin, 0, 400), 270, 200);
      expect(follower.update(away).isOffRoute, isFalse);
      final second = follower.update(away);
      expect(second.isOffRoute, isTrue);
      expect(second.offRouteMeters, closeTo(200, 5));
      expect(follower.update(Geo.destination(berlin, 0, 420)).isOffRoute, isFalse);
      // Strecke abgehen bis zum Ende.
      for (final point in [north, Geo.destination(north, 90, 500), east]) {
        follower.update(point);
      }
      final back = Geo.destination(east, Geo.bearing(east, berlin), Geo.distance(east, berlin) - 10);
      final end = follower.update(back);
      expect(end.arrived, isTrue);
      expect(end.fraction, closeTo(1, 0.01));
    });
  });

  test('Kurs für Garmin Connect: Punkte mit Strecke und Höhe, Typ je Disziplin, Antwort', () {
    final route = PlannedRoute(
      id: 'g',
      username: 'anna',
      name: 'Rundweg 5 km',
      request: const RouteRequest(
        discipline: RouteDiscipline.walk,
        shape: RouteShape.loop,
        start: berlin,
        distanceMeters: 5000,
      ),
      variant: RouteVariant.balanced,
      points: [for (var index = 0; index <= 10; index++) Geo.destination(berlin, 0, index * 100.0).withElevation(40)],
      engine: 'Test',
      createdAt: DateTime.utc(2026, 11, 22),
    );
    final payload = GarminCourse.payload(route);
    expect(payload['activityTypePk'], 9);
    expect(payload['courseName'], 'Rundweg 5 km');
    final points = payload['geoPoints']! as List<Object?>;
    expect(points.length, 11);
    expect((points.last! as Map)['distance'], closeTo(1000, 0.5));
    expect((points.first! as Map)['elevation'], 40);
    expect(payload['distanceMeter'], closeTo(1000, 0.5));
    expect(jsonDecode(jsonEncode(payload)), isA<Map<String, Object?>>());
    expect(GarminCourse.activityType(RouteDiscipline.gravel), 2);
    expect(GarminCourse.courseID({'courseId': 12345, 'courseName': 'x'}), 12345);
    expect(GarminCourse.courseID({'error': 'x'}), isNull);
    expect(GarminCourse.link(12345).toString(), 'https://connect.garmin.com/modern/course/12345');
  });

  test('Rundweg-Ausweich: openrouteservice nur, wenn Valhalla und BRouter nichts liefern; Länge nachgeführt', () async {
    final roundTrips = FakeRoundTrips();
    final planner = RoutePlanner(FakeBackend(unavailable: true), roundTrips: roundTrips);
    const request = RouteRequest(
      discipline: RouteDiscipline.run,
      shape: RouteShape.loop,
      start: berlin,
      distanceMeters: 8000,
    );
    final routes = await planner.generate(request, username: 'anna', variants: [RouteVariant.balanced]);
    expect(routes.single.engine, 'openrouteservice');
    expect(request.withinTolerance(routes.single.stats.distanceMeters), isTrue);
    expect(roundTrips.lengths.length, 2);
    expect(roundTrips.lengths.last, lessThan(8000));

    // Ohne Störung bleibt es beim normalen Router.
    final normal = FakeRoundTrips();
    await RoutePlanner(FakeBackend(), roundTrips: normal).generate(request, username: 'anna');
    expect(normal.lengths, isEmpty);
    // Ziel und Richtung nutzen den Ausweich nicht.
    await expectLater(
      RoutePlanner(FakeBackend(unavailable: true), roundTrips: normal).generate(
        const RouteRequest(
          discipline: RouteDiscipline.run,
          shape: RouteShape.direction,
          start: berlin,
          distanceMeters: 8000,
          bearingDegrees: 90,
        ),
        username: 'anna',
      ),
      throwsA(isA<RoutingUnavailable>()),
    );
    expect(normal.lengths, isEmpty);
  });

  test('Rundweg-Format des Workers', () {
    expect(WorkerRoundTripFormat.body(berlin, discipline: RouteDiscipline.gravel, lengthMeters: 12345.6, seed: -1003), {
      'lat': berlin.latitude,
      'lon': berlin.longitude,
      'lengthMeters': 12346,
      'discipline': 'gravel',
      'seed': 3,
    });
    final path = WorkerRoundTripFormat.parse({
      'points': [
        [52.5, 13.4, 34.2],
        [52.51, 13.41],
      ],
      'distanceMeters': 1500,
      'engine': 'openrouteservice',
    });
    expect(path.points.first.elevation, 34.2);
    expect(path.points.last.elevation, isNull);
    expect(path.distanceMeters, 1500);
    expect(() => WorkerRoundTripFormat.parse({'points': <Object?>[]}), throwsA(isA<RoutingUnavailable>()));
  });

  group('Wetter für die Route', () {
    // Hin nach Norden, zurück nach Süden (je 2 km).
    final outAndBack = [
      for (var index = 0; index <= 20; index++) Geo.destination(berlin, 0, index * 100.0),
      for (var index = 19; index >= 0; index--) Geo.destination(berlin, 0, index * 100.0),
    ];
    PlannedRoute route(List<GeoPoint> points) => PlannedRoute(
      id: 'w',
      username: 'anna',
      name: 'Wetter',
      request: const RouteRequest(
        discipline: RouteDiscipline.roadBike,
        shape: RouteShape.loop,
        start: berlin,
        distanceMeters: 4000,
      ),
      variant: RouteVariant.balanced,
      points: points,
      engine: 'Test',
      createdAt: DateTime.utc(2026, 11, 23),
    );
    Map<String, Object?> forecast({double windFrom = 180, double wind = 20}) => {
      'hourly': {
        'time': [for (var hour = 0; hour < 24; hour++) '2026-11-24T${hour.toString().padLeft(2, '0')}:00'],
        'temperature_2m': [for (var hour = 0; hour < 24; hour++) 5 + hour / 2],
        'wind_speed_10m': [for (var hour = 0; hour < 24; hour++) wind],
        'wind_direction_10m': [for (var hour = 0; hour < 24; hour++) windFrom],
        'wind_gusts_10m': [for (var hour = 0; hour < 24; hour++) wind + 15],
        'precipitation_probability': [for (var hour = 0; hour < 24; hour++) hour == 10 ? 60 : 10],
        'precipitation': [for (var hour = 0; hour < 24; hour++) hour == 10 ? 0.8 : 0],
        'weather_code': [for (var hour = 0; hour < 24; hour++) hour == 10 ? 61 : 3],
      },
    };

    test('Anfrage und Stunden', () {
      final uri = OpenMeteoFormat.uri(berlin, const CalendarDay(2026, 11, 24));
      expect(uri.host, 'api.open-meteo.com');
      expect(uri.queryParameters['start_date'], '2026-11-24');
      expect(uri.queryParameters['latitude'], '52.520');
      final hours = OpenMeteoFormat.parse(forecast());
      expect(hours.length, 24);
      expect(hours[10].precipitationProbability, 60);
      expect(hours[10].time.hour, 10);
      expect(() => OpenMeteoFormat.parse({'daily': <String, Object?>{}}), throwsFormatException);
      const today = CalendarDay(2026, 11, 23);
      expect(OpenMeteoFormat.covers(today.adding(15), today: today), isTrue);
      expect(OpenMeteoFormat.covers(today.adding(16), today: today), isFalse);
      expect(OpenMeteoFormat.covers(today.adding(-1), today: today), isFalse);
    });

    test('Spanne über die Dauer, Gegenwind je Hälfte, Hinweis andersherum', () {
      // Wind aus Süden: hin (Norden) Rückenwind, zurück Gegenwind → andersherum wäre besser.
      final weather = RouteWeather.of(
        route(outAndBack),
        OpenMeteoFormat.parse(forecast()),
        startHour: 9,
        duration: const Duration(minutes: 90),
      )!;
      expect(weather.hours.length, 2);
      expect(weather.minTemperature, 9.5);
      expect(weather.maxTemperature, 10);
      expect(weather.maxPrecipitationProbability, 60);
      expect(weather.headline, '10 °C · Regen · Regen 60 %');
      expect(weather.windLine, 'Wind 20 km/h aus S, Böen 35');
      expect(weather.wind.firstHalf, closeTo(-20, 0.5));
      expect(weather.wind.secondHalf, closeTo(20, 0.5));
      expect(weather.suggestsReverse, isTrue);
      expect(weather.windAdvice, contains('andersherum'));

      // Wind aus Norden: Gegenwind zuerst – kein Hinweis.
      final north = RouteWeather.of(
        route(outAndBack),
        OpenMeteoFormat.parse(forecast(windFrom: 0)),
        startHour: 9,
        duration: const Duration(minutes: 30),
      )!;
      expect(north.suggestsReverse, isFalse);
      expect(north.windAdvice, 'Erste Hälfte Gegenwind, zweite Hälfte Rückenwind.');
      // Mittlere Richtung über 360°: 350° und 10° ergeben Nord.
      expect(RouteWeather.compass(355), 'N');
      // Schwacher Wind: kein Hinweis; außerhalb der Vorhersage: nichts.
      final calm = RouteWeather.of(
        route(outAndBack),
        OpenMeteoFormat.parse(forecast(wind: 5)),
        startHour: 9,
        duration: const Duration(hours: 1),
      )!;
      expect(calm.windAdvice, isNull);
      expect(RouteWeather.of(route(outAndBack), const [], startHour: 9, duration: const Duration(hours: 1)), isNull);
    });

    test('Route umkehren: Punkte andersherum, Auf- und Abstieg getauscht, Kurs verworfen', () {
      final hill = [
        for (var index = 0; index <= 20; index++)
          Geo.destination(berlin, 0, index * 100.0).withElevation(30 + index * 2.0),
        for (var index = 19; index >= 0; index--) Geo.destination(berlin, 90, index * 50.0).withElevation(30),
      ];
      final original = route(hill)
        ..plannedDay = const CalendarDay(2026, 11, 24)
        ..garminCourseID = 9;
      final turned = original.reversed();
      expect(turned.id, original.id);
      expect(turned.points.first, original.points.last);
      expect(turned.stats.ascentMeters, closeTo(original.stats.descentMeters, 0.01));
      expect(turned.plannedDay, original.plannedDay);
      expect(turned.garminCourseID, isNull);
    });

    test('Andersherum gelaufen: Gegenwind zuerst, kein Hinweis', () {
      final southFirst = [
        for (var index = 0; index <= 20; index++) Geo.destination(berlin, 180, index * 100.0),
        for (var index = 19; index >= 0; index--) Geo.destination(berlin, 180, index * 100.0),
      ];
      final halves = RouteWind.halves(southFirst, windFrom: 180, windSpeed: 20);
      expect(halves.firstHalf, greaterThan(0));
      expect(RouteWind.suggestsReverse(halves), isFalse);
    });
  });

  test('Frei planen: Luftlinie für Stellen ohne Weg (z. B. Brücke nach einer Baustelle)', () {
    final a = Geo.destination(berlin, 0, 500);
    final b = Geo.destination(a, 90, 300);
    final c = Geo.destination(b, 0, 400);
    final route = DrawnRoute()..setStart(berlin);
    route.add([berlin, Geo.destination(berlin, 0, 250), a]);
    route.addDirect(b);
    expect(route.unrouted, isEmpty);
    expect(route.directSegments, [1]);
    expect(route.segments[1], [a, b]);
    expect(route.directMeters, closeTo(300, 1));
    expect(route.stats.distanceMeters, closeTo(800, 2));

    // Wegpunkt verschieben: Luftlinie bleibt Luftlinie, nur der geroutete Nachbar muss neu.
    route.add([b, c]);
    expect(route.moveWaypoint(2, Geo.destination(b, 0, 20)), [2]);
    route.setRouted(2, [Geo.destination(b, 0, 20), c]);
    expect(route.directSegments, [1]);
    // Einfügen in eine Luftlinie: zwei Luftlinien, nichts zu routen.
    expect(route.insertWaypoint(1, Geo.midpoint(a, b)), isEmpty);
    expect(route.directSegments, [1, 2]);
    // Löschen zwischen zwei Luftlinien: bleibt Luftlinie.
    expect(route.removeWaypoint(2), isEmpty);
    expect(route.directSegments, [1]);

    // Zurück auf Wege: muss geroutet werden; Rückgängig stellt die Luftlinie wieder her.
    expect(route.setDirect(1, direct: false), [1]);
    expect(route.unrouted, [1]);
    route.undo();
    expect(route.directSegments, [1]);
    // Gerouteten Abschnitt zur Luftlinie machen.
    expect(route.setDirect(0, direct: true), isEmpty);
    expect(route.segments[0], [berlin, a]);
  });

  test('Zum Ziel ohne Wunschdistanz: eine Anfrage je Variante, keine Distanzregel, gespeichert', () async {
    final destination = Geo.destination(berlin, 60, 3000);
    final request = RouteRequest(
      discipline: RouteDiscipline.run,
      shape: RouteShape.toDestination,
      start: berlin,
      destination: destination,
      distanceMeters: RouteRequest.directEstimate(berlin, destination),
      direct: true,
    );
    expect(request.isDirect, isTrue);
    expect(request.problem, isNull);
    expect(request.withinTolerance(9999), isTrue);
    final backend = CurvedBackend();
    final routes = await RoutePlanner(backend).generate(request, username: 'anna');
    expect(routes, isNotEmpty);
    expect(backend.calls.length, RouteVariant.values.length);
    for (final call in backend.calls) {
      expect(call, [berlin, destination]);
    }
    expect(Geo.distance(routes.first.points.last, destination), lessThan(1));
    final restored = RouteRequest.fromJson(jsonDecode(jsonEncode(request.toJson())))!;
    expect(restored.isDirect, isTrue);
    // Rundweg ignoriert den Schalter; zu weit oder zu nah wird gemeldet.
    expect(
      const RouteRequest(
        discipline: RouteDiscipline.run,
        shape: RouteShape.loop,
        start: berlin,
        distanceMeters: 5000,
        direct: true,
      ).isDirect,
      isFalse,
    );
    expect(
      RouteRequest(
        discipline: RouteDiscipline.run,
        shape: RouteShape.toDestination,
        start: berlin,
        destination: Geo.destination(berlin, 0, 60000),
        distanceMeters: 1000,
        direct: true,
      ).problem,
      contains('zu weit'),
    );
  });

  test('Zum Ziel ohne Wunschdistanz mit Wegart: Zwischenpunkt auf passendem Weg nahe der Mitte', () async {
    final destination = Geo.destination(berlin, 90, 4000);
    final park = Geo.destination(Geo.midpoint(berlin, destination), 0, 300);
    final request = RouteRequest(
      discipline: RouteDiscipline.run,
      shape: RouteShape.toDestination,
      start: berlin,
      destination: destination,
      distanceMeters: RouteRequest.directEstimate(berlin, destination),
      preferences: const {RoutePreference.nature},
      direct: true,
    );
    final backend = CurvedBackend();
    await RoutePlanner(
      backend,
      features: FakeFeatures([park]),
    ).generate(request, username: 'anna', variants: [RouteVariant.balanced]);
    expect(backend.calls.single, [berlin, park, destination]);
  });

  test('Laufen: lauffreundliche Gewichtung (Fußwege vor Hauptstraßen mit Gehweg)', () {
    final run = ValhallaFormat.costing(RouteDiscipline.run, RouteVariant.balanced).options;
    expect(run['walkway_factor'], lessThan(1));
    expect(run['sidewalk_factor'], greaterThan(1));
    expect(run['driveway_factor'], greaterThan(1));
    final green = ValhallaFormat.costing(RouteDiscipline.run, RouteVariant.green).options;
    expect(green['walkway_factor'] as double, lessThan(run['walkway_factor']! as double));
  });

  test('Anzeige', () {
    expect(RouteFormat.distance(850), '850 m');
    expect(RouteFormat.distance(10249), '10,2 km');
    expect(RouteFormat.distance(124400), '124 km');
    expect(RouteFormat.duration(const Duration(minutes: 48)), '48 min');
    expect(RouteFormat.duration(const Duration(minutes: 65)), '1:05 h');
    expect(RouteFormat.elevation(179.6), '180 hm');
  });

  test('Einstellungen des Planers', () {
    expect(RoutePlannerSettings().explorationEnabled, isFalse);
    final settings = RoutePlannerSettings(
      explorationEnabled: true,
      discipline: RouteDiscipline.gravel,
      shape: RouteShape.direction,
      distanceKilometers: 42,
      elevationGain: 300,
    );
    final restored = RoutePlannerSettings.fromJson(jsonDecode(jsonEncode(settings.toJson())))!;
    expect(restored.toJson(), settings.toJson());
  });

  group('Kartendienste über den eigenen Server', () {
    test('Freigaben aus /v1/health: nur ausdrücklich Freigegebenes, sonst nichts', () {
      final some = MapServices.fromHealth({
        'maps': {
          'tiles': true,
          'roundTrip': true,
          'store': {'route': true, 'height': 'true', 'tiles': false},
        },
      });
      expect(some.route, isTrue);
      expect([some.height, some.surface, some.tiles, some.roundTrip], everyElement(isFalse));
      for (final health in [
        null,
        {'ok': true},
        {
          'maps': {'tiles': true},
        },
      ]) {
        final none = MapServices.fromHealth(health);
        expect([none.route, none.places, none.features, none.tiles], everyElement(isFalse));
      }
    });

    test('Anfragen tragen nur Werte, keine Abfragesprache', () {
      const center = GeoPoint(52.52, 13.405);
      expect(
        WorkerRoutingFormat.area(center, 3000, {
          RoutePreference.nature,
          RoutePreference.paved,
        }, discipline: RouteDiscipline.run),
        {
          'kind': 'area',
          'center': [52.52, 13.405],
          'radius': 3000,
          'wishes': ['nature'],
        },
      );
      expect(WorkerRoutingFormat.area(center, 3000, {RoutePreference.paved}, discipline: RouteDiscipline.run), isNull);
      final pois = WorkerRoutingFormat.pois(const [center, GeoPoint(52.54, 13.5)], {PoiKind.water}).single;
      expect(pois['kinds'], ['water']);
      expect(pois['box'], [closeTo(52.518, 1e-9), closeTo(13.403, 1e-9), closeTo(52.542, 1e-9), closeTo(13.502, 1e-9)]);
      expect(MapOperation.route.path, 'v1/routing/route');
    });

    test('Lange Strecke: Punkte unterwegs in mehreren Kästen, sehr lange als Fehler', () {
      const start = GeoPoint(52.52, 13.405);
      final far = Geo.destination(start, 180, 500000);
      final boxes = [
        for (final body in WorkerRoutingFormat.pois([start, far], {PoiKind.water})) body['box']! as List<double>,
      ];
      expect(boxes.length, inInclusiveRange(3, WorkerRoutingFormat.maxBoxes));
      for (final box in boxes) {
        expect(box[2] - box[0], lessThan(2));
        expect(box[3] - box[1], lessThan(2));
      }
      expect(boxes.first[2], greaterThan(start.latitude));
      expect(boxes.last[0], lessThan(far.latitude));
      for (var index = 1; index < boxes.length; index++) {
        expect(boxes[index][2], greaterThan(boxes[index - 1][0]));
      }
      expect(
        () => WorkerRoutingFormat.pois([start, Geo.destination(start, 180, 1500000)], {PoiKind.water}),
        throwsA(isA<RoutingUnavailable>()),
      );
    });

    test('Mehr Wegpunkte als der Router annimmt: Teile schließen aneinander an', () {
      final points = [for (var step = 0; step < 16; step++) GeoPoint(52 + step / 100, 13)];
      final parts = WorkerRoutingFormat.routeParts(points);
      expect(parts.map((part) => part.length), [10, 7]);
      expect(parts.first.last, parts.last.first);
      expect(parts.last.last, points.last);
      expect(WorkerRoutingFormat.routeParts(points.sublist(0, 10)), hasLength(1));
      expect(WorkerRoutingFormat.routeParts(points.sublist(0, 2)), hasLength(1));
    });

    test('Name des Anbieters kommt vom Server', () {
      final json = {
        'trip': {
          'legs': [
            {
              'shape': Geo.encodePolyline(const [GeoPoint(52.52, 13.405), GeoPoint(52.53, 13.41)]),
            },
          ],
        },
      };
      expect(ValhallaFormat.parseRoute(json).engine, ValhallaFormat.engineName);
      expect(ValhallaFormat.parseRoute({...json, 'engine': 'Anbieter'}).engine, 'Anbieter');
    });
  });
}
