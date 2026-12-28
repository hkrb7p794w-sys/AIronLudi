import 'dart:convert';

import 'package:aironludi/app/edition.dart';
import 'package:aironludi/data/db/database.dart';
import 'package:aironludi/data/secure/secret_store.dart';
import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/services/ai/ai_client.dart';
import 'package:aironludi/services/http/http_transport.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/services/routing/routing_providers.dart';
import 'package:aironludi/services/routing/routing_service.dart';
import 'package:aironludi/services/routing/worker_maps.dart';
import 'package:aironludi/services/routing/worker_routing.dart';
import 'package:coach_core/coach_core.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _start = GeoPoint(52.52, 13.405);
const _end = GeoPoint(52.53, 13.41);
final _lake = [for (var step = 0; step <= 20; step++) Geo.destination(_start, 90, step * 100.0)];

Map<String, Object?> _health({bool released = true}) => {
  'maps': {
    'tiles': true,
    'roundTrip': true,
    'store': {
      for (final name in ['route', 'height', 'surface', 'directions', 'places', 'features', 'tiles', 'roundTrip'])
        name: released,
    },
  },
};

Object? _answer(HttpRequest request) {
  final body = request.body == null ? null : jsonDecode(utf8.decode(request.body!)) as Map<String, Object?>;
  return switch (request.url.path) {
    '/v1/health' => _health(),
    '/v1/routing/route' => {
      'engine': 'Kartenanbieter',
      'trip': {
        'legs': [
          {
            'shape': Geo.encodePolyline(const [_start, _end]),
          },
        ],
        'summary': {'length': 1.2},
      },
    },
    '/v1/routing/height' => {
      'height': [30, 40],
    },
    '/v1/routing/surface' => {
      'edges': [
        {'length': 1.2, 'surface': 'paved_smooth', 'use': 'cycleway'},
      ],
    },
    '/v1/routing/directions' => {
      'trip': {
        'legs': [
          {
            'maneuvers': [
              {
                'type': 10,
                'length': 0.5,
                'street_names': ['Am Markt'],
              },
            ],
          },
        ],
      },
    },
    '/v1/routing/places' => {
      'features': [
        {
          'geometry': {
            'coordinates': [13.41, 52.53],
          },
          'properties': {'name': 'Am Markt'},
        },
      ],
    },
    '/v1/routing/features' => {
      'elements': switch (body?['kind']) {
        'area' => [
          {
            'type': 'way',
            'tags': {'waterway': 'canal'},
            'geometry': [
              for (final point in _lake) {'lat': point.latitude, 'lon': point.longitude},
            ],
          },
        ],
        'shore' => [
          {'type': 'node', 'lat': 52.5201, 'lon': 13.406},
        ],
        _ => [
          {
            'type': 'node',
            'lat': 52.52,
            'lon': 13.405,
            'tags': {'amenity': 'drinking_water'},
          },
        ],
      },
    },
    _ => null,
  };
}

void main() {
  late CoachDatabase db;
  late SettingsStore settings;
  late List<HttpRequest> requests;
  late (int, Object?) Function(HttpRequest request) handler;
  late AIClient ai;

  setUp(() async {
    db = CoachDatabase(NativeDatabase.memory());
    settings = await SettingsStore.open(db);
    requests = [];
    handler = (request) => (200, _answer(request));
    ai = AIClient(
      secrets: Secrets.memory({SecretKey.aiAppToken: 'app-token'}),
      settings: settings,
      transport: FakeHttpTransport((request) {
        requests.add(request);
        final (status, body) = handler(request);
        return HttpResponse(status, utf8.encode(jsonEncode(body)));
      }),
    );
    await settings.setString(SettingsKeys.workerURL, 'https://w.example');
  });

  tearDown(() async {
    await settings.close();
    await db.close();
  });

  ProviderContainer containerFor(AppEdition edition, {bool storeTest = false}) {
    final container = ProviderContainer(
      overrides: [
        editionProvider.overrideWithValue(edition),
        storeTestProvider.overrideWithValue(storeTest),
        aiClientProvider.overrideWithValue(ai),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  WorkerRouting worker() => WorkerRouting(ai, gate: RateGate(Duration.zero));

  test('Store: jede Kartenanfrage geht ohne Anmeldung an den eigenen Server', () async {
    final container = containerFor(AppEdition.store);
    await container.read(releasedMapServicesProvider.future);
    const points = [_start, _end];

    final path = await container
        .read(routingBackendProvider)
        .route(points, discipline: RouteDiscipline.run, variant: RouteVariant.balanced);
    expect(path.engine, 'Kartenanbieter');
    expect(path.distanceMeters, 1200);
    expect(await container.read(routingBackendProvider).elevations(points), [30, 40]);
    final surface = await container
        .read(routeSurfaceSourceProvider)
        .surface(points, discipline: RouteDiscipline.roadBike);
    expect(surface.isEmpty, isFalse);
    final directions = await container
        .read(routeDirectionsSourceProvider)
        .directions(points, discipline: RouteDiscipline.run);
    expect(directions.fromStreetData, isTrue);
    expect((await container.read(placeSearchProvider).search('Am Markt', near: _start)).single.title, 'Am Markt');
    final pois = await container.read(routePoiSourceProvider).pois(points, kinds: {PoiKind.water});
    expect(pois.single.kind, PoiKind.water);
    final features = await container.read(routeFeatureSourceProvider)!.features(_start, 3000, {RoutePreference.water});
    expect(features.water, isNotEmpty);
    expect(features.attractors, contains(const GeoPoint(52.5201, 13.406)));
    await expectLater(container.read(watchNetworkSourceProvider).network([points]), throwsA(isA<RoutingUnavailable>()));

    expect(requests.map((request) => request.url.path).toSet(), {
      '/v1/health',
      for (final operation in MapOperation.values) '/${operation.path}',
    });
    for (final request in requests) {
      expect(request.url.host, 'w.example');
      expect(request.headers.keys.map((key) => key.toLowerCase()), isNot(contains('authorization')));
    }
  });

  test('privat und in der Testversion bleiben die bisherigen Dienste, ohne Frage nach Freigaben', () {
    for (final container in [containerFor(AppEdition.private), containerFor(AppEdition.store, storeTest: true)]) {
      expect(container.read(mapServicesProvider), same(MapServices.all));
      expect((container.read(routingBackendProvider) as FallbackRoutingBackend).engines.map((engine) => engine.name), [
        ValhallaFormat.engineName,
        BRouterFormat.engineName,
      ]);
      expect(container.read(routeFeatureSourceProvider), isA<OverpassFeatureSource>());
      expect(container.read(placeSearchProvider), isA<OsmPlaceSearch>());
      expect(container.read(routePoiSourceProvider), isA<OverpassPoiSource>());
      expect(container.read(routeSurfaceSourceProvider), isA<ValhallaSurfaceSource>());
      expect(container.read(routeDirectionsSourceProvider), isA<ValhallaDirectionsSource>());
      expect(container.read(watchNetworkSourceProvider), isA<OverpassNetworkSource>());
      expect(container.read(roundTripSourceProvider), isA<WorkerRoundTripSource>());
    }
    expect(requests, isEmpty);
  });

  test('Store ohne Freigabe: Rundwege, Wegdaten und Kacheln bleiben aus', () async {
    handler = (_) => (200, _health(released: false));
    final container = containerFor(AppEdition.store);
    expect((await container.read(releasedMapServicesProvider.future)).route, isFalse);
    expect(container.read(roundTripSourceProvider), isNull);
    expect(container.read(routeFeatureSourceProvider), isNull);
    expect(await WorkerTiles.probe(ai, forStore: true), isNull);
    expect(await WorkerTiles.probe(ai), isNotNull);
    handler = (_) => (200, _health());
    expect(await WorkerTiles.probe(ai, forStore: true), isNotNull);
  });

  test('Tagesdeckel kommt als fertige Meldung, „kein Weg“ als solcher', () async {
    const full = 'Die Routenberechnung ist heute ausgelastet. Morgen geht es weiter.';
    final engine = WorkerRoutingEngine(worker());
    Future<void> route() =>
        engine.route(const [_start, _end], discipline: RouteDiscipline.run, variant: RouteVariant.balanced);

    handler = (_) => (429, {'error': full, 'code': 'maps_quota'});
    await expectLater(
      route(),
      throwsA(
        isA<RoutingUnavailable>()
            .having((error) => error.message, 'message', full)
            .having((error) => error.saysWhatToDo, 'saysWhatToDo', isTrue),
      ),
    );
    handler = (_) => (400, {'error': 'Hier gibt es keinen passenden Weg.', 'code': 'no_route'});
    await expectLater(route(), throwsA(isA<NoRouteFound>()));
  });

  test('gleiche Ortssuche fragt nur einmal, Koordinaten gar nicht', () async {
    final places = WorkerPlaceSearch(worker());
    await places.search('Am Markt');
    await places.search(' Am  Markt ');
    expect((await places.search('52.52, 13.40')).single.point.latitude, 52.52);
    expect(requests, hasLength(1));
  });
}
