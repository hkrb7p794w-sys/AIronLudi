/// Schnittstelle zur Bluetooth-Bibliothek für den Live-Puls. Nur `universal_ble_transport.dart` kennt die Bibliothek;
/// Tests setzen eine Attrappe ein (`heartRateTransportProvider`).
library;

/// Zustand von Bluetooth auf dem Telefon.
enum BleAvailability { unknown, unsupported, unauthorized, poweredOff, poweredOn }

/// Ein beim Suchen gefundener Pulssender.
final class FoundHeartRateSensor {
  const FoundHeartRateSensor({required this.id, this.name, this.rssi});

  final String id;
  final String? name;

  /// Empfangsstärke in dBm (näher an 0 = näher am Telefon).
  final int? rssi;

  @override
  bool operator ==(Object other) =>
      other is FoundHeartRateSensor && other.id == id && other.name == name && other.rssi == rssi;

  @override
  int get hashCode => Object.hash(id, name, rssi);
}

/// Eine bestehende Verbindung zu einem Pulssender mit abonnierter Kennlinie „Heart Rate Measurement“.
abstract interface class HeartRateLink {
  /// Rohdaten jeder Messung (etwa einmal pro Sekunde).
  Stream<List<int>> get values;

  /// `false`, sobald die Verbindung abbricht (außer Reichweite, Sender aus, Bluetooth aus).
  Stream<bool> get connection;

  /// Abo beenden und trennen.
  Future<void> close();
}

abstract interface class HeartRateTransport {
  Future<BleAvailability> availability();

  Stream<BleAvailability> get availabilityChanges;

  /// Fragt die Bluetooth-Berechtigung an (Android: „Geräte in der Nähe“). `false`, wenn abgelehnt.
  Future<bool> requestPermissions();

  /// Gefundene Sender mit dem Dienst „Heart Rate“, solange gesucht wird.
  Stream<FoundHeartRateSensor> get scanResults;

  Future<void> startScan();

  Future<void> stopScan();

  /// Verbindet, sucht den Dienst und abonniert die Messungen. Wirft, wenn das nicht gelingt.
  Future<HeartRateLink> connect(String id, {required Duration timeout});
}
