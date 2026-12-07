// Ernährungsziel: Richtung, Korridor, Zeitplan und Prognose passen zusammen (Rückmeldung vom 06.12.2026: Ziel
// „Zunehmen“, 3.400 kcal am Tag, Prognose −1,3 kg in 8 Wochen).
import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

const monday = CalendarDay(2026, 11, 30);

NutritionSettings tester({
  NutritionGoal goal = NutritionGoal.gain,
  double? weeklyChange = 0.5,
  double activityFactor = 1.8,
  double adjustment = 0,
}) => NutritionSettings()
  ..weightKilograms = 85
  ..heightCentimeters = 185
  ..age = 30
  ..isFemale = false
  ..goal = goal
  ..weeklyWeightChangePercent = weeklyChange
  ..activityFactor = activityFactor
  ..energyAdjustmentKilocalories = adjustment;

/// Eine Woche mit täglich 60 min Laufen (750 kcal laut Uhr), wie beim Tester.
List<NutritionTargets> week(NutritionSettings settings, {bool training = true}) => [
  for (var offset = 0; offset < 7; offset++)
    NutritionPlanner.compute(
      activities: [
        if (training)
          GarminActivity(offset + 1)
            ..typeKey = 'running'
            ..durationSeconds = 3600
            ..calories = 750
            ..startLocal = '${monday.adding(offset).iso} 07:00:00',
      ],
      planItems: const [],
      settings: settings,
      garminProfile: null,
      day: monday.adding(offset),
      hasGarminData: true,
    ),
];

GoalForecastResult forecast(NutritionGoal goal, List<NutritionTargets> days, {double? target}) => GoalForecast.compute(
  goal: goal,
  week: days,
  currentKilograms: 85,
  heightCentimeters: 185,
  targetKilograms: target,
  today: monday,
)!;

void main() {
  group('Korridor', () {
    test('Zunehmen +200…+500, Abnehmen −300…−700, Umformen −100…−300, Halten 0', () {
      expect(EnergyCorridor.range(NutritionGoal.gain, 100), (min: 200.0, max: 500.0));
      expect(EnergyCorridor.range(NutritionGoal.lose, 100), (min: -700.0, max: -300.0));
      expect(EnergyCorridor.range(NutritionGoal.recomposition, 100), (min: -300.0, max: -100.0));
      expect(EnergyCorridor.range(NutritionGoal.maintain, 100), (min: 0.0, max: 0.0));
      // 85 kg: höchstens 0,5 % pro Woche ≈ 468 kcal Überschuss.
      expect(EnergyCorridor.range(NutritionGoal.gain, 85).max, closeTo(467.5, 0.01));
    });

    test('Prozentgrenzen gehen vor: leichte Personen bekommen weniger', () {
      // 50 kg: 0,5 % pro Woche ≈ 275 kcal Überschuss, 1 % ≈ 550 kcal Defizit, mindestens 0,5 % ≈ 275 kcal.
      final gain = EnergyCorridor.range(NutritionGoal.gain, 50);
      expect(gain.max, closeTo(275, 0.5));
      expect(gain.min, 200);
      final lose = EnergyCorridor.range(NutritionGoal.lose, 50);
      expect(lose.min, closeTo(-550, 0.5));
      expect(lose.max, closeTo(-275, 0.5));
    });

    test('Tempo in der falschen Richtung zählt nicht, Tempo wird begrenzt', () {
      expect(
        EnergyCorridor.balance(
          NutritionGoal.gain,
          weeklyChangePercent: -0.5,
          weightKilograms: 85,
          fallbackKilocalories: 300,
        ),
        300,
      );
      expect(
        EnergyCorridor.balance(
          NutritionGoal.gain,
          weeklyChangePercent: 2,
          weightKilograms: 100,
          fallbackKilocalories: 0,
        ),
        500,
      );
      expect(
        EnergyCorridor.balance(
          NutritionGoal.lose,
          weeklyChangePercent: -0.1,
          weightKilograms: 85,
          fallbackKilocalories: 0,
        ),
        -300,
      );
      expect(
        EnergyCorridor.balance(
          NutritionGoal.maintain,
          weeklyChangePercent: 1,
          weightKilograms: 85,
          fallbackKilocalories: 9,
        ),
        0,
      );
    });

    test('Tempo-Stufen', () {
      expect(WeightPace.slow.weeklyChangePercent(NutritionGoal.lose), -0.25);
      expect(WeightPace.ambitious.weeklyChangePercent(NutritionGoal.lose), -0.75);
      expect(WeightPace.moderate.weeklyChangePercent(NutritionGoal.gain), 0.35);
      expect(WeightPace.moderate.percent(NutritionGoal.maintain), isNull);
      expect(WeightPace.fromRaw('ambitioniert'), WeightPace.ambitious);
    });
  });

  group('Richtungsregel im Planer', () {
    test('Testerfall: Zunehmen liegt an jedem Tag über dem Bedarf, die Prognose zeigt eine Zunahme', () {
      for (final adjustment in [0.0, -500.0]) {
        final days = week(tester(adjustment: adjustment));
        for (final day in days) {
          expect(day.goal, NutritionGoal.gain);
          expect(
            day.balanceKilocalories,
            greaterThanOrEqualTo(EnergyCorridor.minimumSurplus - 5),
            reason: '$adjustment',
          );
          expect(day.balanceKilocalories, lessThanOrEqualTo(EnergyCorridor.maximumSurplus + 5), reason: '$adjustment');
        }
        final result = forecast(NutritionGoal.gain, days, target: 90);
        expect(result.weeklyKilograms, greaterThan(0));
        expect(result.points.every((point) => point.kilograms > 85), isTrue);
        expect(result.weeksToTarget, isNotNull);
        expect(GoalForecast.sentence(result), startsWith('Etwa +'));
      }
    });

    test('hoher Grundfaktor plus Uhr: Tagesziel steigt, die Bilanz bleibt im Korridor', () {
      final low = week(tester(activityFactor: 1.4)).first;
      final high = week(tester(activityFactor: 2.0)).first;
      expect(high.values[Nutrient.kcal]!, greaterThan(low.values[Nutrient.kcal]!));
      expect(high.balanceKilocalories, closeTo(low.balanceKilocalories, 5));
    });

    test('Abnehmen liegt nie über dem Bedarf, die Prognose zeigt eine Abnahme', () {
      for (final adjustment in [0.0, 300.0]) {
        final days = week(
          tester(goal: NutritionGoal.lose, weeklyChange: -0.5, adjustment: adjustment),
          training: false,
        );
        for (final day in days) {
          expect(day.balanceKilocalories, lessThanOrEqualTo(-EnergyCorridor.minimumDeficit + 5));
          expect(day.balanceKilocalories, greaterThanOrEqualTo(-EnergyCorridor.maximumDeficit - 5));
        }
        final result = forecast(NutritionGoal.lose, days, target: 80);
        expect(result.weeklyKilograms, lessThan(0));
        expect(result.points.every((point) => point.kilograms < 85), isTrue);
      }
    });

    test('Halten: Ziel gleich Bedarf, Gewicht bleibt', () {
      final days = week(tester(goal: NutritionGoal.maintain, weeklyChange: null));
      for (final day in days) {
        expect(day.balanceKilocalories.abs(), lessThan(5));
      }
      final result = forecast(NutritionGoal.maintain, days);
      expect(result.weeklyKilograms.abs(), lessThan(0.05));
      expect(GoalForecast.sentence(result), startsWith('Dein Gewicht bleibt etwa gleich'));
    });

    test('eigene Makros unter dem Bedarf werden beim Zunehmen angehoben', () {
      final settings = tester()
        ..macroMode = MacroMode.grams
        ..macros = const MacroGoal(protein: 170, carbs: 350, fat: 80);
      final day = week(settings).first;
      expect(day.customMacros, isTrue);
      expect(day.balanceKilocalories, greaterThanOrEqualTo(EnergyCorridor.minimumSurplus - 5));
      expect(day.macroNotes.first, contains('darunter würdest du nicht zunehmen'));
      expect(day.values[Nutrient.protein], 170);
    });

    test('eigene Makros über dem Bedarf werden beim Abnehmen gesenkt', () {
      final settings = tester(goal: NutritionGoal.lose, weeklyChange: -0.5)
        ..macroMode = MacroMode.grams
        ..macros = const MacroGoal(protein: 180, carbs: 500, fat: 120);
      final day = week(settings, training: false).first;
      expect(day.balanceKilocalories, lessThanOrEqualTo(-EnergyCorridor.minimumDeficit + 5));
      expect(day.macroNotes.first, contains('darüber hättest du kein Defizit'));
      expect(day.values[Nutrient.protein], 180);
    });
  });

  group('Zeitplan', () {
    test('zu schnell: begrenzt, mit realistischem Zeitraum und Datum', () {
      final check = GoalTimeline.check(
        goal: NutritionGoal.lose,
        currentKilograms: 85,
        targetKilograms: 75,
        weeks: 4,
        heightCentimeters: 185,
        today: monday,
      )!;
      expect(check.verdict, TimelineVerdict.tooFast);
      expect(check.requiredDailyKilocalories, lessThan(-2000));
      expect(check.plannedDailyKilocalories, closeTo(-700, 1));
      // Moderat (0,5 % pro Woche): 85 → 75 kg in 25 Wochen.
      expect(check.realisticWeeks, 25);
      expect(check.realisticDay, monday.adding(25 * 7));
      expect(check.fastestWeeks, lessThan(25));
      expect(check.message, contains('Realistisch sind etwa 25 Wochen (bis 24.05.2027)'));
      expect(check.message, contains('begrenzt auf das höchste gesunde Tempo'));
      // Kein „frühestens“: Untergrenzen und Trainingstage können das Defizit verkleinern – wann die Person ankommt,
      // sagt die Vorschau aus den echten Tageszielen.
      expect(check.message, isNot(contains('frühestens')));
    });

    test('zu langsam: Mindesttempo, früher am Ziel', () {
      final check = GoalTimeline.check(
        goal: NutritionGoal.gain,
        currentKilograms: 85,
        targetKilograms: 86,
        weeks: 30,
        heightCentimeters: 185,
        today: monday,
      )!;
      expect(check.verdict, TimelineVerdict.tooSlow);
      expect(check.plannedDailyKilocalories, closeTo(200, 1));
      expect(check.message, contains('kleinste sinnvolle Tempo'));
    });

    test('passend: kein Hinweis', () {
      final check = GoalTimeline.check(
        goal: NutritionGoal.gain,
        currentKilograms: 85,
        targetKilograms: 88,
        weeks: 12,
        heightCentimeters: 185,
        today: monday,
      )!;
      expect(check.isFine, isTrue);
      expect(check.message, isEmpty);
      expect(check.plannedDailyKilocalories, greaterThan(200));
      expect(check.plannedDailyKilocalories, lessThan(500));
    });

    test('falsche Richtung und Untergrenze', () {
      final wrong = GoalTimeline.check(
        goal: NutritionGoal.gain,
        currentKilograms: 85,
        targetKilograms: 80,
        weeks: 10,
        heightCentimeters: 185,
        today: monday,
      )!;
      expect(wrong.verdict, TimelineVerdict.wrongDirection);
      expect(wrong.message, contains('nicht über'));
      final thin = GoalTimeline.check(
        goal: NutritionGoal.lose,
        currentKilograms: 60,
        targetKilograms: 50,
        weeks: 8,
        heightCentimeters: 175,
        today: monday,
      )!;
      expect(thin.verdict, TimelineVerdict.belowHealthyWeight);
      expect(thin.message, contains('56,7 kg'));
      expect(
        GoalTimeline.check(
          goal: NutritionGoal.maintain,
          currentKilograms: 85,
          targetKilograms: 80,
          weeks: 10,
          heightCentimeters: 185,
          today: monday,
        ),
        isNull,
      );
    });
  });

  group('Prognose', () {
    test('stoppt am Zielgewicht und nie unter BMI 18,5', () {
      final days = week(tester(goal: NutritionGoal.lose, weeklyChange: -1), training: false);
      final result = forecast(NutritionGoal.lose, days, target: 83);
      expect(result.points.last.kilograms, 83);
      expect(result.targetDay, isNotNull);
      final floor = GoalForecast.compute(
        goal: NutritionGoal.lose,
        week: days,
        currentKilograms: 85,
        heightCentimeters: 185,
        targetKilograms: 40,
        today: monday,
      )!;
      expect(floor.target, floor.floorKilograms);
    });

    test('zählt Tage ohne Defizit mit (fuel for the work)', () {
      final days = week(tester(goal: NutritionGoal.lose, weeklyChange: -0.5));
      final rest = week(tester(goal: NutritionGoal.lose, weeklyChange: -0.5), training: false);
      final training = forecast(NutritionGoal.lose, days);
      final resting = forecast(NutritionGoal.lose, rest);
      expect(training.weeklyKilograms, greaterThanOrEqualTo(resting.weeklyKilograms));
    });

    test('Untergrenze verkleinert das Defizit: zählt mit, Hinweis und späteres Ankommen als gewählt', () {
      // Sitzend (1,4) und höchstes Tempo: 30 kcal/kg fettfreie Masse lassen weniger als 700 kcal Defizit zu.
      final days = week(tester(goal: NutritionGoal.lose, weeklyChange: -1, activityFactor: 1.4), training: false);
      expect(days.every((day) => day.energyAvailabilityFloorApplied), isTrue);
      final result = forecast(NutritionGoal.lose, days, target: 80);
      expect(result.dailyBalance, greaterThan(-700));
      expect(result.reducedDays, 7);
      expect(GoalForecast.reducedNote(result), startsWith('An allen Tagen ist das Defizit kleiner'));
      final late = GoalForecast.lateNote(result, chosen: monday.adding(8 * 7));
      expect(late, contains('später als gewählt'));
      expect(late, contains(GermanFormat.date(result.targetDay!)));
      // Kommt die Person rechtzeitig an, gibt es keinen Hinweis.
      expect(GoalForecast.lateNote(result, chosen: result.targetDay!), isNull);
      expect(GoalForecast.lateNote(result, chosen: monday.adding(52 * 7)), isNull);
    });

    test('ohne verkleinerte Tage kein Hinweis; Halten zählt nie', () {
      final days = week(tester(goal: NutritionGoal.lose, weeklyChange: -0.5), training: false);
      final result = forecast(NutritionGoal.lose, days);
      expect(result.reducedDays, 0);
      expect(GoalForecast.reducedNote(result), isNull);
      final maintain = forecast(NutritionGoal.maintain, week(tester(goal: NutritionGoal.maintain, weeklyChange: null)));
      expect(maintain.reducedDays, 0);
    });
  });

  group('Essen gegen Ziel', () {
    test('Testerfall: Zunehmen, gegessen 3.400 kcal unter dem Bedarf – der Hinweis sagt, was fehlt', () {
      final hint = GoalForecast.intakeHint(
        goal: NutritionGoal.gain,
        averageIntake: 3400,
        averageTarget: 3950,
        maintenance: 3650,
      )!;
      expect(hint, contains('Dein Ziel ist Zunehmen, du isst aber im Schnitt 3.400 kcal – weniger als dein Bedarf'));
      expect(hint, contains('etwa 550 kcal mehr am Tag'));
      expect(
        GoalForecast.intakeHint(goal: NutritionGoal.gain, averageIntake: 3950, averageTarget: 3950, maintenance: 3650),
        isNull,
      );
    });

    test('Abnehmen und Halten', () {
      expect(
        GoalForecast.intakeHint(goal: NutritionGoal.lose, averageIntake: 2600, averageTarget: 2000, maintenance: 2500),
        contains('mehr als dein Bedarf'),
      );
      expect(
        GoalForecast.intakeHint(goal: NutritionGoal.lose, averageIntake: 2050, averageTarget: 2000, maintenance: 2500),
        isNull,
      );
      expect(
        GoalForecast.intakeHint(
          goal: NutritionGoal.maintain,
          averageIntake: 2000,
          averageTarget: 2500,
          maintenance: 2500,
        ),
        contains('etwa 500 kcal weniger'),
      );
      expect(
        GoalForecast.intakeHint(
          goal: NutritionGoal.maintain,
          averageIntake: 2450,
          averageTarget: 2500,
          maintenance: 2500,
        ),
        isNull,
      );
    });
  });

  group('Profil', () {
    const body = BodyProfile(weightKilograms: 85, heightCentimeters: 185, age: 30, isFemale: false);

    test('Zieldatum und Tempo: JSON hin und zurück, unlesbare Werte fallen einzeln weg', () {
      const targets = ImprovementTargets(
        targetWeightKilograms: 90,
        targetWeightDate: CalendarDay(2027, 3, 1),
        weightPace: WeightPace.slow,
        restingHeartRate: 52,
      );
      expect(ImprovementTargets.fromJson(targets.toJson()), targets);
      final broken = ImprovementTargets.fromJson({
        'targetWeightKilograms': 90,
        'targetWeightDate': 'morgen',
        'weightPace': 'turbo',
      });
      expect(broken.targetWeightKilograms, 90);
      expect(broken.targetWeightDate, isNull);
      expect(broken.weightPace, isNull);
      // Alte Sicherungen ohne die neuen Felder bleiben lesbar.
      expect(
        ImprovementTargets.fromJson({'targetWeightKilograms': 80, 'weeksToTargetWeight': 12}).weeksToTarget(monday),
        12,
      );
    });

    test('Wochen aus dem Zieldatum (aufgerundet); vorbei = kein Zeitraum', () {
      const targets = ImprovementTargets(targetWeightDate: CalendarDay(2027, 1, 1), weeksToTargetWeight: 30);
      expect(targets.weeksToTarget(monday), 5);
      expect(targets.weeksToTarget(const CalendarDay(2027, 2, 1)), isNull);
      expect(targets.weeksToTarget(null), 30);
    });

    test('selbst gewähltes Ernährungsziel geht vor den Trainingszielen', () {
      final profile = UserProfile(goal: FitnessGoal.loseWeight)
        ..goals = PersonalGoals(primary: TrainingGoal.fatLoss, secondary: const [TrainingGoal.endurance], since: monday)
        ..nutritionGoal = NutritionGoal.gain;
      expect(profile.weightGoal, FitnessGoal.gainWeight);
      expect(profile.intendedNutritionGoal, NutritionGoal.gain);
      expect((profile.copy()..nutritionGoal = null).intendedNutritionGoal, NutritionGoal.lose);
      expect(UserProfile.fromJson(profile.toJson()).nutritionGoal, NutritionGoal.gain);
      expect(UserProfile.fromJson(<String, Object?>{}).nutritionGoal, isNull);
      final assessment = GoalRules.assess(profile, body, today: monday);
      expect(assessment.nutritionGoal, NutritionGoal.gain);
      expect(assessment.weeklyChangePercent, greaterThan(0));
      // KI und Anzeige sehen kein Abnehmen mehr.
      final coaching = GoalRules.coachingProfile(profile, NutritionSettings()..goal = NutritionGoal.gain);
      expect(coaching.goal, FitnessGoal.gainWeight);
      expect(coaching.goals!.primary, isNot(TrainingGoal.fatLoss));
      profile.nutritionGoal = NutritionGoal.maintain;
      expect(GoalRules.assess(profile, body, today: monday).nutritionGoal, NutritionGoal.maintain);
      profile.nutritionGoal = null;
      expect(GoalRules.assess(profile, body, today: monday).nutritionGoal, NutritionGoal.lose);
    });

    test('Tempo-Stufe und Zieldatum bestimmen das Tempo, immer im Korridor', () {
      final profile = UserProfile(goal: FitnessGoal.gainWeight)
        ..targets = const ImprovementTargets(targetWeightKilograms: 90, weightPace: WeightPace.slow);
      expect(GoalRules.assess(profile, body, today: monday).weeklyChangePercent, 0.25);
      profile.targets = const ImprovementTargets(targetWeightKilograms: 90, targetWeightDate: CalendarDay(2027, 1, 4));
      final fast = GoalRules.assess(profile, body, today: monday);
      final paces = EnergyCorridor.paceRange(NutritionGoal.gain, 85);
      expect(fast.weeklyChangePercent, closeTo(paces.max, 1e-9));
      expect(fast.notes.first, contains('Realistisch sind etwa'));
      // Abnehmen „ambitioniert“ (0,75 %) bei 85 kg wären 911 kcal: begrenzt auf 700 kcal.
      profile
        ..goal = FitnessGoal.loseWeight
        ..targets = const ImprovementTargets(weightPace: WeightPace.ambitious);
      final lose = GoalRules.assess(profile, body, today: monday);
      expect(EnergyCorridor.kilocaloriesPerDay(lose.weeklyChangePercent!, 85), closeTo(-700, 0.5));
    });

    test('Richtungswechsel setzt die Anpassung aus dem Verlauf zurück', () {
      final settings = NutritionSettings()
        ..goal = NutritionGoal.lose
        ..weeklyWeightChangePercent = -0.5
        ..energyAdjustmentKilocalories = -300;
      final gain = GoalRules.assess(UserProfile(goal: FitnessGoal.gainWeight), body, today: monday);
      GoalRules.apply(gain, settings);
      expect(settings.goal, NutritionGoal.gain);
      expect(settings.energyAdjustmentKilocalories, 0);
      // Gleiche Richtung: Die Anpassung bleibt.
      settings.energyAdjustmentKilocalories = 150;
      GoalRules.apply(gain, settings);
      expect(settings.energyAdjustmentKilocalories, 150);
    });
  });
}
