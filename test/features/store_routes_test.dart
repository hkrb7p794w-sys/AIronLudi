import 'dart:async';

import 'package:aironludi/app/edition.dart';
import 'package:aironludi/features/routes/address_field.dart';
import 'package:aironludi/features/routes/offline_map_card.dart';
import 'package:aironludi/features/routes/route_detail_screen.dart';
import 'package:aironludi/features/routes/route_draw_screen.dart';
import 'package:aironludi/features/routes/route_for_slot.dart';
import 'package:aironludi/features/routes/route_parts.dart';
import 'package:aironludi/features/routes/route_planner_controller.dart';
import 'package:aironludi/features/routes/route_planner_screen.dart';
import 'package:aironludi/features/routes/routes_screen.dart';
import 'package:aironludi/features/settings/discipline_settings.dart';
import 'package:aironludi/features/settings/legal_screen.dart';
import 'package:aironludi/services/routing/routing_providers.dart';
import 'package:aironludi/services/routing/worker_maps.dart';
import 'package:aironludi/services/store/subscription_service.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../app_test.dart' show app;
import '../support/fake_store.dart';
import 'route_planner_screen_test.dart' show FakeRouting, FakeWeather;

const _start = GeoPoint(52.52, 13.405);

final class _FlatRouting implements RoutingBackend {
  final _routing = FakeRouting();

  @override
  Future<RoutedPath> route(
    List<GeoPoint> waypoints, {
    required RouteDiscipline discipline,
    required RouteVariant variant,
    double? elevationGain,
    double? distanceMeters,
    Set<RoutePreference> preferences = const {},
  }) async {
    final path = await _routing.route(waypoints, discipline: discipline, variant: variant);
    return RoutedPath(
      points: [for (final point in path.points) GeoPoint(point.latitude, point.longitude)],
      distanceMeters: path.distanceMeters,
      engine: path.engine,
    );
  }

  @override
  Future<List<double?>> elevations(List<GeoPoint> points) async => [for (final _ in points) null];
}

void main() {
  setUpAll(() => initializeDateFormatting('de_DE'));

  Future<ProviderContainer> start(
    WidgetTester tester, {
    AppEdition edition = AppEdition.store,
    MapServices released = MapServices.none,
    WorkerTiles? tiles,
    Future<MapServices> Function()? services,
    RoutingBackend? routing,
  }) async {
    OsmTiles.cacheDisabled = true;
    AppTerms.edition = edition;
    addTearDown(() => AppTerms.edition = AppEdition.private);
    tester.view.physicalSize = const Size(1170, 9000);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final scope = await tester.runAsync(
      () => app(
        onboarded: true,
        overrides: [
          editionProvider.overrideWithValue(edition),
          appStoreProvider.overrideWith((ref) => FakeStore()),
          releasedMapServicesProvider.overrideWith((ref) => services?.call() ?? Future.value(released)),
          routingBackendProvider.overrideWithValue(routing ?? FakeRouting()),
          weatherSourceProvider.overrideWithValue(FakeWeather()),
          routeDirectionsProvider.overrideWith((ref, route) async => RouteDirections.empty),
          routeSurfaceProvider.overrideWith((ref, route) async => RouteSurface.empty),
          routePoisProvider.overrideWith((ref, route) async => const []),
          workerTilesProvider.overrideWith((ref) async => tiles),
          streetTilesProvider.overrideWith((ref) async => null),
        ],
      ),
    );
    await tester.pumpWidget(scope!);
    await tester.pumpAndSettle();
    return ProviderScope.containerOf(tester.element(find.byType(LiquidTabBar)));
  }

  Future<void> push(WidgetTester tester, Widget screen) async {
    unawaited(
      Navigator.of(tester.element(find.byType(LiquidTabBar, skipOffstage: false)))
          .push(MaterialPageRoute<void>(builder: (_) => screen)),
    );
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump(const Duration(milliseconds: 150));
    }
  }

  Future<void> saveRoute(WidgetTester tester, ProviderContainer container) async {
    final store = container.read(routeStoreProvider);
    unawaited(
      store.save(
        PlannedRoute(
          id: 'r',
          username: store.username,
          name: 'Seerunde',
          request: const RouteRequest(
            discipline: RouteDiscipline.run,
            shape: RouteShape.drawn,
            start: _start,
            distanceMeters: 1100,
          ),
          variant: RouteVariant.balanced,
          points: const [_start, GeoPoint(52.53, 13.405)],
          engine: '',
          createdAt: DateTime.utc(2026, 12, 22),
        ),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(store.openRoutes, hasLength(1));
  }

  Widget unit() => Scaffold(
    body: ListView(
      children: [
        RouteForUnitSection(
          unitID: 'u',
          day: CalendarDay.today(),
          title: 'Dauerlauf',
          isBike: false,
          isRun: true,
          minutes: 60,
        ),
        const RunRouteSettingsSection(),
      ],
    ),
  );

  final cases = {
    'privat': (AppEdition.private, MapServices.none, true),
    'Store mit Routenberechnung': (AppEdition.store, MapServices.all, true),
    'Store ohne Routenberechnung': (AppEdition.store, MapServices.none, false),
  };
  for (final MapEntry(key: name, value: (edition, released, planner)) in cases.entries) {
    final shown = planner ? findsOneWidget : findsNothing;
    final hidden = planner ? findsNothing : findsOneWidget;

    testWidgets('$name: ${planner ? 'Planer und Vorschläge da' : 'ohne Planer, mit GPX und Zeichnen'}', (tester) async {
      final container = await start(tester, edition: edition, released: released);
      await saveRoute(tester, container);
      await push(tester, unit());
      expect(find.text('Route dazu planen'), shown);
      expect(find.text('Routen zu geplanten Läufen vorschlagen'), shown);
      await push(tester, const RoutesScreen());
      expect(find.text('Neue Route planen'), shown);
      expect(find.text('Route zeichnen'), hidden);
      expect(find.text('GPX-Datei laden'), findsOneWidget);
      expect(find.text('Seerunde'), findsOneWidget);
      await tester.tap(find.text(planner ? 'Neue Route planen' : 'Route zeichnen'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(RoutePlannerScreen), shown);
      expect(find.byType(RouteDrawScreen), hidden);
    });

    testWidgets('$name: Route folgen bleibt, Untergrund ${planner ? 'da' : 'weg'}', (tester) async {
      final container = await start(tester, edition: edition, released: released);
      await saveRoute(tester, container);
      await push(tester, const RouteDetailScreen(routeID: 'r'));
      expect(find.text('Route folgen'), findsOneWidget);
      expect(find.text('Untergrund & Schwierigkeit'), shown);
      expect(find.text('Schwierigkeit'), hidden);
      expect(find.text('Wegdaten: OpenStreetMap'), shown);
      expect(find.text('Gut begehbare Wege'), shown);
      expect(find.text('Anstieg'), shown);
      expect(find.text('Kein Höhenprofil verfügbar'), shown);
      expect(find.text('Gezeichnet'), findsOneWidget);
    });
  }

  testWidgets('Planer: Der Hinweis auf der Karte folgt der Freigabe, sobald sie da ist', (tester) async {
    final released = Completer<MapServices>();
    await start(tester, services: () => released.future);
    await push(tester, const RoutePlannerScreen());
    expect(find.text('Start: Standort nutzen oder Karte lange drücken.'), findsOneWidget);
    released.complete(MapServices.all);
    for (var frame = 0; frame < 4; frame++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
    expect(find.text('Start: Adresse eingeben, Standort nutzen oder Karte lange drücken.'), findsOneWidget);
    expect(find.text('Start: Standort nutzen oder Karte lange drücken.'), findsNothing);
  });

  for (final height in [false, true]) {
    testWidgets('Planer: Höhendiagramm ${height ? 'mit' : 'nicht ohne'} Höhendienst', (tester) async {
      final container = await start(
        tester,
        released: MapServices(route: true, height: height),
        routing: _FlatRouting(),
      );
      await push(tester, const RoutePlannerScreen());
      container.read(routePlannerControllerProvider).placePin(_start);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.text('Routen vorschlagen'));
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 300));
      }
      expect(find.text('Neu würfeln'), findsOneWidget);
      expect(find.byType(ElevationProfileChart), height ? findsOneWidget : findsNothing);
    });
  }

  testWidgets('Planer ohne Ortssuche: sagt es und nimmt Koordinaten', (tester) async {
    final container = await start(tester, released: const MapServices(route: true));
    await push(tester, const RoutePlannerScreen());
    expect(find.text('Start: Standort nutzen oder Karte lange drücken.'), findsOneWidget);
    expect(find.text('Favorit oder Koordinaten'), findsOneWidget);
    final field = find.descendant(of: find.byType(AddressField), matching: find.byType(TextField)).first;
    await tester.enterText(field, 'Am Markt 5');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('Die Adresssuche ist nicht verfügbar.'), findsOneWidget);
    await tester.enterText(field, '52.52, 13.405');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(find.textContaining('Die Adresssuche ist nicht verfügbar.'), findsNothing);
    expect(container.read(routePlannerControllerProvider).start, _start);
  });

  testWidgets('Zeichnen ohne Routenberechnung verbindet Punkte direkt und fragt keinen Router', (tester) async {
    final container = await start(tester);
    tester.view.physicalSize = const Size(1170, 2532);
    await push(tester, const RouteDrawScreen(start: _start));
    expect(find.byTooltip('Adresse suchen'), findsNothing);
    expect(find.byTooltip('Nächste Punkte als Luftlinie verbinden'), findsNothing);
    expect(find.text('Automatisch'), findsNothing);
    expect(find.text('Anstieg'), findsNothing);
    await tester.tapAt(tester.getCenter(find.byType(FlutterMap)) + const Offset(60, -60));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Sichern'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pump(const Duration(seconds: 1));
    expect(container.read(routeStoreProvider).openRoutes.single.points.length, greaterThanOrEqualTo(2));
    expect((container.read(routingBackendProvider) as FakeRouting).calls, 0);
  });

  final offline = {
    'privat': (AppEdition.private, null, true),
    'Store ohne Kacheln': (AppEdition.store, null, false),
    'Store mit Kacheln': (AppEdition.store, WorkerTiles(base: Uri.parse('https://w.example'), token: 't'), true),
  };
  for (final MapEntry(key: name, value: (edition, tiles, shown)) in offline.entries) {
    testWidgets('Offline-Karte ${shown ? 'da' : 'weg'}: $name', (tester) async {
      final container = await start(tester, edition: edition, released: MapServices.all, tiles: tiles);
      await saveRoute(tester, container);
      await push(tester, const RouteDetailScreen(routeID: 'r'));
      expect(find.byType(OfflineMapCard), findsOneWidget);
      expect(find.text('OFFLINE-KARTE'), shown ? findsOneWidget : findsNothing);
    });
  }

  for (final released in [MapServices.none, MapServices.all]) {
    testWidgets('Rechtliches nennt MapTiler ${released.tiles ? 'mit' : 'nicht ohne'} Freigabe', (tester) async {
      await start(tester, released: released);
      await push(tester, const LegalScreen());
      expect(find.textContaining('OpenFreeMap'), findsOneWidget);
      expect(find.textContaining('MapTiler'), released.tiles ? findsOneWidget : findsNothing);
    });
  }
}
