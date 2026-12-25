import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/indoor/indoor_providers.dart';
import 'package:aironludi/features/indoor/indoor_ride_controller.dart';
import 'package:aironludi/features/indoor/indoor_screen.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../app_test.dart' show app;
import '../support/fake_heart_rate_transport.dart';
import '../support/fake_trainer_transport.dart';

/// Feste Watt (Wunsch vom 21.12.2026): der Trainer hält eine gewählte Leistung, Schalten hebt oder senkt sie.
void main() {
  late FakeTrainerTransport transport;

  Future<ProviderContainer> open(WidgetTester tester) async {
    transport = FakeTrainerTransport()..services['T1'] = {Ftms.service};
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final root = await tester.runAsync(
      () => app(
        onboarded: true,
        overrides: [
          trainerTransportProvider.overrideWithValue(transport),
          heartRateTransportProvider.overrideWithValue(FakeHeartRateTransport()),
          indoorFtpProvider.overrideWithValue(200),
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

  Future<void> tapPower(WidgetTester tester) async {
    final row = find.byKey(const ValueKey('quads:watt'));
    await tester.scrollUntilVisible(row, 200);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pumpAndSettle();
  }

  testWidgets('offen: Watt nach Intensität, Schalten hebt und senkt um den Schritt', (tester) async {
    final container = await open(tester);
    await tapPower(tester);
    // FTP 200 W: Grundlage 65 % = 130 W vorgeschlagen.
    expect(find.text('130 W'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('quads:watt-Sweet Spot')));
    await tester.pumpAndSettle();
    expect(find.text('180 W'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('quads:watt-plus')));
    await tester.pumpAndSettle();
    expect(find.text('185 W'), findsOneWidget);
    await tester.tap(find.text('25 W'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('quads:watt-start')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('quads:watt-start')));
    await tester.pumpAndSettle();

    final ride = container.read(indoorRideProvider);
    expect(ride.kind, RideKind.power);
    expect(ride.isErg, isTrue);
    expect(ride.ergStepWatts, 25);
    expect(ride.limit.meters, isNull);
    transport.links['T1']!.ride(watts: 180, cadence: 85);
    await tester.pump(const Duration(seconds: 1));
    expect(ride.targetWatts, 185);
    ride.shift(1);
    expect(ride.targetWatts, 210);
    ride.perform(ControllerAction.shiftDown);
    ride.perform(ControllerAction.shiftDown);
    expect(ride.targetWatts, 160);
    await tester.pump();
    expect(find.text('Ziel 160 W'), findsWidgets);
    expect(find.textContaining('80 % FTP'), findsOneWidget);
    // Für das nächste Mal gemerkt.
    final store = container.read(settingsStoreProvider);
    expect(store.intValue(SettingsKeys.trainerHoldWatts), 185);
    expect(store.intValue(SettingsKeys.trainerHoldStep), 25);
    ride.finish();
    await tester.pumpAndSettle();
  });

  testWidgets('nach Kilometern: Grenze ohne Strecke', (tester) async {
    final container = await open(tester);
    await tapPower(tester);
    await tester.tap(find.text('km'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('quads:watt-km-20')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('quads:watt-start')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('quads:watt-start')));
    await tester.pumpAndSettle();

    final ride = container.read(indoorRideProvider);
    expect(ride.kind, RideKind.power);
    expect(ride.limit.meters, 20000);
    expect(ride.route, isNull);
    expect(ride.ergStepWatts, PowerHold.defaultStep);
    ride.finish();
    await tester.pumpAndSettle();
  });
}
