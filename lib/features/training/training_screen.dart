import 'dart:async';
import 'dart:math' as math;

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/deep_links.dart';
import '../../app/training_data_reload.dart';
import '../../data/repositories/gym_repository.dart';
import '../../data/storage.dart';
import '../../services/providers.dart';
import '../../services/routing/routing_providers.dart';
import '../../ui/components.dart';
import '../../ui/large_title.dart';
import '../../ui/sport_style.dart';
import '../../ui/strain_card.dart';
import '../../ui/tokens.dart';
import '../../ui/week_minutes_chart.dart';
import '../endurance/endurance_controller.dart';
import '../endurance/endurance_screens.dart';
import '../fuel/fuel_planner_screen.dart';
import '../gear/gear_screen.dart';
import '../gym/gym_providers.dart';
import '../gym/gym_screen.dart';
import '../health/body_battery_screen.dart';
import '../health/habits_screen.dart';
import '../health/health_screen.dart';
import '../indoor/indoor_screen.dart';
import '../plan/my_week_screen.dart';
import '../plan/plan_screen.dart';
import '../record/record_providers.dart';
import '../record/record_screen.dart';
import '../routes/routes_screen.dart';
import '../settings/races_screen.dart';
import '../today/today_controller.dart';
import 'discipline_pages.dart';
import 'period_review_screen.dart';
import 'power_curve_screen.dart';
import 'sleep_coach_screen.dart';
import 'training_controller.dart';
import 'training_pages.dart';
import 'training_start_views.dart';

/// Übersicht der Leistungsbereiche: Gym, Erholung, Herzfrequenz, Trends, Schlaf-Coach, Fitness & Form und
/// Wochenbericht – jeweils eine eigene Seite (Port von `TrainingView.swift`).
///
/// Seit Stufe 4 des Roasts (docs/roast/design-konzept.md) in zwei Teilen: [TrainingSection.plan] ist der Reiter
/// „Plan“ (was kommt), [TrainingSection.history] die „Auswertungen“ im Reiter „Verlauf“ (was war).
class TrainingScreen extends ConsumerStatefulWidget {
  const TrainingScreen({super.key, this.section = TrainingSection.plan});

  final TrainingSection section;

  @override
  ConsumerState<TrainingScreen> createState() => _TrainingScreenState();
}

enum TrainingSection {
  plan('Training'),
  history('Auswertungen');

  const TrainingSection(this._title);

  final String _title;
  String get title => tr(_title);
}

class _TrainingScreenState extends ConsumerState<TrainingScreen>
    with TrainingDataReload<TrainingScreen>, PendingRouteHandler<TrainingScreen> {
  bool get _isPlan => widget.section == TrainingSection.plan;

  @override
  Set<AppRoute> get handledRoutes => _isPlan
      ? const {AppRoute.gym, AppRoute.startWorkout, AppRoute.indoor, AppRoute.record, AppRoute.week}
      : const {AppRoute.health, AppRoute.sleep, AppRoute.bodyBattery};

  @override
  void handlePendingRoute(PendingRoute pending) => switch (pending.route) {
    AppRoute.health => _open((_) => const HealthScreen()),
    AppRoute.sleep => _open((_) => const SleepCoachScreen()),
    AppRoute.bodyBattery => _open((_) => const BodyBatteryScreen()),
    AppRoute.startWorkout => _open((_) => const GymScreen(startWorkout: true)),
    AppRoute.indoor => _open((_) => const IndoorScreen()),
    AppRoute.record => RecordScreen.open(context, ref),
    // Wie die Zeile „Woche“: persönlich „Deine Woche“, sonst der Saisonplan.
    AppRoute.week => _open(
      (_) => ref.read(coachSettingsProvider).profile.mode == ProfileMode.season
          ? const PlanScreen()
          : const MyWeekScreen(),
    ),
    _ => _open((_) => const GymScreen()),
  };

  final _controller = TrainingController();
  List<DailyMetrics> _days = const [];
  List<GarminActivity> _activities = const [];
  List<StoredGymSession> _gym = const [];

  /// Zonen der Uhr (für die maximale Herzfrequenz der Belastung).
  JsonValue? _watchZones;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_changed);
    unawaited(_reload());
  }

  @override
  void dispose() {
    _controller
      ..removeListener(_changed)
      ..dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  /// Neue Aktivität, Tageswerte oder Gym-Einheit in der Datenbank (gleich aus welcher Quelle): Belastung neu rechnen.
  @override
  Future<void> reloadTrainingData() => _reload();

  Future<void> _explore(List<GarminActivity> activities) async {
    try {
      await ref.read(explorationImportProvider).importCached(activities);
    } on Object {
      // Nur eine Ergänzung.
    }
  }

  Future<void> _refresh() async {
    await ref.read(appModelProvider).syncNow();
    await _reload();
  }

  Future<void> _reload() async {
    final today = CalendarDay.today();
    final sync = ref.read(garminSyncServiceProvider);
    final results = await (
      ref.read(metricsRepositoryProvider).range(from: today.adding(-400), to: today),
      ref.read(activityRepositoryProvider).all(),
      ref.read(gymRepositoryProvider).all(),
      sync.raw(GarminEndpoint.heartRateZones),
    ).wait;
    if (!mounted) return;
    _days = results.$1;
    _activities = results.$2;
    // Vorab geplante Routen mit passender Aktivität ins Archiv.
    unawaited(ref.read(routeStoreProvider).completeFromActivities(_activities));
    // Gebiete (falls eingeschaltet): schon geladene Strecken still übernehmen – ohne die Aktivität zu öffnen.
    unawaited(_explore(_activities));
    _gym = results.$3;
    _watchZones = results.$4;
    final settings = ref.read(coachSettingsProvider);
    _controller.update(
      days: _days,
      activities: _activities,
      profile: sync.profile,
      watchZones: results.$4,
      overrides: settings.heartRate,
      age: settings.nutrition.knownAge(sync.profile, on: today),
      analyses: sync.analysisStore.load().values.toList(),
    );
  }

  /// Offene Einheiten des Saisonplans heute (dieselbe Tagesansicht wie unter „Heute“).
  List<SessionSlot> _seasonSlots(CalendarDay today, TodayState state) {
    final schedule = ref.read(seasonScheduleProvider);
    if (schedule == null) return const [];
    return TodayController.todayPlanFor(
      schedule: schedule,
      activities: _activities,
      gymDays: [for (final record in _gym) record.session.day],
      settings: ref.read(coachSettingsProvider),
      today: today,
      recommendation: state.recommendation,
      hasMetrics: state.isKnown,
    ).plannedSlots(today);
  }

  /// „Meine Belastung heute“ wie unter „Heute“ (Ampel aus den Tageswerten und der Form).
  DailyStrain _strain(CalendarDay today, {required List<FormPoint> formPoints}) {
    final settings = ref.read(coachSettingsProvider);
    final endurance = ref.read(enduranceControllerProvider).plan;
    final days = [..._days]..sort((a, b) => b.day.compareTo(a.day));
    final state = RecoveryEvaluator.today(
      days: settings.morningChecks.applyTo(days, today: today),
      form: formPoints,
      today: today,
    );
    final strengthRecorded = _activities.any(
      (activity) => activity.day == today && activity.sport == ActivitySport.strength,
    );
    final gymMinutes = strengthRecorded
        ? 0.0
        : _gym
              .where((record) => record.session.day == today && record.session.end != null)
              .fold<double>(0, (sum, record) => sum + record.session.end!.difference(record.session.start).inMinutes);
    return DailyStrainRules.compute(
      activities: _activities,
      plannedToday: settings.profile.mode == ProfileMode.personal
          ? settings.schedule(today).slots(Weekday.values[today.weekdayIndex])
          : _seasonSlots(today, state),
      enduranceToday: endurance?.slotsOn(today) ?? const [],
      recovery: state.isKnown ? state.recommendation : null,
      today: today,
      gymMinutesToday: gymMinutes,
      thresholds: EnduranceController.thresholdsFor(endurance, settings),
      // Strain wie bei WHOOP: WHOOP-Wert bzw. Puls über den ganzen Tag (heutige Tageswerte).
      todayMetrics: _days.where((metrics) => metrics.day == today).firstOrNull,
      // HFmax nach der gemeinsamen Regel (wie Herzfrequenz-Seite und Live-Puls).
      maxHeartRate: HeartRateStrain.maxHeartRate(
        overrides: settings.heartRate,
        activities: _activities,
        watchZonesJSON: _watchZones,
        today: today,
        age: settings.nutrition.knownAge(ref.read(appModelProvider).sync.profile, on: today),
      ),
    );
  }

  void _open(Widget Function(BuildContext context) builder) =>
      unawaited(Navigator.of(context).push(MaterialPageRoute<void>(builder: builder)));

  @override
  Widget build(BuildContext context) => LargeTitleScope(child: _page(context));

  Widget _page(BuildContext context) {
    listenPendingRoutes();
    ref.listen(appModelProvider.select((model) => model.lastSync), (_, _) => unawaited(_reload()));
    final settings = ref.watch(coachSettingsProvider);
    final running = ref.watch(gymControllerProvider).active?.title;
    final endurancePlan = ref.watch(enduranceControllerProvider).plan;
    final enduranceSummary = switch (endurancePlan?.slotsOn(CalendarDay.today()).firstOrNull) {
      final slot? => slot.current.isRest ? tr('Ruhetag') : slot.current.type.label,
      null => endurancePlan == null ? null : tr('heute frei'),
    };
    final today = CalendarDay.today();
    final routeStore = ref.watch(routeStoreProvider);
    final recording = ref.watch(recordProvider.select((record) => record.isRunning));
    final routeToday = routeStore.plannedOn(today).firstOrNull;
    final controller = _controller;
    final gym = [for (final record in _gym) GymItem.fromSession(record.session)];
    final weekMinutes = TrainingTrends.weeklyMinutes(
      activities: _activities,
      gym: gym,
      today: today,
      weeks: 1,
    ).fold<int>(0, (sum, entry) => sum + entry.minutes);
    final sleep = SleepCoach.report(days: _days, settings: settings.sleep, goal: settings.profile.goal, today: today);
    final showsBattery = WatchValues.recent(_days, today: today).bodyBattery;
    final form = FitnessForm.seriesUntil(_activities, gym: gym, today: today);
    final report = WeeklyReport.lastWeek(
      activities: _activities,
      days: _days,
      gymDays: [for (final record in _gym) record.session.day],
      gym: gym,
      today: today,
    );
    final recovery = controller.recovery.firstOrNull;
    final gearDue = dueGear(settings.gear, _activities).length;
    final season = settings.season;
    final estimate = RaceEstimate(config: season, tests: settings.tests, today: today);
    return Scaffold(
      appBar: AppBar(title: CollapsingTitle(child: Text(widget.section.title))),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          padding: const EdgeInsets.only(bottom: 32),
          children: [
            LargeTitleHeader(widget.section.title),
            if (_isPlan) DailyStrainCard(strain: _strain(today, formPoints: form)),
            if (!_isPlan)
              WeekMinutesChart(
                minutes: TrainingTrends.weeklyMinutes(activities: _activities, gym: gym, today: today, weeks: 8),
                today: today,
                onTap: () => _open((_) => TrendsScreen(activities: _activities, gym: gym)),
              ),
            if (_isPlan) ...[
              StartSection(
                children: [
                  if (settings.profile.trains(TrainingSport.strength))
                    StartSurface(
                      title: tr('Gym'),
                      symbol: 'dumbbell.fill',
                      color: AppColors.of(context).good,
                      status: running == null ? tr('Einheit starten') : tr('läuft'),
                      description: running ?? tr('Pläne, Übungen, Auswertung'),
                      onTap: () => _open((_) => const GymScreen()),
                    ),
                  if (settings.profile.mode == ProfileMode.season || settings.profile.trains(TrainingSport.bike))
                    StartSurface(
                      title: AppTerms.indoor,
                      symbol: 'bicycle',
                      color: AppPalette.cyan,
                      description: AppTerms.pick(
                        tr('Smart-Trainer, Click, ERG und FTP-Test'),
                        tr('Strecken und Workouts auf dem Smart-Trainer'),
                      ),
                      onTap: () => _open((_) => const IndoorScreen()),
                    ),
                  StartSurface(
                    title: tr('Aufzeichnen'),
                    symbol: 'location.fill',
                    color: AppPalette.deepOrange,
                    status: recording ? tr('läuft') : null,
                    description: tr('Laufen und Radfahren mit GPS'),
                    onTap: () => RecordScreen.open(context, ref),
                  ),
                ],
              ),
              FormSection(
                header: tr('Planen'),
                children: [
                  areaTile(
                    context,
                    title: tr('Woche'),
                    symbol: 'calendar',
                    color: AppColors.of(context).caution,
                    caption: settings.profile.mode == ProfileMode.season
                        ? tr('Saisonplan und Woche')
                        : tr('Einheiten ansehen und verschieben'),
                    onTap: () => _open(
                      (_) => settings.profile.mode == ProfileMode.season ? const PlanScreen() : const MyWeekScreen(),
                    ),
                  ),
                  if (settings.profile.mode != ProfileMode.season || endurancePlan != null)
                    areaTile(
                      context,
                      title: tr('Ausdauerplan'),
                      symbol: 'figure.run',
                      color: AppPalette.deepOrange,
                      value: enduranceSummary,
                      caption: switch (endurancePlan) {
                        _? => AppTerms.pick(
                          tr('Laufen, Rad/Zwift, Schwimmen – passt sich an'),
                          tr('Laufen, Rad, Schwimmen – passt sich an'),
                        ),
                        null => tr('Noch keiner – auf ein Rennen hin erstellen'),
                      },
                      onTap: () => _open((_) => const EnduranceScreen()),
                    ),
                  areaTile(
                    context,
                    title: tr('Routen'),
                    symbol: 'point.topleft.down.to.point.bottomright.curvepath',
                    color: AppPalette.teal,
                    value: routeToday == null ? null : RouteFormat.distance(routeToday.stats.distanceMeters),
                    caption: routeToday == null
                        ? (routeStore.settings.explorationEnabled
                              ? (ref.watch(mapServicesProvider).route
                                    ? tr('{0} Gebiete · Routen planen', [routeStore.exploration.territories.length])
                                    : tr('{0} Gebiete', [routeStore.exploration.territories.length]))
                              : tr('Laufen & Rad'))
                        : tr('Route heute'),
                    onTap: () => _open((_) => const RoutesScreen()),
                  ),
                ],
              ),
              FormSection(
                header: tr('Mehr'),
                children: [
                  areaTile(
                    context,
                    title: tr('Gesundheit'),
                    symbol: 'heart.text.square.fill',
                    color: AppPalette.pink,
                    caption: switch (BodyBatteryAnalysis.summary(days: _days, today: today).current) {
                      final current? => tr('{0} {1} · Morgenbericht', [AppTerms.bodyBattery, current.toInt()]),
                      null when showsBattery => tr('Morgenbericht, {0}, Schlaf', [AppTerms.bodyBattery]),
                      null => tr('Morgenbericht und Schlaf'),
                    },
                    onTap: () => _open((_) => const HealthScreen()),
                  ),
                  areaTile(
                    context,
                    title: tr('Verpflegung'),
                    symbol: 'fork.knife',
                    color: AppColors.of(context).caution,
                    caption: tr('Rund ums Training'),
                    onTap: () => _open((_) => const FuelPlannerScreen()),
                  ),
                ],
              ),
            ] else
              _HubGrid(
                children: [
                  _HubRow(
                    title: tr('Gesundheit'),
                    symbol: 'heart.text.square.fill',
                    color: AppPalette.pink,
                    value: switch (BodyBatteryAnalysis.summary(days: _days, today: today).current) {
                      final current? => '${AppTerms.pick('BB ', '')}${current.toInt()}',
                      null => '',
                    },
                    caption: showsBattery ? tr('{0} jetzt', [AppTerms.bodyBattery]) : tr('Morgenbericht und Schlaf'),
                    onTap: () => _open((_) => const HealthScreen()),
                  ),
                  _HubRow(
                    title: tr('Erholung'),
                    symbol: 'bed.double.fill',
                    color: AppPalette.indigo,
                    value: recovery == null
                        ? '–'
                        : formatNumber(recovery.trend.latest?.value, unit: recovery.unit, digits: recovery.digits),
                    caption: tr('HRV, Ruhepuls, Schlaf'),
                    onTap: () => _open((_) => RecoveryScreen(controller: controller, onRefresh: _refresh)),
                  ),
                  _HubRow(
                    title: tr('Herzfrequenz'),
                    symbol: 'heart.fill',
                    color: AppColors.of(context).alert,
                    value: controller.zones?.run.lactateThreshold == null
                        ? '–'
                        : tr('{0} bpm', [controller.zones!.run.lactateThreshold]),
                    caption: tr('Schwelle Laufen'),
                    onTap: () => _open((_) => HeartRateScreen(report: controller.zones)),
                  ),
                  _HubRow(
                    title: tr('Trends'),
                    symbol: 'chart.bar.xaxis',
                    color: AppPalette.purple,
                    value: tr('{0} min', [weekMinutes]),
                    caption: tr('diese Woche'),
                    onTap: () => _open((_) => TrendsScreen(activities: _activities, gym: gym)),
                  ),
                  _HubRow(
                    title: tr('Schlaf-Coach'),
                    symbol: 'moon.stars.fill',
                    color: AppPalette.indigo,
                    value: sleep == null ? '–' : tr('{0} Uhr', [SleepCoach.clock(sleep.bedtimeMinutes)]),
                    caption: tr('Schlafenszeit heute'),
                    onTap: () => _open((_) => const SleepCoachScreen()),
                  ),
                  _HubRow(
                    title: tr('Fitness & Form'),
                    symbol: 'chart.line.uptrend.xyaxis',
                    color: AppColors.of(context).info,
                    value: switch (FitnessForm.zone(form)) {
                      final zone? => FitnessForm.isMostlyEstimated(form) ? zone.estimatedLabel : zone.label,
                      null => '–',
                    },
                    caption: form.isEmpty || FitnessForm.isReliable(form)
                        ? tr('Fitness, Ermüdung, Form')
                        : tr('Einordnung ab {0} Tagen', [FitnessForm.warmUpDays]),
                    onTap: () => _open((_) => FitnessFormScreen(points: form)),
                  ),
                  _HubRow(
                    title: tr('Schuhe & Räder'),
                    symbol: 'shoe',
                    color: AppPalette.brown,
                    value: switch (gearDue) {
                      0 => '',
                      1 => tr('1 Wechsel fällig'),
                      _ => tr('{0} Wechsel fällig', [gearDue]),
                    },
                    valueColor: AppColors.of(context).caution,
                    caption: tr('Kilometer je Schuh, Rad und Teil'),
                    onTap: () => _open((_) => const GearScreen()),
                  ),
                  if (settings.profile.mode == ProfileMode.season || settings.profile.trains(TrainingSport.bike))
                    _HubRow(
                      title: tr('Leistungskurve'),
                      symbol: 'bolt.heart',
                      color: AppPalette.cyan,
                      value: '',
                      caption: tr('Beste Watt über 5 s bis 60 min'),
                      onTap: () => _open((_) => const PowerCurveScreen()),
                    ),
                  _HubRow(
                    title: tr('Wochenbericht'),
                    symbol: 'doc.text.magnifyingglass',
                    color: AppPalette.teal,
                    value: tr('{0} Einheiten', [report.week.sessions]),
                    caption: tr('letzte Woche'),
                    onTap: () => _open((_) => WeeklyReportScreen(report: report)),
                  ),
                  _HubRow(
                    title: tr('Rückblick'),
                    symbol: 'calendar',
                    color: AppPalette.purple,
                    value: '',
                    caption: tr('Dein Monat, dein Jahr'),
                    onTap: () => _open((_) => const PeriodReviewScreen()),
                  ),
                  _HubRow(
                    title: tr('Gewohnheiten'),
                    symbol: 'list.bullet.rectangle',
                    color: AppPalette.indigo,
                    value: '',
                    caption: tr('Was deiner Erholung guttut'),
                    onTap: () => _open((_) => const HabitsScreen()),
                  ),
                ],
              ),
            if (settings.profile.mode == ProfileMode.season) ...[
              if (!_isPlan)
                _HubGrid(
                  header: tr('Disziplinen'),
                  children: [
                    _HubRow(
                      title: tr('Schwimmen'),
                      symbol: 'figure.pool.swim',
                      color: AppColors.of(context).info,
                      value: '${PlanTokens.mmss(season.cssSecondsPer100m)} /100 m',
                      caption: 'CSS',
                      onTap: () => _open((_) => SwimScreen(controller: controller)),
                    ),
                    _HubRow(
                      title: tr('Rad'),
                      symbol: 'figure.outdoor.cycle',
                      color: AppColors.of(context).caution,
                      value: '${season.ftpWatts} W',
                      caption: 'FTP',
                      onTap: () => _open((_) => BikeScreen(controller: controller)),
                    ),
                    _HubRow(
                      title: tr('Laufen'),
                      symbol: 'figure.run',
                      color: AppColors.of(context).good,
                      value: Units.text('${PlanTokens.mmss(season.thresholdPaceSecondsPerKm)} /km'),
                      caption: tr('Schwelle'),
                      onTap: () => _open((_) => RunScreen(controller: controller)),
                    ),
                  ],
                ),
              // Saisonziele gehören zum Plan (Roast F-4: unter „Saison“ zusammengefasst).
              if (_isPlan)
                _HubGrid(
                  header: tr('Saison'),
                  children: [
                    _HubRow(
                      // Wie die übrigen Rennen die Tage bis zum Start groß (Rückmeldung vom 22.12.2026), Zielzeit klein.
                      title: tr('Almere · ca. {0} h', [RaceEstimate.hoursMinutes(estimate.totalMinutes)]),
                      symbol: 'flag.checkered',
                      color: AppPalette.teal,
                      value: tr('{0} Tage', [math.max(today.daysUntil(season.mainRaceDate), 0)]),
                      caption: tr('geschätzte Zielzeit'),
                      onTap: () => _open((_) => const AlmereScreen()),
                    ),
                    _HubRow(
                      title: tr('Marathon'),
                      symbol: 'medal.fill',
                      color: AppPalette.pink,
                      value: tr('{0} Tage', [math.max(today.daysUntil(season.marathonDate), 0)]),
                      caption: GermanFormat.date(season.marathonDate),
                      onTap: () => _open((_) => const MarathonScreen()),
                    ),
                    // Eigene Wettkämpfe (Ich › Wettkämpfe) gleich daneben.
                    ..._raceRows(settings.profile, today),
                  ],
                ),
            ] else if (!_isPlan)
              _HubGrid(
                header: tr('Meine Sportarten'),
                children: [
                  for (final sport in settings.profile.sports)
                    if (sport == TrainingSport.run || sport == TrainingSport.bike || sport == TrainingSport.swim)
                      _HubRow(
                        title: sport.shortLabel,
                        symbol: switch (sport) {
                          TrainingSport.run => 'figure.run',
                          TrainingSport.bike => 'figure.outdoor.cycle',
                          _ => 'figure.pool.swim',
                        },
                        color: sport.color,
                        value: formatNumber(
                          controller.weeks.lastOrNull?.volume.kilometers[sport.garminSport] ?? 0,
                          unit: 'km',
                          digits: 1,
                        ),
                        caption: tr('diese Woche'),
                        onTap: () => _open((_) => PersonalSportScreen(sport: sport, controller: controller)),
                      ),
                ],
              ),
            if (_isPlan && settings.profile.mode != ProfileMode.season && settings.profile.races.isNotEmpty)
              if (_raceRows(settings.profile, today) case final rows when rows.isNotEmpty)
                _HubGrid(header: tr('Wettkämpfe'), children: rows),
          ],
        ),
      ),
    );
  }

  /// Kommende eigene Wettkämpfe als Kacheln (höchstens vier): Tage bis zum Start, Datum und Priorität.
  List<_HubRow> _raceRows(UserProfile profile, CalendarDay today) => [
    for (final race in Races.upcoming(profile.races, today: today).take(4))
      _HubRow(
        title: race.name,
        symbol: race.event.isTriathlon ? 'flag.checkered' : race.event.primary.symbol,
        color: switch (race.priority) {
          RacePriority.a => AppPalette.teal,
          RacePriority.b => AppPalette.pink,
          RacePriority.c => AppPalette.indigo,
        },
        value: tr('{0} Tage', [today.daysUntil(race.day)]),
        caption: '${GermanFormat.date(race.day)} · ${race.priority.short}',
        onTap: () => _open((_) => RaceEditScreen(race: race)),
      ),
  ];
}

typedef _HubSizes = ({double headline, double subline, TextScaler headlineScaler, TextScaler sublineScaler});

/// Kachel der Übersicht: Symbol, Kernwert groß, Bereich klein; Details erst beim Antippen.
class _HubRow extends StatelessWidget {
  const _HubRow({
    required this.title,
    required this.symbol,
    required this.color,
    required this.value,
    required this.caption,
    required this.onTap,
    this.valueColor,
    this.sizes,
  });

  final String title;
  final String symbol;
  final Color color;
  final String value;
  final Color? valueColor;
  final String caption;
  final VoidCallback onTap;

  final _HubSizes? sizes;

  static const padding = EdgeInsets.fromLTRB(12, 12, 12, 10);

  /// Der Bereich steht groß, darunter der Kernwert und was er bedeutet; ohne Kernwert nur die Erklärung.
  bool get _plain => value.isEmpty || value == '–';
  String get headline => title;
  String get subline => _plain ? caption : '$value\n$caption';

  static TextStyle? headlineStyle(BuildContext context) =>
      Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700);

  static TextStyle valueStyle(BuildContext context) =>
      AppText.callout(context).copyWith(fontWeight: FontWeight.w600, color: Theme.of(context).colorScheme.onSurface);

  static TextStyle sublineStyle(BuildContext context) =>
      AppText.caption(context).copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);

  _HubRow _sized(_HubSizes sizes) => _HubRow(
    title: title,
    symbol: symbol,
    color: color,
    value: value,
    caption: caption,
    onTap: onTap,
    valueColor: valueColor,
    sizes: sizes,
  );

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: '$title: $value, $caption',
    excludeSemantics: true,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: padding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 6,
          children: [
            Row(
              children: [
                SportIcon(symbol: symbol, color: color, size: 26),
                const Spacer(),
                const DisclosureChevron(),
              ],
            ),
            ConstrainedBox(
              constraints: BoxConstraints(minHeight: sizes?.headline ?? 0),
              child: Text(
                headline,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textScaler: sizes?.headlineScaler,
                style: headlineStyle(context),
              ),
            ),
            ConstrainedBox(
              constraints: BoxConstraints(minHeight: sizes?.subline ?? 0),
              child: Text.rich(
                TextSpan(
                  children: [
                    if (!_plain)
                      TextSpan(
                        text: '$value\n',
                        style: valueStyle(context).copyWith(color: valueColor),
                      ),
                    TextSpan(text: caption),
                  ],
                ),
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                textScaler: sizes?.sublineScaler,
                style: sublineStyle(context),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Kacheln in zwei Spalten (drei ab Tablet-Breite) statt einer Liste mit Erklärtexten. Alle Kacheln eines Rasters
/// sind gleich groß: Kernwert und Bereich reservieren so viele Zeilen wie der längste Text im Raster braucht.
class _HubGrid extends StatelessWidget {
  const _HubGrid({this.header, required this.children});

  final String? header;
  final List<_HubRow> children;

  /// Höhe eines Kacheltextes bei der gegebenen Breite (höchstens zwei Zeilen wie in der Kachel).
  static double _textHeight(BuildContext context, String text, TextStyle? style, TextScaler scaler, double width) {
    final defaults = DefaultTextStyle.of(context);
    final painter = TextPainter(
      text: TextSpan(text: text, style: defaults.style.merge(style)),
      textDirection: Directionality.of(context),
      textScaler: scaler,
      maxLines: 2,
      ellipsis: tr('…'),
      locale: Localizations.maybeLocaleOf(context),
      textHeightBehavior: defaults.textHeightBehavior ?? DefaultTextHeightBehavior.maybeOf(context),
    )..layout(maxWidth: width);
    final height = painter.height;
    painter.dispose();
    return height;
  }

  @override
  Widget build(BuildContext context) {
    if (children.isEmpty) return const SizedBox.shrink();
    final muted = Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (header case final header?)
            Padding(
              padding: const EdgeInsets.only(left: 16, right: 16, bottom: 7),
              child: Text(header.toUpperCase(), style: muted),
            ),
          LayoutBuilder(
            builder: (context, constraints) {
              final columns = (constraints.maxWidth >= 600 ? 3 : 2) - (hasLargeText(context) ? 1 : 0);
              const gap = 10.0;
              final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
              final textWidth = math.max(width - _HubRow.padding.horizontal, 1.0);
              final headlineStyle = _HubRow.headlineStyle(context);
              final sublineStyle = _HubRow.sublineStyle(context);
              final headlineScaler = WholeWordsText.scalerForAll(context, [
                for (final child in children) (child.headline, headlineStyle),
              ], textWidth);
              final sublineScaler = WholeWordsText.scalerForAll(context, [
                for (final child in children) ...[
                  (child.value, _HubRow.valueStyle(context)),
                  (child.caption, sublineStyle),
                ],
              ], textWidth);
              double tallest(Iterable<String> texts, TextStyle? style, TextScaler scaler) =>
                  texts.map((text) => _textHeight(context, text, style, scaler, textWidth)).reduce(math.max);
              final sizes = (
                headline: tallest(children.map((child) => child.headline), headlineStyle, headlineScaler),
                subline: tallest(children.map((child) => child.subline), sublineStyle, sublineScaler),
                headlineScaler: headlineScaler,
                sublineScaler: sublineScaler,
              );
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  for (final child in children)
                    SizedBox(
                      width: width,
                      child: Card(margin: EdgeInsets.zero, clipBehavior: Clip.antiAlias, child: child._sized(sizes)),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
