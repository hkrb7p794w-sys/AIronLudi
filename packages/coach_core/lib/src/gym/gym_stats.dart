import 'dart:math' as math;

import '../calendar/calendar_day.dart';
import '../l10n/l10n.dart';
import '../units/units.dart';
import '../util/german_format.dart';
import 'exercise_library.dart';
import 'gym_session.dart';

/// Ein Tag im Verlauf einer Übung.
final class GymStatsPoint {
  GymStatsPoint({
    required this.day,
    required this.topWeightKg,
    required this.oneRepMaxKg,
    required this.bestReps,
    required this.volumeKg,
    required this.sets,
  });

  final CalendarDay day;

  /// Schwerstes Gewicht des Tages.
  final double topWeightKg;

  /// Bestes geschätztes 1RM des Tages.
  final double? oneRepMaxKg;

  /// Meiste Wiederholungen in einem Satz.
  final int bestReps;
  final double volumeKg;
  final List<LoggedSet> sets;

  CalendarDay get id => day;
}

/// Bestwerte einer Übung.
final class GymRecords {
  const GymRecords({this.heaviestKg, this.bestOneRepMaxKg, this.mostReps, this.bestVolumeKg});

  final double? heaviestKg;
  final double? bestOneRepMaxKg;
  final int? mostReps;
  final double? bestVolumeKg;

  @override
  bool operator ==(Object other) =>
      other is GymRecords &&
      other.heaviestKg == heaviestKg &&
      other.bestOneRepMaxKg == bestOneRepMaxKg &&
      other.mostReps == mostReps &&
      other.bestVolumeKg == bestVolumeKg;

  @override
  int get hashCode => Object.hash(heaviestKg, bestOneRepMaxKg, mostReps, bestVolumeKg);
}

/// Beste Leistung einer früheren Einheit: der Arbeitssatz mit der höchsten Last, bei Gleichstand mit den meisten
/// Wiederholungen (bei Körpergewicht bzw. Halteübungen die meisten Wiederholungen bzw. Sekunden).
final class GymPerformance {
  const GymPerformance({required this.day, required this.weightKg, required this.reps});

  final CalendarDay day;
  final double weightKg;
  final int reps;

  CalendarDay get id => day;

  /// „80 kg × 10“, „× 12“ (Körpergewicht), „+10 kg × 8“ (Zusatz), „45 s“ (Halteübung).
  String text({bool isTime = false, bool allowsAssistance = false}) {
    final amount = isTime ? '$reps s' : '× $reps';
    if (weightKg == 0) return isTime ? amount : tr('{0} Wdh.', [reps]);
    final weight = allowsAssistance
        ? (weightKg > 0
              ? tr('+{0} kg', [GermanFormat.number(weightKg)])
              : tr('{0} kg Hilfe', [GermanFormat.number(-weightKg)]))
        : Units.text('${GermanFormat.number(weightKg)} kg');
    return '$weight $amount';
  }

  @override
  bool operator ==(Object other) =>
      other is GymPerformance && other.day == day && other.weightKg == weightKg && other.reps == reps;

  @override
  int get hashCode => Object.hash(day, weightKg, reps);

  @override
  String toString() => 'GymPerformance($day, $weightKg × $reps)';
}

double? _maxOrNull(Iterable<double> values) => values.isEmpty ? null : values.reduce(math.max);

/// Kennzahlen je Übung: geschätztes 1RM, Bestwerte und Verlauf (wie die Statistik in GymBook).
abstract final class GymStats {
  /// Geschätztes Maximalgewicht für eine Wiederholung nach Epley: Gewicht × (1 + Wdh./30). Über 12 Wiederholungen
  /// wird die Schätzung ungenau und nicht ausgewiesen.
  static double? estimatedOneRepMax({required double weightKg, required int reps}) {
    if (weightKg <= 0 || reps <= 0 || reps > 12) return null;
    return reps == 1 ? weightKg : weightKg * (1 + reps / 30);
  }

  /// Verlauf einer Übung, alt → neu; mehrere Einheiten am selben Tag zusammengelegt.
  static List<GymStatsPoint> history(String exerciseID, {required List<GymSession> sessions}) {
    final byDay = <CalendarDay, List<LoggedSet>>{};
    for (final session in sessions) {
      for (final exercise in session.exercises) {
        if (exercise.exerciseID == exerciseID) byDay.putIfAbsent(session.day, () => []).addAll(exercise.doneSets);
      }
    }
    final days = byDay.keys.toList()..sort();
    return [
      for (final day in days)
        if (byDay[day] case final sets? when sets.isNotEmpty)
          GymStatsPoint(
            day: day,
            topWeightKg: sets.map((set) => set.weightKg).reduce(math.max),
            oneRepMaxKg: _maxOrNull(
              sets.map((set) => estimatedOneRepMax(weightKg: set.weightKg, reps: set.reps)).nonNulls,
            ),
            bestReps: sets.map((set) => set.reps).reduce(math.max),
            volumeKg: sets.fold(0, (sum, set) => sum + set.loadKg * set.reps),
            sets: sets,
          ),
    ];
  }

  /// Die letzten [limit] Einheiten einer Übung, neueste zuerst – als Orientierung unter der Eingabe.
  static List<GymPerformance> recentPerformances(
    String exerciseID, {
    required List<GymSession> sessions,
    int limit = 5,
  }) {
    final points = history(exerciseID, sessions: sessions);
    final recent = points.sublist(math.max(0, points.length - limit)).reversed;
    return [
      for (final point in recent)
        if (point.sets.isNotEmpty)
          () {
            var best = point.sets.first;
            for (final set in point.sets.skip(1)) {
              // Swift `max(by:)` behält bei Gleichstand das erste Element.
              if (best.weightKg < set.weightKg || (best.weightKg == set.weightKg && best.reps < set.reps)) best = set;
            }
            return GymPerformance(day: point.day, weightKg: best.weightKg, reps: best.reps);
          }(),
    ];
  }

  /// Arbeitssätze der letzten Einheit mit dieser Übung – für die Spalte „Zuletzt“ je Satz.
  static List<LoggedSet> previousSets(String exerciseID, {required List<GymSession> sessions}) =>
      history(exerciseID, sessions: sessions).lastOrNull?.sets ?? const [];

  /// Bestwert, den dieser gerade erledigte Satz aufstellt, gegenüber allen früheren Einheiten und den bereits
  /// erledigten Sätzen der laufenden; `null` = keiner. Ohne Verlauf gibt es keinen Rekord, Aufwärmsätze zählen nicht.
  static String? liveRecord(
    LoggedSet set, {
    required LoggedExercise of,
    required GymSession session,
    required List<GymSession> before,
    bool isTime = false,
  }) {
    if (!set.done || set.reps <= 0 || set.kind == SetKind.warmup) return null;
    final earlier = history(of.exerciseID, sessions: [...before.where((other) => other.id != session.id)]);
    if (earlier.isEmpty) return null;
    final others = [
      for (final point in earlier) ...point.sets,
      for (final exercise in session.exercises)
        if (exercise.exerciseID == of.exerciseID)
          for (final other in exercise.doneSets)
            if (other.id != set.id) other,
    ];
    if (set.weightKg > 0) {
      final heaviest = others.map((other) => other.weightKg).reduce(math.max);
      if (set.weightKg > math.max(heaviest, 0)) {
        return tr('Neues Höchstgewicht: {0} kg', [GermanFormat.number(set.weightKg)]);
      }
      if (isTime) return null;
      double? estimate(LoggedSet value) => estimatedOneRepMax(weightKg: value.weightKg, reps: value.reps);
      final best = estimate(set);
      if (best != null && best > (_maxOrNull(others.map(estimate).nonNulls) ?? 0) + 0.01) {
        return tr('Bestes geschätztes 1RM: {0} kg', [GermanFormat.number(best.roundToDouble())]);
      }
      return null;
    }
    if (set.weightKg < 0 || others.any((other) => other.weightKg > 0)) return null;
    final most = others.where((other) => other.weightKg == 0).map((other) => other.reps).fold(0, math.max);
    if (set.reps <= most) return null;
    return isTime ? tr('Neue Bestzeit: {0} s', [set.reps]) : tr('Neuer Bestwert: {0} Wiederholungen', [set.reps]);
  }

  /// Kennungen der zuletzt trainierten Übungen, neueste zuerst.
  static List<String> recentExercises(List<GymSession> sessions, {int limit = 8}) {
    final sorted = [...sessions]..sort((a, b) => b.start.compareTo(a.start));
    final result = <String>{};
    for (final session in sorted) {
      for (final exercise in session.exercises) {
        if (exercise.doneSets.isNotEmpty) result.add(exercise.exerciseID);
        if (result.length >= limit) return result.toList();
      }
    }
    return result.toList();
  }

  /// Gewicht, das nach derselben Schätzung (Epley) für [reps] Wiederholungen reicht, auf 0,5 kg abgerundet.
  static double weightFor({required double oneRepMaxKg, required int reps}) =>
      ((reps <= 1 ? oneRepMaxKg : oneRepMaxKg / (1 + reps / 30)) * 2).floorToDouble() / 2;

  static GymRecords records(List<GymStatsPoint> points) => GymRecords(
    heaviestKg: _maxOrNull(points.map((point) => point.topWeightKg).where((value) => value > 0)),
    bestOneRepMaxKg: _maxOrNull(points.map((point) => point.oneRepMaxKg).nonNulls),
    mostReps: points.isEmpty ? null : points.map((point) => point.bestReps).reduce(math.max),
    bestVolumeKg: _maxOrNull(points.map((point) => point.volumeKg).where((value) => value > 0)),
  );

  /// Neue Bestwerte einer gerade beendeten Einheit gegenüber allen früheren Einheiten.
  static List<String> newRecords(GymSession session, {required List<GymSession> before}) {
    final result = <String>[];
    final earlier = before.where((other) => other.id != session.id && other.start.isBefore(session.start)).toList();
    for (final exercise in session.exercises) {
      final sets = exercise.doneSets;
      if (sets.isEmpty) continue;
      final old = records(history(exercise.exerciseID, sessions: earlier));
      if (old.heaviestKg == null && old.mostReps == null) continue; // erste Einheit ist kein Rekord
      final top = sets.map((set) => set.weightKg).reduce(math.max);
      final best = _maxOrNull(sets.map((set) => estimatedOneRepMax(weightKg: set.weightKg, reps: set.reps)).nonNulls);
      if (top > 0 && top > (old.heaviestKg ?? 0)) {
        result.add(tr('{0}: neues Höchstgewicht {1} kg', [tr(exercise.name), GermanFormat.number(top)]));
      } else if (best != null && best > (old.bestOneRepMaxKg ?? 0) + 0.01) {
        result.add(
          tr('{0}: bestes geschätztes 1RM {1} kg', [tr(exercise.name), GermanFormat.number(best.roundToDouble())]),
        );
      } else if (top == 0) {
        final reps = sets.map((set) => set.reps).reduce(math.max);
        final isTime = ExerciseLibrary.info(exercise.exerciseID)?.tracking == ExerciseTracking.time;
        if (reps > (old.mostReps ?? 0)) {
          result.add(
            tr('{0}: {1} {2} – Bestwert', [tr(exercise.name), reps, isTime ? tr('Sekunden') : tr('Wiederholungen')]),
          );
        }
      }
    }
    return result;
  }
}
