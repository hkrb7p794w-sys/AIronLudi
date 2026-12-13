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
    // Bedingungen gelten mit „oder“: Trainer (FTMS), Zwift-Dienst oder Zwift-Herstellerdaten (Click v2).
    scanFilter: ScanFilter(
      withServices: [Ftms.service, ZwiftProtocol.advertisedService, ZwiftProtocol.service],
      withManufacturerData: [ManufacturerDataFilter(companyIdentifier: ZwiftProtocol.companyId)],
    ),
    skipDuplicates: false,
  );

  @override
  Future<void> stopScan() => UniversalBle.stopScan();

  @override
  Future<TrainerLink> connect(String id, {required Duration timeout}) async {
    await UniversalBle.connect(id, timeout: timeout);
    try {
      final services = await UniversalBle.discoverServices(id);
      return _Link(id, {for (final service in services) fullBleUuid(service.uuid)}, UniversalBle.connectionStream(id));
    } catch (_) {
      await UniversalBle.disconnect(id).catchError((_) {});
      rethrow;
    }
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
