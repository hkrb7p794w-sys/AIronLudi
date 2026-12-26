import '../l10n/l10n.dart';
import '../trainer/ride_live.dart';
import '../units/units.dart';
import '../util/german_format.dart';
import 'track_cues.dart';
import 'track_recorder.dart';

/// Stand der Aufzeichnung für den Sperrbildschirm; nutzt die Live-Aktivität der Fahrt ([RideLiveState]).
abstract final class TrackLive {
  static RideLiveState? state(
    TrackRecorder recorder, {
    required DateTime now,
    double? goalProgress,
    String? navigation,
    String? step,
    int? heartRate,
    int? heartRateZone,
  }) {
    if (!recorder.isRunning) return null;
    final sport = recorder.sport;
    final elapsed = recorder.elapsed(now);
    final lap = recorder.currentLap(now);
    final average = recorder.averageSpeed(now);
    final unit = TrackFormat.paceUnit(sport);
    final name = TrackFormat.paceName(sport);
    LiveMetric metric(String caption, double? speed) =>
        (value: TrackFormat.pace(sport, speed), caption: '$caption $unit', spoken: '$caption $name');
    return RideLiveState(
      headline: '${TrackFormat.kilometers(recorder.distance)} ${Units.distanceUnit}',
      detail: recorder.signal(now) == TrackSignal.none && !recorder.isPaused
          ? tr('Kein GPS-Signal')
          : step ?? tr('Runde {0} · {1} km', [lap.number, GermanFormat.number((lap.meters / 10 + 1e-6).floor() / 100)]),
      next: navigation,
      elapsed: elapsed,
      paused: recorder.isPaused,
      heartRate: heartRate,
      heartRateZone: heartRate == null ? null : heartRateZone,
      startedAt: recorder.isPaused ? null : now.subtract(Duration(seconds: elapsed)),
      progress: goalProgress,
      symbol: sport.symbol,
      badge: sport.title,
      metrics: [
        metric(tr('Jetzt'), recorder.currentSpeed(now)),
        metric(tr('Schnitt'), average),
        if (recorder.laps.isNotEmpty) metric(tr('Runde'), lap.seconds < 10 ? null : lap.meters / lap.seconds),
      ],
    );
  }
}
