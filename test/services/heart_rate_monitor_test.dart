import 'package:aironludi/data/db/database.dart';
import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/services/heart_rate/heart_rate_monitor.dart';
import 'package:aironludi/services/heart_rate/heart_rate_transport.dart';
import 'package:coach_core/coach_core.dart';
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_heart_rate_transport.dart';

/// Live-Puls per Bluetooth (Verbesserung 15): Suchen, Koppeln, Messwerte, Wiederverbinden, Bluetooth aus,
/// Berechtigung, Vergessen.
void main() {
  late CoachDatabase db;
  late SettingsStore store;
  late FakeHeartRateTransport transport;
  late DateTime now;

  const strap = FoundHeartRateSensor(id: 'AA:01', name: 'HRM-Pro', rssi: -50);
  const watch = FoundHeartRateSensor(id: 'AA:02', name: 'Forerunner 265', rssi: -80);

  HeartRateMonitor monitor({HeartRateTransport? custom, bool noTransport = false}) => HeartRateMonitor(
    transport: noTransport ? null : (custom ?? transport),
    store: store,
    clock: () => now,
    retryDelays: const [Duration(milliseconds: 5), Duration(milliseconds: 5)],
    scanDuration: const Duration(milliseconds: 30),
  );

  Future<void> settle([int milliseconds = 20]) => Future<void>.delayed(Duration(milliseconds: milliseconds));

  setUp(() async {
    db = CoachDatabase(NativeDatabase.memory());
    store = await SettingsStore.open(db);
    transport = FakeHeartRateTransport();
    now = DateTime(2026, 12, 10, 18);
  });
  tearDown(() => db.close());

  test('Suchen: Treffer nach Empfang sortiert, Suche endet von selbst', () async {
    final hr = monitor();
    expect(hr.hasScanned, isFalse);
    await hr.scan();
    expect(hr.isScanning, isTrue);
    expect(transport.scanning, isTrue);
    transport
      ..found(watch)
      ..found(strap);
    await settle(1);
    expect(hr.found.map((sensor) => sensor.name), ['HRM-Pro', 'Forerunner 265']);
    await settle(50);
    expect(hr.isScanning, isFalse);
    expect(transport.scanning, isFalse);
    expect(hr.hasScanned, isTrue);
    expect(hr.found, hasLength(2), reason: 'Treffer bleiben zum Auswählen stehen');
    hr.dispose();
  });

  test('Suchen: schon verbundene Uhr erscheint, Meldungen eines Geräts werden zusammengeführt', () async {
    final hr = monitor();
    transport.connected = const [
      FoundHeartRateSensor(id: 'AA:03', name: 'Forerunner 965', sendsHeartRate: false, isConnected: true),
    ];
    await hr.scan();
    transport.found(watch);
    expect(hr.found.map((sensor) => sensor.id), ['AA:02', 'AA:03'], reason: 'mit Puls zuerst');
    transport
      ..found(const FoundHeartRateSensor(id: 'AA:03', rssi: -40))
      ..found(const FoundHeartRateSensor(id: 'AA:03', rssi: -41, sendsHeartRate: false));
    final merged = hr.found.first;
    expect((merged.id, merged.name, merged.rssi), ('AA:03', 'Forerunner 965', -41));
    expect(merged.sendsHeartRate && merged.isConnected, isTrue);
    hr.dispose();
  });

  test('Uhr ohne „Herzfrequenz übertragen“: sagt das sofort und verbindet, sobald sie sendet', () async {
    final hr = monitor();
    transport.serviceMissing = true;
    hr.acquire();
    await hr.connect(watch);
    expect(hr.problem, HeartRateProblem.notBroadcasting);
    expect(hr.state, HeartRateLinkState.reconnecting);
    transport.serviceMissing = false;
    await settle(40);
    expect(hr.state, HeartRateLinkState.connected);
    expect(hr.problem, isNull);
    hr.dispose();
  });

  test('Koppeln merkt den Sender auf diesem Telefon, Messwerte werden zum Puls', () async {
    final hr = monitor();
    await hr.connect(strap);
    expect(hr.state, HeartRateLinkState.connected);
    expect(hr.paired, const PairedHeartRateSensor(id: 'AA:01', name: 'HRM-Pro'));
    expect(store.json(SettingsKeys.heartRateSensor), isNotNull);
    expect(AppBackup.isBackedUp(SettingsKeys.heartRateSensor), isFalse, reason: 'Kennung gilt nur auf diesem Telefon');

    expect(hr.beatsPerMinute, isNull);
    expect(hr.waitsForContact, isTrue);
    transport.link!.beat(72);
    await settle(1);
    expect(hr.beatsPerMinute, 72);
    expect(hr.waitsForContact, isFalse);

    // Gurt abgenommen: kein Hautkontakt, kein Wert.
    transport.link!.beat(0, contact: false);
    await settle(1);
    expect(hr.beatsPerMinute, isNull);
    expect(hr.waitsForContact, isTrue);

    // Veraltet: Nach 5 s ohne Messung verschwindet der Wert.
    transport.link!.beat(130, contact: true);
    await settle(1);
    expect(hr.beatsPerMinute, 130);
    now = now.add(const Duration(seconds: 6));
    expect(hr.beatsPerMinute, isNull);
    hr.dispose();
  });

  test('Sender ohne Namen heißt „Pulssender“', () async {
    final hr = monitor();
    await hr.connect(const FoundHeartRateSensor(id: 'AA:03', name: ' '));
    expect(hr.paired?.name, 'Pulssender');
    hr.dispose();
  });

  test('Abbruch während eine Ansicht den Puls braucht: verbindet von selbst wieder', () async {
    final hr = monitor();
    await hr.connect(strap);
    hr.acquire();
    transport.link!.drop();
    await settle(1);
    expect(hr.state, HeartRateLinkState.reconnecting);
    await settle();
    expect(hr.state, HeartRateLinkState.connected);
    expect(transport.connectedIds, ['AA:01', 'AA:01']);
    hr.dispose();
  });

  test('Abbruch und Sender bleibt weg: Hinweis „nicht erreichbar“, versucht es aber weiter (19.12.2026)', () async {
    final hr = monitor();
    await hr.connect(strap);
    hr.acquire();
    transport.failConnects = 1000;
    transport.link!.drop();
    await settle(60);
    expect(hr.state, HeartRateLinkState.reconnecting);
    expect(hr.problem, HeartRateProblem.unreachable);
    expect(transport.connectedIds.length, greaterThan(3), reason: 'nach den schnellen Versuchen weiter');
    // Die Uhr sendet wieder: Verbindung steht, Hinweis weg.
    transport.failConnects = 0;
    await settle(60);
    expect(hr.state, HeartRateLinkState.connected);
    expect(hr.problem, isNull);
    hr.release();
    await settle(1);
    expect(hr.state, HeartRateLinkState.disconnected);
    hr.dispose();
  });

  test('acquire verbindet den gekoppelten Sender, release trennt, ohne ihn zu vergessen', () async {
    await store.setJson(
      SettingsKeys.heartRateSensor,
      const PairedHeartRateSensor(id: 'AA:01', name: 'HRM-Pro').toJson(),
    );
    final hr = monitor();
    hr.acquire();
    await settle();
    expect(hr.state, HeartRateLinkState.connected);
    final link = transport.link!;
    // Zweite Ansicht (Einstellungen über der Live-Einheit): keine zweite Verbindung, Schließen trennt noch nicht.
    hr.acquire();
    hr.release();
    await settle();
    expect(hr.state, HeartRateLinkState.connected);
    expect(transport.connectedIds, ['AA:01']);
    hr.release();
    await settle();
    expect(hr.state, HeartRateLinkState.disconnected);
    expect(link.closed, isTrue);
    expect(hr.paired, isNotNull);
    hr.dispose();
  });

  test('Ansicht verlassen, bevor Bluetooth bereit ist: keine Verbindung; erneutes Öffnen verbindet', () async {
    await store.setJson(
      SettingsKeys.heartRateSensor,
      const PairedHeartRateSensor(id: 'AA:01', name: 'HRM-Pro').toJson(),
    );
    transport.permissionDelay = const Duration(milliseconds: 20);
    final hr = monitor();
    hr
      ..acquire()
      ..release();
    await settle(60);
    expect(transport.connectedIds, isEmpty);
    expect(hr.state, HeartRateLinkState.disconnected);

    hr.acquire();
    await settle(60);
    expect(transport.connectedIds, ['AA:01']);
    expect(hr.state, HeartRateLinkState.connected);
    hr.dispose();
  });

  test('Ansicht verlassen, während die alte Verbindung noch schließt: keine neue Verbindung', () async {
    final hr = monitor();
    await hr.connect(strap);
    hr.acquire();
    transport.link!.closeDelay = const Duration(milliseconds: 20);
    final connecting = hr.connect(watch);
    await settle(5);
    hr.release();
    await connecting;
    await settle(60);
    expect(transport.connectedIds, ['AA:01']);
    expect(hr.state, HeartRateLinkState.disconnected);
    hr.dispose();
  });

  test('Vergessen, bevor Bluetooth bereit ist: keine Verbindung', () async {
    await store.setJson(
      SettingsKeys.heartRateSensor,
      const PairedHeartRateSensor(id: 'AA:01', name: 'HRM-Pro').toJson(),
    );
    transport.permissionDelay = const Duration(milliseconds: 20);
    final hr = monitor()..acquire();
    await hr.forget();
    await settle(60);
    expect(transport.connectedIds, isEmpty);
    expect(hr.state, HeartRateLinkState.disconnected);
    hr.dispose();
  });

  test('Bluetooth aus, während die alte Verbindung noch schließt: keine neue Verbindung', () async {
    final hr = monitor();
    await hr.connect(strap);
    hr.acquire();
    transport.link!.closeDelay = const Duration(milliseconds: 20);
    final connecting = hr.connect(watch);
    await settle(5);
    transport.switchBluetooth(on: false);
    await connecting;
    await settle(60);
    expect(transport.connectedIds, ['AA:01']);
    expect(hr.state, HeartRateLinkState.disconnected);
    expect(hr.problem, HeartRateProblem.bluetoothOff);
    hr.dispose();
  });

  test('Beendet, bevor Bluetooth bereit ist: beobachtet Bluetooth nicht mehr', () async {
    await store.setJson(
      SettingsKeys.heartRateSensor,
      const PairedHeartRateSensor(id: 'AA:01', name: 'HRM-Pro').toJson(),
    );
    transport.permissionDelay = const Duration(milliseconds: 20);
    monitor()
      ..acquire()
      ..dispose();
    await settle(60);
    expect(transport.isAvailabilityWatched, isFalse);
    expect(transport.connectedIds, isEmpty);
  });

  test('Ansicht verlassen und gleich wieder geöffnet, während der Sender noch trennt: verbindet wieder', () async {
    final hr = monitor();
    await hr.connect(strap);
    hr.acquire();
    transport.link!.closeDelay = const Duration(milliseconds: 20);
    hr
      ..release()
      ..acquire();
    await settle(80);
    expect(hr.state, HeartRateLinkState.connected);
    expect(transport.connectedIds, ['AA:01', 'AA:01']);
    hr.dispose();
  });

  test('ohne gekoppelten Sender verbindet acquire nichts', () async {
    final hr = monitor();
    hr.acquire();
    await settle();
    expect(hr.state, HeartRateLinkState.disconnected);
    expect(transport.connectedIds, isEmpty);
    expect(hr.problem, isNull);
    hr.dispose();
  });

  test('Vergessen trennt und löscht den Sender', () async {
    final hr = monitor();
    await hr.connect(strap);
    await hr.forget();
    expect(hr.state, HeartRateLinkState.disconnected);
    expect(hr.paired, isNull);
    expect(store.contains(SettingsKeys.heartRateSensor), isFalse);
    hr.dispose();
  });

  test('Berechtigung abgelehnt: keine Suche, Hinweis', () async {
    transport.permissionGranted = false;
    final hr = monitor();
    await hr.scan();
    expect(hr.problem, HeartRateProblem.permissionDenied);
    expect(hr.isScanning, isFalse);
    expect(transport.scanning, isFalse);
    hr.dispose();
  });

  test('Bluetooth aus: Hinweis; eingeschaltet verbindet der gekoppelte Sender wieder', () async {
    final hr = monitor();
    await hr.connect(strap);
    hr.acquire();
    transport.switchBluetooth(on: false);
    await settle(1);
    expect(hr.state, HeartRateLinkState.disconnected);
    expect(hr.problem, HeartRateProblem.bluetoothOff);
    transport.switchBluetooth(on: true);
    await settle();
    expect(hr.problem, isNull);
    expect(hr.state, HeartRateLinkState.connected);
    hr.dispose();
  });

  test('Bluetooth beim Suchen aus', () async {
    transport.state = BleAvailability.poweredOff;
    final hr = monitor();
    await hr.scan();
    expect(hr.problem, HeartRateProblem.bluetoothOff);
    expect(hr.isScanning, isFalse);
    hr.dispose();
  });

  test('ohne Bluetooth-Schicht bzw. ohne Plattform: „nicht unterstützt“', () async {
    final none = monitor(noTransport: true);
    await none.scan();
    expect(none.problem, HeartRateProblem.unsupported);
    none.dispose();

    final missing = monitor(custom: _MissingPlugin());
    await missing.scan();
    expect(missing.problem, HeartRateProblem.unsupported);
    missing.dispose();
  });
}

class _MissingPlugin extends FakeHeartRateTransport {
  @override
  Future<bool> requestPermissions() => throw MissingPluginException('universal_ble');
}
