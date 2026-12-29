import 'package:coach_core/coach_core.dart';
import 'package:collection/collection.dart';

import '../../data/repositories/gym_repository.dart';
import '../../data/repositories/meal_repository.dart';
import '../../data/repositories/metrics_repository.dart';
import '../../data/settings/coach_settings.dart';
import '../../data/settings/settings_store.dart';
import '../../features/gym/gym_controller.dart';
import '../../features/health/morning_report_views.dart';
import '../../features/nutrition/nutrition_controller.dart';
import '../../features/today/today_controller.dart';
import '../activities/live_activities.dart';
import 'widget_store.dart';

/// Homescreen-Widgets: schreibt den Stand der App in den gemeinsamen Speicher und übernimmt Wasser, das im Widget
/// getippt wurde. Ohne gemeinsamen Speicher passiert nichts – die App bleibt unberührt (Port von `WidgetPublisher`).
final class WidgetPublisher {
  WidgetPublisher({
    required this.store,
    required this.settings,
    required this.settingsStore,
    required this.metrics,
    required this.activities,
    required this.gymSessions,
    required this.meals,
    required this.gym,
    required this.garminProfile,
    required this.schedule,
    this.watchZones,
    this.endurancePlan,
    this.liveActivities,
    this.rideShown,
    this.isDemo = false,
  });

  final WidgetStore store;
  final CoachSettings settings;
  final SettingsStore settingsStore;
  final MetricsRepository metrics;
  final ActivityRepository activities;
  final GymRepository gymSessions;
  final MealRepository meals;
  final GymController gym;
  final GarminProfile? Function() garminProfile;
  final SeasonSchedule? schedule;

  /// Zonen der Uhr (Garmin `heartRateZones`) für die maximale Herzfrequenz der Belastung; `null` ohne Garmin.
  final Future<JsonValue?> Function()? watchZones;

  /// Adaptiver Ausdauerplan (Geplantes und Schwellen für die Belastung); `null` ohne Plan.
  final EndurancePlan? Function()? endurancePlan;

  /// Live-Aktivität „Mahlzeiten heute“ (iOS); `null` ohne Plattformteil.
  final LiveActivityHost? liveActivities;

  /// Die Fahrt in AIronQuads steht auf dem Sperrbildschirm – sie hat wie die Einheit Vorrang.
  final bool Function()? rideShown;
  final bool isDemo;

  /// Schalter in den Einstellungen (Ernährung); aus, solange ihn niemand einschaltet.
  bool get mealsActivityEnabled => settingsStore.boolValue(SettingsKeys.mealsLiveActivity);

  /// Erinnerung an die nächste Mahlzeit auf dem Sperrbildschirm statt als Mitteilung.
  bool get mealsRemindOnLockScreen => mealsActivityEnabled && settingsStore.boolValue(SettingsKeys.mealsLiveReminders);

  /// Die Live-Aktivität der Einheit läuft (eingeschaltet, mindestens ein Satz gemacht) – sie hat dann Vorrang.
  bool workoutActivityShown({DateTime? now}) => settings.gym.liveActivity && gym.liveState(now: now) != null;

  /// „Mahlzeiten heute“ zeigen? Nicht während einer laufenden Einheit oder Fahrt (`LockScreenActivities`).
  bool showsMealsActivity({DateTime? now}) => LockScreenActivities.showsMeals(
    mealsEnabled: mealsActivityEnabled,
    workoutShown: workoutActivityShown(now: now) || (rideShown?.call() ?? false),
  );

  /// Wasser aus dem Widget als Einträge speichern (beim Öffnen, vor dem Neuberechnen).
  ///
  /// Nacheinander, auch wenn Start und Rückkehr zusammenfallen, und mit der Kennung des Eintrags als Kennung der
  /// Mahlzeit: So zählt ein Glas auch dann nur einmal, wenn die App zwischen Speichern und Leeren endet.
  Future<int> takeQueuedActions({DateTime? now}) {
    final run = _taking.then((_) => _takeQueuedActions(now: now));
    _taking = run.then((_) {}, onError: (Object _) {});
    return run;
  }

  Future<void> _taking = Future.value();

  Future<int> _takeQueuedActions({DateTime? now}) async {
    if (isDemo || !await store.isAvailable) return 0;
    final current = now ?? DateTime.now();
    final today = CalendarDay.fromDate(current);
    final queue = await store.loadQueue();
    final pending = queue.pending(today);
    for (final entry in pending) {
      await meals.save(
        StoredMeal(
          id: entry.id,
          day: entry.day,
          createdAt: entry.at,
          category: NutritionController.category(entry.at.toLocal()),
          title: 'Wasser',
          items: [MealItem.water(milliliters: entry.waterMilliliters)],
        ),
      );
    }
    // Auch verfallene Einträge entfernen, damit die Datei nicht wächst.
    final oldest = today.adding(-WidgetActionQueue.maxAgeDays);
    await store.removeFromQueue({
      for (final entry in pending) entry.id,
      for (final entry in queue.entries)
        if (entry.day < oldest) entry.id,
    });
    return pending.length;
  }

  /// Stand schreiben und die Widgets neu laden. Günstig: rechnet dieselben Regeln wie die Reiter, ohne KI.
  Future<void> publish({DateTime? now}) => _publish(now: now, onlyIfChanged: false);

  Future<bool> publishIfChanged({DateTime? now}) => _publish(now: now, onlyIfChanged: true);

  Future<bool> _publish({required DateTime? now, required bool onlyIfChanged}) async {
    if (isDemo || !settings.isReady) return false;
    final current = now ?? DateTime.now();
    final available = await store.isAvailable;
    // Die Live-Aktivität „Mahlzeiten heute“ braucht keinen gemeinsamen Ordner. Während einer Einheit tritt sie zurück
    // und kommt mit dem nächsten Stand nach der Einheit wieder.
    final showsMeals = showsMealsActivity(now: current);
    if (!available && !showsMeals) {
      await liveActivities?.updateMeals(null, now: current);
      return false;
    }
    final value = await snapshot(now: current);
    final reloads = available && !(onlyIfChanged && await store.hasSameContent(value));
    if (reloads) {
      await store.save(value);
      await store.reloadWidgets();
    }
    await liveActivities?.updateMeals(
      showsMeals
          ? MealsLiveState.fromSnapshot(
              value,
              now: current,
              reminders: mealsRemindOnLockScreen ? settings.reminders.meals : null,
            )
          : null,
      now: current,
    );
    return reloads;
  }

  Future<WidgetSnapshot> snapshot({DateTime? now}) async {
    final current = now ?? DateTime.now();
    final today = CalendarDay.fromDate(current);
    final since = today.adding(-120);
    final results = await (
      metrics.range(from: since, to: today),
      // Ein Jahr: die maximale Herzfrequenz der Belastung wertet wie im Reiter die letzten 12 Monate aus.
      activities.range(from: today.adding(-365), to: today),
      gymSessions.sessions(),
      meals.range(from: since, to: today),
      watchZones?.call() ?? Future<JsonValue?>.value(),
    ).wait;
    final days = results.$1;
    final yearActivities = results.$2;
    final recentActivities = [
      for (final activity in yearActivities)
        if (activity.day == null || activity.day! >= since) activity,
    ];
    final sessions = [...results.$3]..sort((a, b) => b.start.compareTo(a.start));
    final recentMeals = results.$4;
    final todayMeals = [
      for (final meal in recentMeals)
        if (meal.day == today) meal,
    ]..sort((a, b) => a.createdAt.compareTo(b.createdAt));

    // Heute: dieselbe Rechnung wie im Reiter (laufende Einheit mit Satz zählt mit).
    final active = gym.active;
    final running = active != null && gym.sessionState(now: current).countsAsTrained;
    final gymDays = [for (final session in sessions) session.day, if (running) active.day];
    final gymItems = [for (final session in sessions) GymItem.fromSession(session)];
    final controller = TodayController(store: settingsStore, schedule: schedule)
      ..update(
        days: days,
        activities: yearActivities,
        settings: settings,
        gymDays: gymDays,
        gym: gymItems,
        // Wie im Reiter: Einheiten des Ausdauerplans gehören dazu.
        enduranceToday: endurancePlan?.call()?.slotsOn(today) ?? const [],
        now: current,
      );
    final todaySnapshot = controller.snapshot;
    final focus = todaySnapshot?.focus;
    controller.dispose();
    MorningReport morningReport({required bool usesMorningCheck}) => MorningReportBuilder.make(
      settings: settings,
      days: days,
      activities: yearActivities,
      gym: gymItems,
      focus: focus,
      now: current,
      usesMorningCheck: usesMorningCheck,
    );
    final report = morningReport(usesMorningCheck: true);
    final measuredReport = settings.morningChecks.on(today) == null ? null : morningReport(usesMorningCheck: false);

    final todayPart = WidgetToday(
      level: focus?.level ?? report.level,
      headline: focus?.headline ?? report.headline,
      sessions: _sessions(focus?.items ?? const []),
      week: focus?.progress.text,
      weekFraction: focus?.progress.fraction,
    );

    // Ernährung: Ziele wie im Reiter, Summen ohne Schätzung.
    final targets = DayTargets.forDay(
      today,
      activities: recentActivities,
      settings: settings,
      profile: garminProfile(),
      hasGarminData: days.isNotEmpty,
      recovery: focus?.level ?? report.level,
    );
    final food = [
      for (final meal in todayMeals)
        if (!meal.isWater) meal,
    ];
    final totals = NutritionSummary.totals([for (final meal in food) ...meal.items]);
    // Flüssigkeit aus Getränken und Lebensmitteln wie in der Übersicht der App.
    final water = Hydration.total([for (final meal in todayMeals) ...meal.items]).total;
    final mealKilocalories = <MealCategory, double>{};
    for (final meal in food) {
      final slot = MealSplit.slot(meal.category);
      mealKilocalories[slot] =
          (mealKilocalories[slot] ?? 0) + (NutritionSummary.totals(meal.items)[Nutrient.kcal] ?? 0);
    }
    final last = food.lastOrNull;
    final nutrition = WidgetSnapshot.nutritionFrom(
      targets: targets.values,
      totals: totals,
      water: water,
      lastMeal: last == null
          ? null
          : WidgetLastMeal(
              title: last.title,
              at: last.createdAt,
              kcal: NutritionSummary.totals(last.items)[Nutrient.kcal] ?? 0,
            ),
      mealKilocalories: mealKilocalories,
    );

    // Gym nur mit Krafttraining im Profil.
    WidgetGym? gymPart;
    if (settings.profile.trains(TrainingSport.strength)) {
      final monday = today.adding(-today.weekdayIndex);
      // Wie im Plan: App-Einheiten und Krafttraining von der Uhr, je Tag einmal.
      final watchDays = [
        for (final activity in recentActivities)
          if (activity.sport == ActivitySport.strength) ?activity.day,
      ];
      final weekDone = {
        for (final day in [...gymDays, ...watchDays])
          if (day >= monday && day <= today) day,
      }.length;
      final personal = settings.profile.mode == ProfileMode.personal;
      final planned = personal ? settings.schedule(today).count(TrainingSport.strength) : null;
      final openStrength = (focus?.items ?? const <TodayFocusItem>[])
          .where((item) => item.sport == TrainingSport.strength && item.status != SessionStatus.done)
          .firstOrNull;
      final routine = personal ? RoutineRotation.next(routines: settings.gym.routines, sessions: sessions) : null;
      final lastSession = sessions.firstOrNull;
      gymPart = WidgetGym(
        next: (routine?.name ?? gym.todayWorkout?.name ?? openStrength?.title) == null
            ? null
            : tr((routine?.name ?? gym.todayWorkout?.name ?? openStrength?.title)!),
        nextDetail: routine == null
            ? openStrength?.target
            : tr('{0} Übungen · ca. {1} min', [routine.items.length, RoutineRotation.estimatedMinutes(routine)]),
        running: running,
        runningTitle: running ? active.title : null,
        last: lastSession == null
            ? null
            : WidgetLastSession(
                title: lastSession.title,
                day: lastSession.day,
                sets: lastSession.doneSetCount,
                volumeKg: lastSession.volumeKg,
              ),
        weekDone: weekDone,
        weekPlanned: planned != null && planned > 0 ? planned : null,
        nextIsForDay: routine == null ? true : null,
      );
    }

    // Erholung und Belastung wie die Ringe auf „Heute“.
    WidgetVitals? vitals;
    if (todaySnapshot != null) {
      final strain = TodayController.strain(
        snapshot: todaySnapshot,
        settings: settings,
        // Ein Jahr wie im Reiter: HFmax nach der gemeinsamen Regel (Messwerte, Zonen der Uhr, Alter).
        activities: yearActivities,
        days: days,
        gym: sessions,
        endurance: endurancePlan?.call(),
        watchZones: results.$5,
        age: settings.nutrition.knownAge(garminProfile(), on: today),
      );
      final metrics = todaySnapshot.metrics;
      final todayMetrics = days.where((item) => item.day == today).firstOrNull;
      // Fitnessalter misst die Uhr nur gelegentlich: der jüngste Wert der letzten 120 Tage.
      final fitnessAge = days
          .where((item) => item.fitnessAge != null)
          .sorted((a, b) => b.day.compareTo(a.day))
          .firstOrNull
          ?.fitnessAge;
      vitals = WidgetVitals.from(
        recovery: TodayKpis.recovery(metrics, todaySnapshot.recovery?.level, isReported: todaySnapshot.isReported),
        strain: TodayKpis.strain(strain),
        sleep: TodayKpis.sleep(metrics, targetHours: settings.sleep.targetHours),
        hrv: todaySnapshot.measured?.hrvLastNightAverage,
        // Garmin liefert teils nur Gesamt- und Grundumsatz: Aktivkalorien = Gesamt − Grundumsatz.
        activeKilocalories:
            todayMetrics?.activeKilocalories ??
            switch ((todayMetrics?.totalKilocalories, todayMetrics?.restingKilocalories)) {
              (final total?, final resting?) when total >= resting => total - resting,
              _ => null,
            },
        fitnessAge: fitnessAge,
        age: garminProfile()?.ageOn(today),
        steps: todayMetrics?.steps,
        stress: todayMetrics?.stressAverage,
        averageHeartRate: todayMetrics?.heartRateCurve?.map((sample) => sample.bpm).average,
      );
    }

    final battery = BodyBatteryAnalysis.summary(days: days, today: today).current;
    final result = WidgetSnapshot(
      createdAt: current,
      day: today,
      today: todayPart,
      nutrition: nutrition,
      gym: gymPart,
      health: WidgetSnapshot.healthFrom(report, bodyBattery: battery, fallback: measuredReport),
      vitals: vitals,
      upcoming: _upcoming(today, activities: recentActivities, gymDays: gymDays, hasGarminData: days.isNotEmpty),
      races: WidgetRace.upcoming(profile: settings.profile, season: settings.season, today: today),
      waterInFluidOunces: Units.isImperial ? true : null,
    );
    // Mahlzeiten-Anzeigen: nur Tage mit eingetragenem Essen (Wasser allein zählt nicht), lückenlos.
    final foodDays = {
      for (final meal in recentMeals)
        if (!meal.isWater) meal.day,
    };
    final foodStreak = DailyStreak.compute(activeDays: foodDays, today: today, lookback: 120, jokers: 0);
    result.mealStreak = WidgetStreak(days: foodStreak.current, activeToday: foodStreak.activeToday);
    // Serie wie auf „Heute“: Tage mit Training oder Mahlzeit, ein Joker je Woche.
    final activeDays = {
      for (final activity in recentActivities) ?activity.day,
      ...gymDays,
      for (final meal in recentMeals) meal.day,
    };
    final streak = DailyStreak.compute(activeDays: activeDays, today: today, lookback: 120);
    result.streak = WidgetStreak(days: streak.current, activeToday: streak.activeToday);
    return result;
  }

  static List<WidgetSession> _sessions(List<TodayFocusItem> items) => [
    for (final item in items)
      if (item.sport case final sport?)
        WidgetSession(
          title: item.title,
          target: item.target,
          done: item.status == SessionStatus.done,
          symbol: sport.symbol,
        ),
  ];

  /// Plan und Tagesziele der nächsten Tage, damit die Widgets nach Mitternacht nicht leer sind. Dieselben Regeln wie
  /// am Tag selbst, ohne Tagesampel (die Nacht davor ist noch unbekannt).
  List<WidgetDay> _upcoming(
    CalendarDay today, {
    required List<GarminActivity> activities,
    required List<CalendarDay> gymDays,
    required bool hasGarminData,
  }) {
    final weeks = <CalendarDay, SessionWeek>{};
    final endurance = endurancePlan?.call();
    return [
      for (var offset = 1; offset <= WidgetDay.count; offset++)
        () {
          final day = today.adding(offset);
          final planned = switch (schedule) {
            _ when settings.profile.mode == ProfileMode.personal => TodayFocus.personalItems(
              weeks[PlanAdjustments.monday(day)] ??= TodayController.sessionWeek(
                settings: settings,
                activities: activities,
                gymDays: gymDays,
                today: today,
                weekOf: day,
              ),
              day,
            ),
            final schedule? => TodayFocus.seasonItems(
              TodayController.todayPlanFor(
                schedule: schedule,
                activities: activities,
                gymDays: gymDays,
                settings: settings,
                today: day,
                recommendation: RecoveryEvaluator.today(days: const [], form: const [], today: day).recommendation,
                hasMetrics: false,
              ),
            ),
            null => const <TodayFocusItem>[],
          };
          final items = TodayFocus.mergeEndurance(
            planned,
            TodayFocus.enduranceItems(endurance?.slotsOn(day) ?? const []),
          );
          final targets = DayTargets.forDay(
            day,
            activities: activities,
            settings: settings,
            profile: garminProfile(),
            hasGarminData: hasGarminData,
          ).values;
          final strength = items.where((item) => item.sport == TrainingSport.strength).firstOrNull;
          return WidgetDay(
            day: day,
            sessions: _sessions(items),
            kcalTarget: targets[Nutrient.kcal],
            proteinTarget: targets[Nutrient.protein],
            carbsTarget: targets[Nutrient.carbs],
            fatTarget: targets[Nutrient.fat],
            waterTarget: targets[Nutrient.water],
            gym: strength?.title,
            gymDetail: strength?.target,
          );
        }(),
    ];
  }
}
