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

/// Zone-2-Modus (Wunsch vom 15.12.2026): locker Grundlage fahren nach Zeit oder Kilometern.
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

  Future<void> tapZone2(WidgetTester tester) async {
    final row = find.byKey(const ValueKey('quads:zone2'));
    await tester.scrollUntilVisible(row, 200);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pumpAndSettle();
  }

  testWidgets('Zone 2 nach Zeit: ERG hält die Grundlagen-Watt aus der FTP', (tester) async {
    final container = await open(tester);
    await tapZone2(tester);
    // Standard ist „Zeit“, 60 min.
    expect(find.text('Zone 2'), findsWidgets);
    await tester.tap(find.byKey(const ValueKey('quads:zone2-start')));
    await tester.pumpAndSettle();

    final ride = container.read(indoorRideProvider);
    expect(ride.kind, RideKind.zone2);
    expect(ride.phase, RidePhase.riding);
    expect(ride.isErg, isTrue);
    expect(ride.workout?.totalSeconds, 3600);
    // Ohne eigene FTP rechnet die App mit 200 W → Zone 2 = 65 % = 130 W.
    transport.links['T1']!.ride(watts: 120, cadence: 85);
    await tester.pump(const Duration(seconds: 1));
    expect(ride.targetWatts, 130);
    ride.finish();
    await tester.pumpAndSettle();
  });

  testWidgets('Zone 2 nach Kilometern: Grenze ohne Strecke, endet nach der Distanz', (tester) async {
    final container = await open(tester);
    await tapZone2(tester);
    await tester.tap(find.text('Kilometer'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('quads:zone2-km-20')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('quads:zone2-start')));
    await tester.pumpAndSettle();

    final ride = container.read(indoorRideProvider);
    expect(ride.kind, RideKind.zone2);
    expect(ride.isErg, isTrue);
    expect(ride.limit.meters, 20000);
    expect(ride.remainingMeters, 20000);
    expect(ride.route, isNull);
    ride.finish();
    await tester.pumpAndSettle();
  });
}
