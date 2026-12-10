import 'package:coach_core/coach_core.dart';
import 'package:universal_ble/universal_ble.dart';

import 'heart_rate_transport.dart';

/// Pulssender über `universal_ble` (BSD-3, Android und iOS). Einzige Stelle, die die Bibliothek kennt.
class UniversalBleHeartRateTransport implements HeartRateTransport {
  static final _service = BleUuidParser.string(HeartRateService.service);
  static final _measurement = BleUuidParser.string(HeartRateService.measurement);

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
      // Nur Bluetooth: Pulssender verraten keinen Standort (Android 12+: „neverForLocation“).
      await UniversalBle.requestPermissions();
      return true;
    } on UniversalBleException {
      return false;
    }
  }

  @override
  Stream<FoundHeartRateSensor> get scanResults => UniversalBle.scanStream.map(
    (device) => FoundHeartRateSensor(id: device.deviceId, name: device.name ?? device.rawName, rssi: device.rssi),
  );

  @override
  Future<void> startScan() =>
      UniversalBle.startScan(scanFilter: ScanFilter(withServices: [_service]), skipDuplicates: false);

  @override
  Future<void> stopScan() => UniversalBle.stopScan();

  @override
  Future<HeartRateLink> connect(String id, {required Duration timeout}) async {
    await UniversalBle.connect(id, timeout: timeout);
    try {
      await UniversalBle.discoverServices(id);
      // Erst den Strom holen, dann abonnieren – sonst kann die erste Messung verloren gehen.
      final values = UniversalBle.characteristicValueStream(id, _measurement, serviceId: _service);
      await UniversalBle.subscribeNotifications(id, _service, _measurement);
      return _Link(id, values, UniversalBle.connectionStream(id));
    } catch (_) {
      await UniversalBle.disconnect(id).catchError((_) {});
      rethrow;
    }
  }
}

class _Link implements HeartRateLink {
  _Link(this._id, this.values, this.connection);

  final String _id;

  @override
  final Stream<List<int>> values;

  @override
  final Stream<bool> connection;

  @override
  Future<void> close() async {
    await UniversalBle.unsubscribe(
      _id,
      UniversalBleHeartRateTransport._service,
      UniversalBleHeartRateTransport._measurement,
    ).catchError((_) {});
    await UniversalBle.disconnect(_id).catchError((_) {});
  }
}
