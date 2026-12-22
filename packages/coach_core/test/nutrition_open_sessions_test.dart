// Entscheidungen vom 22.12.2026: Geplantes Training zählt im Kalorienziel, bis es erledigt ist; am Zielgewicht
// entscheidet der Trend statt der einzelnen Wägung.
import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

const day = CalendarDay(2026, 12, 22);

GarminActivity activity(int id, String typeKey, {required double minutes, double kcal = 0}) => GarminActivity(id)
  ..typeKey = typeKey
  ..durationSeconds = minutes * 60
  ..calories = kcal
  ..startLocal = '${day.iso} 07:00:00';

TemplateItem item(TemplateItemKind kind, {int minutes = 60, bool done = false}) => TemplateItem(
  kind: kind,
  text: kind.name,
  minutes: minutes,
  done: done,
  plannedType: kind == TemplateItemKind.strength ? DayType.light : DayType.moderate,
);

NutritionTargets targets(List<GarminActivity> activities, List<TemplateItem> plan, {RecoveryLevel? recovery}) =>
    NutritionPlanner.compute(
      activities: activities,
      planItems: plan,
      settings: NutritionSettings()
        ..weightKilograms = 80
        ..heightCentimeters = 180
        ..age = 36,
      garminProfile: null,
      day: day,
      hasGarminData: true,
      recovery: recovery,
    );

void main() {
  group('Geplantes zählt, bis es erledigt ist', () {
    final strength = item(TemplateItemKind.strength, minutes: 45);
    final bike = item(TemplateItemKind.bike, minutes: 90);
    final gym = activity(1, 'strength_training', minutes: 50, kcal: 300);

    test('Kraft am Morgen erledigt, Radfahrt am Abend bleibt im Ziel', () {
      final before = targets(const [], [strength, bike]);
      final after = targets([gym], [strength, bike]);
      final onlyGym = targets([gym], const []);
      final onlyBike = targets(const [], [bike]);
      expect(after.dayType, DayType.moderate);
      expect(after.source, TargetsSource.planned);
      expect(after.exerciseKilocalories, closeTo(onlyGym.exerciseKilocalories + onlyBike.exerciseKilocalories, 1));
      expect((after.values[Nutrient.kcal]! - before.values[Nutrient.kcal]!).abs(), lessThan(150));
    });

    test('alles erledigt: nur noch Aufgezeichnetes', () {
      final ride = activity(2, 'virtual_ride', minutes: 88, kcal: 900);
      final done = targets([gym, ride], [strength, bike]);
      expect(done.source, TargetsSource.garmin);
      expect(done.exerciseKilocalories, targets([gym, ride], const []).exerciseKilocalories);
    });

    test('Zuordnung: Ersatz, kurze Wege, zwei Läufe, abgehakt', () {
      final run = item(TemplateItemKind.run);
      expect(NutritionPlanner.openItems([run], [activity(1, 'cycling', minutes: 60)]), isEmpty);
      expect(NutritionPlanner.openItems([run], [activity(1, 'running', minutes: 10)]), [run]);
      expect(NutritionPlanner.openItems([run, run], [activity(1, 'running', minutes: 40)]), [run]);
      expect(NutritionPlanner.openItems([strength], [activity(1, 'running', minutes: 40)]), [strength]);
      // Die Fahrt gehört zur abgehakten Einheit und ersetzt nicht zusätzlich den Lauf.
      expect(
        NutritionPlanner.openItems(
          [run, item(TemplateItemKind.bike, done: true)],
          [activity(1, 'cycling', minutes: 60)],
        ),
        [run],
      );
    });

    test('Pause: offene Einheit zählt nicht mehr', () {
      final result = targets([gym], [strength, bike], recovery: RecoveryLevel.pause);
      expect(result.exerciseKilocalories, targets([gym], const []).exerciseKilocalories);
    });

    test('Ausdauerplan ersetzt den Wochenplan je Sportart', () {
      PlanSlot slot(SlotStatus status) => PlanSlot(
        id: 'a',
        day: day,
        week: 0,
        phase: EndurancePhase.base,
        baseline: EnduranceWorkouts.build(
          sport: EnduranceSport.bike,
          type: EnduranceWorkoutType.endurance,
          minutes: 120,
          thresholds: const AthleteThresholds(),
        ),
        status: status,
      );
      final merged = NutritionPlanner.withEndurance([strength, bike], [slot(SlotStatus.planned)]);
      expect(merged.map((item) => item.kind), [TemplateItemKind.strength, TemplateItemKind.bike]);
      expect(merged.last.minutes, slot(SlotStatus.planned).current.minutes);
      expect(merged.last.plannedType, DayType.hard);
      expect(NutritionPlanner.withEndurance([strength, bike], [slot(SlotStatus.missed)]), [strength]);
      expect(NutritionPlanner.withEndurance([bike], [slot(SlotStatus.completed)]).single.done, isTrue);
      expect(NutritionPlanner.withEndurance([strength, bike], const []), [strength, bike]);
    });
  });

  group('Zielgewicht nach Trend', () {
    final person = UserProfile(goal: FitnessGoal.loseWeight)
      ..targets = const ImprovementTargets(targetWeightKilograms: 75);
    GoalAssessment assess(double trend, {required bool holding}) => GoalRules.assess(
      person,
      const BodyProfile(weightKilograms: 75, heightCentimeters: 180, age: 36, isFemale: false),
      today: day,
      trendKilograms: trend,
      holding: holding,
    );

    test('Halten endet erst ein Kilo über dem Ziel', () {
      expect(assess(75.4, holding: false).nutritionGoal, NutritionGoal.lose);
      expect(assess(75, holding: false).nutritionGoal, NutritionGoal.maintain);
      expect(assess(75.9, holding: true).nutritionGoal, NutritionGoal.maintain);
      expect(assess(76.1, holding: true).nutritionGoal, NutritionGoal.lose);
    });

    test('goalWeight: Mittel bzw. Trend, eigene Eingabe geht vor', () {
      WeightEntry entry(int offset, double kilograms) =>
          WeightEntry(day: day.adding(offset), kilograms: kilograms, source: WeightSource.manual);
      final few = [entry(-12, 80), entry(-2, 75.4), entry(-1, 74.6)];
      expect(GoalRules.goalWeight(NutritionSettings()..weightKilograms = 74.6, few, today: day), closeTo(75, 1e-9));
      expect(GoalRules.goalWeight(NutritionSettings()..weightKilograms = 78, few, today: day), isNull);
      expect(GoalRules.goalWeight(NutritionSettings(), const [], today: day), isNull);
      final many = [for (var i = -20; i <= 0; i++) entry(i, i == 0 ? 73 : 76 + (i.isEven ? 0.4 : -0.4))];
      expect(GoalRules.goalWeight(NutritionSettings()..weightKilograms = 73, many, today: day), greaterThan(75));
    });
  });
}
