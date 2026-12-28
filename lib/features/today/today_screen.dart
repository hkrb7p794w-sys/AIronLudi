import 'dart:async' as dart_async show AsyncError;
import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/day_change.dart';
import '../../app/deep_links.dart';
import '../../app/edition.dart';
import '../../app/training_data_reload.dart';
import '../../data/repositories/gym_repository.dart';
import '../../data/settings/appearance.dart';
import '../../data/settings/coach_settings.dart';
import '../../data/storage.dart';
import '../../services/providers.dart';
import '../../ui/balance_card.dart';
import '../../ui/components.dart';
import '../../ui/kpi_ring.dart';
import '../../ui/large_title.dart';
import '../../ui/liquid.dart';
import '../../ui/platform_names.dart';
import '../../ui/state_views.dart';
import '../../ui/strain_card.dart';
import '../../ui/tokens.dart';
import '../../ui/training_hero.dart';
import '../activities/activity_detail_screen.dart';
import '../activities/activity_parts.dart';
import '../activities/post_workout_section.dart';
import '../ai/ai_screen.dart';
import '../ai/chat_screen.dart';
import '../endurance/endurance_controller.dart';
import '../game/game_views.dart';
import '../game/trophy_views.dart';
import '../gym/gym_providers.dart';
import '../gym/gym_screen.dart';
import '../health/habits_screen.dart';
import '../health/health_screen.dart';
import '../health/morning_report_views.dart';
import '../nutrition/supplements_screen.dart';
import '../plan/my_week_screen.dart';
import '../routes/routes_screen.dart';
import '../settings/data_sources_screen.dart';
import '../subscription/plus_views.dart';
import 'backup_reminder_section.dart';
import 'now_views.dart';
import 'sync_status_section.dart';
import 'today_controller.dart';
import 'today_dashboard_editor.dart';
import 'today_nutrition.dart';
import 'week_overview.dart';

/// Tagesempfehlung, Wochen-Soll/Ist und Rennvorbereitung (Port von `TodayView.swift`).
class TodayScreen extends ConsumerStatefulWidget {
  const TodayScreen({super.key});

  @override
  ConsumerState<TodayScreen> createState() => _TodayScreenState();
}

class _TodayScreenState extends ConsumerState<TodayScreen>
    with TrainingDataReload<TodayScreen>, PendingRouteHandler<TodayScreen> {
  @override
  Set<AppRoute> get handledRoutes => const {AppRoute.ai, AppRoute.aiAnalysis};

  @override
  void handlePendingRoute(PendingRoute pending) => unawaited(
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AIScreen(
          startAnalysis: pending.route == AppRoute.aiAnalysis,
          coachNote: ListenableBuilder(
            listenable: _controller,
            builder: (_, _) => _CoachNoteSection(controller: _controller),
          ),
        ),
      ),
    ),
  );

  late final TodayController _controller = TodayController(
    store: ref.read(settingsStoreProvider),
    schedule: ref.read(seasonScheduleProvider),
  );
  List<DailyMetrics> _days = const [];
  List<GarminActivity> _activities = const [];

  /// Zonen der Uhr (für die maximale Herzfrequenz der Belastung).
  JsonValue? _watchZones;
  List<StoredGymSession> _gym = const [];
  bool _loaded = false;

  /// Gespeicherte Tageswerte, Aktivitäten oder Gym-Einheiten ließen sich nicht lesen: Fehlerkarte statt leerer Seite.
  Object? _loadError;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_changed);
    _mealChanges = ref.read(mealDataChangesProvider).listen((_) => _reportMeals());
    unawaited(_reload(loadNote: true));
  }

  bool _shown = true;
  StreamSubscription<void>? _mealChanges;
  Timer? _mealReport;

  void _reportMeals() {
    _mealReport?.cancel();
    _mealReport = Timer(TrainingDataReload.settle, () {
      if (mounted && _shown) unawaited(ref.read(gameServiceProvider).update());
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final shown = TickerMode.valuesOf(context).enabled;
    final opened = shown && !_shown;
    _shown = shown;
    if (opened) unawaited(ref.read(gameServiceProvider).update());
  }

  @override
  void dispose() {
    _mealReport?.cancel();
    unawaited(_mealChanges?.cancel());
    _controller
      ..removeListener(_changed)
      ..dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  List<GymItem> get _gymItems => [for (final record in _gym) GymItem.fromSession(record.session)];

  /// Neue Aktivität, Tageswerte oder Gym-Einheit in der Datenbank (gleich aus welcher Quelle): Belastung neu rechnen.
  @override
  Future<void> reloadTrainingData() => _reload();

  Future<void> _reload({bool loadNote = false}) async {
    final today = CalendarDay.today();
    final (List<DailyMetrics>, List<GarminActivity>, List<StoredGymSession>, JsonValue?) results;
    try {
      results = await (
        ref.read(metricsRepositoryProvider).range(from: today.adding(-400), to: today),
        ref.read(activityRepositoryProvider).all(),
        ref.read(gymRepositoryProvider).all(),
        ref.read(garminSyncServiceProvider).raw(GarminEndpoint.heartRateZones),
      ).wait;
    } on Object catch (error, stack) {
      final (cause, trace) = _cause(error, stack);
      if (!mounted) return;
      ref.read(errorLogProvider).record(cause, trace, context: 'Heute laden');
      setState(() => _loadError = cause);
      return;
    }
    if (!mounted) return;
    _loadError = null;
    _days = [...results.$1]..sort((a, b) => b.day.compareTo(a.day));
    _activities = results.$2;
    _gym = results.$3;
    _watchZones = results.$4;
    _loaded = true;
    _update();
    unawaited(ref.read(gameServiceProvider).update());
    if (loadNote) {
      unawaited(_controller.loadNote(ref.read(aiClientProvider), settings: ref.read(coachSettingsProvider)));
    }
  }

  /// Erste Ursache aus dem gemeinsamen Warten auf die drei Abfragen (`AsyncError` aus `dart:async`, nicht Riverpods).
  static (Object, StackTrace) _cause(Object error, StackTrace stack) {
    if (error case ParallelWaitError(errors: (final Object? a, final Object? b, final Object? c, final Object? d))) {
      for (final part in [a, b, c, d]) {
        if (part case dart_async.AsyncError(error: final cause, :final stackTrace)) return (cause, stackTrace);
      }
    }
    return (error, stack);
  }

  /// Neu rechnen mit den geladenen Daten (Einstellungen, laufende Einheit).
  void _update() {
    if (!_loaded) return;
    final gym = ref.read(gymControllerProvider);
    // Laufende Einheit mit mindestens einem Satz zählt in der Wochenübersicht schon mit.
    final running = gym.active != null && gym.sessionState().countsAsTrained
        ? [gym.active!.day]
        : const <CalendarDay>[];
    _controller.update(
      days: _days,
      activities: _activities,
      settings: ref.read(coachSettingsProvider),
      gymDays: [for (final record in _gym) record.session.day, ...running],
      gym: _gymItems,
      enduranceToday: ref.read(enduranceControllerProvider).plan?.slotsOn(CalendarDay.today()) ?? const [],
    );
  }

  /// Erledigte Einheit unter „Jetzt dran“: dieselbe Ansicht wie unter „Aktivitäten“ (Aufzeichnung bzw. Krafteinheit).
  Widget? _doneScreen(TodayFocusItem item, CalendarDay today) {
    final sport = item.sport;
    if (sport == null) return null;
    if (sport == TrainingSport.strength) {
      final record = _gym.where((record) => record.session.day == today).firstOrNull;
      if (record != null) return SessionDetailScreen(record: record);
    }
    final candidates = [
      for (final activity in _activities)
        if (activity.day == today && activity.sport == sport.garminSport) activity,
    ]..sort((a, b) => (b.durationSeconds ?? 0).compareTo(a.durationSeconds ?? 0));
    return switch (candidates.firstOrNull) {
      final activity? => ActivityDetailScreen(activity: activity),
      null => null,
    };
  }

  /// „Meine Belastung heute“ (gemeinsame Rechnung mit dem Widget).
  DailyStrain _strain(TodaySnapshot snapshot) => TodayController.strain(
    snapshot: snapshot,
    settings: ref.read(coachSettingsProvider),
    activities: _activities,
    days: _days,
    gym: [for (final record in _gym) record.session],
    endurance: ref.read(enduranceControllerProvider).plan,
    watchZones: _watchZones,
    age: ref
        .read(coachSettingsProvider)
        .nutrition
        .knownAge(ref.read(appModelProvider).sync.profile, on: snapshot.plan.today),
  );

  /// Vorschläge für diese Woche (nur eigener Wochenplan): Tagesform und Wochenbelastung.
  List<PlanSuggestion> _suggestions(TodaySnapshot snapshot) {
    final settings = ref.read(coachSettingsProvider);
    if (settings.profile.mode != ProfileMode.personal) return const [];
    final today = snapshot.plan.today;
    return [
      if (snapshot.advice case final advice?)
        ?PlanSuggestion.recovery(
          advice: advice,
          profile: settings.profile,
          adjustments: settings.planAdjustments,
          today: today,
        ),
      if (snapshot.load case final load?)
        ?PlanSuggestion.load(load, profile: settings.profile, adjustments: settings.planAdjustments, today: today),
    ];
  }

  List<PlanSuggestion> _nextWeek(TodaySnapshot snapshot) {
    final settings = ref.read(coachSettingsProvider);
    final load = snapshot.load;
    if (settings.profile.mode != ProfileMode.personal || load == null) return const [];
    return [
      ?PlanSuggestion.nextWeek(
        load: load,
        profile: settings.profile,
        adjustments: settings.planAdjustments,
        today: snapshot.plan.today,
      ),
    ];
  }

  Future<void> _askCoach(TodaySnapshot? snapshot) async {
    if (!await requirePlusAI(context, ref, 'coach_chat') || !mounted) return;
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => ChatScreen(snapshot: snapshot)));
  }

  @override
  Widget build(BuildContext context) {
    listenPendingRoutes();
    // Neuer Kalendertag (Mitternacht, Rückkehr in die App): neu laden wie `onDayChange`.
    ref.listen(currentDayProvider, (_, _) => unawaited(_reload()));
    // Einstellungen, Abruf und laufende Einheit ändern die Einordnung.
    ref.listen(coachSettingsProvider, (_, _) => _update());
    ref.listen(gymControllerProvider, (_, _) => _update());
    // Ausdauerplan angepasst oder neu: „Jetzt dran“ zeigt dessen Einheiten.
    ref.listen(enduranceControllerProvider, (_, _) => _update());
    ref.listen(appModelProvider.select((model) => model.lastSync), (_, _) => unawaited(_reload()));
    final model = ref.watch(appModelProvider);
    final settings = ref.watch(coachSettingsProvider);
    final snapshot = _controller.snapshot;
    final theme = Theme.of(context);
    final secondary = AppText.footnote(context).copyWith(color: theme.colorScheme.onSurfaceVariant);
    final today = snapshot?.plan.today ?? CalendarDay.today();
    final lastSync = model.lastSync ?? model.health.lastImport;
    // Sportliche Designs: Kopfbild zur Einheit des Tages hinter Status- und Navigationsleiste.
    final showsHero = ref.watch(appDesignProvider).isSporty;
    return Scaffold(
      extendBodyBehindAppBar: showsHero,
      appBar: AppBar(
        title: CollapsingTitle(child: Text(tr('Heute'))),
        actions: [
          IconButton(
            tooltip: tr('Coach fragen'),
            icon: const Icon(Icons.forum_outlined),
            onPressed: () => unawaited(_askCoach(snapshot)),
          ),
          IconButton(
            tooltip: tr('Heute anpassen'),
            icon: const Icon(Icons.tune),
            onPressed: () =>
                Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const TodayDashboardEditor())),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          await model.syncNow();
          await _reload(loadNote: true);
        },
        child: ListView(
          padding: const EdgeInsets.only(bottom: 32),
          children: [
            if (showsHero)
              TrainingHeroHeader(hero: TrainingHero.forItems(snapshot?.focus?.items ?? const []))
            else
              LargeTitleHeader(tr('Heute')),
            // Abrufstatus: was ist passiert, was kann ich tun (erneut abrufen, Garmin-Diagnose).
            SyncStatusSection(model: model),
            const TrophyNewsSection(),
            const BackupReminderSection(),
            // Nur ohne Quelle und ohne Tageswerte der letzten sieben Tage (z. B. aus einer Sicherung oder Hand-Eingabe);
            // mit direktem Weg zu den Datenquellen statt nur einem Text.
            if (showsConnectSourceHint(
              hasSource: model.garmin.isConfigured || model.health.isEnabled || model.isWhoopConnected,
              metricDays: _days.map((metrics) => metrics.day),
              today: today,
            ))
              FormSection(
                children: [
                  ListTile(
                    title: Text(
                      tr(
                        'Verbinde in den Einstellungen eine Datenquelle – deine Uhr, WHOOP oder {0} –, '
                        'damit die App deine Erholung einordnen kann.',
                        [healthStoreName],
                      ),
                      style: secondary,
                    ),
                  ),
                  ListTile(
                    leading: const Icon(Icons.link),
                    title: Text(tr('Quelle verbinden')),
                    textColor: theme.colorScheme.primary,
                    iconColor: theme.colorScheme.primary,
                    onTap: () => Navigator.of(
                      context,
                      rootNavigator: true,
                    ).push(MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => const DataSourcesScreen())),
                  ),
                ],
              ),
            if (_loadError != null)
              FormSection(
                children: [
                  ErrorNotice(
                    title: tr('Deine Daten konnten nicht geladen werden'),
                    message: tr(
                      'Tageswerte und Aktivitäten auf diesem Gerät ließen sich nicht lesen. Versuche es erneut; '
                      'bleibt der Fehler, stehen Einzelheiten unter „Ich“ im Fehlerprotokoll.',
                    ),
                    onRetry: () => unawaited(_reload(loadNote: true)),
                  ),
                ],
              )
            else if (!_loaded)
              _LoadingPlaceholder(usesRings: ref.watch(editionProvider).usesRings),
            // Module erscheinen nacheinander mit einer weichen Feder.
            if (snapshot != null)
              for (final (index, section) in _sections(context, snapshot, settings, today, lastSync).indexed)
                LiquidAppear(
                  delay: Duration(milliseconds: 40 * index.clamp(0, 8)),
                  child: section,
                ),
            // Ohne geladene Tageswerte bleiben die Empfehlungen erreichbar.
            if (snapshot == null && settings.todayDashboard.shows(TodayModule.ai)) _aiSection(context, settings),
          ],
        ),
      ),
    );
  }

  /// Empfehlungen aus Regeln und KI (früher eigener Reiter „KI“), ganz ausblendbar.
  Widget _aiSection(BuildContext context, CoachSettings settings) {
    final theme = Theme.of(context);
    void open(Widget screen) => unawaited(Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen)));
    return FormSection(
      children: [
        ListTile(
          leading: const Icon(Icons.auto_awesome),
          title: Text(tr('KI-Empfehlungen')),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 6,
            children: [
              if (InsightInbox.unreadCount(settings.insights, now: DateTime.now()) case final unread when unread > 0)
                CoachChip(text: tr('{0} neu', [unread]), color: theme.colorScheme.primary),
              const DisclosureChevron(),
            ],
          ),
          subtitle: switch (_controller.notePoints.firstOrNull) {
            // Ohne KI-Notiz steht der Satz schon in „Jetzt dran“.
            final point? when _controller.noteSource != tr(TodayController.fallbackSource) => Text(
              point,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            _ => null,
          },
          onTap: () => open(
            AIScreen(
              coachNote: ListenableBuilder(
                listenable: _controller,
                builder: (_, _) => _CoachNoteSection(controller: _controller),
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// Bereiche in fester Reihenfolge, je nach Auswahl unter „Heute anpassen“: oben Schlaf, Erholung und Strain,
  /// darunter das Training des Tages; alles Weitere lässt sich zuschalten.
  List<Widget> _sections(
    BuildContext context,
    TodaySnapshot snapshot,
    CoachSettings settings,
    CalendarDay today,
    DateTime? lastSync,
  ) {
    final dashboard = settings.todayDashboard;
    bool shows(TodayModule module) => dashboard.shows(module);
    final theme = Theme.of(context);
    final strain = _strain(snapshot);
    final todaysActivities = [
      for (final activity in _activities)
        if (activity.day == today) activity,
    ];
    void open(Widget screen) => unawaited(Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen)));
    final ranToday = todaysActivities.any((activity) => activity.sport == ActivitySport.run);
    final showsReview =
        shows(TodayModule.weeklyReview) && WeeklyReview.isDue(ref.watch(currentDayProvider)) && snapshot.focus != null;
    final syncStatus = lastSync == null ? null : tr('Letzter Abruf {0}', [_relative(lastSync)]);
    void openWeek() => open(
      WeekOverviewScreen(
        snapshot: snapshot,
        activities: _activities,
        gymDays: {for (final record in _gym) record.session.day},
      ),
    );
    return [
      if (shows(TodayModule.kpis))
        FormSection(
          footer: snapshot.isFromYesterday ? tr('Schlaf und Erholung von gestern – heute noch keine Werte.') : null,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: _overview(context, snapshot, settings, strain),
            ),
          ],
        ),
      if (shows(TodayModule.habits)) HabitsTodaySection(today: today),
      if (shows(TodayModule.supplements)) SupplementsTodaySection(today: today),
      if (shows(TodayModule.training)) ...[
        if (snapshot.focus case final focus?)
          NowSection(
            snapshot: snapshot,
            focus: focus,
            openDone: (item) => _doneScreen(item, snapshot.plan.today),
            ranToday: ranToday,
          ),
        const PlannedRoutesTodaySection(),
        MissedSessionSection(week: snapshot.sessions, onSaved: _reload),
        if (settings.profile.mode == ProfileMode.season)
          if (snapshot.today case final plan?) SeasonOpenSections(today: plan, ranToday: ranToday),
        _DoneTodaySection(
          activities: todaysActivities,
          gym: [
            for (final record in _gym)
              if (record.session.day == today) record,
          ],
          thresholds: EnduranceController.thresholdsFor(ref.read(enduranceControllerProvider).plan, settings),
        ),
      ],
      if (shows(TodayModule.nutrition))
        TodayNutritionSection(
          activities: _activities,
          hasGarminData: _days.isNotEmpty,
          recovery: snapshot.recovery?.level,
        ),
      if (shows(TodayModule.ai)) _aiSection(context, settings),
      if (shows(TodayModule.suggestions)) SuggestionsSection(suggestions: _suggestions(snapshot)),
      // Morning Report bis 12 Uhr; danach über „Gesundheit“ im Reiter Training.
      if (shows(TodayModule.morningReport) && DateTime.now().hour < 12)
        MorningReportCard(
          report: MorningReportBuilder.make(
            settings: settings,
            days: _days,
            activities: _activities,
            gym: _gymItems,
            focus: snapshot.focus,
          ),
          focus: snapshot.focus,
        ),
      if (shows(TodayModule.strainDetails)) DailyStrainCard(strain: strain),
      if (shows(TodayModule.postWorkout)) PostWorkoutSection(activities: todaysActivities, sessions: snapshot.sessions),
      if (showsReview)
        if (snapshot.focus case final focus?) ...[
          WeeklyReviewSection(
            onOverview: openWeek,
            status: syncStatus,
            review: WeeklyReview.make(
              progress: focus.progress,
              week: snapshot.sessions,
              activities: _activities,
              gym: _gymItems,
              today: today,
            ),
          ),
          SuggestionsSection(suggestions: _nextWeek(snapshot), title: tr('Vorschlag für nächste Woche')),
        ],
      if (shows(TodayModule.motivation))
        MotivationSections(snapshot: snapshot, activities: _activities, gym: _gym, showsLeague: false),
      if (shows(TodayModule.hints)) TodayHintsSection(snapshot: snapshot, activities: _activities, days: _days),
      if (shows(TodayModule.week) && !showsReview)
        FormSection(
          header: tr('Woche'),
          footer: syncStatus,
          children: [
            InkWell(
              onTap: openWeek,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
                child: Row(
                  spacing: 14,
                  children: [
                    if (snapshot.focus?.progress case final progress?)
                      ProgressRing(
                        fraction: progress.fraction,
                        color: progress.fraction >= 1
                            ? AppColors.of(context).good
                            : progress.fraction >= 0.5
                            ? AppColors.of(context).caution
                            : theme.colorScheme.primary,
                        size: 52,
                        stroke: 6,
                        child: Text(
                          GermanFormat.percent((progress.fraction.clamp(0, 9.99) * 100).round()),
                          style: theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 4,
                        children: [
                          if (snapshot.focus?.progress case final progress?)
                            Text(progress.text, style: const TextStyle(fontWeight: FontWeight.w600)),
                          Text(tr('Diese Woche, Ziele und Verlauf')),
                        ],
                      ),
                    ),
                    const DisclosureChevron(),
                  ],
                ),
              ),
            ),
          ],
        ),
      Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Center(
          child: TextButton.icon(
            icon: const Icon(Icons.tune, size: 18),
            label: Text(tr('Heute anpassen')),
            onPressed: () => open(const TodayDashboardEditor()),
          ),
        ),
      ),
    ];
  }

  Widget _overview(BuildContext context, TodaySnapshot snapshot, CoachSettings settings, DailyStrain strain) {
    final sleep = TodayKpis.sleep(snapshot.metrics, targetHours: settings.sleep.targetHours);
    final recovery = TodayKpis.recovery(snapshot.metrics, snapshot.recovery?.level);
    final load = TodayKpis.strain(strain);
    void openHealth() =>
        unawaited(Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const HealthScreen())));
    void openStrain() => unawaited(
      showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        builder: (_) => DailyStrainDetails(strain: strain),
      ),
    );
    if (!ref.watch(editionProvider).usesRings) {
      return BalanceCard(
        sleep: sleep,
        recovery: recovery,
        strain: load,
        onSleep: openHealth,
        onRecovery: openHealth,
        onStrain: openStrain,
      );
    }
    return Row(
      children: [
        Expanded(
          child: KpiRing(kpi: sleep, onTap: openHealth),
        ),
        Expanded(
          child: KpiRing(kpi: recovery, onTap: openHealth),
        ),
        Expanded(
          child: KpiRing(kpi: load, onTap: openStrain),
        ),
      ],
    );
  }

  static String _relative(DateTime date) {
    final minutes = DateTime.now().difference(date).inMinutes;
    if (minutes < 1) return tr('gerade eben');
    if (minutes < 60) return tr('vor {0} min', [minutes]);
    final hours = minutes ~/ 60;
    if (hours < 24) return tr('vor {0} h', [hours]);
    final days = hours ~/ 24;
    return days == 1 ? tr('gestern') : tr('vor {0} Tagen', [days]);
  }
}

/// Coach-Notiz der KI (oder regelbasiert) mit Grundlage.
class _CoachNoteSection extends ConsumerWidget {
  const _CoachNoteSection({required this.controller});

  final TodayController controller;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(coachSettingsProvider);
    final ai = ref.watch(aiClientProvider);
    final secondary = AppText.caption(context).copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
    return FormSection(
      header: settings.profile.mode == ProfileMode.season ? tr('Coach-Notiz') : tr('Warum?'),
      children: [
        for (final point in controller.notePoints)
          ListTile(
            dense: true,
            minLeadingWidth: 12,
            leading: const Icon(Icons.chevron_right, size: 16),
            title: Text(point, style: AppText.callout(context)),
          ),
        ListTile(
          dense: true,
          title: Text(controller.noteSource, style: secondary),
          trailing: controller.isLoadingNote
              ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : (ai.allows('daily_note')
                    ? TextButton(
                        onPressed: () => controller.loadNote(ai, settings: settings, force: true),
                        child: Text(tr('Neu formulieren')),
                      )
                    : null),
        ),
        if (controller.noteError case final error?)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(error, style: AppText.caption(context).copyWith(color: AppColors.of(context).cautionText)),
          ),
      ],
    );
  }
}

/// Heute erledigt, aus dem gemeinsamen Verlauf: Garmin, WHOOP, Health, Nachgetragenes und Gym (Doppelte einmal),
/// je mit Dauer, Puls und Strain.
class _DoneTodaySection extends StatelessWidget {
  const _DoneTodaySection({required this.activities, required this.gym, required this.thresholds});

  final List<GarminActivity> activities;
  final List<StoredGymSession> gym;
  final AthleteThresholds thresholds;

  @override
  Widget build(BuildContext context) {
    final entries = ActivityFeed.entries(
      activities: activities,
      gym: [for (final record in gym) GymItem.fromSession(record.session)],
    );
    if (entries.isEmpty) return const SizedBox.shrink();
    return FormSection(
      header: tr('Heute erledigt'),
      children: [
        for (final entry in entries)
          FeedRow(
            entry: entry,
            // Strain der Einheit auf derselben Skala wie oben (im Store 0–100).
            extra: switch (entry.activity) {
              final activity? => tr('Belastung {0}', [
                AppTerms.strain(TodayKpis.strainOf(TrainingLoad.actual(activity, thresholds))),
              ]),
              null => null,
            },
            onTap: () {
              final Widget? screen = switch ((entry.activity, entry.gym)) {
                (final activity?, _) => ActivityDetailScreen(activity: activity),
                (_, final item?) => switch (gym.where((record) => record.session.id == item.id).firstOrNull) {
                  final record? => SessionDetailScreen(record: record),
                  null => null,
                },
                _ => null,
              };
              if (screen != null) {
                unawaited(Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen)));
              }
            },
          ),
      ],
    );
  }
}

/// Platzhalter, bis die Daten gelesen sind: Ringe ohne Wert an ihrem späteren Platz, damit nichts springt. Ohne
/// Dauer-Animation (meist ist alles nach Sekundenbruchteilen da).
class _LoadingPlaceholder extends StatelessWidget {
  const _LoadingPlaceholder({required this.usesRings});

  final bool usesRings;

  @override
  Widget build(BuildContext context) {
    final track = AppColors.muted(context).withValues(alpha: 0.25);
    Widget ring(String title) => Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        child: Column(
          spacing: 6,
          children: [
            Text(title, style: LiquidText.label(context).copyWith(fontWeight: FontWeight.w600)),
            ProgressRing(fraction: 0, color: track),
            Text(tr('…'), style: AppText.footnote(context).copyWith(color: AppColors.muted(context))),
          ],
        ),
      ),
    );
    Kpi pending(String title) =>
        Kpi(title: title, value: '–', fraction: 0, status: KpiStatus.unknown, caption: tr('…'));
    return Semantics(
      label: tr('Heute wird geladen'),
      liveRegion: true,
      excludeSemantics: true,
      child: FormSection(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: usesRings
                ? Row(children: [ring(tr('Schlaf')), ring(tr('Erholung')), ring(tr('Belastung'))])
                : BalanceCard(
                    sleep: pending(tr('Schlaf')),
                    recovery: pending(tr('Erholung')),
                    strain: pending(tr('Belastung')),
                  ),
          ),
        ],
      ),
    );
  }
}
