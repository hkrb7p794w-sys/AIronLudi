// Reiter Training: Übersicht, Erholung mit Kacheln, Trends, Fitness & Form, Wochenbericht, Schlaf-Coach.
import 'dart:async';

import 'package:aironludi/app/user_providers.dart';
import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/activities/activity_detail_screen.dart';
import 'package:aironludi/features/endurance/endurance_controller.dart';
import 'package:aironludi/features/endurance/endurance_screens.dart';
import 'package:aironludi/features/fuel/fuel_planner_screen.dart';
import 'package:aironludi/features/gym/gym_providers.dart';
import 'package:aironludi/features/gym/gym_screen.dart';
import 'package:aironludi/features/health/health_screen.dart';
import 'package:aironludi/features/indoor/indoor_screen.dart';
import 'package:aironludi/features/plan/my_week_screen.dart';
import 'package:aironludi/features/plan/plan_screen.dart';
import 'package:aironludi/features/record/record_providers.dart';
import 'package:aironludi/features/record/record_screen.dart';
import 'package:aironludi/features/routes/route_parts.dart';
import 'package:aironludi/features/routes/routes_screen.dart';
import 'package:aironludi/features/training/discipline_pages.dart';
import 'package:aironludi/features/training/sleep_coach_screen.dart';
import 'package:aironludi/features/training/training_controller.dart';
import 'package:aironludi/features/training/training_pages.dart';
import 'package:aironludi/features/training/training_start_views.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/services/routing/routing_providers.dart';
import 'package:aironludi/services/trainer/ride_voice.dart';
import 'package:aironludi/ui/components.dart';
import 'package:aironludi/ui/large_title.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:aironludi/ui/week_minutes_chart.dart';
import 'package:coach_core/coach_core.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../app_test.dart' show app;
import '../support/fake_track_location.dart';
import '../support/inter_font.dart';

Future<ProviderContainer> _openTraining(
  WidgetTester tester, {
  ProfileMode mode = ProfileMode.personal,
  List<TrainingSport> sports = const [TrainingSport.run, TrainingSport.bike, TrainingSport.strength],
  Size size = const Size(1170, 6000),
  double ratio = 3,
}) async {
  OsmTiles.cacheDisabled = true;
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = ratio;
  addTearDown(tester.view.reset);
  final root = await tester.runAsync(
    () => app(
      onboarded: true,
      overrides: [
        trackLocationProvider.overrideWithValue(FakeTrackLocation()),
        recordTicksProvider.overrideWithValue(false),
        rideVoiceProvider.overrideWithValue(FakeRideVoice()),
        screenAwakeProvider.overrideWithValue((_) async {}),
      ],
    ),
  ) as UncontrolledProviderScope;
  final settings = root.container.read(coachSettingsProvider);
  settings.profile = settings.profile.copy()
    ..mode = mode
    ..sports = sports;
  await tester.pumpWidget(root);
  await tester.pumpAndSettle();
  await tester.tap(find.descendant(of: find.byType(LiquidTabBar), matching: find.text('Training')));
  await _settle(tester);
  return root.container;
}

Future<void> _settle(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

Finder _surface(String title) => find.ancestor(of: find.text(title), matching: find.byType(StartSurface));

Finder _row(String title) => find.widgetWithText(ListTile, title);

Future<void> _createEndurancePlan(WidgetTester tester, ProviderContainer container) async {
  final today = CalendarDay.today();
  await tester.runAsync(
    () => container
        .read(enduranceControllerProvider)
        .create(
          TrainingPlanRequest(
            username: container.read(currentUserProvider).username,
            mode: PlanningMode.period,
            sports: const [EnduranceSport.bike],
            start: today,
            weeklyMinutes: 300,
            days: Weekday.values,
            longDay: Weekday.values[today.weekdayIndex],
            weeks: 4,
            thresholds: const AthleteThresholds(ftpWatts: 200),
          ),
        ),
  );
  await _settle(tester);
}

void _expectWholeWords(WidgetTester tester, String text) {
  final paragraph = tester.renderObject<RenderParagraph>(find.text(text).first);
  var offset = 0;
  for (final word in text.split(' ')) {
    final boxes = paragraph.getBoxesForSelection(TextSelection(baseOffset: offset, extentOffset: offset + word.length));
    expect({for (final box in boxes) box.top.round()}, hasLength(1), reason: '„$word“ bricht');
    offset += word.length + 1;
  }
}

void _narrow(WidgetTester tester, double scale) {
  tester.view.physicalSize = const Size(960, 2100);
  tester.view.devicePixelRatio = 3;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

void _expectAtLeast12(WidgetTester tester, Finder label, double scale) {
  final paragraph = tester.renderObject<RenderParagraph>(label);
  final shown = tester.getRect(label).height / paragraph.size.height;
  expect(12 * scale.clamp(1, 1.3) * shown, greaterThanOrEqualTo(11.99));
}

void main() {
  testWidgets('Plan: Belastung, Starten, Planen, Mehr, danach Wettkämpfe', (tester) async {
    final container = await _openTraining(tester);
    final settings = container.read(coachSettingsProvider);
    settings.profile = settings.profile.copy()
      ..races = [
        RaceEntry(
          id: 'stadtlauf',
          name: 'Stadtlauf',
          day: CalendarDay.today().adding(30),
          event: EnduranceEvent.values.first,
        ),
      ];
    await _settle(tester);
    final order = [
      'MEINE BELASTUNG HEUTE',
      'STARTEN',
      'Gym',
      'AIronQuads',
      'Aufzeichnen',
      'PLANEN',
      'Woche',
      'Ausdauerplan',
      'Routen',
      'MEHR',
      'Gesundheit',
      'Verpflegung',
      'WETTKÄMPFE',
    ];
    final tops = [for (final text in order) tester.getTopLeft(find.text(text)).dy];
    expect(tops, [...tops]..sort());
    for (final header in ['PLANEN', 'MEHR']) {
      expect(find.ancestor(of: find.text(header), matching: find.byType(FormSection)), findsOneWidget);
    }
    for (final title in ['Woche', 'Ausdauerplan', 'Routen', 'Gesundheit', 'Verpflegung']) {
      expect(_row(title), findsOneWidget, reason: title);
    }
    expect(find.text('Morgenbericht und Schlaf'), findsOneWidget);
    expect(find.text('Einheit starten'), findsOneWidget);
  });

  testWidgets('Plan: heute geplante Route steht mit Länge in der Zeile Routen', (tester) async {
    final container = await _openTraining(tester);
    expect(find.text('Route heute'), findsNothing);
    final store = container.read(routeStoreProvider);
    const start = GeoPoint(52.52, 13.405);
    final route = PlannedRoute(
      id: 'r',
      username: store.username,
      name: 'Parkrunde',
      request: const RouteRequest(
        discipline: RouteDiscipline.run,
        shape: RouteShape.toDestination,
        start: start,
        distanceMeters: 1000,
      ),
      variant: RouteVariant.balanced,
      points: [for (var index = 0; index <= 20; index++) Geo.destination(start, 0, index * 50.0)],
      engine: 'Test',
      createdAt: DateTime.now(),
      plannedDay: CalendarDay.today(),
    );
    unawaited(store.save(route));
    await _settle(tester);
    expect(find.descendant(of: _row('Routen'), matching: find.text('Route heute')), findsOneWidget);
    expect(
      find.descendant(of: _row('Routen'), matching: find.text(RouteFormat.distance(route.stats.distanceMeters))),
      findsOneWidget,
    );
  });

  testWidgets('Plan: Body Battery von heute steht in der Zeile Gesundheit', (tester) async {
    final container = await _openTraining(tester);
    unawaited(
      container.read(metricsRepositoryProvider).merge(DailyMetrics(CalendarDay.today())..bodyBatteryLatest = 47),
    );
    await _settle(tester);
    await _settle(tester);
    expect(
      find.descendant(of: _row('Gesundheit'), matching: find.text('Body Battery 47 · Morgenbericht')),
      findsOneWidget,
    );
  });

  testWidgets('Plan: Body Battery im Untertitel nur mit einem Wert der letzten 30 Tage', (tester) async {
    final container = await _openTraining(tester);
    final repository = container.read(metricsRepositoryProvider);
    final today = CalendarDay.today();
    Finder caption(String text) => find.descendant(of: _row('Gesundheit'), matching: find.text(text));
    unawaited(repository.merge(DailyMetrics(today.adding(-30))..bodyBatteryHigh = 80));
    await _settle(tester);
    await _settle(tester);
    expect(caption('Morgenbericht und Schlaf'), findsOneWidget);
    unawaited(repository.merge(DailyMetrics(today.adding(-29))..bodyBatteryHigh = 80));
    await _settle(tester);
    await _settle(tester);
    expect(caption('Morgenbericht, Body Battery, Schlaf'), findsOneWidget);
  });

  testWidgets('Plan: Startflächen über die ganze Breite, gleich hoch, mit Beschreibung', (tester) async {
    await _openTraining(tester);
    final sizes = [
      for (final title in ['Gym', 'AIronQuads', 'Aufzeichnen']) tester.getSize(_surface(title)),
    ];
    expect(sizes.toSet(), hasLength(1));
    expect(sizes.first.width, 390 - 2 * 16);
    expect(sizes.first.height, greaterThanOrEqualTo(64));
    for (final (title, description) in [
      ('Gym', 'Pläne, Übungen, Auswertung'),
      ('AIronQuads', 'Smart-Trainer, Click, ERG und FTP-Test'),
      ('Aufzeichnen', 'Laufen und Radfahren mit GPS'),
    ]) {
      expect(find.descendant(of: _surface(title), matching: find.text(description)), findsOneWidget);
      expect(find.descendant(of: _surface(title), matching: find.byType(SportIcon)), findsOneWidget);
    }
  });

  testWidgets('Plan persönlich: Gym nur mit Kraft, AIronQuads nur mit Rad, Ausdauerplan immer', (tester) async {
    await _openTraining(tester, sports: const [TrainingSport.run]);
    expect(_surface('Gym'), findsNothing);
    expect(_surface('AIronQuads'), findsNothing);
    expect(_surface('Aufzeichnen'), findsOneWidget);
    expect(_row('Ausdauerplan'), findsOneWidget);
  });

  testWidgets('Saisonplan: AIronQuads auch ohne Rad, Ausdauerplan erst mit Plan', (tester) async {
    final container = await _openTraining(tester, mode: ProfileMode.season, sports: const [TrainingSport.run]);
    expect(_surface('AIronQuads'), findsOneWidget);
    expect(_surface('Gym'), findsNothing);
    expect(_row('Ausdauerplan'), findsNothing);
    expect(find.text('Saisonplan und Woche'), findsOneWidget);
    expect(find.text('SAISON'), findsOneWidget);
    await _createEndurancePlan(tester, container);
    expect(_row('Ausdauerplan'), findsOneWidget);
    final today = container.read(enduranceControllerProvider).plan!.slotsOn(CalendarDay.today()).first.current;
    expect(find.descendant(of: _row('Ausdauerplan'), matching: find.text(today.type.label)), findsOneWidget);
  });

  testWidgets('Plan: laufende Einheit und Aufzeichnung zeigen „läuft“', (tester) async {
    final container = await _openTraining(tester);
    final gym = container.read(gymControllerProvider)..startEmpty();
    final record = container.read(recordProvider)..open();
    expect(record.start(), isTrue);
    await _settle(tester);
    expect(find.descendant(of: _surface('Gym'), matching: find.text('läuft')), findsOneWidget);
    expect(find.descendant(of: _surface('Gym'), matching: find.text(gym.active!.title)), findsOneWidget);
    expect(find.descendant(of: _surface('Aufzeichnen'), matching: find.text('läuft')), findsOneWidget);
    expect(find.text('Einheit starten'), findsNothing);
    expect(find.ancestor(of: find.text('läuft'), matching: find.byType(AppChip)), findsNWidgets(2));
    record.reset();
  });

  for (final mode in ProfileMode.values) {
    testWidgets('Plan (${mode.name}): jedes Ziel öffnet seinen Screen', (tester) async {
      final container = await _openTraining(tester, mode: mode);
      await _createEndurancePlan(tester, container);
      for (final (target, screen) in [
        (_surface('Gym'), GymScreen),
        (_surface('AIronQuads'), IndoorScreen),
        (_surface('Aufzeichnen'), RecordScreen),
        (_row('Woche'), mode == ProfileMode.season ? PlanScreen : MyWeekScreen),
        (_row('Ausdauerplan'), EnduranceScreen),
        (_row('Routen'), RoutesScreen),
        (_row('Gesundheit'), HealthScreen),
        (_row('Verpflegung'), FuelPlannerScreen),
      ]) {
        await tester.tap(target);
        await _settle(tester);
        expect(find.byType(screen), findsOneWidget, reason: '$screen');
        Navigator.of(tester.element(find.byType(screen))).pop();
        await _settle(tester);
        expect(find.byType(screen), findsNothing, reason: '$screen');
      }
    });
  }

  testWidgets('Plan: auf dem Tablet bleiben Symbol und Pfeil auch bei großer Schrift', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await _openTraining(tester, size: const Size(1600, 4800), ratio: 2);
    expect(tester.widget<ListTile>(_row('Woche')).leading, isNotNull);
    expect(tester.widget<ListTile>(_row('Woche')).trailing, isNotNull);
    expect(find.descendant(of: _surface('Gym'), matching: find.byType(DisclosureChevron)), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Plan: doppelte Schrift auf 320 pt läuft nicht über', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    final container = await _openTraining(tester, size: const Size(640, 1136), ratio: 2);
    container.read(gymControllerProvider).startEmpty();
    await _createEndurancePlan(tester, container);
    for (final title in ['Gym', 'AIronQuads', 'Aufzeichnen', 'Woche', 'Ausdauerplan', 'Routen', 'Verpflegung']) {
      await _scrollTo(tester, title);
      expect(tester.takeException(), isNull, reason: title);
      if (!['Gym', 'AIronQuads', 'Aufzeichnen'].contains(title)) {
        final row = tester.widget<ListTile>(_row(title));
        expect((row.leading, row.trailing), (null, null), reason: '$title braucht die ganze Breite');
      }
    }
  });

  testWidgets('Übersicht und Unterseiten', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(await tester.runAsync(() => app(onboarded: true)) as Widget);
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(tester.element(find.byType(LiquidTabBar)));
    final today = CalendarDay.today();
    final metrics = container.read(metricsRepositoryProvider);
    for (var offset = 0; offset < 10; offset++) {
      unawaited(
        metrics.merge(
          DailyMetrics(today.adding(-offset))
            ..restingHeartRate = 50
            ..hrvWeeklyAverage = 60
            ..spo2Average = 95
            ..sleepSeconds = 7.5 * 3600,
        ),
      );
    }
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump();
    await tester.tap(find.descendant(of: find.byType(LiquidTabBar), matching: find.text('Training')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
    // Reiter Plan: Belastung heute und die Planbereiche.
    expect(find.text('MEINE BELASTUNG HEUTE'), findsOneWidget);

    // Reiter Verlauf › Auswertungen: Erholung, Trends, Form, Wochenbericht, Herzfrequenz.
    await tester.tap(find.descendant(of: find.byType(LiquidTabBar), matching: find.text('Verlauf')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Auswertungen'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
    await _scrollTo(tester, 'Erholung');
    expect(find.text('Erholung'), findsOneWidget);
    expect(find.textContaining('60 ms'), findsOneWidget);
    await tester.tap(find.text('Erholung'));
    await tester.pumpAndSettle();
    expect(find.byType(RecoveryScreen), findsOneWidget);
    expect(find.text('HRV · 7-Tage-Schnitt'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('95 %'), 300);
    expect(find.text('SpO2'), findsOneWidget);
    Navigator.of(tester.element(find.byType(RecoveryScreen))).pop();
    await tester.pumpAndSettle();

    for (final (title, type) in [
      ('Trends', TrendsScreen),
      ('Fitness & Form', FitnessFormScreen),
      ('Wochenbericht', WeeklyReportScreen),
      ('Herzfrequenz', HeartRateScreen),
    ]) {
      await _scrollTo(tester, title);
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
      expect(find.byType(type), findsOneWidget, reason: title);
      Navigator.of(tester.element(find.byType(type))).pop();
      await tester.pumpAndSettle();
    }

    await _scrollTo(tester, 'Schlaf-Coach');
    await tester.tap(find.text('Schlaf-Coach'));
    await tester.pumpAndSettle();
    expect(find.byType(SleepCoachScreen), findsOneWidget);
    final settings = container.read(coachSettingsProvider);
    await tester.scrollUntilVisible(find.text('Erinnerung 30 min vorher'), 300);
    await tester.tap(find.text('Erinnerung 30 min vorher'));
    await tester.pumpAndSettle();
    expect(settings.sleep.reminder, isTrue);
  });
  testWidgets('Auswertungen: kleiner Titel erst nach dem Wegrollen', (tester) async {
    tester.view.physicalSize = const Size(1170, 1500);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(await tester.runAsync(() => app(onboarded: true)) as Widget);
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(LiquidTabBar), matching: find.text('Verlauf')));
    await _settle(tester);
    await tester.tap(find.byTooltip('Auswertungen'));
    await _settle(tester);
    final small = find.ancestor(
      of: find.descendant(of: find.byType(CollapsingTitle), matching: find.text('Auswertungen')),
      matching: find.byType(AnimatedOpacity),
    );
    expect(tester.widget<AnimatedOpacity>(small.first).opacity, 0);
    await tester.drag(find.byType(LargeTitleHeader).last, const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(tester.widget<AnimatedOpacity>(small.first).opacity, 1);
  });

  for (final scale in [1.0, 1.4, 2.0]) {
    testWidgets('Woche: Titel bei 320 pt und Schrift $scale vollständig', (tester) async {
      _narrow(tester, scale);
      await tester.pumpWidget(await tester.runAsync(() => app(onboarded: true)) as Widget);
      await tester.pumpAndSettle();
      unawaited(
        Navigator.of(tester.element(find.byType(LiquidTabBar)))
            .push(MaterialPageRoute<void>(builder: (_) => const MyWeekScreen())),
      );
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pumpAndSettle();
      final title = find.descendant(of: find.byType(AppBar), matching: find.text('Woche'));
      expect(tester.renderObject<RenderParagraph>(title).didExceedMaxLines, isFalse);
      expect(tester.getRect(title).height, greaterThanOrEqualTo(12));
    });

    testWidgets('Aktivität: Beschriftungen bei 320 pt und Schrift $scale ohne Umbruch im Wort', (tester) async {
      await tester.runAsync(loadInter);
      _narrow(tester, scale);
      final activity = GarminActivity(1)
        ..typeKey = 'cycling'
        ..startLocal = '2026-12-23 19:30:00'
        ..durationSeconds = 3600
        ..distanceMeters = 31000
        ..averageHeartRate = 132;
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: ListView(children: [ActivityDetailContent(activity: activity)]),
            ),
          ),
        ),
      );
      _expectWholeWords(tester, 'Ø Herzfrequenz');
    });
  }

  testWidgets('Trends: Datumsangaben bei großer Schrift ohne Überlappung im Diagramm', (tester) async {
    _narrow(tester, 2);
    final today = CalendarDay.today();
    await tester.pumpWidget(
      MaterialApp(
        home: TrendsScreen(
          activities: [
            for (var week = 0; week < 12; week++)
              GarminActivity(week + 1)
                ..typeKey = 'running'
                ..startLocal = '${today.adding(-7 * week).iso} 08:00:00'
                ..durationSeconds = 3600,
          ],
          gym: const [],
        ),
      ),
    );
    await tester.pumpAndSettle();
    final labels = find.textContaining(RegExp(r'^\d+\.\d+\.$'));
    final rects = [for (final element in labels.evaluate()) tester.getRect(find.byWidget(element.widget))]
      ..sort((a, b) => a.left.compareTo(b.left));
    expect(rects.length, greaterThanOrEqualTo(2));
    for (var index = 1; index < rects.length; index++) {
      expect(rects[index].left, greaterThanOrEqualTo(rects[index - 1].right));
    }
    final chart = tester.getRect(find.byType(BarChart));
    for (final element in labels.evaluate()) {
      final paragraph = element.findRenderObject()! as RenderParagraph;
      expect(paragraph.size.height, greaterThanOrEqualTo(paragraph.getMinIntrinsicHeight(double.infinity) - 0.5));
      expect(tester.getRect(find.byWidget(element.widget)).bottom, lessThanOrEqualTo(chart.bottom + 0.5));
    }
  });
  for (final scale in [1.0, 2.0]) {
    testWidgets('Daten unter Diagrammen bei Schrift $scale mindestens 12 pt', (tester) async {
      _narrow(tester, scale);
      final today = CalendarDay.today();
      final minutes = [
        for (var week = 0; week < 8; week++)
          SportMinutes(monday: PlanAdjustments.monday(today).adding(-7 * week), sport: TrainingSport.run, minutes: 60),
      ];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListView(
              children: [WeekMinutesChart(minutes: minutes, today: today)],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      _expectAtLeast12(tester, find.text('jetzt'), scale);
      await tester.pumpWidget(
        MaterialApp(
          home: TrendsScreen(
            activities: [
              GarminActivity(1)
                ..typeKey = 'running'
                ..startLocal = '${today.iso} 08:00:00'
                ..durationSeconds = 3600,
            ],
            gym: const [],
          ),
        ),
      );
      await tester.pumpAndSettle();
      _expectAtLeast12(tester, find.textContaining(RegExp(r'^\d+\.\d+\.$')).last, scale);
    });
  }

  testWidgets('Disziplin: zwölf Wochendaten liegen bei 320 pt nicht übereinander', (tester) async {
    _narrow(tester, 1.4);
    final controller = TrainingController()
      ..weeks = WeekVolume.history(const [], today: const CalendarDay(2026, 12, 27), weeks: 12);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: ListView(
              children: [KilometersSection(controller: controller, sport: ActivitySport.run, color: Colors.green)],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final rects = [
      for (final element in find.textContaining(RegExp(r'^\d+\.\d+\.$')).evaluate())
        tester.getRect(find.byWidget(element.widget)),
    ]..sort((a, b) => a.left.compareTo(b.left));
    expect(rects.length, greaterThanOrEqualTo(2));
    for (var index = 1; index < rects.length; index++) {
      expect(rects[index].left, greaterThanOrEqualTo(rects[index - 1].right));
    }
  });

  for (final (width, scale, icon) in const [(390.0, 1.0, false), (360.0, 1.0, false), (320.0, 2.0, true)]) {
    testWidgets('Woche: „Bearbeiten“ bei $width pt und Schrift $scale', (tester) async {
      await tester.runAsync(loadInter);
      tester.view.physicalSize = Size(width * 3, 2100);
      tester.view.devicePixelRatio = 3;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(await tester.runAsync(() => app(onboarded: true)) as Widget);
      await tester.pumpAndSettle();
      unawaited(
        Navigator.of(tester.element(find.byType(LiquidTabBar)))
            .push(MaterialPageRoute<void>(builder: (_) => const MyWeekScreen())),
      );
      await _settle(tester);
      expect(find.byTooltip('Bearbeiten'), icon ? findsOneWidget : findsNothing);
      expect(find.text('Bearbeiten'), icon ? findsNothing : findsOneWidget);
    });
  }

  testWidgets('Beschriftungen werden nie unter 12 pt verkleinert', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Center(
          child: SizedBox(width: 30, child: WholeWordsText('Trainingsbereitschaft', style: TextStyle(fontSize: 20))),
        ),
      ),
    );
    final text = tester.widget<Text>(find.text('Trainingsbereitschaft'));
    expect(text.textScaler!.scale(20), moreOrLessEquals(12));
  });

  testWidgets('Erholungskarte bei 320 pt und großer Schrift: Schnitt und Veränderung ohne Umbruch im Wort', (
    tester,
  ) async {
    _narrow(tester, 2);
    await tester.runAsync(loadInter);
    final today = CalendarDay(2026, 6, 30);
    final days = [
      for (var offset = 59; offset >= 0; offset--)
        DailyMetrics(today.adding(-offset))..restingHeartRate = offset < 28 ? 55 : 51,
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [
              TrendCardView(
                card: TrendCard(
                  title: 'Ruhepuls',
                  unit: 'bpm',
                  digits: 0,
                  higherIsBetter: false,
                  trend: MetricTrend(
                    MetricTrend.values(days, (metrics) => metrics.restingHeartRate),
                    days: 28,
                    today: today,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    _expectWholeWords(tester, 'Ø 28 Tage 55 bpm');
    _expectWholeWords(tester, '+4 bpm zum Vormonat');
  });

  testWidgets('Herzfrequenz bei 360 pt und doppelter Schrift: Herkunft der Schwelle ohne Umbruch im Wort', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 6000);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.runAsync(loadInter);
    final report = HeartRateZoneCalculator.report(
      activities: const [],
      watchZonesJSON: null,
      profile: null,
      overrides: const HeartRateOverrides(maxHeartRate: 182),
      today: CalendarDay(2026, 6, 30),
    );
    await tester.pumpWidget(MaterialApp(home: HeartRateScreen(report: report)));
    await tester.pumpAndSettle();
    _expectWholeWords(tester, 'Schätzung (90\u00A0% HFmax)');
    final zones = report.run.fiveZones;
    final rects = [for (final zone in zones) tester.getRect(find.text('${zone.name} ${zone.rangeText}').first)];
    expect(rects, hasLength(5));
    for (var index = 1; index < rects.length; index++) {
      final (before, after) = (rects[index - 1], rects[index]);
      expect(after.top >= before.bottom || after.left - before.right >= 16, isTrue, reason: '${zones[index]}');
    }
    expect(tester.takeException(), isNull);
  });
}

Future<void> _scrollTo(WidgetTester tester, String text) async {
  await tester.scrollUntilVisible(find.text(text), 200, scrollable: find.byType(Scrollable).first);
  await tester.pumpAndSettle();
}
