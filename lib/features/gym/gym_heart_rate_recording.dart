import 'dart:async';

import 'package:coach_core/coach_core.dart';

import '../../data/settings/settings_store.dart';
import '../../services/heart_rate/heart_rate_monitor.dart';
import 'gym_controller.dart';

/// Zeichnet während einer Gym-Einheit den Puls des gekoppelten Pulssenders auf (Verbesserung 20).
///
/// Solange eine Einheit offen ist und ein Sender gekoppelt ist, hält die Aufzeichnung die Verbindung – auch wenn die
/// Live-Einheit gerade nicht angezeigt wird. Der Zwischenstand liegt alle [saveEvery] auf dem Gerät
/// ([SettingsKeys.heartRateRecording]), damit nach einem Neustart der App nichts fehlt.
final class GymHeartRateRecording {
  GymHeartRateRecording({
    required this._gym,
    required this._monitor,
    required this._store,
    required this._enabled,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now {
    _restore();
    _sync();
    _gym.addListener(_sync);
    _monitor.addListener(_onMonitor);
  }

  static const key = SettingsKeys.heartRateRecording;

  /// Abstand, in dem der Zwischenstand gesichert wird.
  static const saveEvery = Duration(seconds: 30);

  final GymController _gym;
  final HeartRateMonitor _monitor;
  final SettingsStore _store;

  /// Puls in der Einheit gewünscht (Gym-Einstellungen).
  final bool Function() _enabled;
  final DateTime Function() _clock;

  HeartRateRecorder? _recorder;
  bool _acquired = false;
  DateTime? _lastMeasuredAt;
  DateTime? _savedAt;
  bool _disposed = false;

  /// Läuft gerade eine Aufzeichnung (für Tests und Anzeige).
  HeartRateRecorder? get recorder => _recorder;

  /// Puls der Einheit beim Beenden; `null` ohne Aufzeichnung oder mit weniger als einer Minute Messung.
  HeartRateSummary? summary(GymSession session, {int? maxHeartRate}) {
    final recorder = _recorder;
    if (recorder == null || recorder.sessionId != session.id) return null;
    return recorder.summary(maxHeartRate: maxHeartRate);
  }

  /// Längste Wartezeit auf die maximale Herzfrequenz beim Beenden; danach wird ohne Zonen gespeichert.
  static const maxHeartRateWait = Duration(seconds: 3);

  /// Für [GymController.heartRateFor]: Zusammenfassung mit den Zonen zur maximalen Herzfrequenz aus [maxHeartRate].
  Future<HeartRateSummary?> finish(GymSession session, Future<int?> Function() maxHeartRate) async {
    if (summary(session) == null) return null;
    final max = await maxHeartRate().timeout(maxHeartRateWait, onTimeout: () => null).catchError((Object _) => null);
    return summary(session, maxHeartRate: max);
  }

  /// Zwischenstand der offenen Einheit übernehmen; einen fremden (Einheit inzwischen beendet oder verworfen) löschen.
  void _restore() {
    final raw = _store.json(key);
    if (raw == null) return;
    final stored = HeartRateRecorder.fromJson(raw);
    if (stored != null && stored.sessionId == _gym.active?.id) {
      _recorder = stored;
    } else {
      unawaited(_store.setJson(key, null));
    }
  }

  /// Nach geänderter Einstellung: Verbindung aufnehmen oder lösen.
  void settingsChanged() => _sync();

  void _sync() {
    if (_disposed) return;
    final active = _gym.active;
    if (active == null) {
      if (_recorder != null) {
        _recorder = null;
        _lastMeasuredAt = null;
        _savedAt = null;
        unawaited(_store.setJson(key, null));
      }
    } else if (_recorder?.sessionId != active.id) {
      _recorder = HeartRateRecorder(sessionId: active.id, start: active.start);
      _lastMeasuredAt = null;
      _savedAt = null;
    }
    final wants = active != null && _enabled() && _monitor.paired != null;
    if (wants && !_acquired) {
      _acquired = true;
      _monitor.acquire();
    } else if (!wants && _acquired) {
      _acquired = false;
      _monitor.release();
    }
  }

  void _onMonitor() {
    if (_disposed) return;
    // Sender gekoppelt oder vergessen, während die Einheit läuft.
    _sync();
    final recorder = _recorder;
    if (recorder == null || !_acquired) return;
    final now = _clock();
    final bpm = _monitor.beatsPerMinute;
    final at = _monitor.measuredAt;
    if (bpm == null || at == null) {
      if (recorder.isMeasuring) {
        recorder.pause(now);
        _save(now);
      }
      return;
    }
    if (at == _lastMeasuredAt) return;
    _lastMeasuredAt = at;
    recorder.add(bpm, at);
    final saved = _savedAt;
    if (saved == null || now.difference(saved) >= saveEvery) _save(now);
  }

  void _save(DateTime now) {
    _savedAt = now;
    unawaited(_store.setJson(key, _recorder?.toJson()));
  }

  void dispose() {
    _disposed = true;
    _gym.removeListener(_sync);
    _monitor.removeListener(_onMonitor);
    if (_acquired) {
      _acquired = false;
      _monitor.release();
    }
  }
}
