import 'dart:async';
import 'dart:math' as math;

import 'package:coach_core/coach_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../data/settings/settings_store.dart';
import 'heart_rate_transport.dart';

/// Verbindung zum Pulssender.
enum HeartRateLinkState { disconnected, connecting, connected, reconnecting }

/// Warum gerade kein Puls kommt (jeweils mit eigenem Text und Ausweg in der Oberfläche).
enum HeartRateProblem {
  /// Telefon ohne Bluetooth LE oder Plattform ohne Bibliothek (Tests).
  unsupported,
  bluetoothOff,
  permissionDenied,

  /// Verbindung kam nicht zustande oder brach ab und ließ sich nicht wiederherstellen.
  unreachable,

  /// Gerät erreichbar, bietet aber keinen Puls an (Uhr ohne „Herzfrequenz übertragen“).
  notBroadcasting,

  /// Unerwarteter Fehler der Bibliothek.
  failed,
}

/// Live-Puls von einem Pulssender per Bluetooth (Verbesserung 15). Verbunden wird nur, solange eine Ansicht den Puls
/// braucht ([acquire]/[release]: Live-Einheit, Einstellungsseite) – das schont den Akku von Telefon und Sender. Bricht
/// die Verbindung ab, versucht der Monitor es dreimal wieder (nach 2, 5 und 10 s).
class HeartRateMonitor extends ChangeNotifier {
  HeartRateMonitor({
    required this._transport,
    required this._store,
    DateTime Function()? clock,
    this.retryDelays = const [Duration(seconds: 2), Duration(seconds: 5), Duration(seconds: 10)],
    this.scanDuration = const Duration(seconds: 15),
    this.connectTimeout = const Duration(seconds: 15),
    this.silenceDelays = const [Duration(seconds: 10), Duration(seconds: 30)],
    this.closeTimeout = const Duration(seconds: 5),
  }) : _clock = clock ?? DateTime.now;

  final HeartRateTransport? _transport;
  final SettingsStore _store;
  final DateTime Function() _clock;
  final List<Duration> retryDelays;
  final Duration scanDuration;
  final Duration connectTimeout;
  final List<Duration> silenceDelays;
  final Duration closeTimeout;

  /// Ohne neue Messung gilt der letzte Wert nach dieser Zeit als veraltet (Sender senden etwa einmal pro Sekunde).
  static const staleAfter = Duration(seconds: 5);

  HeartRateLinkState _state = HeartRateLinkState.disconnected;
  HeartRateProblem? _problem;
  bool _scanning = false;
  bool _scanned = false;
  final _found = <String, FoundHeartRateSensor>{};
  HeartRateMeasurement? _latest;
  DateTime? _latestAt;

  HeartRateLink? _link;
  StreamSubscription<List<int>>? _values;
  StreamSubscription<bool>? _connection;
  StreamSubscription<FoundHeartRateSensor>? _scanResults;
  StreamSubscription<BleAvailability>? _availability;
  Timer? _scanTimer;
  Timer? _retryTimer;
  Timer? _staleTimer;
  Timer? _silenceTimer;
  Future<void>? _closing;
  int _attempt = 0;
  int _silentReconnects = 0;
  int _generation = 0;
  int _users = 0;
  bool _disposed = false;

  HeartRateLinkState get state => _state;
  HeartRateProblem? get problem => _problem;
  bool get isScanning => _scanning;

  bool get isConnecting => switch (_state) {
    HeartRateLinkState.connecting => true,
    HeartRateLinkState.reconnecting => !(_retryTimer?.isActive ?? false),
    HeartRateLinkState.connected || HeartRateLinkState.disconnected => false,
  };

  /// Es wurde mindestens einmal gesucht (für „nichts gefunden“).
  bool get hasScanned => _scanned;

  /// Gefundene Sender: erst die mit Puls, darin die stärksten zuerst.
  List<FoundHeartRateSensor> get found => _found.values.toList()
    ..sort((a, b) {
      if (a.sendsHeartRate != b.sendsHeartRate) return a.sendsHeartRate ? -1 : 1;
      return (b.rssi ?? -999).compareTo(a.rssi ?? -999);
    });

  PairedHeartRateSensor? get paired => PairedHeartRateSensor.fromJson(_store.json(SettingsKeys.heartRateSensor));

  bool get isGarminWatch => GarminWatch.isWatchName(paired?.name);

  /// Aktueller Puls; `null` ohne Verbindung, ohne frische Messung oder ohne Hautkontakt.
  int? get beatsPerMinute {
    final latest = _latest;
    if (_state != HeartRateLinkState.connected || latest == null || !_isFresh || !_isUsable(latest)) return null;
    return latest.beatsPerMinute;
  }

  /// Empfangszeit des Werts in [beatsPerMinute]; `null`, wenn es keinen gültigen gibt. Unterscheidet einen neuen Wert
  /// vom gleichen Wert in einer anderen Benachrichtigung (Verbindungsstatus).
  DateTime? get measuredAt => beatsPerMinute == null ? null : _latestAt;

  /// RR-Intervalle (ms) der Messung in [beatsPerMinute] – für die HRV-Messung (Verbesserung 23); leer ohne gültigen
  /// Puls oder wenn der Sender keine liefert. Je Benachrichtigung neu, erkennbar an [measuredAt].
  List<double> get rrIntervals => beatsPerMinute == null ? const [] : _latest!.rrIntervalsMilliseconds;

  /// Verbunden, aber der Sender meldet keinen Hautkontakt oder keinen Schlag (Gurt nicht angelegt).
  bool get waitsForContact =>
      _state == HeartRateLinkState.connected && (_latest == null || !_isFresh || !_isUsable(_latest!));

  bool get measuresWithoutPulse {
    final latest = _latest;
    return _state == HeartRateLinkState.connected && latest != null && !_isUsable(latest);
  }

  bool _isUsable(HeartRateMeasurement measurement) => measurement.isUsableFrom(paired?.name);

  bool get _isFresh {
    final at = _latestAt;
    return at != null && _clock().difference(at) <= staleAfter;
  }

  /// Eine Ansicht braucht den Puls: gekoppelten Sender verbinden (falls nicht schon verbunden).
  void acquire() {
    _users += 1;
    if (_users > 1) return;
    unawaited(connectPaired());
    _watchSilence();
  }

  /// Ansicht geschlossen; braucht keine mehr den Puls, wird getrennt.
  void release() {
    if (_users == 0) return;
    _users -= 1;
    if (_users == 0) unawaited(_disconnectUntilNeeded());
  }

  Future<void> _disconnectUntilNeeded() async {
    await disconnect();
    if (_users > 0 && !_disposed) await connectPaired();
  }

  /// Sucht [scanDuration] lang nach Sendern mit dem Dienst „Heart Rate“.
  Future<void> scan() async {
    if (_scanning || !await _ready()) return;
    final transport = _transport!;
    _found.clear();
    _scanning = true;
    _scanned = true;
    _changed();
    _scanResults = transport.scanResults.listen(_addFound);
    try {
      await transport.startScan();
      _scanTimer = Timer(scanDuration, () => unawaited(stopScan()));
    } catch (error) {
      await stopScan();
      _fail(error);
      return;
    }
    // Eine Uhr, die schon mit dem Telefon verbunden ist (Garmin Connect), taucht in der Suche oft nicht auf.
    try {
      (await transport.connectedSensors()).forEach(_addFound);
    } catch (error) {
      debugPrint('Verbundene Pulssender: $error');
    }
  }

  void _addFound(FoundHeartRateSensor sensor) {
    _found[sensor.id] = _found[sensor.id]?.merge(sensor) ?? sensor;
    _changed();
  }

  Future<void> stopScan() async {
    _scanTimer?.cancel();
    _scanTimer = null;
    if (!_scanning) return;
    _scanning = false;
    // Nicht auf das Abmelden warten: es endet ohnehin sofort, und so bleibt der Zustand sofort stimmig.
    unawaited(_scanResults?.cancel());
    _scanResults = null;
    try {
      await _transport?.stopScan();
    } catch (_) {
      // Suche endet ohnehin; ein Fehler beim Stoppen ändert nichts für den Nutzer.
    }
    _changed();
  }

  /// Koppelt den gewählten Sender (merkt ihn sich auf diesem Telefon) und verbindet.
  Future<void> connect(FoundHeartRateSensor sensor) async {
    await stopScan();
    final name = sensor.name?.trim();
    // Der Wert gilt sofort (Speicher im Arbeitsspeicher); das Schreiben in die Datenbank läuft nebenher.
    unawaited(
      _store.setJson(
        SettingsKeys.heartRateSensor,
        PairedHeartRateSensor(
          id: sensor.id,
          name: name == null || name.isEmpty ? PairedHeartRateSensor.unnamed : name,
        ).toJson(),
      ),
    );
    _attempt = 0;
    _silentReconnects = 0;
    await _open(sensor.id);
  }

  /// Verbindet den gekoppelten Sender, falls einer gekoppelt und noch keine Verbindung offen ist.
  Future<void> connectPaired() async {
    final sensor = paired;
    if (sensor == null || _state != HeartRateLinkState.disconnected) return;
    _attempt = 0;
    await _open(sensor.id);
  }

  Future<void> reconnectPaired() async {
    final sensor = paired;
    if (sensor == null || isConnecting) return;
    _attempt = 0;
    await _open(sensor.id, retry: true);
  }

  /// Trennt, ohne den Sender zu vergessen.
  Future<void> disconnect() async {
    _generation += 1;
    _retryTimer?.cancel();
    _retryTimer = null;
    _attempt = 0;
    _silentReconnects = 0;
    final closed = _closeLink();
    _state = HeartRateLinkState.disconnected;
    _problem = null;
    scheduleMicrotask(_changed);
    await closed;
  }

  /// Trennt und vergisst den gekoppelten Sender.
  Future<void> forget() async {
    unawaited(_store.remove(SettingsKeys.heartRateSensor));
    await disconnect();
  }

  /// Berechtigung und Bluetooth prüfen; setzt sonst [problem].
  Future<bool> _ready() async {
    final transport = _transport;
    if (transport == null) return _setProblem(HeartRateProblem.unsupported);
    try {
      if (!await transport.requestPermissions()) return _setProblem(HeartRateProblem.permissionDenied);
      final availability = await transport.availability();
      switch (availability) {
        case BleAvailability.unsupported:
          return _setProblem(HeartRateProblem.unsupported);
        case BleAvailability.unauthorized:
          return _setProblem(HeartRateProblem.permissionDenied);
        case BleAvailability.poweredOff:
          _watchAvailability();
          return _setProblem(HeartRateProblem.bluetoothOff);
        case BleAvailability.poweredOn || BleAvailability.unknown:
          _watchAvailability();
          if (!_isLinkProblem) _problem = null;
          return true;
      }
    } on MissingPluginException {
      return _setProblem(HeartRateProblem.unsupported);
    } catch (error) {
      _fail(error);
      return false;
    }
  }

  bool _setProblem(HeartRateProblem problem) {
    _problem = problem;
    _changed();
    return false;
  }

  /// Bluetooth aus- und wieder eingeschaltet: Verbindung beenden bzw. wieder aufnehmen.
  void _watchAvailability() {
    if (_availability != null || _disposed) return;
    _availability = _transport!.availabilityChanges.listen((availability) {
      if (availability == BleAvailability.poweredOff) {
        _generation += 1;
        _retryTimer?.cancel();
        _silentReconnects = 0;
        unawaited(_closeLink());
        _state = HeartRateLinkState.disconnected;
        _problem = HeartRateProblem.bluetoothOff;
        _changed();
      } else if (availability == BleAvailability.poweredOn && _problem == HeartRateProblem.bluetoothOff) {
        _problem = null;
        _changed();
        if (_users > 0) unawaited(connectPaired());
      }
    }, onError: (_) {});
  }

  Future<void> _open(String id, {bool retry = false}) async {
    final generation = ++_generation;
    _retryTimer?.cancel();
    _silenceTimer?.cancel();
    final ready = await _ready();
    if (generation != _generation) return;
    final closed = _closeLink();
    if (!ready) {
      _state = HeartRateLinkState.disconnected;
      _changed();
      return;
    }
    _state = retry ? HeartRateLinkState.reconnecting : HeartRateLinkState.connecting;
    if (!retry) _problem = null;
    _changed();
    await closed;
    if (generation != _generation) return;
    try {
      final link = await _transport!.connect(id, timeout: connectTimeout);
      if (generation != _generation || _disposed) {
        await _close(link);
        return;
      }
      _link = link;
      _values = link.values.listen(_onValue, onError: (_) {});
      _connection = link.connection.listen((connected) {
        if (!connected && generation == _generation) _lost(id);
      }, onError: (_) {});
      _state = HeartRateLinkState.connected;
      _attempt = 0;
      if (_problem == HeartRateProblem.unreachable) _problem = null;
      _watchSilence();
      _changed();
    } catch (error) {
      if (generation == _generation) _lost(id, missingService: error is HeartRateServiceMissing);
    }
  }

  void _watchSilence() {
    _silenceTimer?.cancel();
    if (_users == 0 || _state != HeartRateLinkState.connected || silenceDelays.isEmpty) return;
    _silenceTimer = Timer(silenceDelays[math.min(_silentReconnects, silenceDelays.length - 1)], _reconnectSilentSensor);
  }

  void _reconnectSilentSensor() {
    final sensor = paired;
    if (sensor == null) return;
    _silentReconnects += 1;
    _problem = HeartRateProblem.notBroadcasting;
    _changed();
    unawaited(_open(sensor.id, retry: true));
  }

  bool get _isLinkProblem => _problem == HeartRateProblem.unreachable || _problem == HeartRateProblem.notBroadcasting;

  void _lost(String id, {bool missingService = false}) {
    final problem = missingService ? HeartRateProblem.notBroadcasting : HeartRateProblem.unreachable;
    unawaited(_closeLink());
    // Solange eine Ansicht den Puls braucht, immer weiter versuchen: erst schnell, dann im Abstand des letzten Versuchs.
    // Eine Uhr sendet den Puls oft erst, wenn „Herzfrequenz übertragen“ an ist – das kann nach dem Start der Fahrt sein
    // (Rückmeldung vom 19.12.2026).
    if (_users > 0 && retryDelays.isNotEmpty && _problem != HeartRateProblem.bluetoothOff) {
      if (missingService || _attempt >= retryDelays.length) _problem = problem;
      _state = HeartRateLinkState.reconnecting;
      final generation = _generation;
      _retryTimer = Timer(retryDelays[math.min(_attempt, retryDelays.length - 1)], () {
        if (generation == _generation) unawaited(_open(id, retry: true));
      });
      _attempt += 1;
    } else {
      _state = HeartRateLinkState.disconnected;
      _problem = _problem == HeartRateProblem.bluetoothOff ? _problem : problem;
      _attempt = 0;
    }
    _changed();
  }

  void _onValue(List<int> bytes) {
    final measurement = HeartRateMeasurement.parse(bytes);
    if (measurement == null) return;
    _latest = measurement;
    _latestAt = _clock();
    _silentReconnects = 0;
    if (_problem == HeartRateProblem.notBroadcasting) _problem = null;
    _watchSilence();
    // Kommt nichts mehr, verschwindet der Wert nach [staleAfter] von selbst.
    _staleTimer?.cancel();
    _staleTimer = Timer(staleAfter + const Duration(milliseconds: 100), _changed);
    _changed();
  }

  void _fail(Object error) {
    debugPrint('Pulssender: $error');
    _problem = HeartRateProblem.failed;
    _changed();
  }

  Future<void> _closeLink() async {
    final link = _link;
    _link = null;
    _staleTimer?.cancel();
    _silenceTimer?.cancel();
    unawaited(_values?.cancel());
    unawaited(_connection?.cancel());
    _values = null;
    _connection = null;
    _latest = null;
    _latestAt = null;
    await (link == null ? _closing : _close(link));
  }

  Future<void> _close(HeartRateLink link) {
    final closing = Future.wait([?_closing, _closeQuietly(link)]);
    _closing = closing;
    return closing.whenComplete(() {
      if (identical(_closing, closing)) _closing = null;
    });
  }

  Future<void> _closeQuietly(HeartRateLink link) async {
    try {
      await link.close().timeout(closeTimeout);
    } catch (_) {}
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _generation += 1;
    _scanTimer?.cancel();
    _retryTimer?.cancel();
    _staleTimer?.cancel();
    unawaited(_scanResults?.cancel());
    unawaited(_availability?.cancel());
    if (_scanning) unawaited(_transport?.stopScan().catchError((_) {}));
    unawaited(_closeLink());
    super.dispose();
  }
}
