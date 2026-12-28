import 'dart:async';

import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/indoor/indoor_map_fullscreen.dart';
import 'package:aironludi/features/indoor/indoor_providers.dart';
import 'package:aironludi/features/indoor/indoor_ride_controller.dart';
import 'package:aironludi/features/indoor/indoor_screen.dart';
import 'package:aironludi/features/indoor/indoor_summary_view.dart';
import 'package:aironludi/features/routes/route_parts.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:aironludi/ui/wide_layout.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../app_test.dart' show app;
import '../support/fake_heart_rate_transport.dart';
import '../support/fake_trainer_transport.dart';
import '../support/map_attribution.dart';

/// Rückmeldung vom 16.12.2026: Karte im Vollbild, und der schwerste Gang darf schwerer sein.
void main() {
  late FakeTrainerTransport transport;

  setUp(() => OsmTiles.cacheDisabled = true);

  Future<ProviderContainer> open(WidgetTester tester) async {
    transport = FakeTrainerTransport()..services['T1'] = {Ftms.service, ZwiftProtocol.service};
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final root = await tester.runAsync(
      () => app(
        onboarded: true,
        overrides: [
          trainerTransportProvider.overrideWithValue(transport),
          heartRateTransportProvider.overrideWithValue(FakeHeartRateTransport()),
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
    return container;
  }

  Future<void> guidelines(WidgetTester tester) async {
    expect(tester.takeException(), isNull);
    await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  }

  testWidgets('Karte im Vollbild: Werte darunter, schließt mit dem Knopf und am Ende der Fahrt', (tester) async {
    final container = await open(tester);
    final ride = container.read(indoorRideProvider)
      ..start(
        kind: RideKind.route,
        route: IndoorRoute.fromPoints(const [GeoPoint(50, 8), GeoPoint(50.01, 8), GeoPoint(50.02, 8)], title: 'T'),
      );
    await tester.pumpAndSettle();

    final button = find.byKey(const ValueKey('quads:karte-vollbild'));
    expect(button, findsOneWidget);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.byType(IndoorMapFullscreen), findsOneWidget);
    expectReadableAttribution(tester);
    expect(find.text('Leistung'), findsOneWidget);
    expect(find.text('Steigung'), findsOneWidget);
    expect(find.text('Noch'), findsOneWidget);
    await guidelines(tester);

    await tester.tap(find.byKey(const ValueKey('quads:karte-schliessen')));
    await tester.pumpAndSettle();
    expect(find.byType(IndoorMapFullscreen), findsNothing);

    // Wieder öffnen; endet die Fahrt, geht es von selbst zurück zur Auswertung.
    await tester.tap(button);
    await tester.pumpAndSettle();
    ride.finish();
    await tester.pumpAndSettle();
    expect(find.byType(IndoorMapFullscreen), findsNothing);
    expect(find.byType(IndoorScreen), findsOneWidget);
  });

  for (final scale in [1.0, 1.3, 2.0]) {
    testWidgets('Vollbild auf kleinem Android, Schrift $scale: Quellenangabe frei, Werte ganz, schließbar', (
      tester,
    ) async {
      final container = await open(tester);
      tester.view.physicalSize = const Size(1080, 1920);
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      container
          .read(indoorRideProvider)
          .start(
            kind: RideKind.route,
            route: IndoorRoute.fromPoints(const [GeoPoint(50, 8), GeoPoint(50.01, 8), GeoPoint(50.02, 8)], title: 'T'),
          );
      await tester.pumpAndSettle();
      unawaited(
        Navigator.of(tester.element(find.byType(IndoorScreen)))
            .push(MaterialPageRoute<void>(builder: (_) => const IndoorMapFullscreen())),
      );
      await tester.pumpAndSettle();
      expectReadableAttribution(tester);
      for (final metric in find.byType(LiquidMetric).evaluate()) {
        expectWholeLines(tester, find.byWidget(metric.widget));
      }
      expectInFreeArea(
        tester,
        find.descendant(of: find.byType(IndoorMapFullscreen), matching: find.byIcon(Icons.navigation)),
        above: find.byKey(const ValueKey('quads:karte-schliessen')),
        ahead: 60,
      );
      await tester.tap(find.byTooltip('Vollbild beenden'));
      await tester.pumpAndSettle();
      expect(find.byType(IndoorMapFullscreen), findsNothing);
      container.read(indoorRideProvider).finish();
      await tester.pumpAndSettle();
    });
  }

  testWidgets('Kennzahlen brechen lange Beschriftungen um, nur im Vollbild stehen sie einzeilig', (tester) async {
    Future<double> labelHeight({required bool fitted}) async {
      const metric = (value: '250', unit: 'W', label: 'Durchschnittliche Leistung in der Runde');
      final grid = fitted
          ? const RideMetricGrid(metrics: [metric, metric], fitted: true)
          : const RideMetricGrid(metrics: [metric, metric]);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(child: SizedBox(width: 300, child: grid)),
          ),
        ),
      );
      return tester.getSize(find.text(metric.label).first).height;
    }

    expect(await labelHeight(fitted: false), greaterThan(1.5 * await labelHeight(fitted: true)));
  });

  testWidgets('Querformat auf dem Tablet: Karte und Werte nebeneinander, im Vollbild links alle Werte', (tester) async {
    final container = await open(tester);
    final ride = container.read(indoorRideProvider)
      ..start(
        kind: RideKind.route,
        route: IndoorRoute.fromPoints(const [
          GeoPoint(50, 8, elevation: 100),
          GeoPoint(50.01, 8, elevation: 130),
          GeoPoint(50.02, 8, elevation: 110),
        ], title: 'T'),
      );
    await tester.pumpAndSettle();
    final split = find.byKey(const ValueKey('quads:querformat'));
    expect(split, findsNothing);

    // iPad quer.
    tester.view.physicalSize = const Size(2360, 1640);
    tester.view.devicePixelRatio = 2;
    await tester.pumpAndSettle();
    expect(tester.getSize(split).width, 1180);
    expect(find.byKey(const ValueKey('quads:pause')).hitTestable(), findsOneWidget);
    await guidelines(tester);

    await tester.tap(find.byKey(const ValueKey('quads:karte-vollbild')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('quads:vollbild-quer')), findsOneWidget);
    for (final label in ['Leistung', 'Trittfrequenz', 'Puls', 'Tempo', 'Steigung', 'Noch']) {
      expect(find.text(label).hitTestable(), findsOneWidget, reason: label);
    }
    await guidelines(tester);

    // Zurück ins Hochformat: wieder untereinander.
    tester.view.physicalSize = const Size(1640, 2360);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('quads:vollbild-quer')), findsNothing);
    await guidelines(tester);

    // Nach der Fahrt steht die Seite im Querformat als Spalte in der Mitte.
    tester.view.physicalSize = const Size(2360, 1640);
    ride.finish();
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(IndoorScreen)).width, WideLayout.columnWidth);
    expect(tester.getCenter(find.byType(IndoorScreen)).dx, 590);
  });

  testWidgets('Schwerste Gänge: Auswahl, Übersetzung an den Trainer, gespeichert', (tester) async {
    final container = await open(tester);
    // Ohne automatische Pause gehen Befehle gleich an den Trainer.
    final ride = container.read(indoorRideProvider)
      ..setAutoPause(false)
      ..start();
    await tester.pumpAndSettle();
    // Zwift-Schaltung antwortet: Gänge gehen als Übersetzung an den Trainer.
    final link = transport.links['T1']!..emit(ZwiftProtocol.measurement, [0x03, 0x08, 0xc8, 0x01, 0x10, 0x5a]);
    for (var gear = ride.gear; gear < VirtualGears.count; gear++) {
      ride.shift(1);
    }
    await tester.pumpAndSettle();
    expect(ride.gear, 24);

    final tile = find.byKey(const ValueKey('quads:gaenge'));
    await tester.scrollUntilVisible(tile, 200);
    await tester.pumpAndSettle();
    expect(find.text('Wie Zwift – zu leicht? Hier schwerer machen'), findsOneWidget);
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(find.text('Gang 24: Übersetzung 7,7'), findsOneWidget); // 5,49 × 140 %
    await tester.tap(find.byKey(const ValueKey('quads:gaenge:140')));
    await tester.pumpAndSettle();

    expect(ride.gearHardness, 140);
    expect(container.read(settingsStoreProvider).intValue(SettingsKeys.trainerGearHardness), 140);
    expect(find.text('140 % – die oberen Gänge sind schwerer'), findsOneWidget);
    final sent = link.written(ZwiftProtocol.command).last;
    expect(sent, ZwiftProtocol.gearRatio(5.49 * 1.4));

    // Zurück auf „Wie Zwift“: Eintrag entfällt.
    ride.setGearHardness(GearHardness.standard);
    expect(container.read(settingsStoreProvider).intValue(SettingsKeys.trainerGearHardness), isNull);
    ride.finish();
    await tester.pumpAndSettle();
  });
}
