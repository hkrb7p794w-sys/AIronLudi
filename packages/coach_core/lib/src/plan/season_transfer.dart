import 'dart:convert';

import '../calendar/calendar_day.dart';
import '../coach/season_plan.dart';
import '../endurance/endurance_plan.dart';
import '../endurance/workout_export.dart';
import '../garmin/garmin_activity.dart';
import '../garmin/garmin_workout.dart';
import '../l10n/l10n.dart';
import '../util/fnv.dart';
import '../util/german_format.dart';
import 'bike_workouts.dart';
import 'season_adjustments.dart';
import 'season_schedule.dart';

/// Wohin eine Einheit übertragen wird.
enum TransferTarget {
  /// Garmin-Connect-Kalender → Uhr.
  garmin,

  /// intervals.icu → Zwift (Zwift holt die geplanten Workouts der nächsten Tage von dort).
  intervals,
}

/// Eine Einheit des Saisonplans, wie sie übertragen wird.
final class SeasonTransferItem {
  const SeasonTransferItem({
    required this.id,
    required this.target,
    required this.kind,
    required this.day,
    required this.name,
    required this.description,
    required this.fingerprint,
    this.watch,
    this.bike,
  });

  /// Woche und Art (`2027-01-11|swim`): je Woche und Art höchstens ein Workout.
  final String id;
  final TransferTarget target;
  final PlannedUnitKind kind;
  final CalendarDay day;
  final String name;
  final String description;

  /// Ändert sich bei jedem Unterschied in Inhalt oder Tag – dann wird ersetzt.
  final String fingerprint;

  /// Workout für die Uhr ([TransferTarget.garmin]).
  final WorkoutPlan? watch;

  /// Rad-Workout für Zwift ([TransferTarget.intervals]).
  final EnduranceWorkout? bike;
}

/// Was übertragen werden soll und welche schon erledigten Einheiten stehen bleiben.
final class SeasonTransferPlan {
  const SeasonTransferPlan({required this.items, required this.done});

  final List<SeasonTransferItem> items;

  /// IDs erledigter Einheiten: ihr Workout bleibt im Kalender (nicht löschen).
  final Set<String> done;

  List<SeasonTransferItem> of(TransferTarget target) => [
    for (final item in items)
      if (item.target == target) item,
  ];
}

/// Automatische Übertragung des Saisonplans (Entscheidung vom 08.12.2026, `docs/decisions.md`): Schwimmeinheiten
/// (und auf Wunsch Qualitätsläufe) in den Garmin-Kalender, Rad-Einheiten über intervals.icu an Zwift – immer der
/// wirksame Plan mit Anpassungen und Zeitrahmen. Der Garmin-Kalender reicht bis zum Ende der [garminWeeks]. Kalenderwoche
/// (diese eingeschlossen), Zwift über die nächsten [days] Tage.
///
/// Der Tag folgt der Musterwoche: Schwimmen Dienstag, sonst Donnerstag; Qualitätslauf Mittwoch (bis Freitag);
/// Zwift am Wochenende (Samstag, sonst Sonntag), in den Almere-Phasen das Zwift-Intervall unter der Woche (Dienstag
/// bis Freitag). Ist der Tag vorbei und die Einheit offen, rückt sie auf den nächsten passenden Tag. Auf der Uhr bleibt
/// sie danach bis Sonntag abrufbar: Sind die passenden Tage vorbei, rückt sie täglich auf heute, aber nie auf einen
/// Wettkampftag oder dahinter. Erledigte Einheiten bleiben stehen, wo sie waren.
abstract final class SeasonTransfer {
  /// Zwift: so viele Tage im Voraus.
  static const days = 14;

  /// Garmin-Kalender: so viele Kalenderwochen im Voraus, die laufende mitgezählt (Wunsch vom 23.12.2026).
  static const garminWeeks = 4;

  /// Letzter Tag (Sonntag), bis zu dem der Garmin-Kalender gefüllt wird.
  static CalendarDay garminLast(CalendarDay today) => today.adding(-today.weekdayIndex + garminWeeks * 7 - 1);

  /// Mögliche Wochentage (0 = Montag) einer Einheit in dieser Phase, bevorzugter zuerst.
  static List<int> weekdays(PlannedUnitKind kind, String phase) => switch (kind) {
    PlannedUnitKind.swim => const [1, 3],
    PlannedUnitKind.quality => const [2, 3, 4],
    PlannedUnitKind.bike when phase.startsWith('Almere') => const [1, 2, 3, 4],
    PlannedUnitKind.bike => const [5, 6],
    _ => const [],
  };

  /// Erster passender Tag ab [today] in der Woche ab [monday], höchstens bis [last]; `null`, wenn keiner bleibt.
  static CalendarDay? day(
    CalendarDay monday,
    List<int> weekdays, {
    required CalendarDay today,
    required CalendarDay last,
  }) {
    for (final weekday in weekdays) {
      final day = monday.adding(weekday);
      if (day >= today && day <= last) return day;
    }
    return null;
  }

  /// Tag im Garmin-Kalender: wie [day], danach jeder übrige Tag der Woche bis Sonntag. In einer Woche mit Wettkampf
  /// ([races]) nur Tage davor.
  static CalendarDay? garminDay(
    CalendarDay monday,
    List<int> weekdays, {
    required CalendarDay today,
    Iterable<CalendarDay> races = const [],
  }) {
    var last = monday.adding(6);
    for (final race in races) {
      if (race >= monday && race <= last) last = race.adding(-1);
    }
    return day(monday, weekdays, today: today, last: last) ??
        day(
          monday,
          [for (var weekday = weekdays.last + 1; weekday < 7; weekday += 1) weekday],
          today: today,
          last: last,
        );
  }

  static String id(PlanWeek week, PlannedUnitKind kind) => '${week.w}|${kind.rawValue}';

  static String _fingerprint(CalendarDay day, Object? content) =>
      fnv1a64Text('${day.iso}|${jsonEncode(content)}').toRadixString(16);

  /// Schwimmschritte mit der Pace als Notiz („2:14–2:16 /100 m · gleichmäßig“), damit sie auf der Uhr steht.
  static List<SwimStep> swimSteps(List<SwimStep> steps, {required int css}) => [
    for (final step in steps)
      SwimStep(
        t: step.t,
        m: step.m,
        s: step.s,
        n: step.n,
        note: switch ((step.lo, step.hi)) {
          (final low?, final high?) => [
            low == high
                ? '${GermanFormat.minutesSeconds(css + low)} /100 m'
                : '${GermanFormat.minutesSeconds(css + low)}–${GermanFormat.minutesSeconds(css + high)} /100 m',
            if (step.note case final note? when note.isNotEmpty) note,
          ].join(' · '),
          _ => step.note,
        },
        lo: step.lo,
        hi: step.hi,
        eq: step.eq,
        steps: step.steps == null ? null : swimSteps(step.steps!, css: css),
      ),
  ];

  /// Kommende Einheiten ab [today] (Garmin bis [garminLast], Zwift [days] Tage) aus dem wirksamen Plan [schedule]. [garmin] bzw. [intervals]:
  /// ob das Ziel verbunden ist (sonst entfallen seine Einheiten).
  static SeasonTransferPlan plan({
    required SeasonSchedule schedule,
    required SeasonConfig config,
    required SeasonPlanSettings settings,
    required CalendarDay today,
    required List<GarminActivity> activities,
    required Set<CalendarDay> gymDays,
    CompetitionDecisions decisions = const {},
    bool garmin = true,
    bool intervals = true,
  }) {
    final last = today.adding(days - 1);
    final watchLast = garminLast(today);
    final races = [config.mainRaceDate, config.marathonDate];
    final items = <SeasonTransferItem>[];
    final done = <String>{};
    for (final week in schedule.weeks) {
      final monday = week.monday;
      if (monday == null || monday.adding(6) < today || monday > watchLast) continue;
      final units = PlanProgress.mark(
        schedule.units(week, config: config, decisions: decisions),
        week: week,
        activities: activities,
        gymDays: gymDays.toList(),
      );
      for (final unit in units) {
        final key = id(week, unit.kind);
        if (unit.done) {
          done.add(key);
          continue;
        }
        final possible = weekdays(unit.kind, week.ph);
        if (possible.isEmpty) continue;
        final day = unit.kind == PlannedUnitKind.bike
            ? SeasonTransfer.day(monday, possible, today: today, last: last)
            : garminDay(monday, possible, today: today, races: races);
        if (day == null) continue;
        final description = [unit.detail, ?unit.adjustment].where((text) => text.isNotEmpty).join('\n\n');
        switch (unit.kind) {
          case PlannedUnitKind.swim when garmin && settings.syncSwim && unit.swimSteps.isNotEmpty:
            final watch = GarminWorkout.swimPlan(
              name: 'Schwimmen: ${unit.title}',
              text: description,
              steps: swimSteps(unit.swimSteps, css: config.cssSecondsPer100m),
            );
            items.add(
              SeasonTransferItem(
                id: key,
                target: TransferTarget.garmin,
                kind: unit.kind,
                day: day,
                name: watch.name,
                description: description,
                fingerprint: _fingerprint(day, GarminWorkout.payload(watch)),
                watch: watch,
              ),
            );
          case PlannedUnitKind.quality
              when garmin && settings.syncRuns && (!unit.isCompetition || unit.decision != PlannedUnitDecision.open):
            final watch = GarminWorkout.plan(name: unit.title, sport: WorkoutSport.run, text: unit.detail);
            items.add(
              SeasonTransferItem(
                id: key,
                target: TransferTarget.garmin,
                kind: unit.kind,
                day: day,
                name: watch.name,
                description: description,
                fingerprint: _fingerprint(day, GarminWorkout.payload(watch)),
                watch: watch,
              ),
            );
          case PlannedUnitKind.bike when intervals && settings.syncZwift:
            final blocks = unit.bikeBlocks;
            // Ramp-Test: in Zwift eingebaut, nicht nachgebaut.
            if (blocks == null || blocks.isEmpty) continue;
            final name = unit.title;
            final bike = BikeWorkouts.workout(blocks, title: name, ftp: config.ftpWatts, note: description);
            items.add(
              SeasonTransferItem(
                id: key,
                target: TransferTarget.intervals,
                kind: unit.kind,
                day: day,
                name: name,
                description: description,
                fingerprint: _fingerprint(day, [config.ftpWatts, bike.toJson()]),
                bike: bike,
              ),
            );
          default:
            break;
        }
      }
    }
    return SeasonTransferPlan(items: items, done: done);
  }

  /// `.zwo` für intervals.icu (Leistung in genauen Anteilen der FTP, Trittfrequenz).
  static String zwo(SeasonTransferItem item, {required int ftp}) =>
      ZwiftWorkoutFile.xml(item.bike!, author: 'AIronLudi', ftpWatts: ftp);
}

/// Ergebnis eines Abgleichs.
final class TransferSyncResult {
  const TransferSyncResult({this.created = 0, this.replaced = 0, this.removed = 0, this.failed = 0, this.message});

  final int created;
  final int replaced;
  final int removed;
  final int failed;

  /// Grund, wenn der Abgleich gar nicht laufen konnte.
  final String? message;

  bool get changed => created + replaced + removed > 0;
  bool get succeeded => failed == 0 && message == null;

  /// „Uhr: 1 neu, 1 aktualisiert.“
  String summary(String label) {
    if (message case final message?) return '$label: $message';
    if (!changed && failed == 0) return tr('{0}: aktuell.', [label]);
    final parts = [
      if (created > 0) tr('{0} neu', [created]),
      if (replaced > 0) tr('{0} aktualisiert', [replaced]),
      if (removed > 0) tr('{0} entfernt', [removed]),
      if (failed > 0) tr('{0} fehlgeschlagen', [failed]),
    ];
    return '$label: ${parts.join(', ')}.';
  }
}

/// Gleicht übertragene Workouts mit dem Gewünschten ab (wie der Kalender-Abgleich des Ausdauerplans): neue anlegen,
/// geänderte (anderer Fingerabdruck) ersetzen, nicht mehr gewollte kommende löschen. Vergangene und erledigte
/// bleiben stehen. Ändert [synced]. [delete] meldet nur echte Fehler; ein schon gelöschtes Workout ist keiner.
Future<TransferSyncResult> syncTransfers({
  required List<SeasonTransferItem> wanted,
  required Set<String> done,
  required Map<String, SyncedWorkout> synced,
  required CalendarDay today,
  required Future<int?> Function(SeasonTransferItem item) create,
  required Future<void> Function(int id) delete,
  String Function(Object error)? describe,
}) async {
  final byID = {for (final item in wanted) item.id: item};
  var created = 0;
  var replaced = 0;
  var removed = 0;
  var failed = 0;
  TransferSyncResult givenUp(Object error) => TransferSyncResult(
    removed: removed,
    failed: failed,
    message: 'hat nicht geklappt: ${describe?.call(error) ?? '$error'}',
  );
  for (final entry in [...synced.entries]) {
    if (byID.containsKey(entry.key)) continue;
    if (entry.value.day < today || done.contains(entry.key)) {
      if (entry.value.day < today.adding(-60)) synced.remove(entry.key);
      continue;
    }
    try {
      await delete(entry.value.workoutID);
      synced.remove(entry.key);
      removed += 1;
    } on Object catch (error) {
      // Gemerkt lassen: Der nächste Abgleich löscht es. Vergessen hieße, es bliebe für immer stehen.
      failed += 1;
      if (removed == 0) return givenUp(error);
    }
  }
  for (final item in byID.values) {
    final previous = synced[item.id];
    if (previous?.fingerprint == item.fingerprint) continue;
    try {
      if (previous != null) {
        // Scheitert das Löschen, bleibt das alte gemerkt und wird beim nächsten Abgleich ersetzt.
        await delete(previous.workoutID);
        synced.remove(item.id);
      }
      final id = await create(item);
      if (id == null) {
        failed += 1;
        continue;
      }
      synced[item.id] = SyncedWorkout(workoutID: id, fingerprint: item.fingerprint, day: item.day);
      if (previous == null) {
        created += 1;
      } else {
        replaced += 1;
      }
    } on Object catch (error) {
      failed += 1;
      // Erster Versuch scheitert: vermutlich grundsätzlich (Anmeldung, Netz) – nicht weiter versuchen.
      if (failed == 1 && created + replaced == 0) return givenUp(error);
    }
  }
  return TransferSyncResult(created: created, replaced: replaced, removed: removed, failed: failed);
}
