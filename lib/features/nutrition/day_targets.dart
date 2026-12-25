import 'package:coach_core/coach_core.dart';

import '../../data/settings/coach_settings.dart';

/// Tagesziele der Ernährung aus Plan, Aktivitäten und Erholung (Heute, Ernährung, Widgets, KI-Fakten).
abstract final class DayTargets {
  /// Tagesziele für einen Tag: Saisonplan aus der Musterwoche, persönliches Profil aus den eigenen Einheiten.
  /// Einheiten des Ausdauerplans gehen vor; Geplantes zählt, bis es erledigt ist.
  /// [nutrition] ersetzt die gespeicherten Ernährungseinstellungen (Vorschau im Ernährungsziel).
  static NutritionTargets forDay(
    CalendarDay day, {
    required List<GarminActivity> activities,
    required CoachSettings settings,
    required GarminProfile? profile,
    required bool hasGarminData,
    RecoveryLevel? recovery,
    NutritionSettings? nutrition,
    CalendarDay? today,
  }) {
    // Ohne Abo gilt jeden Tag dasselbe Ziel: Training zählt nicht mit.
    if (!settings.access().hasTrainingTargets) {
      return NutritionPlanner.compute(
        activities: const [],
        planItems: const [],
        settings: nutrition ?? settings.nutrition,
        garminProfile: profile,
        day: day,
        hasGarminData: false,
      );
    }
    final dayActivities = activities.where((activity) => activity.day == day).toList();
    List<TemplateItem> planItems;
    if (settings.profile.mode == ProfileMode.season) {
      final week = WeeklyVolume.from(activities, weekContaining: day);
      planItems = SeasonPlan.state(today: day, config: settings.season, week: week).todayFixed;
    } else {
      final schedule = settings.schedule(day);
      final weekday = Weekday.of(day);
      final runs = RunPlanner.week(
        profile: settings.profile,
        schedule: schedule,
        monday: PlanAdjustments.monday(day),
        activities: activities,
      )?.sessions.where((session) => session.weekday == weekday).map((session) => session.minutes).toList();
      planItems = schedule.templateItems(weekday, runMinutes: runs ?? const []);
    }
    planItems = NutritionPlanner.withEndurance(planItems, settings.endurancePlan?.slotsOn(day) ?? const []);
    // An vergangenen Tagen zählt, was aufgezeichnet wurde – außer es gibt gar keine Aufzeichnungen.
    if (day < (today ?? CalendarDay.today()) && activities.isNotEmpty) planItems = const [];
    // Krankheit zählt wie „Pause“: Die geplante Einheit findet nicht statt.
    final sick = settings.illnessDay;
    final isSick = sick != null && sick <= day && sick.daysUntil(day) <= MissedSessions.illnessEasyDays;
    return NutritionPlanner.compute(
      activities: dayActivities,
      planItems: planItems,
      settings: nutrition ?? settings.nutrition,
      garminProfile: profile,
      day: day,
      hasGarminData: hasGarminData,
      recovery: isSick ? RecoveryLevel.pause : recovery,
    );
  }

  /// Art des Tages für die Überschrift; `null`, wenn Training im Ziel nicht mitzählt.
  static String? dayLabel(NutritionTargets targets, {required CoachSettings settings}) =>
      settings.access().hasTrainingTargets ? targets.dayType.label : null;

  /// Tagesziele der kommenden sieben Tage ab [from] (für Zielprognose und Ernährungsziel).
  static List<NutritionTargets> week(
    CalendarDay from, {
    required List<GarminActivity> activities,
    required CoachSettings settings,
    required GarminProfile? profile,
    NutritionSettings? nutrition,
  }) => [
    for (var offset = 0; offset < 7; offset++)
      forDay(
        from.adding(offset),
        activities: activities,
        settings: settings,
        profile: profile,
        hasGarminData: activities.isNotEmpty,
        nutrition: nutrition,
      ),
  ];
}
