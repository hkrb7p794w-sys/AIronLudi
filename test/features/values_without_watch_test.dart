import 'dart:async';

import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/activities/activity_parts.dart' show ZoneShareBar;
import 'package:aironludi/features/ai/coach_facts.dart';
import 'package:aironludi/features/gym/exercise_history_charts.dart';
import 'package:aironludi/features/health/health_screen.dart';
import 'package:aironludi/features/health/morning_report_views.dart';
import 'package:aironludi/features/training/sleep_coach_screen.dart';
import 'package:aironludi/features/training/training_controller.dart';
import 'package:aironludi/features/training/training_pages.dart';
import 'package:aironludi/features/training/training_screen.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:aironludi/ui/platform_names.dart';
import 'package:aironludi/ui/state_views.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../app_test.dart' show app;

const _estimated = 'Aus Dauer und Intensität deiner Trainings geschätzt.';
const _today = CalendarDay(2026, 11, 29);

GarminActivity _run(CalendarDay day, int id, {double? load}) => GarminActivity(id)
  ..typeKey = 'running'
  ..name = 'Lauf'
  ..startLocal = '${day.iso} 07:00:00'
  ..durationSeconds = 3600
  ..trainingLoad = load;

List<GarminActivity> _runs(CalendarDay today, {required bool measured}) => [
  for (var offset = 0; offset < 60; offset += 2)
    _run(today.adding(-offset), measured ? offset + 1 : -offset - 1, load: measured ? 60 : null),
];

TrainingController _emptyTraining() =>
    TrainingController()
      ..update(days: [], activities: [], profile: null, watchZones: null, overrides: const HeartRateOverrides());

Future<void> _open(
  WidgetTester tester,
  Widget screen, {
  List<DailyMetrics> days = const [],
  List<GarminActivity> activities = const [],
  List<GymSession> gym = const [],
  void Function(ProviderContainer container)? prepare,
}) async {
  tester.view.physicalSize = const Size(1170, 15000);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(await tester.runAsync(() => app(onboarded: true)) as Widget);
  await tester.pumpAndSettle();
  final container = ProviderScope.containerOf(tester.element(find.byType(LiquidTabBar)));
  prepare?.call(container);
  for (final day in days) {
    unawaited(container.read(metricsRepositoryProvider).merge(day));
  }
  unawaited(container.read(activityRepositoryProvider).upsertAll(activities));
  for (final session in gym) {
    unawaited(container.read(gymRepositoryProvider).save(session));
  }
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
  await tester.pump();
  unawaited(
    Navigator.of(tester.element(find.byType(LiquidTabBar))).push(MaterialPageRoute<void>(builder: (_) => screen)),
  );
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
  await tester.pumpAndSettle();
}

Future<void> _pump(WidgetTester tester, Widget screen) async {
  tester.view.physicalSize = const Size(1170, 9000);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(key: UniqueKey(), home: screen));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() => initializeDateFormatting('de_DE'));

  setUp(() {
    healthStoreNameOverride = 'Apple Health';
    addTearDown(() {
      healthStoreNameOverride = null;
      AppTerms.edition = AppEdition.build;
    });
  });

  testWidgets('Fitness & Form nennt eine geschätzte Grundlage, eine gemessene nicht', (tester) async {
    for (final measured in [true, false]) {
      final points = FitnessForm.seriesUntil(
        _runs(_today, measured: measured),
        today: _today,
        gym: const [],
      );
      await _pump(tester, FitnessFormScreen(points: points));
      expect(find.textContaining(_estimated), measured ? findsNothing : findsOneWidget);
      expect(find.text('HEUTE'), findsOneWidget);
    }
  });

  testWidgets('Trends: Rat der Tagesampel nur bei gemessener Belastung', (tester) async {
    final today = CalendarDay.today();
    for (final measured in [true, false]) {
      await _pump(
        tester,
        TrendsScreen(
          activities: _runs(today, measured: measured),
          gym: const [],
        ),
      );
      expect(find.textContaining('rät die Tagesampel'), measured ? findsOneWidget : findsNothing);
      expect(find.textContaining(_estimated), measured ? findsNothing : findsOneWidget);
    }
  });

  for (final edition in AppEdition.values) {
    testWidgets('Leere Zustände nennen die Wege zu Werten (${edition.name})', (tester) async {
      AppTerms.edition = edition;
      Future<void> expectSources(Widget screen, {String action = 'Quelle verbinden'}) async {
        await _open(tester, screen);
        final sources = find.textContaining('Apple Health, wenn deine Uhr dort hineinschreibt');
        expect(sources, findsOneWidget, reason: '$screen');
        final text = tester.widget<Text>(sources).data!;
        for (final way in ['aufzeichnen', 'Pulsgurt', 'nachtragen']) {
          expect(text, contains(way), reason: '$screen');
        }
        expect('.'.allMatches(text), hasLength(1), reason: '$screen');
        final notice = find.ancestor(of: sources, matching: find.byType(EmptyNotice));
        expect(
          find.descendant(of: notice, matching: find.text(action)),
          findsOneWidget,
          reason: '$screen',
        );
        expect(text.contains('Garmin'), edition == AppEdition.private);
        await tester.pumpWidget(const SizedBox());
      }

      await expectSources(const FitnessFormScreen(points: []), action: 'Training aufzeichnen');
      await expectSources(const HealthScreen());
      await expectSources(RecoveryScreen(controller: _emptyTraining(), onRefresh: () async {}));
      await expectSources(const SleepCoachScreen());
      await expectSources(const MorningReportScreen());
    });
  }

  testWidgets('Gesundheit und Morgenbericht ohne Uhr: nichts von Energiereserve, Stress und Bereitschaft', (
    tester,
  ) async {
    AppTerms.edition = AppEdition.store;
    final today = CalendarDay.today();
    final days = [
      for (var offset = 0; offset < 10; offset++)
        DailyMetrics(today.adding(-offset))
          ..sleepSeconds = 7.5 * 3600
          ..restingHeartRate = 50,
    ];
    void expectNoWatchValues() {
      for (final name in ['Energiereserve', 'Stress', 'Trainingsbereitschaft', 'Regenerationszeit']) {
        expect(find.textContaining(name), findsNothing, reason: name);
      }
    }

    await _open(tester, const HealthScreen(), days: days, activities: [_run(today, -1)]);
    expectNoWatchValues();
    expect(find.textContaining('Ohne Daten in den letzten 30 Tagen'), findsOneWidget);
    expect(find.text('Trainingsbelastung'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());

    await _open(tester, const MorningReportScreen(), days: days);
    expectNoWatchValues();
    expect(find.text('Schlafdauer'), findsOneWidget);
    expect(find.text('Schlafqualität'), findsNothing);
    expect(find.text('FEHLT HEUTE'), findsNothing);
  });

  testWidgets('Morgenbericht mit allen Werten der Uhr behält seine Texte', (tester) async {
    final today = CalendarDay.today();
    await _open(
      tester,
      const MorningReportScreen(),
      days: [
        for (var offset = 0; offset < 10; offset++)
          DailyMetrics(today.adding(-offset))
            ..sleepSeconds = 7.5 * 3600
            ..bodyBatteryAtWake = offset == 0 ? null : 70
            ..stressAverage = 30
            ..trainingReadiness = 60,
      ],
    );
    expect(find.text('Body Battery'), findsNWidgets(2));
    expect(find.text('Keine Body Battery (nicht jede Uhr misst sie)'), findsOneWidget);
    expect(find.textContaining('Stress vom Vortag.'), findsOneWidget);
    expect(
      find.text(
        'Fehlende Werte werden nicht geschätzt. Body Battery, Stress und Trainingsbereitschaft liefern nur Uhren mit '
        'diesen Werten.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('Auswertungen nur mit Gym-Einheiten der App: Form und Belastung aus deren Minuten', (tester) async {
    final today = CalendarDay.today();
    DateTime at(int daysAgo, int hour) => DateTime(today.year, today.month, today.day - daysAgo, hour);
    final gym = [
      for (var offset = 0; offset < 60; offset += 3)
        GymSession(workoutKey: null, title: 'Push', start: at(offset, 0), end: at(offset, 1), exercises: []),
    ];
    await _open(tester, const TrainingScreen(section: TrainingSection.history), gym: gym);
    expect(find.text('Morgenbericht und Schlaf'), findsOneWidget);
    expect(find.textContaining('(geschätzt)'), findsOneWidget);
    expect(find.textContaining('Fitness, Ermüdung, Form'), findsOneWidget);
    await tester.tap(find.text('Fitness & Form'));
    await tester.pumpAndSettle();
    expect(find.text('HEUTE'), findsOneWidget);
    expect(find.textContaining(_estimated), findsOneWidget);
    await tester.pumpWidget(const SizedBox());

    await _open(tester, const HealthScreen(), gym: gym);
    expect(find.text('Trainingsbelastung'), findsOneWidget);
    expect(find.textContaining('geschätzt · '), findsOneWidget);
  });

  testWidgets('Ein einzelner lockerer Lauf ergibt keine Einstufung der Form', (tester) async {
    final today = CalendarDay.today();
    await _open(
      tester,
      const TrainingScreen(section: TrainingSection.history),
      activities: [_run(today.adding(-1), -1)],
    );
    expect(find.textContaining('Einordnung ab 42 Tagen'), findsOneWidget);
    expect(find.textContaining('Sehr hohe Belastung'), findsNothing);
  });

  testWidgets('Nur Gym-Einheiten: Morgenbericht und KI kennen die geschätzte Form', (tester) async {
    await _open(tester, const SizedBox());
    final container = ProviderScope.containerOf(tester.element(find.byType(SizedBox).first));
    final settings = container.read(coachSettingsProvider);
    final gym = [
      for (var offset = 0; offset < 60; offset += 3)
        GymSession(
          workoutKey: null,
          title: 'Push',
          start: DateTime(_today.year, _today.month, _today.day - offset, 17),
          end: DateTime(_today.year, _today.month, _today.day - offset, 18),
          exercises: [],
        ),
    ];
    final now = DateTime(_today.year, _today.month, _today.day, 20);
    MorningItem? load(List<GymSession> sessions) => MorningReportBuilder.make(
      settings: settings,
      days: [DailyMetrics(_today)..sleepSeconds = 8 * 3600],
      activities: const [],
      gym: [for (final session in sessions) GymItem.fromSession(session)],
      focus: null,
      now: now,
    ).items.where((item) => item.metric == MorningMetric.load).firstOrNull;
    expect((load(gym)?.status, load(gym)?.note), (MorningStatus.normal, _estimated));
    expect(load(const []), isNull);

    ChatFacts facts(List<GymSession> sessions) => CoachFacts.chat(
      settings: settings,
      sync: container.read(garminSyncServiceProvider),
      weights: const [],
      snapshot: null,
      metrics: const [],
      activities: const [],
      meals: const [],
      gym: sessions,
      now: now,
    );
    expect((facts(gym).formZone, facts(gym).formIsEstimated), (FormZone.productive, true));
    expect(facts(const []).formZone, isNull);
  });

  testWidgets('Gesundheit: Empfehlung kennt die geplante Einheit, nur Gewicht gilt nicht als ausgeblendet', (
    tester,
  ) async {
    final today = CalendarDay.today();
    Future<void> show(Widget screen) => _open(
      tester,
      screen,
      days: [DailyMetrics(today)..sleepSeconds = 9 * 3600],
      prepare: (container) => container.read(coachSettingsProvider).profile = UserProfile(
        mode: ProfileMode.personal,
        onboardingDone: true,
        sports: const [TrainingSport.run],
        schedule: WeekSchedule([
          for (var weekday = 0; weekday < 7; weekday++) const [SessionSlot(TrainingSport.run)],
        ]),
      ),
    );
    await show(const HealthScreen());
    expect(find.text('Empfehlung: Training wie geplant.'), findsOneWidget);
    expect(find.textContaining('Kein Training geplant'), findsNothing);
    await tester.pumpWidget(const SizedBox());

    await _open(
      tester,
      const HealthScreen(),
      prepare: (container) => container.read(coachSettingsProvider).weights = [
        WeightEntry(day: today, kilograms: 80, source: WeightSource.manual),
      ],
    );
    expect(find.text('Alle Widgets ausgeblendet'), findsNothing);
    expect(find.textContaining('Gewicht kannst du über „Anpassen“ hinzufügen'), findsOneWidget);
  });

  testWidgets('Balken aus Farbflächen füllen ihre Höhe', (tester) async {
    final night = DailyMetrics(_today)
      ..deepSleepSeconds = 3600
      ..lightSleepSeconds = 14400
      ..remSleepSeconds = 5400
      ..awakeSleepSeconds = 600;
    for (final (bar, count, height) in [
      (SleepStages(metrics: night), 4, 12.0),
      (const ZoneShareBar(shares: [0.2, 0.4, 0.2, 0.1, 0.1]), 5, 10.0),
    ]) {
      await _pump(tester, Scaffold(body: bar));
      final parts = find.descendant(
        of: find.byWidget(bar),
        matching: find.descendant(of: find.byType(ClipRRect), matching: find.byType(ColoredBox)),
      );
      expect(parts, findsNWidgets(count));
      for (final element in parts.evaluate()) {
        expect(element.size!.height, height);
      }
    }
  });

  testWidgets('Herzfrequenz: Zonenband sichtbar, Intensität nur mit Zonendaten der Uhr', (tester) async {
    HeartRateZoneReport report(List<GarminActivity> activities) => HeartRateZoneCalculator.report(
      activities: activities,
      watchZonesJSON: null,
      profile: null,
      overrides: const HeartRateOverrides(maxHeartRate: 182),
      today: _today,
    );
    await _pump(tester, HeartRateScreen(report: report([_run(_today, -1)])));
    expect(find.textContaining('INTENSITÄT'), findsNothing);
    final band = find.descendant(of: find.byType(ClipRRect), matching: find.byType(ColoredBox));
    expect(band, findsNWidgets(10));
    expect(band.evaluate().every((element) => element.size!.height == 10), isTrue);
    await _pump(
      tester,
      HeartRateScreen(
        report: report([
          _run(_today, 1, load: 60)..secondsInZones = [600, 1800, 600, 300, 300],
        ]),
      ),
    );
    expect(find.textContaining('INTENSITÄT'), findsOneWidget);
  });

  testWidgets('Übungsverlauf: bewegte Last nur erklärt, wenn das Diagramm da ist', (tester) async {
    List<GymStatsPoint> history(String id) => GymStats.history(
      id,
      sessions: [
        for (final daysAgo in [7, 0])
          GymSession(
            workoutKey: null,
            title: 'Core',
            start: DateTime(_today.year, _today.month, _today.day - daysAgo, 18),
            exercises: [
              LoggedExercise(
                exerciseID: id,
                name: id,
                group: MuscleGroup.core,
                sets: [LoggedSet(reps: 40, weightKg: 10)],
              ),
            ],
          ),
      ],
    );
    for (final (id, shown) in [('plank', false), ('bankdruecken', true)]) {
      await _pump(
        tester,
        Scaffold(
          body: ListView(children: [ExerciseHistoryCharts(history: history(id))]),
        ),
      );
      expect(find.text('Bewegte Last je Einheit'), shown ? findsOneWidget : findsNothing);
      expect(find.textContaining('bewegte Last ='), shown ? findsOneWidget : findsNothing);
      expect(find.textContaining('1RM geschätzt nach Epley'), findsOneWidget);
    }
  });

  testWidgets('Auswertungen: nur Kraft im persönlichen Modus, ohne leere „Meine Sportarten“', (tester) async {
    Future<void> show(List<TrainingSport> sports) => _open(
      tester,
      const TrainingScreen(section: TrainingSection.history),
      prepare: (container) => container.read(coachSettingsProvider).profile = UserProfile(
        mode: ProfileMode.personal,
        onboardingDone: true,
        sports: sports,
      ),
    );
    await show(const [TrainingSport.strength]);
    expect(tester.takeException(), isNull);
    expect(find.text('Wochenbericht'), findsOneWidget);
    expect(find.text('MEINE SPORTARTEN'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await show(const [TrainingSport.strength, TrainingSport.run]);
    expect(find.text('MEINE SPORTARTEN'), findsOneWidget);
  });

  for (final (name, screen, text, returned) in [
    ('Morgenbericht', const MorningReportScreen(), 'Seit 30 Tagen keine Werte.', 'Schlafdauer'),
    ('Gesundheit', const HealthScreen(), 'Seit 30 Tagen keine Werte.', 'Schlaf'),
    (
      'Schlaf-Coach',
      const SleepCoachScreen(),
      'In den letzten 7 Tagen weniger als drei Nächte mit Schlafdaten.',
      'HEUTE NACHT',
    ),
    ('Erholung', null, 'Seit 28 Tagen keine Werte.', 'Schlaf'),
  ]) {
    Future<void> show(WidgetTester tester, {String? error}) async {
      await _open(
        tester,
        screen ?? const TrainingScreen(section: TrainingSection.history),
        prepare: (container) {
          container.read(healthImportServiceProvider).isEnabled = true;
          if (error != null) container.read(appModelProvider).syncErrors[DataProvider.appleHealth] = error;
        },
      );
      if (screen == null) {
        await tester.tap(find.text('Erholung'));
        await tester.pumpAndSettle();
      }
    }

    testWidgets('$name ohne Werte: verbundene Quelle bietet erneutes Abrufen statt Verbinden', (tester) async {
      await show(tester);
      expect(find.text(text), findsOneWidget);
      expect(find.text('Quelle verbinden'), findsNothing);

      final container = ProviderScope.containerOf(tester.element(find.text(text)));
      for (var night = 0; night < 3; night++) {
        unawaited(
          container
              .read(metricsRepositoryProvider)
              .merge(DailyMetrics(CalendarDay.today().adding(-night))..sleepSeconds = 8 * 3600),
        );
      }
      await tester.tap(find.text('Erneut abrufen'));
      for (var round = 0; round < 5; round++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(find.text(returned), findsOneWidget);
      expect(find.text(text), findsNothing);
    });

    testWidgets('$name ohne Werte: ein fehlgeschlagener Abruf nennt den Fehler', (tester) async {
      await show(tester, error: 'Zugriff fehlt');
      expect(find.text('Abruf hat nicht geklappt'), findsOneWidget);
      expect(find.textContaining('Zugriff fehlt'), findsOneWidget);
      expect(find.text('Erneut versuchen'), findsOneWidget);
      expect(find.text('Quelle verbinden'), findsNothing);
    });

    testWidgets('$name: vor dem Laden steht kein Hinweis auf fehlende Werte', (tester) async {
      await _open(tester, const SizedBox());
      final page = screen ?? RecoveryScreen(controller: TrainingController(), onRefresh: () async {});
      unawaited(
        Navigator.of(tester.element(find.byType(SizedBox).last)).push(MaterialPageRoute<void>(builder: (_) => page)),
      );
      await tester.pump();
      Finder onPage(String text) => find.descendant(
        of: find.byWidget(page, skipOffstage: false),
        matching: find.text(text, skipOffstage: false),
        skipOffstage: false,
      );
      expect(onPage('Werte werden geladen …'), findsOneWidget);
      expect(onPage('Quelle verbinden'), findsNothing);
      await tester.pumpAndSettle();
    });
  }

  testWidgets('Wochenbericht: „geschätzt“, sobald eine der beiden Wochen überwiegend geschätzt ist', (tester) async {
    final sunday = _today.adding(-_today.weekdayIndex - 1);
    for (final (week, previous, estimated) in [
      (60.0, null, true),
      (null, 60.0, true),
      (null, null, true),
      (60.0, 60.0, false),
    ]) {
      final report = WeeklyReport.lastWeek(
        activities: [
          _run(sunday, week == null ? -1 : 1, load: week),
          _run(sunday.adding(-7), previous == null ? -2 : 2, load: previous),
        ],
        days: const [],
        gymDays: const [],
        gym: const [],
        today: _today,
      );
      await _pump(tester, WeeklyReportScreen(report: report));
      expect(find.text('Belastung (geschätzt)'), estimated ? findsOneWidget : findsNothing);
      expect(find.text('Belastung'), estimated ? findsNothing : findsOneWidget);
    }
  });
}
