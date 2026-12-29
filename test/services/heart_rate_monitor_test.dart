import 'dart:async';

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
  late Duration closeTimeout;

  const strap = FoundHeartRateSensor(id: 'AA:01', name: 'HRM-Pro', rssi: -50);
  const watch = FoundHeartRateSensor(id: 'AA:02', name: 'Forerunner 265', rssi: -80);

  HeartRateMonitor monitor({HeartRateTransport? custom, bool noTransport = false}) => HeartRateMonitor(
    transport: noTransport ? null : (custom ?? transport),
    store: store,
    clock: () => now,
    retryDelays: const [Duration(milliseconds: 5), Duration(milliseconds: 5)],
    scanDuration: const Duration(milliseconds: 30),
    silenceDelays: const [Duration(milliseconds: 100), Duration(milliseconds: 400)],
    closeTimeout: closeTimeout,
  );

  Future<HeartRateMonitor> openView(FoundHeartRateSensor sensor) async {
    final hr = monitor();
    await hr.connect(sensor);
    hr.acquire();
    return hr;
  }

  Future<void> settle([int milliseconds = 20]) => Future<void>.delayed(Duration(milliseconds: milliseconds));

  setUp(() async {
    db = CoachDatabase(NativeDatabase.memory());
    store = await SettingsStore.open(db);
    transport = FakeHeartRateTransport();
    now = DateTime(2026, 12, 10, 18);
    closeTimeout = const Duration(seconds: 5);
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
    expect(hr.problem, HeartRateProblem.notBroadcasting, reason: 'bis zur ersten Messung');
    transport.link!.beat(72);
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

  test('Verbunden ohne Messung: verbindet neu, der Hinweis bleibt bis zur ersten Messung', () async {
    final hr = await openView(watch);
    final silent = transport.link!;
    final problems = <HeartRateProblem?>[];
    hr.addListener(() => problems.add(hr.problem));
    await settle(50);
    expect(hr.problem, isNull, reason: 'Frist läuft noch');
    expect(silent.closed, isFalse);
    await settle(100);
    expect(silent.closed, isTrue);
    expect(transport.connectedIds, ['AA:02', 'AA:02']);
    expect(hr.state, HeartRateLinkState.connected);
    expect(problems, isNotEmpty);
    expect(problems, everyElement(HeartRateProblem.notBroadcasting));
    transport.link!.beat(72);
    expect(hr.problem, isNull);
    expect(hr.beatsPerMinute, 72);
    hr.dispose();
  });

  test('Schweigt die Uhr weiter, folgt der nächste Neuaufbau erst nach der längeren Frist', () async {
    final hr = await openView(watch);
    await settle(150);
    expect(transport.connectedIds, hasLength(2));
    await settle(200);
    expect(transport.connectedIds, hasLength(2), reason: 'erfolgreiches Verbinden setzt die Frist nicht zurück');
    await settle(250);
    expect(transport.connectedIds, hasLength(3));
    hr.dispose();
  });

  test('Eine Messung setzt die Frist zurück', () async {
    final hr = await openView(watch);
    await settle(150);
    transport.link!.beat(72);
    await settle(150);
    expect(transport.connectedIds, hasLength(3));
    hr.dispose();
  });

  test('„Trennen“ setzt die Frist zurück', () async {
    final hr = await openView(watch);
    await settle(150);
    await hr.disconnect();
    await hr.connectPaired();
    await settle(150);
    expect(transport.connectedIds, hasLength(4));
    hr.dispose();
  });

  test('Koppeln eines anderen Senders setzt Frist und Hinweis zurück', () async {
    final hr = await openView(watch);
    await settle(150);
    await hr.connect(strap);
    expect(hr.problem, isNull);
    await settle(150);
    expect(transport.connectedIds, ['AA:02', 'AA:02', 'AA:01', 'AA:01']);
    hr.dispose();
  });

  test('Überwacht wird erst, wenn eine Ansicht den Puls braucht', () async {
    final hr = monitor();
    await hr.connect(watch);
    await settle(150);
    expect(transport.connectedIds, hasLength(1));
    hr.acquire();
    await settle(50);
    expect(transport.connectedIds, hasLength(1));
    await settle(100);
    expect(transport.connectedIds, hasLength(2));
    hr.dispose();
  });

  test('Bleiben die Messungen aus, verbindet der Monitor ebenso neu', () async {
    final hr = await openView(watch);
    for (var beat = 0; beat < 4; beat++) {
      await settle(50);
      transport.link!.beat(72);
    }
    expect(transport.connectedIds, hasLength(1));
    await settle(150);
    expect(transport.connectedIds, hasLength(2));
    expect(hr.problem, HeartRateProblem.notBroadcasting);
    hr.dispose();
  });

  test('Messungen ohne gültigen Puls: kein Neuaufbau, erst ihr Ausbleiben löst ihn aus', () async {
    final hr = await openView(strap);
    for (var beat = 0; beat < 3; beat++) {
      await settle(40);
      transport.link!.beat(0);
      await settle(40);
      transport.link!.beat(95, contact: false);
    }
    expect(transport.connectedIds, hasLength(1));
    expect(hr.problem, isNull);
    expect(hr.measuresWithoutPulse, isTrue);
    await settle(150);
    expect(transport.connectedIds, hasLength(2));
    hr.dispose();
  });

  test('Kein Hautkontakt: bei der Garmin-Uhr gilt der Puls, beim Brustgurt nicht', () async {
    final hr = await openView(watch);
    transport.link!.beat(120, contact: false);
    expect(hr.beatsPerMinute, 120);
    expect(hr.waitsForContact, isFalse);
    expect(hr.measuresWithoutPulse, isFalse);
    await hr.connect(strap);
    transport.link!.beat(120, contact: false);
    expect(hr.beatsPerMinute, isNull);
    expect(hr.measuresWithoutPulse, isTrue);
    hr.dispose();
  });

  test('Ansicht geschlossen und sofort eine neue geöffnet: verbindet nach dem Trennen wieder', () async {
    transport.closeDelay = const Duration(milliseconds: 30);
    final hr = await openView(strap);
    hr
      ..release()
      ..acquire();
    await settle(80);
    expect(hr.state, HeartRateLinkState.connected);
    expect(transport.connectedIds, hasLength(2));
    expect(transport.connectedWhileClosing, isFalse);
    transport.link!.beat(72);
    expect(hr.beatsPerMinute, 72);
    hr.dispose();
  });

  for (final (name, cut) in <(String, Future<void> Function(HeartRateMonitor))>[
    ('Trennen', (hr) => hr.disconnect()),
    ('Vergessen', (hr) => hr.forget()),
  ]) {
    test('„$name“ bei offener Seite bleibt getrennt, auch mitten im Neuaufbau', () async {
      transport.closeDelay = const Duration(milliseconds: 60);
      final hr = await openView(watch);
      await settle(120);
      expect(transport.link!.isClosing, isTrue);
      await cut(hr);
      await settle(600);
      expect(hr.state, HeartRateLinkState.disconnected);
      expect(hr.problem, isNull);
      expect(transport.connectedIds, hasLength(1));
      hr.dispose();
    });
  }

  test('Trennen, während Bluetooth noch geprüft wird: verbindet nicht mehr', () async {
    await store.setJson(
      SettingsKeys.heartRateSensor,
      const PairedHeartRateSensor(id: 'AA:01', name: 'HRM-Pro').toJson(),
    );
    final hr = monitor()
      ..acquire()
      ..release();
    await settle();
    expect(hr.state, HeartRateLinkState.disconnected);
    expect(transport.connectedIds, isEmpty);
    hr.dispose();
  });

  test('Ansicht während des Neuaufbaus geschlossen: bleibt getrennt, die nächste verbindet wieder', () async {
    transport.closeDelay = const Duration(milliseconds: 60);
    final hr = await openView(watch);
    await settle(120);
    expect(transport.link!.isClosing, isTrue);
    hr.release();
    expect(hr.state, HeartRateLinkState.disconnected);
    await settle(200);
    expect(hr.state, HeartRateLinkState.disconnected);
    expect(transport.connectedIds, hasLength(1));
    hr.acquire();
    await settle();
    expect(hr.state, HeartRateLinkState.connected);
    hr.dispose();
  });

  test('Bluetooth während des Neuaufbaus aus: bleibt getrennt, die nächste Ansicht verbindet wieder', () async {
    transport.closeDelay = const Duration(milliseconds: 60);
    final hr = await openView(watch);
    await settle(120);
    expect(transport.link!.isClosing, isTrue);
    transport.switchBluetooth(on: false);
    await settle(200);
    expect(hr.state, HeartRateLinkState.disconnected);
    expect(hr.problem, HeartRateProblem.bluetoothOff);
    expect(transport.connectedIds, hasLength(1));
    hr.release();
    transport.switchBluetooth(on: true);
    hr.acquire();
    await settle();
    expect(hr.state, HeartRateLinkState.connected);
    hr.dispose();
  });

  test('„Trennen“ bei schweigender Uhr bleibt getrennt, auch nach Ablauf aller Fristen', () async {
    final hr = await openView(watch);
    await hr.disconnect();
    await settle(600);
    expect(hr.state, HeartRateLinkState.disconnected);
    expect(hr.problem, isNull);
    expect(transport.connectedIds, hasLength(1));
    hr.dispose();
  });

  test('Erlaubnis fehlt beim Neuaufbau: nicht verbunden, mit passendem Hinweis', () async {
    final hr = await openView(watch);
    transport.permissionGranted = false;
    await settle(150);
    expect(hr.state, HeartRateLinkState.disconnected);
    expect(hr.problem, HeartRateProblem.permissionDenied);
    expect(transport.link!.closed, isTrue);
    hr.dispose();
  });

  test('Trennen hängt: der Neuaufbau wartet höchstens bis zur Frist', () async {
    closeTimeout = const Duration(milliseconds: 30);
    transport.closeDelay = const Duration(seconds: 2);
    final hr = await openView(watch);
    await settle(200);
    expect(transport.connectedIds, hasLength(2));
    expect(hr.state, HeartRateLinkState.connected);
    hr.dispose();
  });

  test('Zwei Verbindungen werden getrennt: neu verbunden wird erst, wenn beide zu sind', () async {
    transport
      ..connectDelay = const Duration(milliseconds: 60)
      ..closeDelay = const Duration(milliseconds: 300);
    final hr = monitor();
    unawaited(hr.connect(watch));
    await settle();
    await hr.disconnect();
    hr.acquire();
    await settle(120);
    expect(transport.connectedIds, hasLength(2));
    expect(hr.state, HeartRateLinkState.connected);
    transport.link!.closeDelay = Duration.zero;
    hr
      ..release()
      ..acquire();
    await settle(20);
    expect(transport.connectedIds, hasLength(2));
    await settle(500);
    expect(transport.connectedIds, hasLength(3));
    expect(transport.connectedWhileClosing, isFalse);
    hr.dispose();
  });

  test('Neu verbinden von Hand: sofort, der Hinweis bleibt', () async {
    final hr = await openView(watch);
    await settle(150);
    final silent = transport.link!;
    await hr.reconnectPaired();
    expect(silent.closed, isTrue);
    expect(transport.connectedIds, ['AA:02', 'AA:02', 'AA:02']);
    expect(hr.state, HeartRateLinkState.connected);
    expect(hr.problem, HeartRateProblem.notBroadcasting);
    hr.dispose();
  });

  test('Verbindet gerade nur während des Versuchs, nicht in der Wartezeit davor', () async {
    transport.serviceMissing = true;
    final hr = await openView(watch);
    await hr.connectPaired();
    expect(hr.state, HeartRateLinkState.reconnecting);
    expect(hr.isConnecting, isFalse);
    transport
      ..serviceMissing = false
      ..connectDelay = const Duration(milliseconds: 50);
    await settle(30);
    expect(hr.isConnecting, isTrue);
    await settle(60);
    expect(hr.state, HeartRateLinkState.connected);
    expect(hr.isConnecting, isFalse);
    hr.dispose();
  });

  test('Bluetooth aus und wieder an setzt die Frist zurück', () async {
    final hr = await openView(watch);
    await settle(150);
    expect(transport.connectedIds, hasLength(2));
    transport
      ..switchBluetooth(on: false)
      ..switchBluetooth(on: true);
    await settle(150);
    expect(transport.connectedIds, hasLength(4));
    hr.dispose();
  });

  test('Bluetooth aus beendet die Überwachung', () async {
    final hr = await openView(watch);
    transport.switchBluetooth(on: false);
    var changes = 0;
    hr.addListener(() => changes += 1);
    await settle(150);
    expect(changes, 0);
    expect(hr.problem, HeartRateProblem.bluetoothOff);
    expect(transport.connectedIds, hasLength(1));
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
