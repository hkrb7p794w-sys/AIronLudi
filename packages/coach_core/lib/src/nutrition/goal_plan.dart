import 'dart:math' as math;

import '../calendar/calendar_day.dart';
import '../l10n/l10n.dart';
import '../profile/goal_rules.dart';
import '../units/units.dart';
import '../util/german_format.dart';
import 'nutrient.dart';
import 'nutrition_check.dart';
import 'nutrition_planner.dart';
import 'nutrition_settings.dart';

/// Korridor der täglichen Energiebilanz je Ernährungsziel (kcal pro Tag, + = Überschuss). Er sorgt dafür, dass Ziel,
/// Tagesziel und Prognose dieselbe Richtung haben und das Tempo realistisch bleibt:
///
/// - Zunehmen: +200 bis +500 kcal, höchstens 0,5 % des Körpergewichts pro Woche (Iraki et al. 2019) – mehr baut vor
///   allem Fett auf.
/// - Abnehmen: −300 bis −700 kcal, höchstens 1 % pro Woche (Garthe et al. 2011) und ein Viertel des Bedarfs; wer
///   leicht ist, mindestens 0,5 % statt 300 kcal. Die Untergrenzen (Grundumsatz, Energieverfügbarkeit) gelten weiter
///   (`NutritionPlanner`).
/// - Umformen: −100 bis −300 kcal (kleines Defizit, Muskelaufbau soll weiter gelingen).
/// - Halten: 0; eigene Makroziele höchstens ±10 % um den Bedarf.
///
/// 7.700 kcal je kg Körpergewebe sind eine Näherung (Hall et al. 2011); die App steuert anhand der Waage nach.
abstract final class EnergyCorridor {
  static const kilocaloriesPerKilogram = 7700.0;
  static const minimumSurplus = 200.0;
  static const maximumSurplus = 500.0;
  static const minimumDeficit = 300.0;
  static const maximumDeficit = 700.0;
  static const recompositionMinimumDeficit = 100.0;
  static const recompositionMaximumDeficit = 300.0;

  /// Toleranz beim Halten (eigene Makroziele) in % des Bedarfs je Tag. Feste Gramm gelten an Tagen mit und ohne
  /// Training, deren Bedarf um 15–20 % auseinanderliegt; enger würde fast jeder Tag korrigiert.
  static const maintainBandPercent = 10.0;

  /// Höchstens ein Viertel Defizit (wie bisher im Planer).
  static const maximumDeficitShare = 0.25;

  /// kcal pro Tag für eine Änderung von [weeklyPercent] % des Körpergewichts pro Woche (Vorzeichen bleibt).
  static double kilocaloriesPerDay(double weeklyPercent, double weightKilograms) =>
      weeklyPercent / 100 * weightKilograms * kilocaloriesPerKilogram / 7;

  /// % des Körpergewichts pro Woche für eine Bilanz von [kilocalories] pro Tag (Vorzeichen bleibt).
  static double weeklyPercent(double kilocalories, double weightKilograms) =>
      weightKilograms <= 0 ? 0 : kilocalories * 7 / kilocaloriesPerKilogram / weightKilograms * 100;

  /// Grenzen der täglichen Bilanz für [goal] bei [weightKilograms]. Die Prozent-Obergrenzen aus `GoalRules` haben
  /// Vorrang: Wer sehr leicht ist, bekommt auch weniger als den Mindestbetrag.
  static ({double min, double max}) range(NutritionGoal goal, double weightKilograms) {
    switch (goal) {
      case NutritionGoal.gain:
        final cap = kilocaloriesPerDay(GoalRules.maxGainPercentPerWeek, weightKilograms);
        return (min: math.min(minimumSurplus, cap), max: math.min(maximumSurplus, cap));
      case NutritionGoal.lose:
        final cap = kilocaloriesPerDay(GoalRules.maxLossPercentPerWeek, weightKilograms);
        // Wer leicht ist, darf langsamer abnehmen: Mindestdefizit höchstens 0,5 % pro Woche.
        final least = kilocaloriesPerDay(GoalRules.defaultLossPercentPerWeek, weightKilograms);
        return (min: -math.min(maximumDeficit, cap), max: -math.min(minimumDeficit, least));
      case NutritionGoal.recomposition:
        return (min: -recompositionMaximumDeficit, max: -recompositionMinimumDeficit);
      case NutritionGoal.maintain:
        return (min: 0, max: 0);
    }
  }

  /// Tägliche Bilanz des Ziels: aus dem Wochentempo [weeklyChangePercent] (negativ = abnehmen) oder – ohne Tempo –
  /// aus [fallbackKilocalories], begrenzt auf den Korridor. Ein Tempo gegen die Richtung des Ziels zählt nicht.
  static double balance(
    NutritionGoal goal, {
    required double? weeklyChangePercent,
    required double weightKilograms,
    required double fallbackKilocalories,
  }) {
    if (goal == NutritionGoal.maintain) return 0;
    final rate = weeklyChangePercent;
    final raw = rate != null && rate.sign == goal.direction
        ? kilocaloriesPerDay(rate, weightKilograms)
        : fallbackKilocalories;
    final bounds = range(goal, weightKilograms);
    return math.min(math.max(raw, bounds.min), bounds.max);
  }

  /// Wochentempo (Betrag in %), das der Korridor höchstens bzw. mindestens zulässt.
  static ({double min, double max}) paceRange(NutritionGoal goal, double weightKilograms) {
    final bounds = range(goal, weightKilograms);
    final a = weeklyPercent(bounds.min, weightKilograms).abs();
    final b = weeklyPercent(bounds.max, weightKilograms).abs();
    return (min: math.min(a, b), max: math.max(a, b));
  }
}

/// Bewertung eines Zeitplans aus Zielgewicht und Zeitraum.
enum TimelineVerdict {
  /// Gesund und realistisch.
  fine,

  /// Schneller als der Korridor zulässt: Die App plant langsamer, das Ziel dauert länger.
  tooFast,

  /// Langsamer als das kleinste sinnvolle Tempo: Die App plant mit dem Mindestbetrag, das Ziel kommt früher.
  tooSlow,

  /// Zielgewicht passt nicht zur Richtung (z. B. Zunehmen, aber Zielgewicht darunter).
  wrongDirection,

  /// Zielgewicht unter BMI 18,5: Die App plant höchstens bis zur Untergrenze.
  belowHealthyWeight,
}

/// Ergebnis von [GoalTimeline.check].
final class GoalTimelineCheck {
  const GoalTimelineCheck({
    required this.verdict,
    required this.requiredWeeklyPercent,
    required this.requiredDailyKilocalories,
    required this.plannedWeeklyPercent,
    required this.plannedDailyKilocalories,
    required this.realisticWeeks,
    required this.realisticDay,
    required this.fastestWeeks,
    required this.message,
  });

  final TimelineVerdict verdict;

  /// Tempo, das der Wunsch verlangt (% pro Woche, negativ = abnehmen).
  final double requiredWeeklyPercent;

  /// Tägliche Bilanz, die der Wunsch verlangt (kcal, negativ = Defizit).
  final double requiredDailyKilocalories;

  /// Tempo, mit dem die App plant (im Korridor).
  final double plannedWeeklyPercent;
  final double plannedDailyKilocalories;

  /// Realistischer Zeitraum (moderates Tempo) bzw. der schnellste gesunde (höchstes Tempo im Korridor).
  final int? realisticWeeks;
  final CalendarDay? realisticDay;
  final int? fastestWeeks;

  /// Ein Satz für die Anzeige (leer, wenn alles passt).
  final String message;

  bool get isFine => verdict == TimelineVerdict.fine;
}

/// Prüft Zielgewicht + Zeitraum: welches Tempo und welche tägliche Bilanz das verlangt, ob das gesund ist und
/// welcher Zeitraum realistisch wäre.
abstract final class GoalTimeline {
  /// Wochen bis zum Zielgewicht bei [weeklyPercent] % pro Woche (Betrag), gerechnet wie die Prognose
  /// (Tempo in % des jeweils aktuellen Gewichts).
  static int? weeksAt(double weeklyPercent, {required double currentKilograms, required double targetKilograms}) {
    if (weeklyPercent <= 0 || currentKilograms <= 0 || targetKilograms <= 0) return null;
    final factor = targetKilograms < currentKilograms ? 1 - weeklyPercent / 100 : 1 + weeklyPercent / 100;
    if (factor <= 0) return null;
    return math.max(1, (math.log(targetKilograms / currentKilograms) / math.log(factor)).ceil());
  }

  /// Gesunde Untergrenze des Gewichts (BMI 18,5) auf 0,1 kg aufgerundet.
  static double floorKilograms(double heightCentimeters) {
    final meters = heightCentimeters / 100;
    return meters > 0 ? (GoalRules.minimumBMI * meters * meters * 10).ceilToDouble() / 10 : 0;
  }

  static GoalTimelineCheck? check({
    required NutritionGoal goal,
    required double currentKilograms,
    required double targetKilograms,
    required int weeks,
    required double heightCentimeters,
    required CalendarDay today,
  }) {
    if (!goal.hasPace || currentKilograms <= 0 || targetKilograms <= 0 || weeks <= 0) return null;
    final kg = GermanFormat.decimal;
    final difference = targetKilograms - currentKilograms;
    if (difference.sign != goal.direction || difference.abs() < 0.05) {
      return GoalTimelineCheck(
        verdict: TimelineVerdict.wrongDirection,
        requiredWeeklyPercent: 0,
        requiredDailyKilocalories: 0,
        plannedWeeklyPercent: 0,
        plannedDailyKilocalories: 0,
        realisticWeeks: null,
        realisticDay: null,
        fastestWeeks: null,
        message: tr(
          'Dein Zielgewicht ({0} kg) liegt nicht {1} '
          'deinem Gewicht ({2} kg). Wähle ein anderes Zielgewicht oder „Halten“.',
          [kg(targetKilograms), goal == NutritionGoal.lose ? tr('unter') : tr('über'), kg(currentKilograms)],
        ),
      );
    }
    final floor = floorKilograms(heightCentimeters);
    final belowFloor = goal == NutritionGoal.lose && targetKilograms < floor;
    final target = belowFloor ? floor : targetKilograms;
    if (belowFloor && target >= currentKilograms) {
      return GoalTimelineCheck(
        verdict: TimelineVerdict.belowHealthyWeight,
        requiredWeeklyPercent: 0,
        requiredDailyKilocalories: 0,
        plannedWeeklyPercent: 0,
        plannedDailyKilocalories: 0,
        realisticWeeks: null,
        realisticDay: null,
        fastestWeeks: null,
        message: tr(
          'Du liegst schon an der gesunden Untergrenze (BMI 18,5, {0} kg). Abnehmen ist nicht sinnvoll – '
          'wähle „Halten“.',
          [kg(floor)],
        ),
      );
    }
    // Tempo in % des jeweils aktuellen Gewichts, das in [weeks] Wochen ans Ziel führt.
    final required = (math.pow(target / currentKilograms, 1 / weeks).toDouble() - 1) * 100;
    final requiredKcal = EnergyCorridor.kilocaloriesPerDay(required, currentKilograms);
    final paces = EnergyCorridor.paceRange(goal, currentKilograms);
    final magnitude = required.abs();
    final planned = math.min(math.max(magnitude, paces.min), paces.max);
    final moderate = math.min(math.max(WeightPace.moderate.percent(goal)!, paces.min), paces.max);
    final realistic = weeksAt(moderate, currentKilograms: currentKilograms, targetKilograms: target);
    final fastest = weeksAt(paces.max, currentKilograms: currentKilograms, targetKilograms: target);
    final plannedWeeks = weeksAt(planned, currentKilograms: currentKilograms, targetKilograms: target);
    final verb = goal == NutritionGoal.lose ? tr('Defizit') : tr('Überschuss');
    final amount = Units.text('${GermanFormat.decimal(difference.abs())} kg');
    final need = tr(
      'Für {0} in {1} Wochen bräuchtest du täglich etwa {2} kcal {3} '
      '({4} % pro Woche).',
      [amount, weeks, _kcal(requiredKcal.abs()), verb, GermanFormat.number(_round2(magnitude))],
    );
    final TimelineVerdict verdict;
    final String message;
    if (magnitude > paces.max + 1e-9) {
      verdict = TimelineVerdict.tooFast;
      final limit = goal == NutritionGoal.lose
          ? tr(
              'Gesund sind höchstens {0} kcal Defizit '
              '({1} % pro Woche)',
              [_kcal(-EnergyCorridor.range(goal, currentKilograms).min), GermanFormat.number(_round2(paces.max))],
            )
          : tr(
              'Mehr als {0} kcal Überschuss '
              '({1} % pro Woche) baut vor allem Fett auf',
              [_kcal(EnergyCorridor.range(goal, currentKilograms).max), GermanFormat.number(_round2(paces.max))],
            );
      message = tr(
        '{0} {1}. Realistisch sind etwa {2} Wochen'
        '{3}. Die App begrenzt auf '
        'das höchste gesunde Tempo; wann du damit am Ziel bist, zeigt die Vorschau.',
        [
          need,
          limit,
          realistic ?? fastest,
          realistic == null ? '' : tr(' (bis {0})', [GermanFormat.date(today.adding(realistic * 7))]),
        ],
      );
    } else if (magnitude < paces.min - 1e-9) {
      verdict = TimelineVerdict.tooSlow;
      message = tr(
        '{0} Das ist weniger als das kleinste sinnvolle Tempo – die App plant mit '
        '{1} kcal {2}, dann bist du nach etwa '
        '{3} Wochen am Ziel und die App hält ab dann dein Gewicht.',
        [need, _kcal(EnergyCorridor.kilocaloriesPerDay(paces.min, currentKilograms)), verb, plannedWeeks],
      );
    } else {
      verdict = belowFloor ? TimelineVerdict.belowHealthyWeight : TimelineVerdict.fine;
      message = '';
    }
    final floorNote = belowFloor
        ? tr('Dein Zielgewicht läge unter BMI 18,5 – die App plant höchstens bis {0} kg.', [kg(floor)])
        : '';
    return GoalTimelineCheck(
      verdict: verdict,
      requiredWeeklyPercent: required,
      requiredDailyKilocalories: requiredKcal,
      plannedWeeklyPercent: planned * goal.direction,
      plannedDailyKilocalories: EnergyCorridor.kilocaloriesPerDay(planned * goal.direction, currentKilograms),
      realisticWeeks: realistic,
      realisticDay: realistic == null ? null : today.adding(realistic * 7),
      fastestWeeks: fastest,
      message: [message, floorNote].where((text) => text.isNotEmpty).join(' '),
    );
  }

  static String _kcal(double value) => GermanFormat.grouped((value / 10).round() * 10);

  static double _round2(double value) => (value * 100).roundToDouble() / 100;
}

/// Ergebnis der Zielprognose.
final class GoalForecastResult {
  const GoalForecastResult({
    required this.goal,
    required this.averageTarget,
    required this.averageMaintenance,
    required this.weeklyKilograms,
    required this.weeklyPercent,
    required this.capped,
    required this.points,
    required this.target,
    required this.weeksToTarget,
    required this.targetDay,
    required this.floorKilograms,
    required this.reducedDays,
    required this.safetyLimited,
  });

  final NutritionGoal goal;

  /// Ø Tagesziel und Ø Bedarf (mit Anpassung aus dem Verlauf) der Woche (kcal).
  final double averageTarget;
  final double averageMaintenance;

  /// Erwartete Änderung pro Woche (kg bzw. % des Körpergewichts, negativ = Abnahme).
  final double weeklyKilograms;
  final double weeklyPercent;

  /// Physiologisch begrenzt (höchstens 1 % ab, 0,5 % zu).
  final bool capped;
  final List<ForecastPoint> points;

  /// Zielgewicht, wie es die App ansteuert (beim Abnehmen nie unter BMI 18,5).
  final double? target;
  final int? weeksToTarget;
  final CalendarDay? targetDay;

  /// Untergrenze (BMI 18,5).
  final double floorKilograms;

  /// Tage der Woche mit kleinerem oder ohne Defizit: moderate und harte Trainingstage („fuel for the work“) und Tage,
  /// an denen eine Untergrenze (Grundumsatz, 30 kcal/kg fettfreie Masse) das Defizit verkleinert.
  final int reducedDays;

  /// Eine Untergrenze (Grundumsatz, Energieverfügbarkeit) hob das Ziel über den Bedarf: kein Defizit möglich.
  final bool safetyLimited;

  /// Ø tägliche Bilanz (kcal, + = Überschuss).
  double get dailyBalance => averageTarget - averageMaintenance;
}

/// Prognose aus den tatsächlichen Tageszielen der kommenden Woche: Ø Tagesziel gegen Ø Bedarf (mit Anpassung aus dem
/// Verlauf) → kg pro Woche, Verlauf nach 4, 8 und 12 Wochen und Datum, an dem das Zielgewicht erreicht ist. Weil sie
/// dieselben Zahlen nutzt wie die Tagesziele, passt sie immer zum Ziel: Zunehmen zeigt nie eine Abnahme, Abnehmen nie
/// eine Zunahme. Anders als `WeightForecast` zählt sie mit, dass an harten Trainingstagen kein Defizit gilt.
abstract final class GoalForecast {
  static const horizons = [4, 8, 12];

  static GoalForecastResult? compute({
    required NutritionGoal goal,
    required List<NutritionTargets> week,
    required double currentKilograms,
    required double heightCentimeters,
    required double? targetKilograms,
    required CalendarDay today,
  }) {
    if (week.isEmpty || currentKilograms <= 0) return null;
    final averageTarget = week.fold(0.0, (sum, day) => sum + (day.values[Nutrient.kcal] ?? 0)) / week.length;
    final averageMaintenance = week.fold(0.0, (sum, day) => sum + day.adjustedMaintenanceKilocalories) / week.length;
    final raw = (averageTarget - averageMaintenance) * 7 / EnergyCorridor.kilocaloriesPerKilogram;
    final maxLoss = GoalRules.maxLossPercentPerWeek / 100 * currentKilograms;
    final maxGain = GoalRules.maxGainPercentPerWeek / 100 * currentKilograms;
    final weekly = raw.clamp(-maxLoss, maxGain).toDouble();
    final percent = weekly / currentKilograms * 100;
    final floor = GoalTimeline.floorKilograms(heightCentimeters);
    final target = targetKilograms == null
        ? null
        : (goal.direction < 0 ? math.max(targetKilograms, floor) : targetKilograms);
    double weight(int weeks) {
      var value = currentKilograms * math.pow(1 + percent / 100, weeks);
      // Am Zielgewicht hält die App das Gewicht; beim Abnehmen nie unter BMI 18,5.
      if (target != null && percent < 0 && target < currentKilograms) value = math.max(value, target);
      if (target != null && percent > 0 && target > currentKilograms) value = math.min(value, target);
      if (percent < 0) value = math.max(value, math.min(floor, currentKilograms));
      return value;
    }

    int? weeksToTarget;
    if (target != null && percent.abs() >= 0.01 && (target - currentKilograms).sign == percent.sign) {
      weeksToTarget = GoalTimeline.weeksAt(percent.abs(), currentKilograms: currentKilograms, targetKilograms: target);
    }
    return GoalForecastResult(
      goal: goal,
      averageTarget: averageTarget.roundToDouble(),
      averageMaintenance: averageMaintenance.roundToDouble(),
      weeklyKilograms: (weekly * 100).roundToDouble() / 100,
      weeklyPercent: (percent * 100).roundToDouble() / 100,
      capped: weekly != raw,
      points: [
        for (final weeks in horizons)
          ForecastPoint(
            weeks: weeks,
            day: today.adding(weeks * 7),
            kilograms: (weight(weeks) * 10).roundToDouble() / 10,
          ),
      ],
      target: target,
      weeksToTarget: weeksToTarget,
      targetDay: weeksToTarget == null ? null : today.adding(weeksToTarget * 7),
      floorKilograms: floor,
      reducedDays: goal.direction < 0
          ? week.where((day) => day.dayType.goalScale < 1 || day.energyAvailabilityFloorApplied).length
          : 0,
      safetyLimited: week.any((day) => day.safetyLimited),
    );
  }

  /// Hinweis, wenn das tatsächliche Essen dem Ziel widerspricht – z. B. Ziel „Zunehmen“, gegessen wird aber weniger
  /// als der Bedarf: Dann zeigt „Wenn du weiter so isst“ eine Abnahme, und die Person soll sehen, warum. `null`, wenn
  /// Essen und Ziel zusammenpassen.
  static String? intakeHint({
    required NutritionGoal goal,
    required double averageIntake,
    required double averageTarget,
    required double maintenance,
  }) {
    final balance = averageIntake - maintenance;
    final gap = averageTarget - averageIntake;
    final intake = formatKilocalories(averageIntake);
    final need = formatKilocalories(maintenance);
    final target = formatKilocalories(averageTarget);
    final difference = formatKilocalories(gap.abs());
    switch (goal) {
      case NutritionGoal.gain:
        if (balance >= EnergyCorridor.minimumSurplus / 2 || gap < 100) return null;
        return tr(
          'Dein Ziel ist Zunehmen, du isst aber im Schnitt {0} kcal – '
          '{1} dein Bedarf ({2} kcal). Dein Tagesziel liegt bei '
          'Ø {3} kcal: etwa {4} kcal mehr am Tag.',
          [intake, balance < 0 ? tr('weniger als') : tr('kaum mehr als'), need, target, difference],
        );
      case NutritionGoal.lose || NutritionGoal.recomposition:
        if (balance <= -50 || gap > -100) return null;
        return tr(
          'Dein Ziel ist {0}, du isst aber im Schnitt {1} kcal – '
          '{2} dein Bedarf ({3} kcal). Dein Tagesziel liegt bei '
          'Ø {4} kcal: etwa {5} kcal weniger am Tag.',
          [goal.shortLabel, intake, balance > 0 ? tr('mehr als') : tr('etwa so viel wie'), need, target, difference],
        );
      case NutritionGoal.maintain:
        if (balance.abs() <= EnergyCorridor.maintainBandPercent / 100 * maintenance || gap.abs() < 100) return null;
        return tr(
          'Zum Halten liegt dein Tagesziel bei Ø {0} kcal; du isst im Schnitt etwa {1} kcal '
          '{2}.',
          [target, difference, gap > 0 ? tr('weniger') : tr('mehr')],
        );
    }
  }

  /// Ein Satz zum Verlauf, z. B. „Etwa +0,3 kg pro Woche – in 8 Wochen etwa 87,4 kg.“
  /// Warum der Schnitt unter dem gewählten Tempo liegt (nur beim Ab-/Umformen), sonst `null`.
  static String? reducedNote(GoalForecastResult result) {
    final days = result.reducedDays;
    if (days == 0) return null;
    return tr(
      '{0} ist das Defizit kleiner oder '
      'entfällt (Energie fürs Training, Mindestenergie) – deshalb liegt der Schnitt unter dem gewählten Tempo.',
      [
        days >= 7 ? tr('An allen Tagen') : (days == 1 ? tr('An 1 Tag') : tr('An {0} Tagen', [days])),
      ],
    );
  }

  /// Hinweis, wenn die Tagesziele das Zielgewicht deutlich später erreichen als am gewählten Zieldatum [chosen] – damit
  /// „Passt“ beim Zieldatum und das Datum der Vorschau sich nicht widersprechen. `null`, wenn es zusammenpasst.
  static String? lateNote(GoalForecastResult result, {required CalendarDay chosen}) {
    final (target, day) = (result.target, result.targetDay);
    if (target == null || day == null || chosen.daysUntil(day) <= 7) return null;
    return tr(
      'Mit diesen Tageszielen bist du etwa am {0} bei {1} kg – '
      'später als gewählt: Energie fürs Training und Untergrenzen verkleinern das Defizit an manchen Tagen.',
      [GermanFormat.date(day), GermanFormat.decimal(target)],
    );
  }

  static String sentence(GoalForecastResult result) {
    final change = result.weeklyKilograms;
    final eight = result.points.firstWhere((point) => point.weeks == 8, orElse: () => result.points.last);
    if (change.abs() < 0.05) {
      return tr('Dein Gewicht bleibt etwa gleich ({0} kg in {1} Wochen).', [
        GermanFormat.decimal(eight.kilograms),
        eight.weeks,
      ]);
    }
    final sign = change > 0 ? '+' : '−';
    return tr(
      'Etwa {0}{1} kg pro Woche – in {2} Wochen etwa '
      '{3} kg.',
      [sign, GermanFormat.number(change.abs()), eight.weeks, GermanFormat.decimal(eight.kilograms)],
    );
  }
}

/// Ganze kcal mit Tausenderpunkt, gerundet auf 10 (für Texte).
String formatKilocalories(double value) => GermanFormat.grouped((value / 10).round() * 10);
