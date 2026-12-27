import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:wakelock_plus/wakelock_plus.dart';

import '../app/app_model.dart';
import '../app/day_change.dart';
import '../app/edition.dart';
import '../app/user_providers.dart';
import '../data/repositories/gym_repository.dart';
import '../data/repositories/meal_repository.dart';
import '../data/repositories/metrics_repository.dart';
import '../data/settings/coach_settings.dart';
import '../data/settings/settings_store.dart';
import '../data/storage.dart';
import '../platform/notifications.dart';
import 'account/account_service.dart';
import 'account/sso_sign_in.dart';
import 'ai/ai_client.dart';
import 'alarm/wake_alarm_service.dart';
import 'diagnostics/error_log_service.dart';
import 'endurance/season_transfer_service.dart';
import 'files/incoming_files.dart';
import 'garmin/activity_stores.dart';
import 'garmin/garmin_client.dart';
import 'garmin/garmin_connect_session.dart';
import 'garmin/garmin_sync_service.dart';
import 'garmin/power_curve_service.dart';
import 'gym/garmin_strength_service.dart';
import 'health/health_import_service.dart';
import 'health/health_source.dart';
import 'health/health_writer.dart';
import 'heart_rate/heart_rate_monitor.dart';
import 'heart_rate/heart_rate_transport.dart';
import 'heart_rate/universal_ble_transport.dart';
import 'http/http_transport.dart';
import 'motivation/companion_photo.dart';
import 'nutrition/cook_share_service.dart';
import 'nutrition/meal_share_service.dart';
import 'nutrition/open_food_facts_client.dart';
import 'nutrition/pending_analysis.dart';
import 'nutrition/pending_meal_service.dart';
import 'reminders/reminder_service.dart';
import 'share/external_chat_launcher.dart';
import 'social/game_service.dart';
import 'social/game_stand_source.dart';
import 'social/league_service.dart';
import 'social/report_service.dart';
import 'social/social_auto_share.dart';
import 'social/social_detail_source.dart';
import 'social/social_service.dart';
import 'social/trophy_service.dart';
import 'speech/dictation.dart';
import 'squads/squad_service.dart';
import 'store/review_service.dart';
import 'store/subscription_service.dart';
import 'store/usage_statistics_service.dart';
import 'trainer/indoor_route_store.dart';
import 'trainer/ride_voice.dart';
import 'trainer/shared_route_service.dart';
import 'trainer/shared_workout_service.dart';
import 'trainer/trainer_devices.dart';
import 'trainer/trainer_transport.dart';
import 'trainer/universal_ble_trainer_transport.dart';
import 'update/app_update_service.dart';
import 'update/store_version_service.dart';
import 'whoop/whoop_service.dart';

/// Transporte zu Garmin (Konto-Anmeldung und Connect-API): `null` = echte Verbindung. Tests setzen hier einen
/// nachgebauten Garmin-Server ein, ebenso [garminPauseProvider] (keine Wartezeiten zwischen den Anmeldeschritten).
final garminTransportProvider = Provider<HttpTransportFactory?>((ref) => null);
final garminPauseProvider = Provider<Future<void> Function()?>((ref) => null);

/// Garmin-Konto (inoffizieller Zugang).
final garminConnectProvider = Provider<GarminConnectSession>(
  (ref) => GarminConnectSession(
    secrets: ref.watch(secretsProvider),
    settings: ref.watch(settingsStoreProvider),
    makeTransport: ref.watch(garminTransportProvider) ?? DioTransport.create,
    pause: ref.watch(garminPauseProvider),
    enabled: ref.watch(editionProvider).hasGarminAccess,
  ),
);

/// Garmin Personal API mit dem Konto als erstem Weg.
final garminClientProvider = Provider<GarminClient>(
  (ref) => GarminClient(
    secrets: ref.watch(secretsProvider),
    connect: ref.watch(garminConnectProvider),
    enabled: ref.watch(editionProvider).hasGarminAccess,
  ),
);

/// Transport zum Worker: `null` = echter Transport (Dio). Tests setzen hier einen nachgebauten Worker ein.
final workerTransportProvider = Provider<HttpTransport?>((ref) => null);

/// KI-Worker; KI-Stufe, eigene Quellen und Nutzungsprotokoll kommen aus den App-Einstellungen (gelesen bei jeder
/// Anfrage, damit Änderungen der Einstellungen den Client nicht neu erzeugen).
final aiClientProvider = Provider<AIClient>((ref) {
  CoachSettings coach() => ref.read(coachSettingsProvider);
  return AIClient(
      secrets: ref.watch(secretsProvider),
      settings: ref.watch(settingsStoreProvider),
      transport: ref.watch(workerTransportProvider),
      allowsOwnKey: ref.watch(editionProvider).allowsOwnAIKey,
    )
    ..settings = (() => coach().ai)
    ..claude = (() => coach().claude)
    ..access = (() => ref.read(appAccessProvider))
    ..hasConsent = (() => coach().allowsAI)
    ..onServerChanged = (() {
      if (coach().claude.enabled) coach().claude = coach().claude.copyWith(enabled: false);
    })
    ..userSources = (() => coach().userSources)
    ..onUsage = ((entry) => coach().aiUsage = AIUsageLog.appending(entry, coach().aiUsage));
});

/// App-Einstellungen (`coach.*`).
final coachSettingsProvider = ChangeNotifierProvider<CoachSettings>((ref) {
  final settings = CoachSettings(
    ref.watch(settingsStoreProvider),
    username: ref.watch(currentUserProvider).username,
    hasSeasonPlan: ref.watch(editionProvider).hasSeasonPlan,
    asksConsent: ref.watch(editionProvider).asksConsent,
  )..access = () => ref.read(appAccessProvider);
  ref.listen(appAccessProvider, (_, _) => settings.accessChanged());
  return settings;
});

final leagueServiceProvider = ChangeNotifierProvider<LeagueService>(
  (ref) => LeagueService(ai: ref.watch(aiClientProvider), settings: ref.read(coachSettingsProvider)),
);

final accountServiceProvider = ChangeNotifierProvider<AccountService>(
  (ref) => AccountService(ai: ref.watch(aiClientProvider), settings: ref.watch(settingsStoreProvider)),
);

/// Anmelden mit Apple und Google; ohne Anbieter in der privaten App.
final ssoSignInProvider = Provider<SsoSignIn>((ref) => PlatformSsoSignIn(edition: ref.watch(editionProvider)));

/// Foto des Begleiters im Ordner des Benutzers.
final companionPhotoProvider = Provider<CompanionPhoto>((ref) => CompanionPhoto(ref.watch(userDirectoryProvider)));

/// Ordner für Auswertungen (App-Support) und FIT-Dateien (Cache) des Benutzers; in `createAppContainer` gesetzt.
final activityFoldersProvider = Provider<({String? support, String? cache})>((ref) => (support: null, cache: null));

final garminSyncServiceProvider = Provider<GarminSyncService>((ref) {
  final db = ref.watch(databaseProvider);
  final folders = ref.watch(activityFoldersProvider);
  final sources = ref.watch(sourceStoreProvider);
  sources.preferences = () => ref.read(coachSettingsProvider).sources;
  return GarminSyncService(
    client: ref.watch(garminClientProvider),
    settings: ref.watch(settingsStoreProvider),
    metrics: MetricsRepository(db),
    activities: ActivityRepository(db),
    raw: RawResponseRepository(db),
    analysisStore: ActivityAnalysisStore(folder: folders.support),
    reportStore: ActivityReportStore(folder: folders.support, cacheFolder: folders.cache),
    sources: sources,
  );
});

final socialServiceProvider = ChangeNotifierProvider<SocialService>(
  (ref) => SocialService(
    ai: ref.watch(aiClientProvider),
    account: ref.watch(accountServiceProvider),
    sharedPosts: SharedPostStore(ref.watch(settingsStoreProvider)),
    settings: ref.watch(settingsStoreProvider),
  ),
);

/// Inhalte anderer melden (Worker `reports.ts`).
final reportServiceProvider = Provider<ReportService>((ref) => ReportService(ref.watch(aiClientProvider)));

/// Trainings automatisch mit Freunden teilen.
final socialAutoShareProvider = Provider<SocialAutoShare>(
  (ref) => SocialAutoShare(
    settings: ref.watch(settingsStoreProvider),
    social: ref.watch(socialServiceProvider),
    activities: ref.watch(activityRepositoryProvider),
    gym: ref.watch(gymRepositoryProvider),
    details: SocialDetailSource(ref.watch(garminSyncServiceProvider).reportStore),
  ),
);

final gameStandSourceProvider = Provider<GameStandSource>(
  (ref) => GameStandSource(
    settings: ref.read(coachSettingsProvider),
    activities: ref.watch(activityRepositoryProvider),
    gym: ref.watch(gymRepositoryProvider),
    meals: ref.watch(mealRepositoryProvider),
    motivation: (days, today) => ref.read(appModelProvider).motivation(days, today: today),
    today: () => ref.read(currentDayProvider),
  ),
);

final gameServiceProvider = ChangeNotifierProvider<GameService>((ref) {
  final (account, _) = ref.watch(accountServiceProvider.select((service) => (service, service.account?.id)));
  return GameService(
    ai: ref.watch(aiClientProvider),
    account: account,
    readStand: ref.watch(gameStandSourceProvider).read,
    isDemo: () => ref.read(settingsStoreProvider).boolValue(SettingsKeys.demo),
  );
});

/// Trophäen je Disziplin (Worker `trophies.ts`).
final trophyServiceProvider = ChangeNotifierProvider<TrophyService>(
  (ref) => TrophyService(
    store: ref.watch(settingsStoreProvider),
    settings: ref.read(coachSettingsProvider),
    ai: ref.watch(aiClientProvider),
    account: ref.read(accountServiceProvider),
    social: () => ref.read(socialServiceProvider),
    game: () => ref.read(gameServiceProvider),
    activities: ref.watch(activityRepositoryProvider),
    gym: ref.watch(gymRepositoryProvider),
    meals: ref.watch(mealRepositoryProvider),
    motivation: (days) => ref.read(appModelProvider).motivation(days),
    isDemo: () => ref.read(settingsStoreProvider).boolValue(SettingsKeys.demo),
  ),
);

/// Squads mit Freunden in AIronQuads (Worker `squads.ts`).
final squadServiceProvider = Provider<SquadService>(
  // Das Konto nur lesen: Ein Squad soll nicht bei jeder Änderung am Konto neu entstehen.
  (ref) => SquadService(ai: ref.watch(aiClientProvider), account: ref.read(accountServiceProvider)),
);

/// Rad-Leistungskurve aus den Dateien der Uhr.
final powerCurveServiceProvider = Provider<PowerCurveService>((ref) {
  final sync = ref.watch(garminSyncServiceProvider);
  final client = ref.watch(garminClientProvider);
  return PowerCurveService(
    reports: sync.reportStore,
    download: sync.activityFile,
    // Bei jedem Durchgang fragen: Die Anmeldung kann inzwischen dazugekommen sein.
    isConnected: () => client.isConfigured,
  );
});

/// Dateien von außen („Öffnen in“, „Teilen › AIronLudi“), z. B. GPX-Strecken für AIronQuads.
final incomingFilesProvider = Provider<IncomingFiles>((ref) {
  final files = ChannelIncomingFiles();
  ref.onDispose(files.dispose);
  return files;
});

final openFoodFactsProvider = Provider<OpenFoodFactsClient>((ref) => OpenFoodFactsClient());

final pendingAnalysisStoreProvider = Provider<PendingAnalysisStore>(
  (ref) => PendingAnalysisStore(ref.watch(settingsStoreProvider), folder: ref.watch(activityFoldersProvider).support),
);

/// Wartende Fotos ohne Rückfrage eintragen (Hintergrundabruf); meldet eingetragene Mahlzeiten per Mitteilung.
final pendingMealServiceProvider = Provider<PendingMealService>(
  (ref) => PendingMealService(
    store: ref.watch(pendingAnalysisStoreProvider),
    ai: ref.watch(aiClientProvider),
    meals: ref.watch(mealRepositoryProvider),
    settings: ref.watch(coachSettingsProvider),
    notifications: ref.watch(notificationCenterProvider),
  ),
);

final garminStrengthServiceProvider = Provider<GarminStrengthService>((ref) {
  final db = ref.watch(databaseProvider);
  return GarminStrengthService(
    gym: GymRepository(db),
    activities: ActivityRepository(db),
    folder: ref.watch(activityFoldersProvider).support,
  );
});

/// Mitteilungszentrale des Geräts; wird in `main` gesetzt (Einrichtung ist asynchron), ohne: keine Mitteilungen.
final notificationCenterProvider = Provider<NotificationCenterBridge?>((ref) => null);

final mealsReplaceNotificationsProvider = Provider<bool>((ref) => defaultTargetPlatform == TargetPlatform.iOS);

final reminderServiceProvider = ChangeNotifierProvider<ReminderService>(
  (ref) => ReminderService(
    settings: ref.read(coachSettingsProvider),
    center: ref.watch(notificationCenterProvider),
    mealsOnLockScreen: () {
      if (!ref.read(mealsReplaceNotificationsProvider)) return false;
      final store = ref.read(settingsStoreProvider);
      return store.boolValue(SettingsKeys.mealsLiveActivity) && store.boolValue(SettingsKeys.mealsLiveReminders);
    },
  ),
);

final healthSourceProvider = Provider<HealthSource>(
  (ref) => PluginHealthSource(settings: ref.watch(settingsStoreProvider)),
);

final healthImportServiceProvider = ChangeNotifierProvider<HealthImportService>((ref) {
  final db = ref.watch(databaseProvider);
  final folders = ref.watch(activityFoldersProvider);
  return HealthImportService(
    source: ref.watch(healthSourceProvider),
    settings: ref.watch(settingsStoreProvider),
    metrics: MetricsRepository(db),
    activities: ActivityRepository(db),
    sources: ref.watch(sourceStoreProvider),
    reportStore: ActivityReportStore(folder: folders.support, cacheFolder: folders.cache),
    ownBundle: Platform.isAndroid ? HealthImportService.androidBundle : HealthImportService.iosBundle,
  );
});

/// Bluetooth für den Live-Puls (Verbesserung 15); Tests setzen eine Attrappe ein.
final heartRateTransportProvider = Provider<HeartRateTransport?>((ref) => UniversalBleHeartRateTransport());

/// Live-Puls vom gekoppelten Pulssender, je Benutzer (der gekoppelte Sender steht in dessen Einstellungen).
final heartRateMonitorProvider = ChangeNotifierProvider<HeartRateMonitor>(
  (ref) => HeartRateMonitor(transport: ref.watch(heartRateTransportProvider), store: ref.watch(settingsStoreProvider)),
);

/// Bluetooth für AIronQuads (Smart-Trainer, Zwift-Controller); Tests setzen eine Attrappe ein.
final trainerTransportProvider = Provider<TrainerTransport?>((ref) => UniversalBleTrainerTransport());

/// Download der Rennstrecken: `null` = echter Transport (Dio). Tests setzen einen nachgebauten ein.
final indoorRouteTransportProvider = Provider<HttpTransport?>((ref) => null);

/// Eigene Strecken in AIronQuads im Ordner des Benutzers.
final indoorRouteStoreProvider = Provider<IndoorRouteStore>(
  (ref) => IndoorRouteStore(
    ref.watch(userDirectoryProvider),
    transport: ref.watch(indoorRouteTransportProvider),
    startsPrivate: !ref.watch(editionProvider).sharesRoutesByDefault,
  ),
);

/// Geteilte Strecken in AIronQuads (Worker `shared-routes.ts`); ohne Konto bleibt alles auf dem Gerät. Hängt am Konto,
/// damit die Liste nach dem Anmelden neu lädt.
final sharedRouteServiceProvider = Provider<SharedRouteService>(
  (ref) => SharedRouteService(
    ai: ref.watch(aiClientProvider),
    account: ref.watch(accountServiceProvider),
    store: ref.watch(indoorRouteStoreProvider),
  ),
);

/// Workouts mit Freunden teilen (Worker `shared-workouts.ts`); nur mit Konto.
final sharedWorkoutServiceProvider = Provider<SharedWorkoutService>(
  (ref) => SharedWorkoutService(ai: ref.watch(aiClientProvider), account: ref.watch(accountServiceProvider)),
);

/// Ansagen und Töne während der Fahrt; `createAppContainer` setzt die Sprachausgabe des Systems, sonst still (Tests).
final rideVoiceProvider = Provider<RideVoice>((ref) => const SilentRideVoice());

/// Gekoppelter Trainer und Controller, je Benutzer (gekoppelt wird in dessen Einstellungen).
final trainerDevicesProvider = ChangeNotifierProvider<TrainerDevices>(
  (ref) => TrainerDevices(
    transport: ref.watch(trainerTransportProvider),
    store: ref.watch(settingsStoreProvider),
    canRestartLocked: ref.watch(editionProvider).canRestartLockedController,
  ),
);

/// Maximale Herzfrequenz nach der gemeinsamen Regel (`MaxHeartRate`, wie Herzfrequenz-Seite und Belastung): eigener
/// Wert, bestätigter Messwert bzw. Uhr, unbestätigter Höchstwert, sonst geschätzt aus dem Alter. Für Live-Zone, Pause
/// nach Puls und die Aufzeichnung der Gym-Einheit; nach jedem Abruf neu.
final maxHeartRateProvider = FutureProvider<ResolvedMaxHeartRate?>((ref) async {
  ref.watch(appModelProvider.select((model) => model.lastSync));
  final settings = ref.watch(coachSettingsProvider);
  final sync = ref.watch(garminSyncServiceProvider);
  final today = CalendarDay.today();
  final results = await (
    ref.watch(activityRepositoryProvider).range(from: today.adding(-365), to: today),
    sync.raw(GarminEndpoint.heartRateZones),
  ).wait;
  return MaxHeartRate.of(
    overrides: settings.heartRate,
    activities: results.$1,
    watchZonesJSON: results.$2,
    today: today,
    age: settings.nutrition.knownAge(sync.profile, on: today),
  );
});

final workoutWriterProvider = Provider<WorkoutSaving>((ref) => HealthWorkoutWriter());

/// Fahrten in AIronQuads in Health speichern (in Tests ersetzbar).
final rideWriterProvider = Provider<RideSaving>((ref) => HealthWorkoutWriter());

final dictationProvider = ChangeNotifierProvider.autoDispose<Dictation>((ref) => Dictation());

/// Wecker zur Aufstehzeit (Systemwecker über die Plattformbrücke).
final wakeAlarmServiceProvider = ChangeNotifierProvider<WakeAlarmService>(
  (ref) => WakeAlarmService(
    store: ref.watch(settingsStoreProvider),
    askForNotifications: defaultTargetPlatform == TargetPlatform.android
        ? () async {
            final center = ref.read(notificationCenterProvider);
            return center == null || await center.permission(requestIfNeeded: true) == NotificationPermission.allowed;
          }
        : null,
  ),
);

/// Saisonplan aus `season-plan.json` ohne Anpassungen; wird in `main` geladen.
final seasonPlanDataProvider = Provider<SeasonSchedule?>((ref) => null);

/// Wirksamer Saisonplan: übernommene KI-Anpassungen und Zeitrahmen fürs Schwimmen (`SeasonPlanRules`). Neu berechnet
/// nur, wenn sich CSS, Zeitrahmen-Schalter oder Anpassungen ändern – nicht beim Übertragungsstand.
final seasonScheduleProvider = Provider<SeasonSchedule?>((ref) {
  final base = ref.watch(seasonPlanDataProvider);
  if (base == null) return null;
  ref.watch(
    coachSettingsProvider.select(
      (settings) => (
        settings.season.cssSecondsPer100m,
        settings.seasonPlan.limitSwim,
        jsonEncode([for (final change in settings.seasonPlan.changes) change.toJson()]),
      ),
    ),
  );
  final settings = ref.read(coachSettingsProvider);
  return SeasonPlanRules.apply(base, config: settings.season, settings: settings.seasonPlan);
});

/// Transport zu intervals.icu: `null` = echte Verbindung; Tests setzen einen nachgebauten Server ein.
final intervalsTransportProvider = Provider<HttpTransport?>((ref) => null);

/// Automatische Übertragung des Saisonplans an Uhr (Garmin) und Zwift (über intervals.icu).
final seasonTransferProvider = ChangeNotifierProvider<SeasonTransferService>(
  (ref) => SeasonTransferService(
    settings: ref.read(coachSettingsProvider),
    connect: ref.watch(garminConnectProvider),
    secrets: ref.watch(secretsProvider),
    intervalsTransport: ref.watch(intervalsTransportProvider),
  ),
);

final appModelProvider = ChangeNotifierProvider<AppModel>((ref) {
  final db = ref.watch(databaseProvider);
  final model = AppModel(
    // Demo-Benutzer (Ich › Technik, „Demo ansehen“): nichts abrufen, sichern oder teilen.
    isDemo: ref.read(settingsStoreProvider).boolValue(SettingsKeys.demo),
    settings: ref.read(coachSettingsProvider),
    garmin: ref.watch(garminClientProvider),
    sync: ref.watch(garminSyncServiceProvider),
    health: ref.read(healthImportServiceProvider),
    sources: ref.watch(sourceStoreProvider),
    reminders: ref.read(reminderServiceProvider),
    strength: ref.watch(garminStrengthServiceProvider),
    metrics: MetricsRepository(db),
    activities: ActivityRepository(db),
    meals: MealRepository(db),
    gymRepository: GymRepository(db),
    seasonSchedule: ref.read(seasonScheduleProvider),
    seasonTransfer: ref.read(seasonTransferProvider),
    whoop: ref.read(whoopServiceProvider),
  );
  // Der wirksame Saisonplan ändert sich mit übernommenen Anpassungen: nachführen statt das Modell neu zu bauen.
  ref.listen(seasonScheduleProvider, (_, schedule) => model.seasonSchedule = schedule);
  return model;
});

/// Transport zur WHOOP-API: `null` = echte Verbindung; Tests setzen eine nachgebaute API ein.
final whoopTransportProvider = Provider<HttpTransport?>((ref) => null);

/// WHOOP über die offizielle API; den Token-Tausch macht der Worker.
final whoopServiceProvider = ChangeNotifierProvider<WhoopService>(
  (ref) => WhoopService(
    ai: ref.watch(aiClientProvider),
    transport: ref.watch(whoopTransportProvider),
    secrets: ref.watch(secretsProvider),
    settings: ref.watch(settingsStoreProvider),
    activities: ActivityRepository(ref.watch(databaseProvider)),
  ),
);

final mealShareServiceProvider = Provider<MealShareService>((ref) => MealShareService(ref.watch(aiClientProvider)));

/// „In Claude öffnen“: Claude-App bzw. claude.ai mit neuem Chat.
final externalChatLauncherProvider = Provider<ExternalChatLauncher>((ref) => ExternalChatLauncher());

final cookShareServiceProvider = Provider<CookShareService>((ref) => CookShareService(ref.watch(aiClientProvider)));

/// Prüft Apple Health bzw. Health Connect (Diagnose in den Einstellungen).
final healthProbeProvider = Provider<Future<HealthAccessDiagnosis> Function()>(
  (ref) =>
      () => HealthProbe().run(),
);

/// Version und Build der installierten App.
final appVersionProvider = FutureProvider<String>((ref) async {
  final info = await PackageInfo.fromPlatform();
  return '${info.version} (${info.buildNumber})';
});

/// Build-Nummer der installierten App (Android: `versionCode`); `null`, wenn sie nicht lesbar ist.
final installedBuildProvider = Provider<Future<int?> Function()>(
  (ref) => () async {
    try {
      return int.tryParse((await PackageInfo.fromPlatform()).buildNumber);
    } on Object {
      return null;
    }
  },
);

/// Update-Hinweis der Android-App (siehe [AppUpdateService]).
final appUpdateServiceProvider = ChangeNotifierProvider<AppUpdateService>(
  (ref) => AppUpdateService(
    ai: ref.watch(aiClientProvider),
    settings: ref.watch(settingsStoreProvider),
    installedBuild: ref.watch(installedBuildProvider),
    enabled: ref.watch(editionProvider).checksForUpdates,
  ),
);

/// Bitte um ein Update in der Store-Ausgabe (siehe [StoreVersionService]).
final storeVersionServiceProvider = ChangeNotifierProvider<StoreVersionService>(
  (ref) => StoreVersionService(
    ai: ref.watch(aiClientProvider),
    settings: ref.watch(settingsStoreProvider),
    installedBuild: ref.watch(installedBuildProvider),
    enabled: ref.watch(editionProvider).isFromStore && !ref.watch(storeTestProvider),
    server: SsoConfig.fromBuild.server,
  ),
);

/// Bitte um eine Bewertung nach Erfolgen (siehe [ReviewService]).
final reviewServiceProvider = Provider<ReviewService>(
  (ref) => ReviewService(
    settings: ref.watch(settingsStoreProvider),
    enabled: ref.watch(editionProvider).isFromStore && !ref.watch(storeTestProvider),
    lastError: () => ref.read(errorLogProvider).entries.lastOrNull?.time,
  ),
);

/// Freiwillige, anonyme Statistik der Store-Ausgabe (Worker `statistics.ts`).
final usageStatisticsProvider = Provider<UsageStatisticsService>(
  (ref) => UsageStatisticsService(
    ai: ref.watch(aiClientProvider),
    store: ref.watch(settingsStoreProvider),
    settings: ref.read(coachSettingsProvider),
    meals: ref.watch(mealRepositoryProvider),
    gym: ref.watch(gymRepositoryProvider),
    activities: ref.watch(activityRepositoryProvider),
    errors: () => ref.read(errorLogProvider).entries,
    access: () => ref.read(appAccessProvider),
    hasAccount: () => ref.read(accountServiceProvider).isSignedIn,
    server: SsoConfig.fromBuild.server,
  ),
);

/// Bildschirm anlassen (laufende Gym-Einheit); in Tests ohne Wirkung.
final screenAwakeProvider = Provider<Future<void> Function(bool on)>(
  (ref) => (on) async {
    try {
      await WakelockPlus.toggle(enable: on);
    } on Object {
      // Ohne Plattformteil.
    }
  },
);

/// Fehlerprotokoll des Benutzers (`fehlerprotokoll.json` in seinem App-Support-Ordner; in Tests nur im Speicher).
final errorLogProvider = ChangeNotifierProvider<ErrorLogService>((ref) {
  final folder = ref.watch(userFolderProvider);
  final service = ErrorLogService(file: folder == null ? null : File(p.join(folder, 'fehlerprotokoll.json')));
  unawaited(service.load());
  unawaited(
    ref.read(appVersionProvider.future).then<void>((version) => service.version = version, onError: (Object _) {}),
  );
  return service;
});
