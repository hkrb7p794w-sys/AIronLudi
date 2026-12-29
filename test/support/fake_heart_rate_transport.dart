import 'dart:async';

import 'package:aironludi/services/heart_rate/heart_rate_transport.dart';

/// Attrappe der Bluetooth-Schicht für den Live-Puls: Tests steuern Bluetooth-Zustand, Berechtigung, Suchergebnisse,
/// Messwerte und Verbindungsabbrüche.
class FakeHeartRateTransport implements HeartRateTransport {
  BleAvailability state = BleAvailability.poweredOn;
  bool permissionGranted = true;
  Duration? permissionDelay;

  /// So viele der nächsten Verbindungsversuche schlagen fehl.
  int failConnects = 0;

  /// Verbinden gelingt, aber das Gerät bietet keinen Puls an.
  bool serviceMissing = false;

  /// Schon mit dem Telefon verbundene Geräte.
  List<FoundHeartRateSensor> connected = const [];
  final connectedIds = <String>[];
  bool scanning = false;
  FakeHeartRateLink? link;
  Duration connectDelay = Duration.zero;
  Duration closeDelay = Duration.zero;
  final _links = <FakeHeartRateLink>[];
  bool connectedWhileClosing = false;

  // Synchron: ein Ereignis gilt sofort, dann zeichnet schon das nächste `pump()` die Änderung.
  final _availability = StreamController<BleAvailability>.broadcast(sync: true);
  final _scan = StreamController<FoundHeartRateSensor>.broadcast(sync: true);

  bool get isAvailabilityWatched => _availability.hasListener;

  void found(FoundHeartRateSensor sensor) => _scan.add(sensor);

  void switchBluetooth({required bool on}) {
    state = on ? BleAvailability.poweredOn : BleAvailability.poweredOff;
    _availability.add(state);
  }

  @override
  Future<BleAvailability> availability() async => state;

  @override
  Stream<BleAvailability> get availabilityChanges => _availability.stream;

  @override
  Future<bool> requestPermissions() async {
    if (permissionDelay case final delay?) await Future<void>.delayed(delay);
    return permissionGranted;
  }

  @override
  Stream<FoundHeartRateSensor> get scanResults => _scan.stream;

  @override
  Future<void> startScan() async => scanning = true;

  @override
  Future<List<FoundHeartRateSensor>> connectedSensors() async => connected;

  @override
  Future<void> stopScan() async => scanning = false;

  @override
  Future<HeartRateLink> connect(String id, {required Duration timeout}) async {
    connectedIds.add(id);
    if (_links.any((link) => link.isClosing)) connectedWhileClosing = true;
    if (failConnects > 0) {
      failConnects -= 1;
      throw StateError('Pulssender nicht erreichbar');
    }
    if (serviceMissing) throw const HeartRateServiceMissing();
    if (connectDelay > Duration.zero) await Future<void>.delayed(connectDelay);
    _links.add(link = FakeHeartRateLink(closeDelay: closeDelay));
    return link!;
  }
}

class FakeHeartRateLink implements HeartRateLink {
  FakeHeartRateLink({this.closeDelay = Duration.zero});

  Duration closeDelay;
  bool isClosing = false;
  final _values = StreamController<List<int>>.broadcast(sync: true);
  final _connection = StreamController<bool>.broadcast(sync: true);
  bool closed = false;

  /// Messung mit 8-Bit-Puls; `contact: false` meldet fehlenden Hautkontakt; [rr] RR-Intervalle in 1/1024 s.
  void beat(int bpm, {bool? contact, List<int> rr = const []}) => _values.add([
    (contact == null ? 0x00 : (contact ? 0x06 : 0x04)) | (rr.isEmpty ? 0 : 0x10),
    bpm,
    for (final value in rr) ...[value & 0xFF, value >> 8],
  ]);

  void drop() => _connection.add(false);

  @override
  Stream<List<int>> get values => _values.stream;

  @override
  Stream<bool> get connection => _connection.stream;

  @override
  Future<void> close() async {
    if (closeDelay > Duration.zero) {
      isClosing = true;
      await Future<void>.delayed(closeDelay);
      isClosing = false;
    }
    closed = true;
  }
}
