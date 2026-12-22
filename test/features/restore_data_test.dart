// Fehlende Fahrten zurückholen und Höhenmeter neu berechnen: die beiden Bereiche in der App.
import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/indoor/indoor_providers.dart';
import 'package:aironludi/features/indoor/indoor_screen.dart';
import 'package:aironludi/features/routes/routes_screen.dart';
import 'package:aironludi/services/routing/routing_providers.dart';
import 'package:aironludi/services/trainer/ride_restore.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../app_test.dart';
import 'route_planner_screen_test.dart' show FakeRouting;

RideRecording _ride() => RideRecording(
  title: RideRestore.title,
  samples: [
    for (var second = 1; second <= 120; second++)
      RideSample(
        power: 200,
        speed: 9,
        distance: second * 9.0,
        time: DateTime.utc(2026, 12, 1, 17).add(Duration(seconds: second)),
      ),
  ],
);

void main() {
  Future<ProviderContainer> open(WidgetTester tester, Widget screen, List<dynamic> overrides) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(await tester.runAsync(() => app(onboarded: true, overrides: overrides.cast())) as Widget);
    await tester.pumpAndSettle();
    final element = tester.element(find.byType(LiquidTabBar));
    Navigator.of(element, rootNavigator: true).push(MaterialPageRoute<void>(builder: (_) => screen)).ignore();
    await tester.pumpAndSettle();
    return ProviderScope.containerOf(element);
  }

  testWidgets('AIronQuads: fehlende Fahrt ansehen und zurückholen', (tester) async {
    final ride = _ride();
    final id = ride.activity().id;
    final container = await open(tester, const IndoorScreen(), [
      lostRidesProvider.overrideWith((ref) async => [LostRide(id: id, recording: ride)]),
    ]);
    final entry = find.byKey(const ValueKey('quads:fehlende'));
    await tester.scrollUntilVisible(entry, 300, scrollable: find.byType(Scrollable).last);
    await tester.ensureVisible(entry);
    await tester.pumpAndSettle();
    expect(find.text('1 Fahrt fehlt im Verlauf'), findsOneWidget);
    await tester.tap(entry);
    await tester.pumpAndSettle();
    expect(find.textContaining('2 min · 1,1 km · Ø 200 W'), findsOneWidget);
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

    // Abgewählt gibt es nichts zurückzuholen.
    await tester.tap(find.byKey(ValueKey('quads:fehlt-$id')));
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(find.byKey(const ValueKey('quads:zurueckholen'))).onPressed, isNull);
    await tester.tap(find.byKey(ValueKey('quads:fehlt-$id')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('quads:zurueckholen')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
    final stored = await tester.runAsync(() => container.read(activityRepositoryProvider).byID(id));
    expect(stored?.averagePower, 200);
    expect(find.text('Die Fahrten stehen wieder im Verlauf.'), findsOneWidget);
  });

  testWidgets('Routen: Höhenmeter neu berechnen', (tester) async {
    final container = await open(tester, const RoutesScreen(), [
      routingBackendProvider.overrideWithValue(FakeRouting()),
    ]);
    expect(find.text('Höhenmeter neu berechnen'), findsNothing);
    const points = [GeoPoint(50, 8, elevation: 10), GeoPoint(50.02, 8, elevation: 10)];
    final store = container.read(routeStoreProvider);
    await tester.runAsync(
      () => store.save(
        PlannedRoute(
          id: 'alt',
          username: store.username,
          name: 'Hausrunde',
          request: RouteRequest(
            discipline: RouteDiscipline.run,
            shape: RouteShape.loop,
            start: points.first,
            distanceMeters: 2200,
          ),
          variant: RouteVariant.balanced,
          points: points,
          engine: 'Test',
          createdAt: DateTime.utc(2026, 11),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final entry = find.byKey(const ValueKey('routen:hoehen'));
    await tester.scrollUntilVisible(entry, 200, scrollable: find.byType(Scrollable).last);
    await tester.ensureVisible(entry);
    await tester.pumpAndSettle();
    expect(find.text('Für 1 Route'), findsOneWidget);
    await tester.tap(entry);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
    expect(find.text('1 Route neu berechnet.'), findsOneWidget);
    expect(store.route('alt')!.points.first.elevation, 50);
  });
}
