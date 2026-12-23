import 'package:coach_core/coach_core.dart';

import '../../services/heart_rate/heart_rate_monitor.dart';
import 'gym_controller.dart';

/// Pause nach Puls (Verbesserung 22): Ist die Option an und kommt Puls vom Pulssender, endet die laufende Satzpause,
/// sobald der Puls unter der Schwelle liegt ([HeartRateRestWatch]). Die eingestellte Zeit bleibt die Obergrenze; ohne
/// Puls gilt nur sie.
final class GymHeartRateRest {
  GymHeartRateRest({required this._gym, required this._monitor, required this._settings, required this._maxHeartRate}) {
    _monitor.addListener(_onMonitor);
  }

  final GymController _gym;
  final HeartRateMonitor _monitor;

  /// Aktuelle Gym-Einstellungen (nicht die Kopie im Controller: die gilt erst nach dem Öffnen des Gym-Reiters).
  final GymSettings Function() _settings;

  /// Maximale Herzfrequenz für die automatische Schwelle (`null` = unbekannt).
  final int? Function() _maxHeartRate;

  HeartRateRestWatch? _watch;

  /// Schwelle der laufenden Pause; `null` ohne Pause nach Puls.
  static int? thresholdFor(GymSettings settings, {int? maxHeartRate}) =>
      settings.usesHeartRate && settings.restByHeartRate
      ? HeartRateRestWatch.thresholdFor(own: settings.restReadyHeartRate, maxHeartRate: maxHeartRate)
      : null;

  void _onMonitor() {
    final end = _gym.restEndsAt;
    final threshold = thresholdFor(_settings(), maxHeartRate: _maxHeartRate());
    if (end == null || threshold == null) {
      _watch = null;
      return;
    }
    // Beginn der Pause bleibt beim Verlängern oder Verkürzen gleich (Ende und Länge ändern sich gemeinsam).
    final start = end.subtract(Duration(seconds: _gym.restSeconds));
    var watch = _watch;
    if (watch == null || watch.restStart != start || watch.threshold != threshold) {
      watch = _watch = HeartRateRestWatch(threshold: threshold, restStart: start);
    }
    final bpm = _monitor.beatsPerMinute;
    final at = _monitor.measuredAt;
    if (bpm == null || at == null) {
      watch.interrupt();
      return;
    }
    if (watch.add(bpm, at)) {
      _watch = null;
      _gym.restReady(now: at);
    }
  }

  void dispose() => _monitor.removeListener(_onMonitor);
}
