import 'dart:async';
import 'dart:convert';

import 'package:aironludi/app/edition.dart';
import 'package:aironludi/data/backup/backup_service.dart';
import 'package:aironludi/data/db/database.dart';
import 'package:aironludi/data/secure/secret_store.dart';
import 'package:aironludi/data/settings/appearance.dart';
import 'package:aironludi/data/settings/coach_settings.dart';
import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/ai/ai_controller.dart';
import 'package:aironludi/features/ai/coach_exchange.dart';
import 'package:aironludi/features/ai/coach_facts.dart';
import 'package:aironludi/features/endurance/endurance_controller.dart';
import 'package:aironludi/features/gym/gym_providers.dart';
import 'package:aironludi/features/gym/gym_screen.dart';
import 'package:aironludi/features/health/health_screen.dart';
import 'package:aironludi/features/health/morning_report_views.dart';
import 'package:aironludi/features/indoor/workout_library_screen.dart';
import 'package:aironludi/features/today/morning_check_section.dart';
import 'package:aironludi/features/today/now_views.dart';
import 'package:aironludi/features/today/today_overview.dart';
import 'package:aironludi/features/today/today_screen.dart';
import 'package:aironludi/features/training/training_controller.dart';
import 'package:aironludi/features/training/training_pages.dart';
import 'package:aironludi/services/garmin/garmin_client.dart';
import 'package:aironludi/services/http/http_transport.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/services/store/subscription_service.dart';
import 'package:aironludi/ui/components.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import '../app_test.dart' show app;
import '../support/fake_store.dart';

final _form = find.byType(MorningCheckForm);
final _entry = find.byKey(const ValueKey('heute:morgen-check'));

UserProfile get _strengthDaily => UserProfile(
  mode: ProfileMode.personal,
  onboardingDone: true,
  sports: const [TrainingSport.strength],
  schedule: WeekSchedule([
    for (var weekday = 0; weekday < 7; weekday++) const [SessionSlot(TrainingSport.strength)],
  ]),
);

Future<void> _wait(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
  await tester.pump();
}

Future<void> _settle(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
  await tester.pumpAndSettle();
}

Future<ProviderContainer> _open(
  WidgetTester tester, {
  DailyMetrics? measured,
  AppEdition edition = AppEdition.private,
  Size size = const Size(390, 3000),
  List<Override> overrides = const [],
  Future<void> Function(ProviderContainer container)? prepare,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final widget = await tester.runAsync(() async {
    final widget = await app(
      onboarded: true,
      overrides: [
        editionProvider.overrideWithValue(edition),
        appStoreProvider.overrideWithValue(FakeStore()),
        ...overrides,
      ],
    );
    final container = (widget as UncontrolledProviderScope).container;
    if (measured != null) await container.read(metricsRepositoryProvider).merge(measured);
    await prepare?.call(container);
    return widget;
  });
  await tester.pumpWidget(widget!);
  await _settle(tester);
  return ProviderScope.containerOf(tester.element(find.byType(LiquidTabBar)));
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await _settle(tester);
}

void main() {
  for (final edition in AppEdition.values) {
    testWidgets('Speichern zeigt Schlaf, Erholung und Ampel als „Deine Angabe“, Ändern am selben Tag '
        '(${edition.name})', (tester) async {
      final container = await _open(tester, edition: edition);
      expect(_form, findsOneWidget);
      expect(find.text('8 h 0 min'), findsOneWidget);
      await _tap(tester, find.byTooltip('Schlafdauer verringern'));
      await _tap(tester, find.byTooltip('Schlafdauer verringern'));
      await _tap(tester, find.byTooltip('Schlafdauer erhöhen'));
      expect(find.text('7 h 45 min'), findsOneWidget);
      await _tap(tester, find.text('Müde'));
      await _tap(tester, find.text('Speichern'));

      MorningCheck? saved() => container.read(coachSettingsProvider).morningChecks.on(CalendarDay.today());
      expect((saved()?.sleepMinutes, saved()?.feeling), (465, MorningFeeling.tired));
      expect(_form, findsNothing);
      expect(find.descendant(of: _entry, matching: find.text('Gefühl: Müde')), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('^Erholung: Mäßig, Deine Angabe')), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('^Schlaf: .*Deine Angabe')), findsOneWidget);
      expect(find.text('Deine Angabe: 7 h 45 min Schlaf · Müde'), findsOneWidget);
      expect(find.textContaining('Grund: Deine Angabe'), findsNothing);

      await _tap(tester, find.text('Ändern'));
      expect(find.text('7 h 45 min'), findsOneWidget);
      await _tap(tester, find.text('Erschöpft'));
      await _tap(tester, find.text('Speichern'));
      expect(_form, findsNothing);
      expect(saved()?.feeling, MorningFeeling.exhausted);
      expect(container.read(coachSettingsProvider).morningChecks.checks, hasLength(1));
      expect(find.bySemanticsLabel(RegExp('^Erholung: Pause, Deine Angabe')), findsOneWidget);
    });
  }

  testWidgets('Speichern genügt ohne weitere Auswahl', (tester) async {
    final container = await _open(tester);
    await _tap(tester, find.text('Speichern'));
    final check = container.read(coachSettingsProvider).morningChecks.on(CalendarDay.today());
    expect((check?.sleepMinutes, check?.feeling), (480, MorningFeeling.okay));
  });

  testWidgets('Ausblenden gilt für heute, am nächsten Tag fragt die Karte wieder', (tester) async {
    final container = await _open(tester);
    await _tap(tester, find.text('Heute ausblenden'));
    expect(_form, findsNothing);
    expect(_entry, findsNothing);
    final later = find.text('Angabe nachtragen');
    await _tap(tester, later);
    await _tap(tester, find.text('Speichern'));
    expect(later, findsNothing);
    expect(_entry, findsOneWidget);
    container.read(coachSettingsProvider).morningChecks = const MorningCheckLog().hiding(CalendarDay.today());
    await _settle(tester);
    expect(later, findsOneWidget);
    final settings = container.read(coachSettingsProvider);
    expect(settings.morningChecks.checks, isEmpty);
    settings.morningChecks = settings.morningChecks.hiding(CalendarDay.today().adding(-1));
    await _settle(tester);
    expect(_form, findsOneWidget);
  });

  testWidgets('Messwerte von heute: keine Karte; die Zahlen bleiben auch neben einer Eingabe gemessen', (tester) async {
    final today = CalendarDay.today();
    final measured = DailyMetrics(today)
      ..sleepSeconds = 7 * 3600
      ..trainingReadiness = 72;
    final container = await _open(tester, measured: measured);
    expect(_form, findsNothing);
    final recovery = find.bySemanticsLabel(RegExp('^Erholung: 72 %'));
    final sleep = find.bySemanticsLabel(RegExp('^Schlaf: 7,0 h, Ziel'));
    expect(recovery, findsOneWidget);
    expect(sleep, findsOneWidget);

    final settings = container.read(coachSettingsProvider);
    settings.morningChecks = settings.morningChecks.saving(
      MorningCheck(day: today, sleepMinutes: 240, feeling: MorningFeeling.fresh),
    );
    await _settle(tester);
    expect(recovery, findsOneWidget);
    expect(sleep, findsOneWidget);
    await _tap(tester, find.text('Ändern'));
    expect(find.text('Schlafdauer'), findsNothing);
    expect(find.textContaining('inzwischen gemessen'), findsOneWidget);
  });

  for (final measured in [false, true]) {
    testWidgets('Garmin-Abruf läuft noch: keine Karte, danach nur ohne Messwerte ($measured)', (tester) async {
      final gate = Completer<void>();
      final today = CalendarDay.today().iso;
      final garmin = FakeHttpTransport((request) async {
        await gate.future;
        final path = request.url.path;
        final body = switch (path) {
          _ when path.endsWith('/token') => 'eyJhbGciOiJub25lIn0.eyJleHAiOjQxMDI0NDQ4MDB9.c2ln',
          _ when measured && path.endsWith('/dailySleepSummariesByDate') =>
            '[{"calendarDate": "$today", "sleepTimeSeconds": 27000}]',
          _ => '[]',
        };
        return HttpResponse(200, utf8.encode(body));
      });
      final container = await _open(
        tester,
        overrides: [
          garminClientProvider.overrideWith(
            (ref) => GarminClient(secrets: ref.watch(secretsProvider), transport: garmin),
          ),
        ],
        prepare: (container) => container.read(secretsProvider).set(SecretKey.garminAPIKey, 'key'),
      );
      expect(_form, findsNothing);
      final fetch = container.read(appModelProvider).syncNow();
      await _wait(tester);
      expect(garmin.requests, isNotEmpty);
      expect(_form, findsNothing);
      gate.complete();
      for (var turn = 0; turn < 10; turn++) {
        await _wait(tester);
        if (measured) expect(_form, findsNothing);
      }
      await tester.runAsync(() => fetch);
      await _settle(tester);
      expect(_form, measured ? findsNothing : findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('^Schlaf: 7,5 h')), measured ? findsOneWidget : findsNothing);
    });
  }

  testWidgets('Training, Gym, AIronQuads, Ernährung, KI und Ausdauerplan folgen der Eingabe sofort', (tester) async {
    final container = await _open(tester, size: const Size(390, 6000));
    final settings = container.read(coachSettingsProvider);
    final today = CalendarDay.today();
    settings.profile = UserProfile(
      mode: ProfileMode.personal,
      onboardingDone: true,
      sports: const [TrainingSport.run],
      schedule: WeekSchedule([
        for (var weekday = 0; weekday < 7; weekday++) const [SessionSlot(TrainingSport.run)],
      ]),
    );
    Finder tab(String label) => find.descendant(of: find.byType(LiquidTabBar), matching: find.text(label));
    final restDay = find.textContaining('RUHETAG');
    final pausedLoad = find.text('Deine Erholung sagt Pause – die geplante Einheit zählt heute nicht.');
    await _tap(tester, tab('Training'));
    expect(pausedLoad, findsNothing);
    await _tap(tester, tab('Ernährung'));
    expect(find.text('MAHLZEITEN'), findsOneWidget);
    expect(restDay, findsNothing);
    final endurance = container.read(enduranceControllerProvider);
    await tester.runAsync(
      () => endurance.create(
        TrainingPlanRequest(
          username: endurance.username,
          mode: PlanningMode.period,
          sports: const [EnduranceSport.run],
          start: today,
          weeklyMinutes: 200,
          days: Weekday.values,
          longDay: Weekday.sunday,
          weeks: 4,
          thresholds: const AthleteThresholds(runThresholdPace: 280),
        ),
      ),
    );
    await _settle(tester);
    expect(endurance.recovery, isNull);
    final navigator = Navigator.of(tester.element(find.byType(LiquidTabBar)));
    unawaited(navigator.push(MaterialPageRoute<void>(builder: (_) => const GymScreen())));
    await _settle(tester);
    expect(container.read(gymControllerProvider).recovered, isNull);
    final workouts = container.listen(workoutDayProvider, (_, _) {});
    addTearDown(workouts.close);
    await _settle(tester);
    expect(workouts.read().requireValue.level, isNull);

    settings.morningChecks = settings.morningChecks.saving(
      MorningCheck(day: today, sleepMinutes: 480, feeling: MorningFeeling.exhausted),
    );
    await _settle(tester);
    expect(container.read(gymControllerProvider).recovered, isFalse);
    expect(workouts.read().requireValue.level, RecoveryLevel.pause);
    expect(endurance.recovery?.level, RecoveryLevel.pause);
    final facts = CoachFacts.chat(
      settings: settings,
      sync: container.read(garminSyncServiceProvider),
      weights: const [],
      snapshot: null,
      metrics: const [],
      activities: const [],
      meals: const [],
      gym: const [],
    );
    expect(facts.todayMetrics?.morningCheck?.feeling, MorningFeeling.exhausted);

    navigator.pop();
    await _settle(tester);
    expect(restDay, findsOneWidget);
    await _tap(tester, tab('Training'));
    expect(pausedLoad, findsOneWidget);
    expect(await tester.runAsync(() => container.read(metricsRepositoryProvider).all()), isEmpty);
  });

  MorningCheckLog exhausted(CalendarDay day) =>
      const MorningCheckLog().saving(MorningCheck(day: day, sleepMinutes: 270, feeling: MorningFeeling.exhausted));

  testWidgets('Morgenbericht, KI-Regeln und Export für die externe KI enthalten die Eingabe', (tester) async {
    final container = await _open(tester);
    final settings = container.read(coachSettingsProvider);
    final today = CalendarDay.today();
    settings.morningChecks = exhausted(today);
    await _settle(tester);
    final report = MorningReportBuilder.make(
      settings: settings,
      days: const [],
      activities: const [],
      gym: const [],
      focus: null,
    );
    expect((report.dataDay, report.level), (today, RecoveryLevel.pause));

    final controller = AIController(store: container.read(settingsStoreProvider), schedule: null);
    addTearDown(controller.dispose);
    controller.refreshRules(
      settings: settings,
      sync: container.read(garminSyncServiceProvider),
      data: (metrics: const [], activities: const [], meals: const [], gym: const [], weights: const []),
    );
    expect(settings.insights.map((insight) => insight.title), contains(RecoveryLevel.pause.label));
    expect(controller.missing, isNot(contains('Keine Schlafdaten der letzten 7 Tage')));

    for (final (privacy, text) in [
      (PrivacyMode.reduced, 'eigene Angabe, nicht gemessen: sehr kurzer Schlaf, Befinden „Erschöpft“'),
      (PrivacyMode.full, 'eigene Angabe, nicht gemessen: 4,5 h Schlaf, Befinden „Erschöpft“'),
    ]) {
      settings.privacy = privacy;
      late WidgetRef ref;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: Consumer(
            builder: (_, value, _) {
              ref = value;
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      final input = await tester.runAsync(() => loadExportInput(ref));
      final export = DataExport.markdown(
        input!,
        from: today,
        to: today,
        categories: ExportCategory.values.toSet(),
        withImportFormat: true,
      );
      expect(export, contains(text));
      expect(export, isNot(contains('4 h 30 min')));
    }
  });

  testWidgets('Ernährung: Die KI-Auswertung bekommt die Ampel aus der Eingabe', (tester) async {
    final worker = FakeHttpTransport((_) => HttpResponse(200, utf8.encode('{"output": {}, "model": "test"}')));
    final container = await _open(
      tester,
      size: const Size(390, 6000),
      overrides: [workerTransportProvider.overrideWithValue(worker)],
      prepare: (container) async {
        await container.read(settingsStoreProvider).setString(SettingsKeys.workerURL, 'https://coach-ai.example.dev');
        await container.read(secretsProvider).set(SecretKey.aiAppToken, 'app-token');
        final settings = container.read(coachSettingsProvider)..morningChecks = exhausted(CalendarDay.today());
        settings.nutrition = NutritionSettings()
          ..weightKilograms = 74
          ..heightCentimeters = 180
          ..age = 34
          ..isFemale = false;
      },
    );
    await _tap(tester, find.descendant(of: find.byType(LiquidTabBar), matching: find.text('Ernährung')));
    await _tap(tester, find.text('Woche und Auswertung'));
    await _tap(tester, find.text('Ernährung und Training auswerten').last);
    final bodies = [
      for (final request in worker.requests) JsonValue(jsonDecode(utf8.decode(request.body ?? utf8.encode('{}')))),
    ];
    final review = bodies.singleWhere((body) => body['task']?.stringValue == 'nutrition_review');
    expect(review['input']?['recovery']?.stringValue, 'Ruhetag oder sehr locker');
    expect(container.read(coachSettingsProvider).morningChecks.checks, hasLength(1));
  });

  testWidgets('Ziele: Ruhepuls von gestern bleibt nach dem Speichern stehen', (tester) async {
    final container = await _open(
      tester,
      size: const Size(390, 6000),
      measured: DailyMetrics(CalendarDay.today().adding(-1))
        ..restingHeartRate = 52
        ..sleepSeconds = 7 * 3600,
      prepare: (container) async => container.read(coachSettingsProvider).profile = UserProfile(
        mode: ProfileMode.personal,
        onboardingDone: true,
        targets: const ImprovementTargets(restingHeartRate: 48),
      ),
    );
    final heartRate = find.text('52 bpm → 48 bpm');
    final week = find.text('Diese Woche, Ziele und Verlauf');
    await _tap(tester, week);
    expect(heartRate, findsOneWidget);
    Navigator.of(tester.element(heartRate)).pop();
    await _settle(tester);
    await _tap(tester, find.text('Speichern'));
    expect(container.read(coachSettingsProvider).morningChecks.checks, hasLength(1));
    await _tap(tester, week);
    expect(heartRate, findsOneWidget);
  });

  for (final edition in AppEdition.values) {
    testWidgets('Solange die Karte offen ist, folgt die Übersicht auf „Jetzt dran“ (${edition.name})', (tester) async {
      final container = await _open(tester, edition: edition);
      double top(Finder finder) => tester.getTopLeft(finder).dy;
      final now = find.textContaining('JETZT DRAN');
      final overview = find.byType(TodayOverview);
      expect(top(_form), lessThan(top(now)));
      expect(top(now), lessThan(top(overview)));
      await _tap(tester, find.text('Heute ausblenden'));
      expect(top(overview), lessThan(top(now)));
      final settings = container.read(coachSettingsProvider)..morningChecks = const MorningCheckLog();
      await _settle(tester);
      expect(top(now), lessThan(top(overview)));
      settings.todayDashboard = TodayDashboard()..set(TodayModule.training, visible: false);
      await _settle(tester);
      expect(overview, findsOneWidget);
      settings.todayDashboard = TodayDashboard();
      await _settle(tester);
      await _tap(tester, find.text('Speichern'));
      expect(top(overview), lessThan(top(now)));
    });
  }

  testWidgets('„Gesundheit“ und „Erholung“ ohne Messwerte sagen, wo die Eingabe steht', (tester) async {
    final container = await _open(tester);
    final note = find.text('Deine Angabe von heute steht auf „Heute“ und im Morgenbericht.');
    final training = TrainingController()
      ..update(days: [], activities: [], profile: null, watchZones: null, overrides: const HeartRateOverrides());
    addTearDown(training.dispose);
    final navigator = Navigator.of(tester.element(find.byType(LiquidTabBar)));
    for (final screen in [const HealthScreen(), RecoveryScreen(controller: training, onRefresh: () async {})]) {
      container.read(coachSettingsProvider).morningChecks = const MorningCheckLog();
      unawaited(navigator.push(MaterialPageRoute<void>(builder: (_) => screen)));
      await _settle(tester);
      expect(note, findsNothing);
      container.read(coachSettingsProvider).morningChecks = exhausted(CalendarDay.today());
      await _settle(tester);
      expect(note, findsOneWidget);
      navigator.pop();
      await _settle(tester);
    }
  });

  testWidgets('„Gesundheit“ nennt die Eingabe auch neben Kacheln ohne Schlafwerte', (tester) async {
    final container = await _open(tester, measured: DailyMetrics(CalendarDay.today())..steps = 4000);
    container.read(coachSettingsProvider).morningChecks = exhausted(CalendarDay.today());
    unawaited(
      Navigator.of(tester.element(find.byType(LiquidTabBar)))
          .push(MaterialPageRoute<void>(builder: (_) => const HealthScreen())),
    );
    await _settle(tester);
    expect(find.byType(HealthWidgetCard), findsWidgets);
    expect(find.text('Deine Angabe von heute steht auf „Heute“ und im Morgenbericht.'), findsOneWidget);
  });

  for (final design in AppDesign.values) {
    testWidgets('Doppelte Schrift: Nach dem Speichern rollt „Heute“ zur Übersicht (${design.name})', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final container = await _open(tester, size: const Size(393, 852));
      await tester.runAsync(() => container.read(appDesignProvider.notifier).select(design));
      await _settle(tester);
      final position = tester
          .state<ScrollableState>(
            find.descendant(of: find.byType(TodayScreen), matching: find.byType(Scrollable)).first,
          )
          .position;
      final save = find.text('Speichern', skipOffstage: false);
      for (var step = 0; step < 30 && (save.evaluate().isEmpty || tester.getCenter(save).dy > 300); step++) {
        position.jumpTo(position.pixels + 80);
        await tester.pump();
      }
      final before = position.pixels;
      await _tap(tester, save);
      expect(_form, findsNothing);
      expect(position.pixels, lessThan(before));
      final top = tester.getTopLeft(find.byType(TodayOverview)).dy;
      expect(top, greaterThanOrEqualTo(tester.getBottomLeft(find.byType(AppBar)).dy - 1));
      expect(top, lessThan(400));
    });
  }

  testWidgets('Doppelte Schrift: Titel von „Jetzt dran“ brechen nicht im Wort', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _open(
      tester,
      size: const Size(320, 6000),
      prepare: (container) async => container.read(coachSettingsProvider).profile = _strengthDaily,
    );
    final titles = find.descendant(of: find.byType(NowSection), matching: find.byType(WholeWordsText));
    expect(titles, findsAtLeastNWidgets(2));
    for (final element in titles.evaluate()) {
      final title = element.widget as WholeWordsText;
      final text = find.descendant(of: find.byWidget(title), matching: find.byType(Text));
      final scaler = tester.widget<Text>(text).textScaler;
      expect(
        widestWordWidth(tester.element(text), title.text, title.style, scaler: scaler),
        lessThanOrEqualTo(tester.getSize(find.byWidget(title)).width + 0.5),
        reason: title.text,
      );
    }
  });

  testWidgets('320 pt mit doppelter Schrift: Stufen ohne Umbruch, groß genug, Auswahl angesagt', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final semantics = tester.ensureSemantics();
    await _open(tester, size: const Size(320, 6000));
    for (final feeling in MorningFeeling.values) {
      final chip = find.widgetWithText(ChoiceChip, feeling.label);
      expect(tester.getSize(chip).height, greaterThanOrEqualTo(44));
      final paragraph = tester.renderObject<RenderBox>(find.descendant(of: chip, matching: find.text(feeling.label)));
      final style = tester.widget<RichText>(find.descendant(of: chip, matching: find.byType(RichText)).last).text;
      final painter = TextPainter(text: style, textDirection: TextDirection.ltr, textScaler: const TextScaler.linear(2))
        ..layout();
      expect(paragraph.size.height, lessThan(painter.height * 1.5), reason: feeling.label);
      final data = tester.getSemantics(chip).getSemanticsData();
      expect(data.flagsCollection.isSelected.toBoolOrNull(), feeling == MorningFeeling.okay, reason: feeling.label);
    }
    for (final tooltip in ['Schlafdauer verringern', 'Schlafdauer erhöhen']) {
      expect(
        tester.getSize(find.ancestor(of: find.byTooltip(tooltip), matching: find.byType(IconButton))).shortestSide,
        greaterThanOrEqualTo(44),
      );
    }
    expect(find.bySemanticsLabel('Schlafdauer: 8 h 0 min'), findsOneWidget);
    expect(tester.takeException(), isNull);
    semantics.dispose();
  });

  test('Sicherung hin und zurück; ohne den Schlüssel bleibt sie lesbar', () async {
    final databases = [for (var index = 0; index < 3; index++) CoachDatabase(NativeDatabase.memory())];
    final stores = [for (final database in databases) await SettingsStore.open(database)];
    addTearDown(() async {
      for (final store in stores) {
        await store.close();
      }
      for (final database in databases) {
        await database.close();
      }
    });
    const day = CalendarDay(2026, 12, 28);
    DateTime clock() => DateTime(2026, 12, 28, 7);
    final log = const MorningCheckLog()
        .saving(const MorningCheck(day: day, sleepMinutes: 435, feeling: MorningFeeling.tired))
        .hiding(day);
    final old = await BackupService(databases[0], stores[0]).make();
    expect(old.settings.keys, isNot(contains('coach.morningChecks')));
    CoachSettings(stores[0], clock: clock).morningChecks = log;
    await stores[0].flush();
    final backup = AppBackup.decode((await BackupService(databases[0], stores[0]).make()).encoded());
    expect(backup.settings.keys, contains('coach.morningChecks'));

    await BackupService(databases[1], stores[1]).restore(backup);
    final restored = CoachSettings(stores[1], clock: clock).morningChecks;
    expect(restored.checks, log.checks);
    expect(restored.hiddenOn, day);
    final muchLater = CoachSettings(stores[1], clock: () => DateTime(2029, 1, 1));
    expect(muchLater.morningChecks.checks, isEmpty);
    final beforeEntry = CoachSettings(stores[1], clock: () => DateTime(2026, 12, 20));
    expect(beforeEntry.morningChecks.checks, isEmpty);
    await BackupService(databases[2], stores[2]).restore(AppBackup.decode(old.encoded()));
    expect(CoachSettings(stores[2], clock: clock).morningChecks.checks, isEmpty);
  });
}
