import '../analysis/activity_feed.dart';
import '../calendar/calendar_day.dart';
import '../garmin/daily_metrics.dart';
import '../garmin/garmin_activity.dart';
import '../garmin/strength_duplicates.dart';
import '../l10n/l10n.dart';
import '../profile/plan_adjustments.dart';
import '../util/german_format.dart';
import 'fitness_form.dart';

/// Summen einer Kalenderwoche.
final class WeeklyTotals {
  WeeklyTotals();

  int sessions = 0;
  double minutes = 0;
  double load = 0;
  double estimatedLoad = 0;
  Map<ActivitySport, double> kilometers = {};
  double? averageSleepHours;
  double? averageHRV;
  double? averageRestingHeartRate;

  bool get isLoadEstimated => estimatedLoad > load / 2;
}

/// Wochenbericht: was in der letzten Kalenderwoche passiert ist, im Vergleich zur Woche davor. Nur Zahlen aus
/// Garmin und der App; die Hinweise sind feste Regeln.
final class WeeklyReport {
  const WeeklyReport({
    required this.monday,
    required this.week,
    required this.previous,
    required this.fitnessChange,
    required this.highlights,
  });

  /// Montag der berichteten Woche.
  final CalendarDay monday;
  final WeeklyTotals week;
  final WeeklyTotals previous;
  final double? fitnessChange;
  final List<String> highlights;

  /// Bericht für die Woche vor der Woche, die [today] enthält.
  static WeeklyReport lastWeek({
    required List<GarminActivity> activities,
    required List<DailyMetrics> days,
    required List<CalendarDay> gymDays,
    required List<GymItem> gym,
    required CalendarDay today,
  }) {
    final thisMonday = PlanAdjustments.monday(today);
    final monday = thisMonday.adding(-7);
    final sunday = thisMonday.adding(-1);
    final gymLoads = FitnessForm.gymLoads(activities, gym, from: sunday.adding(-FitnessForm.historyDays), to: sunday);
    WeeklyTotals weekFrom(CalendarDay from) =>
        totals(activities: activities, days: days, gymDays: gymDays, gymLoads: gymLoads, from: from);
    final week = weekFrom(monday);
    final previous = weekFrom(monday.adding(-7));
    final form = FitnessForm.seriesUntil(activities, gym: gym, today: sunday);
    double? fitnessChange;
    if (FitnessForm.isReliable(form) && form.length > 7) {
      fitnessChange = ((form[form.length - 1].fitness - form[form.length - 8].fitness) * 10).roundToDouble() / 10;
    }
    return WeeklyReport(
      monday: monday,
      week: week,
      previous: previous,
      fitnessChange: fitnessChange,
      highlights: highlightsFor(week: week, previous: previous, fitnessChange: fitnessChange),
    );
  }

  /// Summen ab [from], ohne [to] über sieben Tage.
  static WeeklyTotals totals({
    required List<GarminActivity> activities,
    required List<DailyMetrics> days,
    required List<CalendarDay> gymDays,
    required Map<CalendarDay, double> gymLoads,
    required CalendarDay from,
    CalendarDay? to,
  }) {
    final monday = from;
    final end = to ?? monday.adding(6);
    final inWeek = StrengthDuplicates.removing(activities).where((activity) {
      final day = activity.day;
      return day != null && monday <= day && day <= end;
    }).toList();
    final totals = WeeklyTotals();
    final strengthDays = {
      for (final activity in inWeek)
        if (activity.sport == ActivitySport.strength) ?activity.day,
    };
    // Gym-Einheiten, die nicht schon als Krafttraining der Uhr zählen (ein Lauf am selben Tag ist etwas anderes).
    final extraGym = {
      for (final day in gymDays)
        if (monday <= day && day <= end && !strengthDays.contains(day)) day,
    };
    totals.sessions = inWeek.length + extraGym.length;
    totals.minutes = (inWeek.fold(0.0, (sum, activity) => sum + (activity.durationSeconds ?? 0)) / 60).roundToDouble();
    final gymLoad = [
      for (final MapEntry(key: day, :value) in gymLoads.entries)
        if (monday <= day && day <= end) value,
    ].fold(0.0, (sum, value) => sum + value);
    totals.load = inWeek
        .fold(gymLoad, (sum, activity) => sum + FitnessForm.countedLoad(activity).value)
        .roundToDouble();
    totals.estimatedLoad = inWeek
        .map(FitnessForm.countedLoad)
        .where((load) => load.estimated)
        .fold(gymLoad, (sum, load) => sum + load.value);
    for (final activity in inWeek) {
      if (activity.sport == ActivitySport.other || activity.sport == ActivitySport.strength) continue;
      totals.kilometers[activity.sport] =
          (totals.kilometers[activity.sport] ?? 0) + (activity.distanceMeters ?? 0) / 1000;
    }
    totals.kilometers = {
      for (final MapEntry(:key, :value) in totals.kilometers.entries) key: (value * 10).roundToDouble() / 10,
    };
    final metrics = days.where((metric) => monday <= metric.day && metric.day <= end).toList();
    double? average(List<double> values) => values.isEmpty
        ? null
        : (values.fold(0.0, (sum, value) => sum + value) / values.length * 10).roundToDouble() / 10;
    totals.averageSleepHours = average([
      for (final metric in metrics)
        if (metric.sleepSeconds case final seconds?) seconds / 3600,
    ]);
    totals.averageHRV = average([for (final metric in metrics) ?metric.hrvLastNightAverage]);
    totals.averageRestingHeartRate = average([for (final metric in metrics) ?metric.restingHeartRate]);
    return totals;
  }

  static List<String> highlightsFor({
    required WeeklyTotals week,
    required WeeklyTotals previous,
    required double? fitnessChange,
  }) {
    final lines = <String>[];
    if (week.sessions == 0) {
      lines.add(tr('Keine Einheit aufgezeichnet. Eine kurze lockere Einheit hilft, wieder reinzukommen.'));
    } else if (previous.minutes > 0) {
      final change = (week.minutes / previous.minutes - 1) * 100;
      if (change > 30) {
        lines.add(
          tr('Deutlich mehr Trainingszeit als in der Vorwoche (+{0} %). Achte diese Woche auf Erholung.', [
            change.round(),
          ]),
        );
      } else if (change < -30) {
        lines.add(tr('Deutlich weniger Trainingszeit als in der Vorwoche ({0} %).', [change.round()]));
      }
    }
    if (fitnessChange != null) {
      if (fitnessChange > 0.5) {
        lines.add(tr('Deine Fitness ist gestiegen (+{0}).', [GermanFormat.number(fitnessChange)]));
      } else if (fitnessChange < -0.5) {
        lines.add(tr('Deine Fitness ist leicht gesunken ({0}).', [GermanFormat.number(fitnessChange)]));
      }
    }
    final sleep = week.averageSleepHours;
    if (sleep != null && sleep < 7) {
      lines.add(
        tr('Im Schnitt {0} Stunden Schlaf – Erwachsene brauchen regelmäßig mindestens 7.', [
          GermanFormat.number(sleep),
        ]),
      );
    }
    final pulse = week.averageRestingHeartRate;
    final before = previous.averageRestingHeartRate;
    if (pulse != null && before != null && pulse - before >= 3) {
      lines.add(
        tr(
          'Der Ruhepuls lag im Schnitt {0} Schläge höher als in der Vorwoche – ein '
          'Hinweis auf Belastung, Stress oder einen Infekt.',
          [GermanFormat.number(pulse - before)],
        ),
      );
    }
    return lines;
  }
}
