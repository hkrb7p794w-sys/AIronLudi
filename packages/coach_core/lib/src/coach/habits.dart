/// Gewohnheiten festhalten und ihren Zusammenhang mit der Erholung zeigen (Funktionswunsch vom 22.12.2026).
library;

import 'dart:math' as math;

import '../calendar/calendar_day.dart';
import '../garmin/daily_metrics.dart';
import '../l10n/l10n.dart';

final class Habit {
  const Habit({required this.id, required this._name});

  final String id;
  final String _name;
  String get name => tr(_name);

  /// Vorschläge; eigene kommen dazu.
  static const suggestions = [
    Habit(id: 'alcohol', name: 'Alkohol getrunken'),
    Habit(id: 'lateCaffeine', name: 'Koffein nach 14 Uhr'),
    Habit(id: 'lateMeal', name: 'Spät gegessen'),
    Habit(id: 'screenInBed', name: 'Bildschirm im Bett'),
    Habit(id: 'mobility', name: 'Gedehnt oder Mobility'),
    Habit(id: 'relaxation', name: 'Atemübung oder Meditation'),
    Habit(id: 'nap', name: 'Mittagsschlaf'),
    Habit(id: 'stressfulDay', name: 'Stressiger Tag'),
  ];

  @override
  bool operator ==(Object other) => other is Habit && other.id == id && other._name == _name;

  @override
  int get hashCode => Object.hash(id, _name);
}

/// Gewählte Gewohnheiten und die Antworten je Tag. Abgewählte behalten ihre Antworten.
final class HabitLog {
  const HabitLog({this.habits = const [], this.answers = const {}});

  final List<Habit> habits;

  /// Tag → Kennung → ja/nein. Ohne Eintrag ist die Frage offen und zählt nicht.
  final Map<CalendarDay, Map<String, bool>> answers;

  bool? answer(String id, CalendarDay day) => answers[day]?[id];

  /// Gewohnheiten ohne Antwort an diesem Tag.
  List<Habit> open(CalendarDay day) => [
    for (final habit in habits)
      if (answer(habit.id, day) == null) habit,
  ];

  /// `null` nimmt die Antwort zurück.
  HabitLog answering(String id, CalendarDay day, bool? value) {
    final changed = {...?answers[day]}..remove(id);
    if (value != null) changed[id] = value;
    return HabitLog(
      habits: habits,
      answers: {
        for (final MapEntry(:key, value: values) in answers.entries)
          if (key != day) key: values,
        if (changed.isNotEmpty) day: changed,
      },
    );
  }

  /// Alle offenen Fragen eines Tages mit „Nein“ beantworten.
  HabitLog restNo(CalendarDay day) => open(day).fold(this, (log, habit) => log.answering(habit.id, day, false));

  HabitLog choosing(Habit habit, {required bool chosen}) => HabitLog(
    habits: [
      for (final item in habits)
        if (item.id != habit.id) item,
      if (chosen) habit,
    ],
    answers: answers,
  );

  Map<String, Object?> toJson() => {
    'habits': [
      for (final habit in habits) {'id': habit.id, 'name': habit._name},
    ],
    'days': {
      for (final MapEntry(key: day, value: values) in answers.entries)
        day.iso: {
          'yes': [
            for (final MapEntry(:key, :value) in values.entries)
              if (value) key,
          ],
          'no': [
            for (final MapEntry(:key, :value) in values.entries)
              if (!value) key,
          ],
        },
    },
  };

  static HabitLog? fromJson(Object? json) {
    if (json is! Map) return null;
    final habits = json['habits'];
    final days = json['days'];
    return HabitLog(
      habits: [
        if (habits is List)
          for (final item in habits)
            if (item case {'id': final String id, 'name': final String name}) Habit(id: id, name: name),
      ],
      answers: {
        if (days is Map)
          for (final MapEntry(:key, :value) in days.entries)
            if ((CalendarDay.tryParse('$key'), value) case (final day?, final Map<Object?, Object?> lists))
              day: {
                if (lists['no'] case final List<Object?> ids)
                  for (final id in ids) '$id': false,
                if (lists['yes'] case final List<Object?> ids)
                  for (final id in ids) '$id': true,
              },
      },
    );
  }
}

/// Werte der folgenden Nacht bzw. des Morgens danach.
enum HabitMeasure {
  recovery('Erholung', '', higherIsBetter: true),
  hrv('HRV', 'ms', higherIsBetter: true),
  restingHeartRate('Ruhepuls', 'bpm', higherIsBetter: false),
  sleep('Schlaf', 'min', higherIsBetter: true);

  const HabitMeasure(this._label, this.unit, {required this.higherIsBetter});

  final String _label;
  String get label => tr(_label);
  final String unit;
  final bool higherIsBetter;

  double? of(DailyMetrics metrics) => switch (this) {
    recovery => metrics.trainingReadiness,
    hrv => metrics.hrvLastNightAverage,
    restingHeartRate => metrics.restingHeartRate,
    sleep => switch (metrics.sleepSeconds) {
      final seconds? => seconds / 60,
      null => null,
    },
  };
}

/// Mittlerer Unterschied nach Tagen mit und ohne die Gewohnheit. [isClear]: größer als die übliche Schwankung.
typedef HabitDifference = ({HabitMeasure measure, double withHabit, double without, bool isClear});

final class HabitEffect {
  const HabitEffect({required this.habit, required this.yesDays, required this.noDays, required this.differences});

  final Habit habit;

  /// Beantwortete Tage, zu denen es Werte der Nacht danach gibt.
  final int yesDays;
  final int noDays;

  /// Leer, solange zu wenige Tage beantwortet sind.
  final List<HabitDifference> differences;

  int get missingYes => math.max(0, HabitEffects.minDays - yesDays);
  int get missingNo => math.max(0, HabitEffects.minDays - noDays);
}

/// Vergleich nach festen Regeln. Er zeigt einen Zusammenhang, keine Ursache.
abstract final class HabitEffects {
  /// So viele Tage mit und so viele ohne braucht ein Vergleich.
  static const minDays = 7;

  /// Betrachteter Zeitraum in Tagen.
  static const windowDays = 180;

  /// Welch-t, ab dem ein Unterschied als klar gilt. Strenger als die üblichen 2, weil je Gewohnheit vier Werte
  /// verglichen werden und sonst zu oft der Zufall auffiele.
  static const clearT = 2.6;

  static List<HabitEffect> of(HabitLog log, List<DailyMetrics> days, {required CalendarDay today}) {
    final byDay = {for (final metrics in days) metrics.day: metrics};
    final since = today.adding(-windowDays);
    return [for (final habit in log.habits) _effect(habit, log, byDay, since)];
  }

  static HabitEffect _effect(Habit habit, HabitLog log, Map<CalendarDay, DailyMetrics> byDay, CalendarDay since) {
    final groups = {true: <DailyMetrics>[], false: <DailyMetrics>[]};
    for (final MapEntry(key: day, value: values) in log.answers.entries) {
      final answer = values[habit.id];
      // Die Nacht danach steht beim Folgetag.
      final next = byDay[day.adding(1)];
      if (answer == null || day < since || next == null) continue;
      if (HabitMeasure.values.any((measure) => measure.of(next) != null)) groups[answer]!.add(next);
    }
    return HabitEffect(
      habit: habit,
      yesDays: groups[true]!.length,
      noDays: groups[false]!.length,
      differences: [
        for (final measure in HabitMeasure.values)
          ?_difference(
            measure,
            [for (final metrics in groups[true]!) ?measure.of(metrics)],
            [for (final metrics in groups[false]!) ?measure.of(metrics)],
          ),
      ],
    );
  }

  static HabitDifference? _difference(HabitMeasure measure, List<double> yes, List<double> no) {
    if (yes.length < minDays || no.length < minDays) return null;
    final (yesMean, yesVariance) = _stats(yes);
    final (noMean, noVariance) = _stats(no);
    final difference = yesMean - noMean;
    final error = math.sqrt(yesVariance / yes.length + noVariance / no.length);
    return (
      measure: measure,
      withHabit: yesMean,
      without: noMean,
      isClear: error == 0 ? difference.abs() > 1e-9 : difference.abs() / error >= clearT,
    );
  }

  static (double, double) _stats(List<double> values) {
    final mean = values.fold(0.0, (sum, value) => sum + value) / values.length;
    final squares = values.fold(0.0, (sum, value) => sum + (value - mean) * (value - mean));
    return (mean, squares / (values.length - 1));
  }
}
