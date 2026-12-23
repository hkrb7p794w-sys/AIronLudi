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

/// Radtyp (Wunsch vom 21.12.2026): Gravel, Zeitfahrrad … verändern Tempo und Widerstand wie draußen.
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

  testWidgets('Rad wählen: Physik und Einstellung wechseln', (tester) async {
    final container = await open(tester);
    final ride = container.read(indoorRideProvider);
    expect(ride.setup.bike, BikeType.road);
    final row = find.byKey(const ValueKey('quads:rad'));
    await tester.scrollUntilVisible(row, 200);
    // Der Vorschlag für heute liest die Datenbank; sie antwortet nur in echter Zeit.
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(find.textContaining('Rennrad'), findsWidgets);
    await tester.tap(row);
    await tester.pumpAndSettle();
    final gravel = find.byKey(const ValueKey('quads:rad-gravelOffroad'));
    await tester.ensureVisible(gravel);
    await tester.pumpAndSettle();
    await tester.tap(gravel);
    await tester.pumpAndSettle();

    expect(ride.setup.bike, BikeType.gravelOffroad);
    expect(ride.setup.crr, BikeType.gravelOffroad.crr);
    expect(container.read(settingsStoreProvider).string(SettingsKeys.trainerBike), 'gravelOffroad');
    // Für Rennplan und Verpflegung gilt das neue Rad ebenfalls.
    expect(container.read(indoorSetupProvider).bike, BikeType.gravelOffroad);
    expect(find.textContaining('Gravelbike auf Schotter'), findsOneWidget);

    // Gleiche Watt in der freien Fahrt: langsamer als mit dem Rennrad.
    ride.start();
    transport.links['T1']!.ride(watts: 200, cadence: 85);
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    final gravelSpeed = ride.speedKmh;
    expect(gravelSpeed, lessThan(CyclingPhysics.steadySpeed(200, 0, RideSetup.forBike(BikeType.road)) * 3.6 - 2));
    ride.finish();
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('Radtyp geht an den Trainer, abschaltbar', (tester) async {
    final container = await open(tester);
    final ride = container.read(indoorRideProvider);
    final link = transport.links['T1']!;
    List<int> last() => link.written(Ftms.controlPoint).last;
    ride
      ..setBike(BikeType.mtb)
      ..start();
    await tester.pump(const Duration(seconds: 1));
    final devices = container.read(trainerDevicesProvider);
    await devices.apply(const SetSimulation(1));
    final mtb = RideSetup.forBike(BikeType.mtb);
    expect(last(), Ftms.simulation(gradePercent: 1, crr: mtb.crr, cw: mtb.cw));
    expect(last().sublist(5), [80, 27]);

    container.read(bikeFeelProvider.notifier).set(false);
    await tester.pump();
    await devices.apply(const SetSimulation(1));
    expect(last(), Ftms.simulation(gradePercent: 1), reason: 'feste Werte wie bisher');
    expect(container.read(settingsStoreProvider).boolValue(SettingsKeys.trainerBikeFeel), isFalse);
    ride.setBike(BikeType.aero);
    await devices.apply(const SetSimulation(1));
    expect(last(), Ftms.simulation(gradePercent: 1));
    ride.finish();
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('Schalter „Radtyp am Trainer spüren“', (tester) async {
    final container = await open(tester);
    final tile = find.byKey(const ValueKey('quads:rad-spueren'));
    await tester.scrollUntilVisible(tile, 200);
    // Der Vorschlag für heute liest die Datenbank; sie antwortet nur in echter Zeit.
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(container.read(bikeFeelProvider), isFalse);
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(container.read(bikeFeelProvider), isTrue);
    expect(container.read(settingsStoreProvider).contains(SettingsKeys.trainerBikeFeel), isFalse);
  });
}
