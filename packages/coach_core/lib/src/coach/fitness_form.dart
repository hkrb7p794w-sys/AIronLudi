import 'dart:math' as math;

import '../analysis/activity_feed.dart';
import '../calendar/calendar_day.dart';
import '../garmin/garmin_activity.dart';
import '../integration/data_provider.dart';
import '../integration/source_merge.dart';
import '../l10n/l10n.dart';
import '../profile/week_load.dart';

/// Ein Tageswert der Fitness-Kurve.
final class FormPoint {
  const FormPoint({
    required this.day,
    required this.load,
    required this.fitness,
    required this.fatigue,
    required this.form,
    this.estimated = 0,
  });

  final CalendarDay day;
  final double load;
  final double estimated;
  final double fitness;
  final double fatigue;

  /// Fitness minus Ermüdung am Morgen des Tages (vor der Belastung des Tages).
  final double form;

  String get id => day.iso;

  /// Form in % der Fitness; unabhängig davon, wie groß die Belastungswerte der Uhr sind.
  double? get formPercent => fitness > 1 ? form / fitness * 100 : null;
}

/// Einordnung der Form in % der Fitness. Die Grenzen sind Praxiswerte aus Trainingssoftware (intervals.icu), keine
/// Studienergebnisse.
enum FormZone {
  fresh('Erholt', 'Die Ermüdung ist deutlich unter deiner Fitness – gut für einen Wettkampf oder einen Test.'),
  neutral('Ausgeglichen', 'Belastung und Fitness halten sich die Waage.'),
  productive('Im Aufbau', 'Du trainierst mehr, als du gewohnt bist. So steigt die Fitness; plane Erholung ein.'),
  high(
    'Sehr hohe Belastung',
    'Die Ermüdung liegt weit über deiner Fitness. Achte besonders auf Schlaf, Erholungswerte und Ruhetage.',
  );

  const FormZone(this._label, this._explanation);

  final String _label;
  String get label => tr(_label);
  final String _explanation;
  String get explanation => tr(_explanation);
  String get estimatedLabel => this == high ? tr('Sehr hoch (geschätzt)') : tr('{0} (geschätzt)', [label]);

  static FormZone of(double percent) {
    if (percent > 5) return fresh;
    if (percent >= -10) return neutral;
    if (percent >= -30) return productive;
    return high;
  }
}

/// Impulse-Response-Modell von Banister (Übersicht: Clarke & Skiba 2013): Fitness ist der gleitende Mittelwert über 42
/// Tage, Ermüdung über 7 Tage, Form die Differenz. Die Kurven beschreiben den Verlauf; als Vorhersage von Verletzungen
/// taugen solche Verhältnisse nicht (Impellizzeri et al. 2020), daher warnt die App damit nicht; nur bei sehr negativer
/// Form rät die Tagesampel zu lockerem Training (`Recommendation.limitedByForm`).
abstract final class FitnessForm {
  static const fitnessDays = 42.0;
  static const fatigueDays = 7.0;

  /// Erst nach so vielen Tagen mit Daten ist die Fitness-Kurve eingeschwungen.
  static const warmUpDays = 42;

  static const historyDays = 180;

  static const gymGapDays = 42;

  /// Unter dieser Form (in % der Fitness, Zone „sehr hohe Belastung“) rät die Ampel zu lockerem Training. Praxiswert;
  /// nie zu einer Pause, denn als Vorhersage taugt die Kurve nicht.
  static const lockerBelowPercent = -30.0;
  static const reasonPrefix = 'Form ';

  /// Tageswerte von [start] bis [end]; Tage ohne Aktivität zählen mit Belastung 0.
  static List<FormPoint> series(
    List<GarminActivity> activities, {
    required List<GymItem> gym,
    required CalendarDay from,
    required CalendarDay to,
  }) {
    final loads = <CalendarDay, ({double value, double estimated})>{};
    void add(CalendarDay day, double value, {required bool estimated}) {
      final sum = loads[day] ?? (value: 0.0, estimated: 0.0);
      loads[day] = (value: sum.value + value, estimated: sum.estimated + (estimated ? value : 0));
    }

    for (final activity in activities) {
      final day = activity.day;
      final load = countedLoad(activity);
      if (day == null || load.value <= 0) continue;
      add(day, load.value, estimated: load.estimated);
    }
    gymLoads(activities, gym, from: from, to: to).forEach((day, value) => add(day, value, estimated: true));
    var fitness = 0.0;
    var fatigue = 0.0;
    final points = <FormPoint>[];
    double round(double value) => (value * 10).roundToDouble() / 10;
    for (var day = from; day <= to; day = day.adding(1)) {
      final (value: load, :estimated) = loads[day] ?? (value: 0.0, estimated: 0.0);
      final form = fitness - fatigue;
      fitness += (load - fitness) / fitnessDays;
      fatigue += (load - fatigue) / fatigueDays;
      points.add(
        FormPoint(
          day: day,
          load: load,
          estimated: estimated,
          fitness: round(fitness),
          fatigue: round(fatigue),
          form: round(form),
        ),
      );
    }
    return points;
  }

  /// Verlauf ab der ersten Aktivität mit Belastung (höchstens 180 Tage zurück) bis heute.
  static List<FormPoint> seriesUntil(
    List<GarminActivity> activities, {
    required List<GymItem> gym,
    required CalendarDay today,
  }) {
    final earliest = today.adding(-historyDays);
    final days = [
      for (final activity in activities)
        if (activity.day case final day? when day >= earliest && countedLoad(activity).value > 0) day,
      ...gymLoads(activities, gym, from: earliest, to: today).keys,
    ];
    if (days.isEmpty) return const [];
    final first = days.reduce((a, b) => a <= b ? a : b);
    return series(activities, gym: gym, from: first, to: today);
  }

  static ({double value, bool estimated}) countedLoad(GarminActivity activity) {
    final load = WeekLoad.load(activity);
    return load.estimated && _isFromGarmin(activity) ? (value: 0, estimated: true) : load;
  }

  static Map<CalendarDay, double> gymLoads(
    List<GarminActivity> activities,
    List<GymItem> gym, {
    required CalendarDay from,
    required CalendarDay to,
  }) {
    if (gym.isEmpty) return const {};
    final counted = [
      for (final activity in activities)
        if (activity.day != null && countedLoad(activity).value > 0) activity,
    ];
    final garminDays = {
      for (final activity in counted)
        if (_isFromGarmin(activity)) activity.day!,
    };
    bool isNearGarmin(CalendarDay day) => garminDays.any((other) => other.daysUntil(day).abs() <= gymGapDays);
    final strengthDays = {
      for (final activity in counted)
        if (activity.sport == ActivitySport.strength) activity.day,
    };
    final loads = <CalendarDay, double>{};
    for (final item in gym) {
      final day = CalendarDay.fromDate(item.start.toLocal());
      if (day < from || to < day || strengthDays.contains(day) || isNearGarmin(day)) continue;
      final load = WeekLoad.gymLoad(item);
      if (load > 0) loads[day] = (loads[day] ?? 0) + load;
    }
    return loads;
  }

  static bool isMostlyEstimated(List<FormPoint> points) {
    final recent = points.skip(math.max(0, points.length - fitnessDays.toInt()));
    final total = recent.fold(0.0, (sum, point) => sum + point.load);
    return recent.fold(0.0, (sum, point) => sum + point.estimated) > total / 2;
  }

  static String get classificationNote => tr('Einordnung ab {0} Tagen nach dem ersten Training.', [warmUpDays]);

  static bool _isFromGarmin(GarminActivity activity) => ActivityMerge.provider(activity) == DataProvider.garmin;

  /// Ob die Kurve schon aussagekräftig ist.
  static bool isReliable(List<FormPoint> points) => points.length >= warmUpDays;

  static FormZone? zone(List<FormPoint> points) {
    final percent = points.lastOrNull?.formPercent;
    if (percent == null || !isReliable(points)) return null;
    return FormZone.of(percent);
  }

  /// Grund für die Ampel, wenn die Ermüdung weit über der Fitness liegt (nur bei eingeschwungener Kurve).
  static String? recoveryReason(List<FormPoint> points) {
    if (!isReliable(points) || isMostlyEstimated(points)) return null;
    final percent = points.last.formPercent;
    if (percent == null || percent >= lockerBelowPercent) return null;
    return tr('{0}{1} % der Fitness – Ermüdung weit über dem Gewohnten', [reasonPrefix, percent.round()]);
  }

  static double clampPercent(double value) => math.max(-100, math.min(100, value));
}
