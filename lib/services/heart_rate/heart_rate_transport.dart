/// Schnittstelle zur Bluetooth-Bibliothek für den Live-Puls. Nur `universal_ble_transport.dart` kennt die Bibliothek;
/// Tests setzen eine Attrappe ein (`heartRateTransportProvider`).
library;

/// Zustand von Bluetooth auf dem Telefon.
enum BleAvailability { unknown, unsupported, unauthorized, poweredOff, poweredOn }

/// Ein beim Suchen gefundener Pulssender.
final class FoundHeartRateSensor {
  const FoundHeartRateSensor({
    required this.id,
    this.name,
    this.rssi,
    this.sendsHeartRate = true,
    this.isConnected = false,
  });

  final String id;
  final String? name;

  /// Empfangsstärke in dBm (näher an 0 = näher am Telefon).
  final int? rssi;

  /// Das Gerät meldet den Dienst „Heart Rate“. `false`: eine Garmin-Uhr, die gerade keinen Puls anbietet.
  final bool sendsHeartRate;

  /// Schon mit dem Telefon verbunden (z. B. über Garmin Connect) – solche Geräte meldet die Suche oft nicht.
  final bool isConnected;

  /// Mehrere Meldungen desselben Geräts: Name und Dienst kommen nicht immer zusammen.
  FoundHeartRateSensor merge(FoundHeartRateSensor newer) => FoundHeartRateSensor(
    id: id,
    name: newer.name ?? name,
    rssi: newer.rssi ?? rssi,
    sendsHeartRate: sendsHeartRate || newer.sendsHeartRate,
    isConnected: isConnected || newer.isConnected,
  );

  @override
  bool operator ==(Object other) =>
      other is FoundHeartRateSensor &&
      other.id == id &&
      other.name == name &&
      other.rssi == rssi &&
      other.sendsHeartRate == sendsHeartRate &&
      other.isConnected == isConnected;

  @override
  int get hashCode => Object.hash(id, name, rssi, sendsHeartRate, isConnected);
}

/// Verbunden, aber das Gerät bietet keinen Puls an (an der Uhr ist „Herzfrequenz übertragen“ aus).
final class HeartRateServiceMissing implements Exception {
  const HeartRateServiceMissing();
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

  /// Gefundene Sender mit dem Dienst „Heart Rate“ und Garmin-Uhren ohne ihn, solange gesucht wird.
  Stream<FoundHeartRateSensor> get scanResults;

  Future<void> startScan();

  Future<void> stopScan();

  /// Pulssender und Garmin-Uhren, die schon mit dem Telefon verbunden sind.
  Future<List<FoundHeartRateSensor>> connectedSensors();

  /// Verbindet, sucht den Dienst und abonniert die Messungen. Wirft, wenn das nicht gelingt; [HeartRateServiceMissing],
  /// wenn das Gerät erreichbar ist, aber keinen Puls anbietet.
  Future<HeartRateLink> connect(String id, {required Duration timeout});
}
