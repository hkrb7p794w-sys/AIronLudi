import '../calendar/calendar_day.dart';
import '../coach/season_plan.dart';
import '../endurance/endurance_plan.dart';
import '../util/enum_codec.dart';
import '../util/german_format.dart';
import 'bike_workouts.dart';
import 'season_schedule.dart';
import 'swim_budget.dart';

/// Arten von Einheiten, die eine KI-Anpassung ändern darf (Kraft regeln die Trainingspläne).
const adjustableKinds = [
  PlannedUnitKind.swim,
  PlannedUnitKind.bike,
  PlannedUnitKind.quality,
  PlannedUnitKind.easyRun,
  PlannedUnitKind.longRun,
];

/// Geänderte Einheit des Saisonplans für eine Woche – aus einer KI-Antwort übernommen, nachdem die Regeln sie
/// geprüft haben (`SeasonPlanImport`). Ersetzt Text und Schritte der Einheit; alles andere bleibt.
final class SeasonUnitChange {
  const SeasonUnitChange({
    required this.week,
    required this.kind,
    required this.title,
    required this.text,
    this.zwiftCode,
    this.bike,
    this.swim,
    this.longRunKm,
    this.reason = '',
    this.model = '',
    this.created,
  });

  /// Montag der Woche (ISO).
  final String week;
  final PlannedUnitKind kind;
  final String title;

  /// Beschreibung mit Platzhaltern (`§T§`, `§W88§`, `§S+2§` …).
  final String text;

  /// Rad: Workout aus der Bibliothek (`Z01`–`Z15`, `RAMP`) …
  final String? zwiftCode;

  /// … oder eigene Abschnitte.
  final List<BikeBlock>? bike;
  final List<SwimStep>? swim;
  final double? longRunKm;
  final String reason;
  final String model;
  final DateTime? created;

  String get id => '$week|${kind.rawValue}';

  Map<String, Object?> toJson() => {
    'week': week,
    'kind': kind.rawValue,
    'title': title,
    'text': text,
    'zwift': ?zwiftCode,
    if (bike case final bike?) 'bike': [for (final block in bike) block.toJson()],
    if (swim case final swim?) 'swim': [for (final step in swim) step.toJson()],
    'km': ?longRunKm,
    if (reason.isNotEmpty) 'reason': reason,
    if (model.isNotEmpty) 'model': model,
    if (created case final created?) 'created': created.toUtc().toIso8601String(),
  };

  static SeasonUnitChange? fromJson(Object? json) {
    if (json is! Map) return null;
    final kind = enumFromRaw(PlannedUnitKind.values, json['kind']);
    final (week, title, text) = (json['week'], json['title'], json['text']);
    if (kind == null || week is! String || title is! String || text is! String) return null;
    final bike = json['bike'] == null ? null : listStrict(json['bike'], BikeBlock.fromJson);
    final swim = json['swim'] == null ? null : listStrict(json['swim'], SwimStep.fromJson);
    if ((json['bike'] != null && bike == null) || (json['swim'] != null && swim == null)) return null;
    return SeasonUnitChange(
      week: week,
      kind: kind,
      title: title,
      text: text,
      zwiftCode: json['zwift'] is String ? json['zwift'] as String : null,
      bike: bike,
      swim: swim,
      longRunKm: jsonDouble(json['km']),
      reason: json['reason'] is String ? json['reason'] as String : '',
      model: json['model'] is String ? json['model'] as String : '',
      created: json['created'] is String ? DateTime.tryParse(json['created'] as String) : null,
    );
  }
}

/// Saisonplan-Einstellungen des Benutzers (`coach.seasonPlan`, neu in AIronLudi): Zeitrahmen fürs Schwimmen,
/// übernommene KI-Anpassungen und die automatische Übertragung an Uhr und Zwift samt Stand.
final class SeasonPlanSettings {
  SeasonPlanSettings({
    this.limitSwim = true,
    List<SeasonUnitChange>? changes,
    this.syncSwim = true,
    this.syncRuns = false,
    this.syncZwift = true,
    this.intervalsAthlete = '0',
    Map<String, SyncedWorkout>? garmin,
    Map<String, SyncedWorkout>? intervals,
  }) : changes = changes ?? [],
       garmin = garmin ?? {},
       intervals = intervals ?? {};

  /// Schwimmeinheiten auf den Zeitrahmen der Phase kürzen ([SwimBudget]).
  bool limitSwim;
  List<SeasonUnitChange> changes;

  /// Schwimmeinheiten automatisch in den Garmin-Kalender (→ Uhr).
  bool syncSwim;

  /// Qualitätsläufe (Intervalle) automatisch in den Garmin-Kalender.
  bool syncRuns;

  /// Rad-Einheiten automatisch über intervals.icu an Zwift.
  bool syncZwift;

  /// Athleten-ID bei intervals.icu („0“ = der Athlet des API-Keys).
  String intervalsAthlete;

  /// Übertragene Workouts je Einheit (`SeasonTransfer.id`).
  Map<String, SyncedWorkout> garmin;
  Map<String, SyncedWorkout> intervals;

  SeasonPlanSettings copy() => fromJson(toJson()) ?? SeasonPlanSettings();

  SeasonUnitChange? change(String week, PlannedUnitKind kind) =>
      changes.where((change) => change.week == week && change.kind == kind).firstOrNull;

  Map<String, Object?> toJson() => {
    'limitSwim': limitSwim,
    'changes': [for (final change in changes) change.toJson()],
    'syncSwim': syncSwim,
    'syncRuns': syncRuns,
    'syncZwift': syncZwift,
    'intervalsAthlete': intervalsAthlete,
    'garmin': {for (final MapEntry(:key, :value) in garmin.entries) key: value.toJson()},
    'intervals': {for (final MapEntry(:key, :value) in intervals.entries) key: value.toJson()},
  };

  static Map<String, SyncedWorkout> _synced(Object? json) {
    if (json is! Map) return {};
    return {for (final MapEntry(:key, :value) in json.entries) '$key': ?SyncedWorkout.fromJson(value)};
  }

  /// Nachsichtig: unlesbare Einträge fallen weg, fehlende Felder bekommen den Standard.
  static SeasonPlanSettings? fromJson(Object? json) {
    if (json is! Map) return null;
    bool flag(String key, bool fallback) => json[key] is bool ? json[key] as bool : fallback;
    return SeasonPlanSettings(
      limitSwim: flag('limitSwim', true),
      changes: [
        for (final item in json['changes'] is List ? json['changes'] as List : const <Object?>[])
          ?SeasonUnitChange.fromJson(item),
      ],
      syncSwim: flag('syncSwim', true),
      syncRuns: flag('syncRuns', false),
      syncZwift: flag('syncZwift', true),
      intervalsAthlete: json['intervalsAthlete'] is String ? json['intervalsAthlete'] as String : '0',
      garmin: _synced(json['garmin']),
      intervals: _synced(json['intervals']),
    );
  }
}

/// Wirksamer Saisonplan: übernommene KI-Anpassungen, dann der Zeitrahmen fürs Schwimmen mit der aktuellen CSS.
/// Deterministisch; der Plan aus `season-plan.json` bleibt unverändert.
abstract final class SeasonPlanRules {
  static SeasonSchedule apply(
    SeasonSchedule schedule, {
    required SeasonConfig config,
    required SeasonPlanSettings settings,
  }) {
    if (settings.changes.isEmpty && !settings.limitSwim) return schedule;
    final byWeek = <String, List<SeasonUnitChange>>{};
    for (final change in settings.changes) {
      (byWeek[change.week] ??= []).add(change);
    }
    return SeasonSchedule(
      weeks: [
        for (final week in schedule.weeks)
          _limitSwim(_applyChanges(week, byWeek[week.w] ?? const []), config: config, on: settings.limitSwim),
      ],
      zw: schedule.zw,
      phases: schedule.phases,
    );
  }

  static String _origin(SeasonUnitChange change) {
    final model = change.model.isEmpty ? 'der KI' : change.model;
    final date = change.created == null ? '' : ' am ${GermanFormat.date(CalendarDay.fromDate(change.created!))}';
    return 'Angepasst von $model$date${change.reason.isEmpty ? '' : ': ${change.reason}'}';
  }

  static PlanWeek _applyChanges(PlanWeek week, List<SeasonUnitChange> changes) {
    var result = week;
    for (final change in changes) {
      final notes = {...result.changes, change.kind: _origin(change)};
      switch (change.kind) {
        case PlannedUnitKind.swim when result.s.isNotEmpty:
          final steps = change.swim;
          result = result.copyWith(
            s: '${change.title}: ${change.text}',
            sc: change.title,
            ss: steps,
            sm: steps == null ? null : SwimEstimate.meters(steps),
            changes: notes,
          );
        case PlannedUnitKind.bike when result.z.isNotEmpty:
          final code = change.zwiftCode;
          result = result.copyWith(
            z: '${change.title}: ${change.text}',
            zc: code ?? change.title,
            zb: () => code == null ? change.bike : null,
            changes: notes,
          );
        case PlannedUnitKind.quality when result.q.isNotEmpty && result.q != '–' && result.qw == null:
          result = result.copyWith(q: '${change.title}: ${change.text}', qc: change.title, changes: notes);
        case PlannedUnitKind.easyRun when result.e.isNotEmpty:
          result = result.copyWith(e: change.text, changes: notes);
        case PlannedUnitKind.longRun when result.l.isNotEmpty && result.lw == null:
          result = result.copyWith(l: change.text, lr: change.longRunKm, changes: notes);
        default:
          break;
      }
    }
    return result;
  }

  static PlanWeek _limitSwim(PlanWeek week, {required SeasonConfig config, required bool on}) {
    final steps = week.ss;
    if (!on || steps == null || steps.isEmpty) return week;
    final fit = SwimBudget.fit(steps, css: config.cssSecondsPer100m, budgetMinutes: SwimBudget.minutes(week));
    if (!fit.changed) return week;
    final colon = week.s.indexOf(':');
    final title = colon < 0 ? week.sc : week.s.substring(0, colon).trim();
    final note =
        'Gekürzt auf den Zeitrahmen der Phase (${fit.budgetMinutes} min, vorher ≈ ${fit.minutesBefore} min): '
        '${fit.changes.join(', ')}';
    final previous = week.changes[PlannedUnitKind.swim];
    return week.copyWith(
      s: '$title: ${SwimStepText.summary(fit.steps)}',
      ss: fit.steps,
      sm: SwimEstimate.meters(fit.steps),
      changes: {...week.changes, PlannedUnitKind.swim: previous == null ? note : '$previous · $note'},
    );
  }
}
