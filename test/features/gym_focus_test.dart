import 'dart:async';

import 'package:aironludi/features/gym/active_workout_screen.dart';
import 'package:aironludi/features/gym/gym_controller.dart';
import 'package:aironludi/features/gym/gym_providers.dart';
import 'package:aironludi/features/gym/workout_parts.dart';
import 'package:aironludi/features/today/today_screen.dart';
import 'package:aironludi/platform/notifications.dart';
import 'package:aironludi/services/health/health_writer.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/services/reminders/reminder_service.dart';
import 'package:aironludi/ui/exercise_figure.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import '../app_test.dart' show app;
import '../support/inter_font.dart';

final class _WaitingWriter implements WorkoutSaving {
  final release = Completer<void>();

  @override
  Future<bool> get isAvailable async => true;

  @override
  Future<void> save(GymSession session) => release.future;
}

/// Fokus-Karte der Live-Einheit: Gewicht, Wiederholungen und „Satz erledigt“ sind ohne Scrollen bedienbar.
void main() {
  setUpAll(loadInter);

  Future<GymController> open(
    WidgetTester tester,
    Size size,
    FakeViewPadding insets, {
    List<Override> overrides = const [],
  }) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = size
      ..padding = insets
      ..viewPadding = insets;
    addTearDown(tester.view.reset);
    final root = await tester.runAsync(() => app(onboarded: true, overrides: overrides)) as UncontrolledProviderScope;
    await tester.pumpWidget(root);
    await tester.pumpAndSettle();
    final gym = root.container.read(gymControllerProvider)
      ..startEmpty()
      // Langer Name über zwei Zeilen und hoher Kabelturm, wie auf dem Bild der Rückmeldung.
      ..addExercise(ExerciseLibrary.byID['rudern_kabel']!)
      ..addExercise(ExerciseLibrary.byID['bankdruecken']!);
    gym.active!.exercises.first.name = 'Enges Rudern am Kabel Sitzend';
    // Im Reiter öffnen: Die Reiterleiste bleibt sichtbar und nimmt Platz weg, wie auf dem Gerät.
    Navigator.of(tester.element(find.byType(TodayScreen)))
        .push(MaterialPageRoute<void>(builder: (_) => const ActiveWorkoutScreen()));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(LiquidTabBar).hitTestable(), findsOneWidget);
    return gym;
  }

  /// Unterkante der Eingabe gegen die Unterkante des Scrollbereichs.
  void expectVisible(WidgetTester tester) {
    final area = tester.getRect(
      find.descendant(of: find.byType(FocusCard), matching: find.byType(SingleChildScrollView)).first,
    );
    for (final icon in [Icons.remove, Icons.add]) {
      expect(find.byIcon(icon), findsNWidgets(2));
      for (var index = 0; index < 2; index++) {
        final button = tester.getRect(find.byIcon(icon).at(index)).inflate(12);
        expect(button.bottom, lessThanOrEqualTo(area.bottom), reason: '$icon unter dem Rand');
        expect(button.top, greaterThanOrEqualTo(area.top));
      }
    }
  }

  for (final (name, size, insets, motion) in const [
    ('iPhone 15', Size(393, 852), FakeViewPadding(top: 59, bottom: 34), true),
    ('iPhone SE', Size(375, 667), FakeViewPadding(top: 20), false),
    ('Android klein', Size(360, 640), FakeViewPadding(top: 24), false),
  ]) {
    testWidgets('$name: Eingabe ohne Scrollen, auch in der Pause', (tester) async {
      final gym = await open(tester, size, insets);
      expectVisible(tester);
      expect(find.text('Satz erledigt').hitTestable(), findsOneWidget);
      if (motion) {
        expect(tester.getSize(find.byType(ExerciseFigure)).height, greaterThan(110));
      }
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('Satz erledigt'));
      await tester.pump(const Duration(seconds: 1));
      expect(gym.restEndsAt, isNotNull);
      expectVisible(tester);
      expect(tester.takeException(), isNull);
      gym.cancelActive();
      await tester.pump();
    });
  }

  testWidgets('andere Übung gewählt: die Karte beginnt wieder oben', (tester) async {
    final gym = await open(tester, const Size(393, 852), const FakeViewPadding(top: 59, bottom: 34));
    await tester.drag(find.byType(FocusCard), const Offset(0, -300));
    await tester.pump();
    gym.focus(gym.active!.exercises.last.id);
    await tester.pump();
    await tester.pump();
    expectVisible(tester);
    gym.cancelActive();
    await tester.pump();
  });

  Future<GymController> openPhone(WidgetTester tester, {List<Override> overrides = const []}) =>
      open(tester, const Size(393, 852), const FakeViewPadding(top: 59, bottom: 34), overrides: overrides);

  Future<void> close(WidgetTester tester, GymController gym) async {
    gym.cancelActive();
    await tester.pump();
  }

  void useUnits(UnitSystem system) {
    Units.system = system;
    addTearDown(() => Units.system = UnitSystem.metric);
  }

  for (final (system, column, spoken) in const [
    (UnitSystem.metric, '80 × 8', 'Zuletzt 80 kg × 8'),
    (UnitSystem.imperial, '176,4 × 8', 'Zuletzt 176,4 lb × 8'),
  ]) {
    testWidgets('Spalte „Zuletzt“: ${system.name}', (tester) async {
      final gym = await openPhone(tester);
      useUnits(system);
      final bench = ExerciseLibrary.byID['bankdruecken']!;
      gym.sessions = [
        GymSession(
          workoutKey: null,
          title: 'Krafttraining',
          start: DateTime(2026, 10, 1, 12),
          exercises: [
            LoggedExercise(
              exerciseID: bench.id,
              name: bench.name,
              group: bench.group,
              sets: [LoggedSet(reps: 8, weightKg: 80)],
            ),
          ],
        ),
      ];
      gym.focus(gym.active!.exercises.last.id);
      await tester.pump();
      await tester.tap(find.text('Liste'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text(column, skipOffstage: false), findsOneWidget);
      expect(find.bySemanticsLabel(spoken, skipOffstage: false), findsOneWidget);
      await close(tester, gym);
    });
  }

  for (final (system, labels) in const [
    (
      UnitSystem.metric,
      ['Langhantel 20 kg', 'Langhantel 15 kg', 'SZ-Stange 10 kg', 'Trap Bar 25 kg', 'Kurze Stange 7,5 kg'],
    ),
    (UnitSystem.imperial, ['45 lb', '35 lb', '25 lb', '15 lb']),
  ]) {
    testWidgets('Stangenmenü: ${system.name}', (tester) async {
      final gym = await openPhone(tester);
      useUnits(system);
      final bench = gym.active!.exercises.last;
      gym
        ..setWeight(Units.toKilograms(135), set: 0, of: bench.id)
        ..focus(bench.id);
      await tester.pump();
      await tester.pump();
      await tester.tap(find.byTooltip('Optionen für Bankdrücken'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.textContaining('Stange: '));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      final options = tester.widgetList<SimpleDialogOption>(find.byType(SimpleDialogOption));
      expect([for (final option in options) (option.child! as Text).data], labels);
      await tester.tap(find.text(labels.first));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      if (system == UnitSystem.imperial) {
        final settings = ProviderScope.containerOf(tester.element(find.byType(FocusCard)));
        expect(settings.read(coachSettingsProvider).gym.bars[bench.exerciseID], PlateCalculator.poundBars.first);
        expect(find.text('135 lb · Stange 45 lb · Je Seite: 45 lb', skipOffstage: false), findsOneWidget);
      }
      await close(tester, gym);
    });
  }

  testWidgets('Aufwärmsätze während der Haltezeit: die Stoppuhr bleibt bedienbar', (tester) async {
    final gym = await openPhone(tester);
    gym.addExercise(ExerciseLibrary.byID['farmers_walk_kurzhanteln']!);
    final carry = gym.active!.exercises.last;
    gym
      ..setWeight(30, set: 0, of: carry.id)
      ..focus(carry.id)
      ..startHold(set: 0, of: carry.id)
      ..insertWarmUp(carry.id, level: null);
    await tester.pump();
    expect(gym.hold!.set, greaterThan(0));
    await tester.tap(find.text('Stopp – Zeit übernehmen'));
    await tester.pump();
    expect(gym.active!.exercises.last.sets.where((set) => set.done).single.kind, SetKind.working);
    await close(tester, gym);
  });

  testWidgets('Zusammenfassung sofort schließen: kein Fehler, Erinnerungen werden neu geplant', (tester) async {
    final writer = _WaitingWriter();
    final center = FakeNotificationCenter();
    final gym = await openPhone(
      tester,
      overrides: [
        workoutWriterProvider.overrideWithValue(writer),
        notificationCenterProvider.overrideWithValue(center),
      ],
    );
    Future<void> settle() async {
      for (var round = 0; round < 4; round++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 500));
      }
    }

    gym
      ..complete(set: 0, of: gym.active!.exercises.first.id)
      ..skipRest();
    await tester.pump();
    await tester.tap(find.text('Beenden'));
    await settle();
    await tester.tap(find.text('Nur abgehakte speichern'));
    await settle();
    final result = find.descendant(of: find.byType(WorkoutResultView), matching: find.byType(Scrollable)).first;
    final position = tester.state<ScrollableState>(result).position;
    position.jumpTo(position.maxScrollExtent);
    await tester.pump();
    await tester.tap(find.text('Fertig'));
    await settle();
    expect(find.byType(ActiveWorkoutScreen), findsNothing);
    const outdated = '${ReminderService.identifierPrefix}alt';
    center.pending[outdated] = const LocalNotification(
      id: outdated,
      title: '',
      body: '',
      day: CalendarDay(2026, 10, 1),
      hour: 7,
      minute: 0,
    );
    writer.release.complete();
    await settle();
    expect(tester.takeException(), isNull);
    expect(center.pending, isNot(contains(outdated)));
  });
}
