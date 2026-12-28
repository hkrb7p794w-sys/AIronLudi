import 'dart:convert';
import 'dart:io';

import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/gym/active_workout_screen.dart';
import 'package:aironludi/features/gym/gym_controller.dart';
import 'package:aironludi/features/gym/gym_providers.dart';
import 'package:aironludi/features/gym/gym_screen.dart';
import 'package:aironludi/features/indoor/indoor_screen.dart';
import 'package:aironludi/features/record/record_screen.dart';
import 'package:aironludi/features/today/now_views.dart';
import 'package:aironludi/features/today/plan_day_actions.dart';
import 'package:aironludi/features/today/today_start_button.dart';
import 'package:aironludi/features/today/week_overview.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/services/store/subscription_service.dart';
import 'package:aironludi/ui/components.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../app_test.dart' show app;
import '../screenshots/screenshots_test.dart' show loadFonts;

Future<void> _settle(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
  await tester.pumpAndSettle();
}

SeasonSchedule _scheduleWithCurrentWeek() {
  final json =
      jsonDecode(File('packages/coach_core/assets/season-plan.json').readAsStringSync()) as Map<String, Object?>;
  final week = (json['weeks']! as List).cast<Map<String, Object?>>().firstWhere((week) => week['w'] == '2027-03-15');
  final today = CalendarDay.today();
  return SeasonSchedule.fromJson({
    ...json,
    'weeks': [
      {...week, 'qw': null, 'w': today.adding(-today.weekdayIndex).iso},
    ],
  })!;
}

Future<ProviderContainer> _launch(
  WidgetTester tester,
  List<TrainingSport> sports, {
  Size size = const Size(1170, 6000),
  double textScale = 1,
  int? readiness,
  AppAccess access = AppAccess.everything,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 3;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final widget = (await tester.runAsync(() async {
    final widget = await app(
      onboarded: true,
      overrides: [appAccessProvider.overrideWithValue(access)],
    ) as UncontrolledProviderScope;
    if (readiness != null) {
      await widget.container
          .read(metricsRepositoryProvider)
          .merge(DailyMetrics(CalendarDay.today())..trainingReadiness = readiness.toDouble());
    }
    return widget;
  }))!;
  await tester.pumpWidget(widget);
  await tester.pumpAndSettle();
  final container = widget.container;
  final profile = UserProfile(mode: ProfileMode.personal, onboardingDone: true, sports: sports);
  profile.schedule = profile.schedule.withSlots([
    for (final sport in sports) SessionSlot(sport),
  ], Weekday.of(CalendarDay.today()));
  container.read(coachSettingsProvider).profile = profile;
  await _settle(tester);
  return container;
}

Finder _filled(String label) => find.ancestor(
  of: find.descendant(of: find.byType(TodayStartButton), matching: find.text(label)),
  matching: find.byWidgetPredicate((widget) => widget is FilledButton),
);

bool _isTonal(WidgetTester tester, Finder button) {
  final widget = tester.widget<FilledButton>(button);
  final scheme = Theme.of(tester.element(button)).colorScheme;
  return widget.style?.backgroundColor?.resolve({}) == scheme.secondaryContainer;
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await _settle(tester);
}

Future<void> _back(WidgetTester tester) async {
  final element = tester.element(find.byType(LiquidTabBar, skipOffstage: false));
  Navigator.of(element, rootNavigator: true).popUntil((route) => route.isFirst);
  for (final navigator in find.byType(Navigator, skipOffstage: false).evaluate().toList().reversed) {
    if (navigator case StatefulElement(:final NavigatorState state) when navigator.mounted) {
      state.popUntil((route) => route.isFirst);
    }
  }
  await _settle(tester);
}

void _expectNoBrokenWords(WidgetTester tester) {
  final texts = find.descendant(of: find.byType(TodayStartButton), matching: find.byType(RichText));
  for (final element in texts.evaluate()) {
    final paragraph = element.renderObject! as RenderParagraph;
    final text = paragraph.text.toPlainText(includeSemanticsLabels: false);
    for (final word in RegExp(r'[A-Za-zÄÖÜäöüß]+').allMatches(text)) {
      final boxes = paragraph.getBoxesForSelection(TextSelection(baseOffset: word.start, extentOffset: word.end));
      expect({for (final box in boxes) box.top.round()}, hasLength(1), reason: '„${word[0]}“ in „$text“ umbrochen');
    }
  }
}

Future<void> _showActions(WidgetTester tester, CalendarDay day, {Weekday? suggested}) async {
  Navigator.of(tester.element(find.byType(NowSection)))
      .push(
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(
            body: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: Alignment.centerRight,
                  child: PlanDayActions(day: day, suggested: suggested),
                ),
              ],
            ),
          ),
        ),
      )
      .ignore();
  await _settle(tester);
}

void main() {
  testWidgets('Kraft: gefüllter Knopf über die ganze Breite führt in die Vorschau', (tester) async {
    final container = await _launch(tester, [TrainingSport.strength]);
    final button = _filled('Training vorbereiten');
    expect(button, findsOneWidget);
    expect(_isTonal(tester, button), isFalse);
    expect(tester.getSize(button).height, greaterThanOrEqualTo(50));
    expect(tester.getSize(button).width, tester.getSize(find.byType(TodayStartButton)).width - 32);
    await _tap(tester, button);
    expect(find.byType(GymScreen), findsOneWidget);
    expect(container.read(gymControllerProvider).active, isNull);
  });

  testWidgets('Lauf: „Lauf aufzeichnen“ öffnet die Aufzeichnung, Zeile klappt weiter auf', (tester) async {
    await _launch(tester, [TrainingSport.run]);
    final row = find.byType(FocusItemRow);
    final closed = tester.getSize(row).height;
    await _tap(tester, row);
    expect(tester.getSize(row).height, greaterThan(closed));
    await _tap(tester, _filled('Lauf aufzeichnen'));
    expect(find.byType(RecordScreen), findsOneWidget);
  });

  testWidgets('Rad: großer Knopf für den letzten Ort, Textknopf für den anderen, Ort wird gemerkt', (tester) async {
    final container = await _launch(tester, [TrainingSport.bike]);
    final settings = container.read(coachSettingsProvider);
    expect(_filled('AIronQuads öffnen'), findsOneWidget);
    final other = find.widgetWithText(TextButton, 'Ausfahrt aufzeichnen');
    expect(tester.getSize(other).height, greaterThanOrEqualTo(44));
    await _tap(tester, other);
    expect(find.byType(RecordScreen), findsOneWidget);
    expect(settings.lastBikePlace, 'outdoor');
    await _back(tester);

    expect(_filled('Ausfahrt aufzeichnen'), findsOneWidget);
    await _tap(tester, find.widgetWithText(TextButton, 'AIronQuads öffnen'));
    expect(find.byType(IndoorScreen), findsOneWidget);
    expect(settings.lastBikePlace, 'indoor');
  });

  testWidgets('Pause: „Trotzdem starten“ ist tonal, Ziel und zweiter Rad-Knopf bleiben', (tester) async {
    await _launch(tester, [TrainingSport.bike, TrainingSport.strength], readiness: 10);
    final buttons = _filled('Trotzdem starten');
    expect(buttons, findsNWidgets(2));
    expect(_isTonal(tester, buttons.first), isTrue);
    expect(_isTonal(tester, buttons.last), isTrue);
    for (final item in tester.widgetList<FocusItemRow>(find.byType(FocusItemRow))) {
      expect(find.bySemanticsLabel('Trotzdem starten: ${item.item.title}'), findsOneWidget);
    }
    expect(find.widgetWithText(TextButton, 'Ausfahrt aufzeichnen'), findsOneWidget);
    await _tap(tester, buttons.first);
    expect(find.byType(IndoorScreen), findsOneWidget);
  });

  testWidgets('Laufende Gym-Einheit: „Gym fortsetzen“ bleibt bei Pause hervorgehoben', (tester) async {
    final container = await _launch(tester, [TrainingSport.run, TrainingSport.strength], readiness: 10);
    final gym = container.read(gymControllerProvider);
    gym.startWorkout(gym.plan.workouts.first);
    await _settle(tester);
    final resume = _filled('Gym fortsetzen');
    expect(_isTonal(tester, resume), isFalse);
    expect(_isTonal(tester, _filled('Trotzdem starten')), isTrue);
    await _tap(tester, resume);
    expect(find.byType(ActiveWorkoutScreen), findsOneWidget);
    gym.cancelActive();
    await tester.pumpAndSettle();
  });

  testWidgets('Laufende Gym-Einheit ist ohne Pause auch an zweiter Stelle gefüllt', (tester) async {
    final container = await _launch(tester, [TrainingSport.run, TrainingSport.strength]);
    final gym = container.read(gymControllerProvider);
    gym.startWorkout(gym.plan.workouts.first);
    await _settle(tester);
    expect(_isTonal(tester, _filled('Gym fortsetzen')), isFalse);
    expect(_isTonal(tester, _filled('Lauf aufzeichnen')), isTrue);
    gym.cancelActive();
    await tester.pumpAndSettle();
  });

  testWidgets('Zwei Einheiten: nur der erste Knopf ist gefüllt', (tester) async {
    await _launch(tester, [TrainingSport.run, TrainingSport.strength]);
    expect(_isTonal(tester, _filled('Lauf aufzeichnen')), isFalse);
    expect(_isTonal(tester, _filled('Training vorbereiten')), isTrue);
  });

  testWidgets('Schon gelaufen: kein Lauf-Knopf mehr, die anderen bleiben', (tester) async {
    final container = await _launch(tester, [TrainingSport.run, TrainingSport.strength]);
    expect(_filled('Lauf aufzeichnen'), findsOneWidget);
    final today = CalendarDay.today();
    await tester.runAsync(
      () => container
          .read(activityRepositoryProvider)
          .upsert(
            GarminActivity(9001)
              ..typeKey = 'running'
              ..startLocal = '${today.iso} 00:05:00'
              ..durationSeconds = 60,
          ),
    );
    await tester.pump(const Duration(seconds: 1));
    await _settle(tester);
    expect(_filled('Lauf aufzeichnen'), findsNothing);
    expect(find.byType(TodayStartButton), findsOneWidget);
  });

  testWidgets('Schwimmen: kein Knopf und kein Platzhalter', (tester) async {
    await _launch(tester, [TrainingSport.swim]);
    expect(find.byType(FocusItemRow), findsOneWidget);
    expect(find.byType(TodayStartButton), findsNothing);
  });

  testWidgets('Doppelte Schrift auf 320 pt: Knöpfe und Menü passen', (tester) async {
    await tester.runAsync(loadFonts);
    await _launch(
      tester,
      [TrainingSport.bike, TrainingSport.run, TrainingSport.strength],
      size: const Size(960, 9000),
      textScale: 2,
      readiness: 10,
    );
    expect(tester.takeException(), isNull);
    expect(find.byType(TodayStartButton), findsNWidgets(3));
    for (final button in [..._filled('Trotzdem starten').evaluate()]) {
      expect((button.renderObject! as RenderBox).size.height, greaterThanOrEqualTo(50));
    }
    _expectNoBrokenWords(tester);
    final menu = find.byTooltip('Einheit ändern');
    expect(tester.getSize(menu).height, greaterThanOrEqualTo(44));
    expect(tester.getSize(menu).width, greaterThanOrEqualTo(44));
    await _tap(tester, menu);
    expect(find.text('Diese Woche auslassen'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Ohne Abo: Schloss am kleinen Rad-Knopf passt auch mit doppelter Schrift auf 320 pt', (tester) async {
    await tester.runAsync(loadFonts);
    await _launch(
      tester,
      [TrainingSport.bike],
      size: const Size(960, 9000),
      textScale: 2,
      access: const AppAccess(edition: AppEdition.store, plan: AppPlan.free),
    );
    expect(tester.takeException(), isNull);
    expect(_filled('Ausfahrt aufzeichnen'), findsOneWidget);
    final lock = find.descendant(of: find.byType(TodayStartButton), matching: find.byIcon(Icons.lock_outline));
    expect(lock, findsOneWidget);
    expect(tester.getRect(find.byType(TodayStartButton)).contains(tester.getBottomRight(lock)), isTrue);
    _expectNoBrokenWords(tester);
  });

  testWidgets('Saisonplan: offene Läufe haben ein Startsymbol, Ausfälle keines', (tester) async {
    tester.view.physicalSize = const Size(1170, 6000);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final schedule = _scheduleWithCurrentWeek();
    await tester.pumpWidget(
      await tester.runAsync(() => app(onboarded: true, overrides: [seasonScheduleProvider.overrideWithValue(schedule)]))
          as Widget,
    );
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(tester.element(find.byType(LiquidTabBar)));
    container.read(coachSettingsProvider).profile = UserProfile.seasonPlan;
    await _settle(tester);
    final open = find.descendant(
      of: find.byType(SeasonOpenSections),
      matching: find.byWidgetPredicate(
        (widget) => widget is IconButton && (widget.tooltip ?? '').endsWith(': Lauf aufzeichnen'),
      ),
    );
    expect(open, findsWidgets);
    expect(tester.getSize(open.first).height, greaterThanOrEqualTo(44));
    await _tap(tester, open.first);
    expect(find.byType(RecordScreen), findsOneWidget);
    await _back(tester);

    final rows = find.descendant(of: find.byType(SeasonOpenSections), matching: find.byType(TodayItemRow));
    expect(rows, findsWidgets);
    await tester.runAsync(
      () => container
          .read(activityRepositoryProvider)
          .upsert(
            GarminActivity(9002)
              ..typeKey = 'running'
              ..startLocal = '${CalendarDay.today().iso} 00:05:00'
              ..durationSeconds = 60,
          ),
    );
    await tester.pump(const Duration(seconds: 1));
    await _settle(tester);
    expect(rows, findsWidgets);
    final remaining = tester.widgetList<TodayItemRow>(rows).map((row) => row.item);
    expect(remaining.every((item) => item.sport == TodayPlanSport.run && !item.done && !item.decisionOpen), isTrue);
    expect(open, findsNothing);

    final settings = container.read(coachSettingsProvider);
    final today = CalendarDay.today();
    final plan = TodayPlan(
      schedule: schedule,
      config: settings.season,
      decisions: settings.competitionDecisions,
      today: today.adding(6 - today.weekdayIndex),
      level: RecoveryLevel.pause,
      advice: '',
      done: const TodayPlanDone(),
      gymDays: const {},
      runZones: null,
    );
    expect(plan.skipped, isNotEmpty);
    Navigator.of(tester.element(find.byType(SeasonOpenSections)))
        .push(
          MaterialPageRoute<void>(
            builder: (_) => Scaffold(
              body: SingleChildScrollView(child: SeasonOpenSections(today: plan)),
            ),
          ),
        )
        .ignore();
    await _settle(tester);
    final skippedRows = find.descendant(
      of: find.ancestor(of: find.text('FÄLLT DIESE WOCHE AUS'), matching: find.byType(FormSection)),
      matching: find.byType(TodayItemRow),
    );
    expect(skippedRows, findsNWidgets(plan.skipped.length));
    expect(find.descendant(of: skippedRows, matching: find.byType(IconButton)), findsNothing);
  });

  testWidgets('Menü „…“: zweites Menü öffnet am Knopf, empfohlener Tag zuerst', (tester) async {
    final monday = CalendarDay.today().adding(7 - CalendarDay.today().weekdayIndex);
    final container = await _launch(tester, [TrainingSport.swim]);
    final settings = container.read(coachSettingsProvider);
    final profile = settings.profile;
    profile.schedule = profile.schedule.withSlots(const [SessionSlot(TrainingSport.run)], Weekday.monday);
    settings.profile = profile;
    final options = PlanMoveAdvisor.options(
      Weekday.monday,
      schedule: settings.schedule(monday),
      profile: settings.profile,
      today: monday,
    );
    expect(options.length, greaterThan(1));
    final suggested = options.last;
    await _showActions(tester, monday, suggested: suggested);

    final menu = find.byTooltip('Einheit ändern');
    final button = tester.getRect(menu);
    await _tap(tester, menu);
    await _tap(tester, find.text('Verschieben'));
    final entries = find.byType(PopupMenuItem<Weekday>);
    final first = find.descendant(of: entries.first, matching: find.byType(Text));
    expect(tester.widget<Text>(first).data, '${suggested.long} (empfohlen)');
    expect(find.textContaining('(empfohlen)'), findsOneWidget);
    final width = tester.view.physicalSize.width / tester.view.devicePixelRatio;
    expect(tester.getRect(entries.first).center.dx, greaterThan(width / 2));
    expect(tester.getRect(entries.first).right, greaterThanOrEqualTo(button.left));
  });

  testWidgets('Menü „…“ ist ohne Eintrag nicht zu sehen', (tester) async {
    final monday = CalendarDay.today().adding(7 - CalendarDay.today().weekdayIndex);
    final container = await _launch(tester, [TrainingSport.swim]);
    final settings = container.read(coachSettingsProvider);
    final profile = settings.profile;
    profile.schedule = profile.schedule.withSlots(const [], Weekday.monday);
    settings.profile = profile;
    await _showActions(tester, monday);
    expect(find.byType(PlanDayActions), findsOneWidget);
    expect(find.byTooltip('Einheit ändern'), findsNothing);
    expect(tester.getSize(find.byType(PlanDayActions)).height, 0);
  });
}
