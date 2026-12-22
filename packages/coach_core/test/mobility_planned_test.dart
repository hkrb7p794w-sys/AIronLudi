// Mobility passend zur geplanten Einheit und zum nächsten Wettkampf statt fester Reihenfolge (Wunsch vom 21.12.2026).
import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

void main() {
  final today = CalendarDay(2026, 12, 21);

  MobilityRoutine routine({
    MobilityContext context = MobilityContext.preTraining,
    Map<ActivitySport, double> planned = const {},
    MobilityRace? race,
    Map<ActivitySport, double> done = const {},
    int minutes = 5,
  }) => MobilityPlanner.routine(
    context: context,
    minutes: minutes,
    recentSets: const {},
    enduranceMinutes: done,
    results: const [],
    plannedMinutes: planned,
    race: race,
  );

  test('Heute Schwimmen geplant: Schultern und Brustwirbelsäule vorn, Grund wird genannt', () {
    final result = routine(planned: {ActivitySport.swim: 45});
    expect(result.focus, unorderedEquals([MobilityArea.shoulders, MobilityArea.thoracicSpine]));
    expect(result.reasons.first, contains('Heute geplant: Schwimmen 45 min'));
    expect(result.blocks.every((block) => block.drill.style == DrillStyle.dynamic), isTrue);
  });

  test('Ohne andere Gründe bestimmt der nächste Wettkampf die Schwerpunkte', () {
    final goals = [
      KnownGoal(name: 'Marathon', day: today.adding(60), event: EnduranceEvent.marathon),
      KnownGoal(name: 'Challenge Almere', day: today.adding(200), event: EnduranceEvent.triMiddle),
    ];
    final race = MobilityRace.next(goals, today: today)!;
    expect((race.name, race.weeks), ('Marathon', 9));
    expect(race.sports, [ActivitySport.run]);
    final result = routine(race: race, context: MobilityContext.restDay);
    expect(result.focus, [MobilityArea.ankles, MobilityArea.hips]);
    expect(result.reasons.first, contains('Wettkampf „Marathon“ in 9 Wochen'));
  });

  test('Triathlon: Regionen mehrerer Disziplinen zählen mehrfach', () {
    final race = MobilityRace.next([
      KnownGoal(name: 'Challenge Almere', day: today.adding(30), event: EnduranceEvent.triMiddle),
    ], today: today)!;
    final result = routine(race: race, context: MobilityContext.restDay, minutes: 10);
    expect(
      result.focus,
      unorderedEquals([MobilityArea.hipFlexors, MobilityArea.hamstrings, MobilityArea.thoracicSpine]),
    );
  });

  test('Wettkampf zu weit weg oder ohne Art zählt nicht; Absolviertes geht dem Wettkampf vor', () {
    expect(
      MobilityRace.next([
        KnownGoal(name: 'Fern', day: today.adding(MobilityRace.maxWeeks * 7 + 1), event: EnduranceEvent.marathon),
        KnownGoal(name: 'Ohne Art', day: today.adding(10), event: null),
      ], today: today),
      isNull,
    );
    final race = MobilityRace(name: 'Marathon', weeks: 9, sports: const [ActivitySport.run]);
    final result = routine(race: race, done: {ActivitySport.swim: 60});
    expect(result.focus, unorderedEquals([MobilityArea.shoulders, MobilityArea.thoracicSpine]));
  });
}
