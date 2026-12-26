import '../calendar/calendar_day.dart';
import '../garmin/garmin_profile.dart';
import '../l10n/l10n.dart';
import '../util/enum_codec.dart';

/// Tagestyp für die Ernährungsziele.
enum DayType implements RawEnum {
  restDay('ruhetag', 'Ruhetag'),
  light('leicht', 'Leichter Tag'),
  moderate('moderat', 'Moderater Trainingstag'),
  hard('hart', 'Harter Trainingstag'),
  veryHard('sehr_hart', 'Sehr harter Trainingstag');

  const DayType(this.rawValue, this._label);

  @override
  final String rawValue;
  final String _label;
  String get label => tr(_label);

  /// Bezeichnung für Anfragen an die KI (immer deutsch).
  String get germanLabel => _label;

  static DayType? fromRaw(Object? raw) => enumFromRaw(values, raw);

  /// Kohlenhydrate g/kg (Thomas, Erdman & Burke 2016, ACSM/AND/DC).
  double get carbsPerKilogram => switch (this) {
    restDay => 3,
    light => 4,
    moderate => 6,
    hard => 8,
    veryHard => 10,
  };

  /// Untergrenze der Spanne aus Thomas et al. 2016 (leicht 3–5, moderat 5–7, hoch 6–10, sehr hoch 8–12 g/kg).
  /// Reicht die Energie nicht für den Zielwert, sinken die Kohlenhydrate höchstens bis hierhin.
  double get minimumCarbsPerKilogram => switch (this) {
    restDay || light => 3,
    moderate => 5,
    hard => 6,
    veryHard => 8,
  };

  /// Angenommene Dauer einer geplanten Einheit (Minuten), solange Garmin noch nichts aufgezeichnet hat.
  double get plannedMinutes => switch (this) {
    restDay => 0,
    light => 45,
    moderate => 60,
    hard => 90,
    veryHard => 180,
  };

  /// MET der geplanten Einheit (Compendium of Physical Activities, Ainsworth et al. 2011): Kraft etwa 5, Ausdauer
  /// etwa 7 (zwischen moderatem Radfahren und lockerem Laufen).
  double get plannedMET => this == light ? 5 : 7;

  /// Anteil des Energie-Defizits/-Überschusses, der angewendet wird („fuel for the work“).
  double get goalScale => switch (this) {
    restDay || light => 1,
    moderate => 0.5,
    hard || veryHard => 0,
  };

  bool operator <(DayType other) => index < other.index;
  bool operator >(DayType other) => index > other.index;
}

enum NutritionGoal implements RawEnum {
  maintain('halten', 'Gewicht halten', 'Halten'),
  lose('abnehmen', 'Abnehmen', 'Abnehmen'),
  // Rohwert „aufbauen“ bleibt (Sicherungen, Einstellungen); angezeigt wie im Profil: „Zunehmen“.
  gain('aufbauen', 'Zunehmen', 'Zunehmen'),
  recomposition('umformen', 'Umformen (Fett ab, Muskeln auf)', 'Umformen');

  const NutritionGoal(this.rawValue, this._label, this._shortLabel);

  @override
  final String rawValue;
  final String _label;
  String get label => tr(_label);

  /// Kurzform für Auswahlknöpfe.
  final String _shortLabel;
  String get shortLabel => tr(_shortLabel);

  static NutritionGoal? fromRaw(Object? raw) => enumFromRaw(values, raw);

  /// Richtung der Gewichtsänderung: −1 abnehmen (auch Umformen), 0 halten, +1 zunehmen.
  int get direction => switch (this) {
    maintain => 0,
    lose || recomposition => -1,
    gain => 1,
  };

  /// Ziele mit wählbarem Tempo bzw. Zielgewicht (Umformen hat ein festes, kleines Defizit).
  bool get hasPace => this == lose || this == gain;

  double get adjustPercent => switch (this) {
    maintain => 0,
    lose => -15,
    gain => 10,
    recomposition => -5,
  };

  /// Protein g/kg: Ausdauer ~1,8 (Williamson 2023), Aufbau bis 2,0 (Morton 2018), Defizit 2,2 (ISSN).
  double get proteinPerKilogram => switch (this) {
    maintain => 1.8,
    gain => 2.0,
    lose => 2.2,
    recomposition => 2.0,
  };
}

/// Gewünschtes Tempo beim Ab- oder Zunehmen (Ernährungsziel). Ohne Wahl gilt der Standard des Ziels (`GoalRules`).
enum WeightPace implements RawEnum {
  slow('langsam', 'Langsam'),
  moderate('moderat', 'Moderat'),
  ambitious('ambitioniert', 'Ambitioniert');

  const WeightPace(this.rawValue, this._label);

  @override
  final String rawValue;
  final String _label;
  String get label => tr(_label);

  static WeightPace? fromRaw(Object? raw) => enumFromRaw(values, raw);

  /// Tempo in % des Körpergewichts pro Woche (Betrag). Abnehmen 0,25 / 0,5 / 0,75 – ab etwa 0,7 % behielten
  /// Athleten weniger Muskelmasse (Garthe et al. 2011); Zunehmen 0,25 / 0,35 / 0,5 (Iraki et al. 2019: 0,25–0,5 %).
  /// Halten und Umformen haben kein wählbares Tempo (`null`).
  double? percent(NutritionGoal goal) => switch (goal) {
    NutritionGoal.lose => const [0.25, 0.5, 0.75][index],
    NutritionGoal.gain => const [0.25, 0.35, 0.5][index],
    NutritionGoal.maintain || NutritionGoal.recomposition => null,
  };

  /// Mit Vorzeichen (negativ = abnehmen), wie `NutritionSettings.weeklyWeightChangePercent`.
  double? weeklyChangePercent(NutritionGoal goal) {
    final value = percent(goal);
    return value == null ? null : value * goal.direction;
  }
}

enum Diet implements RawEnum {
  omnivore('alles', 'Alles'),
  pescetarian('pescetarisch', 'Pescetarisch'),
  vegetarian('vegetarisch', 'Vegetarisch'),
  vegan('vegan', 'Vegan');

  const Diet(this.rawValue, this._label);

  @override
  final String rawValue;
  final String _label;
  String get label => this == omnivore ? L10n.pick(german: _label, english: 'Everything') : tr(_label);

  /// Bezeichnung für Anfragen an die KI (immer deutsch).
  String get germanLabel => _label;

  static Diet? fromRaw(Object? raw) => enumFromRaw(values, raw);
}

final class BodyProfile {
  const BodyProfile({
    required this.weightKilograms,
    required this.heightCentimeters,
    required this.age,
    required this.isFemale,
  });

  final double weightKilograms;
  final double heightCentimeters;
  final int age;
  final bool isFemale;

  static const fallback = BodyProfile(weightKilograms: 75, heightCentimeters: 180, age: 35, isFemale: false);

  Map<String, Object?> toJson() => {
    'weightKilograms': weightKilograms,
    'heightCentimeters': heightCentimeters,
    'age': age,
    'isFemale': isFemale,
  };

  @override
  bool operator ==(Object other) =>
      other is BodyProfile &&
      other.weightKilograms == weightKilograms &&
      other.heightCentimeters == heightCentimeters &&
      other.age == age &&
      other.isFemale == isFemale;

  @override
  int get hashCode => Object.hash(weightKilograms, heightCentimeters, age, isFemale);
}

/// Art einer Anpassung für einen einzelnen Tag.
enum DayAdjustmentKind implements RawEnum {
  /// Refeed: an diesem Tag kein Defizit, zusätzliche Energie vor allem als Kohlenhydrate.
  refeed('refeed', 'Refeed-Tag'),

  /// Ruhetag: Ziele wie an einem Tag ohne Training, auch wenn eine Einheit geplant ist.
  rest('ruhetag', 'Ruhetag'),

  /// Eigene Änderung der Energie (±kcal).
  custom('eigene', 'Eigene Anpassung');

  const DayAdjustmentKind(this.rawValue, this._label);

  @override
  final String rawValue;
  final String _label;
  String get label => tr(_label);
}

/// Anpassung der Tagesziele für genau einen Tag.
final class DayAdjustment {
  const DayAdjustment({required this.kind, this.kilocalories = 0});

  /// Grenze einer eigenen Anpassung je Tag.
  static const maxKilocalories = 500.0;

  final DayAdjustmentKind kind;

  /// Nur bei [DayAdjustmentKind.custom]: Änderung in kcal (±500).
  final double kilocalories;

  Map<String, Object?> toJson() => {'kind': kind.rawValue, if (kind == DayAdjustmentKind.custom) 'kcal': kilocalories};

  static DayAdjustment? fromJson(Object? json) {
    if (json is! Map) return null;
    final kind = enumFromRaw(DayAdjustmentKind.values, json['kind']);
    if (kind == null) return null;
    return DayAdjustment(
      kind: kind,
      kilocalories: (jsonDouble(json['kcal']) ?? 0).clamp(-maxKilocalories, maxKilocalories),
    );
  }

  @override
  bool operator ==(Object other) => other is DayAdjustment && other.kind == kind && other.kilocalories == kilocalories;

  @override
  int get hashCode => Object.hash(kind, kilocalories);
}

/// Eigene Makroziele: automatisch (App rechnet), in Gramm oder als Anteil an der Energie.
enum MacroMode implements RawEnum {
  auto('auto', 'Automatisch'),
  grams('gramm', 'Gramm'),
  percent('prozent', 'Prozent');

  const MacroMode(this.rawValue, this._label);

  @override
  final String rawValue;
  final String _label;
  String get label => tr(_label);
}

/// Makroziel eines Tages. In Gramm: [protein], [carbs], [fat] in g, die Energie ergibt sich daraus. In Prozent:
/// Anteile an der Energie (zusammen 100 %); [kilocalories] = eigene Energie, ohne Angabe die der App.
final class MacroGoal {
  const MacroGoal({required this.protein, required this.carbs, required this.fat, this.kilocalories});

  final double protein;
  final double carbs;
  final double fat;
  final double? kilocalories;

  /// Startwerte für Prozent: 30 % Protein, 45 % Kohlenhydrate, 25 % Fett.
  static const percentDefault = MacroGoal(protein: 30, carbs: 45, fat: 25);

  MacroGoal copyWith({
    double? protein,
    double? carbs,
    double? fat,
    double? kilocalories,
    bool clearKilocalories = false,
  }) => MacroGoal(
    protein: protein ?? this.protein,
    carbs: carbs ?? this.carbs,
    fat: fat ?? this.fat,
    kilocalories: clearKilocalories ? null : kilocalories ?? this.kilocalories,
  );

  Map<String, Object?> toJson() => {'protein': protein, 'carbs': carbs, 'fat': fat, 'kcal': ?kilocalories};

  static MacroGoal? fromJson(Object? json) {
    if (json is! Map) return null;
    final protein = jsonDouble(json['protein']);
    final carbs = jsonDouble(json['carbs']);
    final fat = jsonDouble(json['fat']);
    if (protein == null || carbs == null || fat == null || protein < 0 || carbs < 0 || fat < 0) return null;
    final kcal = jsonDouble(json['kcal']);
    return MacroGoal(protein: protein, carbs: carbs, fat: fat, kilocalories: kcal != null && kcal > 0 ? kcal : null);
  }

  @override
  bool operator ==(Object other) =>
      other is MacroGoal &&
      other.protein == protein &&
      other.carbs == carbs &&
      other.fat == fat &&
      other.kilocalories == kilocalories;

  @override
  int get hashCode => Object.hash(protein, carbs, fat, kilocalories);
}

/// Einstellungen der Ernährung (Schlüssel `coach.nutrition`). Körperwerte sind optional: ohne Eintrag gelten die
/// Garmin-Werte.
final class NutritionSettings {
  NutritionSettings();

  NutritionGoal goal = NutritionGoal.maintain;
  Diet diet = Diet.pescetarian;

  /// Aktivitätsfaktor ohne Sport (PAL).
  double activityFactor = 1.4;
  double? bodyFatPercent;
  double? weightKilograms;
  double? heightCentimeters;
  int? age;
  bool? isFemale;

  /// Gewünschte Gewichtsänderung in % des Körpergewichts pro Woche (negativ = abnehmen). Kommt aus dem Profil und hat
  /// Vorrang vor dem festen Prozentsatz des Ziels.
  double? weeklyWeightChangePercent;

  /// Vom Nutzer übernommene Anpassung aus dem Gewichtsverlauf (kcal pro Tag, ±500).
  double energyAdjustmentKilocalories = 0;

  /// Schwangerschaft/Stillzeit oder Essstörung: keine Gewichts- oder Kalorienziele (`GoalRules`).
  bool weightTargetsWithheld = false;

  /// Eigenes Protein in g je kg Referenzgewicht (1,2–2,4); ohne Angabe nach Ziel.
  double? proteinPerKilogram;

  /// Bevorzugter Fettanteil an der Energie in % (20–35, ACSM 2016); ohne Angabe ergibt er sich aus dem Rest.
  double? fatSharePercent;

  /// Eigene Makroziele (Standard: automatisch). [macros] gilt für alle Tage bzw. Trainingstage, [restDayMacros]
  /// – wenn gesetzt – für Ruhetage. Die Schutzgrenzen der Energie gelten weiter (`NutritionPlanner`).
  MacroMode macroMode = MacroMode.auto;
  MacroGoal? macros;
  MacroGoal? restDayMacros;

  /// Anpassungen einzelner Tage (Schlüssel: ISO-Datum). Ältere als 14 Tage fallen beim Speichern weg.
  Map<String, DayAdjustment> dayAdjustments = {};

  static const proteinRange = (1.2, 2.4);
  static const fatShareRange = (20.0, 35.0);

  DayAdjustment? adjustmentOn(CalendarDay day) => dayAdjustments[day.iso];

  /// Anpassung für einen Tag setzen (`null` = entfernen); alte Einträge werden aufgeräumt.
  void setAdjustment(DayAdjustment? adjustment, {required CalendarDay day}) {
    final cutoff = day.adding(-14).iso;
    dayAdjustments = {
      for (final entry in dayAdjustments.entries)
        if (entry.key.compareTo(cutoff) >= 0 && entry.key != day.iso) entry.key: entry.value,
      day.iso: ?adjustment,
    };
  }

  /// Tag der zuletzt als Körpergewicht übernommenen Wägung.
  CalendarDay? lastAppliedWeighInDay;

  /// Tag der letzten Anpassung aus dem Gewichtsverlauf; der nächste Schritt kommt erst nach zwei Wochen.
  CalendarDay? energyAdjustedDay;

  /// Letzter Wochen-Check-in (Gewichtsverlauf angesehen bzw. übersprungen), siehe `NutritionCheckIn`.
  CalendarDay? lastCheckInDay;

  /// Alter aus den Einstellungen, sonst aus dem Garmin-Profil; `null` ohne Angabe (kein Standardwert – etwa für die
  /// Schätzung der maximalen Herzfrequenz).
  int? knownAge(GarminProfile? garmin, {required CalendarDay on}) => age ?? garmin?.ageOn(on);

  /// Einstellungen haben Vorrang, dann Garmin-Profil, dann Standardwerte.
  BodyProfile profile(GarminProfile? garmin, {required CalendarDay on}) {
    const fallback = BodyProfile.fallback;
    return BodyProfile(
      weightKilograms: weightKilograms ?? garmin?.weightKilograms ?? fallback.weightKilograms,
      heightCentimeters: heightCentimeters ?? garmin?.heightCentimeters ?? fallback.heightCentimeters,
      age: knownAge(garmin, on: on) ?? fallback.age,
      isFemale: isFemale ?? (garmin == null ? null : garmin.gender == 'FEMALE') ?? fallback.isFemale,
    );
  }

  NutritionSettings copy() => NutritionSettings.fromJson(toJson());

  Map<String, Object?> toJson() => {
    'goal': goal.rawValue,
    'diet': diet.rawValue,
    'activityFactor': activityFactor,
    'bodyFatPercent': ?bodyFatPercent,
    'weightKilograms': ?weightKilograms,
    'heightCentimeters': ?heightCentimeters,
    'age': ?age,
    'isFemale': ?isFemale,
    'weeklyWeightChangePercent': ?weeklyWeightChangePercent,
    'energyAdjustmentKilocalories': energyAdjustmentKilocalories,
    'weightTargetsWithheld': weightTargetsWithheld,
    'lastAppliedWeighInDay': ?lastAppliedWeighInDay?.toJson(),
    'energyAdjustedDay': ?energyAdjustedDay?.toJson(),
    'lastCheckInDay': ?lastCheckInDay?.toJson(),
    'proteinPerKilogram': ?proteinPerKilogram,
    'fatSharePercent': ?fatSharePercent,
    if (macroMode != MacroMode.auto) 'macroMode': macroMode.rawValue,
    'macros': ?macros?.toJson(),
    'restDayMacros': ?restDayMacros?.toJson(),
    if (dayAdjustments.isNotEmpty)
      'dayAdjustments': {for (final entry in dayAdjustments.entries) entry.key: entry.value.toJson()},
  };

  /// Tolerant wie in Swift: fehlende oder ungültige Felder bekommen den Standard.
  static NutritionSettings fromJson(Object? json) {
    final settings = NutritionSettings();
    if (json is! Map) return settings;
    settings
      ..goal = NutritionGoal.fromRaw(json['goal']) ?? NutritionGoal.maintain
      ..diet = Diet.fromRaw(json['diet']) ?? Diet.pescetarian
      ..activityFactor = jsonDouble(json['activityFactor']) ?? 1.4
      ..bodyFatPercent = jsonDouble(json['bodyFatPercent'])
      ..weightKilograms = jsonDouble(json['weightKilograms'])
      ..heightCentimeters = jsonDouble(json['heightCentimeters'])
      ..age = jsonInt(json['age'])
      ..isFemale = json['isFemale'] is bool ? json['isFemale'] as bool : null
      ..weeklyWeightChangePercent = jsonDouble(json['weeklyWeightChangePercent'])
      ..energyAdjustmentKilocalories = (jsonDouble(json['energyAdjustmentKilocalories']) ?? 0).clamp(-500, 500)
      ..weightTargetsWithheld = json['weightTargetsWithheld'] == true
      ..lastAppliedWeighInDay = _day(json['lastAppliedWeighInDay'])
      ..energyAdjustedDay = _day(json['energyAdjustedDay'])
      ..lastCheckInDay = _day(json['lastCheckInDay'])
      ..proteinPerKilogram = jsonDouble(json['proteinPerKilogram'])?.clamp(proteinRange.$1, proteinRange.$2)
      ..fatSharePercent = jsonDouble(json['fatSharePercent'])?.clamp(fatShareRange.$1, fatShareRange.$2)
      ..macroMode = enumFromRaw(MacroMode.values, json['macroMode']) ?? MacroMode.auto
      ..macros = MacroGoal.fromJson(json['macros'])
      ..restDayMacros = MacroGoal.fromJson(json['restDayMacros']);
    final rawDays = json['dayAdjustments'];
    if (rawDays is Map) {
      settings.dayAdjustments = {
        for (final entry in rawDays.entries)
          if (entry.key is String && CalendarDay.tryParse(entry.key as String) != null)
            entry.key as String: ?DayAdjustment.fromJson(entry.value),
      };
    }
    return settings;
  }

  static CalendarDay? _day(Object? json) {
    if (json is! Map) return null;
    final year = jsonInt(json['year']);
    final month = jsonInt(json['month']);
    final day = jsonInt(json['day']);
    return year == null || month == null || day == null ? null : CalendarDay(year, month, day);
  }

  @override
  bool operator ==(Object other) => other is NutritionSettings && other.toJson().toString() == toJson().toString();

  @override
  int get hashCode => toJson().toString().hashCode;
}
