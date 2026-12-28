// Alle Werte geteilter Trainings (Wunsch vom 06.12.2026): bei Freunden dieselben Daten wie bei eigenen Einheiten.
import 'dart:convert';

import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

/// Gerade Strecke nach Norden: ein Punkt alle 10 m.
List<GeoPoint> _line(int count) => [
  for (var index = 0; index < count; index++) Geo.destination(const GeoPoint(52.5, 13.4), 0, index * 10.0),
];

GarminActivity _run() => GarminActivity(42)
  ..typeKey = 'running'
  ..name = 'Morgenlauf'
  ..startLocal = '2026-12-05 07:30:00'
  ..durationSeconds = 2710
  ..distanceMeters = 8249
  ..averageHeartRate = 150
  ..maxHeartRate = 176
  ..calories = 600
  ..secondsInZones = [300, 900, 1200, 250, 60]
  ..trainingEffectLabel = 'AEROBIC_BASE'
  ..externalID = 'abc-123';

void main() {
  group('Alle Werte teilen', () {
    test('Strecke ohne Start und Ziel', () {
      final points = _line(201); // 2 km
      final visible = WorkoutDetail.privateRoute(points);
      expect(visible, isNotEmpty);
      expect(Geo.distance(visible.first, points.first), greaterThanOrEqualTo(WorkoutDetail.hiddenMeters));
      expect(Geo.distance(visible.last, points.last), greaterThanOrEqualTo(WorkoutDetail.hiddenMeters));
      // Gerade Linie: Die Vereinfachung lässt nur Anfang und Ende stehen.
      expect(visible.length, 2);
      // Kürzer als Start- und Zielbereich zusammen: nichts zu zeigen.
      expect(WorkoutDetail.privateRoute(_line(30)), isEmpty);
      expect(WorkoutDetail.privateRoute(const []), isEmpty);
    });

    test('Aktivität mit Puls, Kalorien und Zonen; ohne fremde Kennung', () {
      final detail = WorkoutDetail.activityDetail(_run());
      final json = jsonDecode(jsonEncode(detail.toJson())) as Map<String, Object?>;
      final activity = json['activity']! as Map;
      expect(activity['averageHeartRate'], 150);
      expect(activity['calories'], 600);
      expect(activity['secondsInZones'], [300, 900, 1200, 250, 60]);
      expect(activity.containsKey('externalID'), isFalse);

      final read = WorkoutDetail.fromJson(json)!;
      expect(read.activity!.id, 42);
      expect(read.activity!.maxHeartRate, 176);
      expect(ActivityDetails.sections(read.activity!).map((section) => section.title), contains('Herzfrequenz'));
      expect(read.report, isNull);
      expect(read.route, isEmpty);
    });

    test('Strecke übersteht den Weg über JSON', () {
      final route = WorkoutDetail.privateRoute([
        for (var index = 0; index < 120; index++)
          Geo.destination(const GeoPoint(52.5, 13.4), (index * 3) % 360, 400 + index * 5.0),
      ]);
      final detail = WorkoutDetail(activity: _run(), route: route);
      final read = WorkoutDetail.fromJson(jsonDecode(jsonEncode(detail.toJson())))!;
      expect(read.route.length, route.length);
      for (final (index, point) in read.route.indexed) {
        expect(Geo.distance(point, route[index]), lessThan(2));
      }
    });

    test('Krafteinheit mit allen Sätzen', () {
      final start = DateTime.utc(2026, 12, 5, 17);
      final session = GymSession(
        workoutKey: null,
        title: 'Push',
        start: start,
        end: start.add(const Duration(minutes: 55)),
        exercises: [
          LoggedExercise(
            exerciseID: 'bankdruecken',
            name: 'Bankdrücken',
            group: MuscleGroup.chest,
            sets: [
              LoggedSet(reps: 10, weightKg: 40, kind: SetKind.warmup),
              LoggedSet(reps: 8, weightKg: 80, rir: 2),
              LoggedSet(reps: 6, weightKg: 85, done: false),
            ],
          ),
          LoggedExercise(
            exerciseID: 'dips',
            name: 'Dips',
            group: MuscleGroup.chest,
            sets: [LoggedSet(reps: 0, weightKg: 0)],
          ),
        ],
      );
      final share = WorkoutShare.gym(session)..detail = WorkoutDetail.gymDetail(session);
      final json = jsonDecode(jsonEncode(share.toJson())) as Map<String, Object?>;
      final read = WorkoutDetail.fromJson(json['detail'])!;
      expect(read.exercises, hasLength(1));
      final sets = read.exercises.single.sets;
      expect(read.exercises.single.name, 'Bankdrücken');
      expect(
        [for (final set in sets) (set.weightKg, set.reps, set.kind, set.rir)],
        [(40, 10, SetKind.warmup, null), (80, 8, SetKind.working, 2)],
      );
    });

    test('Halteübungen sind gekennzeichnet, auch eigene; alte Beiträge ohne Kennzeichen', () {
      final custom = ExerciseInfo.custom(
        name: 'Wandsitz',
        group: MuscleGroup.legs,
        equipment: Equipment.bodyweight,
        tracking: ExerciseTracking.time,
      );
      final session = GymSession(
        workoutKey: null,
        title: 'Halten',
        start: DateTime(2026, 10, 1, 12),
        exercises: [
          for (final (id, name) in [(custom.id, 'Wandsitz'), ('bankdruecken', 'Bankdrücken')])
            LoggedExercise(
              exerciseID: id,
              name: name,
              group: MuscleGroup.legs,
              sets: [LoggedSet(reps: 45, weightKg: 0)],
            ),
        ],
      );
      final detail = WorkoutDetail.gymDetail(session, custom: [custom]);
      final read = WorkoutDetail.fromJson(jsonDecode(jsonEncode(detail.toJson())))!;
      expect([for (final exercise in read.exercises) exercise.timed], [true, false]);
      final old = SharedExercise.fromJson({'name': 'Plank', 'sets': <Object?>[]})!;
      expect(old.timed, isNull);
    });

    test('ohne Details bleibt der Beitrag wie bisher', () {
      final share = WorkoutShare.activity(_run());
      expect(share.toJson().containsKey('detail'), isFalse);
      share.detail = const WorkoutDetail();
      expect(share.toJson().containsKey('detail'), isFalse);
      share.detail = WorkoutDetail.activityDetail(_run());
      expect(share.toJson()['detail'], isA<Map<String, Object?>>());
    });

    test('zu große Details werden gekürzt', () {
      final run = _run();
      final report = ActivityReport(
        id: run.id,
        day: const CalendarDay(2026, 12, 5),
        name: run.name,
        sport: ActivitySport.run,
        version: ActivityReport.currentVersion,
        laps: [
          for (var index = 0; index < ActivityReport.maxLaps; index++)
            FitLap(timerSeconds: 300.5, distanceMeters: 1000.25, averageHeartRate: 150.5, maxHeartRate: 170.5)
              ..averageSpeed = 3.333333
              ..maxSpeed = 4.444444
              ..ascentMeters = 12
              ..descentMeters = 11
              ..averageCadence = 85.5
              ..averagePower = 250.5
              ..maxPower = 400.5
              ..calories = 60,
        ],
        splits: const [],
        splitMeters: 1000,
        samples: [
          for (var index = 0; index < 600; index++)
            DetailSample(x: index / 10, heartRate: 150.123456, pace: 300.123456, altitude: 50.123456, cadence: 170.5),
        ],
        byDistance: true,
        halves: const ReportHalves(),
        pausedSeconds: 0,
        movingSeconds: 2700,
        highZonePercent: null,
        averageCadence: null,
      );
      final big = WorkoutDetail(activity: run, report: report, route: _line(800));
      expect(jsonEncode(big.toJson()).length, greaterThan(WorkoutDetail.maxChars));
      final fitted = big.fitted();
      expect(jsonEncode(fitted.toJson()).length, lessThanOrEqualTo(WorkoutDetail.maxChars));
      expect(fitted.activity, isNotNull);
    });

    test('Feed liest „hasDetail“', () {
      Map<String, Object?> post(Object? hasDetail) => {
        'id': 'p1',
        'kind': 'workout',
        'createdAt': '2026-12-05T08:00:00.000Z',
        'author': {'username': 'philipp', 'displayName': 'Philipp'},
        'mine': false,
        'payload': {'sport': 'bike', 'title': 'Spin · WHOOP', 'durationMin': 67},
        'reactions': 0,
        'topReactions': '',
        'comments': 0,
        'hasDetail': ?hasDetail,
      };
      expect(SocialPost.fromJson(post(true))!.hasDetail, isTrue);
      expect(SocialPost.fromJson(post(null))!.hasDetail, isFalse);
      expect(SocialPost.fromJson(post('ja')), isNull);
      expect(SocialPost.fromJson(SocialPost.fromJson(post(true))!.toJson())!.hasDetail, isTrue);
    });
  });
}
