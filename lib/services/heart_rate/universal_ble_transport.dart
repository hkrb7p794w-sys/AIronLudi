import 'package:coach_core/coach_core.dart';
import 'package:flutter/foundation.dart';
import 'package:universal_ble/universal_ble.dart';

import 'heart_rate_transport.dart';

/// Pulssender über `universal_ble` (BSD-3, Android und iOS). Einzige Stelle, die die Bibliothek kennt.
class UniversalBleHeartRateTransport implements HeartRateTransport {
  static final _service = BleUuidParser.string(HeartRateService.service);
  static final _garmin = BleUuidParser.string(GarminWatch.memberService);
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
  Stream<FoundHeartRateSensor> get scanResults =>
      UniversalBle.scanStream.map(sensorOf).where((sensor) => sensor != null).cast<FoundHeartRateSensor>();

  /// Pulssender (Dienst gemeldet) oder Garmin-Uhr; `null` für andere Geräte, etwa Radcomputer und Waagen von Garmin.
  @visibleForTesting
  static FoundHeartRateSensor? sensorOf(BleDevice device) {
    final sends = device.services.contains(_service);
    final name = device.rawName ?? device.name;
    final garmin = device.services.contains(_garmin) || device.serviceData.containsKey(_garmin);
    if (!sends && !GarminWatch.mayBeWatch(name, hasMemberService: garmin)) return null;
    return FoundHeartRateSensor(id: device.deviceId, name: name, rssi: device.rssi, sendsHeartRate: sends);
  }

  @override
  Future<void> startScan() => UniversalBle.startScan(
    // Bedingungen gelten mit „oder“. Garmin-Geräte nennen den Pulsdienst nicht immer (Cirqa: nur Garmins Dienst).
    scanFilter: ScanFilter(
      withServices: [_service, _garmin],
      withServiceData: [_garmin],
      withManufacturerData: [ManufacturerDataFilter(companyIdentifier: GarminWatch.companyId)],
    ),
    skipDuplicates: false,
  );

  @override
  Future<List<FoundHeartRateSensor>> connectedSensors() async {
    FoundHeartRateSensor found(BleDevice device, {required bool sends}) => FoundHeartRateSensor(
      id: device.deviceId,
      name: device.rawName ?? device.name,
      sendsHeartRate: sends,
      isConnected: true,
    );
    const timeout = Duration(seconds: 5);
    if (defaultTargetPlatform != TargetPlatform.iOS) {
      // Android: ohne Dienstfilter, denn der verbände sich im Hauptthread mit jedem Gerät. Ob die Uhr Puls anbietet,
      // zeigt sich beim Koppeln.
      final devices = await UniversalBle.getSystemDevices(timeout: timeout);
      return [
        for (final device in devices)
          if (GarminWatch.isWatchName(device.rawName)) found(device, sends: false),
      ];
    }
    final sending = await UniversalBle.getSystemDevices(withServices: [_service], timeout: timeout);
    final garmin = await UniversalBle.getSystemDevices(
      withServices: [...GarminWatch.connectServices, _garmin, '180a', '180f'],
      timeout: timeout,
    );
    final ids = {for (final device in sending) device.deviceId};
    return [
      for (final device in sending) found(device, sends: true),
      for (final device in garmin)
        if (!ids.contains(device.deviceId) && GarminWatch.isWatchName(device.rawName)) found(device, sends: false),
    ];
  }

  @override
  Future<void> stopScan() => UniversalBle.stopScan();

  /// So lange darf das Abbrechen eines erfolglosen Versuchs dauern.
  static const cancelTimeout = Duration(seconds: 3);

  @override
  Future<HeartRateLink> connect(String id, {required Duration timeout}) async {
    // Wie beim Trainer (Entscheidung vom 15.12.2026): Unter iOS bleibt ein abgelaufener Aufbau offen und verbindet
    // später still; dann kommt keine neue Meldung, und jeder weitere Versuch wartet vergeblich. Darum ein schon
    // verbundenes Gerät direkt übernehmen und einen gescheiterten Aufbau abbrechen.
    final state = await UniversalBle.getConnectionState(id)
        .then<BleConnectionState?>((state) => state, onError: (Object _) => null);
    if (state == BleConnectionState.connected) {
      try {
        return await _subscribe(id);
      } on Object {
        // Unten neu verbinden (Android meldet „verbunden“ auch für eine andere App).
      }
    }
    try {
      await UniversalBle.connect(id, timeout: timeout);
    } catch (_) {
      await UniversalBle.disconnect(id, timeout: cancelTimeout).catchError((_) {});
      rethrow;
    }
    try {
      return await _subscribe(id);
    } catch (_) {
      await UniversalBle.disconnect(id, timeout: cancelTimeout).catchError((_) {});
      rethrow;
    }
  }

  static Future<HeartRateLink> _subscribe(String id) async {
    final services = await UniversalBle.discoverServices(id);
    if (!services.any((service) => BleUuidParser.string(service.uuid) == _service)) {
      throw const HeartRateServiceMissing();
    }
    // Erst den Strom holen, dann abonnieren – sonst kann die erste Messung verloren gehen.
    final values = UniversalBle.characteristicValueStream(id, _measurement, serviceId: _service);
    await UniversalBle.subscribeNotifications(id, _service, _measurement);
    return _Link(id, values, UniversalBle.connectionStream(id));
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
