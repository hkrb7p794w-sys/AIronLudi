// Höhenmeter früher gespeicherter Routen neu berechnen.
import 'package:aironludi/data/db/database.dart';
import 'package:aironludi/data/repositories/route_repository.dart';
import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/services/routing/route_height_refresh.dart';
import 'package:aironludi/services/routing/route_stores.dart';
import 'package:coach_core/coach_core.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

/// Geländemodell: zwei Hügel je 30 m auf gut 2 km gerader Straße.
final class _Terrain implements RoutingBackend {
  bool fail = false;
  bool gaps = false;
  int calls = 0;

  @override
  Future<RoutedPath> route(
    List<GeoPoint> waypoints, {
    required RouteDiscipline discipline,
    required RouteVariant variant,
    double? elevationGain,
    double? distanceMeters,
    Set<RoutePreference> preferences = const {},
  }) => throw UnimplementedError();

  @override
  Future<List<double?>> elevations(List<GeoPoint> points) async {
    calls++;
    if (fail) throw const RoutingUnavailable('Kein Netz');
    return [
      for (final (index, point) in points.indexed)
        if (gaps && index.isOdd)
          null
        else
          () {
            final share = ((point.latitude - 50) / 0.01) % 1;
            return 100 + 60 * (share < 0.5 ? share : 1 - share);
          }(),
    ];
  }
}

PlannedRoute _route(String id, {DateTime? created}) {
  const points = [GeoPoint(50, 8, elevation: 100), GeoPoint(50.02, 8, elevation: 100)];
  return PlannedRoute(
    id: id,
    username: 'anna',
    name: 'Route $id',
    request: RouteRequest(
      discipline: RouteDiscipline.run,
      shape: RouteShape.loop,
      start: points.first,
      distanceMeters: 2200,
    ),
    variant: RouteVariant.balanced,
    points: points,
    engine: 'Test',
    createdAt: created ?? DateTime.utc(2026, 11),
    garminCourseID: 7,
  );
}

void main() {
  late CoachDatabase db;
  late SettingsStore settings;
  late RouteStore store;
  late _Terrain terrain;

  RouteStore open() => RouteStore(settings, username: 'anna', routes: RouteRepository(db));

  setUp(() async {
    db = CoachDatabase(NativeDatabase.memory());
    settings = await SettingsStore.open(db);
    store = open();
    await store.ready;
    terrain = _Terrain();
  });

  tearDown(() async {
    await settings.close();
    await db.close();
  });

  test('fehlende Hügel kommen zurück; Verlauf, Name, Reihenfolge und Kurs bleiben; nur einmal', () async {
    await store.save(_route('alt'));
    await store.save(_route('neu', created: DateTime.utc(2026, 12, 24)));
    final before = store.route('alt')!;
    expect(before.stats.ascentMeters, 0);

    final refresh = RouteHeightRefresh(store, terrain);
    expect(refresh.pending.map((route) => route.id), ['alt'], reason: 'neue Routen stimmen schon');
    await refresh.run();
    final after = store.route('alt')!;
    expect(after.stats.ascentMeters, closeTo(60, 6));
    expect(after.stats.distanceMeters, closeTo(before.stats.distanceMeters, 1));
    expect(after.points.first.latitude, 50);
    expect(after.points.last.latitude, closeTo(50.02, 1e-6));
    expect(after.name, before.name);
    expect(after.garminCourseID, 7);
    expect(after.duration, greaterThan(before.duration));
    expect([for (final route in store.routes) route.id], ['neu', 'alt']);
    expect(refresh.message, '1 Route neu berechnet.');
    expect(refresh.pending, isEmpty);

    // Auch nach dem Neustart erledigt.
    final reopened = open();
    await reopened.ready;
    expect(reopened.route('alt')!.stats.ascentMeters, closeTo(60, 6));
    expect(RouteHeightRefresh(reopened, terrain).pending, isEmpty);
  });

  test('ohne Netz oder mit Lücken bleibt alles, wie es ist', () async {
    for (final id in ['a', 'b', 'c']) {
      await store.save(_route(id));
    }
    final refresh = RouteHeightRefresh(store, terrain..fail = true);
    await refresh.run();
    expect(terrain.calls, 2, reason: 'nach zwei Fehlern ist Schluss');
    expect(refresh.pending, hasLength(3));
    expect(refresh.message, startsWith('0 von 3 neu berechnet.'));
    terrain
      ..fail = false
      ..gaps = true;
    await refresh.run();
    expect(refresh.pending, hasLength(3));
    expect(store.route('a')!.stats.ascentMeters, 0);
  });
}
