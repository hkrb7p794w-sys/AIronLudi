/// Feste Watt für AIronQuads (Wunsch vom 21.12.2026): wie der ERG-Modus in Zwift eine feste Leistung fahren, die der
/// Trainer hält – gewählt nach Intensität (% FTP) oder direkt in Watt. Hoch- und Runterschalten am Controller hebt bzw.
/// senkt die Grenze um [PowerHold.steps] Watt. Gefahren wird nach Zeit, Kilometern, auf einer Strecke oder offen.
library;

import '../garmin/garmin_workout.dart';
import '../l10n/l10n.dart';
import 'power_zones.dart';
import 'trainer_workout.dart';

/// Vorschlag nach Intensität (Anteil der FTP).
final class PowerHoldLevel {
  const PowerHoldLevel(this._label, this.fraction);

  final String _label;
  String get label => PowerZones.zoneWord(_label);
  final double fraction;
}

abstract final class PowerHold {
  /// Intensitäten nach Coggan-Zonen (Mitte bzw. typischer Wert).
  static const levels = [
    PowerHoldLevel('Locker', 0.55),
    PowerHoldLevel('Grundlage', 0.65),
    PowerHoldLevel('Tempo', 0.82),
    PowerHoldLevel('Sweet Spot', 0.90),
    PowerHoldLevel('Schwelle', 1.0),
  ];

  /// Wählbare Schritte je Schaltvorgang.
  static const steps = [5, 10, 25];
  static const defaultStep = 10;

  static const minWatts = 50;
  static const maxWatts = 1500;

  /// Ohne Zeit (offen, nach km oder Strecke) hält das Segment einen ganzen Tag; beendet wird von Hand bzw. am Ziel.
  static const openSeconds = 24 * 60 * 60;

  /// Watt für eine Intensität, auf 5 W gerundet.
  static int wattsFor(int ftp, double fraction) => clamp(((ftp * fraction) / 5).round() * 5);

  static int clamp(int watts) => watts.clamp(minWatts, maxWatts);

  /// Schritt auf einen der erlaubten Werte setzen.
  static int step(int? watts) => steps.contains(watts) ? watts! : defaultStep;

  /// Anteil der FTP in Prozent (gerundet); `null` ohne FTP.
  static int? percentOfFtp(int watts, int? ftp) => ftp == null || ftp <= 0 ? null : (watts * 100 / ftp).round();

  /// Ein-Segment-Einheit mit fester Leistung: [minutes] für eine feste Dauer, sonst offen.
  static TrainerWorkout workout({required int watts, int? minutes}) => TrainerWorkout(
    title: tr('Feste Watt · {0} W', [clamp(watts)]),
    segments: [
      TrainerSegment(
        seconds: minutes != null && minutes > 0 ? minutes * 60 : openSeconds,
        startWatts: clamp(watts),
        kind: WorkoutStepKind.interval,
        label: tr('Feste Watt'),
      ),
    ],
  );
}
