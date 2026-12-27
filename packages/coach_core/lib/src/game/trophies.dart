import 'dart:math' as math;

import '../analysis/activity_feed.dart';
import '../calendar/calendar_day.dart';
import '../garmin/activity_kind.dart';
import '../garmin/garmin_activity.dart';
import '../gym/gym_session.dart';
import '../l10n/l10n.dart';
import '../profile/plan_adjustments.dart';
import '../units/units.dart';
import '../util/german_format.dart';

part 'trophy_catalog.dart';

enum TrophyTier {
  bronze('Bronze', 10),
  silver('Silber', 25),
  gold('Gold', 50),
  platinum('Platin', 100);

  const TrophyTier(this._label, this.points);

  final String _label;
  String get label => tr(_label);
  final int points;
}

/// Disziplin oder Bereich, zu dem eine Trophäe gehört.
enum TrophyArea {
  running('Laufen'),
  cycling('Radfahren'),
  indoor('Rad drinnen'),
  swimming('Schwimmen'),
  strength('Kraft'),
  mobility('Mobilität'),
  variety('Vielfalt'),
  consistency('Beständigkeit'),
  nutrition('Ernährung'),
  community('Freunde');

  const TrophyArea(this._label);

  final String _label;
  String get label => tr(_label);
}

/// Was gezählt wird. Bewusst nur Gesamtwerte, die längste Einheit und Beständigkeit: nichts je Woche, kein Tempo, kein
/// Kaloriendefizit und kein Gewicht (Schutzgrenzen aus `GoalRules`).
enum TrophyMetric {
  runCount('{0} Läufe'),
  runLongest('{0} km in einem Lauf', 'km'),
  runTotal('{0} km gelaufen', 'km'),
  runClimb('{0} Höhenmeter gelaufen', 'm'),
  bikeCount('{0} Radfahrten'),
  bikeLongest('{0} km in einer Fahrt', 'km'),
  bikeTotal('{0} km Rad gefahren', 'km'),
  bikeClimbDay('{0} Höhenmeter in einer Fahrt', 'm'),
  bikeClimb('{0} Höhenmeter auf dem Rad', 'm'),
  indoorCount('{0} Fahrten auf dem Trainer'),
  indoorHours('{0} Stunden auf dem Trainer', 'h'),
  swimCount('{0} Schwimmeinheiten'),
  swimLongest('{0} km in einer Schwimmeinheit', 'km'),
  swimTotal('{0} km geschwommen', 'km'),
  strengthCount('{0} Krafteinheiten'),
  strengthSets('{0} Sätze'),
  strengthTons('{0} Tonnen bewegt', 't'),
  strengthExercises('{0} verschiedene Übungen'),
  mobilityDays('An {0} Tagen Mobilität oder Yoga'),
  others('{0} Einheiten in anderen Sportarten'),
  kinds('{0} verschiedene Sportarten'),
  triWeeks('{0} Wochen mit Schwimmen, Rad und Laufen'),
  workouts('{0} Trainings'),
  streak('{0} Tage in Folge etwas erfasst'),
  planWeeks('{0} Wochen in Folge mindestens 80 % des Plans'),
  level('Stufe {0} erreicht'),
  meals('An {0} Tagen Essen erfasst'),
  friends('{0} Freunde'),
  wins('{0} Challenges gewonnen'),
  platinum('Alle anderen Trophäen dieser Disziplin');

  const TrophyMetric(this._detail, [this.unit]);

  final String _detail;
  final String? unit;

  static const _single = <TrophyMetric, String>{
    runCount: 'Den ersten Lauf aufgezeichnet',
    bikeCount: 'Die erste Radfahrt aufgezeichnet',
    indoorCount: 'Die erste Fahrt auf dem Trainer',
    swimCount: 'Die erste Schwimmeinheit aufgezeichnet',
    strengthCount: 'Die erste Krafteinheit erfasst',
    mobilityDays: 'Die erste Einheit Mobilität oder Yoga',
    others: 'Die erste Einheit in einer anderen Sportart',
    triWeeks: 'Schwimmen, Rad und Laufen in einer Woche',
    workouts: 'Erstes Training erfasst',
    planWeeks: 'Eine Woche mit mindestens 80 % des Plans',
    friends: 'Erste Freundschaft',
    wins: 'Erste Challenge gewonnen',
  };

  /// In Meilen stünden 21 und 42 km als 13 und 26,1 da; gemeint sind Halbmarathon und Marathon.
  double shownTarget(double target) => switch (this) {
    runLongest when Units.isImperial && target == 21 => 21.0975,
    runLongest when Units.isImperial && target == 42 => 42.195,
    _ => target,
  };

  String detail(double target) => switch (this) {
    _ when target == 1 && _single[this] != null => tr(_single[this]!),
    runClimb when Units.isImperial => tr('{0} ft Anstieg gelaufen', [_feet(target)]),
    bikeClimbDay when Units.isImperial => tr('{0} ft Anstieg in einer Fahrt', [_feet(target)]),
    bikeClimb when Units.isImperial => tr('{0} ft Anstieg auf dem Rad', [_feet(target)]),
    _ => tr(_detail, [GermanFormat.compact(shownTarget(target))]),
  };

  static String _feet(double meters) => GermanFormat.compact(Units.number(meters, 'm').roundToDouble());
}

final class Trophy {
  const Trophy(this.id, this.area, this.tier, this._title, this.symbol, this.metric, this.target);

  final String id;
  final TrophyArea area;
  final TrophyTier tier;
  final String _title;
  String get title => tr(_title);
  final String symbol;
  final TrophyMetric metric;
  final double target;

  String get detail => metric.detail(target);
  int get points => tier.points;

  @override
  String toString() => 'Trophy($id)';
}

/// Woraus Trophäen berechnet werden; alles liegt auf dem Gerät.
final class TrophyInputs {
  const TrophyInputs({
    required this.today,
    this.activities = const [],
    this.gym = const [],
    this.mobilityDays = const {},
    this.mealDays = const {},
    this.bestStreak = 0,
    this.planWeeks = 0,
    this.level = 0,
    this.friends = 0,
    this.challengesWon = 0,
  });

  final CalendarDay today;
  final List<GarminActivity> activities;
  final List<GymSession> gym;
  final Set<CalendarDay> mobilityDays;
  final Set<CalendarDay> mealDays;
  final int bestStreak;
  final int planWeeks;
  final int level;
  final int friends;
  final int challengesWon;
}

/// Stand je Messgröße mit den Tagen, an denen er gewachsen ist.
final class TrophyProgress {
  TrophyProgress._(this._points);

  /// Kürzere Einheiten zählen nicht mit (versehentlich gestartet); ihre Strecke schon.
  static const minimumSeconds = 600.0;

  static final empty = TrophyProgress._(const {});

  final Map<TrophyMetric, List<(CalendarDay, double)>> _points;

  double value(TrophyMetric metric) => _points[metric]?.lastOrNull?.$2 ?? 0;

  /// Tag, an dem der Wert [target] erstmals erreicht hat.
  CalendarDay? reached(TrophyMetric metric, double target) =>
      _points[metric]?.where((point) => point.$2 >= target).firstOrNull?.$1;

  double fraction(Trophy trophy) =>
      trophy.target <= 0 ? 0 : (value(trophy.metric) / trophy.target).clamp(0.0, 1.0).toDouble();

  factory TrophyProgress.compute(TrophyInputs inputs) {
    final points = <TrophyMetric, List<(CalendarDay, double)>>{};
    void raise(TrophyMetric metric, CalendarDay day, double value) {
      final list = points.putIfAbsent(metric, () => []);
      if (value > (list.lastOrNull?.$2 ?? 0)) list.add((day, value));
    }

    void add(TrophyMetric metric, CalendarDay day, [double amount = 1]) {
      if (amount > 0) raise(metric, day, (points[metric]?.lastOrNull?.$2 ?? 0) + amount);
    }

    final entries = ActivityFeed.entries(
      activities: [
        for (final activity in inputs.activities)
          if (activity.counts) activity,
      ],
      gym: [for (final session in inputs.gym) GymItem.fromSession(session)],
    ).where((entry) => entry.day <= inputs.today).toList()..sort((a, b) => a.sortKey.compareTo(b.sortKey));

    final kinds = <ActivityKind>{};
    final weeks = <CalendarDay, Set<ActivitySport>>{};
    final mobility = {...inputs.mobilityDays};
    for (final entry in entries) {
      final day = entry.day;
      final activity = entry.activity;
      final kind = activity == null ? ActivityKind.strength : ActivityKind.ofActivity(activity);
      final long = activity == null || entry.gym != null || (activity.activeSeconds ?? 0) >= minimumSeconds;
      final km = (activity?.distanceMeters ?? 0) / 1000;
      final climb = activity?.elevationGain ?? 0;
      switch (entry.sport) {
        case ActivitySport.run:
          if (long) add(TrophyMetric.runCount, day);
          raise(TrophyMetric.runLongest, day, km);
          add(TrophyMetric.runTotal, day, km);
          add(TrophyMetric.runClimb, day, climb);
        case ActivitySport.bike:
          if (long) add(TrophyMetric.bikeCount, day);
          raise(TrophyMetric.bikeLongest, day, km);
          add(TrophyMetric.bikeTotal, day, km);
          raise(TrophyMetric.bikeClimbDay, day, climb);
          add(TrophyMetric.bikeClimb, day, climb);
          final key = activity?.typeKey ?? '';
          if (key.contains('indoor') || key.contains('virtual')) {
            if (long) add(TrophyMetric.indoorCount, day);
            add(TrophyMetric.indoorHours, day, (activity?.activeSeconds ?? 0) / 3600);
          }
        case ActivitySport.swim:
          if (long) add(TrophyMetric.swimCount, day);
          raise(TrophyMetric.swimLongest, day, km);
          add(TrophyMetric.swimTotal, day, km);
        case ActivitySport.strength:
          if (long) add(TrophyMetric.strengthCount, day);
        case ActivitySport.other:
          if (!long || !kind.workout) break;
          if (kind == ActivityKind.mobility || kind == ActivityKind.yoga) {
            mobility.add(day);
          } else {
            add(TrophyMetric.others, day);
          }
      }
      if (!long || !kind.workout) continue;
      add(TrophyMetric.workouts, day);
      kinds.add(kind);
      raise(TrophyMetric.kinds, day, kinds.length.toDouble());
      const triathlon = {ActivitySport.swim, ActivitySport.bike, ActivitySport.run};
      final week = weeks.putIfAbsent(PlanAdjustments.monday(day), () => {});
      if (triathlon.contains(entry.sport) && week.add(entry.sport) && week.length == triathlon.length) {
        add(TrophyMetric.triWeeks, day);
      }
    }

    final exercises = <String>{};
    for (final session in [...inputs.gym]..sort((a, b) => a.start.compareTo(b.start))) {
      if (session.day > inputs.today) continue;
      add(TrophyMetric.strengthSets, session.day, session.doneSetCount.toDouble());
      add(TrophyMetric.strengthTons, session.day, session.volumeKg / 1000);
      exercises.addAll([
        for (final exercise in session.exercises)
          if (exercise.doneSets.isNotEmpty) exercise.exerciseID,
      ]);
      raise(TrophyMetric.strengthExercises, session.day, exercises.length.toDouble());
    }
    for (final (metric, days) in [(TrophyMetric.mobilityDays, mobility), (TrophyMetric.meals, inputs.mealDays)]) {
      for (final day in days.where((day) => day <= inputs.today).toList()..sort()) {
        add(metric, day);
      }
    }
    for (final (metric, value) in [
      (TrophyMetric.streak, inputs.bestStreak),
      (TrophyMetric.planWeeks, inputs.planWeeks),
      (TrophyMetric.level, inputs.level),
      (TrophyMetric.friends, inputs.friends),
      (TrophyMetric.wins, inputs.challengesWon),
    ]) {
      raise(metric, inputs.today, value.toDouble());
    }
    return TrophyProgress._(points);
  }
}

/// Erreichte Trophäen mit Datum. Was einmal erreicht ist, bleibt – auch wenn Aktivitäten später fehlen.
final class TrophyCollection {
  TrophyCollection(Map<String, CalendarDay> earned) : earned = Map.unmodifiable(earned);

  static final empty = TrophyCollection(const {});

  /// Kennung → Tag; Kennungen einer neueren App-Version bleiben erhalten, zählen hier aber nicht.
  final Map<String, CalendarDay> earned;

  static TrophyCollection fromJson(Object? json) => TrophyCollection({
    if (json is Map)
      for (final MapEntry(:key, :value) in json.entries)
        if (key is String && value is String) key: ?CalendarDay.tryParse(value),
  });

  Map<String, String> toJson() => {for (final MapEntry(:key, :value) in earned.entries) key: value.iso};

  bool has(Trophy trophy) => earned.containsKey(trophy.id);
  CalendarDay? day(Trophy trophy) => earned[trophy.id];

  /// Neueste zuerst, am selben Tag die wertvollste.
  List<Trophy> get trophies =>
      [
        for (final trophy in TrophyCatalog.all)
          if (has(trophy)) trophy,
      ]..sort((a, b) {
        final byDay = day(b)!.compareTo(day(a)!);
        return byDay != 0 ? byDay : b.points.compareTo(a.points);
      });

  int get points => trophies.fold(0, (sum, trophy) => sum + trophy.points);
  int count(TrophyTier tier) => trophies.where((trophy) => trophy.tier == tier).length;

  /// Beide Stände zusammen; je Trophäe gilt der frühere Tag.
  TrophyCollection merged(TrophyCollection other) {
    final result = {...earned};
    for (final MapEntry(:key, :value) in other.earned.entries) {
      final known = result[key];
      if (known == null || value < known) result[key] = value;
    }
    return TrophyCollection(result);
  }

  /// Neu Erreichtes ergänzen; Platin folgt aus allen übrigen Trophäen der Disziplin.
  TrophyCollection updated(TrophyProgress progress) {
    final result = {...earned};
    for (final trophy in TrophyCatalog.all) {
      if (trophy.tier == TrophyTier.platinum || result.containsKey(trophy.id)) continue;
      if (progress.reached(trophy.metric, trophy.target) case final day?) result[trophy.id] = day;
    }
    for (final trophy in TrophyCatalog.all) {
      if (trophy.tier != TrophyTier.platinum || result.containsKey(trophy.id)) continue;
      final days = [
        for (final other in TrophyCatalog.of(trophy.area))
          if (other.tier != TrophyTier.platinum) result[other.id],
      ];
      if (days.contains(null)) continue;
      result[trophy.id] = days.nonNulls.reduce((a, b) => a < b ? b : a);
    }
    return TrophyCollection(result);
  }

  /// Anteil auf dem Weg zu [trophy]; bei Platin der Anteil der übrigen Trophäen.
  double fraction(Trophy trophy, TrophyProgress progress) {
    if (has(trophy)) return 1;
    if (trophy.tier != TrophyTier.platinum) return progress.fraction(trophy);
    final others = TrophyCatalog.of(trophy.area).where((other) => other.tier != TrophyTier.platinum).toList();
    return others.where(has).length / math.max(others.length, 1);
  }

  /// „12 / 21 km“, bei Platin „3 / 12“.
  String progressText(Trophy trophy, TrophyProgress progress) {
    if (trophy.tier == TrophyTier.platinum) {
      final others = TrophyCatalog.of(trophy.area).where((other) => other.tier != TrophyTier.platinum).toList();
      return '${others.where(has).length} / ${others.length}';
    }
    final value = math.min(progress.value(trophy.metric), trophy.target);
    // Abrunden: „21 / 21 km“ stünde sonst schon vor dem Ziel da.
    final shown = trophy.target < 10 ? (value * 10).floorToDouble() / 10 : value.floorToDouble();
    final target = trophy.metric.shownTarget(trophy.target);
    final unit = trophy.metric.unit;
    if (unit == 'm') {
      final current = Units.number(shown, 'm').floorToDouble();
      final goal = Units.number(target, 'm').roundToDouble();
      return '${GermanFormat.compact(current)} / ${GermanFormat.compact(goal)} ${Units.unit('m')}';
    }
    final text = '${GermanFormat.compact(shown)} / ${GermanFormat.compact(target)}';
    return unit == null ? text : Units.text('$text $unit');
  }

  /// Die Trophäe, die am nächsten liegt.
  Trophy? next(TrophyProgress progress) {
    Trophy? best;
    var share = 0.0;
    for (final trophy in TrophyCatalog.all) {
      if (has(trophy)) continue;
      final value = fraction(trophy, progress);
      if (best == null || value > share) (best, share) = (trophy, value);
    }
    return best;
  }
}

/// Trophäen einer Person (`GET /v1/game/trophies`).
final class TrophyPerson {
  const TrophyPerson({required this.username, required this.displayName, required this.me, required this.collection});

  final String username;
  final String displayName;
  final bool me;
  final TrophyCollection collection;

  static TrophyPerson? fromJson(Object? json) => switch (json) {
    {
      'username': final String username,
      'displayName': final String displayName,
      'me': final bool me,
      'items': final Map<Object?, Object?> items,
    } =>
      TrophyPerson(username: username, displayName: displayName, me: me, collection: TrophyCollection.fromJson(items)),
    _ => null,
  };
}
