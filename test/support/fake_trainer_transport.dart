import 'dart:async';

import 'package:aironludi/services/trainer/trainer_transport.dart';
import 'package:coach_core/coach_core.dart';

/// Attrappe der Bluetooth-Schicht für AIronQuads: Tests steuern Suche, Dienste, Meldungen und Abbrüche und lesen,
/// was die App an die Geräte schreibt.
class FakeTrainerTransport implements TrainerTransport {
  BleAvailability state = BleAvailability.poweredOn;
  bool permissionGranted = true;
  Duration? permissionDelay;
  int failConnects = 0;
  bool scanning = false;

  /// Dienste je Gerät (Kurz- oder Langform).
  final services = <String, Set<String>>{};

  /// Fähigkeiten je Gerät (FTMS Feature), sonst die Vorgabe von [FakeTrainerLink.features].
  final features = <String, List<int>>{};
  final links = <String, FakeTrainerLink>{};
  final connectedIds = <String>[];

  final _availability = StreamController<BleAvailability>.broadcast(sync: true);
  final _scan = StreamController<FoundTrainerDevice>.broadcast(sync: true);

  bool get isAvailabilityWatched => _availability.hasListener;

  void switchBluetooth({required bool on}) {
    state = on ? BleAvailability.poweredOn : BleAvailability.poweredOff;
    _availability.add(state);
  }

  void found(FoundTrainerDevice device) => _scan.add(device);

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
  Stream<FoundTrainerDevice> get scanResults => _scan.stream;

  @override
  Future<void> startScan() async => scanning = true;

  @override
  Future<void> stopScan() async => scanning = false;

  @override
  Future<TrainerLink> connect(String id, {required Duration timeout}) async {
    connectedIds.add(id);
    if (failConnects > 0) {
      failConnects -= 1;
      throw StateError('nicht erreichbar');
    }
    final link = FakeTrainerLink(services[id] ?? const {});
    if (features[id] case final bytes?) link.features = bytes;
    return links[id] = link;
  }
}

/// Trainer mit FTMS (und auf Wunsch Zwift-Schaltung) bzw. Controller.
class FakeTrainerLink implements TrainerLink {
  FakeTrainerLink(Set<String> services) : _services = {for (final service in services) fullBleUuid(service)};

  final Set<String> _services;
  final _streams = <String, StreamController<List<int>>>{};
  final _connection = StreamController<bool>.broadcast(sync: true);

  /// Geschriebene Bytes je Kennlinie (vollständige Kennung).
  final writes = <(String, List<int>)>[];

  /// Dienste, unter denen die App abonniert oder geschrieben hat (vollständige Kennung).
  final usedServices = <String>{};
  bool closed = false;

  /// So lange dauert das Trennen (echte Geräte brauchen einen Moment).
  Duration? closeDelay;

  /// Fähigkeiten (FTMS Feature): Trittfrequenz, Leistung, Zielleistung, Simulation.
  List<int> features = const [0x02, 0x40, 0x00, 0x00, 0x08, 0x20, 0x00, 0x00];

  StreamController<List<int>> _stream(String characteristic) =>
      _streams.putIfAbsent(fullBleUuid(characteristic), () => StreamController<List<int>>.broadcast(sync: true));

  void emit(String characteristic, List<int> bytes) => _stream(characteristic).add(bytes);

  /// Messwerte des Trainers (Tempo, Trittfrequenz, Leistung, mit [heartRate] auch Puls).
  void ride({required int watts, required int cadence, int? heartRate, double speedKmh = 0}) =>
      emit(Ftms.indoorBikeData, [
        0x44,
        heartRate == null ? 0x00 : 0x02,
        (speedKmh * 100).round() & 0xff,
        (speedKmh * 100).round() >> 8,
        (cadence * 2) & 0xff,
        (cadence * 2) >> 8,
        watts & 0xff,
        watts >> 8,
        ?heartRate,
      ]);

  void drop() => _connection.add(false);

  List<List<int>> written(String characteristic) => [
    for (final (key, bytes) in writes)
      if (key == fullBleUuid(characteristic)) bytes,
  ];

  @override
  bool hasService(String service) => _services.contains(fullBleUuid(service));

  /// Wie ein echtes Gerät: Kennlinien gibt es nur unter Diensten, die es hat.
  void _use(String service) {
    if (!hasService(service)) throw StateError('Dienst $service fehlt');
    usedServices.add(fullBleUuid(service));
  }

  @override
  Future<Stream<List<int>>> subscribe(String service, String characteristic, {bool indicate = false}) async {
    _use(service);
    return _stream(characteristic).stream;
  }

  @override
  Future<void> write(String service, String characteristic, List<int> value, {bool withoutResponse = false}) async {
    _use(service);
    writes.add((fullBleUuid(characteristic), value));
  }

  @override
  Future<List<int>> read(String service, String characteristic) async {
    _use(service);
    return features;
  }

  @override
  Stream<bool> get connection => _connection.stream;

  @override
  Future<void> close() async {
    if (closeDelay case final delay?) await Future<void>.delayed(delay);
    closed = true;
  }
}
