import 'dart:convert';

import 'package:aironludi/data/db/database.dart';
import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/services/trainer/trainer_devices.dart';
import 'package:aironludi/services/trainer/trainer_transport.dart';
import 'package:coach_core/coach_core.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_trainer_transport.dart';

/// AIronSquads (Entscheidung vom 13.12.2026): Trainer und Zwift Click suchen, koppeln, Werte lesen, Befehle senden.
void main() {
  late CoachDatabase db;
  late SettingsStore store;
  late FakeTrainerTransport transport;
  late DateTime now;

  final d100 = FoundTrainerDevice(id: 'T1', name: 'D100', rssi: -55, services: {fullBleUuid(Ftms.service)});
  const clickRight = FoundTrainerDevice(
    id: 'C1',
    name: 'Zwift Click',
    rssi: -60,
    manufacturer: [
      (companyId: 0x094a, payload: [0x0a, 0x01]),
    ],
  );

  TrainerDevices devices() => TrainerDevices(
    transport: transport,
    store: store,
    clock: () => now,
    retryDelays: const [Duration(milliseconds: 5)],
    scanDuration: const Duration(milliseconds: 30),
  );

  Future<void> settle([int milliseconds = 20]) => Future<void>.delayed(Duration(milliseconds: milliseconds));

  setUp(() async {
    db = CoachDatabase(NativeDatabase.memory());
    store = await SettingsStore.open(db);
    transport = FakeTrainerTransport()
      ..services['T1'] = {Ftms.service, ZwiftProtocol.service}
      ..services['C1'] = {ZwiftProtocol.service};
    now = DateTime(2026, 12, 13, 18);
  });
  tearDown(() => db.close());

  test('Suche ordnet Trainer und Controller ein und führt Werbepakete zusammen', () async {
    final rolle = devices();
    await rolle.scan();
    transport
      ..found(const FoundTrainerDevice(id: 'X', name: 'Lautsprecher'))
      ..found(const FoundTrainerDevice(id: 'C1', name: 'Zwift Click', rssi: -60))
      ..found(clickRight)
      ..found(d100);
    await settle(1);
    expect(rolle.found.map((device) => device.label), ['D100', 'Zwift Click (rechts)']);
    expect(rolle.found.map((device) => device.role), [TrainerDeviceRole.trainer, TrainerDeviceRole.controller]);
    rolle.dispose();
  });

  test('Trainer koppeln: Kontrolle anfordern, Werte lesen, Zwift-Schaltung starten', () async {
    final rolle = devices();
    await rolle.pair(d100);
    expect(rolle.trainerState, TrainerLinkState.connected);
    expect(rolle.pairedTrainer, const PairedTrainerDevice(id: 'T1', name: 'D100'));
    expect(AppBackup.isBackedUp(SettingsKeys.trainerDevice), isFalse, reason: 'Kennung gilt nur hier');
    final link = transport.links['T1']!;
    expect(link.written(Ftms.controlPoint), [Ftms.requestControl(), Ftms.startOrResume()]);
    expect(link.written(ZwiftProtocol.command), [ZwiftProtocol.pairTrainer(), ZwiftProtocol.hubStart()]);
    expect(rolle.hasVirtualGears, isFalse, reason: 'erst mit der Antwort des Trainers');

    link.ride(watts: 210, cadence: 88);
    expect(rolle.power, 210);
    expect(rolle.cadence, 88);
    now = now.add(const Duration(seconds: 5));
    expect(rolle.power, isNull, reason: 'veraltet');

    link.emit(ZwiftProtocol.measurement, [0x03, 0x08, 0xc8, 0x01, 0x10, 0x5a]);
    expect(rolle.hasVirtualGears, isTrue);

    link.writes.clear();
    await rolle.apply(const SetTrainerGear(ratio: 2.4, gradePercent: 3));
    expect(link.written(ZwiftProtocol.command), [
      ZwiftProtocol.weights(riderKg: 75),
      ZwiftProtocol.simulation(gradePercent: 3),
      ZwiftProtocol.gearRatio(2.4),
    ]);
    await rolle.apply(const SetTargetPower(250));
    expect(link.written(Ftms.controlPoint), [Ftms.targetPower(250)]);
    rolle.dispose();
  });

  test('Ohne Zwift-Schaltung: Gang wird zur Steigung über FTMS', () async {
    transport.services['T1'] = {Ftms.service};
    final rolle = devices();
    await rolle.pair(d100);
    final link = transport.links['T1']!..writes.clear();
    await rolle.apply(const SetTrainerGear(ratio: 2.4, gradePercent: 2));
    expect(link.written(Ftms.controlPoint), [Ftms.simulation(gradePercent: 2)]);
    expect(link.written(ZwiftProtocol.command), isEmpty);
    rolle.dispose();
  });

  test('Click v2 koppeln: langer Gruß, „+“ schwerer, „B“ leichter', () async {
    final rolle = devices();
    final actions = <ControllerAction>[];
    rolle.actions.listen(actions.add);
    await rolle.pair(clickRight);
    expect(rolle.controllerState, TrainerLinkState.connected);
    expect(rolle.pairedController?.zwiftKind, ZwiftDeviceKind.clickV2Right);
    final link = transport.links['C1']!;
    expect(link.written(ZwiftProtocol.command), [
      [...ascii.encode('RideOn'), 0x02, 0x03],
    ]);

    link
      ..emit(ZwiftProtocol.measurement, [0x23, 0x08, 0xff, 0xdf, 0xff, 0xff, 0x0f]) // „+“
      ..emit(ZwiftProtocol.measurement, [0x23, 0x08, 0xff, 0xff, 0xff, 0xff, 0x0f]) // losgelassen
      ..emit(ZwiftProtocol.measurement, [0x23, 0x08, 0xdf, 0xff, 0xff, 0xff, 0x0f]); // „B“
    await settle(1);
    expect(actions, [ControllerAction.shiftUp, ControllerAction.shiftDown]);
    expect(rolle.lastKeyAt, now);
    rolle.dispose();
  });

  test('Abbruch: verbindet erneut, solange AIronSquads offen ist; Vergessen löscht die Kopplung', () async {
    final rolle = devices();
    await rolle.pair(d100);
    rolle.acquire();
    transport.links['T1']!.drop();
    expect(rolle.trainerState, TrainerLinkState.reconnecting);
    await settle();
    expect(rolle.trainerState, TrainerLinkState.connected);
    expect(transport.connectedIds, ['T1', 'T1']);

    await rolle.forget(TrainerDeviceRole.trainer);
    expect(rolle.pairedTrainer, isNull);
    expect(rolle.trainerState, TrainerLinkState.disconnected);
    rolle.dispose();
  });

  test('Bluetooth aus und ohne Erlaubnis: Grund statt Verbindung', () async {
    transport.state = BleAvailability.poweredOff;
    final rolle = devices();
    await rolle.pair(d100);
    expect(rolle.problem, TrainerProblem.bluetoothOff);
    transport
      ..state = BleAvailability.poweredOn
      ..permissionGranted = false;
    await rolle.scan();
    expect(rolle.problem, TrainerProblem.permissionDenied);
    expect(transport.connectedIds, isEmpty);
    rolle.dispose();
  });

  test('Ohne Bluetooth-Schicht: nicht unterstützt', () async {
    final rolle = TrainerDevices(transport: null, store: store);
    await rolle.scan();
    expect(rolle.problem, TrainerProblem.unsupported);
    rolle.dispose();
  });
}
