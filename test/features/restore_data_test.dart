// Fehlende Fahrten zurückholen und Höhenmeter neu berechnen: die beiden Bereiche in der App.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/indoor/indoor_providers.dart';
import 'package:aironludi/features/indoor/indoor_screen.dart';
import 'package:aironludi/features/indoor/lost_rides_views.dart';
import 'package:aironludi/features/routes/route_detail_screen.dart';
import 'package:aironludi/features/routes/route_parts.dart';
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

/// Datenbank und Isolate (echte Zeit) und Folgeschritte der Oberfläche wechseln sich ab.
Future<void> _settle(WidgetTester tester) async {
  for (var round = 0; round < 6; round++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump(const Duration(milliseconds: 400));
  }
}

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
    // Der Vorschlag für heute liest die Datenbank; sie antwortet nur in echter Zeit.
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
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

  testWidgets('AIronQuads: Zurückholen scheitert: ein Satz ohne Rohtext und ohne Doppelung', (tester) async {
    final ride = _ride();
    final id = ride.activity().id;
    final container = await open(
      tester,
      LostRidesScreen(
        rides: [LostRide(id: id, recording: ride)],
      ),
      [],
    );
    unawaited(container.read(databaseProvider).customStatement('DROP TABLE activity_records'));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('quads:zurueckholen')));
    await _settle(tester);
    expect(find.text('Das hat nicht geklappt. Bitte versuche es noch einmal.'), findsOneWidget);
    expect(find.textContaining('SqliteException'), findsNothing);
  });

  testWidgets('Routen: GPX-Datei laden, Sportart wählen, Höhen aus dem Geländemodell', (tester) async {
    OsmTiles.cacheDisabled = true;
    final gpx = GpxWriter.xml(
      name: 'Seerunde',
      points: const [GeoPoint(50, 8), GeoPoint(50.01, 8), GeoPoint(50.02, 8)],
    );
    final files = [
      (name: 'notiz.txt', bytes: Uint8List.fromList(utf8.encode('keine Strecke'))),
      (name: 'see.gpx', bytes: Uint8List.fromList(utf8.encode(gpx))),
    ];
    final container = await open(tester, RoutesScreen(pickFile: () async => files.removeAt(0)), [
      routingBackendProvider.overrideWithValue(FakeRouting()),
    ]);
    final entry = find.byKey(const ValueKey('routen:gpx'));
    await tester.tap(entry);
    await tester.pump();
    await _settle(tester);
    expect(find.textContaining('Keine GPX-Datei'), findsOneWidget);

    await tester.tap(entry);
    await tester.pump();
    await _settle(tester);
    expect(find.text('Wofür ist die Route?'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('routen:gpx-gravel')));
    await tester.pump();
    await _settle(tester);
    final route = container.read(routeStoreProvider).openRoutes.single;
    expect(route.name, 'Seerunde');
    expect(route.discipline, RouteDiscipline.gravel);
    expect(route.stats.distanceMeters, closeTo(2224, 5));
    expect(route.points.first.elevation, 50);
    expect(find.byType(RouteDetailScreen), findsOneWidget);
    // Fristen der Dienste auf der Detailseite (Wetter, Belag) ablaufen lassen.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 2));
  });

  testWidgets('Heute: Hinweis auf fehlende Sicherung, zwei Wochen verschiebbar', (tester) async {
    final container = await open(tester, const SizedBox(), []);
    Navigator.of(tester.element(find.byType(LiquidTabBar, skipOffstage: false)), rootNavigator: true).pop();
    await tester.pumpAndSettle();
    final hint = find.byKey(const ValueKey('heute:sicherung'));
    expect(hint, findsNothing);
    final settings = container.read(settingsStoreProvider);
    final old = DateTime.now().subtract(const Duration(days: 20)).microsecondsSinceEpoch / 1e6;
    unawaited(settings.setDouble(SettingsKeys.backupWatchedSince, old));
    await _settle(tester);
    expect(find.text('Noch keine Datensicherung'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('heute:sicherung-spaeter')));
    await tester.tap(find.byKey(const ValueKey('heute:sicherung-spaeter')));
    await _settle(tester);
    expect(hint, findsNothing);
  });

  testWidgets('Routen: „Gebiete anzeigen“ nutzt den Schalter der Plattform', (tester) async {
    await open(tester, const RoutesScreen(), [routingBackendProvider.overrideWithValue(FakeRouting())]);
    final row = find.widgetWithText(SwitchListTile, 'Gebiete anzeigen');
    await tester.scrollUntilVisible(row, 300, scrollable: find.byType(Scrollable).last);
    expect(
      find.descendant(of: row, matching: find.byType(Switch)),
      paints..something((method, arguments) => method == #drawRRect && (arguments.first as RRect).height == 31),
    );
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 2));
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('Routen: Höhenmeter neu berechnen', (tester) async {
    final container = await open(tester, const RoutesScreen(), [
      routingBackendProvider.overrideWithValue(FakeRouting()),
    ]);
    expect(find.text('Höhenmeter neu berechnen'), findsNothing);
    const points = [GeoPoint(50, 8, elevation: 10), GeoPoint(50.02, 8, elevation: 10)];
    final store = container.read(routeStoreProvider);
    unawaited(
      store.save(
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
    await _settle(tester);
    final entry = find.byKey(const ValueKey('routen:hoehen'));
    await tester.scrollUntilVisible(entry, 200, scrollable: find.byType(Scrollable).last);
    await tester.ensureVisible(entry);
    await tester.pumpAndSettle();
    expect(find.text('Für 1 Route'), findsOneWidget);
    await tester.tap(entry);
    await _settle(tester);
    expect(find.text('1 Route neu berechnet.'), findsOneWidget);
    expect(store.route('alt')!.points.first.elevation, 50);
  });
}
