// Untergrund & Schwierigkeit: Schwierigkeit sofort, Belag und Wegart mit Anteilen, Fehler mit „Erneut versuchen“.
import 'package:aironludi/features/routes/route_surface_card.dart';
import 'package:aironludi/services/routing/routing_providers.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'route_planner_screen_test.dart' show FakeSurface;

const start = GeoPoint(52.52, 13.405);

PlannedRoute route({RouteDiscipline discipline = RouteDiscipline.roadBike}) => PlannedRoute(
  id: 'r',
  username: 'anna',
  name: 'Runde',
  request: RouteRequest(discipline: discipline, shape: RouteShape.loop, start: start, distanceMeters: 4000),
  variant: RouteVariant.balanced,
  points: [for (var index = 0; index <= 40; index++) Geo.destination(start, 0, index * 100.0)],
  engine: 'Test',
  createdAt: DateTime.utc(2026, 12, 22),
);

/// Wegdaten gestört; nach [failures] Fehlern klappt es.
final class FailingSurface implements RouteSurfaceSource {
  FailingSurface({this.failures = 1});

  int failures;
  final fallback = FakeSurface();

  @override
  Future<RouteSurface> surface(List<GeoPoint> points, {required RouteDiscipline discipline}) async {
    if (failures-- > 0) throw const RoutingUnavailable('gestört');
    return fallback.surface(points, discipline: discipline);
  }
}

Future<void> pumpCard(WidgetTester tester, PlannedRoute route, RouteSurfaceSource source) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [routeSurfaceSourceProvider.overrideWithValue(source)],
      child: MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: RouteSurfaceCard(route: route)),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Schwierigkeit, Belag und Wegart mit Anteilen', (tester) async {
    await pumpCard(tester, route(), FakeSurface());
    expect(find.text('Untergrund & Schwierigkeit'), findsOneWidget);
    // Rennrad auf 50 % Schotter: technisch schwer.
    expect(find.text('Schwer'), findsOneWidget);
    expect(find.text('Technik: Schwer'), findsOneWidget);
    expect(find.text('Anspruchsvoll, sichere Fahrtechnik nötig'), findsOneWidget);
    expect(find.text('Kondition: Leicht'), findsOneWidget);
    expect(find.text('50 % unbefestigt – mit dem Rennrad mühsam'), findsOneWidget);
    expect(find.text('WEGTYPEN'), findsOneWidget);
    expect(find.text('UNTERGRUND'), findsOneWidget);
    expect(find.text('Asphalt'), findsOneWidget);
    expect(find.text('Schotter'), findsOneWidget);
    expect(find.text('Nebenstraße'), findsOneWidget);
    expect(find.text('Feldweg'), findsOneWidget);
    expect(find.text('2,0 km'), findsNWidgets(4));
    expect(find.text('50 %'), findsNWidgets(4));
  });

  testWidgets('Antippen einer Kategorie hebt sie hervor, nochmal antippen hebt auf', (tester) async {
    final planned = route();
    await pumpCard(tester, planned, FakeSurface());
    final bands = find.descendant(of: find.byType(ClipRRect), matching: find.byType(ColoredBox));
    expect(bands, findsWidgets);
    expect(bands.evaluate().every((element) => element.size!.height == 12), isTrue);
    final container = ProviderScope.containerOf(tester.element(find.byType(RouteSurfaceCard)));
    await tester.tap(find.text('Feldweg'));
    await tester.pump();
    expect(container.read(surfaceHighlightProvider(planned.id)), WayType.track);
    expect(find.byIcon(Icons.visibility), findsOneWidget);
    await tester.tap(find.text('Feldweg'));
    await tester.pump();
    expect(container.read(surfaceHighlightProvider(planned.id)), isNull);
  });

  testWidgets('Gravel auf Schotter ist leicht', (tester) async {
    await pumpCard(tester, route(discipline: RouteDiscipline.gravel), FakeSurface());
    expect(find.text('Leicht'), findsOneWidget);
    expect(find.text('Gut befahrbare Wege'), findsOneWidget);
  });

  testWidgets('Wegdaten gestört: Hinweis und „Erneut versuchen“', (tester) async {
    await pumpCard(tester, route(), FailingSurface());
    expect(find.textContaining('gerade nicht abrufbar'), findsOneWidget);
    // Die Schwierigkeit steht auch ohne Wegdaten.
    expect(find.text('Leicht'), findsOneWidget);
    await tester.tap(find.text('Erneut versuchen'));
    await tester.pumpAndSettle();
    expect(find.text('Schotter'), findsOneWidget);
  });

  testWidgets('Karte: hervorgehobene Kategorie als eigene Linie', (tester) async {
    final planned = route();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [routeSurfaceSourceProvider.overrideWithValue(FakeSurface())],
        child: MaterialApp(
          home: FlutterMap(
            options: const MapOptions(),
            children: [SurfaceHighlightLayer(route: planned)],
          ),
        ),
      ),
    );
    expect(find.byType(PolylineLayer), findsNothing);
    final container = ProviderScope.containerOf(tester.element(find.byType(SurfaceHighlightLayer)));
    container.read(surfaceHighlightProvider(planned.id).notifier).state = SurfaceKind.gravel;
    await tester.pumpAndSettle();
    final layer = tester.widget<PolylineLayer>(find.byType(PolylineLayer));
    expect(layer.polylines.length, 1);
    expect(layer.polylines.single.color, SurfaceColors.surface(SurfaceKind.gravel));
  });
}
