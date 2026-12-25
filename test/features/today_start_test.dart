import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:aironludi/app/user_providers.dart';
import 'package:aironludi/data/db/database.dart';
import 'package:aironludi/data/settings/coach_settings.dart';
import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/endurance/endurance_controller.dart';
import 'package:aironludi/features/gym/active_workout_screen.dart';
import 'package:aironludi/features/gym/gym_controller.dart';
import 'package:aironludi/features/gym/gym_providers.dart';
import 'package:aironludi/features/gym/gym_screen.dart';
import 'package:aironludi/features/gym/workout_parts.dart';
import 'package:aironludi/features/indoor/indoor_screen.dart';
import 'package:aironludi/features/plan/start_unit.dart';
import 'package:aironludi/features/plan/today_start.dart';
import 'package:aironludi/features/record/record_screen.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../app_test.dart' show app;

const _marathonWeek = '2027-03-15';
const _rampWeek = '2027-03-29';
const _rideWeek = '2027-06-07';

SeasonSchedule _scheduleWithCurrentWeek(String source, Map<String, Object?> changes) {
  final json =
      jsonDecode(File('packages/coach_core/assets/season-plan.json').readAsStringSync()) as Map<String, Object?>;
  final week = (json['weeks']! as List).cast<Map<String, Object?>>().firstWhere((week) => week['w'] == source);
  final today = CalendarDay.today();
  return SeasonSchedule.fromJson({
    ...json,
    'weeks': [
      {...week, ...changes, 'w': today.adding(-today.weekdayIndex).iso},
    ],
  })!;
}

TodayPlanItem _seasonItem(
  TodayPlanSport sport, {
  PlannedUnitKind? kind,
  String? workout,
  bool done = false,
  bool decisionOpen = false,
}) => TodayPlanItem(
  sport: sport,
  title: 'Einheit',
  caption: '',
  detail: '',
  done: done,
  unitKind: kind,
  workoutName: workout,
  decisionOpen: decisionOpen,
);

TodayFocusItem _focusItem(TrainingSport? sport, {SessionStatus? status = SessionStatus.open, String id = 'plan'}) =>
    TodayFocusItem(
      id: id,
      sport: sport,
      title: 'Einheit',
      target: '',
      demanding: false,
      status: status,
      chip: '',
      detail: '',
    );

final class _Probe {
  _Probe(this.tester, this.container);

  final WidgetTester tester;
  final ProviderContainer container;

  static const pageKey = ValueKey('probe');

  Future<void> settle() async {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
  }

  Future<TodayStart?> _show(TodayStart? Function(WidgetRef ref) resolve) async {
    final navigator = Navigator.of(tester.element(find.byType(LiquidTabBar, skipOffstage: false)), rootNavigator: true)
      ..popUntil((route) => route.isFirst);
    TodayStart? start;
    unawaited(
      navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(
            key: pageKey,
            body: Consumer(
              builder: (context, ref, _) {
                start = resolve(ref);
                return Center(
                  child: TextButton(onPressed: () => start?.primary.start(context), child: const Text('Los')),
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return start;
  }

  Future<TodayStart?> focus(TodayFocusItem item, {bool ranToday = false}) =>
      _show((ref) => TodayStart.ofFocus(item, ref, ranToday: ranToday));

  Future<TodayStart?> season(TodayPlanItem item, {bool ranToday = false}) async {
    final start = await _show((ref) => TodayStart.ofSeason(item, ref, ranToday: ranToday));
    final sameFromFocus = await focus(TodayFocus.seasonItem(item), ranToday: ranToday);
    expect(sameFromFocus?.primary.label, start?.primary.label);
    expect(sameFromFocus?.secondary?.label, start?.secondary?.label);
    return start;
  }

  Future<void> tapStart() async {
    await tester.tap(find.text('Los'));
    await settle();
  }

  Future<void> goBack() async {
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
  }
}

Future<_Probe> _launch(
  WidgetTester tester, {
  ProfileMode mode = ProfileMode.personal,
  String week = _marathonWeek,
  Map<String, Object?> changes = const {},
}) async {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final schedule = _scheduleWithCurrentWeek(week, changes);
  await tester.pumpWidget(
    await tester.runAsync(() => app(onboarded: true, overrides: [seasonScheduleProvider.overrideWithValue(schedule)]))
        as Widget,
  );
  await tester.pumpAndSettle();
  final container = ProviderScope.containerOf(tester.element(find.byType(LiquidTabBar)));
  container.read(coachSettingsProvider).profile = mode == ProfileMode.season
      ? UserProfile.seasonPlan
      : UserProfile(mode: ProfileMode.personal, onboardingDone: true);
  await tester.pumpAndSettle();
  return _Probe(tester, container);
}

RecordScreen _record(UnitStart? start) => start!.open() as RecordScreen;

IndoorScreen _indoor(UnitStart? start) => start!.open() as IndoorScreen;

EndurancePlan _useEndurancePlan(_Probe probe) =>
    probe.container.read(enduranceControllerProvider).plan = TrainingPlanEngine.generate(
      TrainingPlanRequest(
        username: probe.container.read(currentUserProvider).username,
        mode: PlanningMode.period,
        sports: const [EnduranceSport.run, EnduranceSport.bike, EnduranceSport.swim],
        start: CalendarDay.today(),
        weeklyMinutes: 420,
        days: Weekday.values,
        longDay: Weekday.sunday,
        weeks: 4,
        thresholds: const AthleteThresholds(ftpWatts: 200, runThresholdPace: 270, swimCss: 110),
      ),
      now: DateTime.now(),
    );

void main() {
  group('Saisonplan', () {
    testWidgets('Kraft öffnet die Vorschau der genannten Einheit, Abbrechen führt zurück', (tester) async {
      final probe = await _launch(tester, mode: ProfileMode.season);
      final start = await probe.season(
        _seasonItem(TodayPlanSport.strength, kind: PlannedUnitKind.gym, workout: WorkoutNames.pull),
      );
      expect(start!.primary.label, 'Training vorbereiten');
      expect(start.secondary, isNull);
      await probe.tapStart();
      expect(tester.widget<WorkoutPreviewScreen>(find.byType(WorkoutPreviewScreen)).draft.title, WorkoutNames.pull);
      expect(probe.container.read(gymControllerProvider).active, isNull);
      await probe.goBack();
      expect(find.byKey(_Probe.pageKey), findsOneWidget);
      expect(find.byType(GymScreen), findsNothing);
    });

    testWidgets('Schwimmen oder Lower startet Lower, Schwimmen allein nichts', (tester) async {
      final probe = await _launch(tester, mode: ProfileMode.season);
      await probe.season(_seasonItem(TodayPlanSport.swim, kind: PlannedUnitKind.swim, workout: WorkoutNames.lower));
      await probe.tapStart();
      expect(tester.widget<WorkoutPreviewScreen>(find.byType(WorkoutPreviewScreen)).draft.title, WorkoutNames.lower);
      expect(await probe.season(_seasonItem(TodayPlanSport.swim, kind: PlannedUnitKind.swim)), isNull);
    });

    testWidgets('Lauf mit den Schritten der Einheit, „Noch 1 Lauf“ frei', (tester) async {
      final probe = await _launch(tester, mode: ProfileMode.season);
      Future<RecordScreen> run(PlannedUnitKind? kind) async =>
          _record((await probe.season(_seasonItem(TodayPlanSport.run, kind: kind)))?.primary);

      final quality = await run(PlannedUnitKind.quality);
      expect(quality.sport, TrackSport.run);
      expect(quality.workout!.name, contains('Marathontempo 10 km'));
      expect(quality.workout!.steps.any((step) => step.meters == 10000), isTrue);
      final easy = await run(PlannedUnitKind.easyRun);
      expect(easy.workout!.steps.any((step) => step.seconds == 50 * 60), isTrue);
      expect((await run(PlannedUnitKind.longRun)).workout!.name, contains('Longrun'));
      final open = await run(null);
      expect((open.sport, open.workout), (TrackSport.run, null));
    });

    testWidgets('Abgelehnter Wettkampf-Lauf: Schritte der Alternative', (tester) async {
      final probe = await _launch(tester, mode: ProfileMode.season);
      final settings = probe.container.read(coachSettingsProvider);
      final week = probe.container.read(seasonScheduleProvider)!.weeks.single;
      settings.competitionDecisions = {
        SeasonSchedule.decisionKey(week, PlannedUnitKind.quality): PlannedUnitDecision.rejected,
      };
      final start = await probe.season(_seasonItem(TodayPlanSport.run, kind: PlannedUnitKind.quality));
      final workout = _record(start?.primary).workout;
      expect(workout, isNotNull);
      expect(workout!.name, isNot(contains('Marathontempo')));
    });

    testWidgets('Einheit ohne lesbare Schritte: freier Lauf', (tester) async {
      final probe = await _launch(tester, mode: ProfileMode.season, changes: {'e': 'nach Gefühl'});
      final start = await probe.season(_seasonItem(TodayPlanSport.run, kind: PlannedUnitKind.easyRun));
      final run = _record(start?.primary);
      expect((run.sport, run.workout), (TrackSport.run, null));
    });

    testWidgets('Rad drinnen öffnet die Vorschau des Workouts, draußen frei', (tester) async {
      final probe = await _launch(tester, mode: ProfileMode.season);
      final start = await probe.season(_seasonItem(TodayPlanSport.bike, kind: PlannedUnitKind.bike));
      expect((start!.primary.place, start.secondary!.place), (BikePlace.indoor, BikePlace.outdoor));
      expect(start.primary.label, 'In AIronQuads fahren');
      expect(_indoor(start.primary).openPlan!.workout, isNotNull);
      expect(_indoor(start.primary).openPlan!.caption, startsWith('Heute · '));
      final outdoor = _record(start.secondary);
      expect((outdoor.sport, outdoor.workout), (TrackSport.bike, null));
      await probe.tapStart();
      expect(find.byType(IndoorScreen), findsOneWidget);
      expect(find.byKey(const ValueKey('quads:workout-fahren')), findsOneWidget);
    });

    testWidgets('Rad ohne Workout öffnet die Startseite von AIronQuads', (tester) async {
      final ride = await _launch(tester, mode: ProfileMode.season, week: _rideWeek);
      final long = await ride.season(_seasonItem(TodayPlanSport.bike, kind: PlannedUnitKind.bikeOptional));
      expect(long!.primary.label, 'AIronQuads öffnen');
      expect(_indoor(long.primary).openPlan, isNull);
      expect(long.secondary!.place, BikePlace.outdoor);
      await ride.tapStart();
      expect(find.byType(IndoorScreen), findsOneWidget);
      expect(find.byKey(const ValueKey('quads:workout-fahren')), findsNothing);
    });

    testWidgets('FTP-Test der Woche öffnet die Startseite von AIronQuads', (tester) async {
      final probe = await _launch(tester, mode: ProfileMode.season, week: _rampWeek);
      final start = await probe.season(_seasonItem(TodayPlanSport.bike, kind: PlannedUnitKind.bike));
      expect(start!.primary.label, 'AIronQuads öffnen');
      expect(_indoor(start.primary).openPlan!.rampTest, isTrue);
      await probe.tapStart();
      expect(find.byKey(const ValueKey('quads:workout-fahren')), findsNothing);
    });

    testWidgets('Kein Start: erledigt, Ruhetag, offene Entscheidung, schon gelaufen', (tester) async {
      final probe = await _launch(tester, mode: ProfileMode.season);
      final run = _seasonItem(TodayPlanSport.run, kind: PlannedUnitKind.easyRun);
      expect(await probe.season(run), isNotNull);
      expect(await probe.season(run, ranToday: true), isNull);
      final bike = _seasonItem(TodayPlanSport.bike, kind: PlannedUnitKind.bike);
      expect(await probe.season(bike, ranToday: true), isNotNull);
      for (final item in [
        _seasonItem(TodayPlanSport.rest),
        _seasonItem(TodayPlanSport.run, kind: PlannedUnitKind.quality, decisionOpen: true),
        _seasonItem(TodayPlanSport.run, kind: PlannedUnitKind.quality, done: true),
        _seasonItem(TodayPlanSport.bike, kind: PlannedUnitKind.bike, done: true),
        _seasonItem(TodayPlanSport.strength, kind: PlannedUnitKind.gym, workout: WorkoutNames.push, done: true),
      ]) {
        expect(await probe.season(item), isNull, reason: '$item');
      }
    });
  });

  group('Eigener Wochenplan', () {
    testWidgets('Kraft öffnet die Vorschau der nächsten Routine, Abbrechen führt zurück', (tester) async {
      final probe = await _launch(tester);
      final settings = probe.container.read(coachSettingsProvider);
      final routines = RoutineTemplates.gymBook.take(2).toList();
      settings.gym = settings.gym..routines = routines;
      final gym = probe.container.read(gymControllerProvider);
      final trained = gym.draftRoutine(routines.first)..start = DateTime.now().subtract(const Duration(days: 2));
      unawaited(probe.container.read(gymRepositoryProvider).save(trained));
      await probe.settle();
      final start = await probe.focus(_focusItem(TrainingSport.strength));
      expect(start!.primary.label, 'Training vorbereiten');
      await probe.tapStart();
      expect(tester.widget<WorkoutPreviewScreen>(find.byType(WorkoutPreviewScreen)).draft.title, routines.last.name);
      await probe.goBack();
      expect(find.byKey(_Probe.pageKey), findsOneWidget);
      expect(gym.active, isNull);
    });

    testWidgets('Kraft ohne Routinen öffnet die Gym-Seite', (tester) async {
      final probe = await _launch(tester);
      await probe.focus(_focusItem(TrainingSport.strength));
      await probe.tapStart();
      expect(find.byType(GymScreen), findsOneWidget);
      expect(find.byType(WorkoutPreviewScreen), findsNothing);
      expect(find.text('Freies Training'), findsOneWidget);
    });

    testWidgets('Lauf und Rad ohne Workout, andere Sportarten ohne Start', (tester) async {
      final probe = await _launch(tester);
      final run = _record((await probe.focus(_focusItem(TrainingSport.run)))?.primary);
      expect((run.sport, run.workout), (TrackSport.run, null));
      expect(await probe.focus(_focusItem(TrainingSport.run), ranToday: true), isNull);
      final bike = await probe.focus(_focusItem(TrainingSport.bike));
      expect(_indoor(bike?.primary).openPlan, isNull);
      expect(_record(bike?.secondary).sport, TrackSport.bike);
      for (final sport in [null, ...TrainingSport.values]) {
        if (const [TrainingSport.run, TrainingSport.bike, TrainingSport.strength].contains(sport)) continue;
        expect(await probe.focus(_focusItem(sport)), isNull, reason: '$sport');
      }
    });

    testWidgets('Erledigt, teilweise erledigt und ersetzt ohne Start, verpasst mit', (tester) async {
      final probe = await _launch(tester);
      for (final sport in const [TrainingSport.run, TrainingSport.bike, TrainingSport.strength]) {
        for (final status in const [SessionStatus.done, SessionStatus.partial, SessionStatus.substituted]) {
          expect(await probe.focus(_focusItem(sport, status: status)), isNull, reason: '$sport $status');
        }
        expect(await probe.focus(_focusItem(sport, status: SessionStatus.missed)), isNotNull);
      }
    });

    testWidgets('Zuletzt genutzter Ort steht vorn, Unbekanntes gilt als drinnen', (tester) async {
      final probe = await _launch(tester);
      final settings = probe.container.read(coachSettingsProvider);
      Future<(BikePlace?, BikePlace?)> places() async {
        final start = await probe.focus(_focusItem(TrainingSport.bike));
        return (start!.primary.place, start.secondary?.place);
      }

      expect(await places(), (BikePlace.indoor, BikePlace.outdoor));
      settings.lastBikePlace = 'outdoor';
      expect(await places(), (BikePlace.outdoor, BikePlace.indoor));
      settings.lastBikePlace = 'indoor';
      expect(await places(), (BikePlace.indoor, BikePlace.outdoor));
      settings.lastBikePlace = 'mond';
      expect(await places(), (BikePlace.indoor, BikePlace.outdoor));
    });
  });

  for (final mode in ProfileMode.values) {
    testWidgets('Laufende Gym-Einheit: fortsetzen trotz erledigtem Satz (${mode.name})', (tester) async {
      final probe = await _launch(tester, mode: mode);
      final gym = probe.container.read(gymControllerProvider);
      gym.startWorkout(gym.plan.workouts.first);
      gym.active!.exercises.first.sets.first.done = true;
      final start = mode == ProfileMode.season
          ? await probe.season(
              _seasonItem(TodayPlanSport.strength, kind: PlannedUnitKind.gym, workout: WorkoutNames.push, done: true),
            )
          : await probe.focus(_focusItem(TrainingSport.strength, status: SessionStatus.done));
      expect(start!.primary.label, 'Gym fortsetzen');
      expect((await probe.focus(_focusItem(TrainingSport.bike)))!.primary.place, BikePlace.indoor);
      await probe.focus(_focusItem(TrainingSport.strength, status: SessionStatus.done));
      final session = gym.active!.id;
      await probe.tapStart();
      expect(find.byType(ActiveWorkoutScreen), findsOneWidget);
      expect(gym.active!.id, session);
      gym.cancelActive();
      await tester.pumpAndSettle();
    });

    testWidgets('Ausdauerplan: Schritte und Watt der Einheit (${mode.name})', (tester) async {
      final probe = await _launch(tester, mode: mode);
      final plan = _useEndurancePlan(probe);
      PlanSlot slot(EnduranceSport sport) => plan.slots.firstWhere(
        (slot) => slot.current.sport == sport && !slot.current.isRest && slot.status == SlotStatus.planned,
      );
      TodayFocusItem item(PlanSlot slot) => TodayFocus.enduranceItems([slot]).single;

      final run = slot(EnduranceSport.run);
      final guided = _record((await probe.focus(item(run)))?.primary);
      expect((guided.sport, guided.workout!.name), (TrackSport.run, run.current.title));
      expect(guided.workout!.steps, hasLength(TrackWorkout.ofEndurance(run.current)!.steps.length));
      expect(await probe.focus(item(run), ranToday: true), isNull);

      final bike = slot(EnduranceSport.bike);
      final ride = await probe.focus(item(bike));
      expect(_indoor(ride?.primary).openPlan!.title, bike.current.title);
      expect(_indoor(ride?.primary).openPlan!.workout, isNotNull);
      final outdoor = _record(ride?.secondary);
      expect((outdoor.sport, outdoor.workout!.name), (TrackSport.bike, bike.current.title));

      expect(await probe.focus(item(slot(EnduranceSport.swim))), isNull);
      bike.status = SlotStatus.completed;
      expect(await probe.focus(item(bike)), isNull);
    });
  }

  test('Zuletzt genutzter Ort bleibt gespeichert und gehört zur Sicherung', () async {
    final db = CoachDatabase(NativeDatabase.memory());
    final store = await SettingsStore.open(db);
    final settings = CoachSettings(store);
    expect(settings.lastBikePlace, isNull);
    var notified = 0;
    settings.addListener(() => notified += 1);
    settings.lastBikePlace = BikePlace.outdoor.name;
    expect(notified, 1);
    await Future<void>.delayed(Duration.zero);
    final reopened = await SettingsStore.open(db);
    expect(CoachSettings(reopened).lastBikePlace, 'outdoor');
    expect(reopened.backedUp.keys, contains('coach.lastBikePlace'));
    await reopened.close();
    await store.close();
    await db.close();
  });
}
