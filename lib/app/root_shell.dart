import 'dart:async';
import 'dart:io';

import 'package:coach_core/coach_core.dart'
    show
        AccountInvite,
        AndroidConnectLink,
        AppEdition,
        CookLink,
        CookPartnerLink,
        CookReleaseLink,
        InviteDecision,
        LeagueInvite,
        LiveHeartRateZone,
        LockScreenPulse,
        MealShare,
        RideLogFormat,
        RideRecording,
        RoutineLink,
        SquadLink,
        SyncPlan,
        TrainingSport,
        tr;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/settings/settings_store.dart';
import '../data/storage.dart';
import '../features/account/account_views.dart';
import '../features/ai/coach_exchange.dart';
import '../features/endurance/endurance_controller.dart';
import '../features/gym/gym_controller.dart';
import '../features/gym/gym_providers.dart';
import '../features/gym/gym_share_views.dart';
import '../features/indoor/indoor_providers.dart';
import '../features/indoor/indoor_route_import.dart';
import '../features/indoor/indoor_screen.dart';
import '../features/indoor/squad_lobby_screen.dart';
import '../features/motivation/motivation_views.dart';
import '../features/nutrition/meal_share_views.dart';
import '../features/onboarding/consent_views.dart';
import '../features/plan/my_week_screen.dart';
import '../features/recipes/cook_plan_views.dart';
import '../features/record/record_bar.dart';
import '../features/record/record_providers.dart';
import '../features/subscription/paywall_screen.dart';
import '../features/today/plan_day_actions.dart';
import '../services/activities/live_activities.dart';
import '../services/ai/ai_client.dart';
import '../services/ai/weekly_analysis_service.dart';
import '../services/background/background_refresh.dart';
import '../services/gym/rest_alarm.dart';
import '../services/providers.dart';
import '../services/reminders/reminder_service.dart';
import '../services/routing/routing_providers.dart';
import '../services/store/purchase_link.dart';
import '../services/store/subscription_service.dart';
import '../services/update/app_update_service.dart';
import '../services/whoop/whoop_service.dart';
import '../services/widgets/widget_providers.dart';
import '../ui/liquid.dart';
import '../ui/tokens.dart';
import 'day_change.dart';
import 'deep_links.dart';
import 'edition.dart';
import 'language.dart';

/// Fünf Reiter: Heute · Training · Verlauf · Ernährung · Ich. Beim ersten Anzeigen startet der App-Zustand und ruft bei
/// Bedarf Daten ab (wie `.task { await model.syncIfDue() }` in `RootView`).
class RootShell extends ConsumerStatefulWidget {
  const RootShell({super.key, required this.shell});

  final StatefulNavigationShell shell;

  @override
  ConsumerState<RootShell> createState() => _RootShellState();
}

class _RootShellState extends ConsumerState<RootShell> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    final model = ref.read(appModelProvider);
    unawaited(model.start().then((_) => _refresh()));
    // Wie `scenePhase` in `CoachApp`: beim Zurückkehren Widget-Aktionen übernehmen und abrufen, beim Verlassen den
    // Stand für die Widgets schreiben.
    // Knöpfe der Live-Aktivität („Satz erledigt“, ±, „Pause überspringen“) an die laufende Einheit binden.
    ref.read(aiClientProvider).requestConsent = () async =>
        mounted && await askAIConsent(context, ref.read(coachSettingsProvider));
    ref.read(liveActivityHostProvider).onWorkoutAction = (action) => ref.read(gymControllerProvider).perform(action);
    // Fahrt auf dem Sperrbildschirm, die ein beendeter Start der App zurückgelassen hat (iOS beendet sie nicht von
    // selbst): Beim Start läuft noch keine Fahrt.
    if (!ref.read(rideLiveActivityProvider).shown && !ref.read(recordLiveProvider).shown) {
      unawaited(ref.read(liveActivityHostProvider).updateRide(null, title: ''));
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final gym = ref.read(gymControllerProvider);
      _updateWorkoutActivity(gym);
      _updateScreenAwake(gym);
      unawaited(_updateQuickActions());
    });
    // Dateien von außen (GPX über „Öffnen in“ bzw. „Teilen › AIronLudi“): beim Start, bei jeder neuen und beim
    // Zurückkehren (iOS legt beim Start manche nur in die Inbox).
    _files = ref.read(incomingFilesProvider).arrivals.listen((_) => unawaited(_receiveFiles()));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_receiveFiles());
    });
    _lifecycle = AppLifecycleListener(
      onResume: () {
        _startForegroundSync();
        unawaited(_refresh());
        unawaited(_receiveFiles());
      },
      onHide: () {
        _foregroundSync?.cancel();
        unawaited(_leave());
      },
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_introducePlus()));
    _startForegroundSync();
    // Schon vor dem ersten Bild beantwortete Mitteilungen (App aus einer Mitteilung gestartet).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _presentReminder(ref.read(reminderServiceProvider));
    });
  }

  /// Store-Ausgabe: nach der Einrichtung einmal zeigen, was das Abo bietet. Wer schon eines hat (neues Gerät), sieht es
  /// nicht.
  Future<void> _introducePlus() async {
    if (!mounted || ref.read(editionProvider) == AppEdition.private) return;
    // Früh anlegen: Der Store meldet offene Käufe nur, wenn jemand zuhört.
    final service = ref.read(subscriptionProvider);
    ref.read(purchaseLinkProvider);
    final settings = ref.read(settingsStoreProvider);
    if (!settings.boolValue(SettingsKeys.introducesPlus)) return;
    await settings.setBool(SettingsKeys.introducesPlus, false);
    await service.refresh();
    if (mounted && !ref.read(appAccessProvider).hasEverything) await PaywallScreen.show(context);
  }

  Timer? _foregroundSync;

  /// Bleibt die App offen (z. B. „Heute“ nach dem Training), regelmäßig abrufen, wenn fällig – so kommen neue
  /// Aktivitäten und Tageswerte auch ohne Verlassen der App an, und „Meine Belastung heute“ rechnet mit. `syncIfDue`
  /// hält den Mindestabstand (15 min) und die Wartezeit nach Fehlern ein. In Widget-Tests aus (kein offener Zeitgeber).
  void _startForegroundSync() {
    _foregroundSync?.cancel();
    if (!ref.read(midnightTimerProvider)) return;
    _foregroundSync = Timer.periodic(SyncPlan.minimumInterval, (_) {
      final model = ref.read(appModelProvider);
      if (!model.isSyncing) unawaited(model.syncIfDue());
    });
  }

  @override
  void dispose() {
    _foregroundSync?.cancel();
    unawaited(_files?.cancel());
    _lifecycle.dispose();
    super.dispose();
  }

  StreamSubscription<void>? _files;
  bool _receivingFiles = false;
  bool _filesAgain = false;

  /// Wartende Dateien als Strecken speichern und die Vorschau der letzten öffnen (nacheinander, nie doppelt).
  Future<void> _receiveFiles() async {
    if (_receivingFiles) {
      _filesAgain = true;
      return;
    }
    _receivingFiles = true;
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      do {
        _filesAgain = false;
        String? planText;
        final saved = await importIncomingRouteFiles(
          ref,
          notify: (message) => messenger
            ?..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(content: Text(message))),
          onPlanText: (text, _) => planText = text,
        );
        if (planText case final text? when mounted) openPlanImport(context, text);
        if (saved != null && mounted) openImportedRoute(context, ref, saved);
      } while (_filesAgain && mounted);
    } finally {
      _receivingFiles = false;
    }
  }

  /// App verlässt den Vordergrund (wie `.background` in `CoachApp`): Hintergrundabruf planen, höchstens einmal am Tag
  /// in den gewählten Ordner sichern, Widgets versorgen, Schnellaktionen am App-Icon anpassen.
  Future<void> _leave() async {
    final model = ref.read(appModelProvider);
    if (!model.isDemo) {
      await _step(
        'Verlassen: Hintergrundabruf planen',
        () => BackgroundRefresh.schedule(ref.read(coachSettingsProvider).sleep),
      );
      // Fotos, die automatisch eingetragen werden sollen: Auswertung im Hintergrund planen.
      await _step('Verlassen: Fotos planen', () async {
        if (ref.read(pendingMealServiceProvider).hasAutoLog) await BackgroundRefresh.scheduleMeals();
      });
      await _step('Verlassen: Sicherung', () => ref.read(backupServiceProvider).backupToFolder());
    }
    await _step('Verlassen: Widgets', () => ref.read(widgetPublisherProvider).publish());
    await _step('Verlassen: Schnellaktionen', _updateQuickActions);
  }

  /// Ein Schritt beim Öffnen, Zurückkehren oder Verlassen: Scheitert er, laufen die übrigen trotzdem (vorher entfielen
  /// dann z. B. Freunde, Update-Prüfung und Wochenanalyse). Der Fehler geht ins Fehlerprotokoll.
  Future<void> _step(String name, Future<void> Function() run) async {
    if (!mounted) return;
    try {
      await run();
    } on Object catch (error, stack) {
      if (mounted) ref.read(errorLogProvider).record(error, stack, context: name);
    }
  }

  Future<void> _updateQuickActions() {
    final profile = ref.read(coachSettingsProvider).profile;
    return ref
        .read(quickActionsProvider)
        .update(
          trainsStrength: profile.onboardingDone && profile.trains(TrainingSport.strength),
          aiAvailable: ref.read(aiClientProvider).allows('ai_insights'),
        );
  }

  bool? _screenAwake;

  /// Bildschirm an, solange eine Einheit läuft – auch wenn sie gerade ausgeblendet ist (wie `RootView`).
  void _updateScreenAwake(GymController gym) {
    final on = gym.active != null && ref.read(coachSettingsProvider).gym.keepsScreenOn;
    if (on == _screenAwake) return;
    _screenAwake = on;
    unawaited(ref.read(screenAwakeProvider)(on));
  }

  WorkoutLiveState? _workoutState;
  bool _workoutShown = false;
  final _lockScreenPulse = LockScreenPulse();

  /// Live-Aktivität der laufenden Einheit: Pause und nächster Satz auf dem Sperrbildschirm (wie `RootView`), mit
  /// gekoppeltem Pulssender auch der Puls (Verbesserung 21, gedrosselt).
  void _updateWorkoutActivity(GymController gym) {
    final settings = ref.read(coachSettingsProvider).gym;
    final base = settings.liveActivity ? gym.liveState()?.withLayout(settings.liveActivityLayout) : null;
    final monitor = ref.read(heartRateMonitorProvider);
    final bpm = base == null || !settings.usesHeartRate ? null : monitor.beatsPerMinute;
    final pulse = _lockScreenPulse.update(
      bpm,
      zone: bpm == null ? null : LiveHeartRateZone.zone(bpm, ref.read(maxHeartRateProvider).value?.value),
      now: DateTime.now(),
    );
    final state = base?.withHeartRate(pulse, tracking: settings.usesHeartRate && monitor.paired != null);
    if (state == _workoutState && _workoutShown == (state != null)) return;
    final changed = _workoutShown != (state != null);
    _workoutState = state;
    _workoutShown = state != null;
    final host = ref.read(liveActivityHostProvider);
    // Vorrang der Einheit: „Mahlzeiten heute“ endet, bevor die Einheit startet, und kommt nach ihr zurück.
    if (changed && state != null) {
      unawaited(ref.read(widgetPublisherProvider).publish().then((_) => host.updateWorkout(state, title: _title(gym))));
      return;
    }
    unawaited(host.updateWorkout(state, title: _title(gym)));
    if (changed) unawaited(ref.read(widgetPublisherProvider).publish());
  }

  static String _title(GymController gym) => gym.active?.title ?? '';

  /// Fahrt in AIronQuads, die ein Absturz oder das System unterbrochen hat, in den Verlauf holen.
  Future<void> _recoverRides() async {
    final rides = await ref.read(rideHistoryProvider).recover();
    final tracks = await ref.read(recordHistoryProvider).recover(adopt: _resumeRecording);
    if ((rides.isEmpty && tracks.isEmpty) || !mounted) return;
    final message = tracks.isEmpty
        ? tr('Deine unterbrochene Fahrt steht jetzt im Verlauf.')
        : tr('Deine unterbrochene Aufzeichnung steht jetzt im Verlauf.');
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(message)));
  }

  /// Eine eben erst unterbrochene Aufzeichnung läuft weiter statt in den Verlauf zu gehen.
  bool _resumeRecording(File file, RideRecording recording) {
    if (!mounted) return false;
    final id = RideLogFormat.routeID(ref.read(recordLogProvider).header(file));
    final route = id == null ? null : ref.read(routeStoreProvider).route(id);
    if (!ref.read(recordProvider).restore(file, recording, route: route)) return false;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(tr('Deine Aufzeichnung wurde unterbrochen. Über die Leiste unten geht es weiter.'))),
    );
    return true;
  }

  Future<void> _shareRoutes() async {
    final service = ref.read(sharedRouteServiceProvider);
    if (!service.isAvailable) return;
    try {
      if (await service.shareOwn() > 0 && mounted) ref.invalidate(indoorRoutesProvider);
    } on AINetworkError {
      // Offline: beim nächsten Zurückkehren.
    }
  }

  /// Wasser aus dem Homescreen-Widget übernehmen, Widgets versorgen, abrufen, Widgets mit neuem Stand versorgen.
  Future<void> _refresh() async {
    ref.read(currentDayProvider.notifier).check();
    // Hat der Hintergrundabruf (eigenes Isolate) inzwischen Einstellungen geschrieben – Abrufzeit, Wochenanalyse,
    // Empfehlungen –, zuerst neu einlesen; sonst liefe alles noch einmal und überschriebe seine Ergebnisse.
    await _step('Zurückkehren: Einstellungen', () => ref.read(coachSettingsProvider).reloadIfChangedElsewhere());
    if (!mounted) return;
    final model = ref.read(appModelProvider);
    final widgets = ref.read(widgetPublisherProvider);
    // Android: Knöpfe der laufenden Mitteilung, während die App nicht lief.
    await _step('Zurückkehren: Live-Aktivität', () async {
      final gym = ref.read(gymControllerProvider);
      for (final action in await ref.read(liveActivityHostProvider).takePendingActions()) {
        gym.perform(action);
      }
    });
    if (!model.isDemo) await _step('Zurückkehren: Unterbrochene Fahrt', _recoverRides);
    await _step('Zurückkehren: Widget-Aktionen', widgets.takeQueuedActions);
    await _step('Zurückkehren: Widgets', widgets.publish);
    await _step('Zurückkehren: Abruf', model.syncIfDue);
    await _step('Zurückkehren: Erinnerungen', model.refreshReminders);
    await _step('Zurückkehren: Widgets', widgets.publish);
    // Ausdauerplan an neue Aktivitäten und Erholungswerte anpassen, Garmin-Kalender abgleichen (falls eingeschaltet).
    await _step('Zurückkehren: Ausdauerplan', () => ref.read(enduranceControllerProvider).refresh());
    // Freundschaftsanfragen (Zahl am Reiter „Ich“) und neue Trainings für den Feed.
    await _step('Zurückkehren: Freunde', () => ref.read(socialServiceProvider).refresh());
    await _step('Zurückkehren: Automatisch teilen', () => ref.read(socialAutoShareProvider).run(isDemo: model.isDemo));
    await _step('Zurückkehren: Trophäen', () => ref.read(trophyServiceProvider).refresh());
    // Gespeicherte Strecken in AIronQuads für alle mit Konto teilen, auch die von vor dem Teilen (ohne Netz: beim
    // nächsten Mal).
    if (!model.isDemo) await _step('Zurückkehren: Strecken teilen', _shareRoutes);
    // Android: neuere Version auf der Download-Seite des Workers?
    await _step('Zurückkehren: Update-Prüfung', () => ref.read(appUpdateServiceProvider).check(isDemo: model.isDemo));
    if (!model.isDemo) await _step('Zurückkehren: Store-Version', ref.read(storeVersionServiceProvider).check);
    if (!model.isDemo) await _step('Zurückkehren: Statistik', ref.read(usageStatisticsProvider).runIfDue);
    // Wochenanalyse, falls eingeschaltet und in dieser Woche noch nicht gelaufen.
    if (!model.isDemo) await _step('Zurückkehren: Wochenanalyse', () => ref.read(weeklyAnalysisProvider).runIfDue());
  }

  Future<void> _morningCheckChanged() async {
    final widgets = ref.read(widgetPublisherProvider);
    await _step('Morgen-Check: Widgets', widgets.publish);
    await _step('Morgen-Check: Ausdauerplan', () => ref.read(enduranceControllerProvider).recoveryChanged());
    await _step('Morgen-Check: Erinnerungen', () => ref.read(appModelProvider).refreshReminders());
    await _step('Morgen-Check: Widgets', widgets.publish);
  }

  bool _trained = false;
  bool _synced = false;

  /// Nach einer Krafteinheit und nach jedem Abruf neu rechnen.
  void _trophiesAfter({bool? training, bool? syncing}) {
    final ended = (training == false && _trained) || (syncing == false && _synced);
    _trained = training ?? _trained;
    _synced = syncing ?? _synced;
    if (ended) unawaited(_step('Trophäen', () => ref.read(trophyServiceProvider).refresh()));
  }

  /// Link von außen: Konto-Einladung. Vorher entscheiden: Meldet sich die Person im Fenster an, darf es nicht mitten
  /// im Ablauf (vor dem Wiederherstellungscode) zu „Schon angemeldet“ wechseln.
  void _presentLink(Uri? uri) {
    if (uri == null) return;
    // Rücksprung von WHOOP nach der Freigabe: coach://whoop?code=…&state=… (über die Seite /w/whoop des Workers).
    if (uri.scheme == 'coach' && uri.host == 'whoop') {
      ref.read(incomingLinkProvider.notifier).consume();
      unawaited(_completeWhoop(uri));
      return;
    }
    // Freigabe fürs gemeinsame Kochen coach://cook/<code> bzw. eigene Freigabe coach://cook/release.
    if (CookLink.fromUri(uri) case final link?) {
      ref.read(incomingLinkProvider.notifier).consume();
      final code = switch (link) {
        CookPartnerLink(:final code) => code,
        CookReleaseLink() => null,
      };
      _presentSheet((_) => CookPartnersScreen(initialCode: code));
      return;
    }
    // Geteilter Trainingsplan coach://routine/<daten>.
    if (RoutineLink.decode(uri.toString()) case final routine?) {
      ref.read(incomingLinkProvider.notifier).consume();
      _presentSheet((_) => ImportRoutineScreen(routine: routine));
      return;
    }
    // Geteilte Mahlzeit coach://meal/<code>.
    if (uri.scheme == 'coach' && uri.host == 'meal') {
      if (MealShare.code(uri.toString()) case final code?) {
        ref.read(incomingLinkProvider.notifier).consume();
        _presentSheet((_) => ReceivedMealScreen(code: code));
        return;
      }
    }
    // „In der App verbinden“ von der Android-Download-Seite: ironludi://connect?worker=…&token=… (nur KI-Zugang).
    if (AndroidConnectLink.fromUri(uri) case final connect?) {
      ref.read(incomingLinkProvider.notifier).consume();
      unawaited(_connectWorker(connect));
      return;
    }
    // Squad von Freunden: coach://squad?worker=…&code=… (Android ironludi://, über die Seite /q/<code> des Workers).
    if (SquadLink.fromUri(uri) case final squad?) {
      ref.read(incomingLinkProvider.notifier).consume();
      unawaited(_openSquad(squad));
      return;
    }
    if (LeagueInvite.fromUri(uri) case final league?) {
      ref.read(incomingLinkProvider.notifier).consume();
      unawaited(
        Navigator.of(context)
            .push(MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => JoinLeagueScreen(invite: league))),
      );
      return;
    }
    final invite = AccountInvite.fromUri(uri);
    if (invite == null) return;
    ref.read(incomingLinkProvider.notifier).consume();
    if (ref.read(accountServiceProvider).isSignedIn) {
      unawaited(
        Navigator.of(context)
            .push(MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => const AlreadySignedInScreen())),
      );
    } else {
      unawaited(presentAccountAuth(context, AccountAuthMode.register, invite: invite));
    }
  }

  /// Squad aus einem Link: nur mit Konto auf demselben Server; AIronQuads liegt darunter, damit die Fahrt weiterläuft.
  Future<void> _openSquad(SquadLink link) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (!link.matches(ref.read(aiClientProvider).workerURL)) {
      messenger?.showSnackBar(
        SnackBar(content: Text(tr('Dieser Squad liegt auf {0}. Melde dich dort mit einem Konto an.', [link.host]))),
      );
      return;
    }
    if (!ref.read(accountServiceProvider).isSignedIn) {
      messenger?.showSnackBar(SnackBar(content: Text(tr('Für Squads brauchst du ein Konto.'))));
      await presentAccountAuth(context, AccountAuthMode.login);
      return;
    }
    unawaited(Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const IndoorScreen())));
    if (!ref.read(appAccessProvider).hasIndoor) return;
    await openSquadLobby(context, ref, code: link.code);
  }

  /// Einen Link kann jede Webseite und jede andere App öffnen. Wohin Fragen an die KI und Mahlzeiten gehen, entscheidet
  /// deshalb die Person.
  Future<bool> _trustsServer(String host) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(tr('Mit {0} verbinden?', [host])),
          content: Text(
            tr(
              'Deine Fragen an die KI, Fotos von Mahlzeiten und Trainingswerte gehen dann an diesen Server. Verbinde nur, '
              'wenn du den Link selbst angefordert hast.',
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(tr('Abbrechen'))),
            FilledButton(onPressed: () => Navigator.of(context).pop(true), child: Text(tr('Verbinden'))),
          ],
        ),
      ) ??
      false;

  Future<void> _connectWorker(AndroidConnectLink link) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final ai = ref.read(aiClientProvider);
    final String message;
    switch (link.decision(currentURL: ai.workerURL, currentToken: ai.storedToken, hasAccount: ai.hasSession)) {
      case InviteDecision.useInviteToken:
        if (!await _trustsServer(link.host ?? link.workerURL)) return;
        await ai.configure(url: link.workerURL, token: link.token);
        message = tr('KI-Zugang verbunden.');
      case InviteDecision.keepCurrentToken:
        message = tr('KI-Zugang ist schon verbunden.');
      case InviteDecision.rejectOtherServer:
        message = tr('Dieser Link gehört zu einem anderen Server ({0}). Dein eigener KI-Zugang bleibt unverändert.', [
          link.host,
        ]);
    }
    messenger?.showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _completeWhoop(Uri uri) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      await ref.read(whoopServiceProvider).complete(uri);
      messenger?.showSnackBar(SnackBar(content: Text(tr('WHOOP verbunden – Daten werden abgerufen.'))));
      await ref.read(appModelProvider).syncNow();
    } on WhoopError catch (error) {
      messenger?.showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  void _presentSheet(WidgetBuilder builder) =>
      unawaited(Navigator.of(context).push(MaterialPageRoute<void>(fullscreenDialog: true, builder: builder)));

  /// Aus einer Mitteilung: „Nächste Woche planen“ bzw. Einheit verschieben (wie die Sheets in `RootView`), Wartebereich
  /// eines Events in AIronQuads.
  void _presentReminder(ReminderService reminders) {
    if (reminders.pendingSquad case final squad?) {
      reminders.pendingSquad = null;
      unawaited(_openSquad(squad));
    }
    if (reminders.pendingFtpTest) {
      reminders.pendingFtpTest = false;
      unawaited(Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const IndoorScreen())));
    }
    if (reminders.showsWeekPlanning) {
      reminders.showsWeekPlanning = false;
      unawaited(
        Navigator.of(context)
            .push(MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => const NextWeekPlanScreen())),
      );
    }
    if (reminders.pendingDay case final day?) {
      reminders.pendingDay = null;
      unawaited(
        showModalBottomSheet<void>(
          context: context,
          showDragHandle: true,
          isScrollControlled: true,
          builder: (_) => AdjustDaySheet(day: day),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final shell = widget.shell;
    final incoming = ref.watch(socialServiceProvider).incomingCount;
    ref.listen(reminderServiceProvider, (_, reminders) => _presentReminder(reminders));
    ref.listen(languageProvider, (_, _) {
      unawaited(ref.read(notificationCenterProvider)?.updateLanguage());
      unawaited(ref.read(appModelProvider).refreshReminders());
      unawaited(ref.read(widgetPublisherProvider).publish());
    });
    ref.listen(incomingLinkProvider, (_, uri) => _presentLink(uri));
    ref.listen(gymControllerProvider, (_, gym) {
      _updateWorkoutActivity(gym);
      _updateScreenAwake(gym);
      _trophiesAfter(training: gym.active != null);
    });
    ref.listen(appModelProvider, (_, model) => _trophiesAfter(syncing: model.isSyncing));
    // Ansicht oder Schalter der Live-Aktivität geändert: sofort übernehmen.
    ref.listen(coachSettingsProvider, (_, _) => _updateWorkoutActivity(ref.read(gymControllerProvider)));
    // Mitteilung ein- oder ausgeschaltet, Uhrzeit geändert, Supplement abgehakt (gleich auf welcher Seite): sofort neu planen, nicht erst beim
    // nächsten Öffnen – sonst käme eine abgeschaltete noch.
    ref
      ..listen(
        coachSettingsProvider.select((settings) => (settings.reminders, settings.sleep.reminder, settings.supplements)),
        (_, _) => unawaited(ref.read(appModelProvider).refreshReminders()),
      )
      ..listen(
        coachSettingsProvider.select((settings) => settings.morningChecks.checks.lastOrNull),
        (_, _) => unawaited(_morningCheckChanged()),
      )
      ..listen(
        coachSettingsProvider.select((settings) => settings.reminders.squadEvent),
        (_, _) => unawaited(ref.read(squadProvider).remindersChanged()),
      )
      ..listen(coachSettingsProvider.select((settings) => settings.reminders.restOver), (_, on) {
        if (!on) unawaited(ref.read(notificationCenterProvider)?.removePending([NotificationRestAlarm.identifier]));
      });
    // Neuer Puls: auf den Sperrbildschirm (gedrosselt in `_updateWorkoutActivity`).
    ref.listen(heartRateMonitorProvider, (_, _) => _updateWorkoutActivity(ref.read(gymControllerProvider)));
    final storage = ref.watch(appStorageProvider);
    final showsStorageWarning = storage.isTemporary && !ref.read(appModelProvider).isDemo;
    final update = ref.watch(appUpdateServiceProvider).available;
    final storeUpdate = ref.watch(storeVersionServiceProvider).requiredUpdate;
    return Scaffold(
      body: showsStorageWarning || update != null || storeUpdate != null
          ? Column(
              children: [
                if (showsStorageWarning) const _StorageWarningBanner(),
                if (update != null && !showsStorageWarning) _UpdateBanner(update: update),
                if (storeUpdate != null && !showsStorageWarning) _StoreUpdateBanner(page: storeUpdate),
                Expanded(child: shell),
              ],
            )
          : shell,
      // Schwebende Glas-Leiste mit den fünf Reitern (`TabView`): Symbol über kleiner Beschriftung, gleitende Auswahl.
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const RecordBar(),
          LiquidTabBar(
            currentIndex: shell.currentIndex,
            // Erneutes Tippen auf den aktiven Reiter springt an den Anfang seines Stapels.
            onTap: (index) => shell.goBranch(index, initialLocation: index == shell.currentIndex),
            items: [
              LiquidTabItem(icon: Icons.wb_sunny_outlined, label: tr('Heute')),
              LiquidTabItem(icon: Icons.event_note_outlined, label: tr('Training')),
              LiquidTabItem(icon: Icons.directions_run, label: tr('Verlauf')),
              LiquidTabItem(icon: Icons.restaurant, label: tr('Ernährung')),
              // Freundschaftsanfragen: Freunde & Liga liegen unter „Ich“.
              LiquidTabItem(icon: Icons.person_outline, label: tr('Ich'), badge: incoming),
            ],
          ),
        ],
      ),
    );
  }
}

/// Warnung, wenn der Datenspeicher nicht geöffnet werden konnte (`AppStorage.isTemporary`).
class _StorageWarningBanner extends StatelessWidget {
  const _StorageWarningBanner();

  @override
  Widget build(BuildContext context) => SafeArea(
    bottom: false,
    child: Container(
      width: double.infinity,
      color: AppColors.of(context).caution.withValues(alpha: 0.25),
      padding: const EdgeInsets.all(10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          const Icon(Icons.warning_amber_rounded, size: 18),
          Expanded(
            child: Text(
              tr(
                'Gespeicherte Daten konnten nicht geöffnet werden. Neue Einträge gehen beim Schließen verloren – bitte '
                'nichts erfassen und auf ein Update warten. Deine bisherigen Daten bleiben erhalten.',
              ),
              style: AppText.footnote(context),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Hinweis auf eine neuere Android-Version (`AppUpdateService`): Download-Seite öffnen oder bis zur nächsten Version
/// ausblenden.
class _UpdateBanner extends ConsumerWidget {
  const _UpdateBanner({required this.update});

  final AndroidUpdate update;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      bottom: false,
      child: Container(
        width: double.infinity,
        color: scheme.primaryContainer,
        padding: const EdgeInsets.fromLTRB(12, 8, 4, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              spacing: 8,
              children: [
                Icon(Icons.system_update, size: 18, color: scheme.onPrimaryContainer),
                Expanded(
                  child: Text(
                    tr('Neue Version {0} verfügbar', [update.versionName]),
                    style: TextStyle(fontWeight: FontWeight.w600, color: scheme.onPrimaryContainer),
                  ),
                ),
              ],
            ),
            if (update.notes case final notes?)
              Padding(
                padding: const EdgeInsets.only(left: 26, top: 2),
                child: Text(
                  notes,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.footnote(context).copyWith(color: scheme.onPrimaryContainer),
                ),
              ),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => unawaited(ref.read(appUpdateServiceProvider).dismiss()),
                  child: Text(tr('Später')),
                ),
                FilledButton(
                  onPressed: () => unawaited(launchUrl(update.url, mode: LaunchMode.externalApplication)),
                  child: Text(tr('Jetzt laden')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Diese Version passt nicht mehr zum Server: Konto, KI und Teilen gehen erst nach dem Update wieder.
class _StoreUpdateBanner extends StatelessWidget {
  const _StoreUpdateBanner({required this.page});

  final Uri page;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      bottom: false,
      child: Container(
        width: double.infinity,
        color: scheme.primaryContainer,
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 4,
          children: [
            Text(
              tr('Bitte aktualisiere die App'),
              style: TextStyle(fontWeight: FontWeight.w600, color: scheme.onPrimaryContainer),
            ),
            Text(
              tr('Konto, KI und Teilen brauchen die neue Version. Deine Daten bleiben erhalten.'),
              style: AppText.footnote(context).copyWith(color: scheme.onPrimaryContainer),
            ),
            FilledButton(
              onPressed: () => unawaited(launchUrl(page, mode: LaunchMode.externalApplication)),
              child: Text(tr('Zum Store')),
            ),
          ],
        ),
      ),
    );
  }
}
