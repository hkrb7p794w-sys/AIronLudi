// Rad-Workouts aus der Antwort einer externen KI direkt als eigene Workouts für AIronQuads (Entscheidung vom
// 21.12.2026, docs/decisions.md).
import 'dart:io';

import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

void main() {
  ImportPreview preview(String body, {UserProfile? profile, SeasonExchange? season}) => CoachImport.preview(
    '```ironludi\n{"modell": "Claude", $body}\n```',
    profile: profile ?? UserProfile(),
    equipment: Equipment.gym,
    custom: [],
    season: season,
    now: DateTime(2027, 1, 5, 12),
  );

  const sweetSpot =
      '{"titel": "Sweet Spot 3×12", "begruendung": "Mehr Zeit an der Schwelle", "schritte": ['
      '{"art": "warmup", "min": 10, "ftp": 0.5, "ftp_bis": 0.75}, {"n": 3, "schritte": [{"min": 12, "ftp": 0.88, '
      '"ftp_bis": 0.92}, {"art": "erholung", "min": 4, "ftp": 0.55}]}, {"art": "ausklang", "min": 8, "ftp": 0.6, '
      '"ftp_bis": 0.4}]}';

  test('rad_workouts werden eigene Workouts in % FTP, Rampen beim Aufwärmen und Ausklang', () {
    final result = preview('"rad_workouts": [$sweetSpot]');
    expect(result.corrections, isEmpty);
    expect(result.isEmpty, isFalse);
    final imported = result.bikeWorkouts.single;
    expect(imported.title, 'Sweet Spot 3×12');
    expect(imported.id, 'ki-sweet-spot-3x12');
    expect(imported.reason, 'Mehr Zeit an der Schwelle');
    final workout = imported.workout;
    expect(workout.totalSeconds, (10 + 3 * 16 + 8) * 60);
    final warmup = workout.blocks.first.steps.single;
    expect((warmup.kind, warmup.value, warmup.endValue), (WorkoutStepKind.warmup, 50, 75));
    final main = workout.blocks[1];
    expect(main.repeat, 3);
    expect(
      (main.steps.first.kind, main.steps.first.value, main.steps.first.endValue),
      (WorkoutStepKind.interval, 90, null),
    );
    expect(main.steps.last.kind, WorkoutStepKind.recovery);
    // Ausklang fällt von 60 auf 40 % FTP.
    final cooldown = workout.blocks.last.steps.single;
    expect((cooldown.value, cooldown.endValue), (60, 40));
    expect(BikeWorkoutImport.summary(workout), '66 min · 3×12 min @ 90 % FTP');
    // Fahrbar bei jeder FTP.
    expect(workout.toTrainer(ftp: 250).segments.first.startWatts, 125);

    final selection = ImportSelection.defaults(result, existing: []);
    expect(selection.bikeWorkouts, {'ki-sweet-spot-3x12'});
    expect(CoachImport.hasChanges(result, selection: selection), isTrue);
  });

  test('Übernehmen ersetzt ein gleichnamiges Workout und behält dessen Kennung', () {
    final result = preview(
      '"rad_workouts": [$sweetSpot, {"titel": "Z2 locker", "schritte": [{"min": 60, "ftp": 0.65}]}]',
    );
    final own = CustomWorkout(
      id: 'w1',
      title: 'sweet spot 3×12',
      blocks: [CustomBlock.single(const CustomStep(kind: WorkoutStepKind.interval, seconds: 600, value: 80))],
    );
    final other = CustomWorkout(id: 'w2', title: 'Eigenes', blocks: own.blocks);
    final selection = ImportSelection.defaults(result, existing: []);
    final saved = CoachImport.applyBikeWorkouts(result, selection: selection, existing: [own, other]);
    expect(saved.map((workout) => workout.id), ['w1', 'w2', 'ki-z2-locker']);
    expect(saved.first.title, 'Sweet Spot 3×12');
    expect(saved.first.totalSeconds, 66 * 60);
    // Abgewählt bleibt alles, wie es war.
    selection.bikeWorkouts.clear();
    expect(CoachImport.applyBikeWorkouts(result, selection: selection, existing: [own]), [own]);
    expect(CoachImport.hasChanges(result, selection: selection), isFalse);
  });

  test('Unlesbares und Grenzen fallen mit Hinweis weg, doppelte Titel nur einmal', () {
    final result = preview(
      '"rad_workouts": [{"titel": "Ohne Schritte"}, {"schritte": [{"min": 10, "ftp": 0.6}]}, '
      '{"titel": "Zu hart", "schritte": [{"min": 5, "ftp": 2.5}]}, '
      '{"titel": "Zu viele", "schritte": [{"n": 40, "schritte": [{"min": 1, "ftp": 1.2}]}]}, $sweetSpot, $sweetSpot]',
    );
    expect(result.bikeWorkouts.map((item) => item.title), ['Sweet Spot 3×12']);
    expect(result.corrections, hasLength(4));
    expect(result.corrections[2], contains('30–200 % FTP'));
    expect(result.corrections[3], contains('Wiederholungen 1–30'));
  });

  test('Eigene Rad-Schritte im Saisonplan landen zusätzlich in der Bibliothek', () {
    final schedule = SeasonSchedule.load(File('assets/season-plan.json').readAsStringSync())!;
    final season = SeasonExchange(
      base: schedule,
      config: SeasonConfig.standard,
      settings: SeasonPlanSettings(),
      today: CalendarDay(2027, 1, 5),
    );
    final result = preview(
      '"saisonplan": {"aenderungen": [{"woche": "2027-01-11", "einheit": "rad", "titel": "Sweet Spot 4×8", '
      '"begruendung": "Frischer", "schritte": [{"art": "warmup", "min": 10, "ftp": 0.5, "ftp_bis": 0.75}, {"n": 4, '
      '"schritte": [{"min": 8, "ftp": 0.88, "ftp_bis": 0.92}, {"art": "erholung", "min": 4, "ftp": 0.55}]}, '
      '{"art": "ausklang", "min": 5, "ftp": 0.45, "ftp_bis": 0.65}]}, '
      '{"woche": "2027-01-18", "einheit": "rad", "zwift": "Z07"}]}',
      profile: UserProfile(mode: ProfileMode.season),
      season: season,
    );
    expect(result.seasonChanges, hasLength(2));
    final library = result.bikeWorkouts.single;
    expect(library.title, 'Sweet Spot 4×8');
    expect(library.fromSeasonPlan, isTrue);
    expect(library.reason, 'Frischer');
    expect(library.workout.totalSeconds, 63 * 60);
  });

  test('Die Anleitung für die KI beschreibt rad_workouts', () {
    final input = CoachExportInput(
      profile: UserProfile(),
      schedule: WeekSchedule(),
      routines: [],
      custom: [],
      equipment: Equipment.gym,
      metrics: [],
      activities: [],
      gym: [],
      meals: [],
      weights: [],
    );
    final example = CoachExport.instructions(input).join('\n');
    expect(example, contains('"rad_workouts"'));
    expect(example, contains('Eigene Workouts'));
  });
}
