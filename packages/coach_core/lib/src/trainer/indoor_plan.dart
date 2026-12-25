import '../calendar/calendar_day.dart';
import '../coach/season_plan.dart';
import '../endurance/endurance_plan.dart';
import '../l10n/l10n.dart';
import '../plan/bike_workouts.dart';
import '../plan/season_schedule.dart';
import 'trainer_workout.dart';

/// Eine Einheit aus dem Plan, die in AIronQuads gefahren werden kann.
final class IndoorPlanOption {
  const IndoorPlanOption({required this.title, required this.caption, this.workout, this.rampTest = false, this.day});

  final String title;

  /// „Heute · 60 min“ bzw. „Diese Woche“.
  final String caption;

  /// Abschnitte mit Watt; `null` beim Rampentest.
  final TrainerWorkout? workout;

  /// Tag im Ausdauerplan; `null` im Saisonplan (gilt für die Woche).
  final CalendarDay? day;

  /// Die Woche sieht den FTP-Rampentest vor.
  final bool rampTest;
}

/// Welche Rad-Einheiten AIronQuads anbietet: im Saisonplan die Zwift-Einheit der Woche (der Ramp-Test wird zum
/// eigenen Rampentest), sonst die offenen Rad-Einheiten des Ausdauerplans in den nächsten 7 Tagen.
abstract final class IndoorPlan {
  static const days = 7;

  static List<IndoorPlanOption> options({
    required bool seasonMode,
    required CalendarDay today,
    required int ftp,
    EndurancePlan? plan,
    SeasonSchedule? schedule,
    SeasonConfig? season,
    CompetitionDecisions decisions = const {},
  }) {
    if (seasonMode) return _season(schedule, season, decisions, today, ftp);
    if (plan == null) return const [];
    final last = today.adding(days - 1);
    return [
      for (final slot in plan.slots)
        if (slot.day >= today &&
            slot.day <= last &&
            slot.status == SlotStatus.planned &&
            slot.current.sport == EnduranceSport.bike &&
            !slot.current.isRest)
          ?forSlot(slot, today: today, ftp: ftp),
    ];
  }

  static IndoorPlanOption? forSlot(PlanSlot slot, {required CalendarDay today, required int ftp}) {
    final workout = TrainerWorkout.fromEndurance(slot.current, ftp: ftp);
    if (workout == null) return null;
    return IndoorPlanOption(
      title: slot.current.title,
      caption: '${_day(slot.day, today)} · ${(workout.totalSeconds / 60).round()} min',
      workout: workout,
      day: slot.day,
    );
  }

  static List<IndoorPlanOption> _season(
    SeasonSchedule? schedule,
    SeasonConfig? season,
    CompetitionDecisions decisions,
    CalendarDay today,
    int ftp,
  ) {
    if (schedule == null || season == null) return const [];
    final week = schedule.week(today);
    if (week == null) return const [];
    return [
      for (final unit in schedule.units(week, config: season, decisions: decisions))
        if (unit.kind == PlannedUnitKind.bike) ?forUnit(unit, ftp: ftp),
    ];
  }

  /// Eine Rad-Einheit des Saisonplans zum Fahren. Die zweite, optionale Einheit nennt ihr Workout nur im Text
  /// („optional: Z04 locker“); Ausfahrten ohne Workout und andere Sportarten ergeben `null`.
  static IndoorPlanOption? forUnit(PlannedUnit unit, {required int ftp, String? when}) {
    if (unit.kind != PlannedUnitKind.bike && unit.kind != PlannedUnitKind.bikeOptional) return null;
    when ??= tr('Diese Woche');
    if (unit.zwiftCode == ZwiftLibrary.ramp) {
      return IndoorPlanOption(title: unit.title, caption: '$when · ${tr('FTP-Test')}', rampTest: true);
    }
    final code = unit.kind == PlannedUnitKind.bikeOptional ? _code.firstMatch(unit.detail)?.group(0) : null;
    final blocks = code == null ? unit.bikeBlocks : ZwiftLibrary.blocks(code);
    if (blocks == null || blocks.isEmpty) return null;
    final workout = TrainerWorkout.fromEndurance(
      BikeWorkouts.workout(blocks, title: unit.title, ftp: ftp, note: unit.detail),
      ftp: ftp,
    );
    if (workout == null) return null;
    return IndoorPlanOption(
      title: unit.title,
      caption: '$when · ${(workout.totalSeconds / 60).round()} min',
      workout: workout,
    );
  }

  static final _code = RegExp(r'\bZ\d{2}\b');

  static String _day(CalendarDay day, CalendarDay today) => switch (today.daysUntil(day)) {
    0 => tr('Heute'),
    1 => tr('Morgen'),
    _ => tr(const ['Montag', 'Dienstag', 'Mittwoch', 'Donnerstag', 'Freitag', 'Samstag', 'Sonntag'][day.weekdayIndex]),
  };
}
