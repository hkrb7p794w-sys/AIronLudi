import 'package:aironludi/services/heart_rate/universal_ble_transport.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_ble/universal_ble.dart';

/// Welche Bluetooth-Geräte die Suche nach Pulssendern zeigt.
void main() {
  test('Pulssender immer, Garmin-Uhr auch ohne Pulsdienst, andere Garmin-Geräte nicht', () {
    final strap = UniversalBleHeartRateTransport.sensorOf(BleDevice(deviceId: 'a', name: null, services: ['180D']));
    expect(strap?.sendsHeartRate, isTrue);
    final watch = UniversalBleHeartRateTransport.sensorOf(BleDevice(deviceId: 'b', name: 'fēnix 7', rssi: -60));
    expect((watch?.name, watch?.sendsHeartRate), ('fēnix 7', false));
    for (final name in ['Edge 540', 'Index S2', null]) {
      expect(UniversalBleHeartRateTransport.sensorOf(BleDevice(deviceId: 'c', name: name)), isNull);
    }
  });

  test('Namen von Garmin-Uhren', () {
    for (final name in ['Forerunner 265', 'fēnix 7', 'fnix 7', 'Venu 3', 'vívoactive 5', 'vvoactive 5', 'epix']) {
      expect(GarminWatch.isWatchName(name), isTrue, reason: name);
    }
    for (final name in ['Edge 540', 'HRM-Pro', '', null]) {
      expect(GarminWatch.isWatchName(name), isFalse, reason: '$name');
    }
  });
}
