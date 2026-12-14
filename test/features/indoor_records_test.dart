import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/indoor/indoor_providers.dart';
import 'package:aironludi/features/indoor/indoor_ride_controller.dart';
import 'package:aironludi/features/indoor/indoor_screen.dart';
import 'package:aironludi/features/routes/route_parts.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/services/routing/route_weather_service.dart';
import 'package:aironludi/services/routing/routing_providers.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../app_test.dart' show app;
import '../support/fake_heart_rate_transport.dart';
import '../support/fake_trainer_transport.dart';
import '../support/memory_indoor_route_store.dart';

/// GPX nach Norden mit Höhen, je 0,001° (≈ 111 m).
Uint8List _gpx(String name, List<double> elevations) => Uint8List.fromList(
  utf8.encode(
    '<gpx><metadata><name>$name</name></metadata><trk><trkseg>'
    '${[for (final (i, ele) in elevations.indexed) '<trkpt lat="${50 + i * 0.001}" lon="8"><ele>$ele</ele></trkpt>'].join()}'
    '</trkseg></trk></gpx>',
  ),
);

/// Flaches Geländemodell im Test.
final class _Terrain implements RoutingBackend {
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
  Future<List<double?>> elevations(List<GeoPoint> points) async => [for (final _ in points) 100];
}

/// Windstill den ganzen Tag.
final class _Weather implements WeatherSource {
  @override
  Future<List<WeatherHour>> forecast(GeoPoint point, CalendarDay day) async => [
    for (var hour = 0; hour < 24; hour++)
      WeatherHour(time: DateTime(day.year, day.month, day.day, hour), temperature: 15, windSpeed: 0, windFrom: 0),
  ];
}

Future<void> _guidelines(WidgetTester tester) async {
  expect(tester.takeException(), isNull);
  await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
  await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  await expectLater(tester, meetsGuideline(textContrastGuideline));
}

void main() {
  late FakeTrainerTransport transport;
  late MemoryIndoorRouteStore store;

  setUp(() => OsmTiles.cacheDisabled = true);

  Future<ProviderContainer> open(WidgetTester tester) async {
    transport = FakeTrainerTransport()..services['T1'] = {Ftms.service};
    store = MemoryIndoorRouteStore();
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final root = await tester.runAsync(
      () => app(
        onboarded: true,
        overrides: [
          trainerTransportProvider.overrideWithValue(transport),
          heartRateTransportProvider.overrideWithValue(FakeHeartRateTransport()),
          indoorRouteStoreProvider.overrideWithValue(store),
          routingBackendProvider.overrideWithValue(_Terrain()),
          weatherSourceProvider.overrideWithValue(_Weather()),
          maxHeartRateProvider.overrideWith((ref) async => (value: 190, source: MaxHeartRateSource.own)),
        ],
      ),
    ) as UncontrolledProviderScope;
    final container = root.container;
    container
        .read(settingsStoreProvider)
        .setJson(SettingsKeys.trainerDevice, const PairedTrainerDevice(id: 'T1', name: 'D100').toJson())
        .ignore();
    await tester.pumpWidget(root);
    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.byType(LiquidTabBar)))
        .push(MaterialPageRoute<void>(builder: (_) => const IndoorScreen()));
    await tester.pumpAndSettle();
    // Höchste Herzfrequenz laden (für Pulszonen).
    await tester.runAsync(() => container.read(maxHeartRateProvider.future));
    return container;
  }

  testWidgets('Bestzeiten: erste Fahrt setzt sie, die zweite fährt gegen den Ghost', (tester) async {
    final semantics = tester.ensureSemantics();
    final container = await open(tester);
    // ≈ 1,9 km: 4 Abschnitte flach, 9 mit 5 % bergauf, 4 flach.
    await store.import(
      _gpx('Hügel', [for (var i = 0; i < 18; i++) 100 + 5.56 * (i - 4).clamp(0, 9).toDouble()]),
      fileName: 'huegel.gpx',
    );
    final records = container.read(settingsStoreProvider);

    Future<void> preview() async {
      await tester.tap(find.byKey(const ValueKey('quads:strecken')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hügel'));
      await tester.pumpAndSettle();
    }

    Future<void> rideToEnd(int watts) async {
      final ride = container.read(indoorRideProvider);
      for (var second = 0; second < 1500 && ride.phase == RidePhase.riding; second++) {
        transport.links['T1']!.ride(watts: watts, cadence: 90);
        await tester.pump(const Duration(seconds: 1));
      }
      await tester.pumpAndSettle();
      expect(ride.phase, RidePhase.finished);
      expect(ride.goalReached, isTrue);
    }

    // Erste Fahrt: noch keine Bestzeit, kein Ghost.
    await preview();
    await tester.scrollUntilVisible(
      find.text('Noch keine Fahrt bis zum Ziel mit dieser Wahl. Danach fährt dein Ghost mit.'),
      200,
    );
    await tester.pumpAndSettle();
    expect(find.text('BESTZEITEN'), findsOneWidget);
    expect(find.byKey(const ValueKey('quads:ghost')), findsNothing);
    await tester.scrollUntilVisible(find.byKey(const ValueKey('quads:losfahren')), 200);
    await tester.pumpAndSettle();
    // Mitte des Bildschirms: unten liegt die Reiterleiste, und Abschnitte darüber verschieben den Knopf.
    unawaited(Scrollable.ensureVisible(tester.element(find.byKey(const ValueKey('quads:losfahren'))), alignment: 0.5));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('quads:losfahren')));
    await tester.pumpAndSettle();
    final ride = container.read(indoorRideProvider);
    expect(ride.ghost, isNull);
    await rideToEnd(200);
    final firstSeconds = ride.elapsed;
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('quads:bestwert:0'))).data,
      'Erste Fahrt auf dieser Strecke – ab jetzt fährt dein Ghost mit.',
    );
    var stored = RideRecords.fromJson(records.json(SettingsKeys.trainerRecords));
    expect(stored.best.values.single.seconds, firstSeconds);
    expect(stored.best.values.single.track, isNotEmpty);
    expect(stored.strongest.values.single.averageWatts, 200);
    expect(stored.climbs, hasLength(1));
    expect(AppBackup.isBackedUp(SettingsKeys.trainerRecords), isTrue);
    await _guidelines(tester);
    await tester.scrollUntilVisible(find.byKey(const ValueKey('quads:fertig')), 200);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('quads:fertig')));
    await tester.pumpAndSettle();

    // Zweite Fahrt: Bestzeit und Anstieg in der Vorschau, Ghost an.
    await preview();
    await tester.scrollUntilVisible(find.byKey(const ValueKey('quads:ghost')), 200);
    await tester.pumpAndSettle();
    expect(find.text(RideRecords.clock(firstSeconds)), findsWidgets);
    expect(find.text('200 W'), findsOneWidget);
    expect(find.textContaining('Anstieg ab '), findsOneWidget);
    expect(tester.widget<SwitchListTile>(find.byKey(const ValueKey('quads:ghost'))).value, isTrue);
    await _guidelines(tester);
    await tester.scrollUntilVisible(find.byKey(const ValueKey('quads:losfahren')), 200);
    await tester.pumpAndSettle();
    // Mitte des Bildschirms: unten liegt die Reiterleiste, und Abschnitte darüber verschieben den Knopf.
    unawaited(Scrollable.ensureVisible(tester.element(find.byKey(const ValueKey('quads:losfahren'))), alignment: 0.5));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('quads:losfahren')));
    await tester.pumpAndSettle();
    expect(ride.ghost?.seconds, firstSeconds);
    for (var second = 0; second < 60; second++) {
      transport.links['T1']!.ride(watts: 320, cadence: 90);
      await tester.pump(const Duration(seconds: 1));
    }
    final gap = tester.widget<Text>(find.byKey(const ValueKey('quads:ghost-abstand'))).data!;
    expect(gap, matches(RegExp(r'^Ghost: \d+:\d\d hinter dir$')));
    expect(gap, isNot('Ghost: 0:00 hinter dir'));
    await _guidelines(tester);
    await rideToEnd(320);
    expect(ride.elapsed, lessThan(firstSeconds));
    final news = [
      for (final text in tester.widgetList<Text>(
        find.byWidgetPredicate(
          (widget) =>
              widget.key is ValueKey<String> && (widget.key! as ValueKey<String>).value.startsWith('quads:bestwert:'),
        ),
      ))
        text.data,
    ];
    expect(
      news[0],
      'Neue Bestzeit: ${RideRecords.clock(ride.elapsed)} (${RideRecords.clock(firstSeconds - ride.elapsed)} schneller)',
    );
    expect(news[1], startsWith('Meiste Leistung: 3'));
    expect(news[2], startsWith('Anstieg '));
    stored = RideRecords.fromJson(records.json(SettingsKeys.trainerRecords));
    expect(stored.best.values.single.seconds, ride.elapsed);
    semantics.dispose();
  });
}
