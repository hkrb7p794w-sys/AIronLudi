import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/indoor/indoor_map_fullscreen.dart';
import 'package:aironludi/features/indoor/indoor_providers.dart';
import 'package:aironludi/features/indoor/indoor_ride_controller.dart';
import 'package:aironludi/features/indoor/indoor_screen.dart';
import 'package:aironludi/features/routes/route_parts.dart';
import 'package:aironludi/services/providers.dart';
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

  Future<ProviderContainer> open(WidgetTester tester, {Widget screen = const IndoorScreen()}) async {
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
    Navigator.of(tester.element(find.byType(LiquidTabBar))).push(MaterialPageRoute<void>(builder: (_) => screen));
    await tester.pumpAndSettle();
    return container;
  }

  /// Knopf in die Mitte holen (unten liegt die Reiterleiste) und tippen.
  Future<void> tap(WidgetTester tester, String key) async {
    final finder = find.byKey(ValueKey(key));
    await tester.scrollUntilVisible(finder, 200);
    unawaited(Scrollable.ensureVisible(tester.element(finder), alignment: 0.5));
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> pedal(WidgetTester tester, int seconds, {int watts = 200}) async {
    for (var second = 0; second < seconds; second++) {
      transport.links['T1']!.ride(watts: watts, cadence: 85);
      await tester.pump(const Duration(seconds: 1));
    }
  }

  /// Fahrt beenden und das Speichern im Verlauf abwarten (echte Dateizugriffe).
  Future<void> settle(WidgetTester tester) async {
    for (var round = 0; round < 10; round++) {
      await tester.pump(const Duration(milliseconds: 100));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    }
    await tester.pumpAndSettle();
  }

  testWidgets('Strecke später weiterfahren: Stand auf der Startseite, ab dort los, am Ziel ist er weg', (tester) async {
    final semantics = tester.ensureSemantics();
    final container = await open(tester);
    expect(find.text('WEITERFAHREN'), findsNothing);
    // ≈ 5 km flach.
    final saved = await store.import(_flat('Lang', 46), fileName: 'lang.gpx');
    container.invalidate(indoorRoutesProvider);
    await tester.pumpAndSettle();
    await tap(tester, 'quads:strecken');
    await tester.tap(find.text('Lang'));
    await tester.pumpAndSettle();
    expect(find.text('Fahrzeit bei 75 % FTP'), findsOneWidget);
    expect(find.byKey(const ValueKey('quads:weiter-wahl')), findsNothing);
    await tap(tester, 'quads:losfahren');
    final ride = container.read(indoorRideProvider);
    await pedal(tester, 300);
    final left = ride.distanceMeters;
    expect(left, greaterThan(2000));
    ride.finish();
    await settle(tester);
    expect(container.read(routeProgressProvider)[saved.id]!.meters, left);
    expect(
      RouteProgress.mapFromJson(container.read(settingsStoreProvider).json(SettingsKeys.trainerProgress))[saved.id],
      isNotNull,
    );
    expect(AppBackup.isBackedUp(SettingsKeys.trainerProgress), isTrue);
    ride.reset();
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.byKey(ValueKey('quads:weiter:${saved.id}')), 100);
    await tester.pumpAndSettle();
    expect(find.textContaining(RegExp(r'^Bei km .* von 5 · noch .* km · ≈ \d+ min$')), findsOneWidget);
    await _guidelines(tester);
    await tap(tester, 'quads:weiter:${saved.id}');
    unawaited(
      Scrollable.ensureVisible(
        tester.element(find.byKey(const ValueKey('quads:weiter-wahl'), skipOffstage: false)),
        alignment: 0.5,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('quads:weiter-text')), findsOneWidget);
    expect(tester.widget<SegmentedButton<bool>>(find.byKey(const ValueKey('quads:weiter-wahl'))).selected, {true});
    await _guidelines(tester);
    // Von vorn geht auch; danach wieder ab dem Stand.
    await tester.tap(find.text('Von vorn'));
    await tester.pumpAndSettle();
    expect(tester.widget<SegmentedButton<bool>>(find.byKey(const ValueKey('quads:weiter-wahl'))).selected, {false});
    await tester.tap(find.textContaining('Ab km'));
    await tester.pumpAndSettle();
    await tap(tester, 'quads:losfahren');
    expect(ride.route!.length, closeTo(5000 - left, 230));
    for (var second = 0; second < 600 && ride.phase == RidePhase.riding; second++) {
      await pedal(tester, 1, watts: 250);
    }
    await settle(tester);
    expect(ride.goalReached, isTrue);
    expect(container.read(routeProgressProvider), isEmpty);
    ride.reset();
    await tester.pumpAndSettle();
    expect(find.byKey(ValueKey('quads:weiter:${saved.id}')), findsNothing);
    semantics.dispose();
  });

  testWidgets('Stand löschen in der Vorschau', (tester) async {
    final container = await open(tester);
    final saved = await store.import(_flat('Lang', 46), fileName: 'lang.gpx');
    final route = await store.load(saved);
    container.read(routeProgressProvider.notifier).record((id: saved.id, route: route, start: 0), 2400);
    container.invalidate(indoorRoutesProvider);
    await tester.pumpAndSettle();
    await tap(tester, 'quads:weiter:${saved.id}');
    await tap(tester, 'quads:weiter-loeschen');
    expect(container.read(routeProgressProvider), isEmpty);
    expect(find.byKey(const ValueKey('quads:weiter-wahl')), findsNothing);
    await tester.scrollUntilVisible(find.byKey(const ValueKey('quads:ziel-text')), 200);
    expect(find.text('Ganze Strecke · 5,0 km'), findsOneWidget);
  });

  testWidgets('FTP für diese Fahrt: rechnet Einheiten herunter, bleibt nicht gespeichert, danach wieder normal', (
    tester,
  ) async {
    final container = await open(tester);
    await container.read(indoorSaveFtpProvider)(240);
    await tester.pumpAndSettle();
    await tap(tester, 'quads:fahrt-ftp-weniger');
    await tester.tap(find.byKey(const ValueKey('quads:fahrt-ftp-weniger')));
    await tester.pumpAndSettle();
    final ftp = container.read(indoorFtpProvider)!;
    final watts = (ftp * 0.9).round();
    expect(find.text('$watts W · 90 % deiner FTP, nur diese Fahrt'), findsOneWidget);
    await _guidelines(tester);
    expect(container.read(indoorRideFtpProvider), watts);
    final workout = container.read(customTrainerWorkoutProvider)(CustomWorkout.templates().first);
    expect(workout.segments[1].startWatts, closeTo(watts * 0.9, 1));
    final ride = container.read(indoorRideProvider)..start(kind: RideKind.workout, workout: workout);
    await tester.pumpAndSettle();
    expect(ride.ftp, ftp, reason: 'Auswertung mit der eigenen FTP');
    await pedal(tester, 5);
    ride
      ..finish()
      ..reset();
    await tester.pumpAndSettle();
    expect(container.read(indoorRideFtpProvider), ftp);
  });

  testWidgets('Leistungsverlauf in Zonenfarben unter der Karte und im Vollbild', (tester) async {
    final semantics = tester.ensureSemantics();
    final container = await open(tester);
    final saved = await store.import(_flat('Lang', 90), fileName: 'lang.gpx');
    final ride = container.read(indoorRideProvider)..start(kind: RideKind.route, route: await store.load(saved));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Leistungsverlauf, noch keine Werte'), findsOneWidget);
    final ftp = ride.ftp ?? 200;
    await pedal(tester, 40, watts: ftp);
    final label = find.bySemanticsLabel('Leistungsverlauf der letzten 10 Minuten: meist Zone 4, Schwelle');
    expect(label, findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('quads:karte-vollbild')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.descendant(of: find.byType(IndoorMapFullscreen), matching: label), findsOneWidget);
    expect(tester.takeException(), isNull);
    ride.finish();
    await settle(tester);
    semantics.dispose();
  });
}
