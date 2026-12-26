import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

final today = CalendarDay.tryParse('2026-12-20')!;
CalendarDay day(String iso) => CalendarDay.tryParse(iso)!;

var _id = 0;

GarminActivity activity(String type, String iso, {double km = 0, double minutes = 60, double climb = 0}) =>
    GarminActivity(++_id)
      ..typeKey = type
      ..startLocal = '$iso 08:00:00'
      ..durationSeconds = minutes * 60
      ..distanceMeters = km * 1000
      ..elevationGain = climb;

TrophyCollection earn(List<GarminActivity> activities, {TrophyInputs? inputs}) => TrophyCollection.empty.updated(
  TrophyProgress.compute(inputs ?? TrophyInputs(today: today, activities: activities)),
);

void main() {
  group('Katalog', () {
    test('Kennungen eindeutig, jede Disziplin mit genau einem Platin', () {
      expect(TrophyCatalog.byID.length, TrophyCatalog.all.length);
      for (final area in TrophyArea.values) {
        final trophies = TrophyCatalog.of(area);
        expect(trophies.where((trophy) => trophy.tier == TrophyTier.platinum), hasLength(1), reason: '$area');
        expect(trophies.length, greaterThan(3), reason: '$area');
      }
    });

    test('Kennungen passen zum Worker und enthalten alle bisherigen Abzeichen', () {
      final pattern = RegExp(r'^[a-z]+(?:\.[a-z0-9_]+){1,3}$');
      for (final trophy in TrophyCatalog.all) {
        expect(pattern.hasMatch(trophy.id) && trophy.id.length <= 40, isTrue, reason: trophy.id);
      }
      expect(
        TrophyCatalog.byID.keys,
        containsAll([
          'workout.1', 'workout.10', 'workout.50', 'workout.100', 'streak.7', 'streak.30', 'streak.100', //
          'plan.1', 'plan.4', 'plan.12', 'meals.7', 'meals.30', 'friends.1', 'friends.5', 'challenge.1', //
          'challenge.5', 'level.5', 'level.10',
        ]),
      );
    });

    test('innerhalb einer Messgröße steigen Ziel und Stufe gemeinsam', () {
      for (final metric in TrophyMetric.values.where((metric) => metric != TrophyMetric.platinum)) {
        final trophies = TrophyCatalog.all.where((trophy) => trophy.metric == metric).toList();
        expect(trophies, isNotEmpty, reason: '$metric');
        for (var i = 1; i < trophies.length; i++) {
          expect(trophies[i].target, greaterThan(trophies[i - 1].target));
          expect(trophies[i].tier.index, greaterThanOrEqualTo(trophies[i - 1].tier.index));
        }
      }
    });
  });

  test('jeder Name und jede Bedingung hat eine englische Fassung', () {
    final before = L10n.language;
    addTearDown(() => L10n.language = before);
    List<String> texts() => [
      for (final trophy in TrophyCatalog.all) ...[trophy.title, trophy.detail],
      for (final area in TrophyArea.values) area.label,
      for (final tier in TrophyTier.values) tier.label,
    ];
    final keys = <String>{
      for (final trophy in TrophyCatalog.all) trophy.title,
      for (final area in TrophyArea.values) area.label,
    };
    L10n.language = AppLanguage.german;
    expect([
      for (final key in keys)
        if (!englishCatalog.containsKey(key)) key,
    ], isEmpty);
    final german = texts();
    L10n.language = AppLanguage.english;
    final english = texts();
    expect([
      for (final (index, text) in german.indexed)
        if (text == english[index]) text,
    ], unorderedEquals(['Marathon', 'Team', 'Bronze', 'Gold']));
  });

  test('Datum ist der Tag, an dem der Meilenstein erreicht wurde – unabhängig von der Reihenfolge', () {
    final collection = earn([
      activity('running', '2026-10-04', km: 21.1),
      activity('running', '2026-01-03', km: 5.2),
      activity('running', '2026-05-01', km: 80),
    ]);
    expect(collection.earned['run.count.1'], day('2026-01-03'));
    expect(collection.earned['run.longest.5'], day('2026-01-03'));
    expect(collection.earned['run.longest.21'], day('2026-05-01'));
    expect(collection.earned['run.total.100'], day('2026-10-04'));
    expect(collection.earned.containsKey('run.total.500'), isFalse);
  });

  test('knapp daneben zählt nicht, kurze Fehlstarts sind keine Einheit', () {
    final collection = earn([activity('running', '2026-05-01', km: 20.9, minutes: 5)]);
    expect(collection.earned.containsKey('run.longest.21'), isFalse);
    expect(collection.earned.containsKey('run.count.1'), isFalse);
    expect(collection.earned.containsKey('run.longest.10'), isTrue);
  });

  test('Zweitaufzeichnungen und Zukünftiges zählen nicht', () {
    final collection = earn([
      activity('running', '2026-05-01', km: 6)..parallelOf = 99,
      activity('running', '2027-05-01', km: 6),
    ]);
    expect(collection.earned, isEmpty);
  });

  test('Trainer zählt zu Rad und Rad drinnen, draußen nicht', () {
    final collection = earn([
      activity('virtual_ride', '2026-02-01', km: 31),
      activity('road_biking', '2026-03-01', km: 20),
    ]);
    expect(collection.earned['indoor.count.1'], day('2026-02-01'));
    final progress = TrophyProgress.compute(
      TrophyInputs(
        today: today,
        activities: [activity('virtual_ride', '2026-02-01'), activity('road_biking', '2026-03-01')],
      ),
    );
    expect(progress.value(TrophyMetric.indoorCount), 1);
    expect(progress.value(TrophyMetric.bikeCount), 2);
  });

  test('Uhr und App-Einheit derselben Kraft zählen einmal; Sätze, Tonnen und Übungen aus der App', () {
    final session = GymSession(
      workoutKey: 'push',
      title: 'Push',
      start: DateTime(2026, 6, 1, 8, 10),
      exercises: [
        LoggedExercise(
          exerciseID: 'bankdruecken',
          name: 'Bankdrücken',
          group: MuscleGroup.values.first,
          sets: [
            for (var i = 0; i < 4; i++) LoggedSet(weightKg: 100, reps: 10, done: true),
            LoggedSet(weightKg: 100, reps: 10, done: false),
          ],
        ),
      ],
    );
    final progress = TrophyProgress.compute(
      TrophyInputs(today: today, activities: [activity('strength_training', '2026-06-01')], gym: [session]),
    );
    expect(progress.value(TrophyMetric.strengthCount), 1);
    expect(progress.value(TrophyMetric.workouts), 1);
    expect(progress.value(TrophyMetric.strengthSets), 4);
    expect(progress.value(TrophyMetric.strengthTons), 4);
    expect(progress.value(TrophyMetric.strengthExercises), 1);
  });

  test('Vielfalt: Arten, Triathlonwoche je Kalenderwoche einmal, Yoga gehört zur Mobilität', () {
    final progress = TrophyProgress.compute(
      TrophyInputs(
        today: today,
        activities: [
          activity('lap_swimming', '2026-06-01'),
          activity('cycling', '2026-06-03'),
          activity('running', '2026-06-07'),
          activity('running', '2026-06-06'),
          activity('lap_swimming', '2026-06-08'),
          activity('hiking', '2026-06-09'),
          activity('yoga', '2026-06-10'),
          activity('walking', '2026-06-11'),
        ],
        mobilityDays: {day('2026-06-10'), day('2026-06-12')},
      ),
    );
    expect(progress.value(TrophyMetric.triWeeks), 1);
    expect(progress.value(TrophyMetric.others), 1);
    expect(progress.value(TrophyMetric.kinds), 5);
    expect(progress.value(TrophyMetric.mobilityDays), 2);
    expect(progress.value(TrophyMetric.workouts), 7);
  });

  test('Platin erst mit allen übrigen, am Tag der letzten', () {
    final others = TrophyCatalog.of(TrophyArea.mobility).where((trophy) => trophy.tier != TrophyTier.platinum);
    final almost = TrophyCollection({
      for (final (index, trophy) in others.skip(1).indexed) trophy.id: today.adding(-index - 1),
    });
    final platinum = TrophyCatalog.of(TrophyArea.mobility).last;
    expect(almost.updated(TrophyProgress.empty).has(platinum), isFalse);
    expect(almost.progressText(platinum, TrophyProgress.empty), '3 / 4');
    final done = almost.merged(TrophyCollection({others.first.id: today})).updated(TrophyProgress.empty);
    expect(done.day(platinum), today);
    expect(done.points, others.fold(100, (sum, trophy) => sum + trophy.points));
  });

  test('Erreichtes bleibt, auch wenn die Aktivität fehlt; Unbekanntes bleibt gespeichert, zählt aber nicht', () {
    final stored = TrophyCollection.fromJson({'run.count.1': '2026-01-01', 'zukunft.1': '2026-01-02', 'x': 3});
    final updated = stored.updated(TrophyProgress.empty);
    expect(updated.toJson(), {'run.count.1': '2026-01-01', 'zukunft.1': '2026-01-02'});
    expect(updated.points, 10);
    expect(updated.trophies.single.id, 'run.count.1');
    expect(TrophyCollection.fromJson('kaputt').earned, isEmpty);
  });

  test('Fortschritt rundet ab, nächste Trophäe ist die mit dem größten Anteil', () {
    final progress = TrophyProgress.compute(
      TrophyInputs(today: today, activities: [activity('running', '2026-05-01', km: 20.96)]),
    );
    final collection = TrophyCollection.empty.updated(progress);
    expect(collection.progressText(TrophyCatalog.byID['run.longest.21']!, progress), '20 / 21 km');
    expect(collection.next(progress)!.id, 'run.longest.21');
    expect(collection.progressText(TrophyCatalog.byID['swim.longest.3_8']!, progress), '0 / 3,8 km');
  });

  test('Beschreibung: Einzahl eigen, sonst mit Zahl', () {
    expect(TrophyCatalog.byID['run.count.1']!.detail, 'Den ersten Lauf aufgezeichnet');
    expect(TrophyCatalog.byID['bike.total.10000']!.detail, '10.000 km Rad gefahren');
    expect(TrophyCatalog.byID['swim.longest.3_8']!.detail, '3,8 km in einer Schwimmeinheit');
  });
}
