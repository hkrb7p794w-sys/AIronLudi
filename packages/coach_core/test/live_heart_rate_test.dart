// Live-Puls per Bluetooth (Verbesserung 15, neu in AIronLudi): Kennlinie „Heart Rate Measurement“ und Live-Zone.
import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

void main() {
  pairedSensorTests();
  lockScreenPulseTests();

  group('HeartRateMeasurement.parse', () {
    test('8-Bit-Puls ohne weitere Felder (typischer Brustgurt)', () {
      final value = HeartRateMeasurement.parse([0x00, 72])!;
      expect(value.beatsPerMinute, 72);
      expect(value.sensorContact, isNull);
      expect(value.energyExpendedKilojoules, isNull);
      expect(value.rrIntervalsMilliseconds, isEmpty);
      expect(value.isUsable, isTrue);
    });

    test('16-Bit-Puls, little-endian', () {
      // 0x012C = 300: technisch lesbar, aber kein plausibler Puls.
      final value = HeartRateMeasurement.parse([0x01, 0x2C, 0x01])!;
      expect(value.beatsPerMinute, 300);
      expect(value.isUsable, isFalse);
      expect(HeartRateMeasurement.parse([0x01, 0x8C, 0x00])!.beatsPerMinute, 140);
    });

    test('Hautkontakt: gemeldet mit und ohne Kontakt', () {
      final withContact = HeartRateMeasurement.parse([0x06, 95])!;
      expect(withContact.sensorContact, isTrue);
      expect(withContact.isUsable, isTrue);
      final without = HeartRateMeasurement.parse([0x04, 95])!;
      expect(without.sensorContact, isFalse);
      expect(without.isUsable, isFalse);
    });

    test('Energie und RR-Intervalle (Garmin HRM: Flags 0x16 bzw. 0x1E)', () {
      // Flags 0x1E: Kontakt gemeldet und vorhanden, Energie 0x0102 = 258 kJ, zwei RR-Intervalle 1024 und 512 (1/1024 s).
      final value = HeartRateMeasurement.parse([0x1E, 120, 0x02, 0x01, 0x00, 0x04, 0x00, 0x02])!;
      expect(value.beatsPerMinute, 120);
      expect(value.sensorContact, isTrue);
      expect(value.energyExpendedKilojoules, 258);
      expect(value.rrIntervalsMilliseconds, [1000.0, 500.0]);
      // Ohne Energie: RR folgen direkt auf den Puls.
      final rr = HeartRateMeasurement.parse([0x16, 64, 0x00, 0x04])!;
      expect(rr.rrIntervalsMilliseconds, [1000.0]);
      // Ein einzelnes übrig gebliebenes Byte am Ende wird ignoriert.
      expect(HeartRateMeasurement.parse([0x10, 64, 0x00, 0x04, 0x01])!.rrIntervalsMilliseconds, [1000.0]);
    });

    test('Puls 0 (Gurt erkennt noch keinen Schlag) ist nicht nutzbar', () {
      expect(HeartRateMeasurement.parse([0x00, 0])!.isUsable, isFalse);
    });

    test('zu kurze Daten ergeben null statt eines Fehlers', () {
      expect(HeartRateMeasurement.parse([]), isNull);
      expect(HeartRateMeasurement.parse([0x00]), isNull);
      expect(HeartRateMeasurement.parse([0x01, 0x48]), isNull, reason: '16 Bit angekündigt, 8 Bit geliefert');
      expect(HeartRateMeasurement.parse([0x08, 72, 0x01]), isNull, reason: 'Energie angekündigt, ein Byte fehlt');
    });

    test('Werte über 255 je Byte werden auf ein Byte gekürzt (Plattformen liefern teils int statt Uint8)', () {
      expect(HeartRateMeasurement.parse([0x100, 72 + 0x100])!.beatsPerMinute, 72);
    });
  });

  group('LiveHeartRateZone', () {
    test('Zonen nach Prozent HFmax wie die Standardzonen der Uhr', () {
      expect(LiveHeartRateZone.zone(90, 190), 0); // 47 %
      expect(LiveHeartRateZone.zone(95, 190), 1); // 50 % – Untergrenze gehört zur Zone
      expect(LiveHeartRateZone.zone(114, 190), 2); // 60 %
      expect(LiveHeartRateZone.zone(140, 190), 3); // 73,7 %
      expect(LiveHeartRateZone.zone(152, 190), 4); // 80 %
      expect(LiveHeartRateZone.zone(171, 190), 5); // 90 %
      expect(LiveHeartRateZone.zone(200, 190), 5); // über HFmax bleibt Zone 5
    });

    test('ohne HFmax keine Zone', () {
      expect(LiveHeartRateZone.zone(140, null), isNull);
      expect(LiveHeartRateZone.zone(140, 0), isNull);
    });

    test('HFmax: eigener Wert vor Uhr vor Schätzung aus dem Alter', () {
      expect(LiveHeartRateZone.maxHeartRate(own: 195, watch: 188, age: 40), (
        value: 195,
        source: MaxHeartRateSource.own,
      ));
      expect(LiveHeartRateZone.maxHeartRate(watch: 188, age: 40), (value: 188, source: MaxHeartRateSource.watch));
      // 208 − 0,7 × 40 = 180
      expect(LiveHeartRateZone.maxHeartRate(age: 40), (value: 180, source: MaxHeartRateSource.estimate));
      // 208 − 0,7 × 35 = 183,5 → 184
      expect(LiveHeartRateZone.maxHeartRate(age: 35)?.value, 184);
    });

    test('unplausible Angaben zählen nicht', () {
      // 0 = „automatisch“ in den Einstellungen; 60 ist kein Höchstpuls.
      expect(LiveHeartRateZone.maxHeartRate(own: 0, watch: 60, age: 30)?.source, MaxHeartRateSource.estimate);
      expect(LiveHeartRateZone.maxHeartRate(age: 5), isNull);
      expect(LiveHeartRateZone.maxHeartRate(), isNull);
    });
  });
}

void pairedSensorTests() {
  test('gekoppelter Sender: JSON hin und zurück, fehlender Name, ungültige Daten', () {
    const sensor = PairedHeartRateSensor(id: 'AA:BB', name: 'HRM-Pro');
    expect(PairedHeartRateSensor.fromJson(sensor.toJson()), sensor);
    expect(PairedHeartRateSensor.fromJson({'id': 'AA:BB'})?.name, PairedHeartRateSensor.unnamed);
    expect(PairedHeartRateSensor.fromJson({'id': 'AA:BB', 'name': ' '})?.name, PairedHeartRateSensor.unnamed);
    expect(PairedHeartRateSensor.fromJson({'id': ''}), isNull);
    expect(PairedHeartRateSensor.fromJson('AA:BB'), isNull);
    expect(PairedHeartRateSensor.fromJson(null), isNull);
  });
}

/// Puls für den Sperrbildschirm (Verbesserung 21): gedrosselt, ein Wegfall sofort.
void lockScreenPulseTests() {
  group('LockScreenPulse', () {
    final start = DateTime(2026, 12, 10, 18);
    DateTime at(int seconds) => start.add(Duration(seconds: seconds));

    test('erster Wert sofort, danach höchstens alle 5 s und nur bei Änderung um 2 bpm', () {
      final pulse = LockScreenPulse();
      expect(pulse.update(120, zone: 2, now: at(0)), (bpm: 120, zone: 2));
      // Innerhalb von 5 s bleibt der alte Wert, auch bei großer Änderung.
      expect(pulse.update(130, zone: 2, now: at(4)), (bpm: 120, zone: 2));
      // Nach 5 s: ±1 bpm ist kein neuer Stand (spart Aktualisierungen).
      expect(pulse.update(121, zone: 2, now: at(5)), (bpm: 120, zone: 2));
      expect(pulse.update(122, zone: 2, now: at(6)), (bpm: 122, zone: 2));
      expect(pulse.shown, (bpm: 122, zone: 2));
      // Die 5 s zählen ab dem letzten gezeigten Wert.
      expect(pulse.update(140, zone: 3, now: at(10)), (bpm: 122, zone: 2));
      expect(pulse.update(140, zone: 3, now: at(11)), (bpm: 140, zone: 3));
    });

    test('Zonenwechsel zählt auch bei kleiner Änderung', () {
      final pulse = LockScreenPulse()..update(113, zone: 1, now: at(0));
      expect(pulse.update(114, zone: 2, now: at(5)), (bpm: 114, zone: 2));
      // Ohne maximale Herzfrequenz keine Zone.
      final plain = LockScreenPulse()..update(100, now: at(0));
      expect(plain.update(101, now: at(9)), (bpm: 100, zone: null));
    });

    test('ohne Puls sofort leer, danach wieder sofort ein Wert', () {
      final pulse = LockScreenPulse()..update(120, zone: 2, now: at(0));
      expect(pulse.update(null, now: at(1)), isNull);
      expect(pulse.shown, isNull);
      expect(pulse.update(121, zone: 2, now: at(2)), (bpm: 121, zone: 2));
    });
  });
}
