// AIronQuads (Auftrag vom 23.12.2026): Wattmesser und Trittfrequenzsensoren.
import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

void main() {
  test('Wattmesser: Watt allein, mit allen Feldern davor, rückwärts, zu kurz', () {
    final simple = CyclingPowerMeasurement.parse([0x00, 0x00, 0xfa, 0x00])!;
    expect((simple.power, simple.crank), (250, null));
    // Verteilung (Bit 0), Drehmoment (2), Rad (4), Kurbel (5).
    final full = CyclingPowerMeasurement.parse([
      0x35, 0x00, 0x2c, 0x01, //
      100, 1, 2, 1, 2, 3, 4, 5, 6, //
      0x10, 0x00, 0x00, 0x04,
    ])!;
    expect(full.power, 300);
    expect(full.crank, (revolutions: 16, eventTime: 1024));
    expect(CyclingPowerMeasurement.parse([0x00, 0x00, 0xfe, 0xff])!.power, 0);
    expect(CyclingPowerMeasurement.parse([0x20, 0x00, 0x10, 0x00, 0x01])!.crank, isNull);
    expect(CyclingPowerMeasurement.parse([0x00, 0x00, 0x10]), isNull);
  });

  test('Trittfrequenzsensor: nur Kurbel, mit Rad, reiner Tempo-Sensor', () {
    expect(parseCadenceSensor([0x02, 5, 0, 0, 8]), (revolutions: 5, eventTime: 2048));
    expect(parseCadenceSensor([0x03, 1, 2, 3, 4, 5, 6, 7, 0, 1, 0]), (revolutions: 7, eventTime: 1));
    expect(parseCadenceSensor([0x01, 1, 2, 3, 4, 5, 6]), isNull);
    expect(parseCadenceSensor([0x02, 1]), isNull);
    expect(parseCadenceSensor([]), isNull);
  });

  group('Trittfrequenz aus Zählerständen', () {
    final start = DateTime(2026, 12, 23, 18);
    DateTime at(num seconds) => start.add(Duration(milliseconds: (seconds * 1000).round()));

    test('auch über den Überlauf beider Zähler', () {
      final crank = CrankCadence();
      expect(crank.update((revolutions: 65535, eventTime: 65000), at(0)), isNull);
      // 3 Umdrehungen in 2 s = 90 U/min.
      expect(crank.update((revolutions: 2, eventTime: (65000 + 2048) & 0xffff), at(2)), 90);
    });

    test('steht die Kurbel, erst der letzte Wert, dann 0; danach geht es weiter', () {
      final crank = CrankCadence()..update((revolutions: 1, eventTime: 0), at(0));
      expect(crank.update((revolutions: 2, eventTime: 1024), at(1)), 60);
      expect(crank.update((revolutions: 2, eventTime: 1024), at(2)), 60);
      expect(crank.update((revolutions: 2, eventTime: 1024), at(4)), 0);
      expect(crank.update((revolutions: 3, eventTime: 1024 * 6), at(6)), 12);
      expect(crank.update((revolutions: 4, eventTime: 1024 * 7), at(7)), 60);
    });

    test('nach langer Pause neu beginnen, Sprünge verwerfen', () {
      final crank = CrankCadence()..update((revolutions: 1, eventTime: 0), at(0));
      expect(crank.update((revolutions: 2, eventTime: 1024), at(1)), 60);
      // Der Sensor meldet weiter denselben Stand: 0, nicht „unbekannt“.
      expect(crank.update((revolutions: 2, eventTime: 1024), at(40)), 0);
      expect(crank.update((revolutions: 3, eventTime: 1100), at(66)), isNull);
      expect(crank.update((revolutions: 4, eventTime: 2124), at(67)), 60);
      expect(crank.update((revolutions: 900, eventTime: 2200), at(68)), 60);
      expect(crank.update((revolutions: 901, eventTime: 2968), at(69)), 80);
    });
  });
}
