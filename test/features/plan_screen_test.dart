// Plan: Saisonplan Woche für Woche mit Einheit im Detail, eigene Woche mit Nachtragen und verpasster Einheit.
import 'dart:async';
import 'dart:io';

import 'package:aironludi/data/db/database.dart';
import 'package:aironludi/data/repositories/metrics_repository.dart';
import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/ai/coach_exchange.dart';
import 'package:aironludi/features/gym/active_workout_screen.dart';
import 'package:aironludi/features/gym/gym_providers.dart';
import 'package:aironludi/features/gym/workout_parts.dart';
import 'package:aironludi/features/indoor/indoor_screen.dart';
import 'package:aironludi/features/plan/my_week_screen.dart';
import 'package:aironludi/features/plan/plan_screen.dart';
import 'package:aironludi/features/training/training_controller.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/ui/components.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
import 'package:drift/drift.dart' show LazyDatabase;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import '../app_test.dart' show app;
import '../support/inter_font.dart';

final _schedule = SeasonSchedule.load(File('packages/coach_core/assets/season-plan.json').readAsStringSync())!;

Future<ProviderContainer> _openPlan(WidgetTester tester, UserProfile profile) async {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    await tester.runAsync(() => app(onboarded: true, overrides: [seasonScheduleProvider.overrideWithValue(_schedule)]))
        as Widget,
  );
  await tester.pumpAndSettle();
  final container = ProviderScope.containerOf(tester.element(find.byType(LiquidTabBar)));
  container.read(coachSettingsProvider).profile = profile;
  await tester.tap(find.descendant(of: find.byType(LiquidTabBar), matching: find.text('Training')));
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
  await tester.pumpAndSettle();
  await tester.scrollUntilVisible(find.text('Woche'), 200, scrollable: find.byType(Scrollable).first);
  await Scrollable.ensureVisible(tester.element(find.text('Woche')), alignment: 0.5);
  await tester.pumpAndSettle();
  await tester.tap(find.text('Woche'));
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
  await tester.pumpAndSettle();
  return container;
}

void main() {
  testWidgets('Saisonplan: Woche, Einheit, Saisonübersicht', (tester) async {
    await _openPlan(tester, UserProfile.seasonPlan);
    expect(find.byType(PlanScreen), findsOneWidget);
    expect(find.text('EINHEITEN'), findsOneWidget);
    expect(find.textContaining('KW '), findsOneWidget);

    // Woche weiter und zurück zu heute.
    final next = find.widgetWithIcon(IconButton, Icons.chevron_right);
    if (tester.widget<IconButton>(next).onPressed != null) {
      await tester.tap(next);
      await tester.pumpAndSettle();
      expect(find.text('Heute'), findsWidgets);
    }

    // Erste antippbare Einheit (manche Wochen beginnen mit einer Überschrift zum Wochenziel).
    final firstUnit = find
        .descendant(
          of: find.byType(PlanScreen),
          matching: find.byWidgetPredicate((widget) => widget is ListTile && widget.onTap != null),
        )
        .first;
    await tester.tap(firstUnit);
    await tester.pumpAndSettle();
    expect(find.byType(PlanUnitDetailScreen), findsOneWidget);
    expect(find.text('WORUM ES GEHT'), findsOneWidget);
    expect(tester.takeException(), isNull);
    Navigator.of(tester.element(find.byType(PlanUnitDetailScreen))).pop();
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Saison'));
    await tester.pumpAndSettle();
    expect(find.byType(SeasonOverviewSheet), findsOneWidget);
    await tester.tap(find.text('Fertig'));
    await tester.pumpAndSettle();
    expect(find.byType(SeasonOverviewSheet), findsNothing);
  });

  testWidgets('Wettkampf-Einheit abgelehnt: Die Seite zeigt sofort die Alternative', (tester) async {
    final container = await _openPlan(tester, UserProfile.seasonPlan);
    final settings = container.read(coachSettingsProvider);
    late PlanWeek week;
    late PlannedUnit unit;
    late String alternative;
    for (final candidate in _schedule.weeks) {
      final units = _schedule.units(candidate, config: settings.season).where((unit) => unit.isCompetition);
      if (units.isEmpty) continue;
      week = candidate;
      unit = units.first;
      alternative = _schedule
          .units(
            week,
            config: settings.season,
            decisions: {SeasonSchedule.decisionKey(week, unit.kind): PlannedUnitDecision.rejected},
          )
          .firstWhere((other) => other.kind == unit.kind)
          .detail;
      if (alternative != unit.detail) break;
    }
    unawaited(
      Navigator.of(tester.element(find.byType(PlanScreen))).push(
        MaterialPageRoute<void>(
          builder: (_) => PlanUnitDetailScreen(unit: unit, week: week),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(alternative), findsNothing);
    settings.competitionDecisions = {
      ...settings.competitionDecisions,
      SeasonSchedule.decisionKey(week, unit.kind): PlannedUnitDecision.rejected,
    };
    await tester.pumpAndSettle();
    expect(find.text(alternative), findsWidgets);
  });

  testWidgets('Aus der Einheit direkt starten: Gym-Vorschau, Workout in AIronQuads, Lauf aufzeichnen', (tester) async {
    final container = await _openPlan(tester, UserProfile.seasonPlan);
    final config = container.read(coachSettingsProvider).season;
    final week = _schedule.weeks.firstWhere((week) => week.zc == 'Z04' && week.q.isNotEmpty);
    final units = _schedule.units(week, config: config);
    Future<void> open(PlannedUnit unit) async {
      unawaited(
        Navigator.of(tester.element(find.byType(PlanScreen, skipOffstage: false))).push(
          MaterialPageRoute<void>(
            builder: (_) => PlanUnitDetailScreen(unit: unit, week: week),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    final gymUnit = units.firstWhere((unit) => unit.kind == PlannedUnitKind.gym);
    await open(gymUnit);
    await tester.tap(find.text('Training vorbereiten'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
    expect(find.byType(WorkoutPreviewScreen), findsOneWidget);
    final gym = container.read(gymControllerProvider);
    expect(gym.active, isNull);
    // Zurück ohne Start: wieder bei der Einheit, nicht auf der Gym-Seite.
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.byType(PlanUnitDetailScreen), findsOneWidget);
    await tester.tap(find.text('Training vorbereiten'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Training starten'));
    await tester.pumpAndSettle();
    expect(find.byType(ActiveWorkoutScreen), findsOneWidget);
    expect(gym.active!.workoutKey, gymUnit.gymWorkout!.key);
    gym.cancelActive();
    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.byType(ActiveWorkoutScreen))).popUntil((route) => route.isFirst);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Woche'));
    await tester.pumpAndSettle();

    await open(units.firstWhere((unit) => unit.kind == PlannedUnitKind.quality));
    // Laufen: mit dem Telefon aufzeichnen.
    expect(find.text('Lauf aufzeichnen'), findsOneWidget);
    Navigator.of(tester.element(find.byType(PlanUnitDetailScreen))).pop();
    await tester.pumpAndSettle();

    final bike = units.firstWhere((unit) => unit.kind == PlannedUnitKind.bike);
    await open(bike);
    await tester.tap(find.text('In AIronQuads fahren'));
    await tester.pumpAndSettle();
    expect(find.byType(IndoorScreen), findsOneWidget);
    final ride = find.byKey(const ValueKey('quads:workout-fahren'));
    expect(ride, findsOneWidget);
    // Ohne verbundenen Trainer kein Losfahren.
    expect(tester.widget<FilledButton>(ride).onPressed, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Wochenübersicht: Startknopf an Kraft- und Rad-Einheiten der laufenden Woche', (tester) async {
    await _openPlan(tester, UserProfile.seasonPlan);
    // Außerhalb der Saison zeigt die Seite keine laufende Woche.
    final week = _schedule.week(CalendarDay.today());
    if (week == null) return;
    final unit = _schedule
        .units(week, config: SeasonConfig())
        .where((unit) => unit.kind == PlannedUnitKind.gym)
        .firstOrNull;
    if (unit == null) return;
    final start = find.byTooltip('${unit.title}: Training vorbereiten');
    await tester.scrollUntilVisible(start, 200, scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(start);
    await tester.pumpAndSettle();
    await tester.tap(start);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
    expect(find.byType(WorkoutPreviewScreen), findsOneWidget);
  });

  testWidgets('Krafteinheit zeigt den geänderten Trainingsplan statt der Vorlage', (tester) async {
    final container = await _openPlan(tester, UserProfile.seasonPlan);
    final push = RoutineTemplates.gymBook.firstWhere((routine) => routine.name == WorkoutNames.push);
    push.items
      ..removeWhere((item) => item.exerciseID == 'plank')
      ..add(RoutineItem.fromExercise(ExerciseLibrary.byID['beinheben']!, sets: 2));
    final settings = container.read(coachSettingsProvider);
    settings.gym = settings.gym..routines = [push];
    final week = _schedule.weeks.firstWhere((week) => week.w == '2026-10-26');
    // Einheit ohne Routinen aufgebaut: Die Ansicht liest den aktuellen Plan aus den Einstellungen.
    final unit = _schedule
        .units(week, config: settings.season)
        .firstWhere((unit) => unit.kind == PlannedUnitKind.gym && unit.title == WorkoutNames.push);
    await tester.runAsync(() async {
      Navigator.of(tester.element(find.byType(PlanScreen))).push(
        MaterialPageRoute<void>(
          builder: (_) => PlanUnitDetailScreen(unit: unit, week: week),
        ),
      );
    });
    await tester.pumpAndSettle();
    final detail = find.byType(PlanUnitDetailScreen);
    expect(find.descendant(of: detail, matching: find.text('Beinheben')), findsOneWidget);
    expect(find.descendant(of: detail, matching: find.text('Planks')), findsNothing);
    expect(find.descendant(of: detail, matching: find.text('2 × 10–15')), findsOneWidget);
    expect(find.textContaining('Aus deinem Trainingsplan „Push“'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Schwimmen gekürzt mit Hinweis und Dauer, Rad mit Zwift-Workout', (tester) async {
    final container = await _openPlan(tester, UserProfile.seasonPlan);
    final settings = container.read(coachSettingsProvider);
    final effective = SeasonPlanRules.apply(_schedule, config: settings.season, settings: settings.seasonPlan);
    final week = effective.weeks.firstWhere((week) => week.w == '2027-03-15');
    final units = effective.units(week, config: settings.season);
    final swim = units.firstWhere((unit) => unit.kind == PlannedUnitKind.swim);
    expect(swim.adjustment, isNotNull);

    Future<void> open(PlannedUnit unit) async {
      await tester.runAsync(() async {
        Navigator.of(tester.element(find.byType(PlanScreen))).push(
          MaterialPageRoute<void>(
            builder: (_) => PlanUnitDetailScreen(unit: unit, week: week),
          ),
        );
      });
      await tester.pumpAndSettle();
    }

    await open(swim);
    expect(find.text('ANGEPASST'), findsOneWidget);
    expect(find.textContaining('Gekürzt auf den Zeitrahmen der Phase'), findsOneWidget);
    expect(find.textContaining('Gesamt 1600 m · ≈ '), findsOneWidget);
    expect(tester.takeException(), isNull);
    Navigator.of(tester.element(find.byType(PlanUnitDetailScreen))).pop();
    await tester.pumpAndSettle();

    final bike = units.firstWhere((unit) => unit.kind == PlannedUnitKind.bike && unit.zwiftCode != null);
    await open(bike);
    expect(find.text('Zwift-Workout'), findsOneWidget);
    expect(find.text('GAC ${bike.zwiftCode}'), findsOneWidget);
    expect(find.text('${settings.season.ftpWatts} W'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Meine Woche: Tage, Erklärung, Training nachtragen', (tester) async {
    const easyRun = SessionSlot(TrainingSport.run);
    final container = await _openPlan(
      tester,
      UserProfile(
        mode: ProfileMode.personal,
        onboardingDone: true,
        schedule: WeekSchedule([
          for (var day = 0; day < 7; day++) day.isEven ? const [easyRun] : const <SessionSlot>[],
        ]),
      ),
    );
    expect(find.byType(MyWeekScreen), findsOneWidget);

    // Mit Plan steht die Woche oben, der Import am Ende.
    expect(find.text('Wochenplan importieren').hitTestable(), findsNothing);
    await tester.scrollUntilVisible(
      find.text('Wochenplan importieren'),
      400,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Wochenplan importieren'));
    await tester.pumpAndSettle();
    expect(find.byType(CoachImportScreen), findsOneWidget);
    Navigator.of(tester.element(find.byType(CoachImportScreen))).pop();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.text('Mo'), -200, scrollable: find.byType(Scrollable).first);
    expect(find.text('Mo'), findsOneWidget);

    await tester.ensureVisible(find.text('Ausführlich').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ausführlich').first);
    await tester.pumpAndSettle();
    expect(find.byType(SessionGuideScreen), findsOneWidget);
    Navigator.of(tester.element(find.byType(SessionGuideScreen))).pop();
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Training nachtragen'));
    await tester.pumpAndSettle();
    expect(find.byType(ManualActivityScreen), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Bezeichnung (optional)'), 'Fußball');
    await tester.tap(find.text('Sichern'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
    final stored = await tester.runAsync(() => container.read(activityRepositoryProvider).all());
    expect(stored!.single.name, 'Fußball');
    expect(ManualActivity.isManual(stored.single.id), isTrue);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
    // Nachgetragen wird mit Beginn vor einer Stunde: Kurz nach Mitternacht am Montag liegt das in der Vorwoche.
    final today = CalendarDay.today();
    final monday = today.adding(-today.weekdayIndex);
    if (stored.single.day case final day? when day >= monday) {
      await tester.scrollUntilVisible(find.text('Fußball'), 300, scrollable: find.byType(Scrollable).first);
      expect(find.text('Fußball'), findsOneWidget);
    }

    // Entschiedene verpasste Einheiten: Einträge älter als zwei Wochen fallen heraus.
    final settings = container.read(coachSettingsProvider);
    settings.handledMissed = ['${today.adding(-20).iso}-0-run-easy'];
    MissedSessionSection.handle(settings, ['${today.iso}-0-run-easy']);
    expect(settings.handledMissed, ['${today.iso}-0-run-easy']);
  });
  for (final scale in [1.0, 1.4, 2.0]) {
    testWidgets('Saisonplan: Titel „Woche“ in einer anderen Woche bei 320 pt und Schrift $scale', (tester) async {
      await _openPlan(tester, UserProfile.seasonPlan);
      final next = find.widgetWithIcon(IconButton, Icons.chevron_right);
      final step = tester.widget<IconButton>(next).onPressed != null
          ? next
          : find.widgetWithIcon(IconButton, Icons.chevron_left);
      await tester.tap(step);
      await tester.pumpAndSettle();
      tester.view.physicalSize = const Size(960, 2100);
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpAndSettle();
      expect(find.descendant(of: find.byType(AppBar), matching: find.text('Heute')), findsOneWidget);
      final title = find.descendant(of: find.byType(AppBar), matching: find.text('Woche'));
      expect(tester.renderObject<RenderParagraph>(title).didExceedMaxLines, isFalse);
      expect(tester.getRect(title).height, greaterThanOrEqualTo(12));
    });
  }

  testWidgets('Meine Woche bei 360 pt und doppelter Schrift: keine Zeile läuft über', (tester) async {
    await tester.runAsync(loadInter);
    await _openPlan(
      tester,
      UserProfile(
        mode: ProfileMode.personal,
        onboardingDone: true,
        schedule: WeekSchedule([
          for (var day = 0; day < 7; day++) const [SessionSlot(TrainingSport.run)],
        ]),
      ),
    );
    tester.view.physicalSize = const Size(1080, 6000);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();
    expect(find.text('Ausführlich'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  Future<ProviderContainer> openManual(WidgetTester tester, {List<Override> overrides = const []}) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(await tester.runAsync(() => app(onboarded: true, overrides: overrides)) as Widget);
    await tester.pumpAndSettle();
    final navigator = Navigator.of(tester.element(find.byType(LiquidTabBar)), rootNavigator: true);
    unawaited(navigator.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('Darunter')))));
    await tester.pumpAndSettle();
    unawaited(navigator.push(MaterialPageRoute<void>(builder: (_) => const ManualActivityScreen())));
    await tester.pumpAndSettle();
    return ProviderScope.containerOf(tester.element(find.byType(ManualActivityScreen)));
  }

  testWidgets('Nachtragen: Doppeltipp auf „Sichern“ speichert einmal und schließt eine Seite', (tester) async {
    final container = await openManual(tester);
    await tester.tap(find.text('Sichern'));
    await tester.tap(find.text('Sichern'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
    final stored = await tester.runAsync(() => container.read(activityRepositoryProvider).all());
    expect(stored, hasLength(1));
    expect(find.text('Darunter'), findsOneWidget);
  });

  for (final leaves in [false, true]) {
    final how = leaves ? 'auch nach dem Verlassen' : 'die Seite bleibt offen';
    testWidgets('Nachtragen: Ein Fehler beim Speichern wird ohne Rohtext gemeldet, $how', (tester) async {
      final gate = Completer<void>();
      final broken = CoachDatabase(
        LazyDatabase(() async {
          await gate.future;
          throw StateError('Sqlite kaputt');
        }),
      );
      await openManual(tester, overrides: [activityRepositoryProvider.overrideWithValue(ActivityRepository(broken))]);
      await tester.tap(find.text('Sichern'));
      await tester.pump();
      expect(tester.widget<BarTextButton>(find.byType(BarTextButton)).onPressed, isNull);
      if (leaves) {
        Navigator.of(tester.element(find.byType(ManualActivityScreen))).pop();
        await tester.pump(const Duration(seconds: 1));
      }
      gate.complete();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pumpAndSettle();
      expect(
        find.text(
          leaves
              ? 'Das Training wurde nicht gespeichert. Trage es noch einmal nach.'
              : 'Nicht gespeichert. Tippe noch einmal auf Sichern.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Sqlite'), findsNothing);
      expect(find.byType(ManualActivityScreen), leaves ? findsNothing : findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  test('Fitnessalter steht auf Englisch mit englischer Einheit', () {
    final metrics = DailyMetrics(CalendarDay(2026, 10, 1))..fitnessAge = 31.5;
    String value() => TrainingController.tilesFor(latest: metrics, vo2Max: null, vo2MaxBike: null).single.value;
    expect(value(), '31,5 J.');
    L10n.language = AppLanguage.english;
    addTearDown(() => L10n.language = AppLanguage.german);
    expect(value(), '31.5 yrs');
  });
}
