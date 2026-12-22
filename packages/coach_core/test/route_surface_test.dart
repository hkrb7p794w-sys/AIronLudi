// Untergrund und Schwierigkeit (neu in AIronLudi, keine Swift-Vorlage): Valhalla `trace_attributes`, Anteile je
// Belag und Wegart, Schwierigkeit aus Kondition und Technik.
import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

const start = GeoPoint(52.5, 13.4);

/// Gerade nach Norden, [meters] lang, Punkte alle 10 m; Höhe aus [elevation] (Meter ab Start → Höhe).
List<GeoPoint> line(double meters, {double Function(double meters)? elevation}) => [
  for (var at = 0.0; at <= meters; at += 10)
    GeoPoint(
      Geo.destination(start, 0, at).latitude,
      Geo.destination(start, 0, at).longitude,
      elevation: elevation?.call(at),
    ),
];

Map<String, Object?> edge(
  double km, {
  String surface = 'paved_smooth',
  String use = 'road',
  String? roadClass,
  int sac = 0,
}) => {'length': km, 'surface': surface, 'use': use, 'road_class': ?roadClass, 'sac_scale': sac};

void main() {
  group('Belag und Wegart aus Valhalla', () {
    test('Belag', () {
      expect(SurfaceKind.fromValhalla('paved_smooth'), SurfaceKind.asphalt);
      expect(SurfaceKind.fromValhalla('paved'), SurfaceKind.asphalt);
      expect(SurfaceKind.fromValhalla('paved_rough'), SurfaceKind.cobbles);
      expect(SurfaceKind.fromValhalla('compacted'), SurfaceKind.compacted);
      expect(SurfaceKind.fromValhalla('gravel'), SurfaceKind.gravel);
      expect(SurfaceKind.fromValhalla('dirt'), SurfaceKind.natural);
      expect(SurfaceKind.fromValhalla('path'), SurfaceKind.natural);
      expect(SurfaceKind.fromValhalla(null), SurfaceKind.unknown);
    });

    test('Wegart', () {
      expect(WayType.fromValhalla(use: 'cycleway'), WayType.cycleway);
      expect(WayType.fromValhalla(use: 'road', roadClass: 'primary'), WayType.mainRoad);
      expect(WayType.fromValhalla(use: 'road', roadClass: 'primary', cycleLane: 'separated'), WayType.cycleway);
      expect(WayType.fromValhalla(use: 'road', roadClass: 'residential'), WayType.minorRoad);
      expect(WayType.fromValhalla(use: 'road', roadClass: 'tertiary'), WayType.road);
      expect(WayType.fromValhalla(use: 'footway', surface: SurfaceKind.natural), WayType.path);
      expect(WayType.fromValhalla(use: 'footway', sacScale: 1), WayType.path);
      expect(WayType.fromValhalla(use: 'footway', sacScale: 3), WayType.alpinePath);
      expect(WayType.fromValhalla(use: 'track'), WayType.track);
      expect(WayType.fromValhalla(use: 'footway'), WayType.footway);
      expect(WayType.fromValhalla(use: 'steps'), WayType.steps);
      expect(WayType.fromValhalla(use: 'ferry'), WayType.ferry);
      expect(WayType.fromValhalla(use: 'other'), WayType.other);
    });
  });

  group('ValhallaTraceFormat', () {
    test('Anfrage: Linie verdichtet, Profil je Disziplin, nur nötige Merkmale', () {
      final sparse = [start, Geo.destination(start, 0, 1000)];
      final body = ValhallaTraceFormat.body(sparse, discipline: RouteDiscipline.run);
      expect(body['costing'], 'pedestrian');
      expect(body['shape_match'], 'map_snap');
      expect((body['filters']! as Map)['attributes'], contains('edge.surface'));
      final points = Geo.decodePolyline(body['encoded_polyline']! as String);
      expect(points.length, greaterThanOrEqualTo(34));
      expect(ValhallaTraceFormat.body(sparse, discipline: RouteDiscipline.gravel)['costing'], 'bicycle');
    });

    test('lange Routen in Stücken mit gemeinsamem Übergangspunkt', () {
      final points = [for (var km = 0; km <= 250; km += 1) Geo.destination(start, 90, km * 1000.0)];
      final chunks = ValhallaTraceFormat.chunks(points);
      expect(chunks.length, 3);
      expect(chunks[0].last, chunks[1].first);
      expect(Geo.length(chunks[0]), lessThanOrEqualTo(ValhallaTraceFormat.maxChunkMeters + 1000));
    });

    test('Antwort: Stücke auf die eigene Länge gestreckt und zusammengefasst', () {
      final segments = ValhallaTraceFormat.parse({
        'edges': [
          edge(0.4, roadClass: 'residential'),
          edge(0.1, roadClass: 'residential'),
          edge(0.5, surface: 'gravel', use: 'track'),
        ],
      }, lengthMeters: 2000);
      final surface = RouteSurface(segments);
      expect(surface.segments.length, 2);
      expect(surface.totalMeters, closeTo(2000, 0.01));
      expect(surface.segments.first.endMeters, closeTo(1000, 0.01));
      expect(surface.surfaces.map((share) => share.kind), [SurfaceKind.asphalt, SurfaceKind.gravel]);
      expect(surface.ways.first.fraction, closeTo(0.5, 0.001));
    });

    test('Fehler: kein Weg (4xx) oder Dienst gestört', () {
      expect(
        () => ValhallaTraceFormat.parse({'error_code': 444, 'error': 'Map Match failed'}, lengthMeters: 1),
        throwsA(isA<NoRouteFound>()),
      );
      expect(() => ValhallaTraceFormat.parse('kaputt', lengthMeters: 1), throwsA(isA<RoutingUnavailable>()));
    });
  });

  group('RouteDifficulty', () {
    test('kurzer flacher Lauf ist leicht', () {
      final difficulty = RouteDifficulty.of(
        discipline: RouteDiscipline.run,
        points: line(5000, elevation: (_) => 40),
      );
      expect(difficulty.level, DifficultyLevel.easy);
      expect(difficulty.reasons.first, startsWith('5,0 km und'));
      expect(difficulty.fitnessText, 'Für jedes Fitnesslevel');
      expect(difficulty.techniqueText, 'Gut begehbare Wege');
    });

    test('Leistungskilometer: zu Fuß 100 hm = 1 km, mit dem Rad 40 hm = 1 km', () {
      expect(RouteDifficulty.effortKilometers(RouteDiscipline.run, 10000, 500), 15);
      expect(RouteDifficulty.effortKilometers(RouteDiscipline.roadBike, 80000, 1000), 105);
    });

    test('Kondition nach den Grenzen der Disziplin', () {
      expect(
        RouteDifficulty.of(discipline: RouteDiscipline.run, points: line(18000)).fitness,
        DifficultyLevel.moderate,
      );
      expect(RouteDifficulty.of(discipline: RouteDiscipline.walk, points: line(18000)).fitness, DifficultyLevel.hard);
      expect(
        RouteDifficulty.of(discipline: RouteDiscipline.roadBike, points: line(18000)).fitness,
        DifficultyLevel.easy,
      );
    });

    test('steile Stücke machen die Technik schwerer', () {
      // 300 m mit 12 % Steigung, sonst flach.
      double ramp(double at) => at < 1000 ? 0 : (at < 1300 ? (at - 1000) * 0.12 : 36);
      final bike = RouteDifficulty.of(
        discipline: RouteDiscipline.roadBike,
        points: line(3000, elevation: ramp),
      );
      expect(bike.steepestPercent, closeTo(12, 1.5));
      expect(bike.technique, DifficultyLevel.moderate);
      expect(bike.reasons.any((reason) => reason.startsWith('Steile Stücke')), isTrue);
      final run = RouteDifficulty.of(
        discipline: RouteDiscipline.run,
        points: line(3000, elevation: ramp),
      );
      expect(run.technique, DifficultyLevel.easy);
    });

    test('ohne Höhen keine Steilheit', () {
      expect(RouteDifficulty.steepestGrade(line(2000)), isNull);
    });

    test('Rennrad: unbefestigte Anteile', () {
      final points = line(10000);
      RouteSurface surface(double gravelKm) => RouteSurface(
        ValhallaTraceFormat.parse({
          'edges': [edge(10 - gravelKm), edge(gravelKm, surface: 'gravel', use: 'track')],
        }, lengthMeters: 10000),
      );
      expect(
        RouteDifficulty.of(discipline: RouteDiscipline.roadBike, points: points, surface: surface(1)).technique,
        DifficultyLevel.moderate,
      );
      final hard = RouteDifficulty.of(discipline: RouteDiscipline.roadBike, points: points, surface: surface(3));
      expect(hard.technique, DifficultyLevel.hard);
      expect(hard.reasons, contains('30 % unbefestigt – mit dem Rennrad mühsam'));
      // Gravel stört Schotter nicht.
      expect(
        RouteDifficulty.of(discipline: RouteDiscipline.gravel, points: points, surface: surface(3)).technique,
        DifficultyLevel.easy,
      );
    });

    test('zu Fuß: Bergwege nach SAC-Skala', () {
      final surface = RouteSurface(
        ValhallaTraceFormat.parse({
          'edges': [edge(1, use: 'footway', surface: 'path', sac: 3), edge(2, use: 'footway')],
        }, lengthMeters: 3000),
      );
      expect(surface.maxSacScale(), 3);
      final difficulty = RouteDifficulty.of(discipline: RouteDiscipline.walk, points: line(3000), surface: surface);
      expect(difficulty.level, DifficultyLevel.hard);
      expect(difficulty.reasons, contains('Anspruchsvolle Bergwege (SAC 3)'));
    });
  });

  test('Linien je Kategorie zum Hervorheben auf der Karte', () {
    final points = line(3000);
    final surface = RouteSurface(
      ValhallaTraceFormat.parse({
        'edges': [edge(1), edge(1, surface: 'gravel', use: 'track'), edge(1)],
      }, lengthMeters: 3000),
    );
    final asphalt = surface.lines(points, (segment) => segment.surface == SurfaceKind.asphalt);
    expect(asphalt.length, 2);
    expect(Geo.length(asphalt.first), closeTo(1000, 1));
    final gravel = surface.lines(points, (segment) => segment.surface == SurfaceKind.gravel).single;
    expect(Geo.distance(gravel.first, points.first), closeTo(1000, 1));
    expect(Geo.length(gravel), closeTo(1000, 1));
  });
}
