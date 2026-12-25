import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

void main() {
  setUp(() => L10n.language = AppLanguage.english);
  tearDown(() => L10n.language = AppLanguage.german);

  final german = RegExp('[äöüßÄÖÜ]');

  test('Workout-Bibliothek: Namen, Zweck und Suche auf Englisch', () {
    for (final entry in WorkoutLibrary.all) {
      expect(entry.workout.label, isNot(matches(german)));
      expect(englishCatalog.values, contains(entry.purpose));
      expect(entry.workout.toTrainer(ftp: 200).title, entry.workout.label);
    }
    expect(WorkoutLibrary.filter(query: 'threshold').map((entry) => entry.workout.id), contains('bib-schwelle-70'));
    expect(WorkoutLibrary.all.first.workout.toJson()['title'], 'Beine lockern 30 min');
  });

  test('Ansagen in ganzen englischen Wörtern', () {
    const segment = TrainerSegment(seconds: 330, startWatts: 250, kind: WorkoutStepKind.interval, cadence: 95);
    expect(RideCues.segment(segment), 'Effort: 5 minutes 30 seconds, 250 watts, cadence 95.');
    expect(RideCues.summary(watts: 200, remainingMeters: 5500), '5.5 kilometres to go, 200 watts.');
    expect(RideCues.spoken('Drink 6 % (Maurten)'), 'Drink 6 per cent');
  });

  test('Rennen: Land, Etappe und Suche in beiden Sprachen', () {
    final kraichgau = RaceCourses.byId('ironman-703-kraichgau')!;
    expect(kraichgau.location, 'Bad Schönborn, Germany');
    expect(kraichgau.region, RaceRegion.europe);
    expect(RaceCourses.search('Germany'), contains(kraichgau));
    expect(RaceCourses.search('Deutschland'), contains(kraichgau));
    final stage = RaceCourses.byId('tour-de-france-2027-1')!;
    expect(stage.label, 'Tour de France 2027, stage 1');
    expect(stage.stageFacts, '184 km, flat');
    expect(RaceCourses.groups, contains(stage.group));
    for (final course in RaceCourses.all) {
      expect(RaceCourses.groups, contains(course.group));
      expect(englishCatalog.keys, isNot(contains(course.location.split(', ').last)), reason: course.id);
    }
  });

  test('Workout als Text: englische Wörter und das Beispiel', () {
    final example = WorkoutText.parse(WorkoutText.example);
    expect(example.isComplete, isTrue);
    expect(example.title, 'Threshold 3 × 8');
    L10n.language = AppLanguage.german;
    final germanExample = WorkoutText.parse(WorkoutText.example);
    L10n.language = AppLanguage.english;
    expect(example.blocks.map((block) => block.toJson()), germanExample.blocks.map((block) => block.toJson()));

    final words = WorkoutText.parse('warm-up 10 minutes\n2 times 8 minutes threshold + 90 seconds rest\n1 hour easy');
    expect(words.isComplete, isTrue, reason: '${words.problems}');
    expect(words.blocks[1].repeat, 2);
    expect(words.blocks[1].steps.last.kind, WorkoutStepKind.recovery);
    expect(words.blocks[2].seconds, 3600);
    expect(WorkoutText.parse('10 min').problems.single.message, startsWith('“10 min” needs a target'));
  });

  test('Trittfrequenz aus einer englischen Notiz', () {
    const workout = EnduranceWorkout(
      sport: EnduranceSport.bike,
      type: EnduranceWorkoutType.endurance,
      title: 'Ride',
      minutes: 1,
      load: 1,
      steps: [
        EnduranceStep(kind: WorkoutStepKind.interval, zone: IntensityZone.endurance, seconds: 60, note: '105 rpm'),
      ],
    );
    expect(TrainerWorkout.fromEndurance(workout, ftp: 200)!.segments.single.cadence, 105);
  });

  test('Zonen heißen im Radsport Endurance und Tempo', () {
    expect(
      [for (var zone = 1; zone <= 7; zone++) PowerZones.name(zone)],
      [
        'Recovery', 'Endurance', 'Tempo', 'Threshold', 'VO2max', 'Anaerobic', 'Sprint', //
      ],
    );
  });

  test('Startzeit eines Events', () {
    final now = DateTime(2026, 12, 18, 12);
    expect(SquadEvent.startLabel(DateTime(2026, 12, 18, 18, 30), now: now), 'Today, 18:30');
    expect(SquadEvent.startLabel(DateTime(2026, 12, 20, 9), now: now), 'Sun 20 Dec, 9:00');
    expect(SquadEvent.waitLabel(7200, now: now), 'Starts today at 14:00');
  });
}
