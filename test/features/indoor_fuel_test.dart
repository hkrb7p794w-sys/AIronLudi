import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/fuel/fuel_plan_screen.dart';
import 'package:aironludi/features/indoor/indoor_providers.dart';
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

/// Flache GPX nach Norden, je 0,001° (≈ 111 m).
Uint8List _flat(String name, int count) => Uint8List.fromList(
  utf8.encode(
    '<gpx><metadata><name>$name</name></metadata><trk><trkseg>'
    '${[for (var i = 0; i < count; i++) '<trkpt lat="${50 + i * 0.001}" lon="8"><ele>100</ele></trkpt>'].join()}'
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
    transport = FakeTrainerTransport()
      ..services['T1'] = {Ftms.service}
      ..services['C1'] = {ZwiftProtocol.service};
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
    final settings = container.read(settingsStoreProvider);
    settings.setJson(SettingsKeys.trainerDevice, const PairedTrainerDevice(id: 'T1', name: 'D100').toJson()).ignore();
    // Click mit „Y“ für die Verpflegung (Tasten frei belegen, Auftrag vom 14.12.2026).
    settings
      ..setJson(
        SettingsKeys.trainerController,
        const PairedTrainerDevice(id: 'C1', name: 'Zwift Click', zwiftKind: ZwiftDeviceKind.clickV2Right).toJson(),
      ).ignore()
      ..setJson(
        SettingsKeys.trainerButtons,
        ControllerMapping.standard
            .withBinding(ZwiftButton.y, const ButtonBinding(short: ControllerAction.fuelTaken))
            .toJson(),
      ).ignore();
    await tester.pumpWidget(root);
    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.byType(LiquidTabBar)))
        .push(MaterialPageRoute<void>(builder: (_) => const IndoorScreen()));
    await tester.pumpAndSettle();
    // Höchste Herzfrequenz laden (für Pulszonen).
    await tester.runAsync(() => container.read(maxHeartRateProvider.future));
    return container;
  }

  testWidgets('Verpflegung: in der Vorschau planen, während der Fahrt erinnern, abhaken ins Tagebuch', (tester) async {
    final semantics = tester.ensureSemantics();
    final container = await open(tester);
    await store.import(_flat('Kurz', 46), fileName: 'kurz.gpx');
    await store.import(_flat('Lang', 300), fileName: 'lang.gpx');
    final meals = container.read(mealRepositoryProvider);

    Future<void> preview(String title) async {
      await tester.tap(find.byKey(const ValueKey('quads:strecken')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
    }

    final fuel = find.byKey(const ValueKey('quads:verpflegung'));
    // Kurze Strecke (5 km, ≈ 10 min): kein Plan nötig.
    await preview('Kurz');
    await tester.scrollUntilVisible(fuel, 200);
    await tester.pumpAndSettle();
    expect(find.text('Kohlenhydrate, Trinken und Natrium zur Fahrt, mit Erinnerungen'), findsOneWidget);
    await tester.tap(fuel);
    await tester.pumpAndSettle();
    expect(find.text('Erst ab 30 min Fahrt.'), findsOneWidget);
    expect(container.read(settingsStoreProvider).boolValue(SettingsKeys.trainerFuel), isTrue);
    Navigator.of(tester.element(fuel)).pop();
    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.text('Lang'))).pop();
    await tester.pumpAndSettle();

    // Lange Strecke, 60 min: der Schalter bleibt an, der Plan steht.
    await preview('Lang');
    final goal = find.byKey(const ValueKey('quads:ziel'));
    await tester.scrollUntilVisible(goal, 200);
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: goal, matching: find.text('Zeit')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(const ValueKey('quads:verpflegung-plan')), 200);
    await tester.pumpAndSettle();
    expect(find.text('≈ 1:00 h · 2 Einnahmen alle 20 min'), findsOneWidget);
    final targets = find.byKey(const ValueKey('quads:verpflegung-ziele'));
    // Locker und eine Stunde: Kohlenhydrate sind kein Muss.
    expect(tester.widget<Text>(targets).data, matches(RegExp(r'^0 g KH · \d+ ml')));
    final intensity = find.byKey(const ValueKey('quads:verpflegung-intensitaet'));
    expect(tester.widget<SegmentedButton<FuelIntensity>>(intensity).selected, {FuelIntensity.easy});
    await tester.tap(find.descendant(of: intensity, matching: find.text('Schwelle')));
    await tester.pumpAndSettle();
    expect(tester.widget<SegmentedButton<FuelIntensity>>(intensity).selected, {FuelIntensity.threshold});
    expect(tester.widget<Text>(targets).data, matches(RegExp(r'^[1-9]\d* g KH · \d+ ml')));
    await _guidelines(tester);

    // Der ganze Plan im Fuel Planner (vorher, danach, Packliste).
    await tester.tap(find.byKey(const ValueKey('quads:verpflegung-plan')));
    await tester.pumpAndSettle();
    final screen = tester.widget<FuelPlanScreen>(find.byType(FuelPlanScreen));
    expect(screen.scenario.sport, FuelSport.bike);
    expect(screen.scenario.indoor, isTrue);
    expect(screen.scenario.minutes, 60);
    expect(find.text(screen.scenario.displayTitle), findsOneWidget);
    Navigator.of(tester.element(find.byType(FuelPlanScreen))).pop();
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.byKey(const ValueKey('quads:losfahren')), 200);
    await tester.pumpAndSettle();
    // Mitte des Bildschirms: unten liegt die Reiterleiste, und Abschnitte darüber verschieben den Knopf.
    unawaited(Scrollable.ensureVisible(tester.element(find.byKey(const ValueKey('quads:losfahren'))), alignment: 0.5));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('quads:losfahren')));
    await tester.pumpAndSettle();
    final ride = container.read(indoorRideProvider);
    expect(ride.fuel!.intra.map((step) => step.minute), [20, 40]);
    expect(ride.fuelDue, isNull);
    expect(find.textContaining('In 20 min: 1 × Gel klassisch'), findsOneWidget);

    Future<void> rideFor(int seconds) async {
      for (var second = 0; second < seconds; second++) {
        transport.links['T1']!.ride(watts: 130, cadence: 85);
        await tester.pump(const Duration(seconds: 1));
      }
    }

    await rideFor(20 * 60);
    expect(ride.fuelDue, 0);
    final reminder = find.byKey(const ValueKey('quads:verpflegung-jetzt'));
    expect(tester.widget<Text>(reminder).data, startsWith('Zeit für 1 × Gel klassisch'));
    expect(tester.widget<Text>(reminder).data, endsWith('ml Wasser'));
    await _guidelines(tester);

    // Abhaken: im Tagebuch, „Rückgängig“ nimmt es wieder heraus.
    await tester.tap(find.byKey(const ValueKey('quads:verpflegung-erledigt')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    expect(ride.fuelDue, isNull);
    expect(find.text('1 von 2 eingenommen'), findsOneWidget);
    var logged = await tester.runAsync(() => meals.day(CalendarDay.today()));
    expect(logged!.single.title, 'Verpflegung unterwegs · Lang (60 min)');
    expect(FuelDiary.marker(logged.single.hint)?.planID, ride.fuelPlanID);
    expect(NutritionSummary.totals(logged.single.items)[Nutrient.carbs], closeTo(25, 0.5));
    expect(find.textContaining('Im Ernährungstagebuch: 1 × Gel klassisch'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('Rückgängig'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    logged = await tester.runAsync(() => meals.day(CalendarDay.today()));
    expect(logged, isEmpty);
    expect(ride.fuelDue, 0);
    // Diesmal per Taste am Click: „Y“ drücken und loslassen.
    transport.links['C1']!
      ..emit(ZwiftProtocol.measurement, [0x23, 0x08, 0xbf, 0xff, 0xff, 0xff, 0x0f])
      ..emit(ZwiftProtocol.measurement, [0x23, 0x08, 0xff, 0xff, 0xff, 0xff, 0x0f]);
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    expect(ride.fuelDue, isNull);
    logged = await tester.runAsync(() => meals.day(CalendarDay.today()));
    expect(logged, hasLength(1));

    // Die zweite auslassen: nichts im Tagebuch.
    await rideFor(20 * 60);
    expect(ride.fuelDue, 1);
    await tester.tap(find.byKey(const ValueKey('quads:verpflegung-auslassen')));
    await tester.pump();
    expect(ride.fuelDue, isNull);
    expect(ride.fuelStates, [RideFuelState.taken, RideFuelState.skipped]);
    logged = await tester.runAsync(() => meals.day(CalendarDay.today()));
    expect(logged, hasLength(1));

    ride.finish();
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('quads:verpflegung-summe'))).data,
      matches(RegExp(r'^Verpflegung: 1 von 2 Einnahmen · 25 g KH · \d+ ml$')),
    );
    await _guidelines(tester);
    semantics.dispose();
  });
}
