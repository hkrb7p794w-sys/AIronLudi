/// Automatische Pause in AIronQuads (Entscheidung vom 14.12.2026): Die Zeit läuft erst mit dem ersten Tritt und hält
/// an, wenn der Fahrer nicht mehr tritt und das virtuelle Rad steht – bergab rollt es also weiter wie draußen. In einer
/// Einheit ohne Strecke ist die Uhr die der Einheit: Dort genügt es, nicht zu treten (Ausrollen gibt es nicht).
library;

abstract final class AutoPause {
  /// So viele Sekunden in Folge ohne Treten (und im Stand), dann hält die Fahrt an.
  static const seconds = 3;

  /// Darunter (m/s) steht das virtuelle Rad.
  static const standstill = 1.0;

  /// Ab dieser Leistung (W) bzw. Trittfrequenz (U/min) tritt der Fahrer. Etwas Abstand zu null, weil manche Trainer
  /// beim Auslaufen des Schwungrads noch kleine Werte melden.
  static const minWatts = 10;
  static const minCadence = 10.0;

  /// Der Fahrer tritt.
  static bool pedaling({int? power, double? cadence}) => (power ?? 0) >= minWatts || (cadence ?? 0) >= minCadence;

  /// Diese Sekunde zählt zur Pause: kein Treten und – außer in einer Einheit ohne Strecke ([workoutClock]) – Stillstand
  /// bei [speed] (m/s).
  static bool idle({int? power, double? cadence, required double speed, required bool workoutClock}) =>
      !pedaling(power: power, cadence: cadence) && (workoutClock || speed < standstill);
}
