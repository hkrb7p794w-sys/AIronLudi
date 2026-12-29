import 'package:coach_core/coach_core.dart';
import 'package:flutter/foundation.dart';

import '../data/repositories/gym_repository.dart';
import '../data/repositories/meal_repository.dart';
import '../data/repositories/metrics_repository.dart';
import '../data/repositories/source_store.dart';
import '../data/settings/coach_settings.dart';
import '../services/endurance/season_transfer_service.dart';
import '../services/garmin/garmin_client.dart';
import '../services/garmin/garmin_sync_service.dart';
import '../services/gym/garmin_strength_service.dart';
import '../services/health/health_import_service.dart';
import '../services/reminders/reminder_service.dart';
import '../services/whoop/whoop_service.dart';
import '../ui/error_text.dart';

/// Was der App-Zustand von der laufenden Krafteinheit wissen muss (Port des Zugriffs auf `GymViewModel.shared`).
abstract interface class ActiveGym {
  GymSession? get active;

  ActiveSessionState sessionState(DateTime now);

  /// Nur geöffnete, nie begonnene Einheit von früher verwerfen (keine Live-Aktivität, zählt nicht).
  void discardAbandoned();
}

/// Ohne Gym-Bereich (Tests, Vorschauen): keine laufende Einheit.
final class NoActiveGym implements ActiveGym {
  const NoActiveGym();

  @override
  GymSession? get active => null;

  @override
  ActiveSessionState sessionState(DateTime now) => ActiveSessionState.none;

  @override
  void discardAbandoned() {}
}

typedef DayValuesCallback = Future<void> Function();
typedef _FinishSync = Future<void> Function();

/// Zentrale Abhängigkeiten der App und Status des Garmin-Abrufs (Port von `AppModel`).
final class AppModel extends ChangeNotifier {
  AppModel({
    required this.settings,
    required this.garmin,
    required this.sync,
    required this.health,
    required this.sources,
    required this.reminders,
    required this.strength,
    required this.metrics,
    required this.activities,
    required this.meals,
    required this.gymRepository,
    this.seasonSchedule,
    this.seasonTransfer,
    this.whoop,
    this.gym = const NoActiveGym(),
    this.isDemo = false,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final CoachSettings settings;
  final GarminClient garmin;
  final GarminSyncService sync;
  final HealthImportService health;
  final SourceStore sources;
  final ReminderService reminders;
  final GarminStrengthService strength;
  final MetricsRepository metrics;
  final ActivityRepository activities;
  final MealRepository meals;
  final GymRepository gymRepository;

  /// Wirksamer Saisonplan (aus `season-plan.json` mit Anpassungen), nur im Modus Saison genutzt. Der Provider führt
  /// ihn nach, wenn KI-Anpassungen übernommen werden.
  SeasonSchedule? seasonSchedule;

  /// Automatische Übertragung des Saisonplans an Uhr und Zwift; `null` in Tests ohne Übertragung.
  final SeasonTransferService? seasonTransfer;

  /// WHOOP (offizielle API); `null` in Tests ohne WHOOP.
  final WhoopService? whoop;

  bool get isWhoopConnected => whoop?.isConnected ?? false;
  ActiveGym gym;

  /// Screenshot-Modus mit Beispieldaten: kein Abruf, keine Mitteilungen.
  final bool isDemo;
  final DateTime Function() _clock;

  bool isSyncing = false;
  SyncReport? lastReport;

  /// Fehler des letzten Abrufs je Quelle. Ein erfolgreicher Abruf derselben Quelle löscht ihren Eintrag, eine getrennte
  /// Quelle ebenso – sonst bliebe z. B. bei WHOOP ohne Garmin ein alter Fehler stehen, obwohl längst alles klappt.
  final Map<DataProvider, String> syncErrors = {};

  /// Alle Abruffehler als Text, je Zeile eine Quelle (für „Heute“ und die Einstellungen); `null` ohne Fehler.
  String? get lastError => syncErrors.isEmpty
      ? null
      : [
          for (final MapEntry(key: provider, value: message) in syncErrors.entries)
            message.toLowerCase().contains(provider.label.toLowerCase()) ? message : '${provider.label}: $message',
        ].join('\n');

  /// Einmalig beim Start (wie im Initialisierer von `AppModel`): Altbestand der Tageswerte gilt als Garmin.
  Future<void> start() async {
    sources.preferences = () => settings.sources;
    sync.sources = sources;
    health
      ..sources = sources
      ..reportStore = sync.reportStore;
    whoop?.sources = sources;
    if (!isDemo) {
      await sources.migrateIfNeeded();
      await sources.restoreParallelActivitiesIfNeeded();
    }
  }

  SeasonSchedule? get _season => settings.profile.mode == ProfileMode.season ? seasonSchedule : null;

  /// Planerfüllung für Begleiter und Rangliste. Im Saisonplan gelten die festen Einheiten als geplant.
  MotivationSummary motivation(Set<CalendarDay> trainingDays, {CalendarDay? today}) {
    final season = _season;
    return MotivationSummary.compute(
      schedule: (monday) {
        final pause = settings.trainingBreak;
        // Tage einer Pause (Urlaub) gelten nicht als geplant.
        if (season == null) {
          final week = settings.schedule(monday);
          return pause?.removing(week, monday: monday) ?? week;
        }
        var week = WeekSchedule();
        final planned = ReminderPlanner.season(
          schedule: season,
          config: settings.season,
          decisions: settings.competitionDecisions,
          today: monday,
          includeToday: true,
          days: 7,
        );
        for (final reminder in planned) {
          if (pause?.contains(reminder.day) ?? false) continue;
          week = week.withSlots(const [SessionSlot(TrainingSport.other)], Weekday.of(reminder.day));
        }
        return week;
      },
      trainingDays: trainingDays,
      today: today ?? CalendarDay.fromDate(_clock()),
    );
  }

  /// Erinnerungen der nächsten 14 Tage neu planen (nach Änderungen am Plan und beim Öffnen der App). Nach jedem Abruf
  /// und jeder Krafteinheit erneut: Erinnerungen für schon Erledigtes entfallen.
  Future<void> refreshReminders() async {
    if (!settings.isReady || isDemo) return;
    await reminders.refresh(
      seasonSchedule: _season,
      log: await trainingLog(),
      loggedMeals: await loggedMeals(),
      morningSummary: await morningSummary(),
      bedtimeMinutes: await _bedtimeMinutes(),
    );
  }

  /// Schlafenszeit für heute wie im Schlaf-Coach; `null` ohne Erinnerung daran oder ohne genug Nächte.
  Future<int?> _bedtimeMinutes() async {
    if (!settings.sleep.reminder) return null;
    final today = CalendarDay.fromDate(_clock());
    final days = await metrics.range(from: today.adding(-60), to: today);
    return SleepCoach.report(
      days: days,
      settings: settings.sleep,
      goal: settings.profile.goal,
      today: today,
    )?.bedtimeMinutes;
  }

  /// Einordnung der letzten Nacht für die 8-Uhr-Mitteilung; `null`, solange die Werte von heute fehlen.
  Future<String?> morningSummary({DateTime? now}) async {
    if (!settings.reminders.morningReport) return null;
    final today = CalendarDay.fromDate(now ?? _clock());
    final days = await metrics.range(from: today.adding(-60), to: today);
    return MorningReportReminder.morningSummary(
      MorningReport.make(
        days: settings.morningChecks.applyTo(days, today: today),
        today: today,
        sleep: settings.sleep,
        goal: settings.profile.goal,
      ),
    );
  }

  /// Heute und morgen schon erfasste Mahlzeiten (Wasser zählt nicht) – dafür keine Erinnerung.
  Future<Set<String>> loggedMeals({DateTime? now}) async {
    final today = CalendarDay.fromDate(now ?? _clock());
    return {
      for (final meal in await meals.range(from: today, to: today.adding(1)))
        if (!meal.isWater) MealReminderPlanner.loggedKey(meal.day, meal.category),
    };
  }

  /// Aktivitäten und Krafteinheiten dieser und der letzten Woche.
  Future<TrainingLog> trainingLog({DateTime? now}) async {
    final at = now ?? _clock();
    final today = CalendarDay.fromDate(at);
    final start = today.adding(-today.weekdayIndex - 7);
    final recent = await activities.range(from: start, to: CalendarDay(9999, 12, 31));
    final gymDays = {
      for (final session in await gymRepository.sessions())
        if (session.day >= start) session.day,
    };
    // Laufende Einheit (mindestens ein Satz) zählt schon als trainiert; nur geöffnet zählt nicht.
    if (gym.active case final active? when gym.sessionState(at).countsAsTrained) gymDays.add(active.day);
    return TrainingLog(activities: recent, gymDays: gymDays);
  }

  DateTime? get lastSync => lastReport?.finishedAt ?? sync.lastSync;

  /// Gewicht aus eigenen Eingaben, Garmin und Health (Vorrang in `WeightTrend.merged`).
  List<WeightEntry> get allWeights => [...settings.weights, ...sync.weights, ...health.weights];

  /// Schutzgrenzen mit den neuesten Wägungen und Gesundheitsangaben abgleichen.
  void refreshGoalGuards() => settings.refreshGoalGuards(allWeights, garmin: sync.profile);

  CalendarDay? _sourcesCheckedOn;

  bool get hasCheckedSourcesToday => connectedSources.isEmpty || _sourcesCheckedOn == CalendarDay.fromDate(_clock());

  void _markSourcesChecked() => _sourcesCheckedOn = CalendarDay.fromDate(_clock());

  /// Verbundene Quellen (für Vorrang und Doppelte).
  Set<DataProvider> get connectedSources => {
    if (garmin.isConfigured) DataProvider.garmin,
    if (health.isEnabled) DataProvider.appleHealth,
    if (whoop?.isConnected ?? false) DataProvider.whoop,
  };

  /// Nach geänderten Quellen-Einstellungen: Tageswerte und Aktivitäten neu zusammenführen.
  Future<void> applySourcePreferences() async {
    await sources.rebuild();
    await sources.deduplicateActivities(connected: connectedSources);
    notifyListeners();
  }

  /// Beim Öffnen der App: nur abrufen, wenn eine Quelle verbunden ist und der letzte Abruf länger her ist. Nach
  /// Fehlschlägen wartet der automatische Abruf länger (1 min … 6 h); manuell geht es immer.
  Future<void> syncIfDue({DayValuesCallback? onDayValues}) async {
    if (isDemo) return;
    refreshGoalGuards();
    gym.discardAbandoned();
    final now = _clock();
    final garminDue =
        sources.syncStates[DataProvider.garmin]?.isDue(now: now, minimumInterval: SyncPlan.minimumInterval) ?? true;
    final whoop = this.whoop;
    final whoopDue =
        whoop != null &&
        whoop.isConnected &&
        (sources.syncStates[DataProvider.whoop]?.isDue(now: now, minimumInterval: SyncPlan.minimumInterval) ?? true) &&
        SyncPlan.isDue(lastSync: whoop.lastSync, now: now);
    if ((garmin.isConfigured && garminDue && SyncPlan.isDue(lastSync: sync.lastSync, now: now)) || whoopDue) {
      await syncNow(onDayValues: onDayValues);
      return;
    }
    try {
      if (health.isEnabled && SyncPlan.isDue(lastSync: health.lastImport, now: now)) {
        final finish = await _healthDays(onDayValues);
        await finish?.call();
      }
    } finally {
      if (!hasCheckedSourcesToday && !isSyncing) {
        _markSourcesChecked();
        notifyListeners();
      }
    }
  }

  static String _message(Object error) => userErrorText(error, tr('Die Daten kamen nicht an.'));

  Future<bool> _recordingFailure(DataProvider provider, Future<void> Function() work) async {
    try {
      await work();
      return true;
    } on Object catch (error) {
      syncErrors[provider] = _message(error);
      await sources.recordFailure(provider, error: _message(error));
      return false;
    }
  }

  static Future<void> _announce(DayValuesCallback? onDayValues) async {
    try {
      await onDayValues?.call();
    } on Object {
      return;
    }
  }

  Future<_FinishSync?> _garminDays(DayValuesCallback? onDayValues) async {
    if (!garmin.isConfigured) {
      syncErrors.remove(DataProvider.garmin);
      return null;
    }
    late final Future<SyncReport> Function() finish;
    if (!await _recordingFailure(DataProvider.garmin, () async => finish = await sync.syncDays())) return null;
    await _announce(onDayValues);
    return () => _recordingFailure(DataProvider.garmin, () async {
      lastReport = await finish();
      syncErrors.remove(DataProvider.garmin);
      await sources.recordSuccess(DataProvider.garmin);
    });
  }

  Future<_FinishSync?> _whoopDays(DayValuesCallback? onDayValues) async {
    final whoop = this.whoop;
    if (whoop == null || !whoop.isConnected) {
      syncErrors.remove(DataProvider.whoop);
      return null;
    }
    late final Future<String> Function() finish;
    if (!await _recordingFailure(DataProvider.whoop, () async => finish = await whoop.syncDays())) return null;
    await _announce(onDayValues);
    return () => _recordingFailure(DataProvider.whoop, () async {
      await finish();
      syncErrors.remove(DataProvider.whoop);
      if (whoop.isConnected) await sources.recordSuccess(DataProvider.whoop);
    });
  }

  Future<_FinishSync?> _healthDays(DayValuesCallback? onDayValues) async {
    final finish = await health.importDays(garminConnected: garmin.isConfigured);
    if (finish != null) await _announce(onDayValues);
    return finish;
  }

  Future<void> _syncSourceBySource() async {
    for (final fetchDays in [_garminDays, _whoopDays, _healthDays]) {
      final finish = await fetchDays(null);
      await finish?.call();
    }
  }

  Future<void> _syncDaysFirst(DayValuesCallback onDayValues) async {
    final postponed = <_FinishSync>[];
    (Object, StackTrace)? failure;
    Future<void> attempt(Future<void> Function() work) async {
      try {
        await work();
      } on Object catch (error, stack) {
        failure ??= (error, stack);
      }
    }

    for (final fetchDays in [_garminDays, _whoopDays, _healthDays]) {
      await attempt(() async {
        if (await fetchDays(onDayValues) case final finish?) postponed.add(finish);
      });
    }
    for (final finish in postponed) {
      await attempt(finish);
    }
    if (failure case (final error, final stack)?) Error.throwWithStackTrace(error, stack);
  }

  /// Erst Garmin, dann WHOOP, dann Health: Health ergänzt nur, was die Uhren nicht liefern.
  Future<void> syncNow({DayValuesCallback? onDayValues}) async {
    if (isSyncing || isDemo) return;
    isSyncing = true;
    notifyListeners();
    try {
      await (onDayValues == null ? _syncSourceBySource() : _syncDaysFirst(onDayValues));
      refreshGoalGuards();
      if (health.isEnabled) {
        if (health.lastProblem case final problem?) {
          await sources.recordFailure(DataProvider.appleHealth, error: problem);
        } else {
          await sources.recordSuccess(DataProvider.appleHealth);
        }
      }
      await sources.deduplicateActivities(connected: connectedSources);
      // Wartende Gym-Einheiten: Sätze in die inzwischen geladene Aufzeichnung der Uhr schreiben.
      if (settings.gym.uploadsToGarmin && (garmin.connect?.isLoggedIn ?? false)) {
        await strength.reconcile(garmin: garmin.connect!, gym: settings.gym);
      }
      await refreshReminders();
      // Mit den neuen Aktivitäten: Erledigtes bleibt, Verpasstes rückt auf den nächsten passenden Tag.
      await transferSeasonPlan();
    } finally {
      isSyncing = false;
      _markSourcesChecked();
      notifyListeners();
    }
  }

  /// Saisonplan an Uhr und Zwift übertragen (nach jedem Abruf und nach übernommenen KI-Anpassungen). Liefert die
  /// Zusammenfassung oder `null`, wenn nichts eingerichtet ist.
  Future<String?> transferSeasonPlan() async {
    final transfer = seasonTransfer;
    final season = _season;
    if (transfer == null || season == null || isDemo) return null;
    try {
      final log = await trainingLog();
      return await transfer.run(schedule: season, activities: log.activities, gymDays: log.gymDays);
    } on Object catch (error) {
      return tr('Übertragung hat nicht geklappt: {0}', [userErrorText(error, tr('Bitte versuche es noch einmal.'))]);
    }
  }
}
