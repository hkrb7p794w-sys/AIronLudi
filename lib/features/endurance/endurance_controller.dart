import 'dart:async';
import 'dart:io';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/legacy.dart';

import '../../app/user_providers.dart';
import '../../data/settings/coach_settings.dart';
import '../../data/storage.dart';
import '../../services/endurance/endurance_plan_store.dart';
import '../../services/endurance/workout_exporter_service.dart';
import '../../services/providers.dart';
import '../../services/store/subscription_service.dart';

/// Ausdauerplan des aktiven Benutzers: erstellen, täglich anpassen (`TrainingPlanEngine.adapt` mit Aktivitäten und
/// Tageswerten aus allen Quellen), speichern und auf Wunsch automatisch mit dem Garmin-Kalender abgleichen.
final class EnduranceController extends ChangeNotifier {
  EnduranceController({
    required this.store,
    required this.exporter,
    required this._activities,
    required this._metrics,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now {
    plan = store.load();
  }

  final EndurancePlanStore store;
  final WorkoutExporterService exporter;
  final Future<List<GarminActivity>> Function(CalendarDay from, CalendarDay to) _activities;
  final Future<List<DailyMetrics>> Function(CalendarDay from, CalendarDay to) _metrics;
  final DateTime Function() _clock;

  EndurancePlan? plan;

  /// Ohne Abo (Store-Ausgabe) passt sich ein vorhandener Plan nicht mehr an.
  AppAccess access = AppAccess.everything;
  bool isBusy = false;

  /// Letzte Meldung (Abgleich, Senden, Fehler).
  String? message;

  /// Heutige Erholungsampel, wie sie in die Anpassung eingeflossen ist (`null` ohne Werte).
  Recommendation? recovery;
  LoadState? load;

  CalendarDay get today => CalendarDay.fromDate(_clock());

  String get username => store.username;

  /// Ein Plan aus dem Speicher gehört einem anderen Benutzer (wird nicht angezeigt).
  bool get hasForeignPlan => store.hasForeignPlan;

  Future<void> _save() async {
    if (plan case final plan?) await store.save(plan);
  }

  /// Neuer Plan; ersetzt einen vorhandenen (dessen kommende Garmin-Workouts werden entfernt).
  Future<void> create(TrainingPlanRequest request) async {
    if (request.username != username) throw StateError('Falscher Benutzer.');
    final previous = plan;
    if (previous != null) await exporter.removeUpcoming(previous, today: today);
    plan = TrainingPlanEngine.generate(request, now: _clock())..autoSyncGarmin = previous?.autoSyncGarmin ?? false;
    // Was sich nicht löschen ließ, holt der nächste Abgleich nach.
    if (previous != null) plan!.synced.addAll(_upcoming(previous));
    await _save();
    notifyListeners();
    await refresh();
  }

  Future<void> delete() async {
    final current = plan;
    if (current == null) return;
    await exporter.removeUpcoming(current, today: today);
    final left = _upcoming(current).length;
    message = left == 0
        ? null
        : tr('{0} Einheiten stehen noch im Garmin-Kalender (keine Verbindung). Bitte dort in Garmin Connect löschen.', [
            left,
          ]);
    plan = null;
    await store.delete();
    notifyListeners();
  }

  Map<String, SyncedWorkout> _upcoming(EndurancePlan plan) => {
    for (final entry in plan.synced.entries)
      if (entry.value.day >= today) entry.key: entry.value,
  };

  /// Anpassen an Aktivitäten und Erholung, dann (falls eingeschaltet) Garmin-Kalender abgleichen.
  Future<void> refresh() async {
    if (plan == null || isBusy) return;
    isBusy = true;
    notifyListeners();
    try {
      // Während des Abgleichs geändert (neue Schwellen, neuer Plan): mit dem neuen Stand noch einmal.
      var done = false;
      while (!done) {
        _recoveryChanged = false;
        final current = plan;
        done = current == null || await _refresh(current) && !_recoveryChanged;
      }
    } finally {
      isBusy = false;
      notifyListeners();
    }
  }

  bool _recoveryChanged = false;

  Future<void> recoveryChanged() async {
    _recoveryChanged = true;
    await refresh();
  }

  /// Ein Durchgang mit [current]; `false`, wenn der Plan inzwischen ein anderer ist oder gelöscht wurde. Dann wird
  /// nichts davon übernommen, sonst käme der alte Plan zurück.
  Future<bool> _refresh(EndurancePlan current) async {
    final day = today;
    final from = current.firstDay.adding(-90);
    final (activities, days) = await (_activities(from, day), _metrics(day.adding(-8), day)).wait;
    if (!identical(plan, current)) return false;
    final result = TrainingPlanEngine.adapt(
      current,
      activities: activities,
      metrics: days,
      today: day,
      now: _clock(),
      adjusts: access.hasEndurancePlan,
    );
    plan = result.plan;
    recovery = TrainingPlanEngine.recoveryToday(days, today: day);
    load = TrainingLoad.state(TrainingLoad.daily(activities, current.request.thresholds), day: day);
    if (result.changed) {
      message = result.changes.length == 1
          ? tr('Plan angepasst: {0}', [result.changes.single.reason])
          : tr('{0} Einheiten angepasst.', [result.changes.length]);
    }
    if (result.plan.autoSyncGarmin && exporter.canSend) {
      final sync = await exporter.syncCalendar(result.plan, today: day);
      if (sync.changed || sync.message != null || sync.failed > 0) message = sync.summary;
      if (!identical(plan, result.plan)) {
        // Was der Abgleich noch angelegt hat, gehört zum neuen Plan bzw. wird mit dem gelöschten entfernt.
        final left = _upcoming(result.plan);
        if (plan case final next?) {
          for (final MapEntry(:key, :value) in left.entries) {
            next.synced.putIfAbsent(key, () => value);
          }
        } else {
          await exporter.removeUpcoming(result.plan, today: day);
        }
        return false;
      }
    }
    await _save();
    return true;
  }

  Future<void> setAutoSync(bool on) async {
    final current = plan;
    if (current == null) return;
    current.autoSyncGarmin = on;
    if (on) {
      final result = await exporter.syncCalendar(current, today: today);
      message = result.summary;
    } else {
      final removed = await exporter.removeUpcoming(current, today: today);
      message = removed == 0 ? null : tr('{0} Einheiten aus dem Garmin-Kalender entfernt.', [removed]);
    }
    await _save();
    notifyListeners();
  }

  /// „An Uhr senden“ für eine Einheit des Plans (ersetzt ein schon gesendetes Workout derselben Einheit).
  Future<String> send(PlanSlot slot) async {
    final current = plan;
    if (current == null) return tr('Kein Plan.');
    final (text, synced) = await exporter.sendToWatch(slot.current, day: slot.day, previous: current.synced[slot.id]);
    if (synced != null) {
      current.synced[slot.id] = synced;
      await _save();
    }
    message = text;
    notifyListeners();
    return text;
  }

  /// Freie Einheit (nicht im Plan) an die Uhr senden.
  Future<String> sendAdHoc(EnduranceWorkout workout, CalendarDay day) async {
    final (text, _) = await exporter.sendToWatch(workout, day: day);
    return text;
  }

  Future<File> fitFile(EnduranceWorkout workout, CalendarDay day) => exporter.fitFile(workout, day);

  Future<File> zwoFile(EnduranceWorkout workout, CalendarDay day) => exporter.zwoFile(workout, day);

  /// Schwellen nach einem neuen Test übernehmen: kommende Einheiten werden mit den neuen Zielen neu gebaut.
  Future<void> updateThresholds(AthleteThresholds thresholds) async {
    final current = plan;
    if (current == null) return;
    final request = current.request.copyWith(thresholds: thresholds);
    final rebuilt = TrainingPlanEngine.generate(request, now: current.createdAt, id: current.id);
    final day = today;
    final slots = [
      for (final slot in current.slots)
        if (slot.day < day || slot.status != SlotStatus.planned) slot,
      for (final slot in rebuilt.slots)
        if (slot.day >= day && current.slot(slot.id)?.status != SlotStatus.completed) slot,
    ]..sort((a, b) => a.day.compareTo(b.day));
    plan = EndurancePlan(
      id: current.id,
      username: current.username,
      request: request,
      createdAt: current.createdAt,
      weeks: rebuilt.weeks,
      slots: slots,
      adjustments: current.adjustments,
      revision: current.revision + 1,
      autoSyncGarmin: current.autoSyncGarmin,
      synced: current.synced,
    );
    await _save();
    notifyListeners();
    await refresh();
  }

  /// Schwellen für die Belastung: aus dem Ausdauerplan, sonst im Saisonplan die eigenen Testwerte.
  static AthleteThresholds thresholdsFor(EndurancePlan? plan, CoachSettings settings) =>
      plan?.request.thresholds ?? suggestedThresholds(settings.profile, settings.season, tests: settings.tests);

  /// Schwellen als Vorschlag: im Saisonplan die eigenen Testwerte, sonst nur ein eigener FTP-Test aus [tests] (keine
  /// Saisonwerte für andere).
  static AthleteThresholds suggestedThresholds(
    UserProfile profile,
    SeasonConfig season, {
    int? lactateThreshold,
    List<TestRecord> tests = const [],
  }) {
    if (profile.mode != ProfileMode.season) {
      return AthleteThresholds(
        ftpWatts: TestHistory.latest(TestKind.ftp, tests)?.value.round(),
        runThresholdHeartRate: lactateThreshold,
      );
    }
    return AthleteThresholds(
      runThresholdPace: season.thresholdPaceSecondsPerKm,
      ftpWatts: season.ftpWatts,
      swimCss: season.cssSecondsPer100m,
      runThresholdHeartRate: lactateThreshold,
    );
  }
}

final enduranceControllerProvider = ChangeNotifierProvider<EnduranceController>((ref) {
  final user = ref.watch(currentUserProvider);
  final activities = ref.watch(activityRepositoryProvider);
  final metrics = ref.watch(metricsRepositoryProvider);
  final controller = EnduranceController(
    store: EndurancePlanStore(ref.watch(settingsStoreProvider), username: user.username),
    exporter: WorkoutExporterService.garmin(
      ref.watch(garminConnectProvider),
      username: user.username,
      folder: ref.watch(userDirectoryProvider),
    ),
    activities: (from, to) => activities.range(from: from, to: to),
    metrics: (from, to) async => ref
        .read(coachSettingsProvider)
        .morningChecks
        .applyTo(
          await metrics.range(from: from, to: to),
          today: to,
        ),
  );
  ref.listen(appAccessProvider, (_, access) => controller.access = access, fireImmediately: true);
  return controller;
});
