import 'package:coach_core/coach_core.dart';

import '../../data/repositories/gym_repository.dart';
import '../../data/repositories/meal_repository.dart';
import '../../data/repositories/metrics_repository.dart';
import '../../data/settings/coach_settings.dart';
import 'game_service.dart';
import 'trophy_service.dart';

final class GameStandSource {
  GameStandSource({
    required this._settings,
    required this._activities,
    required this._gym,
    required this._meals,
    required this._motivation,
    required this._today,
  });

  static const _daysWithMinutes = 14;

  final CoachSettings _settings;
  final ActivityRepository _activities;
  final GymRepository _gym;
  final MealRepository _meals;
  final MotivationSummary Function(Set<CalendarDay> trainingDays, CalendarDay today) _motivation;
  final CalendarDay Function() _today;

  Future<GameStand> read() async {
    final today = _today();
    final activities = await _activities.all();
    final sessions = await _gym.sessions();
    final mealDays = {for (final meal in await _meals.all()) meal.day};
    final trainingDays = TrophyService.trainingDays(_settings, activities, [
      for (final session in sessions) session.day,
    ]);
    final summary = _motivation(trainingDays, today);
    return (
      snapshot: GameSnapshot(
        streak: DailyStreak.compute(activeDays: {...trainingDays, ...mealDays}, today: today),
        summary: summary,
      ),
      inputs: GameInputs(
        today: today,
        minutesByDay: minutesByDay(activities, sessions, since: today.adding(-_daysWithMinutes)),
        mealDays: mealDays,
        adherence: summary.week,
      ),
    );
  }

  static Map<CalendarDay, int> minutesByDay(
    List<GarminActivity> activities,
    List<GymSession> sessions, {
    required CalendarDay since,
  }) {
    final result = <CalendarDay, int>{};
    void add(CalendarDay day, num seconds) => result[day] = (result[day] ?? 0) + (seconds / 60).round();
    final recordedStrengthDays = <CalendarDay>{};
    for (final activity in activities) {
      final day = activity.day;
      if (day == null || day < since) continue;
      if (activity.sport == ActivitySport.strength) recordedStrengthDays.add(day);
      if (activity.activeSeconds case final seconds?) add(day, seconds);
    }
    for (final session in sessions) {
      final end = session.end;
      if (end == null || session.day < since || recordedStrengthDays.contains(session.day)) continue;
      add(session.day, end.difference(session.start).inSeconds);
    }
    return result;
  }
}
