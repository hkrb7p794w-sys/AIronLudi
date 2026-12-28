import 'dart:async';

import 'package:aironludi/app/edition.dart';
import 'package:aironludi/features/routes/exploration_screen.dart';
import 'package:aironludi/features/routes/follow_route_screen.dart';
import 'package:aironludi/features/routes/my_location.dart';
import 'package:aironludi/features/routes/route_draw_screen.dart';
import 'package:aironludi/features/routes/route_parts.dart';
import 'package:aironludi/features/routes/route_planner_screen.dart';
import 'package:aironludi/services/routing/routing_providers.dart';
import 'package:aironludi/services/routing/worker_maps.dart';
import 'package:aironludi/services/store/subscription_service.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../app_test.dart' show app;
import '../support/fake_store.dart';
import '../support/inter_font.dart';
import '../support/map_attribution.dart';
import 'route_planner_screen_test.dart' show FakeLocation, FakeRouting, FakeWeather;

const _start = GeoPoint(52.52, 13.405);

final _route = PlannedRoute(
  id: 'r',
  username: 'anna',
  name: 'Seerunde',
  request: const RouteRequest(
    discipline: RouteDiscipline.run,
    shape: RouteShape.drawn,
    start: _start,
    distanceMeters: 1100,
  ),
  variant: RouteVariant.balanced,
  points: const [_start, GeoPoint(52.53, 13.405)],
  engine: 'Kartenanbieter',
  createdAt: DateTime.utc(2026, 12, 22),
);

void main() {
  setUpAll(() async {
    await initializeDateFormatting('de_DE');
    await loadInter();
  });

  late FakeLocation location;

  Future<void> open(
    WidgetTester tester,
    AppEdition edition,
    double textScale,
    Widget screen, {
    RouteDirections directions = RouteDirections.empty,
  }) async {
    location = FakeLocation();
    OsmTiles.cacheDisabled = true;
    AppTerms.edition = edition;
    addTearDown(() => AppTerms.edition = AppEdition.private);
    tester.view.physicalSize = const Size(720, 1280);
    tester.view.devicePixelRatio = 2;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final tiles = WorkerTiles(base: Uri.parse('https://w.example'), token: 't');
    final scope = await tester.runAsync(
      () => app(
        onboarded: true,
        overrides: [
          editionProvider.overrideWithValue(edition),
          appStoreProvider.overrideWith((ref) => FakeStore()),
          releasedMapServicesProvider.overrideWith((ref) async => MapServices.all),
          routingBackendProvider.overrideWithValue(FakeRouting()),
          locationSourceProvider.overrideWithValue(location),
          weatherSourceProvider.overrideWithValue(FakeWeather()),
          routeDirectionsProvider.overrideWith((ref, route) async => directions),
          routeSurfaceProvider.overrideWith((ref, route) async => RouteSurface.empty),
          routePoisProvider.overrideWith((ref, route) async => const []),
          workerTilesProvider.overrideWith((ref) async => tiles),
          streetTilesProvider.overrideWith((ref) async => null),
        ],
      ),
    );
    await tester.pumpWidget(scope!);
    await tester.pumpAndSettle();
    unawaited(
      Navigator.of(tester.element(find.byType(LiquidTabBar))).push(MaterialPageRoute<void>(builder: (_) => screen)),
    );
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump(const Duration(milliseconds: 150));
    }
  }

  final screens = <String, Widget Function()>{
    'Routenplaner': () => const RoutePlannerScreen(),
    'Karte im Vollbild': () => FullscreenRouteMap(start: _start, routes: [_route, _route]),
    'Route folgen': () => FollowRouteScreen(route: _route),
    'Meine Karte': () => const ExplorationScreen(),
  };
  for (final edition in [AppEdition.private, AppEdition.store]) {
    for (final textScale in [1.0, 1.3, 2.0]) {
      final name = '${edition.name}, Schrift $textScale';

      testWidgets('Zeichnen ($name): Quellenangabe frei, auch mit gewähltem Punkt', (tester) async {
        await open(tester, edition, textScale, const RouteDrawScreen(start: _start));
        expectReadableAttribution(tester);
        final center = tester.getCenter(find.byType(FlutterMap));
        await tester.tapAt(center + const Offset(60, -60));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump(const Duration(milliseconds: 400));
        expectReadableAttribution(tester);
        await tester.tapAt(center + const Offset(60, -60));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.byTooltip('Punkt löschen'), findsOneWidget);
        expectReadableAttribution(tester);
      });

      for (final MapEntry(key: title, value: screen) in screens.entries) {
        testWidgets('$title ($name): Quellenangabe frei', (tester) async {
          await open(tester, edition, textScale, screen());
          expectReadableAttribution(tester);
        });
      }

      testWidgets('Route folgen ($name): Werte einzeilig, „Beenden“ erreichbar', (tester) async {
        const directions = RouteDirections([
          RouteManeuver(type: ManeuverType.sharpRight, atMeters: 600),
        ], fromStreetData: true);
        await open(tester, edition, textScale, FollowRouteScreen(route: _route), directions: directions);
        location.positions.add(_start);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.byType(ManeuverBanner), findsOneWidget);
        expectReadableAttribution(tester);
        await tester.pump();
        final ownPosition = find
            .descendant(of: find.byType(MyLocationLayer), matching: find.byType(DecoratedBox))
            .first;
        expectInFreeArea(tester, ownPosition, above: find.byType(ManeuverBanner));
        await tester.tap(find.byTooltip('Mein Standort'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expectInFreeArea(tester, ownPosition, above: find.byType(ManeuverBanner));
        for (final metric in find.byType(LiquidMetric).evaluate()) {
          expectWholeLines(tester, find.byWidget(metric.widget));
        }
        await tester.tap(find.byTooltip('Beenden'));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(find.byType(FollowRouteScreen), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
