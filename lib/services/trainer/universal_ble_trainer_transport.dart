import 'dart:typed_data';

import 'package:coach_core/coach_core.dart';
import 'package:universal_ble/universal_ble.dart';

import 'trainer_transport.dart';

/// Trainer und Zwift-Controller über `universal_ble` (BSD-3, Android und iOS).
class UniversalBleTrainerTransport implements TrainerTransport {
  static BleAvailability _map(AvailabilityState state) => switch (state) {
    AvailabilityState.poweredOn => BleAvailability.poweredOn,
    AvailabilityState.poweredOff => BleAvailability.poweredOff,
    AvailabilityState.unauthorized => BleAvailability.unauthorized,
    AvailabilityState.unsupported => BleAvailability.unsupported,
    AvailabilityState.unknown || AvailabilityState.resetting => BleAvailability.unknown,
  };

  @override
  Future<BleAvailability> availability() async => _map(await UniversalBle.getBluetoothAvailabilityState());

  @override
  Stream<BleAvailability> get availabilityChanges => UniversalBle.availabilityStream.map(_map);

  @override
  Future<bool> requestPermissions() async {
    try {
      await UniversalBle.requestPermissions();
      return true;
    } on UniversalBleException {
      return false;
    }
  }

  @override
  Stream<FoundTrainerDevice> get scanResults => UniversalBle.scanStream.map(
    (device) => FoundTrainerDevice(
      id: device.deviceId,
      name: device.name ?? device.rawName,
      rssi: device.rssi,
      services: {for (final service in device.services) fullBleUuid(service)},
      manufacturer: [
        for (final data in device.manufacturerDataList) (companyId: data.companyId, payload: data.payload),
      ],
    ),
  );

  @override
  Future<void> startScan() => UniversalBle.startScan(
    // Bedingungen gelten mit „oder“: Trainer (FTMS), eigene Sensoren, Zwift-Dienst oder Zwift-Herstellerdaten (Click v2).
    scanFilter: ScanFilter(
      withServices: [
        Ftms.service,
        CyclingPower.service,
        CyclingCadence.service,
        ZwiftProtocol.rideService,
        ZwiftProtocol.service,
      ],
      withManufacturerData: [ManufacturerDataFilter(companyIdentifier: ZwiftProtocol.companyId)],
    ),
    skipDuplicates: false,
  );

  @override
  Future<void> stopScan() => UniversalBle.stopScan();

  /// So lange darf das Abbrechen eines erfolglosen Versuchs dauern.
  static const cancelTimeout = Duration(seconds: 3);

  @override
  Future<TrainerLink> connect(String id, {required Duration timeout}) async {
    // Schon verbunden: Ein früherer Versuch kann nach seinem Zeitlimit doch noch verbunden haben (iOS wartet ohne Ende
    // auf das Gerät). Dann kommt keine neue Meldung mehr, und `connect` würde bis zum Zeitlimit warten – bei jedem
    // weiteren Versuch wieder („verbindet erneut …“ ohne Ende, Bericht vom 15.12.2026). Android meldet „verbunden“ auch,
    // wenn nur eine andere App verbunden ist; klappt die Suche nach den Diensten dann nicht, wird normal verbunden.
    final state = await UniversalBle.getConnectionState(id)
        .then<BleConnectionState?>((state) => state, onError: (Object _) => null);
    if (state == BleConnectionState.connected) {
      try {
        return await _discover(id);
      } on Object {
        // Unten neu verbinden.
      }
    }
    try {
      await UniversalBle.connect(id, timeout: timeout);
    } catch (_) {
      // Den Aufbau abbrechen, sonst verbindet das System später still im Hintergrund (siehe oben); der nächste Versuch
      // fängt sauber an.
      await UniversalBle.disconnect(id, timeout: cancelTimeout).catchError((_) {});
      rethrow;
    }
    try {
      return await _discover(id);
    } catch (_) {
      await UniversalBle.disconnect(id, timeout: cancelTimeout).catchError((_) {});
      rethrow;
    }
  }

  static Future<TrainerLink> _discover(String id) async {
    final services = await UniversalBle.discoverServices(id);
    return _Link(id, {for (final service in services) fullBleUuid(service.uuid)}, UniversalBle.connectionStream(id));
  }
}

class _Link implements TrainerLink {
  _Link(this._id, this._services, this.connection);

  final String _id;
  final Set<String> _services;
  final _subscribed = <(String, String)>{};

  @override
  final Stream<bool> connection;

  @override
  bool hasService(String service) => _services.contains(fullBleUuid(service));

  @override
  Future<Stream<List<int>>> subscribe(String service, String characteristic, {bool indicate = false}) async {
    final serviceId = BleUuidParser.string(service);
    final characteristicId = BleUuidParser.string(characteristic);
    // Erst den Strom holen, dann abonnieren – sonst kann die erste Meldung verloren gehen.
    final values = UniversalBle.characteristicValueStream(_id, characteristicId, serviceId: serviceId);
    if (indicate) {
      await UniversalBle.subscribeIndications(_id, serviceId, characteristicId);
    } else {
      await UniversalBle.subscribeNotifications(_id, serviceId, characteristicId);
    }
    _subscribed.add((serviceId, characteristicId));
    return values;
  }

  @override
  Future<void> write(String service, String characteristic, List<int> value, {bool withoutResponse = false}) =>
      UniversalBle.write(
        _id,
        BleUuidParser.string(service),
        BleUuidParser.string(characteristic),
        Uint8List.fromList(value),
        withoutResponse: withoutResponse,
      );

  @override
  Future<List<int>> read(String service, String characteristic) =>
      UniversalBle.read(_id, BleUuidParser.string(service), BleUuidParser.string(characteristic));

  @override
  Future<void> close() async {
    for (final (service, characteristic) in _subscribed) {
      await UniversalBle.unsubscribe(_id, service, characteristic).catchError((_) {});
    }
    _subscribed.clear();
    await UniversalBle.disconnect(_id).catchError((_) {});
  }
}
