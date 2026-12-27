import 'dart:convert';

import 'package:aironludi/data/db/database.dart';
import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/services/trainer/trainer_devices.dart';
import 'package:aironludi/services/trainer/trainer_transport.dart';
import 'package:coach_core/coach_core.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_trainer_transport.dart';

/// AIronQuads (Entscheidung vom 13.12.2026): Trainer und Zwift Click suchen, koppeln, Werte lesen, Befehle senden.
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
      // Wie das echte Gerät: Der Click v2 führt seine Kennlinien unter FC82, nicht unter dem langen Zwift-Dienst.
      ..services['C1'] = {ZwiftProtocol.rideService};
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

  test('Seite verlassen und gleich wieder öffnen: Der Trainer verbindet sich wieder', () async {
    final rolle = devices();
    await rolle.pair(d100);
    rolle.acquire();
    transport.links['T1']!.closeDelay = const Duration(milliseconds: 30);
    rolle
      ..release()
      ..acquire();
    await settle(120);
    expect(rolle.trainerState, TrainerLinkState.connected);
    rolle.dispose();
  });

  test('Seite verlassen, bevor Bluetooth bereit ist: keine Verbindung; erneutes Öffnen verbindet', () async {
    await store.setJson(SettingsKeys.trainerDevice, const PairedTrainerDevice(id: 'T1', name: 'D100').toJson());
    transport.permissionDelay = const Duration(milliseconds: 20);
    final rolle = devices();
    rolle
      ..acquire()
      ..release();
    await settle(60);
    expect(transport.connectedIds, isEmpty);
    expect(rolle.trainerState, TrainerLinkState.disconnected);

    rolle.acquire();
    await settle(60);
    expect(transport.connectedIds, ['T1']);
    expect(rolle.trainerState, TrainerLinkState.connected);
    rolle.dispose();
  });

  test('Seite verlassen, während die alte Verbindung noch schließt: keine neue Verbindung', () async {
    final rolle = devices();
    await rolle.pair(d100);
    rolle.acquire();
    transport.links['T1']!.closeDelay = const Duration(milliseconds: 20);
    final pairing = rolle.pair(d100);
    await settle(5);
    rolle.release();
    await pairing;
    await settle(60);
    expect(transport.connectedIds, ['T1']);
    expect(rolle.trainerState, TrainerLinkState.disconnected);
    rolle.dispose();
  });

  test('Vergessen, bevor Bluetooth bereit ist: keine Verbindung', () async {
    await store.setJson(SettingsKeys.trainerDevice, const PairedTrainerDevice(id: 'T1', name: 'D100').toJson());
    transport.permissionDelay = const Duration(milliseconds: 20);
    final rolle = devices()..acquire();
    await rolle.forget(TrainerDeviceRole.trainer);
    await settle(60);
    expect(transport.connectedIds, isEmpty);
    expect(rolle.trainerState, TrainerLinkState.disconnected);
    rolle.dispose();
  });

  test('Bluetooth aus, während die alte Verbindung noch schließt: keine neue Verbindung', () async {
    final rolle = devices();
    await rolle.pair(d100);
    rolle.acquire();
    transport.links['T1']!.closeDelay = const Duration(milliseconds: 20);
    final pairing = rolle.pair(d100);
    await settle(5);
    transport.switchBluetooth(on: false);
    await pairing;
    await settle(60);
    expect(transport.connectedIds, ['T1']);
    expect(rolle.trainerState, TrainerLinkState.disconnected);
    expect(rolle.problem, TrainerProblem.bluetoothOff);
    rolle.dispose();
  });

  test('Seite verlassen, während ein Controller auf den nächsten Versuch wartet: er bleibt getrennt', () async {
    final rolle = devices();
    await rolle.pair(d100);
    await rolle.pair(clickRight);
    rolle.acquire();
    transport
      ..links['T1']!.closeDelay = const Duration(milliseconds: 40)
      ..permissionDelay = const Duration(milliseconds: 80);
    transport.links['C1']!.drop();
    rolle.release();
    await settle(200);
    expect(transport.connectedIds, ['T1', 'C1']);
    expect(rolle.controllers.single.state, TrainerLinkState.disconnected);
    rolle.dispose();
  });

  test('Beendet, bevor Bluetooth bereit ist: beobachtet Bluetooth nicht mehr', () async {
    await store.setJson(SettingsKeys.trainerDevice, const PairedTrainerDevice(id: 'T1', name: 'D100').toJson());
    transport.permissionDelay = const Duration(milliseconds: 20);
    devices()
      ..acquire()
      ..dispose();
    await settle(60);
    expect(transport.isAvailabilityWatched, isFalse);
    expect(transport.connectedIds, isEmpty);
  });

  test('Anderer Trainer gewählt, während der gekoppelte noch auf Bluetooth wartet: der gewählte zählt', () async {
    await store.setJson(SettingsKeys.trainerDevice, const PairedTrainerDevice(id: 'T0', name: 'Alt').toJson());
    transport.permissionDelay = const Duration(milliseconds: 20);
    final rolle = devices()..acquire();
    await rolle.pair(d100);
    await settle(60);
    expect(transport.connectedIds, ['T1']);
    expect(rolle.trainerState, TrainerLinkState.connected);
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

  test('Radtyp: Luft- und Rollwiderstand und Gewicht auch für die Zwift-Schaltung', () async {
    final rolle = devices();
    await rolle.pair(d100);
    final link = transport.links['T1']!..emit(ZwiftProtocol.measurement, [0x03, 0x08, 0xc8, 0x01, 0x10, 0x5a]);
    expect(rolle.hasVirtualGears, isTrue);
    await rolle.apply(const SetTrainerGear(ratio: 2.4, gradePercent: 3));
    link.writes.clear();
    final gravel = RideSetup.forBike(BikeType.gravelOffroad);
    rolle.bike = gravel;
    await rolle.apply(const SetTrainerGear(ratio: 2.4, gradePercent: 3));
    expect(link.written(ZwiftProtocol.command), [
      ZwiftProtocol.weights(riderKg: 75, bikeKg: gravel.bikeKg),
      ZwiftProtocol.simulation(gradePercent: 3, crr: gravel.crr, cwa: gravel.cw),
      ZwiftProtocol.gearRatio(2.4),
    ]);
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
    expect(rolle.controllers.single.state, TrainerLinkState.connected);
    expect(rolle.controllers.single.paired.zwiftKind, ZwiftDeviceKind.clickV2Right);
    final link = transport.links['C1']!;
    expect(link.written(ZwiftProtocol.command), [
      [...ascii.encode('RideOn'), 0x02, 0x03],
    ]);
    expect(link.usedServices, {fullBleUuid(ZwiftProtocol.rideService)}, reason: 'Dienst FC82 (Bericht vom 15.12.2026)');

    link
      ..emit(ZwiftProtocol.measurement, [0x23, 0x08, 0xff, 0xdf, 0xff, 0xff, 0x0f]) // „+“
      ..emit(ZwiftProtocol.measurement, [0x23, 0x08, 0xff, 0xff, 0xff, 0xff, 0x0f]) // losgelassen
      ..emit(ZwiftProtocol.measurement, [0x23, 0x08, 0xdf, 0xff, 0xff, 0xff, 0x0f]); // „B“
    await settle(1);
    expect(actions, [ControllerAction.shiftUp, ControllerAction.shiftDown]);
    expect(rolle.lastKeyAt, now);
    rolle.dispose();
  });

  test('Zwift-Dienst je Gerät: Controller zuerst FC82, Trainer zuerst den langen Dienst, sonst den anderen', () async {
    // Ein Gerät mit beiden Diensten und ein älterer Controller nur mit dem langen.
    transport
      ..services['C1'] = {ZwiftProtocol.rideService, ZwiftProtocol.service}
      ..services['C2'] = {ZwiftProtocol.service}
      ..services['T1'] = {Ftms.service, ZwiftProtocol.rideService};
    final rolle = devices();
    await rolle.pair(clickRight);
    await rolle.pair(
      const FoundTrainerDevice(
        id: 'C2',
        name: 'Zwift Play',
        manufacturer: [
          (companyId: 0x094a, payload: [0x03]),
        ],
      ),
    );
    await rolle.pair(d100);
    expect(rolle.controllers.map((controller) => controller.state), [
      TrainerLinkState.connected,
      TrainerLinkState.connected,
    ]);
    expect(transport.links['C1']!.usedServices, {fullBleUuid(ZwiftProtocol.rideService)});
    expect(transport.links['C2']!.usedServices, {fullBleUuid(ZwiftProtocol.service)});
    final trainer = transport.links['T1']!;
    expect(trainer.written(ZwiftProtocol.command), [ZwiftProtocol.pairTrainer(), ZwiftProtocol.hubStart()]);
    expect(trainer.usedServices, contains(fullBleUuid(ZwiftProtocol.rideService)));

    // Die Schaltung des Trainers bekommt Gänge unter dem Dienst, den sie hat.
    trainer
      ..emit(ZwiftProtocol.measurement, [0x03, 0x08, 0xc8, 0x01])
      ..writes.clear();
    await rolle.apply(const SetTrainerGear(ratio: 2.4, gradePercent: 3));
    expect(trainer.written(ZwiftProtocol.command), hasLength(3));
    expect(rolle.trainerState, TrainerLinkState.connected);
    rolle.dispose();
  });

  test('Tasten frei belegen (Auftrag vom 14.12.2026): gespeichert, lang halten, jede Taste gemeldet', () async {
    final rolle = TrainerDevices(
      transport: transport,
      store: store,
      clock: () => now,
      retryDelays: const [],
      longPress: const Duration(milliseconds: 10),
    );
    final actions = <ControllerAction>[];
    final presses = <ZwiftButton>[];
    rolle.actions.listen(actions.add);
    rolle.presses.listen(presses.add);
    await rolle.pair(clickRight);
    expect(rolle.buttonMapping.isStandard, isTrue);
    await rolle.setButtonMapping(
      ControllerMapping.standard
          .withBinding(
            ZwiftButton.b,
            const ButtonBinding(short: ControllerAction.shiftDown, long: ControllerAction.pauseResume),
          )
          .withBinding(ZwiftButton.y, const ButtonBinding(short: ControllerAction.fuelTaken)),
    );
    expect(store.json(SettingsKeys.trainerButtons), isNotNull);
    expect(AppBackup.isBackedUp(SettingsKeys.trainerButtons), isFalse);

    const b = [0x23, 0x08, 0xdf, 0xff, 0xff, 0xff, 0x0f];
    const y = [0x23, 0x08, 0xbf, 0xff, 0xff, 0xff, 0x0f];
    const released = [0x23, 0x08, 0xff, 0xff, 0xff, 0xff, 0x0f];
    final link = transport.links['C1']!;

    // „B“ lang halten: nach der Haltezeit Pause, beim Loslassen nichts mehr.
    link.emit(ZwiftProtocol.measurement, b);
    await settle(1);
    expect(actions, isEmpty);
    await settle(30);
    expect(actions, [ControllerAction.pauseResume]);
    link.emit(ZwiftProtocol.measurement, released);
    await settle(1);
    expect(actions, [ControllerAction.pauseResume]);

    // Kurz: leichter beim Loslassen; „Y“ hakt die Verpflegung ab.
    link
      ..emit(ZwiftProtocol.measurement, b)
      ..emit(ZwiftProtocol.measurement, released)
      ..emit(ZwiftProtocol.measurement, y)
      ..emit(ZwiftProtocol.measurement, released);
    await settle(30);
    expect(actions, [ControllerAction.pauseResume, ControllerAction.shiftDown, ControllerAction.fuelTaken]);
    expect(presses, [ZwiftButton.b, ZwiftButton.b, ZwiftButton.y]);

    // Die nächste Verwaltung liest die Belegung; die Vorgabe löscht den Eintrag.
    final again = devices();
    expect(again.buttonMapping.of(ZwiftButton.y).short, ControllerAction.fuelTaken);
    again.dispose();
    await rolle.setButtonMapping(ControllerMapping.standard);
    expect(store.json(SettingsKeys.trainerButtons), isNull);
    rolle.dispose();
  });

  test('Beide Hälften des Click v2 zugleich (Wunsch vom 14.12.2026): eigener Tastenstand je Hälfte', () async {
    transport.services['C2'] = {ZwiftProtocol.service};
    const clickLeft = FoundTrainerDevice(
      id: 'C2',
      name: 'Zwift Click',
      rssi: -62,
      manufacturer: [
        (companyId: 0x094a, payload: [0x0b, 0x01]),
      ],
    );
    final rolle = devices();
    final actions = <ControllerAction>[];
    rolle.actions.listen(actions.add);
    await rolle.pair(clickRight);
    await rolle.pair(clickLeft);
    expect(rolle.controllers.map((controller) => (controller.paired.name, controller.state)), [
      ('Zwift Click (rechts)', TrainerLinkState.connected),
      ('Zwift Click (links)', TrainerLinkState.connected),
    ]);
    expect(store.json(SettingsKeys.trainerController2), isNotNull);
    expect(AppBackup.isBackedUp(SettingsKeys.trainerController2), isFalse, reason: 'Kennung gilt nur hier');
    expect(transport.links['C2']!.written(ZwiftProtocol.command), isNotEmpty, reason: 'Gruß an die linke Hälfte');

    const released = [0x23, 0x08, 0xff, 0xff, 0xff, 0xff, 0x0f];
    transport.links['C1']!.emit(ZwiftProtocol.measurement, [0x23, 0x08, 0xff, 0xdf, 0xff, 0xff, 0x0f]); // „+“ halten
    transport.links['C2']!.emit(ZwiftProtocol.measurement, [0x23, 0x08, 0xff, 0xfb, 0xff, 0xff, 0x0f]); // „−“ links
    transport.links['C1']!.emit(ZwiftProtocol.measurement, [0x23, 0x08, 0xff, 0xdf, 0xff, 0xff, 0x0f]); // noch gehalten
    transport.links['C2']!.emit(ZwiftProtocol.measurement, released);
    await settle(1);
    expect(actions, [ControllerAction.shiftUp, ControllerAction.shiftDown]);
    expect(rolle.controllers.map((controller) => controller.lastKeyAt), [now, now]);

    // Eine weitere rechte Hälfte ersetzt die rechte, die linke bleibt.
    transport.services['C3'] = {ZwiftProtocol.service};
    await rolle.pair(
      const FoundTrainerDevice(
        id: 'C3',
        name: 'Zwift Click',
        manufacturer: [
          (companyId: 0x094a, payload: [0x0a, 0x01]),
        ],
      ),
    );
    expect(rolle.controllers.map((controller) => controller.paired.id), ['C3', 'C2']);

    // Vergessen trifft nur den gewählten Controller.
    await rolle.forget(TrainerDeviceRole.controller, id: 'C3');
    expect(rolle.controllers.map((controller) => controller.paired.id), ['C2']);
    expect(rolle.controllers.single.state, TrainerLinkState.connected);
    await rolle.forget(TrainerDeviceRole.controller);
    expect(rolle.controllers, isEmpty);
    rolle.dispose();
  });

  group('Linke Hälfte wie die rechte (Wunsch vom 15.12.2026)', () {
    const clickLeft = FoundTrainerDevice(
      id: 'C2',
      name: 'Zwift Click',
      manufacturer: [
        (companyId: 0x094a, payload: [0x0b, 0x01]),
      ],
    );
    const locked = [0xff, 0x05, 0x00, 0xea, 0x05, 0x04, 0x08, 0x03, 0x10, 0x01];
    const released = [0x23, 0x08, 0xff, 0xff, 0xff, 0xff, 0x0f];
    const plus = [0x23, 0x08, 0xff, 0xdf, 0xff, 0xff, 0x0f];
    const minusLeft = [0x23, 0x08, 0xff, 0xfb, 0xff, 0xff, 0x0f];

    TrainerDevices halves({Duration silentAfter = const Duration(minutes: 5)}) => TrainerDevices(
      transport: transport,
      store: store,
      clock: () => now,
      retryDelays: const [Duration(milliseconds: 5)],
      restartDelay: const Duration(milliseconds: 5),
      restartGrace: const Duration(milliseconds: 40),
      silentAfter: silentAfter,
    );

    setUp(() => transport.services['C2'] = {ZwiftProtocol.rideService});

    test('Gesperrt gemeldet: Neustart, still wieder verbinden, Gruß, Tasten kommen wieder', () async {
      final rolle = halves();
      final actions = <ControllerAction>[];
      rolle.actions.listen(actions.add);
      await rolle.pair(clickLeft);
      rolle.acquire();
      final states = <TrainerLinkState>[];
      rolle.addListener(() => states.add(rolle.controllers.single.state));
      final first = transport.links['C2']!;
      first.emit(ZwiftProtocol.measurement, locked);
      await settle(1);
      expect(first.written(ZwiftProtocol.command).last, ZwiftProtocol.restart());

      first.drop(); // startet neu
      await settle(50);
      expect(transport.connectedIds, ['C2', 'C2']);
      expect(states, isNotEmpty);
      expect(states, everyElement(TrainerLinkState.connected), reason: 'kein „Verbindung unterbrochen“ je Minute');
      final second = transport.links['C2']!;
      expect(second, isNot(same(first)));
      expect(second.written(ZwiftProtocol.command), [ZwiftProtocol.pairController(ZwiftDeviceKind.clickV2Left)]);

      second
        ..emit(ZwiftProtocol.measurement, minusLeft)
        ..emit(ZwiftProtocol.measurement, released);
      await settle(1);
      expect(actions, [ControllerAction.shiftDown]);

      // Nach der nächsten Minute wieder.
      second.emit(ZwiftProtocol.measurement, locked);
      await settle(1);
      expect(second.written(ZwiftProtocol.command).last, ZwiftProtocol.restart());
      rolle.dispose();
    });

    test('Neustart ohne Abbruch: nach der Wartezeit selbst neu verbinden; meldet sie weiter, nicht', () async {
      final rolle = halves();
      await rolle.pair(clickLeft);
      rolle.acquire();
      transport.links['C2']!.emit(ZwiftProtocol.measurement, locked);
      await settle(150);
      expect(transport.connectedIds, ['C2', 'C2']);
      expect(rolle.controllers.single.state, TrainerLinkState.connected);

      final link = transport.links['C2']!..emit(ZwiftProtocol.measurement, locked);
      await settle(1);
      expect(link.written(ZwiftProtocol.command).last, ZwiftProtocol.restart());
      link.emit(ZwiftProtocol.measurement, released); // meldet weiter
      await settle(150);
      expect(transport.connectedIds, ['C2', 'C2'], reason: 'Neustart blieb aus, die Hälfte arbeitet');
      rolle.dispose();
    });

    test('Still ohne Meldung: linke Hälfte neu starten, rechte nicht', () async {
      final rolle = halves(silentAfter: const Duration(milliseconds: 300));
      await rolle.pair(clickRight);
      await rolle.pair(clickLeft);
      rolle.acquire();
      final left = transport.links['C2']!;
      await settle(150);
      left.emit(ZwiftProtocol.measurement, released); // Lebenszeichen schiebt die Grenze
      await settle(150);
      expect(left.written(ZwiftProtocol.command), hasLength(1), reason: 'nur der Gruß');
      await settle(250);
      expect(left.written(ZwiftProtocol.command).last, ZwiftProtocol.restart());
      expect(transport.connectedIds.where((id) => id == 'C2'), hasLength(2), reason: 'danach wieder verbunden');
      expect(transport.connectedIds.where((id) => id == 'C1'), hasLength(1));
      expect(transport.links['C1']!.written(ZwiftProtocol.command), [
        ZwiftProtocol.pairController(ZwiftDeviceKind.clickV2Right),
      ]);
      rolle.dispose();
    });

    test('„Ohne Zwift-App betreiben“: Standard an, nur auf diesem Telefon; aus gibt es keinen Neustart', () async {
      final rolle = halves(silentAfter: const Duration(milliseconds: 100));
      await rolle.pair(clickRight);
      expect(rolle.hasLeftController, isFalse, reason: 'Schalter nur mit linker Hälfte');
      await rolle.pair(clickLeft);
      rolle.acquire();
      expect(rolle.hasLeftController, isTrue);
      expect(rolle.leftKeepAlive, isTrue, reason: 'arbeitet ohne Zutun wie die rechte');

      await rolle.setLeftKeepAlive(false);
      expect(AppBackup.isBackedUp(SettingsKeys.leftKeepAlive), isFalse, reason: 'gilt nur hier');
      expect(store.boolValue(SettingsKeys.leftKeepAlive), isFalse);
      final left = transport.links['C2']!..emit(ZwiftProtocol.measurement, locked);
      await settle(200);
      expect(left.written(ZwiftProtocol.command), hasLength(1), reason: 'nur der Gruß, auch nach der Stille');
      expect(transport.connectedIds.where((id) => id == 'C2'), hasLength(1));

      await rolle.setLeftKeepAlive(true);
      left.emit(ZwiftProtocol.measurement, locked);
      await settle(1);
      expect(left.written(ZwiftProtocol.command).last, ZwiftProtocol.restart());
      rolle.dispose();
    });

    test('Weitergereichte Tasten der rechten Hälfte zählen nur einmal', () async {
      final rolle = halves();
      final actions = <ControllerAction>[];
      rolle.actions.listen(actions.add);
      await rolle.pair(clickRight);
      await rolle.pair(clickLeft);
      rolle.acquire();
      final right = transport.links['C1']!;
      final left = transport.links['C2']!;
      // „+“ rechts kommt über beide Hälften.
      right.emit(ZwiftProtocol.measurement, plus);
      left.emit(ZwiftProtocol.measurement, plus);
      right.emit(ZwiftProtocol.measurement, released);
      left.emit(ZwiftProtocol.measurement, released);
      await settle(1);
      expect(actions, [ControllerAction.shiftUp]);

      // Schläft die rechte Hälfte, schaltet ihr Druck über die linke.
      transport.failConnects = 100;
      right.drop();
      left
        ..emit(ZwiftProtocol.measurement, plus)
        ..emit(ZwiftProtocol.measurement, released);
      await settle(1);
      expect(actions, [ControllerAction.shiftUp, ControllerAction.shiftUp]);
      rolle.dispose();
    });
  });

  test('Abbruch: verbindet erneut, solange AIronQuads offen ist; Vergessen löscht die Kopplung', () async {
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

  test('Wiederverbinden (14.12.2026): versucht es weiter, solange AIronQuads offen ist, und stellt den Widerstand '
      'gleich wieder her', () async {
    final rolle = devices();
    await rolle.pair(d100);
    rolle.acquire();
    await rolle.apply(const SetSimulation(4));
    transport.failConnects = 4;
    transport.links['T1']!.drop();
    await settle(15);
    expect(rolle.trainerState, TrainerLinkState.reconnecting, reason: 'gibt nach den schnellen Versuchen nicht auf');
    expect(rolle.problem, TrainerProblem.unreachable);
    await settle(60);
    expect(rolle.trainerState, TrainerLinkState.connected);
    expect(rolle.problem, isNull);
    expect(transport.connectedIds.length, 6);
    expect(
      transport.links['T1']!.written(Ftms.controlPoint).last,
      Ftms.simulation(gradePercent: 4),
      reason: 'ohne auf den nächsten Befehl der Fahrt zu warten',
    );
    rolle.dispose();
  });

  test('Schlafender Click: verbindet wieder, ohne den Trainer als unerreichbar zu melden', () async {
    final rolle = devices();
    await rolle.pair(d100);
    await rolle.pair(clickRight);
    rolle.acquire();
    transport.failConnects = 3;
    transport.links['C1']!.drop();
    await settle(15);
    expect(rolle.controllers.single.state, TrainerLinkState.reconnecting);
    expect(rolle.problem, isNull);
    await settle(60);
    expect(rolle.controllers.single.state, TrainerLinkState.connected);
    expect(rolle.trainerState, TrainerLinkState.connected);
    rolle.dispose();
  });

  test('Steuerung verloren: neu anfordern und den letzten Befehl wiederholen', () async {
    final rolle = devices();
    await rolle.pair(d100);
    await rolle.apply(const SetTargetPower(220));
    final link = transport.links['T1']!..writes.clear();

    link.emit(Ftms.status, [FtmsStatus.controlPermissionLost]);
    await settle(1);
    expect(link.written(Ftms.controlPoint), [Ftms.requestControl(), Ftms.startOrResume(), Ftms.targetPower(220)]);

    link.writes.clear();
    link.emit(Ftms.controlPoint, [0x80, 0x05, FtmsResult.controlNotPermitted.code]);
    await settle(1);
    expect(link.written(Ftms.controlPoint), isEmpty, reason: 'höchstens alle fünf Sekunden');

    now = now.add(const Duration(seconds: 6));
    link.emit(Ftms.controlPoint, [0x80, 0x05, FtmsResult.controlNotPermitted.code]);
    await settle(1);
    expect(link.written(Ftms.controlPoint), [Ftms.requestControl(), Ftms.startOrResume(), Ftms.targetPower(220)]);

    link.writes.clear();
    now = now.add(const Duration(seconds: 6));
    link.emit(Ftms.controlPoint, [0x80, 0x00, FtmsResult.controlNotPermitted.code]);
    await settle(1);
    expect(
      link.written(Ftms.controlPoint),
      isEmpty,
      reason: 'keine Schleife, wenn die Anforderung selbst abgelehnt wird',
    );
    rolle.dispose();
  });

  test('Zwift-Schaltung meldet sich später: Gang geht dann an die Schaltung', () async {
    final rolle = devices();
    await rolle.pair(d100);
    final link = transport.links['T1']!..writes.clear();
    await rolle.apply(const SetTrainerGear(ratio: 3.03, gradePercent: 1));
    expect(link.written(Ftms.controlPoint), [Ftms.simulation(gradePercent: 1)]);
    expect(link.written(ZwiftProtocol.command), isEmpty);

    link.emit(ZwiftProtocol.measurement, [0x03, 0x08, 0xc8, 0x01, 0x10, 0x5a]);
    await settle(1);
    expect(link.written(ZwiftProtocol.command), [
      ZwiftProtocol.weights(riderKg: 75),
      ZwiftProtocol.simulation(gradePercent: 1),
      ZwiftProtocol.gearRatio(3.03),
    ]);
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

  group('Kalibrieren per Spin-Down (Entscheidung vom 14.12.2026)', () {
    /// Fähigkeiten mit Bit 15 der Zielwerte („Spin Down Control Supported“).
    const withSpinDown = [0x02, 0x40, 0x00, 0x00, 0x08, 0xa0, 0x00, 0x00];

    test('Ablauf: Befehl, Tempobereich, Aufhören auf Meldung, Erfolg', () async {
      transport
        ..services['T1'] = {Ftms.service}
        ..features['T1'] = withSpinDown;
      final rolle = devices();
      await rolle.pair(d100);
      expect(rolle.canSpinDown, isTrue);
      final link = transport.links['T1']!..writes.clear();

      await rolle.startSpinDown();
      expect(link.written(Ftms.controlPoint), [Ftms.requestControl(), Ftms.spinDown()]);
      expect(rolle.spinDown?.phase, SpinDownPhase.starting);
      // Ein zweiter Start während des Ablaufs sendet nichts.
      await rolle.startSpinDown();
      expect(link.written(Ftms.controlPoint), hasLength(2));

      link.emit(Ftms.controlPoint, [0x80, 0x00, 0x01]);
      link.emit(Ftms.controlPoint, [0x80, 0x13, 0x01, 0xc4, 0x09, 0x8c, 0x0a]);
      expect(rolle.spinDown?.phase, SpinDownPhase.speedUp);
      expect(rolle.spinDown?.targetHighKmh, 27);
      link.ride(watts: 250, cadence: 95, speedKmh: 26);
      expect(rolle.speedKmh, 26);
      expect(rolle.spinDown?.pace(rolle.speedKmh), SpinDownPace.hold);

      link.emit(Ftms.status, [0x14, 0x04]);
      expect(rolle.spinDown?.phase, SpinDownPhase.coast);
      link.emit(Ftms.status, [0x14, 0x02, 0x10, 0x27]);
      expect(rolle.spinDown?.phase, SpinDownPhase.success);
      expect(rolle.spinDown?.spinDownTime, const Duration(seconds: 10));
      expect(link.written(Ftms.controlPoint), hasLength(2), reason: 'Erfolg ist kein Verlust der Steuerung');
      rolle.dispose();
    });

    test('Abbrechen, keine Antwort, Verbindung weg, Bitte des Trainers', () async {
      transport
        ..services['T1'] = {Ftms.service}
        ..features['T1'] = withSpinDown;
      final rolle = TrainerDevices(
        transport: transport,
        store: store,
        clock: () => now,
        retryDelays: const [],
        spinDownTimeout: const Duration(milliseconds: 10),
      );
      await rolle.pair(d100);
      final link = transport.links['T1']!;

      link.emit(Ftms.status, [0x14, 0x01]);
      expect(rolle.spinDownRequested, isTrue);
      await rolle.startSpinDown();
      expect(rolle.spinDownRequested, isFalse);
      link.writes.clear();
      await rolle.cancelSpinDown();
      expect(rolle.spinDown, isNull);
      expect(link.written(Ftms.controlPoint), [Ftms.startOrResume()]);

      await rolle.startSpinDown();
      await settle();
      expect(rolle.spinDown?.failure, SpinDownFailure.timeout);

      await rolle.startSpinDown();
      expect(rolle.spinDown?.phase, SpinDownPhase.starting);
      link.drop();
      await settle(1);
      expect(rolle.spinDown?.failure, SpinDownFailure.disconnected);
      rolle.dispose();
    });

    test('Ohne die Fähigkeit: nichts senden', () async {
      transport.services['T1'] = {Ftms.service};
      final rolle = devices();
      await rolle.pair(d100);
      expect(rolle.canSpinDown, isFalse);
      final link = transport.links['T1']!..writes.clear();
      await rolle.startSpinDown();
      expect(link.written(Ftms.controlPoint), isEmpty);
      expect(rolle.spinDown, isNull);
      rolle.dispose();
    });
  });

  group('Eigene Sensoren (Auftrag vom 23.12.2026)', () {
    final meter = FoundTrainerDevice(
      id: 'P1',
      name: 'Assioma',
      rssi: -50,
      services: {fullBleUuid(CyclingPower.service)},
    );
    final cadence = FoundTrainerDevice(id: 'K1', rssi: -70, services: {fullBleUuid(CyclingCadence.service)});

    /// Watt, dazu Kurbelumdrehungen und Zeit in Sekunden.
    List<int> power(int watts, [int? turns, int seconds = 0]) => [
      if (turns == null) 0x00 else 0x20, 0x00, watts & 0xff, watts >> 8, //
      if (turns != null) ...[turns, 0, 0, seconds * 4],
    ];

    setUp(() {
      transport
        ..services['P1'] = {CyclingPower.service}
        ..services['K1'] = {CyclingCadence.service};
    });

    test('Suche: Art und Name; ein Trainer mit Watt-Dienst bleibt Trainer', () async {
      final rolle = devices();
      await rolle.scan();
      transport
        ..found(meter)
        ..found(cadence)
        ..found(
          FoundTrainerDevice(
            id: 'T1',
            name: 'D100',
            rssi: -80,
            services: {fullBleUuid(CyclingPower.service), fullBleUuid(Ftms.service)},
          ),
        );
      await settle(1);
      expect(
        [for (final device in rolle.found) (device.label, device.role)],
        [
          ('Assioma', TrainerDeviceRole.powerMeter),
          ('Trittfrequenzsensor', TrainerDeviceRole.cadenceSensor),
          ('D100', TrainerDeviceRole.trainer),
        ],
      );
      rolle.dispose();
    });

    test('Werte gehen denen des Trainers vor; veraltet oder getrennt gilt wieder der Trainer', () async {
      final rolle = devices()..acquire();
      await rolle.pair(d100);
      await rolle.pair(meter);
      await rolle.pair(cadence);
      final (trainer, watts, crank) = (transport.links['T1']!, transport.links['P1']!, transport.links['K1']!);
      trainer.ride(watts: 200, cadence: 80);
      expect((rolle.power, rolle.cadence), (200, 80));

      watts.emit(CyclingPower.measurement, power(210, 1));
      // Eine Umdrehung reicht noch nicht für die Trittfrequenz.
      expect((rolle.power, rolle.cadence), (210, 80));
      now = now.add(const Duration(seconds: 2));
      trainer.ride(watts: 200, cadence: 80);
      watts.emit(CyclingPower.measurement, power(212, 4, 2));
      expect((rolle.power, rolle.cadence), (212, 90));

      crank.emit(CyclingCadence.measurement, [0x02, 1, 0, 0, 0]);
      now = now.add(const Duration(seconds: 1));
      crank.emit(CyclingCadence.measurement, [0x02, 2, 0, 0, 4]);
      expect((rolle.power, rolle.cadence), (212, 60));
      expect((rolle.trainerPower, rolle.trainerCadence), (200, 80));
      expect([for (final sensor in rolle.sensors) (sensor.power, sensor.cadence)], [(212, 90), (null, 60)]);

      now = now.add(const Duration(seconds: 4));
      trainer.ride(watts: 190, cadence: 79);
      expect((rolle.power, rolle.cadence), (190, 79));

      watts.emit(CyclingPower.measurement, power(205));
      expect(rolle.power, 205);
      watts.drop();
      expect(rolle.power, 190);
      expect(rolle.problem, isNull);
      // Verbindet sich von selbst wieder, der Trainer blieb verbunden.
      await settle(40);
      expect(rolle.sensors.first.state, TrainerLinkState.connected);
      expect(transport.connectedIds.where((id) => id == 'T1'), hasLength(1));
      rolle.dispose();
    });

    test('Kopplung bleibt gespeichert und lässt sich einzeln vergessen', () async {
      final rolle = devices();
      await rolle.pair(meter);
      await rolle.pair(cadence);
      rolle.dispose();
      final next = devices()..acquire();
      await settle();
      expect([for (final sensor in next.sensors) sensor.state], everyElement(TrainerLinkState.connected));
      await next.forget(TrainerDeviceRole.powerMeter);
      expect(next.sensors.single.role, TrainerDeviceRole.cadenceSensor);
      expect(store.contains(SettingsKeys.powerMeter), isFalse);
      next.dispose();
    });
  });
}
