/// Zone-2-Modus für AIronQuads (Wunsch vom 15.12.2026): einfach eine bestimmte Zeit, Strecke oder Distanz locker in
/// der Grundlagenzone fahren. Der Trainer hält im ERG die Zone-2-Watt aus der FTP; ist ein Pulssender gekoppelt, führt
/// die App die Watt im Pulsbereich der Zone 2 nach (wie bei Pulszonen-Workouts). So bleibt die Einheit auch bei
/// Ermüdung oder Herz-Kreislauf-Drift in der Zone – „in Abhängigkeit von den aktuellen Daten“.
library;

import '../coach/live_heart_rate.dart';
import '../endurance/endurance_plan.dart';
import '../endurance/training_load.dart';
import '../garmin/garmin_workout.dart';
import '../l10n/l10n.dart';
import 'trainer_workout.dart';

abstract final class Zone2 {
  /// Grundlagenzone (Coggan Zone 2): 56–75 % FTP, wie [EnduranceZones.bikePower].
  static const zone = IntensityZone.endurance;

  /// Pulszone 2 nach % HFmax (wie auf der Uhr und in Pulszonen-Workouts).
  static const heartRateZoneNumber = 2;

  /// Startwert, bevor der Puls nachführt: Mitte der Grundlagenzone (dieselben 65 % wie eine Pulszonen-2-Vorgabe in
  /// `CustomWorkout`).
  static const powerFraction = 0.65;

  /// Offenes Ziel (nach Kilometern oder Strecke): Das Segment ist lang genug, dass der Trainer die ganze Fahrt über die
  /// Watt hält; beendet wird nach der gewählten Distanz bzw. am Ende der Strecke.
  static const openSeconds = 24 * 60 * 60;

  /// Watt-Spanne der Zone 2 aus der FTP (gerundet).
  static (int low, int high) powerBand(int ftp) {
    final (low, high) = EnduranceZones.bikePower[zone]!;
    return ((ftp * low).round(), (ftp * high).round());
  }

  /// Zielleistung im ERG, bevor der Puls nachführt.
  static int targetWatts(int ftp) => (ftp * powerFraction).round();

  /// Pulsbereich der Zone 2 in bpm, falls die maximale Herzfrequenz bekannt ist.
  static ({int low, int high})? heartRateRange(int? maxHeartRate) =>
      maxHeartRate == null || maxHeartRate <= 0 ? null : LiveHeartRateZone.range(heartRateZoneNumber, maxHeartRate);

  /// Ein-Segment-Einheit für eine Zone-2-Fahrt: [minutes] für eine feste Dauer, sonst offen (die Grenze der Fahrt
  /// beendet sie). Mit [maxHeartRate] bekommt das Segment den Pulsbereich, sodass die Watt im ERG dem Puls folgen.
  static TrainerWorkout workout({required int ftp, int? minutes, int? maxHeartRate}) => TrainerWorkout(
    title: tr('Zone 2 · Grundlage'),
    segments: [
      TrainerSegment(
        seconds: minutes != null && minutes > 0 ? minutes * 60 : openSeconds,
        startWatts: targetWatts(ftp),
        kind: WorkoutStepKind.interval,
        label: tr('Grundlagenausdauer'),
        target: tr('Zone 2'),
        heartRate: heartRateRange(maxHeartRate),
      ),
    ],
  );
}
