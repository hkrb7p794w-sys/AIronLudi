import 'dart:convert';

import 'package:collection/collection.dart';

import '../app/app_terms.dart';
import '../calendar/calendar_day.dart';
import '../coach/recovery_level.dart';
import '../coach/season_plan.dart';
import '../coach/today_kpis.dart';
import '../endurance/endurance_goals.dart';
import '../health/morning_report.dart';
import '../l10n/l10n.dart';
import '../nutrition/hydration.dart';
import '../nutrition/meal.dart';
import '../nutrition/meal_category.dart';
import '../nutrition/nutrient.dart';
import '../profile/race_entry.dart';
import '../profile/user_profile.dart';
import '../util/enum_codec.dart';
import '../util/swift_date.dart';

// Lesen wie das synthetisierte `Decodable`: Pflichtfelder müssen passen, Optionale dürfen fehlen.
(bool, T?) _opt<T>(Object? value, T? Function(Object?) read) {
  if (value == null) return (true, null);
  final result = read(value);
  return (result != null, result);
}

double? _num(Object? value) => value is num ? value.toDouble() : null;
String? _str(Object? value) => value is String ? value : null;
bool? _bool(Object? value) => value is bool ? value : null;
int? _int(Object? value) => value is int ? value : null;
CalendarDay? _day(Object? value) {
  if (value is! Map) return null;
  try {
    return CalendarDay.fromJson(value.cast<String, Object?>());
  } on Object {
    return null;
  }
}

double? _fraction(double value, double? target) {
  if (target == null || target <= 0) return null;
  return (value / target).clamp(0.0, 1.0);
}

/// Tage in Folge mit Training oder Mahlzeit, für die Kopfzeile der Widgets.
final class WidgetStreak {
  const WidgetStreak({required this.days, required this.activeToday});

  final int days;

  /// Heute ist schon etwas erfasst.
  final bool activeToday;

  /// Kurzer Satz zur Serie. Kein Druck: Ohne Eintrag heute steht nur, was die Serie fortsetzt.
  String get headline {
    if (days <= 0) return tr('Heute starten – erster Tag!');
    if (!activeToday) return tr('Heute noch etwas erfassen');
    if (isRunning) return tr('Serie läuft – weiter so!');
    return tr('Guter Start – dranbleiben!');
  }

  /// Erst ab drei Tagen in Folge und mit Eintrag heute ist es eine laufende Serie.
  bool get isRunning => days >= 3 && activeToday;

  Map<String, Object?> toJson() => {'days': days, 'activeToday': activeToday};

  static WidgetStreak? fromJson(Object? json) {
    if (json is! Map) return null;
    final (days, active) = (_int(json['days']), _bool(json['activeToday']));
    return days == null || active == null ? null : WidgetStreak(days: days, activeToday: active);
  }

  @override
  bool operator ==(Object other) => other is WidgetStreak && other.days == days && other.activeToday == activeToday;

  @override
  int get hashCode => Object.hash(days, activeToday);

  @override
  String toString() => 'WidgetStreak($days, $activeToday)';
}

final class WidgetSession {
  const WidgetSession({required this.title, required this.target, required this.done, required this.symbol});

  final String title;
  final String target;
  final bool done;

  /// SF-Symbol der Sportart.
  final String symbol;

  Map<String, Object?> toJson() => {'title': title, 'target': target, 'done': done, 'symbol': symbol};

  static WidgetSession? fromJson(Object? json) {
    if (json is! Map) return null;
    final (title, target, done, symbol) = (
      _str(json['title']),
      _str(json['target']),
      _bool(json['done']),
      _str(json['symbol']),
    );
    if (title == null || target == null || done == null || symbol == null) return null;
    return WidgetSession(title: title, target: target, done: done, symbol: symbol);
  }

  @override
  bool operator ==(Object other) =>
      other is WidgetSession &&
      other.title == title &&
      other.target == target &&
      other.done == done &&
      other.symbol == symbol;

  @override
  int get hashCode => Object.hash(title, target, done, symbol);
}

final class WidgetToday {
  const WidgetToday({
    required this.level,
    required this.headline,
    this.sessions = const [],
    this.week,
    this.weekFraction,
  });

  /// Tagesampel; `null` ohne Erholungswerte.
  final RecoveryLevel? level;
  final String headline;
  final List<WidgetSession> sessions;

  /// „3/5 Einheiten · 140/210 min“
  final String? week;
  final double? weekFraction;

  /// Erste noch offene Einheit des Tages.
  WidgetSession? get nextSession => sessions.firstWhereOrNull((session) => !session.done);

  Map<String, Object?> toJson() => {
    'level': ?level?.rawValue,
    'headline': headline,
    'sessions': [for (final session in sessions) session.toJson()],
    'week': ?week,
    'weekFraction': ?weekFraction,
  };

  static WidgetToday? fromJson(Object? json) {
    if (json is! Map) return null;
    final (levelOk, level) = _opt(json['level'], (value) => enumFromRaw(RecoveryLevel.values, value));
    final headline = _str(json['headline']);
    final sessions = listStrict(json['sessions'], WidgetSession.fromJson);
    final (weekOk, week) = _opt(json['week'], _str);
    final (fractionOk, fraction) = _opt(json['weekFraction'], _num);
    if (!levelOk || headline == null || sessions == null || !weekOk || !fractionOk) return null;
    return WidgetToday(level: level, headline: headline, sessions: sessions, week: week, weekFraction: fraction);
  }

  @override
  bool operator ==(Object other) =>
      other is WidgetToday &&
      other.level == level &&
      other.headline == headline &&
      const ListEquality<WidgetSession>().equals(other.sessions, sessions) &&
      other.week == week &&
      other.weekFraction == weekFraction;

  @override
  int get hashCode => Object.hash(level, headline, week, weekFraction);
}

/// Eine Mahlzeit im Mahlzeiten-Widget: gegessen und Richtwert (Anteil am Tagesziel, `MealSplit`).
final class WidgetMealPart {
  const WidgetMealPart({required this.category, required this.kcal, required this.target});

  final MealCategory category;
  final double kcal;
  final double? target;

  MealCategory get id => category;

  double? get fraction => _fraction(kcal, target);

  Map<String, Object?> toJson() => {'category': category.rawValue, 'kcal': kcal, 'target': ?target};

  static WidgetMealPart? fromJson(Object? json) {
    if (json is! Map) return null;
    final category = MealCategory.fromRaw(_str(json['category']));
    final kcal = _num(json['kcal']);
    final (targetOk, target) = _opt(json['target'], _num);
    if (category == null || kcal == null || !targetOk) return null;
    return WidgetMealPart(category: category, kcal: kcal, target: target);
  }

  @override
  bool operator ==(Object other) =>
      other is WidgetMealPart && other.category == category && other.kcal == kcal && other.target == target;

  @override
  int get hashCode => Object.hash(category, kcal, target);
}

final class WidgetLastMeal {
  const WidgetLastMeal({required this.title, required this.at, required this.kcal});

  final String title;
  final DateTime at;
  final double kcal;

  Map<String, Object?> toJson() => {'title': title, 'at': swiftReferenceDateToJson(at), 'kcal': kcal};

  static WidgetLastMeal? fromJson(Object? json) {
    if (json is! Map) return null;
    final (title, at, kcal) = (_str(json['title']), swiftDateFromJson(json['at']), _num(json['kcal']));
    if (title == null || at == null || kcal == null) return null;
    return WidgetLastMeal(title: title, at: at, kcal: kcal);
  }

  @override
  bool operator ==(Object other) =>
      other is WidgetLastMeal && other.title == title && other.at.isAtSameMomentAs(at) && other.kcal == kcal;

  @override
  int get hashCode => Object.hash(title, at.microsecondsSinceEpoch, kcal);
}

final class WidgetNutrition {
  WidgetNutrition({
    required this.kcal,
    required this.kcalTarget,
    required this.protein,
    required this.proteinTarget,
    required this.waterMilliliters,
    required this.waterTarget,
    required this.lastMeal,
    this.meals,
    this.carbs,
    this.carbsTarget,
    this.fat,
    this.fatTarget,
  });

  final double kcal;

  /// `null`, wenn kein Ziel berechnet werden konnte (fehlendes Profil).
  final double? kcalTarget;
  final double protein;
  final double? proteinTarget;
  double waterMilliliters;
  final double? waterTarget;
  final WidgetLastMeal? lastMeal;

  /// kcal je Mahlzeit (Frühstück, Mittag, Abend, Snacks); `null` bei Ständen von vor dem Mahlzeiten-Widget.
  final List<WidgetMealPart>? meals;

  /// Kohlenhydrate und Fett in Gramm mit Ziel; `null` bei älteren Ständen.
  final double? carbs;
  final double? carbsTarget;
  final double? fat;
  final double? fatTarget;

  /// Übrig (negativ = darüber); `null` ohne Ziel.
  double? get kcalRemaining => kcalTarget == null ? null : kcalTarget! - kcal;

  double? get kcalFraction => _fraction(kcal, kcalTarget);
  double? get proteinFraction => _fraction(protein, proteinTarget);
  double? get waterFraction => _fraction(waterMilliliters, waterTarget);
  double? get carbsFraction => carbs == null ? null : _fraction(carbs!, carbsTarget);
  double? get fatFraction => fat == null ? null : _fraction(fat!, fatTarget);

  WidgetNutrition copy() => WidgetNutrition(
    kcal: kcal,
    kcalTarget: kcalTarget,
    protein: protein,
    proteinTarget: proteinTarget,
    waterMilliliters: waterMilliliters,
    waterTarget: waterTarget,
    lastMeal: lastMeal,
    meals: meals,
    carbs: carbs,
    carbsTarget: carbsTarget,
    fat: fat,
    fatTarget: fatTarget,
  );

  Map<String, Object?> toJson() => {
    'kcal': kcal,
    'kcalTarget': ?kcalTarget,
    'protein': protein,
    'proteinTarget': ?proteinTarget,
    'waterMilliliters': waterMilliliters,
    'waterTarget': ?waterTarget,
    'lastMeal': ?lastMeal?.toJson(),
    'meals': ?meals?.map((meal) => meal.toJson()).toList(),
    'carbs': ?carbs,
    'carbsTarget': ?carbsTarget,
    'fat': ?fat,
    'fatTarget': ?fatTarget,
  };

  static WidgetNutrition? fromJson(Object? json) {
    if (json is! Map) return null;
    final (kcal, protein, water) = (_num(json['kcal']), _num(json['protein']), _num(json['waterMilliliters']));
    final (kcalTargetOk, kcalTarget) = _opt(json['kcalTarget'], _num);
    final (proteinTargetOk, proteinTarget) = _opt(json['proteinTarget'], _num);
    final (waterTargetOk, waterTarget) = _opt(json['waterTarget'], _num);
    final (lastOk, last) = _opt(json['lastMeal'], WidgetLastMeal.fromJson);
    final (mealsOk, meals) = _opt(json['meals'], (value) => listStrict(value, WidgetMealPart.fromJson));
    final (carbsOk, carbs) = _opt(json['carbs'], _num);
    final (carbsTargetOk, carbsTarget) = _opt(json['carbsTarget'], _num);
    final (fatOk, fat) = _opt(json['fat'], _num);
    final (fatTargetOk, fatTarget) = _opt(json['fatTarget'], _num);
    if (kcal == null ||
        protein == null ||
        water == null ||
        !carbsOk ||
        !carbsTargetOk ||
        !fatOk ||
        !fatTargetOk ||
        !kcalTargetOk ||
        !proteinTargetOk ||
        !waterTargetOk ||
        !lastOk ||
        !mealsOk) {
      return null;
    }
    return WidgetNutrition(
      kcal: kcal,
      kcalTarget: kcalTarget,
      protein: protein,
      proteinTarget: proteinTarget,
      waterMilliliters: water,
      waterTarget: waterTarget,
      lastMeal: last,
      meals: meals,
      carbs: carbs,
      carbsTarget: carbsTarget,
      fat: fat,
      fatTarget: fatTarget,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is WidgetNutrition &&
      other.kcal == kcal &&
      other.kcalTarget == kcalTarget &&
      other.protein == protein &&
      other.proteinTarget == proteinTarget &&
      other.waterMilliliters == waterMilliliters &&
      other.waterTarget == waterTarget &&
      other.lastMeal == lastMeal &&
      const ListEquality<WidgetMealPart>().equals(other.meals, meals) &&
      other.carbs == carbs &&
      other.carbsTarget == carbsTarget &&
      other.fat == fat &&
      other.fatTarget == fatTarget;

  @override
  int get hashCode => Object.hash(kcal, kcalTarget, protein, waterMilliliters, carbs, fat);
}

final class WidgetLastSession {
  const WidgetLastSession({required this.title, required this.day, required this.sets, required this.volumeKg});

  final String title;
  final CalendarDay day;
  final int sets;
  final double volumeKg;

  Map<String, Object?> toJson() => {'title': title, 'day': day.toJson(), 'sets': sets, 'volumeKg': volumeKg};

  static WidgetLastSession? fromJson(Object? json) {
    if (json is! Map) return null;
    final (title, day, sets, volume) = (
      _str(json['title']),
      _day(json['day']),
      _int(json['sets']),
      _num(json['volumeKg']),
    );
    if (title == null || day == null || sets == null || volume == null) return null;
    return WidgetLastSession(title: title, day: day, sets: sets, volumeKg: volume);
  }

  @override
  bool operator ==(Object other) =>
      other is WidgetLastSession &&
      other.title == title &&
      other.day == day &&
      other.sets == sets &&
      other.volumeKg == volumeKg;

  @override
  int get hashCode => Object.hash(title, day, sets, volumeKg);
}

final class WidgetGym {
  WidgetGym({
    required this.next,
    required this.nextDetail,
    required this.running,
    required this.runningTitle,
    required this.last,
    required this.weekDone,
    required this.weekPlanned,
    this.nextIsForDay,
  });

  /// Nächste geplante Einheit (Routine bzw. Einheit laut Plan).
  String? next;
  String? nextDetail;

  /// Eine Einheit läuft (mindestens ein Satz).
  bool running;
  String? runningTitle;
  WidgetLastSession? last;
  int weekDone;

  /// Geplante Krafteinheiten dieser Woche; `null`, wenn der Plan keine Zahl hergibt.
  int? weekPlanned;

  /// `next` gehört zu genau diesem Tag (Plan-Einheit statt Routine) und gilt am Folgetag nicht mehr.
  bool? nextIsForDay;

  /// „2/3 diese Woche“ bzw. „2 diese Woche“.
  String get weekText =>
      weekPlanned == null ? tr('{0} diese Woche', [weekDone]) : tr('{0}/{1} diese Woche', [weekDone, weekPlanned]);

  WidgetGym copy() => WidgetGym(
    next: next,
    nextDetail: nextDetail,
    running: running,
    runningTitle: runningTitle,
    last: last,
    weekDone: weekDone,
    weekPlanned: weekPlanned,
    nextIsForDay: nextIsForDay,
  );

  Map<String, Object?> toJson() => {
    'next': ?next,
    'nextDetail': ?nextDetail,
    'running': running,
    'runningTitle': ?runningTitle,
    'last': ?last?.toJson(),
    'weekDone': weekDone,
    'weekPlanned': ?weekPlanned,
    'nextIsForDay': ?nextIsForDay,
  };

  static WidgetGym? fromJson(Object? json) {
    if (json is! Map) return null;
    final (nextOk, next) = _opt(json['next'], _str);
    final (detailOk, detail) = _opt(json['nextDetail'], _str);
    final running = _bool(json['running']);
    final (titleOk, title) = _opt(json['runningTitle'], _str);
    final (lastOk, last) = _opt(json['last'], WidgetLastSession.fromJson);
    final weekDone = _int(json['weekDone']);
    final (plannedOk, planned) = _opt(json['weekPlanned'], _int);
    final (forDayOk, forDay) = _opt(json['nextIsForDay'], _bool);
    if (!nextOk || !detailOk || running == null || !titleOk || !lastOk || weekDone == null || !plannedOk || !forDayOk) {
      return null;
    }
    return WidgetGym(
      next: next,
      nextDetail: detail,
      running: running,
      runningTitle: title,
      last: last,
      weekDone: weekDone,
      weekPlanned: planned,
      nextIsForDay: forDay,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is WidgetGym &&
      other.next == next &&
      other.nextDetail == nextDetail &&
      other.running == running &&
      other.runningTitle == runningTitle &&
      other.last == last &&
      other.weekDone == weekDone &&
      other.weekPlanned == weekPlanned &&
      other.nextIsForDay == nextIsForDay;

  @override
  int get hashCode => Object.hash(next, nextDetail, running, runningTitle, last, weekDone, weekPlanned, nextIsForDay);
}

/// Gesundheitswerte, die ein Widget zeigen kann – die Kernwerte des Morning Reports.
enum HealthMetric implements RawEnum {
  bodyBattery('Body Battery', 'battery.75percent', MorningMetric.bodyBattery),
  sleep('Schlaf', 'bed.double.fill', MorningMetric.sleepDuration),
  hrv('HRV', 'waveform.path.ecg', MorningMetric.hrv),
  recovery('Erholung', 'arrow.clockwise.heart', MorningMetric.recovery),
  restingHeartRate('Ruhepuls', 'heart.fill', MorningMetric.restingHeartRate),
  stress('Stress', 'brain.head.profile', MorningMetric.stress);

  const HealthMetric(this._title, this.symbol, this.reportMetric);

  final String _title;
  String get title => AppTerms.text(tr(_title));
  final String symbol;

  /// Entsprechender Wert im Morning Report.
  final MorningMetric reportMetric;

  @override
  String get rawValue => name;
}

final class WidgetHealth {
  const WidgetHealth({
    required this.metric,
    required this.value,
    required this.gauge,
    required this.status,
    required this.note,
  });

  final HealthMetric metric;

  /// Formatiert („7,4 h“, „62 ms“); `null` = kein Wert.
  final String? value;

  /// Zahl für Ringe (Body Battery 0–100); sonst `null`.
  final double? gauge;
  final MorningStatus status;
  final String note;

  Map<String, Object?> toJson() => {
    'metric': metric.rawValue,
    'value': ?value,
    'gauge': ?gauge,
    'status': status.rawValue,
    'note': note,
  };

  static WidgetHealth? fromJson(Object? json) {
    if (json is! Map) return null;
    final metric = enumFromRaw(HealthMetric.values, json['metric']);
    final (valueOk, value) = _opt(json['value'], _str);
    final (gaugeOk, gauge) = _opt(json['gauge'], _num);
    final status = enumFromRaw(MorningStatus.values, json['status']);
    final note = _str(json['note']);
    if (metric == null || !valueOk || !gaugeOk || status == null || note == null) return null;
    return WidgetHealth(metric: metric, value: value, gauge: gauge, status: status, note: note);
  }

  @override
  bool operator ==(Object other) =>
      other is WidgetHealth &&
      other.metric == metric &&
      other.value == value &&
      other.gauge == gauge &&
      other.status == status &&
      other.note == note;

  @override
  int get hashCode => Object.hash(metric, value, gauge, status, note);
}

/// Ein Ring der Widgets „Übersicht“, „Schlaf“, „Erholung“ und „Belastung“: Text in der Mitte, Anteil und Einordnung.
final class WidgetRingValue {
  const WidgetRingValue({required this.value, required this.fraction, required this.status});

  factory WidgetRingValue.of(Kpi kpi) =>
      WidgetRingValue(value: kpi.value, fraction: kpi.fraction.clamp(0.0, 1.0), status: kpi.valueStatus ?? kpi.status);

  /// „69 %“, „82“, „7,4 h“, „14,2“; ohne Daten „–“.
  final String value;
  final double fraction;
  final KpiStatus status;

  @override
  bool operator ==(Object other) =>
      other is WidgetRingValue && other.value == value && other.fraction == fraction && other.status == status;

  @override
  int get hashCode => Object.hash(value, fraction, status);
}

/// Werte der Widgets im Stil der Ringe auf „Heute“: Schlaf, Erholung (außen) und Belastung 0–21 (innen), HRV der
/// letzten Nacht, heute verbrannte Aktivkalorien und das Fitnessalter. Texte fertig formatiert; die Einordnung
/// (`KpiStatus`) färbt die Ringe. Das JSON ist flach (`recovery`, `recoveryFraction`, `recoveryStatus` …), damit
/// ältere Stände ohne Schlaf und Fitnessalter lesbar bleiben.
final class WidgetVitals {
  const WidgetVitals({
    required this.recovery,
    required this.strain,
    this.sleep,
    this.hrv,
    this.activeKilocalories,
    this.fitnessAge,
    this.age,
    this.steps,
    this.stress,
    this.averageHeartRate,
  });

  /// Schrittziel der Sperrbildschirm-Anzeige (die App kennt kein eigenes Schrittziel).
  static const stepGoal = 10000.0;

  /// Aus den Ringen der Seite „Heute“; [hrv] in ms, [activeKilocalories] des Tages, [age] in Jahren.
  factory WidgetVitals.from({
    required Kpi recovery,
    required Kpi strain,
    Kpi? sleep,
    double? hrv,
    double? activeKilocalories,
    double? fitnessAge,
    int? age,
    double? steps,
    double? stress,
    double? averageHeartRate,
  }) => WidgetVitals(
    recovery: WidgetRingValue.of(recovery),
    strain: WidgetRingValue.of(strain),
    sleep: sleep == null ? null : WidgetRingValue.of(sleep),
    hrv: hrv?.roundToDouble(),
    activeKilocalories: activeKilocalories?.roundToDouble(),
    fitnessAge: fitnessAge == null ? null : (fitnessAge * 10).roundToDouble() / 10,
    age: age,
    steps: steps?.roundToDouble(),
    stress: stress?.roundToDouble(),
    averageHeartRate: averageHeartRate?.roundToDouble(),
  );

  final WidgetRingValue recovery;
  final WidgetRingValue strain;

  /// Fehlt in älteren Ständen.
  final WidgetRingValue? sleep;
  final double? hrv;
  final double? activeKilocalories;

  /// Fitnessalter der Uhr (eine Nachkommastelle); [age] das Lebensalter für „x Jahre jünger“.
  final double? fitnessAge;
  final int? age;

  /// Schritte heute, Stress-Durchschnitt heute (0–100, Garmin) und Ø-Puls heute (aus dem Pulsverlauf).
  final double? steps;
  final double? stress;
  final double? averageHeartRate;

  /// Jahre jünger (positiv) bzw. älter (negativ) als das Lebensalter.
  double? get yearsYounger {
    final (fitness, real) = (fitnessAge, age);
    if (fitness == null || real == null) return null;
    return ((real - fitness) * 10).roundToDouble() / 10;
  }

  static Map<String, Object?> _ring(String key, WidgetRingValue? ring) =>
      ring == null ? const {} : {key: ring.value, '${key}Fraction': ring.fraction, '${key}Status': ring.status.name};

  Map<String, Object?> toJson() => {
    ..._ring('recovery', recovery),
    ..._ring('strain', strain),
    ..._ring('sleep', sleep),
    'hrv': ?hrv,
    'activeKilocalories': ?activeKilocalories,
    'fitnessAge': ?fitnessAge,
    'age': ?age,
    'steps': ?steps,
    'stress': ?stress,
    'averageHeartRate': ?averageHeartRate,
  };

  static KpiStatus? _status(Object? value) => KpiStatus.values.firstWhereOrNull((status) => status.name == value);

  /// Ring unter [key]: `(true, null)` wenn er ganz fehlt, `(false, null)` wenn er unvollständig ist.
  static (bool, WidgetRingValue?) _readRing(Map<Object?, Object?> json, String key) {
    final (value, fraction, status) = (_str(json[key]), _num(json['${key}Fraction']), _status(json['${key}Status']));
    if (value == null && json[key] == null && json['${key}Fraction'] == null && json['${key}Status'] == null) {
      return (true, null);
    }
    if (value == null || fraction == null || status == null) return (false, null);
    return (true, WidgetRingValue(value: value, fraction: fraction, status: status));
  }

  static WidgetVitals? fromJson(Object? json) {
    if (json is! Map) return null;
    final (_, recovery) = _readRing(json, 'recovery');
    final (_, strain) = _readRing(json, 'strain');
    final (sleepOk, sleep) = _readRing(json, 'sleep');
    final (hrvOk, hrv) = _opt(json['hrv'], _num);
    final (kcalOk, kcal) = _opt(json['activeKilocalories'], _num);
    final (fitnessOk, fitnessAge) = _opt(json['fitnessAge'], _num);
    final (ageOk, age) = _opt(json['age'], _int);
    final (stepsOk, steps) = _opt(json['steps'], _num);
    final (stressOk, stress) = _opt(json['stress'], _num);
    final (pulseOk, pulse) = _opt(json['averageHeartRate'], _num);
    if (recovery == null ||
        strain == null ||
        !sleepOk ||
        !hrvOk ||
        !kcalOk ||
        !fitnessOk ||
        !ageOk ||
        !stepsOk ||
        !stressOk ||
        !pulseOk) {
      return null;
    }
    return WidgetVitals(
      recovery: recovery,
      strain: strain,
      sleep: sleep,
      hrv: hrv,
      activeKilocalories: kcal,
      fitnessAge: fitnessAge,
      age: age,
      steps: steps,
      stress: stress,
      averageHeartRate: pulse,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is WidgetVitals &&
      other.recovery == recovery &&
      other.strain == strain &&
      other.sleep == sleep &&
      other.hrv == hrv &&
      other.activeKilocalories == activeKilocalories &&
      other.fitnessAge == fitnessAge &&
      other.age == age &&
      other.steps == steps &&
      other.stress == stress &&
      other.averageHeartRate == averageHeartRate;

  @override
  int get hashCode =>
      Object.hash(recovery, strain, sleep, hrv, activeKilocalories, fitnessAge, age, steps, stress, averageHeartRate);
}

/// Ein kommender Tag: geplante Einheiten und Tagesziele. Damit zeigen die Widgets nach Mitternacht den Plan des neuen
/// Tages, auch wenn die App noch nicht offen war. Die Ziele gelten, solange nichts aufgezeichnet ist.
final class WidgetDay {
  const WidgetDay({
    required this.day,
    this.sessions = const [],
    this.kcalTarget,
    this.proteinTarget,
    this.carbsTarget,
    this.fatTarget,
    this.waterTarget,
    this.gym,
    this.gymDetail,
  });

  /// So viele Tage nach heute stehen im Stand.
  static const count = 7;

  final CalendarDay day;
  final List<WidgetSession> sessions;
  final double? kcalTarget;
  final double? proteinTarget;
  final double? carbsTarget;
  final double? fatTarget;
  final double? waterTarget;

  /// Krafteinheit des Tages laut Plan (Gym-Widget).
  final String? gym;
  final String? gymDetail;

  /// Überschrift am neuen Tag: Die Tagesampel ist ohne die letzte Nacht noch unbekannt.
  String get headline =>
      sessions.isEmpty ? tr('Heute frei') : tr('Heute: {0}', [sessions.map((session) => session.title).join(', ')]);

  Map<String, Object?> toJson() => {
    'day': day.toJson(),
    'sessions': [for (final session in sessions) session.toJson()],
    'kcalTarget': ?kcalTarget,
    'proteinTarget': ?proteinTarget,
    'carbsTarget': ?carbsTarget,
    'fatTarget': ?fatTarget,
    'waterTarget': ?waterTarget,
    'gym': ?gym,
    'gymDetail': ?gymDetail,
  };

  static WidgetDay? fromJson(Object? json) {
    if (json is! Map) return null;
    final day = _day(json['day']);
    final sessions = listStrict(json['sessions'], WidgetSession.fromJson);
    if (day == null || sessions == null) return null;
    return WidgetDay(
      day: day,
      sessions: sessions,
      kcalTarget: _num(json['kcalTarget']),
      proteinTarget: _num(json['proteinTarget']),
      carbsTarget: _num(json['carbsTarget']),
      fatTarget: _num(json['fatTarget']),
      waterTarget: _num(json['waterTarget']),
      gym: _str(json['gym']),
      gymDetail: _str(json['gymDetail']),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is WidgetDay &&
      other.day == day &&
      const ListEquality<WidgetSession>().equals(other.sessions, sessions) &&
      other.kcalTarget == kcalTarget &&
      other.proteinTarget == proteinTarget &&
      other.carbsTarget == carbsTarget &&
      other.fatTarget == fatTarget &&
      other.waterTarget == waterTarget &&
      other.gym == gym &&
      other.gymDetail == gymDetail;

  @override
  int get hashCode => Object.hash(day, kcalTarget, proteinTarget, carbsTarget, fatTarget, waterTarget, gym, gymDetail);
}

/// Ein kommender Wettkampf für den Countdown. Das Widget zählt die Tage selbst bis [day].
final class WidgetRace {
  const WidgetRace({required this.name, required this.day, this.detail = '', this.main = false});

  /// So viele Wettkämpfe stehen im Stand.
  static const count = 5;

  final String name;
  final CalendarDay day;

  /// Art des Wettkampfs („Triathlon Mitteldistanz“).
  final String detail;

  /// Hauptwettkampf der Saison bzw. Priorität A.
  final bool main;

  /// Kommende Wettkämpfe ab [today] (einschließlich), der nächste zuerst – dieselbe Liste wie im Ausdauerplan und unter
  /// Ich › Wettkämpfe ([EnduranceGoals.known]). Der Hauptwettkampf bleibt dabei, auch wenn vorher viele andere stehen.
  static List<WidgetRace> upcoming({
    required UserProfile profile,
    required SeasonConfig season,
    required CalendarDay today,
  }) {
    final mainDay = profile.mode == ProfileMode.season ? season.mainRaceDate : profile.event?.date;
    final all = [
      for (final goal in EnduranceGoals.known(profile, season, today: today.adding(-1)))
        WidgetRace(
          name: goal.name,
          day: goal.day,
          detail: goal.event?.label ?? '',
          main:
              goal.day == mainDay ||
              profile.races.any((race) => race.day == goal.day && race.priority == RacePriority.a),
        ),
    ];
    final first = all.take(count).toList();
    final main = all.firstWhereOrNull((race) => race.main);
    if (main != null && !first.contains(main)) first.last = main;
    return first;
  }

  Map<String, Object?> toJson() => {'name': name, 'day': day.toJson(), 'detail': detail, 'main': main};

  static WidgetRace? fromJson(Object? json) {
    if (json is! Map) return null;
    final (name, day, detail, main) = (
      _str(json['name']),
      _day(json['day']),
      _str(json['detail']),
      _bool(json['main']),
    );
    if (name == null || day == null || detail == null || main == null) return null;
    return WidgetRace(name: name, day: day, detail: detail, main: main);
  }

  @override
  bool operator ==(Object other) =>
      other is WidgetRace && other.name == name && other.day == day && other.detail == detail && other.main == main;

  @override
  int get hashCode => Object.hash(name, day, detail, main);

  @override
  String toString() => 'WidgetRace($name, ${day.iso}, main: $main)';
}

/// Stand für die Anzeige.
final class WidgetDisplay {
  const WidgetDisplay({required this.snapshot, required this.day, required this.isCurrent, required this.healthIsOld});

  final WidgetSnapshot snapshot;

  /// Gezeigter Tag (Countdown, Wochenplan).
  final CalendarDay day;

  /// Stand ist von heute.
  final bool isCurrent;

  /// Gesundheitswerte stammen nicht von der letzten Nacht: Der Stand ist von einem früheren Tag.
  final bool healthIsOld;
}

/// Was die Homescreen-Widgets zeigen. Die App schreibt den Stand in die App Group (nach Abruf, beim Verlassen,
/// im Hintergrund), die Widgets lesen nur diese Datei – kein Zugriff auf die Datenbank der App. Werte sind schon
/// formatiert bzw. fertig berechnet; die Widgets rechnen nur Tageswechsel und wartende Wasser-Einträge ein.
/// Das JSON muss zu den nativen Widgets der Swift-Erweiterung passen: Zeitpunkte wie beim Standard-`JSONEncoder` als
/// Sekunden seit dem 1.1.2001 (`WidgetStore` in Swift nutzt keine Datumsstrategie).
final class WidgetSnapshot {
  WidgetSnapshot({
    required this.createdAt,
    required this.day,
    required this.today,
    required this.nutrition,
    required this.gym,
    required this.health,
    this.streak,
    this.mealStreak,
    this.vitals,
    this.upcoming,
    this.races,
    this.waterInFluidOunces,
    this.version = currentVersion,
  });

  static const fileName = 'widget-snapshot.json';
  static const currentVersion = 1;

  int version;
  DateTime createdAt;

  /// Tag, für den die Werte gelten.
  CalendarDay day;
  WidgetToday today;
  WidgetNutrition? nutrition;

  /// `null` ohne Krafttraining im Profil.
  WidgetGym? gym;

  /// Gesundheitswerte der letzten Nacht in fester Reihenfolge (nur Metriken des Morning Reports).
  List<WidgetHealth> health;

  /// Tages-Serie (`DailyStreak`); fehlt in älteren Ständen.
  WidgetStreak? streak;

  /// Serie der Mahlzeiten: nur Tage mit eingetragener Mahlzeit, lückenlos (ohne Joker, ohne Training von der Uhr).
  /// Für die Mahlzeiten- und Ernährungs-Anzeigen; fehlt in älteren Ständen.
  WidgetStreak? mealStreak;

  /// Erholung und Belastung von heute; fehlt in älteren Ständen.
  WidgetVitals? vitals;

  /// Plan und Ziele der nächsten Tage ([WidgetDay.count], ohne heute); fehlt in älteren Ständen.
  List<WidgetDay>? upcoming;

  /// Kommende Wettkämpfe, der nächste zuerst; fehlt in älteren Ständen.
  List<WidgetRace>? races;

  final bool? waterInFluidOunces;

  WidgetHealth? healthFor(HealthMetric metric) => health.firstWhereOrNull((item) => item.metric == metric);

  WidgetSnapshot copy() => WidgetSnapshot(
    createdAt: createdAt,
    day: day,
    today: today,
    nutrition: nutrition?.copy(),
    gym: gym?.copy(),
    health: [...health],
    streak: streak,
    mealStreak: mealStreak,
    vitals: vitals,
    upcoming: upcoming,
    races: races,
    waterInFluidOunces: waterInFluidOunces,
    version: version,
  );

  /// Stand für die Anzeige an [day]: Am neuen Tag ist nichts gegessen; Einheiten und Tagesziele kommen aus
  /// [upcoming]. Ist der Tag dort nicht enthalten, bittet das Widget ums Öffnen der App (keine Schätzung).
  /// Gesundheitswerte gelten ab dem Folgetag als alt. Wartende Wasser-Einträge aus dem Widget zählen sofort mit.
  WidgetDisplay display(CalendarDay on, {WidgetActionQueue? queue}) {
    final snapshot = copy();
    final isCurrent = on == day;
    if (!isCurrent) {
      // Am Folgetag läuft die Serie weiter, heute ist aber noch nichts erfasst; älter ist sie unbekannt.
      if (on == day.adding(1)) {
        snapshot
          ..streak = switch (snapshot.streak) {
            final value? => WidgetStreak(days: value.days, activeToday: false),
            null => null,
          }
          ..mealStreak = switch (snapshot.mealStreak) {
            final value? => WidgetStreak(days: value.days, activeToday: false),
            null => null,
          };
      } else {
        snapshot
          ..streak = null
          ..mealStreak = null;
      }
      final planned = upcoming?.firstWhereOrNull((item) => item.day == on);
      final sameWeek = on.adding(-on.weekdayIndex) == day.adding(-day.weekdayIndex);
      snapshot
        ..today = WidgetToday(
          level: null,
          headline: planned?.headline ?? tr('Neuer Tag – App öffnen'),
          sessions: planned?.sessions ?? const [],
          // Der Wochenstand gilt bis Sonntag weiter.
          week: sameWeek ? today.week : null,
          weekFraction: sameWeek ? today.weekFraction : null,
        )
        ..upcoming = upcoming?.where((item) => item.day > on).toList()
        ..races = races?.where((race) => race.day >= on).toList();
      // Erholung der neuen Nacht und Belastung des neuen Tages sind unbekannt.
      snapshot.vitals = null;
      if (nutrition != null) {
        snapshot.nutrition = WidgetNutrition(
          kcal: 0,
          kcalTarget: planned?.kcalTarget,
          protein: 0,
          proteinTarget: planned?.proteinTarget,
          waterMilliliters: 0,
          waterTarget: planned?.waterTarget,
          lastMeal: null,
          meals: [
            for (final category in MealSplit.order)
              WidgetMealPart(
                category: category,
                kcal: 0,
                target: MealSplit.target(category, dayKilocalories: planned?.kcalTarget),
              ),
          ],
          carbs: 0,
          carbsTarget: planned?.carbsTarget,
          fat: 0,
          fatTarget: planned?.fatTarget,
        );
      }
      if (snapshot.gym case final gym?) {
        gym
          ..running = false
          ..runningTitle = null;
        if (gym.nextIsForDay == true) {
          gym
            ..next = planned == null ? tr('App öffnen') : planned.gym
            ..nextDetail = planned?.gymDetail;
        }
        // Neue Woche: Zählung beginnt von vorn.
        if (on.adding(-on.weekdayIndex) != day.adding(-day.weekdayIndex)) gym.weekDone = 0;
      }
    }
    final pendingWater = (queue ?? WidgetActionQueue()).water(on);
    if (pendingWater > 0 && snapshot.nutrition != null) snapshot.nutrition!.waterMilliliters += pendingWater;
    return WidgetDisplay(snapshot: snapshot, day: on, isCurrent: isCurrent, healthIsOld: on > day);
  }

  /// Gesundheitswerte aus dem Morning Report; Body Battery zusätzlich als Zahl für den Ring.
  static List<WidgetHealth> healthFrom(MorningReport report, {required double? bodyBattery, MorningReport? fallback}) =>
      [
        for (final metric in HealthMetric.values)
          if (_item(report, metric, fallback: fallback) case final item?)
            WidgetHealth(
              metric: metric,
              value: item.value,
              gauge: metric == HealthMetric.bodyBattery && item.status != MorningStatus.missing ? bodyBattery : null,
              status: item.status,
              note: item.note,
            ),
      ];

  static MorningItem? _item(MorningReport report, HealthMetric metric, {required MorningReport? fallback}) {
    MorningItem? find(MorningReport? report) =>
        report?.items.firstWhereOrNull((item) => item.metric == metric.reportMetric);
    final item = find(report);
    return item != null && item.status != MorningStatus.missing ? item : find(fallback) ?? item;
  }

  /// Ernährung des Tages aus Zielen und Summen; Wasser zählt mit, die letzte Mahlzeit ohne reines Wasser.
  static WidgetNutrition nutritionFrom({
    required NutrientValues? targets,
    required NutrientValues totals,
    required double water,
    required WidgetLastMeal? lastMeal,
    Map<MealCategory, double> mealKilocalories = const {},
  }) => WidgetNutrition(
    kcal: totals[Nutrient.kcal] ?? 0,
    kcalTarget: targets?[Nutrient.kcal],
    protein: totals[Nutrient.protein] ?? 0,
    proteinTarget: targets?[Nutrient.protein],
    waterMilliliters: water,
    waterTarget: targets?[Nutrient.water],
    lastMeal: lastMeal,
    meals: [
      for (final category in MealSplit.order)
        WidgetMealPart(
          category: category,
          kcal: (mealKilocalories[category] ?? 0).roundToDouble(),
          target: MealSplit.target(category, dayKilocalories: targets?[Nutrient.kcal]),
        ),
    ],
    carbs: totals[Nutrient.carbs] ?? 0,
    carbsTarget: targets?[Nutrient.carbs],
    fat: totals[Nutrient.fat] ?? 0,
    fatTarget: targets?[Nutrient.fat],
  );

  Map<String, Object?> toJson() => {
    'version': version,
    'createdAt': swiftReferenceDateToJson(createdAt),
    'day': day.toJson(),
    'today': today.toJson(),
    'nutrition': ?nutrition?.toJson(),
    'gym': ?gym?.toJson(),
    'health': [for (final item in health) item.toJson()],
    'streak': ?streak?.toJson(),
    'mealStreak': ?mealStreak?.toJson(),
    'vitals': ?vitals?.toJson(),
    'upcoming': ?upcoming?.map((item) => item.toJson()).toList(),
    'races': ?races?.map((race) => race.toJson()).toList(),
    'waterInFluidOunces': ?waterInFluidOunces,
  };

  static WidgetSnapshot? fromJson(Object? json) {
    if (json is! Map) return null;
    final version = _int(json['version']);
    final createdAt = swiftDateFromJson(json['createdAt']);
    final day = _day(json['day']);
    final today = WidgetToday.fromJson(json['today']);
    final (nutritionOk, nutrition) = _opt(json['nutrition'], WidgetNutrition.fromJson);
    final (gymOk, gym) = _opt(json['gym'], WidgetGym.fromJson);
    final health = listStrict(json['health'], WidgetHealth.fromJson);
    final (streakOk, streak) = _opt(json['streak'], WidgetStreak.fromJson);
    final (mealStreakOk, mealStreak) = _opt(json['mealStreak'], WidgetStreak.fromJson);
    final (vitalsOk, vitals) = _opt(json['vitals'], WidgetVitals.fromJson);
    final (upcomingOk, upcoming) = _opt(json['upcoming'], (value) => listStrict(value, WidgetDay.fromJson));
    final (racesOk, races) = _opt(json['races'], (value) => listStrict(value, WidgetRace.fromJson));
    if (version == null ||
        !upcomingOk ||
        !racesOk ||
        createdAt == null ||
        day == null ||
        today == null ||
        !nutritionOk ||
        !gymOk ||
        health == null ||
        !streakOk ||
        !mealStreakOk ||
        !vitalsOk) {
      return null;
    }
    return WidgetSnapshot(
      version: version,
      createdAt: createdAt,
      day: day,
      today: today,
      nutrition: nutrition,
      gym: gym,
      health: health,
      streak: streak,
      mealStreak: mealStreak,
      vitals: vitals,
      upcoming: upcoming,
      races: races,
      waterInFluidOunces: json['waterInFluidOunces'] == true ? true : null,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is WidgetSnapshot &&
      other.version == version &&
      other.createdAt.isAtSameMomentAs(createdAt) &&
      other.day == day &&
      other.today == today &&
      other.nutrition == nutrition &&
      other.gym == gym &&
      const ListEquality<WidgetHealth>().equals(other.health, health) &&
      other.streak == streak &&
      other.mealStreak == mealStreak &&
      other.vitals == vitals &&
      const ListEquality<WidgetDay>().equals(other.upcoming, upcoming) &&
      const ListEquality<WidgetRace>().equals(other.races, races) &&
      other.waterInFluidOunces == waterInFluidOunces;

  @override
  int get hashCode => Object.hash(version, day, today, nutrition, gym, streak, mealStreak, vitals);
}

/// Ein Wasser-Eintrag aus dem Widget.
final class WidgetActionEntry {
  WidgetActionEntry({String? id, required this.day, required this.at, required this.waterMilliliters})
    : id = id ?? newUuid();

  final String id;
  final CalendarDay day;
  final DateTime at;
  final double waterMilliliters;

  Map<String, Object?> toJson() => {
    'id': id,
    'day': day.toJson(),
    'at': swiftReferenceDateToJson(at),
    'waterMilliliters': waterMilliliters,
  };

  static WidgetActionEntry? fromJson(Object? json) {
    if (json is! Map) return null;
    final (id, day, at, water) = (
      _str(json['id']),
      _day(json['day']),
      swiftDateFromJson(json['at']),
      _num(json['waterMilliliters']),
    );
    if (id == null || day == null || at == null || water == null) return null;
    return WidgetActionEntry(id: id, day: day, at: at, waterMilliliters: water);
  }
}

/// Aktionen aus interaktiven Widgets, die die App beim nächsten Öffnen übernimmt (das Widget kann die Datenbank
/// der App nicht schreiben). Heute nur Wasser.
final class WidgetActionQueue {
  WidgetActionQueue({List<WidgetActionEntry>? entries}) : entries = entries ?? [];

  static const fileName = 'widget-actions.json';

  /// Ältere Einträge verfallen (App lange nicht geöffnet) statt Tage später aufzutauchen.
  static const maxAgeDays = 7;

  List<WidgetActionEntry> entries;

  void addWater(double milliliters, {required DateTime at}) {
    if (milliliters <= 0 || !milliliters.isFinite) return;
    entries.add(WidgetActionEntry(day: CalendarDay.fromDate(at.toLocal()), at: at, waterMilliliters: milliliters));
  }

  double water(CalendarDay on) =>
      entries.where((entry) => entry.day == on).fold(0.0, (sum, entry) => sum + entry.waterMilliliters);

  /// Einträge, die die App übernehmen soll (nicht älter als [maxAgeDays]).
  List<WidgetActionEntry> pending(CalendarDay today) {
    final oldest = today.adding(-maxAgeDays);
    return entries.where((entry) => entry.day >= oldest && entry.day <= today).toList();
  }

  /// Nach dem Übernehmen: genau diese Einträge entfernen (später hinzugekommene bleiben).
  void remove(Set<String> ids) => entries.removeWhere((entry) => ids.contains(entry.id));

  Map<String, Object?> toJson() => {
    'entries': [for (final entry in entries) entry.toJson()],
  };

  static WidgetActionQueue? fromJson(Object? json) {
    if (json is! Map) return null;
    final entries = listStrict(json['entries'], WidgetActionEntry.fromJson);
    return entries == null ? null : WidgetActionQueue(entries: entries);
  }
}

final _groupsArray = RegExp(
  r'<key>\s*com\.apple\.security\.application-groups\s*</key>\s*<array>(.*?)</array>',
  dotAll: true,
);
final _string = RegExp(r'<string>(.*?)</string>', dotAll: true);

/// Liest die App Groups aus dem eingebetteten Provisioning-Profil (`embedded.mobileprovision`). SideStore hängt bei
/// kostenlosen Konten die Team-ID an (`group.<id>.<TEAMID>`), die App kennt sie also nicht im Voraus.
abstract final class AppGroupProfile {
  /// Gruppe, die App und Widgets teilen (wie in `project.yml`).
  static const baseIdentifier = 'group.io.github.hkrb7p794w.coach';
  static const entitlementKey = 'com.apple.security.application-groups';

  /// Gruppen aus dem Profil (eine CMS-Signatur um eine XML-Plist). Statt eines Plist-Parsers sucht Dart den Eintrag
  /// im XML-Text; Swift liest die Plist mit `PropertyListSerialization`.
  static List<String> groups(List<int> profile) {
    final text = latin1.decode(profile, allowInvalid: true);
    final start = text.indexOf('<?xml');
    if (start < 0) return [];
    final end = text.indexOf('</plist>', start);
    if (end < 0) return [];
    final plist = utf8.decode(latin1.encode(text.substring(start, end + 8)), allowMalformed: true);
    final entitlements = plist.indexOf('<key>Entitlements</key>');
    if (entitlements < 0) return [];
    final match = _groupsArray.firstMatch(plist.substring(entitlements));
    if (match == null) return [];
    return [for (final item in _string.allMatches(match.group(1)!)) _unescape(item.group(1)!.trim())];
  }

  static String _unescape(String text) => text
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&apos;', "'")
      .replaceAll('&amp;', '&');

  /// Kandidaten in der Reihenfolge der Prüfung: passende Gruppen aus dem Profil (kürzeste zuerst), dann die
  /// unveränderte ID (normale Signatur, Simulator).
  static List<String> candidates(List<String> profileGroups, {String base = baseIdentifier}) {
    final matching = profileGroups.where((group) => group == base || group.startsWith('$base.')).toList()
      ..sort((a, b) {
        final byLength = a.length.compareTo(b.length);
        return byLength != 0 ? byLength : a.compareTo(b);
      });
    return [...matching, if (!matching.contains(base)) base];
  }
}
