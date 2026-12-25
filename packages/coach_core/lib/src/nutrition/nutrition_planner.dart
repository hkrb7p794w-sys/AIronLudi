import 'dart:math' as math;

import 'package:collection/collection.dart';

import '../calendar/calendar_day.dart';
import '../coach/recovery_level.dart';
import '../coach/template_item.dart';
import '../endurance/endurance_plan.dart';
import '../garmin/garmin_activity.dart';
import '../garmin/garmin_profile.dart';
import '../garmin/strength_duplicates.dart';
import '../l10n/l10n.dart';
import '../profile/goal_rules.dart';
import '../profile/session_match.dart';
import '../util/german_format.dart';
import 'goal_plan.dart';
import 'nutrient.dart';
import 'nutrition_settings.dart';

final class DayClassification {
  const DayClassification({
    required this.type,
    required this.enduranceMinutes,
    required this.trainingMinutes,
    required this.trainingLoad,
  });

  final DayType type;
  final double enduranceMinutes;
  final double trainingMinutes;
  final double trainingLoad;
}

enum TargetsSource {
  garmin('Garmin'),
  planned('Wochenplan'),
  none('keine Daten');

  const TargetsSource(this.rawValue);

  final String rawValue;
}

final class NutritionTargets {
  const NutritionTargets({
    required this.values,
    required this.dayType,
    required this.source,
    required this.classification,
    required this.profile,
    required this.basalMetabolicRate,
    required this.exerciseKilocalories,
    this.maintenanceKilocalories = 0,
    this.adjustedMaintenanceKilocalories = 0,
    this.goal = NutritionGoal.maintain,
    this.weeklyChangePercent,
    this.safetyLimited = false,
    required this.proteinPerKilogram,
    required this.referenceWeightKilograms,
    required this.energyAvailabilityFloorApplied,
    this.customMacros = false,
    this.macroNotes = const [],
  });

  final NutrientValues values;
  final DayType dayType;
  final TargetsSource source;
  final DayClassification classification;
  final BodyProfile profile;
  final double basalMetabolicRate;
  final double exerciseKilocalories;

  /// Bedarf des Tages ohne Ziel, Anpassungen und eigene Makros: Grundumsatz × PAL + Training (netto). Vergleichswert
  /// für den gemessenen Verbrauch (`Expenditure`).
  final double maintenanceKilocalories;

  /// Bedarf mit der übernommenen Anpassung aus dem Verlauf (gemessener Verbrauch bzw. Abweichung vom Plan): der
  /// Bedarf, auf den sich Ziel, Bilanz und Prognose beziehen. Ohne Anpassung gleich [maintenanceKilocalories].
  final double adjustedMaintenanceKilocalories;

  /// Ziel nach den Schutzgrenzen (z. B. „Halten“ statt „Abnehmen“ unter BMI 18,5).
  final NutritionGoal goal;

  /// Wochentempo nach den Schutzgrenzen (negativ = abnehmen), `null` = Standard des Ziels.
  final double? weeklyChangePercent;

  /// Eine Untergrenze (Grundumsatz, Energieverfügbarkeit) hob das Ziel beim Ab-/Umformen über den Bedarf: an diesem
  /// Tag ist kein Defizit möglich. Die Anzeige sagt das, statt still „Abnehmen“ zu versprechen.
  final bool safetyLimited;

  /// Tägliche Bilanz des Tagesziels gegen den Bedarf mit Anpassung (kcal, + = Überschuss).
  double get balanceKilocalories => (values[Nutrient.kcal] ?? 0) - adjustedMaintenanceKilocalories;

  final double proteinPerKilogram;

  /// Gewicht, auf das sich Protein und Kohlenhydrate beziehen (ab BMI 30 weniger als das Körpergewicht).
  final double referenceWeightKilograms;

  /// `true`, wenn die Energie auf 30 kcal/kg fettfreie Masse angehoben wurde (REDs-Schwelle).
  final bool energyAvailabilityFloorApplied;

  /// Eigene Makroziele angewandt (Einstellungen › Ernährung).
  final bool customMacros;

  /// Was die Regeln an den eigenen Makrozielen geändert haben (Mindestenergie, Mindestfett).
  final List<String> macroNotes;
}

/// Tagesziele der Ernährung (Port von `NutritionPlanner`, ursprünglich `ernaehrung/app/targets.py`).
///
/// - Energie: Grundumsatz nach Mifflin-St Jeor (1990) × PAL ohne Sport + Netto-kcal der Aktivitäten (abzüglich
///   Grundbedarf × PAL für deren Dauer) = Bedarf; dazu die übernommene Anpassung aus dem Verlauf. Die Bilanz des Ziels
///   liegt im Korridor (`EnergyCorridor`): Zunehmen +200 bis +500 kcal an jedem Tag, Abnehmen −300 bis −700 kcal
///   nach Tagestyp, höchstens ein Viertel, nie unter Grundumsatz und 30 kcal/kg fettfreier Masse. Die Richtung des
///   Ziels gilt an jedem Tag: Zunehmen nie unter, Ab-/Umformen nie über dem Bedarf (außer die Untergrenze verlangt es).
/// - Kohlenhydrate je kg nach Tagestyp (Thomas, Erdman & Burke 2016), Protein je Ziel, Fett als Rest (20–35 % der
///   Energie, ACSM 2016). Die kcal sind genau 4 × Protein + 4 × Kohlenhydrate + 9 × Fett (ganze Gramm).
/// - Mikronährstoffe, Ballaststoffe: DGE-Referenzwerte 25 bis < 51 Jahre; Jod 150 µg (DGE/ÖGE 2025); Omega-3
///   EPA+DHA 250 mg (EFSA 2012).
/// - Flüssigkeit ~35 ml/kg + ~0,6 l je Stunde Ausdauer (ACSM 2016).
abstract final class NutritionPlanner {
  static const enduranceKeys = [
    'running', 'cycling', 'swimming', 'lap_swimming', 'open_water', 'trail', 'treadmill', 'virtual_ride', //
    'indoor_cycling', 'rowing', 'elliptical', 'cross_country', 'hiking', 'multi_sport', 'triathlon', 'road_biking', //
    'mountain_biking', 'gravel',
  ];
  static const strengthKeys = [
    'strength', 'fitness_equipment', 'hiit', 'yoga', 'pilates', 'training', 'climb', 'boulder', 'crossfit', //
    'boxing', 'martial', 'dance', 'tennis', 'squash', 'badminton', 'soccer', 'basketball', 'volleyball',
  ];

  /// Fett in g je kg Referenzgewicht mindestens (untere Praxisgrenze der Sporternährung, 0,7–1 g/kg): Bei großem
  /// Defizit lägen 20 % der Energie sonst bei rund 0,6 g/kg.
  static const minimumFatPerKilogram = 0.7;

  /// Natrium-Richtwert ohne Training (DGE-Schätzwert); dazu kommt der Schweißverlust (`compute`).
  static const sodiumBase = 1500.0;

  static Map<Nutrient, double> micro({required bool isFemale, required int age}) => {
    Nutrient.sodium: sodiumBase,
    Nutrient.potassium: 4000,
    Nutrient.magnesium: isFemale ? 300 : 350,
    Nutrient.calcium: age < 19 ? 1200 : 1000,
    // DGE/ÖGE 2024: Frauen vor der Menopause 16 mg, danach 14 mg (ab 51 Jahren angenommen), Männer 11 mg.
    Nutrient.iron: isFemale ? (age >= 51 ? 14 : 16) : 11,
    Nutrient.zinc: isFemale ? 8 : 14,
    Nutrient.vitaminD: 20,
    Nutrient.vitaminB12: 4,
    Nutrient.vitaminC: isFemale ? 95 : 110,
    Nutrient.fiber: 30,
    Nutrient.iodine: 150,
    Nutrient.omega3: 250,
  };

  static double mifflinStJeor(BodyProfile profile) {
    final base = 10 * profile.weightKilograms + 6.25 * profile.heightCentimeters - 5 * profile.age;
    return base + (profile.isFemale ? -161 : 5);
  }

  static bool isEndurance(String? typeKey) {
    final key = typeKey?.toLowerCase() ?? '';
    return enduranceKeys.any(key.contains) && !key.contains('walking');
  }

  static bool isStrength(String? typeKey) {
    final key = typeKey?.toLowerCase() ?? '';
    return strengthKeys.any(key.contains);
  }

  /// Offene Einheiten aus [items]: ohne abgehakte und ohne die, für die in [activities] schon etwas aufgezeichnet ist.
  /// Zugeordnet wird wie bei Soll/Ist ([SessionMatcher]): je Aktivität eine Einheit, erst gleiche Sportart (die längste
  /// Aktivität zuerst), dann andere Ausdauer als Ersatz; unter 15 Minuten zählt eine Aktivität für keine Einheit.
  static List<TemplateItem> openItems(List<TemplateItem> items, List<GarminActivity> activities) {
    final candidates = [
      for (final activity in StrengthDuplicates.removing(activities))
        if ((activity.durationSeconds ?? 0) >= SessionMatcher.minimumSeconds) activity,
    ]..sort((a, b) => (b.durationSeconds ?? 0).compareTo(a.durationSeconds ?? 0));
    bool take(bool Function(ActivitySport sport) fits) {
      final index = candidates.indexWhere((activity) => fits(activity.sport));
      if (index < 0) return false;
      candidates.removeAt(index);
      return true;
    }

    // Abgehakte zuerst: Ihre Aktivität darf keine andere Einheit erledigen.
    final unmatched = [
      for (final item in [...items.where((item) => item.done), ...items.where((item) => !item.done)])
        if (!take(
          (sport) => switch (item.kind) {
            TemplateItemKind.run => sport == ActivitySport.run,
            TemplateItemKind.bike => sport == ActivitySport.bike,
            TemplateItemKind.strength => sport == ActivitySport.strength,
            TemplateItemKind.swimOrLegs => sport == ActivitySport.swim || sport == ActivitySport.strength,
            TemplateItemKind.optional => sport == ActivitySport.other,
          },
        ))
          item,
    ];
    return [
      for (final item in unmatched)
        if (!item.done &&
            !((item.kind == TemplateItemKind.run ||
                    item.kind == TemplateItemKind.bike ||
                    item.kind == TemplateItemKind.swimOrLegs) &&
                take(
                  (sport) => sport == ActivitySport.run || sport == ActivitySport.bike || sport == ActivitySport.swim,
                )))
          item,
    ];
  }

  /// Einheiten des Tages aus Wochenplan ([schedule]) und Ausdauerplan ([endurance]). Der Ausdauerplan geht vor: Seine
  /// Einheiten ersetzen die des Wochenplans in derselben Sportart; ausgefallene fallen weg.
  static List<TemplateItem> withEndurance(List<TemplateItem> schedule, List<PlanSlot> endurance) {
    final slots = endurance.where((slot) => !slot.current.isRest).toList();
    TemplateItemKind kind(PlanSlot slot) => switch (slot.current.sport) {
      EnduranceSport.run => TemplateItemKind.run,
      EnduranceSport.bike => TemplateItemKind.bike,
      EnduranceSport.swim => TemplateItemKind.swimOrLegs,
    };
    final replaced = slots.map(kind).toSet();
    return [
      for (final item in schedule)
        if (!replaced.contains(item.kind)) item,
      for (final slot in slots)
        if (slot.status != SlotStatus.missed)
          TemplateItem(
            kind: kind(slot),
            text: slot.current.title,
            done: slot.status == SlotStatus.completed,
            minutes: slot.current.minutes,
            plannedType: _dayType(
              endurance: slot.current.minutes.toDouble(),
              total: slot.current.minutes.toDouble(),
              load: slot.current.load,
            ),
          ),
    ];
  }

  static DayType _dayType({required double endurance, required double total, required double load}) {
    if (endurance >= 240) return DayType.veryHard;
    if (endurance >= 90 || load >= 150) return DayType.hard;
    if (endurance >= 45 || total >= 75 || load >= 80) return DayType.moderate;
    return total >= 20 ? DayType.light : DayType.restDay;
  }

  static DayClassification classify(List<GarminActivity> activities) {
    double minutes(GarminActivity activity) => (activity.durationSeconds ?? 0) / 60;
    final endurance = activities.where((activity) => isEndurance(activity.typeKey)).map(minutes).sum;
    final total = activities
        .where((activity) => isEndurance(activity.typeKey) || isStrength(activity.typeKey))
        .map(minutes)
        .sum;
    final load = activities.map((activity) => activity.trainingLoad).nonNulls.sum;
    final type = _dayType(endurance: endurance, total: total, load: load.toDouble());
    return DayClassification(
      type: type,
      enduranceMinutes: endurance.roundToDouble(),
      trainingMinutes: total.roundToDouble(),
      trainingLoad: load.roundToDouble(),
    );
  }

  /// Erwarteter Tagestyp aus dem Wochenplan, solange noch keine Aktivität aufgezeichnet ist – Kohlenhydrate gehören
  /// vor die Einheit (Impey et al. 2018).
  static DayType? plannedDayType(List<TemplateItem> items) {
    final types = items.map((item) {
      if (item.plannedType != null) return item.plannedType;
      final text = item.text.toLowerCase();
      if (['lange', 'longrun', 'koppel', 'renn'].any(text.contains)) return DayType.hard;
      return switch (item.kind) {
        TemplateItemKind.bike || TemplateItemKind.run => DayType.moderate,
        TemplateItemKind.strength || TemplateItemKind.swimOrLegs => DayType.light,
        TemplateItemKind.optional => null,
      };
    }).nonNulls;
    return maxBy(types, (DayType type) => type.index);
  }

  static NutritionTargets compute({
    required List<GarminActivity> activities,
    required List<TemplateItem> planItems,
    required NutritionSettings settings,
    required GarminProfile? garminProfile,
    required CalendarDay day,
    required bool hasGarminData,
    RecoveryLevel? recovery,
  }) {
    final profile = settings.profile(garminProfile, on: day);
    final weight = profile.weightKilograms;
    // Schutzgrenzen gelten hier, damit kein Pfad sie umgeht (Wägung, Anpassung, Saisonmodus, Altdaten).
    var goal = settings.goal;
    var weeklyChange = settings.weeklyWeightChangePercent;
    var adjustment = settings.energyAdjustmentKilocalories;
    switch (GoalRules.weightGuard(settings, profile)) {
      case WeightGoalGuard.free:
        break;
      case WeightGoalGuard.noTargets:
        goal = NutritionGoal.maintain;
        weeklyChange = null;
        adjustment = 0;
      case WeightGoalGuard.noDeficit:
        if (profile.age < GoalRules.minimumAge || goal.adjustPercent < 0 || (weeklyChange ?? 0) < 0) {
          goal = NutritionGoal.maintain;
          weeklyChange = null;
        }
        adjustment = math.max(adjustment, 0);
    }
    // Die Anpassung aus dem Verlauf kalibriert den Bedarf (gemessener Verbrauch bzw. Abweichung vom Plan): Ziel,
    // Bilanz und Prognose beziehen sich auf „Bedarf + Anpassung“, nicht auf die Formel allein.
    final calibration = adjustment;
    final dayAdjustment = settings.adjustmentOn(day);
    final classification = classify(activities);
    var dayType = classification.type;
    var source = hasGarminData ? TargetsSource.garmin : TargetsSource.none;
    // Sagt die Ampel „Pause“, wird die geplante Einheit nicht mitgegessen; bei „locker“ höchstens ein leichter Tag.
    // Geplantes zählt, bis es erledigt ist: Nach dem Krafttraining am Morgen gehört die Radfahrt am Abend weiter dazu.
    final open = openItems(planItems, activities);
    var plannedType = plannedDayType(open);
    if (recovery == RecoveryLevel.pause) plannedType = null;
    if (recovery == RecoveryLevel.locker && plannedType != null && plannedType > DayType.light) {
      plannedType = DayType.light;
    }
    // Selbst gewählter Ruhetag: geplante Einheiten zählen nicht mit (aufgezeichnete schon).
    if (dayAdjustment?.kind == DayAdjustmentKind.rest) plannedType = null;
    final countsPlan = plannedType != null && plannedType > DayType.restDay;
    if (countsPlan) {
      if (plannedType > dayType) dayType = plannedType;
      source = TargetsSource.planned;
    }
    final bmr = mifflinStJeor(profile);
    final baseKcal = bmr * settings.activityFactor;
    // Ein Krafttraining, das als Export und als Aufzeichnung der Uhr vorliegt, zählt nur einmal. Netto heißt: abzüglich
    // dessen, was der Grundbedarf × PAL für diese Minuten schon enthält – sonst zählt der Alltag doppelt.
    final baselinePerMinute = baseKcal / 1440;
    var exerciseKcal = StrengthDuplicates.removing(activities).fold<double>(0, (sum, activity) {
      final minutes = (activity.durationSeconds ?? 0) / 60;
      return sum + math.max(0, (activity.calories ?? 0) - baselinePerMinute * minutes);
    });
    if (countsPlan) {
      // Netto-Verbrauch der geplanten Einheit: MET × kg × Stunden abzüglich Grundbedarf × PAL für diese Zeit.
      double net(double met, double minutes) => math.max(0, met * weight * minutes / 60 - baselinePerMinute * minutes);
      final timed = recovery == RecoveryLevel.locker ? <TemplateItem>[] : open.where((item) => item.minutes != null);
      if (timed.isEmpty) {
        exerciseKcal += net(plannedType.plannedMET, plannedType.plannedMinutes);
      } else {
        exerciseKcal += timed.fold<double>(0, (sum, item) {
          final met = item.kind == TemplateItemKind.strength ? DayType.light.plannedMET : DayType.moderate.plannedMET;
          return sum + net(met, (item.minutes ?? 0).toDouble());
        });
      }
    }
    final dayEnergy = baseKcal + exerciseKcal;
    final adjustedMaintenance = dayEnergy + calibration;
    // Bilanz des Ziels im Korridor (`EnergyCorridor`): aus dem Wochentempo (7.700 kcal je kg) oder – ohne Tempo –
    // −15 % (Abnehmen) bzw. −5 % (Umformen) des Tagesbedarfs, +10 % des Bedarfs ohne Sport (Zunehmen). Der Überschuss
    // ist ein fester Betrag je Tag, damit er weder an Trainingstagen verschwindet noch an langen Tagen wächst.
    final fallback = goal.adjustPercent > 0
        ? goal.adjustPercent / 100 * baseKcal
        : goal.adjustPercent / 100 * dayEnergy;
    var goalBalance = EnergyCorridor.balance(
      goal,
      weeklyChangePercent: weeklyChange,
      weightKilograms: weight,
      fallbackKilocalories: fallback,
    );
    // Höchstens ein Viertel Defizit.
    if (goalBalance < 0) goalBalance = math.max(goalBalance, -EnergyCorridor.maximumDeficitShare * dayEnergy);
    // Defizit nach Tagestyp („fuel for the work“): an harten Tagen keins. Ein Überschuss gilt an jedem Tag.
    var dayBalance = goalBalance < 0 ? goalBalance * dayType.goalScale : goalBalance;
    // Refeed: an diesem Tag kein Defizit (Überschuss-Ziele bleiben), die Anpassung aus dem Verlauf nur nach oben.
    final refeed = dayAdjustment?.kind == DayAdjustmentKind.refeed;
    if (refeed) {
      dayBalance = math.max(dayBalance, 0);
      adjustment = math.max(adjustment, 0);
    }
    if (dayAdjustment?.kind == DayAdjustmentKind.custom) adjustment += dayAdjustment!.kilocalories;
    var energy = dayEnergy + dayBalance + adjustment;
    // Höchstens ein Viertel Defizit, auch zusammen mit der Anpassung aus dem Gewichtsverlauf.
    energy = math.max(energy, 0.75 * dayEnergy);
    // Energieverfügbarkeit nie unter 30 kcal/kg fettfreie Masse (IOC-Konsensus REDs 2023) und die Energie nie unter
    // dem Grundumsatz, aber nie über dem Bedarf.
    final bodyFat = settings.bodyFatPercent ?? GoalRules.estimatedBodyFatPercent(profile);
    final fatFreeMass = weight * (1 - bodyFat / 100);
    final energyFloor = math.min(math.max(30 * fatFreeMass + exerciseKcal, bmr), dayEnergy);
    var floorApplied = false;
    if (energy < energyFloor) {
      energy = energyFloor;
      floorApplied = true;
    }
    // Die Richtung des Ziels gilt an jedem Tag, auch mit eigener Tagesänderung: Zunehmen nie unter dem Bedarf,
    // Ab-/Umformen nie darüber (am Refeed-Tag höchstens der Bedarf laut Formel). Verlangt eine Untergrenze mehr,
    // gilt die Untergrenze – und die Anzeige sagt es (`safetyLimited`).
    final deficitGoal = goal.direction < 0;
    final directionCap = refeed ? math.max(adjustedMaintenance, dayEnergy) : adjustedMaintenance;
    var safetyLimited = false;
    if (goal == NutritionGoal.gain) {
      energy = math.max(energy, adjustedMaintenance);
    } else if (deficitGoal && energy > directionCap) {
      if (floorApplied) {
        safetyLimited = energy > adjustedMaintenance + 0.5;
      } else {
        energy = directionCap;
      }
    }
    final proteinPerKilogram = settings.proteinPerKilogram ?? goal.proteinPerKilogram;
    final referenceWeight = GoalRules.referenceWeightKilograms(profile);
    var protein = proteinPerKilogram * referenceWeight;
    // Die Energie entscheidet: Kohlenhydrate nach Tagestyp, aber nur so viele, dass Fett mindestens 20 % behält
    // (ACSM 2016); höchstens bis zur Untergrenze der Spanne gekürzt. Ein eigener Fettanteil (20–35 %) wird als
    // Untergrenze gesetzt, der Rest geht an die Kohlenhydrate. Am Refeed-Tag kommt das Plus über Kohlenhydrate.
    final fatShare = dayAdjustment?.kind == DayAdjustmentKind.refeed ? null : settings.fatSharePercent;
    final fatFloor = minimumFatPerKilogram * referenceWeight;
    final fatMinimum = math.max((fatShare ?? 20) / 100 * energy / 9, fatFloor);
    final fatMaximum = math.max(0.35 * energy / 9, fatMinimum);
    final carbRoom = (energy - 4 * protein - 9 * fatMinimum) / 4;
    // Ruhetag im Defizit: Die Spannen nach Thomas et al. gelten für Trainingstage. Ohne Training reichen 2 g/kg, aber
    // mindestens 130 g (Glukosebedarf des Gehirns, IOM 2005) – sonst frisst die Untergrenze das ganze Defizit.
    final minimumCarbs = dayType == DayType.restDay && energy < dayEnergy
        ? math.min(math.max(130.0, 2 * referenceWeight), dayType.minimumCarbsPerKilogram * referenceWeight)
        : dayType.minimumCarbsPerKilogram * referenceWeight;
    var carbs = math.min(dayType.carbsPerKilogram * referenceWeight, math.max(carbRoom, minimumCarbs));
    // Refeed: der ganze Spielraum über dem Mindestfett geht in die Kohlenhydrate (Glykogen auffüllen).
    if (dayAdjustment?.kind == DayAdjustmentKind.refeed) carbs = math.max(carbs, carbRoom);
    final rest = energy - 4 * protein - 4 * carbs;
    var fat = math.min(math.max(rest / 9, fatMinimum), fatMaximum);
    if (rest / 9 > fatMaximum) carbs += (rest - fat * 9) / 4;
    // Auch wenn die Untergrenze der Kohlenhydrate die Energie übersteigt, bleibt Fett bei mindestens 20 % und 0,7 g/kg.
    fat = math.max(math.max(fat, (protein + carbs) / 9), fatFloor);
    var total = 4 * protein + 4 * carbs + 9 * fat;
    // Bei einem Defizit dürfen die Mindestmengen das Ziel nicht über den Bedarf heben: Kohlenhydrate zuerst kürzen,
    // Protein nur, wenn das nicht reicht. Bei Fett = (P + K) / 9 ist die Summe 5 × (P + K). Beim Ab-/Umformen gilt der
    // Bedarf mit Anpassung (Richtung des Ziels), sonst der Bedarf laut Formel.
    final macroCap = deficitGoal ? math.max(energy, directionCap) : dayEnergy;
    if (energy < macroCap && total > macroCap) {
      protein = math.min(protein, macroCap / 5);
      carbs = math.max(0, macroCap / 5 - protein);
      fat = (protein + carbs) / 9;
      total = 4 * protein + 4 * carbs + 9 * fat;
    }
    // Eigene Makroziele: Gramm oder Prozent, für Ruhetage auf Wunsch eigene Werte. Die Untergrenzen der Energie (höchstens
    // ein Viertel Defizit, Energieverfügbarkeit, kein Defizit ohne Gewichtsziel) und 20 % Fett gelten weiter.
    final macroNotes = <String>[];
    var customApplied = false;
    final custom = dayType == DayType.restDay ? (settings.restDayMacros ?? settings.macros) : settings.macros;
    if (settings.macroMode != MacroMode.auto &&
        custom != null &&
        GoalRules.weightGuard(settings, profile) != WeightGoalGuard.noTargets) {
      customApplied = true;
      if (settings.macroMode == MacroMode.grams) {
        protein = custom.protein;
        carbs = custom.carbs;
        fat = custom.fat;
      } else {
        final sum = custom.protein + custom.carbs + custom.fat;
        final kcal = custom.kilocalories ?? total;
        if (sum > 0) {
          protein = kcal * custom.protein / sum / 4;
          carbs = kcal * custom.carbs / sum / 4;
          fat = kcal * custom.fat / sum / 9;
        }
      }
      var safetyLower = math.max(0.75 * dayEnergy, math.min(energyFloor, dayEnergy));
      if (GoalRules.weightGuard(settings, profile) == WeightGoalGuard.noDeficit) safetyLower = dayEnergy;
      // Korridor des Ziels um den Bedarf mit Anpassung: Auch eigene Makros dürfen dem Ziel nicht widersprechen
      // (Zunehmen unter dem Bedarf, Abnehmen darüber, Halten weit daneben).
      final corridor = EnergyCorridor.range(goal, weight);
      final band = EnergyCorridor.maintainBandPercent / 100 * adjustedMaintenance;
      final scale = refeed ? 0.0 : dayType.goalScale;
      final (goalLower, goalUpper) = switch (goal) {
        NutritionGoal.gain => (adjustedMaintenance + corridor.min, adjustedMaintenance + corridor.max),
        NutritionGoal.lose || NutritionGoal.recomposition => (0.0, directionCap + corridor.max * scale),
        NutritionGoal.maintain => (adjustedMaintenance - band, adjustedMaintenance + band),
      };
      final lower = math.max(safetyLower, goalLower);
      // Die Schutzgrenze geht vor: Liegt sie über dem Korridor, gilt sie.
      final upper = math.max(goalUpper, lower);
      final need = tr('(Bedarf heute {0} kcal)', [GermanFormat.grouped(adjustedMaintenance)]);
      var customTotal = 4 * protein + 4 * carbs + 9 * fat;
      if (customTotal < lower) {
        // Kohlenhydrate und Fett anteilig anheben, Protein bleibt.
        final rest = 4 * carbs + 9 * fat;
        final missing = lower - customTotal;
        if (rest > 0) {
          carbs += missing * (4 * carbs / rest) / 4;
          fat += missing * (9 * fat / rest) / 9;
        } else {
          carbs += missing / 4;
        }
        customTotal = lower;
        macroNotes.add(switch (goal) {
          _ when safetyLower >= goalLower => tr('Auf {0} kcal angehoben – darunter wäre das Defizit zu groß.', [
            GermanFormat.grouped(lower),
          ]),
          NutritionGoal.gain => tr('Auf {0} kcal angehoben – darunter würdest du nicht zunehmen {1}.', [
            GermanFormat.grouped(lower),
            need,
          ]),
          _ => tr(
            'Auf {0} kcal angehoben – zum Halten höchstens '
            '{1} % unter dem Bedarf {2}.',
            [GermanFormat.grouped(lower), EnergyCorridor.maintainBandPercent.round(), need],
          ),
        });
      } else if (customTotal > upper + 0.5) {
        // Kohlenhydrate und Fett anteilig senken, Protein bleibt (reicht das nicht, sinkt auch Protein).
        final rest = 4 * carbs + 9 * fat;
        final surplus = customTotal - upper;
        if (rest >= surplus) {
          carbs -= surplus * (4 * carbs / rest) / 4;
          fat -= surplus * (9 * fat / rest) / 9;
        } else {
          carbs = 0;
          fat = 0;
          protein = upper / 4;
        }
        customTotal = upper;
        macroNotes.add(switch (goal) {
          NutritionGoal.gain => tr(
            'Auf {0} kcal gesenkt – mehr als {1} kcal Überschuss baut vor allem '
            'Fett auf.',
            [GermanFormat.grouped(upper), GermanFormat.grouped(corridor.max)],
          ),
          NutritionGoal.maintain => tr(
            'Auf {0} kcal gesenkt – zum Halten höchstens '
            '{1} % über dem Bedarf {2}.',
            [GermanFormat.grouped(upper), EnergyCorridor.maintainBandPercent.round(), need],
          ),
          _ => tr('Auf {0} kcal gesenkt – darüber hättest du kein Defizit {1}.', [GermanFormat.grouped(upper), need]),
        });
      }
      final neededFat = math.max(0.2 * customTotal / 9, fatFloor);
      if (fat < neededFat - 0.5) {
        carbs = math.max(0, carbs - (neededFat - fat) * 9 / 4);
        fat = neededFat;
        macroNotes.add(
          tr(
            'Fett auf {0} g angehoben (mindestens 20 % der Energie und '
            '{1} g/kg – Untergrenze für Hormone und Vitamine).',
            [neededFat.round(), GermanFormat.decimal(minimumFatPerKilogram)],
          ),
        );
      }
      total = 4 * protein + 4 * carbs + 9 * fat;
    }
    final water =
        35 * weight +
        10 * classification.enduranceMinutes +
        5 * math.max(0, classification.trainingMinutes - classification.enduranceMinutes);
    // Angezeigt werden ganze Gramm; die Energie ist genau deren Summe (4/4/9 kcal je g), damit Ziel und Makros
    // zusammenpassen. Die Kohlenhydrate nehmen den Rundungsrest auf (abgerundet): höchstens 4 kcal unter dem Ziel,
    // nie darüber.
    final proteinGrams = protein.roundToDouble();
    final fatGrams = fat.roundToDouble();
    final carbGrams = math.max(0, ((total - 4 * proteinGrams - 9 * fatGrams) / 4 + 1e-9).floorToDouble()).toDouble();
    total = 4 * proteinGrams + 4 * carbGrams + 9 * fatGrams;
    // Natrium mit dem Schweiß: etwa 500 mg je Stunde Ausdauer, 250 mg je Stunde anderes Training (ACSM 2007:
    // Schweiß ~0,5–1 g Natrium je Liter), auf 50 mg gerundet.
    final sodium =
        sodiumBase +
        500 * classification.enduranceMinutes / 60 +
        250 * math.max(0, classification.trainingMinutes - classification.enduranceMinutes) / 60;
    final values = NutrientValues(micro(isFemale: profile.isFemale, age: profile.age))
      ..[Nutrient.sodium] = (sodium / 50).roundToDouble() * 50
      ..[Nutrient.kcal] = total
      ..[Nutrient.protein] = proteinGrams
      ..[Nutrient.carbs] = carbGrams
      ..[Nutrient.fat] = fatGrams
      ..[Nutrient.sugar] = (0.10 * total / 4).roundToDouble()
      ..[Nutrient.saturatedFat] = (0.10 * total / 9).roundToDouble()
      ..[Nutrient.water] = (water / 50).roundToDouble() * 50;
    return NutritionTargets(
      values: values,
      dayType: dayType,
      source: source,
      classification: classification,
      profile: profile,
      basalMetabolicRate: bmr.roundToDouble(),
      exerciseKilocalories: exerciseKcal.roundToDouble(),
      maintenanceKilocalories: dayEnergy.roundToDouble(),
      adjustedMaintenanceKilocalories: adjustedMaintenance.roundToDouble(),
      goal: goal,
      weeklyChangePercent: weeklyChange,
      safetyLimited: safetyLimited,
      proteinPerKilogram: proteinPerKilogram,
      referenceWeightKilograms: referenceWeight,
      energyAvailabilityFloorApplied: floorApplied,
      customMacros: customApplied,
      macroNotes: macroNotes,
    );
  }
}
