import 'dart:async';
import 'dart:math' as math;

import 'package:coach_core/coach_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../data/settings/settings_store.dart';
import 'trainer_transport.dart';

/// Verbindung zu einem Gerät für AIronQuads.
enum TrainerLinkState { disconnected, connecting, connected, reconnecting }

/// Warum Trainer oder Controller gerade nicht verbunden sind (jeweils mit eigenem Text und Ausweg).
enum TrainerProblem { unsupported, bluetoothOff, permissionDenied, unreachable, failed }

/// Ein gekoppelter Controller, sein Verbindungsstand und die zuletzt gedrückte Taste.
typedef ControllerStatus = ({PairedTrainerDevice paired, TrainerLinkState state, DateTime? lastKeyAt});

/// Smart-Trainer und Zwift-Controller per Bluetooth für AIronQuads (Entscheidung vom 13.12.2026). Verbunden wird nur,
/// solange eine Ansicht die Geräte braucht ([acquire]/[release]). Bricht eine Verbindung ab, versucht es die
/// Verwaltung nach 2, 5 und 10 s wieder und danach alle 10 s, solange die Ansicht offen ist (der Click v2 schläft nach
/// einer Weile ein und meldet sich erst mit dem nächsten Tastendruck; Entscheidung vom 14.12.2026).
///
/// Der Trainer spricht FTMS (Watt, Trittfrequenz, ERG, Steigung). Hat er die eingebaute Zwift-Schaltung (wie der
/// Van Rysel D100 mit Zwift Cog), schaltet die App deren Übersetzung ([hasVirtualGears]). Von den Controllern kommen nur
/// Schaltbefehle ([actions]). Bis zu zwei Controller sind gleichzeitig verbunden, z. B. beide Hälften des Click v2
/// (Wunsch vom 14.12.2026).
class TrainerDevices extends ChangeNotifier {
  TrainerDevices({
    required this._transport,
    required this._store,
    DateTime Function()? clock,
    this.retryDelays = const [Duration(seconds: 2), Duration(seconds: 5), Duration(seconds: 10)],
    this.scanDuration = const Duration(seconds: 15),
    this.connectTimeout = const Duration(seconds: 15),
    this.spinDownTimeout = SpinDownState.timeout,
    this.longPress = ControllerMapping.longPress,
    this.leftKeepAliveInterval = const Duration(seconds: 50),
  }) : _clock = clock ?? DateTime.now;

  final TrainerTransport? _transport;
  final SettingsStore _store;
  final DateTime Function() _clock;
  final List<Duration> retryDelays;
  final Duration scanDuration;
  final Duration connectTimeout;

  /// Ohne Ausgang nach dieser Zeit gilt eine Kalibrierung als gescheitert.
  final Duration spinDownTimeout;

  /// Ab dieser Dauer gilt eine Taste als lang gehalten.
  final Duration longPress;

  /// So oft verbindet die App eine linke Click-Hälfte mit [leftKeepAlive] kurz neu, damit sie ohne Freischaltung durch
  /// die Zwift-App weiter Tasten meldet. Knapp unter der Minute, nach der Zwift die linke Hälfte sperrt.
  final Duration leftKeepAliveInterval;

  /// Ohne neue Messung gelten Werte nach dieser Zeit als veraltet.
  static const staleAfter = Duration(seconds: 3);

  /// Frühestens nach dieser Zeit fordert die App die Steuerung erneut an (kein Hin und Her mit einer anderen App).
  static const regainAfter = Duration(seconds: 5);

  late final _trainer = _Slot(TrainerDeviceRole.trainer, SettingsKeys.trainerDevice);
  late final _controllers = [
    _Slot(TrainerDeviceRole.controller, SettingsKeys.trainerController),
    _Slot(TrainerDeviceRole.controller, SettingsKeys.trainerController2),
  ];
  late final _slots = [_trainer, ..._controllers];
  final _actions = StreamController<ControllerAction>.broadcast();
  final _presses = StreamController<ZwiftButton>.broadcast();
  ControllerMapping? _mapping;

  TrainerProblem? _problem;
  bool _scanning = false;
  bool _scanned = false;
  final _found = <String, FoundTrainerDevice>{};
  StreamSubscription<FoundTrainerDevice>? _scanResults;
  StreamSubscription<BleAvailability>? _availability;
  Timer? _scanTimer;
  Timer? _staleTimer;
  int _users = 0;
  bool _disposed = false;

  FtmsFeatures? _features;
  bool _hubActive = false;
  bool _weightsSent = false;
  double _riderKg = 75;
  int? _power;
  double? _cadence;
  double? _speedKmh;
  int? _heartRate;
  DateTime? _readingAt;

  /// Letzter Befehl an den Trainer: geht nach dem Wiederverbinden gleich wieder hin, nicht erst mit dem nächsten.
  TrainerCommand? _lastCommand;
  DateTime? _regainedAt;

  SpinDownState? _spinDown;
  bool _spinDownRequested = false;
  Timer? _spinDownTimer;

  TrainerProblem? get problem => _problem;
  bool get isScanning => _scanning;
  bool get hasScanned => _scanned;

  /// Gefundene Trainer und Controller, die stärksten zuerst.
  List<FoundTrainerDevice> get found =>
      _found.values.where((device) => device.role != null).toList()
        ..sort((a, b) => (b.rssi ?? -999).compareTo(a.rssi ?? -999));

  PairedTrainerDevice? get pairedTrainer => _paired(_trainer);

  /// Gekoppelte Controller (höchstens zwei) mit ihrem Stand.
  List<ControllerStatus> get controllers => [
    for (final slot in _controllers)
      if (_paired(slot) case final paired?) (paired: paired, state: slot.state, lastKeyAt: slot.lastKeyAt),
  ];

  TrainerLinkState get trainerState => _trainer.state;

  /// Der Trainer schaltet selbst (eingebaute Zwift-Schaltung antwortet).
  bool get hasVirtualGears => _trainer.state == TrainerLinkState.connected && _hubActive;

  /// Watt halten (ERG); ohne bekannte Fähigkeiten wird es versucht.
  bool get canHoldPower => _features?.targetPower ?? true;

  /// Der verbundene Trainer kalibriert per Spin-Down über FTMS ([startSpinDown]).
  bool get canSpinDown => _trainer.state == TrainerLinkState.connected && (_features?.spinDown ?? false);

  /// Laufende oder letzte Kalibrierung seit dem Verbinden.
  SpinDownState? get spinDown => _spinDown;

  /// Der Trainer hat selbst um eine Kalibrierung gebeten.
  bool get spinDownRequested => _spinDownRequested;

  bool get _fresh {
    final at = _readingAt;
    return _trainer.state == TrainerLinkState.connected && at != null && _clock().difference(at) <= staleAfter;
  }

  int? get power => _fresh ? _power : null;
  double? get cadence => _fresh ? _cadence : null;
  double? get speedKmh => _fresh ? _speedKmh : null;

  /// Puls, den der Trainer weiterreicht (manche Trainer koppeln einen Gurt selbst).
  int? get heartRate => _fresh ? _heartRate : null;

  /// Zuletzt gedrückte Taste an einem der Controller.
  DateTime? get lastKeyAt => _controllers
      .map((slot) => slot.lastKeyAt)
      .nonNulls
      .fold<DateTime?>(null, (latest, at) => latest == null || at.isAfter(latest) ? at : latest);

  /// Befehle vom Controller nach der Belegung der Tasten ([buttonMapping]).
  Stream<ControllerAction> get actions => _actions.stream;

  /// Jede gedrückte Taste, auch ohne Belegung (zum Erkennen beim Belegen).
  Stream<ZwiftButton> get presses => _presses.stream;

  /// Belegung der Tasten (`trainer.buttons`); ohne eigene Angabe die Vorgabe.
  ControllerMapping get buttonMapping =>
      _mapping ??= ControllerMapping.fromJson(_store.json(SettingsKeys.trainerButtons));

  Future<void> setButtonMapping(ControllerMapping mapping) async {
    _mapping = mapping;
    for (final slot in _controllers) {
      slot.keys.mapping = mapping;
    }
    _changed();
    await (mapping.isStandard
        ? _store.remove(SettingsKeys.trainerButtons)
        : _store.setJson(SettingsKeys.trainerButtons, mapping.toJson()));
  }

  /// Eine linke Hälfte (z. B. des Click v2) ist gekoppelt. Nur sie sperrt Zwift ohne Freischaltung.
  bool get hasLeftController => _controllers.any(_leftHalf);

  /// Linke Hälfte ohne Zwift-App am Leben halten (regelmäßig kurz neu verbinden; Standard aus). Nur auf diesem Telefon.
  bool get leftKeepAlive => _store.boolValue(SettingsKeys.leftKeepAlive);

  Future<void> setLeftKeepAlive(bool value) async {
    await _store.setBool(SettingsKeys.leftKeepAlive, value);
    for (final slot in _controllers) {
      if (!_leftHalf(slot)) continue;
      if (value && slot.state == TrainerLinkState.connected) {
        if (_paired(slot) case final paired?) _armKeepAlive(slot, paired.id);
      } else {
        slot.keepAliveTimer?.cancel();
        slot.keepAliveTimer = null;
      }
    }
    _changed();
  }

  bool _leftHalf(_Slot slot) =>
      slot.role == TrainerDeviceRole.controller && (_paired(slot)?.zwiftKind?.isLeftHalf ?? false);

  /// Eine Ansicht braucht die Geräte: gekoppelte verbinden.
  void acquire() {
    _users += 1;
    if (_users == 1) unawaited(connectPaired());
  }

  void release() {
    if (_users == 0) return;
    _users -= 1;
    if (_users == 0) unawaited(disconnect());
  }

  /// Gewicht für die eingebaute Schaltung (Physik des Trainers); wird beim nächsten Start gesendet.
  set riderKg(double value) {
    if (value == _riderKg) return;
    _riderKg = value;
    _weightsSent = false;
  }

  Future<void> scan() async {
    if (_scanning || !await _ready()) return;
    final transport = _transport!;
    _found.clear();
    _scanning = true;
    _scanned = true;
    _changed();
    _scanResults = transport.scanResults.listen((device) {
      // Mehrere Werbepakete je Gerät: Herstellerdaten und Dienste kommen nicht immer zusammen.
      final known = _found[device.id];
      _found[device.id] = known == null
          ? device
          : FoundTrainerDevice(
              id: device.id,
              name: device.name ?? known.name,
              rssi: device.rssi ?? known.rssi,
              services: {...known.services, ...device.services},
              manufacturer: device.manufacturer.isEmpty ? known.manufacturer : device.manufacturer,
            );
      _changed();
    });
    try {
      await transport.startScan();
      _scanTimer = Timer(scanDuration, () => unawaited(stopScan()));
    } catch (error) {
      await stopScan();
      _fail(error);
    }
  }

  Future<void> stopScan() async {
    _scanTimer?.cancel();
    _scanTimer = null;
    if (!_scanning) return;
    _scanning = false;
    unawaited(_scanResults?.cancel());
    _scanResults = null;
    try {
      await _transport?.stopScan();
    } catch (_) {
      // Suche endet ohnehin.
    }
    _changed();
  }

  /// Koppelt das gewählte Gerät (Trainer bzw. Controller, je nach Art) und verbindet. Ein Controller kommt zu einem
  /// schon gekoppelten dazu (beide Hälften des Click v2); ein dritter ersetzt den der gleichen Art bzw. Seite.
  Future<void> pair(FoundTrainerDevice device) async {
    final role = device.role;
    if (role == null) return;
    await stopScan();
    final paired = PairedTrainerDevice(id: device.id, name: device.label, zwiftKind: device.zwiftKind);
    final slot = role == TrainerDeviceRole.trainer ? _trainer : _controllerSlotFor(paired);
    unawaited(_store.setJson(slot.key, paired.toJson()));
    slot.attempt = 0;
    await _open(slot, device.id);
  }

  /// Platz für einen weiteren Controller: derselbe, dann einer der gleichen Art, dann ein freier, dann einer derselben
  /// Seite (links/rechts), sonst der zweite.
  _Slot _controllerSlotFor(PairedTrainerDevice device) {
    final kind = device.zwiftKind;
    bool left(PairedTrainerDevice? paired) => paired?.zwiftKind?.isLeftHalf ?? false;
    final choices = <bool Function(PairedTrainerDevice? paired)>[
      (paired) => paired?.id == device.id,
      (paired) => kind != null && paired?.zwiftKind == kind,
      (paired) => paired == null,
      (paired) => left(paired) == (kind?.isLeftHalf ?? false),
    ];
    for (final choice in choices) {
      for (final slot in _controllers) {
        if (choice(_paired(slot))) return slot;
      }
    }
    return _controllers.last;
  }

  /// Verbindet die gekoppelten Geräte, soweit noch nicht verbunden.
  Future<void> connectPaired() async {
    for (final slot in _slots) {
      final paired = _paired(slot);
      if (paired == null || slot.state != TrainerLinkState.disconnected) continue;
      slot.attempt = 0;
      unawaited(_open(slot, paired.id));
    }
  }

  Future<void> disconnect() async {
    for (final slot in _slots) {
      await _close(slot);
      slot.state = TrainerLinkState.disconnected;
    }
    _problem = null;
    _lastCommand = null;
    _changed();
  }

  /// Vergisst den Trainer bzw. einen Controller ([id]) oder alle Controller (ohne [id]).
  Future<void> forget(TrainerDeviceRole role, {String? id}) async {
    final slots = role == TrainerDeviceRole.trainer
        ? [_trainer]
        : _controllers.where((slot) => id == null || _paired(slot)?.id == id).toList();
    for (final slot in slots) {
      await _close(slot);
      slot.state = TrainerLinkState.disconnected;
      slot.lastKeyAt = null;
      unawaited(_store.remove(slot.key));
    }
    if (role == TrainerDeviceRole.trainer) _lastCommand = null;
    _changed();
  }

  /// Gibt einen Befehl an den Trainer. Fehler beim Schreiben gehen verloren (der nächste Befehl folgt in einer
  /// Sekunde); bricht die Verbindung ab, meldet sie das selbst. Ohne Verbindung geht der Befehl hin, sobald der Trainer
  /// wieder da ist.
  Future<void> apply(TrainerCommand command) async {
    _lastCommand = command;
    final link = _trainer.link;
    if (link == null || _trainer.state != TrainerLinkState.connected) return;
    try {
      switch (command) {
        case SetTargetPower(:final watts):
          await _ftms(link, Ftms.targetPower(watts));
        case SetSimulation(:final gradePercent, :final windSpeed):
          await _ftms(link, Ftms.simulation(gradePercent: gradePercent, windSpeed: windSpeed));
        case SetTrainerGear(:final ratio, :final gradePercent, :final windSpeed):
          final zwift = _trainer.zwiftService;
          if (!_hubActive || zwift == null) {
            await _ftms(link, Ftms.simulation(gradePercent: gradePercent, windSpeed: windSpeed));
            return;
          }
          if (!_weightsSent) {
            await _zwift(link, zwift, ZwiftProtocol.weights(riderKg: _riderKg));
            _weightsSent = true;
          }
          await _zwift(link, zwift, ZwiftProtocol.simulation(gradePercent: gradePercent, windSpeed: windSpeed));
          await _zwift(link, zwift, ZwiftProtocol.gearRatio(ratio));
      }
    } catch (error) {
      debugPrint('AIronQuads: Befehl $command nicht gesendet: $error');
    }
  }

  /// Kalibrierung per Spin-Down starten (Entscheidung vom 14.12.2026): Steuerung anfordern, Befehl senden; den Ablauf
  /// melden Antwort und Status des Trainers. Nicht während einer Fahrt (das prüft die Ansicht).
  Future<void> startSpinDown() async {
    final link = _trainer.link;
    if (link == null || !canSpinDown || (_spinDown != null && !_spinDown!.finished)) return;
    _spinDown = const SpinDownState.started();
    _spinDownRequested = false;
    _spinDownTimer?.cancel();
    _spinDownTimer = Timer(spinDownTimeout, () => _updateSpinDown((state) => state.fail(SpinDownFailure.timeout)));
    _changed();
    try {
      await link.write(Ftms.service, Ftms.controlPoint, Ftms.requestControl());
      await link.write(Ftms.service, Ftms.controlPoint, Ftms.spinDown());
    } catch (error) {
      debugPrint('AIronQuads: Kalibrierung nicht gestartet: $error');
      _updateSpinDown((state) => state.fail(SpinDownFailure.error));
    }
  }

  /// Laufende Kalibrierung beenden: „Start or Resume“ widerspricht ihr, der Trainer bricht sie ab (FTMS 4.16.2).
  Future<void> cancelSpinDown() async {
    final running = _spinDown != null && !_spinDown!.finished;
    _spinDownTimer?.cancel();
    _spinDown = null;
    _changed();
    final link = _trainer.link;
    if (!running || link == null || _trainer.state != TrainerLinkState.connected) return;
    try {
      await link.write(Ftms.service, Ftms.controlPoint, Ftms.startOrResume());
    } catch (error) {
      debugPrint('AIronQuads: Kalibrierung nicht abgebrochen: $error');
    }
  }

  void _updateSpinDown(SpinDownState Function(SpinDownState state) next) {
    final state = _spinDown;
    if (state == null) return;
    final updated = next(state);
    if (identical(updated, state)) return;
    _spinDown = updated;
    if (updated.finished) _spinDownTimer?.cancel();
    _changed();
  }

  static Future<void> _ftms(TrainerLink link, List<int> bytes) =>
      link.hasService(Ftms.service) ? link.write(Ftms.service, Ftms.controlPoint, bytes) : Future.value();

  static Future<void> _zwift(TrainerLink link, String service, List<int> bytes) =>
      link.write(service, ZwiftProtocol.command, bytes, withoutResponse: true);

  PairedTrainerDevice? _paired(_Slot slot) => PairedTrainerDevice.fromJson(_store.json(slot.key));

  Future<bool> _ready() async {
    final transport = _transport;
    if (transport == null) return _setProblem(TrainerProblem.unsupported);
    try {
      if (!await transport.requestPermissions()) return _setProblem(TrainerProblem.permissionDenied);
      switch (await transport.availability()) {
        case BleAvailability.unsupported:
          return _setProblem(TrainerProblem.unsupported);
        case BleAvailability.unauthorized:
          return _setProblem(TrainerProblem.permissionDenied);
        case BleAvailability.poweredOff:
          _watchAvailability();
          return _setProblem(TrainerProblem.bluetoothOff);
        case BleAvailability.poweredOn || BleAvailability.unknown:
          _watchAvailability();
          if (_problem != TrainerProblem.unreachable) _problem = null;
          return true;
      }
    } on MissingPluginException {
      return _setProblem(TrainerProblem.unsupported);
    } catch (error) {
      _fail(error);
      return false;
    }
  }

  bool _setProblem(TrainerProblem problem) {
    _problem = problem;
    _changed();
    return false;
  }

  void _watchAvailability() {
    if (_availability != null) return;
    _availability = _transport!.availabilityChanges.listen((availability) {
      if (availability == BleAvailability.poweredOff) {
        for (final slot in _slots) {
          unawaited(_close(slot));
          slot.state = TrainerLinkState.disconnected;
        }
        _problem = TrainerProblem.bluetoothOff;
        _changed();
      } else if (availability == BleAvailability.poweredOn && _problem == TrainerProblem.bluetoothOff) {
        _problem = null;
        _changed();
        if (_users > 0) unawaited(connectPaired());
      }
    }, onError: (_) {});
  }

  Future<void> _open(_Slot slot, String id, {bool retry = false, bool planned = false}) async {
    if (!await _ready()) return;
    await _close(slot);
    final generation = slot.generation;
    // Geplanter Neustart (Keep-alive der linken Hälfte): Die Kachel bleibt „verbunden“, der Aussetzer dauert ein bis
    // zwei Sekunden und soll nicht als Abbruch aussehen.
    if (!planned) {
      slot.state = retry ? TrainerLinkState.reconnecting : TrainerLinkState.connecting;
      // Beim Wiederholen im Hintergrund bleibt der Hinweis stehen, bis die Verbindung steht.
      if (!retry && _problem == TrainerProblem.unreachable) _problem = null;
      _changed();
    }
    try {
      final link = await _transport!.connect(id, timeout: connectTimeout);
      if (generation != slot.generation || _disposed) {
        await link.close();
        return;
      }
      slot.link = link;
      slot.subscriptions.add(
        link.connection.listen((connected) {
          if (!connected && generation == slot.generation) _lost(slot, id);
        }, onError: (_) {}),
      );
      if (slot.role == TrainerDeviceRole.trainer) {
        await _startTrainer(slot, link);
      } else {
        await _startController(slot, link, _paired(slot)?.zwiftKind);
      }
      if (generation != slot.generation) return;
      slot.state = TrainerLinkState.connected;
      slot.attempt = 0;
      final trainer = slot.role == TrainerDeviceRole.trainer;
      if (trainer && _problem == TrainerProblem.unreachable) _problem = null;
      _armKeepAlive(slot, id);
      _changed();
      // Widerstand der laufenden Fahrt sofort wieder herstellen.
      if (trainer && _lastCommand != null) unawaited(apply(_lastCommand!));
    } catch (error) {
      debugPrint('AIronQuads: Verbindung zu $id: $error');
      if (generation == slot.generation) _lost(slot, id);
    }
  }

  /// Plant für eine verbundene linke Hälfte den nächsten kurzen Neustart, solange [leftKeepAlive] an ist und eine
  /// Ansicht die Geräte braucht. Der Neustart wiederholt den Handschlag, bevor Zwift die Hälfte nach rund einer Minute
  /// sperrt; danach plant der erfolgreiche [_open] den nächsten.
  void _armKeepAlive(_Slot slot, String id) {
    slot.keepAliveTimer?.cancel();
    slot.keepAliveTimer = null;
    if (!leftKeepAlive || _users == 0 || !_leftHalf(slot)) return;
    final generation = slot.generation;
    slot.keepAliveTimer = Timer(leftKeepAliveInterval, () {
      if (generation == slot.generation && !_disposed && _users > 0) unawaited(_open(slot, id, planned: true));
    });
  }

  Future<void> _startTrainer(_Slot slot, TrainerLink link) async {
    _features = null;
    _spinDown = null;
    _spinDownRequested = false;
    _hubActive = false;
    _weightsSent = false;
    if (link.hasService(Ftms.service)) {
      final data = await link.subscribe(Ftms.service, Ftms.indoorBikeData);
      slot.subscriptions.add(data.listen(_onBikeData, onError: (_) {}));
      // Antworten des Kontrollpunkts müssen abonniert sein, bevor er Befehle annimmt.
      final responses = await link.subscribe(Ftms.service, Ftms.controlPoint, indicate: true);
      slot.subscriptions.add(responses.listen(_onFtmsResponse, onError: (_) {}));
      try {
        // Meldet, wenn eine andere App die Steuerung übernimmt oder der Trainer neu startet.
        final status = await link.subscribe(Ftms.service, Ftms.status);
        slot.subscriptions.add(
          status.listen((bytes) {
            if (FtmsStatus.needsControl(bytes)) unawaited(_regainControl());
            if (FtmsStatus.spinDown(bytes) == FtmsSpinDownStatus.requested && !_spinDownRequested) {
              _spinDownRequested = true;
              _changed();
            }
            _updateSpinDown((state) => state.onStatus(bytes));
          }, onError: (_) {}),
        );
      } catch (_) {
        // Nicht jeder Trainer hat den Status; dann bleibt die Antwort des Kontrollpunkts.
      }
      try {
        _features = FtmsFeatures.parse(await link.read(Ftms.service, Ftms.feature));
      } catch (_) {
        // Ohne Angabe wird ERG versucht.
      }
      _regainedAt = null;
      await link.write(Ftms.service, Ftms.controlPoint, Ftms.requestControl());
      await link.write(Ftms.service, Ftms.controlPoint, Ftms.startOrResume());
    }
    if (ZwiftProtocol.serviceOf(link.hasService, controller: false) case final zwift?) {
      slot.zwiftService = zwift;
      try {
        final measurements = await link.subscribe(zwift, ZwiftProtocol.measurement);
        slot.subscriptions.add(measurements.listen(_onTrainerZwift, onError: (_) {}));
        final responses = await link.subscribe(zwift, ZwiftProtocol.response, indicate: true);
        slot.subscriptions.add(responses.listen(_onTrainerZwift, onError: (_) {}));
        await _zwift(link, zwift, ZwiftProtocol.pairTrainer());
        // Der Trainer antwortet mit Fahrdaten; erst dann gilt die Schaltung als aktiv.
        await _zwift(link, zwift, ZwiftProtocol.hubStart());
      } catch (error) {
        debugPrint('AIronQuads: Zwift-Schaltung nicht verfügbar: $error');
      }
    }
  }

  Future<void> _startController(_Slot slot, TrainerLink link, ZwiftDeviceKind? kind) async {
    // Jeder Controller hat seinen eigenen Tastenstand: Loslassen links ist kein Loslassen rechts.
    slot.keys = ControllerKeys(buttonMapping, longPress);
    void onMessage(List<int> bytes) => _onControllerMessage(slot, bytes);
    // Click v2 und Ride führen die Kennlinien unter FC82, ältere Controller unter dem langen Dienst. Bis zum
    // 15.12.2026 fragte die App nur den langen, und der Click v2 hing bei „verbindet erneut …“.
    final zwift = ZwiftProtocol.serviceOf(link.hasService, controller: true) ?? ZwiftProtocol.service;
    slot.zwiftService = zwift;
    final measurements = await link.subscribe(zwift, ZwiftProtocol.measurement);
    slot.subscriptions.add(measurements.listen(onMessage, onError: (_) {}));
    try {
      final responses = await link.subscribe(zwift, ZwiftProtocol.response, indicate: true);
      slot.subscriptions.add(responses.listen(onMessage, onError: (_) {}));
    } catch (_) {
      // Ältere Controller antworten nicht; die Tasten kommen trotzdem.
    }
    await _zwift(link, zwift, ZwiftProtocol.pairController(kind));
  }

  void _lost(_Slot slot, String id) {
    unawaited(_close(slot));
    if (_users > 0 && retryDelays.isNotEmpty && _problem != TrainerProblem.bluetoothOff) {
      // Erst schnell hintereinander, dann im Abstand des letzten Versuchs weiter, solange eine Ansicht die Geräte
      // braucht. Fehlt der Trainer länger, steht der Hinweis da (ein schlafender Controller braucht keinen).
      if (slot.attempt >= retryDelays.length && slot.role == TrainerDeviceRole.trainer) {
        _problem = TrainerProblem.unreachable;
      }
      slot.state = TrainerLinkState.reconnecting;
      final generation = slot.generation;
      slot.retryTimer = Timer(retryDelays[math.min(slot.attempt, retryDelays.length - 1)], () {
        if (generation == slot.generation) unawaited(_open(slot, id, retry: true));
      });
      slot.attempt += 1;
    } else {
      slot.state = TrainerLinkState.disconnected;
      if (_problem != TrainerProblem.bluetoothOff) _problem = TrainerProblem.unreachable;
      slot.attempt = 0;
    }
    _changed();
  }

  void _onBikeData(List<int> bytes) {
    final data = IndoorBikeData.parse(bytes);
    if (data == null) return;
    // Meldungen können geteilt kommen (More Data): nur Vorhandenes ersetzen.
    _power = data.power ?? _power;
    _cadence = data.cadence ?? _cadence;
    _speedKmh = data.speedKmh ?? _speedKmh;
    _heartRate = data.heartRate ?? _heartRate;
    _touch();
  }

  void _onFtmsResponse(List<int> bytes) {
    final response = FtmsResponse.parse(bytes);
    if (response == null) return;
    if (response.opCode == Ftms.spinDownOpCode) {
      _updateSpinDown((state) => state.onResponse(response));
      return;
    }
    if (response.result == FtmsResult.success) return;
    debugPrint('AIronQuads: FTMS ${response.opCode} → ${response.result}');
    // Steuerung verloren (andere App, Neustart des Trainers): neu anfordern statt ohne Widerstand weiterzufahren.
    if (response.result == FtmsResult.controlNotPermitted && response.opCode != Ftms.requestControl().first) {
      unawaited(_regainControl());
    }
  }

  /// Steuerung erneut anfordern und den letzten Befehl wiederholen (höchstens alle [regainAfter]).
  Future<void> _regainControl() async {
    final link = _trainer.link;
    final now = _clock();
    if (link == null || _trainer.state != TrainerLinkState.connected) return;
    if (_regainedAt case final at? when now.difference(at) < regainAfter) return;
    _regainedAt = now;
    try {
      await link.write(Ftms.service, Ftms.controlPoint, Ftms.requestControl());
      await link.write(Ftms.service, Ftms.controlPoint, Ftms.startOrResume());
    } catch (error) {
      debugPrint('AIronQuads: Steuerung nicht zurück: $error');
      return;
    }
    if (_lastCommand case final command?) await apply(command);
  }

  void _onTrainerZwift(List<int> bytes) {
    if (ZwiftProtocol.parse(bytes) case final ZwiftRidingData data) {
      if (!_hubActive) {
        _hubActive = true;
        _changed();
        // Bis eben ging der Gang als Steigung über FTMS; jetzt die Übersetzung an die Schaltung.
        if (_lastCommand case final SetTrainerGear command) unawaited(apply(command));
      }
      // FTMS bleibt die Quelle; ohne FTMS-Daten liefert die Schaltung die Werte.
      if (_trainer.link?.hasService(Ftms.service) ?? false) return;
      _power = data.power ?? _power;
      _cadence = data.cadence?.toDouble() ?? _cadence;
      _speedKmh = data.speedKmh ?? _speedKmh;
      _heartRate = data.heartRate ?? _heartRate;
      _touch();
    }
  }

  void _onControllerMessage(_Slot slot, List<int> bytes) {
    if (ZwiftProtocol.parse(bytes) case ZwiftButtons(:final pressed)) {
      final keys = slot.keys;
      final update = keys.update(pressed, _clock());
      update.actions.forEach(_actions.add);
      // Taste mit langer Belegung: nach der Haltezeit nachsehen, ob sie noch gedrückt ist.
      slot.holdTimers.removeWhere((timer) => !timer.isActive);
      for (final (:button, :press) in update.holding) {
        slot.holdTimers.add(
          Timer(longPress, () {
            if (_disposed) return;
            if (keys.held(button, press) case final action?) _actions.add(action);
          }),
        );
      }
      if (update.pressed.isEmpty) return;
      slot.lastKeyAt = _clock();
      update.pressed.forEach(_presses.add);
      _changed();
    }
  }

  void _touch() {
    _readingAt = _clock();
    _staleTimer?.cancel();
    _staleTimer = Timer(staleAfter + const Duration(milliseconds: 100), _changed);
    _changed();
  }

  void _fail(Object error) {
    debugPrint('AIronQuads: $error');
    _problem = TrainerProblem.failed;
    _changed();
  }

  Future<void> _close(_Slot slot) async {
    slot.generation += 1;
    slot.retryTimer?.cancel();
    slot.retryTimer = null;
    slot.keepAliveTimer?.cancel();
    slot.keepAliveTimer = null;
    for (final subscription in slot.subscriptions) {
      unawaited(subscription.cancel());
    }
    slot.subscriptions.clear();
    final link = slot.link;
    slot.link = null;
    slot.zwiftService = null;
    for (final timer in slot.holdTimers) {
      timer.cancel();
    }
    slot.holdTimers.clear();
    if (slot.role == TrainerDeviceRole.trainer) {
      _hubActive = false;
      _readingAt = null;
      _staleTimer?.cancel();
      _spinDownTimer?.cancel();
      _updateSpinDown((state) => state.fail(SpinDownFailure.disconnected));
    }
    if (link != null) {
      try {
        await link.close();
      } catch (_) {
        // Bereits getrennt.
      }
    }
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _scanTimer?.cancel();
    _staleTimer?.cancel();
    _spinDownTimer?.cancel();
    unawaited(_scanResults?.cancel());
    unawaited(_availability?.cancel());
    if (_scanning) unawaited(_transport?.stopScan().catchError((_) {}));
    for (final slot in _slots) {
      unawaited(_close(slot));
    }
    unawaited(_actions.close());
    unawaited(_presses.close());
    super.dispose();
  }
}

/// Zustand einer Verbindung (Trainer oder Controller); [key] ist der Einstellungsschlüssel der Kopplung.
class _Slot {
  _Slot(this.role, this.key);

  final TrainerDeviceRole role;
  final String key;
  var keys = ControllerKeys();

  /// Zeitgeber für lang gehaltene Tasten; enden mit der Verbindung.
  final holdTimers = <Timer>[];
  DateTime? lastKeyAt;
  TrainerLinkState state = TrainerLinkState.disconnected;
  TrainerLink? link;

  /// Dienst der Zwift-Kennlinien des verbundenen Geräts ([ZwiftProtocol.serviceOf]).
  String? zwiftService;
  final subscriptions = <StreamSubscription<Object?>>[];
  Timer? retryTimer;

  /// Zeitgeber für den nächsten kurzen Neustart einer linken Hälfte ([TrainerDevices._armKeepAlive]).
  Timer? keepAliveTimer;
  int attempt = 0;
  int generation = 0;
}
