import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

/// Gerade Strecke nach Norden: [count] Punkte je 0,001° (≈ 111,2 m) mit [step] Metern Anstieg je Punkt.
IndoorRoute line(int count, {double step = 0}) => IndoorRoute.fromPoints([
  for (var i = 0; i < count; i++) GeoPoint(50 + i * 0.001, 8.5, elevation: 100 + i * step),
], title: 'Linie');

/// Rundkurs im Quadrat (≈ 4,4 km), flach.
IndoorRoute square() => IndoorRoute.fromPoints([
  for (var i = 0; i < 10; i++) GeoPoint(50 + i * 0.001, 8.5, elevation: 100),
  for (var i = 0; i < 10; i++) GeoPoint(50.01, 8.5 + i * 0.0015, elevation: 100),
  for (var i = 0; i < 10; i++) GeoPoint(50.01 - i * 0.001, 8.515, elevation: 100),
  for (var i = 0; i <= 10; i++) GeoPoint(50, 8.515 - i * 0.0015, elevation: 100),
], title: 'Quadrat');

TrainerWorkout template(String id) => CustomWorkout.templates().firstWhere((w) => w.id == id).toTrainer(ftp: 200);

const _open = (meters: null, seconds: null);

void main() {
  group('Verpflegung zur Fahrt (RideFuel)', () {
    test('Intensität aus dem Workout: Intervalle Schwelle, Sweet Spot Tempo, Grundlage locker', () {
      expect(RideFuel.intensity(null, ftp: 200), FuelIntensity.easy);
      expect(RideFuel.intensity(template('vorlage-vo2max'), ftp: 200), FuelIntensity.threshold);
      expect(RideFuel.intensity(template('vorlage-sweetspot'), ftp: 200), FuelIntensity.tempo);
      expect(RideFuel.intensity(template('vorlage-grundlage'), ftp: 200), FuelIntensity.easy);
      // 80 % im Mittel ohne Spitzen: Tempo.
      const steady = TrainerWorkout(
        title: 'Gleichmäßig',
        segments: [TrainerSegment(seconds: 3600, startWatts: 160, endWatts: 160, kind: WorkoutStepKind.interval)],
      );
      expect(RideFuel.averageWatts(steady), 160);
      expect(RideFuel.intensity(steady, ftp: 200), FuelIntensity.tempo);
    });

    test('Dauer: Zeitgrenze, Workout oder Strecke – was zuerst endet', () {
      const setup = RideSetup();
      final flat = line(91); // ≈ 10 km
      int minutes(IndoorRoute route, {RideLimit limit = _open, TrainerWorkout? workout}) =>
          RideFuel.estimateMinutes(route: route, limit: limit, ftp: 200, setup: setup, workout: workout);

      // 10 km flach mit 130 W (65 % FTP): knapp 30 km/h.
      final flatMinutes = minutes(flat);
      expect(flatMinutes, inInclusiveRange(18, 24));
      // Zeitgrenze: auf dem Rundkurs genau sie, auf der Strecke ohne Runde endet die Fahrt vorher am Ziel.
      expect(minutes(square(), limit: (meters: null, seconds: 45 * 60)), 45);
      expect(minutes(flat, limit: (meters: null, seconds: 45 * 60)), flatMinutes);
      // Bergauf (4 %) dauert es deutlich länger.
      expect(minutes(line(91, step: 4.448)), greaterThan(flatMinutes * 2));
      // Distanzgrenze: die Hälfte.
      expect(minutes(flat, limit: (meters: 5000, seconds: null)), closeTo(flatMinutes / 2, 1.5));
      // Das Workout (65 min) endet nach der Strecke: die Strecke zählt.
      expect(minutes(flat, workout: template('vorlage-sweetspot')), lessThan(30));
      // Rundkurs ohne Grenze: mit Workout dessen Dauer, sonst eine Runde.
      expect(minutes(square(), workout: template('vorlage-sweetspot')), 65);
      expect(minutes(square()), inInclusiveRange(7, 11));
      expect(minutes(square(), limit: (meters: 44000, seconds: null)), inInclusiveRange(75, 105));
    });

    test('Szenario: Rad, drinnen, Profil und Startzeit; Plan mit Einnahmen im Takt', () {
      final scenario = RideFuel.scenario(
        title: 'Roth',
        minutes: 120,
        intensity: FuelIntensity.tempo,
        weightKilograms: 72,
        start: DateTime(2026, 12, 13, 18, 30),
        profile: const FuelProfile(intervalMinutes: 30, gut: GutTolerance.trained),
        distanceMeters: 60000,
        age: 35,
      );
      expect(scenario.sport, FuelSport.bike);
      expect(scenario.indoor, isTrue);
      expect(scenario.minutes, 120);
      expect(scenario.intervalMinutes, 30);
      expect(scenario.gut, GutTolerance.trained);
      expect(scenario.day, const CalendarDay(2026, 12, 13));
      expect(scenario.startMinuteOfDay, 18 * 60 + 30);
      expect(scenario.distanceMeters, 60000);

      final plan = FuelPlanner.plan(scenario);
      expect(plan.targets.carbsPerHour, greaterThanOrEqualTo(60));
      expect(plan.targets.fluidPerHour, greaterThan(0));
      expect(plan.targets.sodiumPerHour, greaterThan(0));
      expect([for (final step in plan.intra) step.minute], [30, 60, 90]);
    });

    test('Während der Fahrt: fällig, nächste, abhaken, auslassen, Summe und Tagebuch', () {
      final plan = FuelPlanner.plan(
        RideFuel.scenario(
          title: 'Linie',
          minutes: 90,
          intensity: FuelIntensity.easy,
          weightKilograms: 70,
          start: DateTime(2026, 12, 13, 9),
        ),
      );
      final minutes = [for (final step in plan.intra) step.minute];
      expect(minutes, [20, 40, 60, 80]);
      final states = List.filled(plan.intra.length, RideFuelState.open);

      expect(RideFuel.due(plan, 0, states), isNull);
      expect(RideFuel.next(plan, 0), 0);
      expect(RideFuel.due(plan, 20 * 60, states), 0);
      states[0] = RideFuelState.taken;
      expect(RideFuel.due(plan, 30 * 60, states), isNull);
      expect(RideFuel.next(plan, 30 * 60), 1);
      expect(RideFuel.due(plan, 40 * 60, states), 1);
      // Nicht abgehakt: bleibt fällig, auch wenn die nächste schon dran ist – erst die ältere.
      expect(RideFuel.due(plan, 61 * 60, states), 1);
      states[1] = RideFuelState.skipped;
      expect(RideFuel.due(plan, 61 * 60, states), 2);
      expect(RideFuel.next(plan, 81 * 60), isNull);

      final step = plan.intra[0];
      expect(RideFuel.reminder(step), startsWith('Zeit für '));
      expect(RideFuel.reminder(step), contains('Gel klassisch'));
      expect(RideFuel.reminder(step), contains('ml Wasser'));

      final taken = RideFuel.taken(plan, states);
      expect(taken.carbs, plan.intra[0].amounts.carbs);
      final items = RideFuel.items(step);
      expect(items.any((item) => item.name.startsWith('Gel klassisch')), isTrue);
      expect(NutritionSummary.totals(items)[Nutrient.carbs], closeTo(step.amounts.carbs, 0.5));
    });
  });
}
