import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/foundation.dart';

import '../../data/repositories/source_store.dart';
import '../../services/heart_rate/heart_rate_monitor.dart';

/// Ablauf der HRV-Messung am Morgen (Verbesserung 23): 60 s einpendeln, 60 s messen, Ergebnis speichern. Die
/// Verbindung zum Sender hält die Seite ([HeartRateMonitor.acquire]); der Controller liest nur die RR-Intervalle.
class HrvMeasurementController extends ChangeNotifier {
  HrvMeasurementController({
    required this._monitor,
    required this._store,
    DateTime Function()? clock,
    this.settle = const Duration(seconds: 60),
    this.measure = const Duration(seconds: 60),
  }) : _clock = clock ?? DateTime.now {
    _history = _store.hrvMeasurements;
  }

  final HeartRateMonitor _monitor;
  final SourceStore _store;
  final DateTime Function() _clock;
  final Duration settle;
  final Duration measure;

  late HrvMeasurementLog _history;
  HrvRecorder? _recorder;
  DateTime? _lastAt;
  Timer? _ticker;
  bool _disposed = false;

  HrvMeasurement? _result;
  HrvComparison? _comparison;
  HrvProblem? _problem;
  bool _saveFailed = false;

  /// Bisherige Messungen, die neueste zuletzt.
  List<HrvMeasurement> get history => _history.entries;

  bool get isRunning => _recorder != null;
  HrvMeasurement? get result => _result;
  HrvComparison? get comparison => _comparison;
  HrvProblem? get problem => _problem;

  /// Gemessen, aber nicht gespeichert (Datenbank nicht erreichbar).
  bool get saveFailed => _saveFailed;

  HrvPhase? get phase => _recorder?.phase(_clock());
  double get progress => _recorder?.progress(_clock()) ?? 0;
  Duration get remaining => _recorder?.remaining(_clock()) ?? settle + measure;

  /// Startet die Messung; ohne gültigen Puls (Gurt nicht angelegt) nicht.
  void start() {
    if (isRunning || _monitor.beatsPerMinute == null) return;
    _result = null;
    _comparison = null;
    _problem = null;
    _saveFailed = false;
    _lastAt = _monitor.measuredAt;
    _recorder = HrvRecorder(start: _clock(), settle: settle, measure: measure);
    _monitor.addListener(_onMonitor);
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
    notifyListeners();
  }

  /// Bricht ab, ohne zu speichern.
  void cancel() {
    if (!isRunning) return;
    _stop();
    notifyListeners();
  }

  void _onMonitor() {
    final recorder = _recorder;
    final at = _monitor.measuredAt;
    if (recorder == null || at == null || at == _lastAt) return;
    _lastAt = at;
    recorder.add(_monitor.rrIntervals, at: _clock());
  }

  void _tick() {
    final recorder = _recorder;
    if (recorder == null) return;
    if (recorder.phase(_clock()) == HrvPhase.done) {
      unawaited(_finish(recorder));
    } else {
      notifyListeners();
    }
  }

  Future<void> _finish(HrvRecorder recorder) async {
    _stop();
    final outcome = recorder.finish(at: recorder.end);
    _problem = outcome.problem;
    final measurement = outcome.measurement;
    if (measurement != null) {
      _result = measurement;
      _comparison = HrvComparison.of(measurement, _history.entries);
      _history = _history.adding(measurement);
    }
    notifyListeners();
    if (measurement != null) await _save(measurement);
  }

  /// Nach einem Fehler beim Speichern erneut versuchen.
  Future<void> retrySave() async {
    final measurement = _result;
    if (measurement == null || !_saveFailed) return;
    _saveFailed = false;
    notifyListeners();
    await _save(measurement);
  }

  Future<void> _save(HrvMeasurement measurement) async {
    try {
      await _store.addHrvMeasurement(measurement);
    } catch (_) {
      _saveFailed = true;
      if (!_disposed) notifyListeners();
    }
  }

  void _stop() {
    _ticker?.cancel();
    _ticker = null;
    _monitor.removeListener(_onMonitor);
    _recorder = null;
  }

  @override
  void dispose() {
    _disposed = true;
    _stop();
    super.dispose();
  }
}
