import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/indoor/controller_buttons_screen.dart';
import 'package:aironludi/features/indoor/indoor_providers.dart';
import 'package:aironludi/features/indoor/indoor_ride_controller.dart';
import 'package:aironludi/features/indoor/indoor_screen.dart';
import 'package:aironludi/features/indoor/trainer_devices_screen.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/services/trainer/trainer_transport.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../app_test.dart' show app;
import '../support/fake_heart_rate_transport.dart';
import '../support/fake_trainer_transport.dart';

/// Tasten am Controller frei belegen (Auftrag vom 14.12.2026, Punkt 4).
void main() {
  late FakeTrainerTransport transport;
  const b = [0x23, 0x08, 0xdf, 0xff, 0xff, 0xff, 0x0f];
  const released = [0x23, 0x08, 0xff, 0xff, 0xff, 0xff, 0x0f];

  Future<ProviderContainer> open(WidgetTester tester, Widget screen, {ControllerMapping? mapping}) async {
    transport = FakeTrainerTransport()
      ..services['T1'] = {Ftms.service}
      ..services['C1'] = {ZwiftProtocol.service};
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
    final store = root.container.read(settingsStoreProvider);
    store.setJson(SettingsKeys.trainerDevice, const PairedTrainerDevice(id: 'T1', name: 'D100').toJson()).ignore();
    store
        .setJson(
          SettingsKeys.trainerController,
          const PairedTrainerDevice(id: 'C1', name: 'Zwift Click', zwiftKind: ZwiftDeviceKind.clickV2Right).toJson(),
        )
        .ignore();
    if (mapping != null) store.setJson(SettingsKeys.trainerButtons, mapping.toJson()).ignore();
    await tester.pumpWidget(root);
    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.byType(LiquidTabBar))).push(MaterialPageRoute<void>(builder: (_) => screen));
    await tester.pumpAndSettle();
    return root.container;
  }

  Future<void> guidelines(WidgetTester tester) async {
    expect(tester.takeException(), isNull);
    await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
  }

  testWidgets('Taste drücken, kurz und lang belegen, Vorgabe wiederherstellen', (tester) async {
    final container = await open(tester, const TrainerDevicesScreen());
    final tile = find.byKey(const ValueKey('quads:tasten'));
    await tester.scrollUntilVisible(tile, 200);
    await tester.pumpAndSettle();
    expect(find.text('Schalten wie vorgegeben'), findsOneWidget);
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(find.text('Drück eine Taste am Controller'), findsOneWidget);
    await guidelines(tester);

    transport.links['C1']!
      ..emit(ZwiftProtocol.measurement, b)
      ..emit(ZwiftProtocol.measurement, released);
    await tester.pumpAndSettle();
    expect(find.text('Gedrückt: Taste B'), findsOneWidget);
    final row = find.byKey(const ValueKey('quads:taste-b'));
    expect(find.descendant(of: row, matching: find.text('Kurz: Leichter')), findsOneWidget);

    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(find.text('KURZ DRÜCKEN'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('quads:taste-lang-pauseResume')));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('quads:taste-lang-pauseResume')),
        matching: find.byIcon(Icons.check),
      ),
      findsOneWidget,
    );
    await guidelines(tester);
    Navigator.of(tester.element(find.byType(ButtonBindingScreen))).pop();
    await tester.pumpAndSettle();
    expect(find.descendant(of: row, matching: find.text('Kurz: Leichter · Lang: Pause / Weiter')), findsOneWidget);
    final store = container.read(settingsStoreProvider);
    expect(
      ControllerMapping.fromJson(store.json(SettingsKeys.trainerButtons)).of(ZwiftButton.b).long,
      ControllerAction.pauseResume,
    );

    await tester.tap(find.byKey(const ValueKey('quads:tasten-vorgabe')));
    await tester.pumpAndSettle();
    expect(store.json(SettingsKeys.trainerButtons), isNull);
    expect(find.descendant(of: row, matching: find.text('Kurz: Leichter')), findsOneWidget);
    expect(find.byKey(const ValueKey('quads:tasten-vorgabe')), findsNothing);
  });

  testWidgets('Während der Fahrt: „B“ lang halten pausiert und fährt weiter, kurz schaltet leichter', (tester) async {
    final container = await open(
      tester,
      const IndoorScreen(),
      mapping: ControllerMapping.standard.withBinding(
        ZwiftButton.b,
        const ButtonBinding(short: ControllerAction.shiftDown, long: ControllerAction.pauseResume),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('quads:frei')));
    await tester.pump();
    final ride = container.read(indoorRideProvider);
    final click = transport.links['C1']!;
    transport.links['T1']!.ride(watts: 200, cadence: 90);
    await tester.pump(const Duration(seconds: 1));
    expect(ride.phase, RidePhase.riding);
    final gear = ride.gear;

    click.emit(ZwiftProtocol.measurement, b);
    await tester.pump(const Duration(milliseconds: 700));
    expect(ride.phase, RidePhase.paused);
    click.emit(ZwiftProtocol.measurement, released);
    await tester.pump();
    expect(ride.phase, RidePhase.paused, reason: 'Loslassen nach langem Halten bewirkt nichts mehr');
    expect(ride.gear, gear);

    click.emit(ZwiftProtocol.measurement, b);
    await tester.pump(const Duration(milliseconds: 700));
    click.emit(ZwiftProtocol.measurement, released);
    await tester.pump();
    expect(ride.phase, RidePhase.riding);

    click
      ..emit(ZwiftProtocol.measurement, b)
      ..emit(ZwiftProtocol.measurement, released);
    await tester.pump();
    expect(ride.gear, gear - 1);
    ride.finish();
    await tester.pumpAndSettle();
  });

  testWidgets('Linke Hälfte: Schalter „Ohne Zwift-App betreiben“ erscheint und schaltet die Einstellung', (
    tester,
  ) async {
    final container = await open(tester, const TrainerDevicesScreen());
    final store = container.read(settingsStoreProvider);
    final toggle = find.byKey(const ValueKey('quads:links-wach'));
    // Nur die rechte Hälfte gekoppelt: kein Schalter (sie wird nicht gesperrt).
    expect(toggle, findsNothing);

    transport.services['C2'] = {ZwiftProtocol.rideService};
    await tester.runAsync(
      () => container
          .read(trainerDevicesProvider)
          .pair(
            const FoundTrainerDevice(
              id: 'C2',
              name: 'Zwift Click',
              manufacturer: [
                (companyId: 0x094a, payload: [0x0b, 0x01]),
              ],
            ),
          ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(toggle, 200);
    await tester.pumpAndSettle();
    expect(toggle, findsOneWidget);
    await guidelines(tester);

    // Standard an (Wunsch vom 15.12.2026: links wie rechts), ohne gespeicherten Wert.
    expect(store.contains(SettingsKeys.leftKeepAlive), isFalse);
    expect(tester.widget<SwitchListTile>(toggle).value, isTrue);
    expect(find.textContaining('etwa einmal pro Minute kurz neu'), findsOneWidget);

    // Aus: keine Neustarts mehr, die Freischaltung in der Zwift-App ist nötig.
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(store.boolValue(SettingsKeys.leftKeepAlive), isFalse);
    expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
    expect(find.textContaining('nur, wenn sie in der Zwift-App freigeschaltet ist'), findsOneWidget);
  });
}
