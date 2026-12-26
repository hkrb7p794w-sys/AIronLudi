import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:coach_core/coach_core.dart' show AppLanguage, BackgroundRefreshPlan, L10n, SleepSettings;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:workmanager/workmanager.dart';

import '../../app/bootstrap.dart';
import '../../data/settings/settings_store.dart';
import '../../data/storage.dart';
import '../../platform/notifications.dart';
import '../ai/weekly_analysis_service.dart';
import '../providers.dart';
import '../widgets/widget_providers.dart';

/// Wer einen Hintergrundabruf angestoßen hat.
enum RefreshTrigger {
  /// Regelmäßiger Abruf (iOS: `BGAppRefreshTask`, Android: WorkManager alle 2 Stunden).
  schedule,

  /// Android: einmaliger Abruf kurz nach der Aufstehzeit.
  morning,

  /// iOS: Kurzbefehl „Daten aktualisieren“, z. B. aus einer Automation am Morgen (`ShortcutRefresh` im
  /// `AppDelegate`). Holt wie „Jetzt abrufen“ ohne Wartezeit nach Fehlern und versorgt dann gleich die Widgets.
  shortcut,
}

/// Hintergrundabruf (Port von `AppModel.backgroundRefresh`/`scheduleBackgroundRefresh`): Das System entscheidet, wann
/// (und ob) er läuft. Den frühesten Zeitpunkt legt [BackgroundRefreshPlan] fest: tagsüber alle 2 Stunden, nachts kurz
/// nach der Aufstehzeit. Holt neue Werte und versorgt die Widgets. Ohne Planung holt die App die Daten beim nächsten
/// Öffnen. Zur festen Uhrzeit läuft unter iOS nur der Kurzbefehl „Daten aktualisieren“ aus einer Automation.
abstract final class BackgroundRefresh {
  /// Gleiche Kennung wie in der Swift-App (`BGTaskSchedulerPermittedIdentifiers` in `Info.plist`).
  static const task = 'io.github.hkrb7p794w.coach.refresh';
  static const interval = BackgroundRefreshPlan.interval;

  /// Android: einmalige Arbeit kurz nach der Aufstehzeit, neben der regelmäßigen. Unter iOS übernimmt das der früheste
  /// Zeitpunkt des regelmäßigen Abrufs (iOS kennt keine zweite Art dafür).
  static const morningTask = 'io.github.hkrb7p794w.coach.morning';

  /// Wartende Fotos auswerten und eintragen (iOS: `BGProcessingTask`, Kennung in `Info.plist`; Android: einmalige
  /// Arbeit mit Netz, bei Fehlschlag mit wachsendem Abstand erneut).
  static const mealsTask = 'io.github.hkrb7p794w.coach.meals';
  static const mealsDelay = Duration(minutes: 5);

  /// Rückmeldung des Kurzbefehls an `ShortcutRefresh` (nur iOS).
  static const shortcutChannel = MethodChannel('aironludi/refresh');

  static Future<void> initialize() async {
    try {
      await Workmanager().initialize(backgroundDispatcher);
    } on Object {
      // Ohne Plattformteil (Tests, Desktop) kein Hintergrundabruf.
    }
  }

  /// Beim Verlassen der App und nach jedem Hintergrundlauf: nächsten Abruf planen. iOS ersetzt den geplanten durch
  /// einen mit neuem frühesten Zeitpunkt; unter Android bleibt der regelmäßige bestehen, die Morgenaufgabe wird neu
  /// gestellt – außer aus ihr selbst heraus ([replaceMorning] `false`), sonst bräche WorkManager sie ab.
  static Future<void> schedule(SleepSettings sleep, {DateTime? now, bool replaceMorning = true}) async {
    final at = now ?? DateTime.now();
    try {
      final ios = Platform.isIOS;
      await Workmanager().registerPeriodicTask(
        task,
        task,
        frequency: interval,
        initialDelay: ios ? BackgroundRefreshPlan.delay(now: at, sleep: sleep) : interval,
        constraints: Constraints(networkType: NetworkType.connected),
        existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
      );
      if (!ios && replaceMorning) {
        await Workmanager().registerOneOffTask(
          morningTask,
          morningTask,
          initialDelay: BackgroundRefreshPlan.nextMorning(now: at, sleep: sleep).difference(at),
          constraints: Constraints(networkType: NetworkType.connected),
          existingWorkPolicy: ExistingWorkPolicy.replace,
        );
      }
    } on Object {
      // Nicht verfügbar; dann eben beim nächsten Öffnen.
    }
  }

  /// Automatisch einzutragende Fotos warten: Auswertung im Hintergrund planen – „zu einem besseren Zeitpunkt“, sobald
  /// Netz da ist. Der regelmäßige Abruf nimmt sie ebenfalls mit.
  static Future<void> scheduleMeals() async {
    try {
      if (Platform.isIOS) {
        await Workmanager().registerProcessingTask(
          mealsTask,
          mealsTask,
          initialDelay: mealsDelay,
          constraints: Constraints(networkType: NetworkType.connected),
        );
      } else {
        await Workmanager().registerOneOffTask(
          mealsTask,
          mealsTask,
          initialDelay: mealsDelay,
          constraints: Constraints(networkType: NetworkType.connected),
          existingWorkPolicy: ExistingWorkPolicy.replace,
          backoffPolicy: BackoffPolicy.exponential,
          backoffPolicyDelay: mealsDelay,
        );
      }
    } on Object {
      // Nicht verfügbar; dann beim nächsten Abruf oder Öffnen der App.
    }
  }

  /// Wartende Fotos auswerten und eintragen; `false`, solange noch welche offen sind (Android versucht es dann später
  /// erneut, iOS plant den nächsten Lauf).
  static Future<bool> runMeals() async {
    final center = await _notificationCenter();
    final container = await createAppContainer(notificationCenter: center, background: true);
    try {
      if (container.read(appModelProvider).isDemo) return true;
      final service = container.read(pendingMealServiceProvider);
      await service.processDue(notify: true);
      if (!service.hasAutoLog) return true;
      if (Platform.isIOS) await scheduleMeals();
      return !Platform.isAndroid;
    } finally {
      await _markRun(container);
      final database = container.read(databaseProvider);
      container.dispose();
      await database.close();
    }
  }

  /// Marke für die App im Vordergrund: Sie hält ihre Einstellungen im eigenen Isolate und liest sie beim Zurückkehren
  /// neu ein, wenn der Hintergrund etwas geschrieben hat (`CoachSettings.reloadIfChangedElsewhere`).
  static Future<void> _markRun(ProviderContainer container) async {
    try {
      await container.read(settingsStoreProvider).setDate(SettingsKeys.backgroundRun, DateTime.now());
    } on Object {
      // Ohne Marke liest die App beim nächsten Öffnen ohnehin alles neu.
    }
  }

  static Future<NotificationCenterBridge?> _notificationCenter() =>
      DeviceNotificationCenter.create(onAnswer: (_) {})
          .then<NotificationCenterBridge?>((center) => center, onError: (Object _) => null);

  /// Ein Durchlauf im Hintergrund: wartende Fotos eintragen, abrufen, wenn fällig, dann die Widgets versorgen und den
  /// nächsten Lauf planen. Der Kurzbefehl ([RefreshTrigger.shortcut]) hat wenig Zeit: Er ruft nur ab und versorgt die
  /// Widgets; Fotos und Wochenanalyse bleiben dem regelmäßigen Abruf und dem Öffnen der App.
  static Future<bool> run([RefreshTrigger trigger = RefreshTrigger.schedule]) async {
    final container = await createAppContainer(notificationCenter: await _notificationCenter(), background: true);
    SleepSettings? planWith;
    try {
      final model = container.read(appModelProvider);
      final settings = container.read(coachSettingsProvider);
      if (model.isDemo || !settings.isReady) return true;
      planWith = settings.sleep;
      final requested = trigger == RefreshTrigger.shortcut;
      if (!requested) {
        // Zuerst: die Hintergrundzeit ist knapp, und ein nachgetragenes Foto ist wichtiger als neue Werte.
        try {
          await container.read(pendingMealServiceProvider).processDue(notify: true);
        } on Object {
          // Offene Fotos bleiben für den nächsten Lauf.
        }
      }
      await model.start();
      if (!requested) {
        await model.syncIfDue();
      } else if (BackgroundRefreshPlan.requestedSyncIsDue(lastSync: model.lastSync, now: DateTime.now())) {
        // Wie „Jetzt abrufen“: ohne Wartezeit nach Fehlern, nur nicht zweimal in wenigen Minuten.
        model.refreshGoalGuards();
        await model.syncNow();
      }
      // Neue Nacht- und Tageswerte auch auf dem Homescreen.
      await container.read(widgetPublisherProvider).publish();
      // Wochenanalyse mit den frischen Werten, falls eingeschaltet und fällig; meldet sich per Mitteilung.
      if (!requested) await container.read(weeklyAnalysisProvider).runIfDue();
      return true;
    } finally {
      // Auch nach einem Fehler: Sonst bliebe unter iOS der starre Folgetermin von workmanager (2 Stunden).
      if (planWith != null) await schedule(planWith, replaceMorning: trigger != RefreshTrigger.morning);
      await _markRun(container);
      final database = container.read(databaseProvider);
      container.dispose();
      await database.close();
    }
  }
}

/// Einstieg des Hintergrundabrufs in einem eigenen Isolate.
@pragma('vm:entry-point')
void backgroundDispatcher() {
  Workmanager().executeTask((task, _) async {
    try {
      await prepareBackgroundIsolate();
      return switch (task) {
        BackgroundRefresh.mealsTask => await BackgroundRefresh.runMeals(),
        BackgroundRefresh.morningTask => await BackgroundRefresh.run(RefreshTrigger.morning),
        _ => await BackgroundRefresh.run(),
      };
    } on Object {
      // Fehler einzelner Abrufe stehen im Sync-Bericht; der nächste Versuch kommt mit dem nächsten Termin.
      return true;
    }
  });
}

/// Einstieg des Kurzbefehls „Daten aktualisieren“ (iOS): `ShortcutRefresh` im `AppDelegate` startet dafür eine eigene
/// Engine ohne Oberfläche. Am Ende meldet Dart über `aironludi/refresh`, ob der Lauf geklappt hat; die Engine endet dann.
@pragma('vm:entry-point')
void shortcutRefresh() {
  unawaited(() async {
    var done = false;
    try {
      await prepareBackgroundIsolate();
      done = await BackgroundRefresh.run(RefreshTrigger.shortcut);
    } on Object {
      // Fehler einzelner Abrufe stehen im Sync-Bericht.
    }
    try {
      await BackgroundRefresh.shortcutChannel.invokeMethod<void>('finished', done);
    } on Object {
      // Ohne native Gegenseite (Tests) nichts zu melden.
    }
  }());
}

Future<void> prepareBackgroundIsolate() async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  await initializeDateFormatting('de_DE');
  await initializeDateFormatting(AppLanguage.english.locale);
  await initializeDateFormatting(L10n.americanLocale);
}
