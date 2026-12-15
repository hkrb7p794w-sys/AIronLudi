import 'dart:async';

import 'package:aironludi/services/trainer/universal_ble_trainer_transport.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_ble/universal_ble.dart';

/// Bluetooth wie unter iOS: Ein Verbindungsaufbau wartet ohne eigenes Zeitlimit, bis das Gerät wieder sendet; ein
/// schon verbundenes Gerät meldet beim erneuten Verbinden nichts mehr.
final class _Platform extends UniversalBlePlatform {
  final states = <String, BleConnectionState>{};
  final calls = <String>[];

  /// Gerät schläft: Der Aufbau bleibt hängen.
  bool asleep = false;

  /// Android: Das System meldet „verbunden“, weil eine andere App verbunden ist; ohne eigene Verbindung keine Dienste.
  final foreign = <String>{};

  @override
  Future<BleConnectionState> getConnectionState(String deviceId) async =>
      states[deviceId] ?? BleConnectionState.disconnected;

  @override
  Future<void> connect(
    String deviceId, {
    Duration? connectionTimeout,
    bool autoConnect = false,
    ConnectionPlatformConfig? platformConfig,
  }) async {
    calls.add('connect');
    if (foreign.remove(deviceId)) {
      scheduleMicrotask(() => updateConnection(deviceId, true));
      return;
    }
    if (states[deviceId] == BleConnectionState.connected) return;
    states[deviceId] = BleConnectionState.connecting;
    if (asleep) return;
    states[deviceId] = BleConnectionState.connected;
    scheduleMicrotask(() => updateConnection(deviceId, true));
  }

  /// Das Gerät wacht auf, während kein Versuch läuft: Der hängende Aufbau verbindet still.
  void wake(String deviceId) {
    asleep = false;
    if (states[deviceId] == BleConnectionState.connecting) {
      states[deviceId] = BleConnectionState.connected;
      updateConnection(deviceId, true);
    }
  }

  @override
  Future<void> disconnect(String deviceId) async {
    calls.add('disconnect');
    states[deviceId] = BleConnectionState.disconnected;
    scheduleMicrotask(() => updateConnection(deviceId, false));
  }

  @override
  Future<List<BleService>> discoverServices(
    String deviceId,
    bool withDescriptors, {
    DiscoverServicesPlatformConfig? platformConfig,
  }) async {
    calls.add('discover');
    if (foreign.contains(deviceId)) {
      throw UniversalBleException(code: UniversalBleErrorCode.deviceNotFound, message: 'nicht verbunden');
    }
    return [BleService(Ftms.service, [])];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}

void main() {
  late _Platform platform;
  const id = 'D100';

  setUp(() {
    platform = _Platform();
    UniversalBle.setInstance(platform);
  });

  test('verbindet und findet die Dienste', () async {
    final link = await UniversalBleTrainerTransport().connect(id, timeout: const Duration(seconds: 1));
    expect(link.hasService(Ftms.service), isTrue);
    expect(platform.calls, ['connect', 'discover']);
  });

  test('Zeitlimit: der hängende Aufbau wird abgebrochen, sonst verbindet er später still', () async {
    platform.asleep = true;
    final transport = UniversalBleTrainerTransport();
    await expectLater(transport.connect(id, timeout: const Duration(milliseconds: 50)), throwsA(anything));
    expect(platform.calls, ['connect', 'disconnect']);
    expect(platform.states[id], BleConnectionState.disconnected);

    // Gerät wacht auf: Der nächste Versuch verbindet.
    platform.wake(id);
    final link = await transport.connect(id, timeout: const Duration(seconds: 1));
    expect(link.hasService(Ftms.service), isTrue);
  });

  test('schon verbunden (früherer Aufbau kam nach dem Zeitlimit doch an): nicht auf eine Meldung warten', () async {
    platform.states[id] = BleConnectionState.connected;
    final link = await UniversalBleTrainerTransport().connect(id, timeout: const Duration(seconds: 5));
    expect(link.hasService(Ftms.service), isTrue);
    expect(platform.calls, ['discover']);
  });

  test('Android: „verbunden“ nur über eine andere App – dann normal verbinden', () async {
    platform
      ..states[id] = BleConnectionState.connected
      ..foreign.add(id);
    final link = await UniversalBleTrainerTransport().connect(id, timeout: const Duration(seconds: 1));
    expect(link.hasService(Ftms.service), isTrue);
    expect(platform.calls, ['discover', 'connect', 'discover']);
  });
}
