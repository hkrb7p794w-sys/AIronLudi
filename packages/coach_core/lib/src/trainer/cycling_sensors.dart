/// Eigene Sensoren am Rad für AIronQuads (Auftrag vom 23.12.2026): Wattmesser („Cycling Power Service“) und
/// Trittfrequenzsensoren („Cycling Speed and Cadence Service“), beides offene Standards der Bluetooth SIG. Nur Bytes,
/// keine Bluetooth-Bibliothek.
library;

abstract final class CyclingPower {
  static const service = '1818';

  /// „Cycling Power Measurement“ (Benachrichtigungen, etwa einmal pro Sekunde).
  static const measurement = '2a63';
}

abstract final class CyclingCadence {
  static const service = '1816';

  /// „CSC Measurement“ (Benachrichtigungen).
  static const measurement = '2a5b';
}

/// Zählerstand der Kurbel: Umdrehungen und Zeitpunkt der letzten in 1/1024 s, beide laufen bei 65536 über.
typedef CrankCount = ({int revolutions, int eventTime});

int _uint16(List<int> bytes, int offset) => bytes[offset] | (bytes[offset + 1] << 8);

CrankCount? _crank(List<int> bytes, int offset) =>
    offset + 4 > bytes.length ? null : (revolutions: _uint16(bytes, offset), eventTime: _uint16(bytes, offset + 2));

/// Meldung eines Wattmessers.
final class CyclingPowerMeasurement {
  const CyclingPowerMeasurement({required this.power, this.crank});

  final int power;

  /// Fehlt, wenn der Wattmesser keine Trittfrequenz misst.
  final CrankCount? crank;

  /// `null` bei zu kurzen Daten.
  static CyclingPowerMeasurement? parse(List<int> bytes) {
    if (bytes.length < 4) return null;
    final flags = _uint16(bytes, 0);
    bool has(int bit) => flags & (1 << bit) != 0;
    final raw = _uint16(bytes, 2);
    var offset = 4;
    if (has(0)) offset += 1; // Links-rechts-Verteilung
    if (has(2)) offset += 2; // Aufsummiertes Drehmoment
    if (has(4)) offset += 6; // Radumdrehungen
    return CyclingPowerMeasurement(
      // Vorzeichenbehaftet; rückwärts gedreht zählt als 0.
      power: raw >= 0x8000 ? 0 : raw,
      crank: has(5) ? _crank(bytes, offset) : null,
    );
  }
}

/// Zählerstand aus der Meldung eines Trittfrequenzsensors; `null` ohne Kurbeldaten (reiner Tempo-Sensor).
CrankCount? parseCadenceSensor(List<int> bytes) {
  if (bytes.isEmpty || bytes[0] & 0x02 == 0) return null;
  return _crank(bytes, bytes[0] & 0x01 != 0 ? 7 : 1);
}

/// Trittfrequenz aus aufeinanderfolgenden Zählerständen.
final class CrankCadence {
  /// Ohne neue Umdrehung in dieser Zeit steht die Kurbel (unter 20 U/min).
  static const stoppedAfter = Duration(seconds: 3);

  /// Danach ist der Zeitzähler (64 s) womöglich übergelaufen: neu beginnen.
  static const restartAfter = Duration(seconds: 30);

  /// Mehr tritt niemand; dann ist der Zähler gesprungen (Neustart des Sensors).
  static const maxCadence = 250;

  CrankCount? _last;
  DateTime? _turnedAt;
  double? _cadence;

  /// U/min nach dieser Meldung; `null`, bis zwei Umdrehungen verglichen werden können.
  double? update(CrankCount count, DateTime now) {
    final (last, turnedAt) = (_last, _turnedAt);
    if (last == null || turnedAt == null || now.difference(turnedAt) > restartAfter) {
      final moved = last != null && last != count;
      _last = count;
      if (last == null || moved) {
        _turnedAt = now;
        return _cadence = null;
      }
      return _cadence = 0;
    }
    final turns = (count.revolutions - last.revolutions) & 0xffff;
    final ticks = (count.eventTime - last.eventTime) & 0xffff;
    if (turns == 0 || ticks == 0) {
      if (now.difference(turnedAt) >= stoppedAfter) _cadence = 0;
      return _cadence;
    }
    _last = count;
    _turnedAt = now;
    final cadence = turns * 60 * 1024 / ticks;
    // Nach einem Sprung bleibt der bisherige Wert bis zur nächsten Umdrehung.
    return cadence > maxCadence ? _cadence : _cadence = cadence;
  }
}
