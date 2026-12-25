/// Schnittstelle zur Bluetooth-Bibliothek für AIronQuads (Smart-Trainer und Zwift-Controller). Nur
/// `universal_ble_trainer_transport.dart` kennt die Bibliothek; Tests setzen eine Attrappe ein
/// (`trainerTransportProvider`). Das Protokoll (FTMS, Zwift) steht in `coach_core`.
library;

import 'package:coach_core/coach_core.dart';

import '../heart_rate/heart_rate_transport.dart';

export '../heart_rate/heart_rate_transport.dart' show BleAvailability;

/// Herstellerdaten aus der Werbung eines Geräts.
typedef BleManufacturerData = ({int companyId, List<int> payload});

/// Wofür ein gefundenes Gerät taugt.
enum TrainerDeviceRole {
  /// Smart-Trainer mit „Fitness Machine Service“.
  trainer,

  /// Zwift Click, Play oder Ride: nur Tasten.
  controller,

  /// Eigener Wattmesser (Kurbel, Pedale, Nabe).
  powerMeter,

  /// Eigener Trittfrequenzsensor.
  cadenceSensor,
}

/// Ein beim Suchen gefundenes Gerät.
final class FoundTrainerDevice {
  const FoundTrainerDevice({
    required this.id,
    this.name,
    this.rssi,
    this.services = const {},
    this.manufacturer = const [],
  });

  final String id;
  final String? name;
  final int? rssi;

  /// Beworbene Dienste als vollständige Kennungen ([fullBleUuid]).
  final Set<String> services;
  final List<BleManufacturerData> manufacturer;

  /// Art des Zwift-Controllers aus den Herstellerdaten.
  ZwiftDeviceKind? get zwiftKind {
    for (final data in manufacturer) {
      if (ZwiftProtocol.kindOf(companyId: data.companyId, payload: data.payload) case final kind?) return kind;
    }
    return null;
  }

  bool get isTrainer => services.contains(fullBleUuid(Ftms.service));

  /// Trainer gehen vor: ein Trainer mit eingebauter Zwift-Schaltung ist kein Controller, und viele melden ihre Watt
  /// zusätzlich wie ein Wattmesser.
  TrainerDeviceRole? get role => isTrainer
      ? TrainerDeviceRole.trainer
      : zwiftKind != null
      ? TrainerDeviceRole.controller
      : services.contains(fullBleUuid(CyclingPower.service))
      ? TrainerDeviceRole.powerMeter
      : services.contains(fullBleUuid(CyclingCadence.service))
      ? TrainerDeviceRole.cadenceSensor
      : null;

  /// Name für die Liste: Gerätename, sonst die Art des Controllers.
  String get label {
    final name = this.name?.trim();
    if (name != null && name.isNotEmpty) {
      // Beide Hälften des Click v2 heißen gleich; die Seite hilft beim Auswählen.
      return switch (zwiftKind) {
        final kind? when kind.isClickV2 || kind.isLeftHalf => kind.label,
        _ => name,
      };
    }
    return switch (role) {
      TrainerDeviceRole.trainer => tr('Smart-Trainer'),
      TrainerDeviceRole.controller => zwiftKind!.label,
      TrainerDeviceRole.powerMeter => tr('Wattmesser'),
      TrainerDeviceRole.cadenceSensor => tr('Trittfrequenzsensor'),
      null => tr('Unbekanntes Gerät'),
    };
  }
}

/// Eine bestehende Verbindung mit gefundenen Diensten.
abstract interface class TrainerLink {
  /// Bietet das Gerät den Dienst an (nach dem Verbinden gefunden)?
  bool hasService(String service);

  /// Abonniert Benachrichtigungen bzw. ([indicate]) Indikationen einer Kennlinie.
  Future<Stream<List<int>>> subscribe(String service, String characteristic, {bool indicate = false});

  Future<void> write(String service, String characteristic, List<int> value, {bool withoutResponse = false});

  Future<List<int>> read(String service, String characteristic);

  /// `false`, sobald die Verbindung abbricht.
  Stream<bool> get connection;

  Future<void> close();
}

abstract interface class TrainerTransport {
  Future<BleAvailability> availability();

  Stream<BleAvailability> get availabilityChanges;

  /// Fragt die Bluetooth-Berechtigung an. `false`, wenn abgelehnt.
  Future<bool> requestPermissions();

  /// Gefundene Trainer, Zwift-Controller und Sensoren, solange gesucht wird.
  Stream<FoundTrainerDevice> get scanResults;

  Future<void> startScan();

  Future<void> stopScan();

  /// Verbindet und sucht die Dienste. Wirft, wenn das nicht gelingt.
  Future<TrainerLink> connect(String id, {required Duration timeout});
}
