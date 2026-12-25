/// Rad-Leistungskurve (Funktionswunsch vom 22.12.2026): beste Durchschnittsleistung über 5 Sekunden bis 60 Minuten.
library;

import 'dart:math' as math;

import '../calendar/calendar_day.dart';
import '../fit/fit_decoder.dart';
import '../garmin/garmin_activity.dart';
import '../l10n/l10n.dart';
import '../trainer/ride_summary.dart';
import 'activity_report.dart';

/// Bestwert einer Dauer und die Fahrt, aus der er stammt.
typedef PowerBest = ({int watts, int activityID, CalendarDay day, String? name});

abstract final class PowerCurve {
  /// Ausgewertete Dauern in Sekunden.
  static const durations = [5, 15, 30, 60, 120, 300, 600, 1200, 1800, 3600];

  /// Mehr Watt schafft niemand über eine Sekunde; solche Werte sind Messfehler.
  static const maxWatts = 2500;

  /// Bis zu dieser Lücke gilt der letzte Wert weiter (die Uhr zeichnet nicht jede Sekunde auf), danach ist es Pause.
  static const maxGapSeconds = 10;

  /// Bestwerte einer Fahrt je Dauer; leer ohne Leistung.
  static Map<int, int> bests(List<FitRecord> records) {
    final watts = perSecond(records);
    return {
      for (final seconds in durations)
        if (RideSummary.bestAverage(watts, seconds) case final best? when best >= 1) seconds: best.round(),
    };
  }

  /// Watt je Sekunde; Pausen zählen als 0 W, höchstens so lange wie die längste Dauer.
  static List<int> perSecond(List<FitRecord> records) {
    if (!records.any((record) => record.power != null)) return const [];
    final result = <int>[];
    for (var index = 0; index < records.length; index++) {
      final power = records[index].power?.round() ?? 0;
      final value = power < 0 || power > maxWatts ? 0 : power;
      final next = index + 1 < records.length ? records[index + 1].timestamp : records[index].timestamp + 1;
      final gap = (next - records[index].timestamp).round();
      if (gap <= 0) continue;
      if (gap <= maxGapSeconds) {
        result.addAll(List.filled(gap, value));
      } else {
        result
          ..add(value)
          ..addAll(List.filled(math.min(gap - 1, durations.last), 0));
      }
    }
    return result;
  }

  /// Bestwerte über alle Fahrten ab [since].
  static Map<int, PowerBest> curve(Iterable<ActivityReport> reports, {CalendarDay? since}) {
    final result = <int, PowerBest>{};
    for (final report in reports) {
      if (report.sport != ActivitySport.bike || (since != null && report.day < since)) continue;
      for (final MapEntry(key: seconds, value: watts) in (report.powerBests ?? const <int, int>{}).entries) {
        final known = result[seconds];
        // Bei gleichen Watt gilt die jüngere Fahrt.
        if (known != null && (known.watts > watts || (known.watts == watts && known.day >= report.day))) continue;
        result[seconds] = (watts: watts, activityID: report.id, day: report.day, name: report.name);
      }
    }
    return {for (final seconds in durations) seconds: ?result[seconds]};
  }

  /// Fahrten, deren Leistung noch auszuwerten ist (jüngste zuerst).
  static List<GarminActivity> pending(
    List<GarminActivity> activities, {
    required Map<int, ActivityReport> reports,
    required CalendarDay since,
  }) => [
    for (final activity in activities.reversed)
      if (activity.sport == ActivitySport.bike &&
          (activity.averagePower ?? 0) > 0 &&
          activity.day != null &&
          activity.day! >= since &&
          reports[activity.id]?.powerBests == null)
        activity,
  ];

  static String label(int seconds) => seconds < 60 ? '$seconds s' : tr('{0} min', [seconds ~/ 60]);
}
