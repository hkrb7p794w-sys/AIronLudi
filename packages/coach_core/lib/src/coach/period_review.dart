/// Monats- und Jahresrückblick (Funktionswunsch vom 22.12.2026), baut auf den Summen des Wochenberichts auf.
library;

import 'dart:math' as math;

import '../analysis/activity_feed.dart';
import '../calendar/calendar_day.dart';
import '../garmin/daily_metrics.dart';
import '../garmin/garmin_activity.dart';
import '../garmin/strength_duplicates.dart';
import '../l10n/l10n.dart';
import '../util/german_format.dart';
import 'weekly_report.dart';

/// Ein Monat oder ein ganzes Jahr ([month] `null`).
final class ReviewPeriod {
  const ReviewPeriod.month(this.year, int this.month);
  const ReviewPeriod.year(this.year) : month = null;

  static const _months = [
    'Januar', 'Februar', 'März', 'April', 'Mai', 'Juni', 'Juli', 'August', 'September', 'Oktober', 'November', //
    'Dezember',
  ];

  final int year;
  final int? month;

  bool get isYear => month == null;

  CalendarDay get start => CalendarDay(year, month ?? 1, 1);
  CalendarDay get end => (isYear ? CalendarDay(year + 1, 1, 1) : _shift(1).start).adding(-1);

  ReviewPeriod get previous => _shift(-1);
  ReviewPeriod get next => _shift(1);

  ReviewPeriod _shift(int by) {
    final month = this.month;
    if (month == null) return ReviewPeriod.year(year + by);
    final index = year * 12 + month - 1 + by;
    return ReviewPeriod.month(index ~/ 12, index % 12 + 1);
  }

  String get title => isYear ? '$year' : '${tr(_months[month! - 1])} $year';

  bool contains(CalendarDay day) => start <= day && day <= end;

  /// Kurzname eines Monats für Diagramme.
  static String monthInitial(int month) => tr(_months[month - 1]).substring(0, 1);

  @override
  bool operator ==(Object other) => other is ReviewPeriod && other.year == year && other.month == month;

  @override
  int get hashCode => Object.hash(year, month);
}

/// Balken im Rückblick: ein Monat (Jahr) bzw. eine Woche (Monat).
typedef ReviewBar = ({CalendarDay start, double minutes});

final class PeriodReview {
  const PeriodReview({
    required this.period,
    required this.isRunning,
    required this.now,
    required this.before,
    required this.gymVolumeKg,
    required this.gymVolumeBefore,
    required this.activeDays,
    required this.days,
    required this.longestStreak,
    required this.longest,
    required this.bars,
    required this.highlights,
  });

  final ReviewPeriod period;

  /// Läuft noch: verglichen wird mit demselben Abschnitt des Zeitraums davor.
  final bool isRunning;
  final WeeklyTotals now;
  final WeeklyTotals before;
  final double gymVolumeKg;
  final double gymVolumeBefore;

  /// Tage mit mindestens einer Einheit, von [days] bisherigen Tagen.
  final int activeDays;
  final int days;

  /// Meiste Trainingstage am Stück.
  final int longestStreak;

  /// Längste Aktivität (Strecke) je Sportart.
  final Map<ActivitySport, GarminActivity> longest;
  final List<ReviewBar> bars;
  final List<String> highlights;

  bool get isEmpty => now.sessions == 0 && now.averageSleepHours == null;

  static PeriodReview of(
    ReviewPeriod period, {
    required List<GarminActivity> activities,
    required List<DailyMetrics> days,
    required List<GymItem> gym,
    required CalendarDay today,
  }) {
    final isRunning = period.contains(today);
    final end = isRunning ? today : period.end;
    final length = period.start.daysUntil(end) + 1;
    final before = period.previous;
    // Laufender Zeitraum: gleich viele Tage, höchstens bis zum Ende des Vormonats.
    var beforeEnd = isRunning ? before.start.adding(length - 1) : before.end;
    if (beforeEnd > before.end) beforeEnd = before.end;

    final unique = [
      for (final activity in StrengthDuplicates.removing(activities))
        if (activity.counts) activity,
    ];
    WeeklyTotals totals(CalendarDay from, CalendarDay to) =>
        WeeklyReport.totals(
            activities: unique,
            days: days,
            gymDays: [for (final item in gym) CalendarDay.fromDate(item.start)],
            gymLoads: const {},
            from: from,
            to: to,
          )
          // Ohne Uhr aufgezeichnete Gym-Einheiten haben ihre eigene Dauer.
          ..minutes += _gymMinutes(unique, gym, from, to);
    double volume(CalendarDay from, CalendarDay to) => gym
        .where((item) => _within(CalendarDay.fromDate(item.start), from, to))
        .fold(0, (sum, item) => sum + item.volumeKg);

    final inPeriod = [
      for (final activity in unique)
        if (activity.day case final day? when _within(day, period.start, end)) activity,
    ];
    final active = {
      for (final activity in inPeriod) activity.day!,
      for (final item in gym)
        if (_within(CalendarDay.fromDate(item.start), period.start, end)) CalendarDay.fromDate(item.start),
    };
    final longest = <ActivitySport, GarminActivity>{};
    for (final activity in inPeriod) {
      if (activity.sport == ActivitySport.strength || activity.sport == ActivitySport.other) continue;
      final meters = activity.distanceMeters ?? 0;
      if (meters > (longest[activity.sport]?.distanceMeters ?? 0)) longest[activity.sport] = activity;
    }
    final now = totals(period.start, end);
    final then = totals(before.start, beforeEnd);
    final streak = _streak(active);
    return PeriodReview(
      period: period,
      isRunning: isRunning,
      now: now,
      before: then,
      gymVolumeKg: volume(period.start, end),
      gymVolumeBefore: volume(before.start, beforeEnd),
      activeDays: active.length,
      days: length,
      longestStreak: streak,
      longest: longest,
      bars: [
        for (final (from, to) in _parts(period))
          (start: from, minutes: from > end ? 0 : totals(from, to > end ? end : to).minutes),
      ],
      highlights: _highlights(period, now, then, isRunning: isRunning),
    );
  }

  static bool _within(CalendarDay day, CalendarDay from, CalendarDay to) => from <= day && day <= to;

  static double _gymMinutes(List<GarminActivity> activities, List<GymItem> gym, CalendarDay from, CalendarDay to) {
    final recorded = {
      for (final activity in activities)
        if (activity.sport == ActivitySport.strength) ?activity.day,
    };
    return gym
        .where((item) {
          final day = CalendarDay.fromDate(item.start);
          return _within(day, from, to) && !recorded.contains(day);
        })
        .fold(0, (sum, item) => sum + (item.minutes ?? 0));
  }

  static List<(CalendarDay, CalendarDay)> _parts(ReviewPeriod period) {
    if (period.isYear) {
      return [
        for (var month = 1; month <= 12; month++)
          (ReviewPeriod.month(period.year, month).start, ReviewPeriod.month(period.year, month).end),
      ];
    }
    // Kalenderwochen, am Rand auf den Monat gekürzt.
    final parts = <(CalendarDay, CalendarDay)>[];
    var from = period.start;
    while (from <= period.end) {
      final sunday = from.adding(6 - from.weekdayIndex);
      final to = sunday > period.end ? period.end : sunday;
      parts.add((from, to));
      from = to.adding(1);
    }
    return parts;
  }

  static int _streak(Set<CalendarDay> active) {
    var best = 0;
    for (final day in active) {
      if (active.contains(day.adding(-1))) continue;
      var length = 1;
      while (active.contains(day.adding(length))) {
        length += 1;
      }
      best = math.max(best, length);
    }
    return best;
  }

  static const _timesFrom = 3.0;

  static List<String> _highlights(
    ReviewPeriod period,
    WeeklyTotals now,
    WeeklyTotals before, {
    required bool isRunning,
  }) {
    final other = switch ((period.isYear, isRunning)) {
      (true, true) => tr('im selben Abschnitt des Vorjahres'),
      (true, false) => tr('im Vorjahr'),
      (false, true) => tr('im selben Abschnitt des Vormonats'),
      (false, false) => tr('im Vormonat'),
    };
    final lines = <String>[];
    if (now.sessions == 0) return [tr('Keine Einheit aufgezeichnet.')];
    if (before.minutes > 0) {
      final ratio = now.minutes / before.minutes;
      final change = ((ratio - 1) * 100).round();
      if (ratio >= _timesFrom) {
        lines.add(tr('{0}-mal so viel Trainingszeit wie {1}.', [GermanFormat.decimal(ratio), other]));
      } else if (change.abs() >= 10) {
        lines.add(
          tr('{0} % {1} Trainingszeit als {2}.', [change.abs(), change > 0 ? tr('mehr') : tr('weniger'), other]),
        );
      } else {
        lines.add(tr('Etwa so viel Trainingszeit wie {0}.', [other]));
      }
    }
    if ((now.averageSleepHours, before.averageSleepHours) case (final sleep?, final past?)) {
      final minutes = ((sleep - past) * 60).round();
      if (minutes.abs() >= 15) {
        lines.add(
          tr('Im Schnitt {0} min {1} Schlaf als {2}.', [
            minutes.abs(),
            minutes > 0 ? tr('mehr') : tr('weniger'),
            other,
          ]),
        );
      }
    }
    if ((now.averageRestingHeartRate, before.averageRestingHeartRate) case (final pulse?, final past?)) {
      final change = pulse - past;
      if (change.abs() >= 2) {
        lines.add(
          tr(
            'Der Ruhepuls lag {0} Schläge {1} als '
            '{2}.',
            [GermanFormat.number(change.abs()), change > 0 ? tr('höher') : tr('niedriger'), other],
          ),
        );
      }
    }
    return lines;
  }
}
