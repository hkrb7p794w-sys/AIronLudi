import 'dart:io';

import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

final schedule = SeasonSchedule.load(File('assets/season-plan.json').readAsStringSync())!;

const base = CalendarDay(2026, 10, 12);
const marathon = CalendarDay(2027, 3, 15);
const almere = CalendarDay(2027, 5, 17);
const almereWeekdayRide = CalendarDay(2027, 8, 16);

const monday = 0;
const tuesday = 1;
const wednesday = 2;
const thursday = 3;
const friday = 4;
const saturday = 5;

TodayPlan plan(
  CalendarDay weekStart,
  int weekday, {
  TodayPlanDone done = const TodayPlanDone(),
  bool gymToday = false,
  IntensityShare? runZones,
  CompetitionDecisions decisions = const {},
}) {
  final today = weekStart.adding(weekday);
  return TodayPlan(
    schedule: schedule,
    config: SeasonConfig.standard,
    decisions: decisions,
    today: today,
    level: null,
    advice: '',
    done: done,
    gymDays: {if (gymToday) today},
    runZones: runZones,
  );
}

TodayPlanItem titled(List<TodayPlanItem> items, String title) => items.singleWhere((item) => item.title == title);

(PlannedUnitKind?, String?, bool) info(TodayPlanItem item) => (item.unitKind, item.workoutName, item.decisionOpen);

CompetitionDecisions decide(CalendarDay weekStart, PlannedUnitKind kind, PlannedUnitDecision decision) {
  final week = schedule.week(weekStart)!;
  return {SeasonSchedule.decisionKey(week, kind): decision};
}

void main() {
  group('Art der Einheit', () {
    test('Qualitätslauf und lockerer Lauf', () {
      final open = plan(base, monday).open;
      expect(info(titled(open, 'Qualitätslauf')), (PlannedUnitKind.quality, null, false));
      expect(info(titled(open, 'Lockerer Lauf (Z2)')), (PlannedUnitKind.easyRun, null, false));
    });

    test('Longrun', () {
      final long = titled(plan(marathon, saturday).items, 'Longrun (Sa oder So)');
      expect(long.unitKind, PlannedUnitKind.longRun);
      expect(long.workoutName, isNull);
    });

    test('Zwift und Zwift-Intervall', () {
      expect(info(titled(plan(base, saturday).items, 'Zwift (Sa oder So)')), (PlannedUnitKind.bike, null, false));
      expect(info(titled(plan(almere, monday).open, 'Zwift-Intervall')), (PlannedUnitKind.bike, null, false));
    });

    test('lange Radeinheit und Rad', () {
      final long = titled(plan(almere, saturday).items, 'Lange Radeinheit (Sa oder So)');
      expect(info(long), (PlannedUnitKind.bikeOptional, null, false));
      final ride = titled(plan(almereWeekdayRide, saturday).items, 'Rad');
      expect(info(ride), (PlannedUnitKind.bikeOptional, null, false));
    });

    test('Schwimmen ohne Krafteinheit', () {
      final swims = [plan(base, thursday).items, plan(base, tuesday, done: const TodayPlanDone(swim: 1)).items];
      for (final items in swims) {
        expect(info(titled(items, 'Schwimmen')), (PlannedUnitKind.swim, null, false));
      }
    });

    test('Schwimmen oder Lower', () {
      final item = titled(plan(base, tuesday).items, 'Schwimmen oder Lower');
      expect(info(item), (PlannedUnitKind.swim, WorkoutNames.lower, false));
    });

    test('Push, Pull, Pull & Push und Lower', () {
      final expected = {monday: 'Push', wednesday: 'Pull', friday: 'Pull & Push'};
      for (final MapEntry(key: weekday, value: name) in expected.entries) {
        expect(info(titled(plan(base, weekday).items, name)), (PlannedUnitKind.gym, name, false));
      }
      final lowerDays = [
        plan(base, tuesday, gymToday: true).items,
        plan(base, thursday, done: const TodayPlanDone(swim: 1)).items,
      ];
      for (final items in lowerDays) {
        expect(info(titled(items, 'Lower')), (PlannedUnitKind.gym, 'Lower', false));
      }
    });
  });

  group('Offene Wettkampf-Entscheidung', () {
    for (final (decision, isOpen) in [
      (PlannedUnitDecision.open, true),
      (PlannedUnitDecision.accepted, false),
      (PlannedUnitDecision.rejected, false),
    ]) {
      test('Qualitätslauf und „Noch 1 Lauf“: ${decision.rawValue}', () {
        final decisions = decide(marathon, PlannedUnitKind.quality, decision);
        final open = plan(marathon, monday, decisions: decisions).open;
        expect(titled(open, 'Qualitätslauf').decisionOpen, isOpen);
        expect(titled(open, 'Lockerer Lauf (Z2)').decisionOpen, isFalse);
        final single = plan(marathon, monday, done: const TodayPlanDone(run: 1), decisions: decisions).open;
        expect(info(titled(single, 'Noch 1 Lauf')), (null, null, isOpen));
      });

      test('Longrun: ${decision.rawValue}', () {
        final decisions = decide(marathon, PlannedUnitKind.longRun, decision);
        final items = plan(marathon, saturday, decisions: decisions).items;
        expect(titled(items, 'Longrun (Sa oder So)').decisionOpen, isOpen);
      });
    }
  });

  test('Ruhetag hat weder Art noch Krafteinheit', () {
    final rest = schedule.weeks.firstWhere((week) => week.ph == 'Regeneration').monday!;
    expect(info(titled(plan(rest, monday).items, 'Ruhetag')), (null, null, false));
  });

  test('Art, Krafteinheit und Entscheidung zählen für die Gleichheit', () {
    TodayPlanItem item({PlannedUnitKind? unitKind, String? workoutName, bool decisionOpen = false}) => TodayPlanItem(
      sport: TodayPlanSport.run,
      title: 'Lauf',
      caption: '',
      detail: '',
      unitKind: unitKind,
      workoutName: workoutName,
      decisionOpen: decisionOpen,
    );
    expect(item(), item());
    expect(item().hashCode, item().hashCode);
    expect(item(unitKind: PlannedUnitKind.easyRun), isNot(item()));
    expect(item(workoutName: 'Push'), isNot(item()));
    expect(item(decisionOpen: true), isNot(item()));
  });

  group('„Jetzt dran“', () {
    test('Saisonplan reicht die Angaben weiter', () {
      final items = TodayFocus.seasonItems(plan(base, tuesday));
      expect(items.single.unitKind, PlannedUnitKind.swim);
      expect(items.single.workoutName, 'Lower');
      expect(items.single.decisionOpen, isFalse);
      final long = TodayFocus.seasonItems(plan(marathon, saturday))
          .singleWhere((item) => item.title.startsWith('Long'));
      expect(long.unitKind, PlannedUnitKind.longRun);
      expect(long.decisionOpen, isTrue);
    });

    test('Wochenplan und Ausdauerplan haben keine Angaben', () {
      const day = CalendarDay(2026, 11, 24);
      final week = SessionMatcher.match(
        planned: [PlannedSession(day: day, slot: const SessionSlot(TrainingSport.strength))],
        activities: const [],
        today: day,
      );
      final endurance = TodayFocus.enduranceItems([
        PlanSlot(
          id: 'w3',
          day: day,
          week: 3,
          phase: EndurancePhase.build,
          baseline: const EnduranceWorkout(
            sport: EnduranceSport.run,
            type: EnduranceWorkoutType.threshold,
            title: 'Schwelle',
            minutes: 60,
            steps: [],
            load: 70,
          ),
        ),
      ]);
      final items = [...TodayFocus.personalItems(week, day), ...endurance];
      expect(items, hasLength(2));
      for (final item in items) {
        expect((item.unitKind, item.workoutName, item.decisionOpen), (null, null, false));
      }
    });
  });
}
