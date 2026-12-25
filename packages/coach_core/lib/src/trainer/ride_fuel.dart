/// Verpflegung für AIronQuads: ein Plan des Fuel Planners zur Fahrt (Dauer, Intensität, drinnen) und die Einnahmen
/// während der Fahrt – fällig, abgehakt, ausgelassen.
library;

import 'dart:math' as math;

import '../calendar/calendar_day.dart';
import '../fuel/fuel_diary.dart';
import '../fuel/fuel_plan.dart';
import '../fuel/fuel_scenario.dart';
import '../l10n/l10n.dart';
import '../nutrition/meal.dart';
import 'indoor_route.dart';
import 'race_pacing.dart';
import 'ride_goal.dart';
import 'trainer_workout.dart';
import 'virtual_shifting.dart';

/// Was mit einer Einnahme passiert ist.
enum RideFuelState { open, taken, skipped }

abstract final class RideFuel {
  /// Ohne Workout wird mit diesem Anteil der FTP gerechnet (Grundlage).
  static const freeRideShare = 0.65;

  /// Kürzeste Dauer, für die ein Plan entsteht (darunter reicht Wasser nach Durst).
  static const minMinutes = 30;

  /// Intensität aus einem Workout: Spitzen über 105 % FTP zählen als Intervalle (Schwelle), ab 85 % Spitze oder
  /// 76 % im Mittel als Tempo, sonst locker. Ohne Workout locker.
  static FuelIntensity intensity(TrainerWorkout? workout, {required int ftp}) {
    if (workout == null || ftp <= 0 || workout.segments.isEmpty) return FuelIntensity.easy;
    final peak = workout.segments.map((segment) => math.max(segment.startWatts, segment.endWatts)).reduce(math.max);
    final average = averageWatts(workout);
    if (peak >= ftp * 1.05) return FuelIntensity.threshold;
    if (peak >= ftp * 0.85 || average >= ftp * 0.76) return FuelIntensity.tempo;
    return FuelIntensity.easy;
  }

  /// Intensität aus einem Rennplan: gleichmäßig ab 90 % der FTP (NP) wie Schwelle, ab 76 % wie Tempo, sonst locker.
  static FuelIntensity pacingIntensity(PacingPlan plan) {
    if (plan.ftp <= 0) return FuelIntensity.easy;
    final share = plan.normalizedWatts / plan.ftp;
    if (share >= 0.9) return FuelIntensity.threshold;
    if (share >= 0.76) return FuelIntensity.tempo;
    return FuelIntensity.easy;
  }

  /// Mittlere Watt eines Workouts (zeitgewichtet, Rampen in der Mitte).
  static double averageWatts(TrainerWorkout workout) {
    var seconds = 0;
    var work = 0.0;
    for (final segment in workout.segments) {
      seconds += segment.seconds;
      work += (segment.startWatts + segment.endWatts) / 2 * segment.seconds;
    }
    return seconds <= 0 ? 0 : work / seconds;
  }

  /// Geschätzte Dauer in Minuten: Zeitgrenze, sonst das Workout, sonst die Strecke (bzw. die Distanzgrenze) mit
  /// gleichmäßigen Watt in 100-m-Schritten über die Steigungen (Rundkurs ohne Grenze: eine Runde). Was zuerst endet,
  /// zählt. Endet die Fahrt nicht mit dem Workout ([workoutEnds] aus), zählt es nur auf einem Rundkurs ohne Grenze.
  static int estimateMinutes({
    required IndoorRoute route,
    required RideLimit limit,
    required int ftp,
    required RideSetup setup,
    TrainerWorkout? workout,
    bool workoutEnds = true,
  }) {
    final endless = route.isLoop && limit.meters == null && limit.seconds == null;
    final candidates = <double>[
      if (limit.seconds case final seconds?) seconds / 60,
      if (workout != null && workout.totalSeconds > 0 && (workoutEnds || endless)) workout.totalSeconds / 60,
    ];
    final meters = limit.meters ?? (route.isLoop && candidates.isNotEmpty ? null : route.length);
    if (meters != null) {
      final watts = workout == null ? ftp * freeRideShare : averageWatts(workout);
      candidates.add(_rideSeconds(route, meters, watts, setup) / 60);
    }
    if (candidates.isEmpty) return 0;
    return candidates.reduce(math.min).ceil();
  }

  static double _rideSeconds(IndoorRoute route, double meters, double watts, RideSetup setup) {
    const step = 100.0;
    final end = route.isLoop ? meters : math.min(meters, route.length);
    var seconds = 0.0;
    for (var from = 0.0; from < end; from += step) {
      final span = math.min(step, end - from);
      final grade = route.at(from + span / 2).slope / 100;
      seconds += span / math.max(1.0, CyclingPhysics.steadySpeed(math.max(watts, 50), grade, setup));
    }
    return seconds;
  }

  /// Szenario für den Fuel Planner: Rad, drinnen (kein Fahrtwind), Werte aus dem Profil, Start jetzt.
  static FuelScenario scenario({
    required String title,
    required int minutes,
    required FuelIntensity intensity,
    required double weightKilograms,
    required DateTime start,
    FuelProfile profile = const FuelProfile(),
    int? distanceMeters,
    int? age,
  }) => FuelScenario.withProfile(
    profile,
    sport: FuelSport.bike,
    minutes: minutes,
    weightKilograms: weightKilograms,
    title: title,
    intensity: intensity,
    distanceMeters: distanceMeters,
    day: CalendarDay.fromDate(start),
    age: age,
  ).copyWith(indoor: true, startMinuteOfDay: () => start.hour * 60 + start.minute);

  /// Fällige Einnahme nach [elapsedSeconds]: die erste offene, deren Minute erreicht ist.
  static int? due(FuelPlan plan, int elapsedSeconds, List<RideFuelState> states) {
    for (final (index, step) in plan.intra.indexed) {
      if (step.minute * 60 > elapsedSeconds) return null;
      if (index >= states.length || states[index] == RideFuelState.open) return index;
    }
    return null;
  }

  /// Nächste Einnahme, deren Minute noch nicht erreicht ist.
  static int? next(FuelPlan plan, int elapsedSeconds) {
    for (final (index, step) in plan.intra.indexed) {
      if (step.minute * 60 > elapsedSeconds) return index;
    }
    return null;
  }

  /// „Zeit für 1 × Gel klassisch (25 g KH) + 200 ml Wasser“.
  static String reminder(FuelStep step) => tr('Zeit für {0}', [step.content]);

  /// Einträge fürs Ernährungstagebuch zu einer Einnahme (Produkte mit ihren Werten, Wasser).
  static List<MealItem> items(FuelStep step) => FuelDiary.intakeItems([step]);

  /// Summe der eingenommenen Mengen.
  static FuelAmounts taken(FuelPlan plan, List<RideFuelState> states) => FuelAmounts.sum([
    for (final (index, step) in plan.intra.indexed)
      if (index < states.length && states[index] == RideFuelState.taken) step.amounts,
  ]);
}
