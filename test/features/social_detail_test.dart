// Trainings von Freunden mit allen Werten (Wunsch vom 06.12.2026): dieselbe Detailansicht wie bei eigenen Aktivitäten,
// Sätze bei Krafteinheiten, Hinweis bei Beiträgen nur mit Eckdaten, Fehler mit „Erneut versuchen“ und der Schalter
// „Alle Werte teilen“ beim Teilen.
import 'dart:async';

import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/social/social_views.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/services/social/social_service.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../app_test.dart' show app;

final class _FakeSocial extends SocialService {
  _FakeSocial(Ref ref, this.result)
    : super(
        ai: ref.watch(aiClientProvider),
        account: ref.watch(accountServiceProvider),
        sharedPosts: SharedPostStore(ref.watch(settingsStoreProvider)),
        settings: ref.watch(settingsStoreProvider),
      );

  final Future<WorkoutDetail?> Function() result;
  final shared = <Map<String, Object?>>[];

  @override
  bool get isAvailable => true;

  @override
  Future<WorkoutDetail?> detail(SocialPost post) => result();

  @override
  Future<SocialPost> shareWorkout(WorkoutShare workout, {List<String> localKeys = const []}) async {
    shared.add(workout.toJson());
    return _post(hasDetail: workout.detail != null);
  }
}

SocialPost _post({bool hasDetail = true, String sport = 'run', String title = 'Morgenlauf'}) => SocialPost(
  id: 'p1',
  kind: SocialPostKind.workout,
  createdAt: DateTime.now().toUtc().subtract(const Duration(hours: 3)).toIso8601String(),
  author: const SocialPerson(username: 'philipp', displayName: 'Philipp'),
  mine: false,
  payload: SocialPayload()
    ..sport = sport
    ..title = title
    ..durationMin = 45,
  reactions: 0,
  topReactions: '',
  comments: 0,
  hasDetail: hasDetail,
);

GarminActivity _run() => GarminActivity(9)
  ..typeKey = 'running'
  ..name = 'Morgenlauf'
  ..startLocal = '2026-12-05 07:30:00'
  ..durationSeconds = 2700
  ..distanceMeters = 8300
  ..averageSpeed = 3.07
  ..averageHeartRate = 152
  ..maxHeartRate = 176
  ..calories = 610
  ..secondsInZones = [300, 900, 1200, 250, 50];

WorkoutDetail _runDetail() {
  final activity = _run();
  final fit = FitActivity();
  var distance = 0.0;
  for (var second = 0; second <= 2700; second += 5) {
    final speed = second < 1350 ? 3.1 : 3.0;
    distance += speed * 5;
    fit.records.add(
      FitRecord(timestamp: second.toDouble(), heartRate: 140 + second / 100, speed: speed, distance: distance),
    );
  }
  for (var lap = 0; lap < 8; lap++) {
    fit.laps.add(FitLap(timerSeconds: 330, distanceMeters: 1000, averageHeartRate: 145, maxHeartRate: 160));
  }
  // Ohne Strecke: Die Karte lädt Kacheln aus dem Netz.
  return WorkoutDetail.activityDetail(activity, report: ActivityReportBuilder.build(activity, fit));
}

Future<_FakeSocial> _open(WidgetTester tester, Widget screen, Future<WorkoutDetail?> Function() result) async {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  late _FakeSocial social;
  await tester.pumpWidget(
    await tester.runAsync(
      () => app(
        onboarded: true,
        overrides: [socialServiceProvider.overrideWith((ref) => social = _FakeSocial(ref, result))],
      ),
    ) as Widget,
  );
  await tester.pumpAndSettle();
  unawaited(
    Navigator.of(tester.element(find.byType(LiquidTabBar))).push(MaterialPageRoute<void>(builder: (_) => screen)),
  );
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
  await tester.pumpAndSettle();
  return social;
}

void main() {
  testWidgets('Lauf eines Freundes: Übersicht, Auswertung, Verlauf, Runden, Kennzahlen wie bei eigenen', (
    tester,
  ) async {
    final detail = _runDetail();
    await _open(tester, PostDetailScreen(post: _post()), () async => detail);
    final list = find.byType(Scrollable).first;
    expect(find.text('Philipp'), findsWidgets);
    expect(find.text('Kalorien'), findsOneWidget);
    expect(find.text('610 kcal'), findsOneWidget);
    expect(find.text('152 bpm'), findsWidgets);
    await tester.scrollUntilVisible(find.text('AUSWERTUNG'), 300, scrollable: list);
    await tester.scrollUntilVisible(find.text('Herzfrequenz (bpm)'), 300, scrollable: list);
    await tester.scrollUntilVisible(find.text('RUNDEN'), 300, scrollable: list);
    await tester.scrollUntilVisible(find.text('KILOMETER'), 300, scrollable: list);
    await tester.scrollUntilVisible(find.text('Max. Herzfrequenz'), 300, scrollable: list);
    expect(find.text('176 bpm'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Zone 3'), 300, scrollable: list);
    // Hinweise auf fehlende Werte gelten nur für eigene Aktivitäten.
    expect(find.text('Werte werden geladen …'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Krafteinheit eines Freundes: alle Sätze mit Gewicht und Wiederholungen', (tester) async {
    const detail = WorkoutDetail(
      exercises: [
        SharedExercise(
          name: 'Bankdrücken',
          sets: [
            SharedSet(reps: 10, weightKg: 40, kind: SetKind.warmup),
            SharedSet(reps: 8, weightKg: 80, rir: 2),
          ],
        ),
        SharedExercise(name: 'Dips', sets: [SharedSet(reps: 12, weightKg: 0)]),
      ],
    );
    await _open(
      tester,
      PostDetailScreen(
        post: _post(sport: 'strength', title: 'Push'),
      ),
      () async => detail,
    );
    expect(find.text('BANKDRÜCKEN'), findsOneWidget);
    expect(find.text('Satz 1 · Aufwärmen'), findsOneWidget);
    expect(find.text('40 kg × 10'), findsOneWidget);
    expect(find.text('80 kg × 8 · RIR 2'), findsOneWidget);
    expect(find.text('12 Wdh.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('nur Eckdaten geteilt: Hinweis statt leerer Seite', (tester) async {
    await _open(tester, PostDetailScreen(post: _post(hasDetail: false)), () async => fail('kein Abruf'));
    expect(find.textContaining('Philipp hat für dieses Training nur die Eckdaten geteilt.'), findsOneWidget);
  });

  testWidgets('Fehler beim Laden: Erklärung und „Erneut versuchen“', (tester) async {
    var calls = 0;
    final detail = _runDetail();
    await _open(tester, PostDetailScreen(post: _post()), () async {
      calls += 1;
      if (calls == 1) throw StateError('offline');
      return detail;
    });
    expect(find.text('Erneut versuchen'), findsOneWidget);
    expect(find.text('Die Werte des Trainings konnten nicht geladen werden. Prüfe die Verbindung.'), findsOneWidget);
    await tester.tap(find.text('Erneut versuchen'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(calls, 2);
    expect(find.text('Erneut versuchen'), findsNothing);
    expect(find.text('610 kcal'), findsOneWidget);
  });

  testWidgets('Teilen: „Alle Werte teilen“ an sendet alles, aus nur die Eckdaten', (tester) async {
    final share = WorkoutShare.activity(_run())..detail = _runDetail();
    final social = await _open(tester, ShareWithFriendsScreen(content: ShareWorkout(share)), () async => null);
    expect(find.text('Alle Werte teilen'), findsOneWidget);
    expect(find.text('Verlauf, Runden und Abschnitte'), findsOneWidget);
    expect(find.textContaining('Deine Freunde sehen das Training wie du.'), findsOneWidget);

    await tester.tap(find.text('Alle Werte teilen'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(social.sharesDetails, isFalse);
    expect(find.text('Verlauf, Runden und Abschnitte'), findsNothing);
    expect(find.textContaining('Nur Eckdaten'), findsOneWidget);
    await tester.tap(find.text('Teilen'));
    await tester.pumpAndSettle();
    expect(social.shared.single.containsKey('detail'), isFalse);
    expect(social.shared.single['title'], 'Morgenlauf');
  });

  testWidgets('Teilen mit allen Werten: Kennzahlen und Auswertung gehen mit', (tester) async {
    final share = WorkoutShare.activity(_run())..detail = _runDetail();
    final social = await _open(tester, ShareWithFriendsScreen(content: ShareWorkout(share)), () async => null);
    await tester.tap(find.text('Teilen'));
    await tester.pumpAndSettle();
    final detail = WorkoutDetail.fromJson(social.shared.single['detail'])!;
    expect(detail.activity!.averageHeartRate, 152);
    expect(detail.report!.laps, hasLength(8));
  });

  testWidgets('Geteilte Einheit: Haltezeit in Sekunden, Unterstützung mit Gewicht', (tester) async {
    await _open(
      tester,
      const Scaffold(
        body: Column(
          children: [
            SharedExercisesSection(
              exercise: SharedExercise(name: 'Plank (Unterarmstütz)', sets: [SharedSet(reps: 60, weightKg: 0)]),
            ),
            SharedExercisesSection(
              exercise: SharedExercise(name: 'Klimmzug', sets: [SharedSet(reps: 8, weightKg: -20)]),
            ),
            SharedExercisesSection(
              exercise: SharedExercise(name: 'Wandsitz', timed: true, sets: [SharedSet(reps: 45, weightKg: 0)]),
            ),
          ],
        ),
      ),
      () async => null,
    );
    expect(find.text('60 s'), findsOneWidget);
    expect(find.text('-20 kg × 8'), findsOneWidget);
    expect(find.text('45 s'), findsOneWidget);
  });

  for (final recorded in [false, true]) {
    final what = recorded ? 'Aufzeichnung mit verknüpfter Einheit' : 'eigene Einheit';
    testWidgets('Automatisches Teilen, $what: eigene Zeit-Übung ist gekennzeichnet', (tester) async {
      final social = await _open(tester, const SizedBox(), () async => null);
      final container = ProviderScope.containerOf(tester.element(find.byType(LiquidTabBar, skipOffstage: false)));
      final custom = ExerciseInfo.custom(
        name: 'Wandsitz',
        group: MuscleGroup.legs,
        equipment: Equipment.bodyweight,
        tracking: ExerciseTracking.time,
      );
      final coach = container.read(coachSettingsProvider);
      coach.gym = coach.gym..addCustom(custom);
      final autoShare = container.read(socialAutoShareProvider);
      await tester.runAsync(() async {
        final now = DateTime.now();
        await autoShare.setEnabled(true, now: now.subtract(const Duration(hours: 3)));
        final session = GymSession(
          workoutKey: null,
          title: 'Halten',
          start: now.subtract(const Duration(hours: 1)),
          exercises: [
            LoggedExercise(
              exerciseID: custom.id,
              name: custom.name,
              group: custom.group,
              sets: [LoggedSet(reps: 45, weightKg: 0, done: true)],
            ),
          ],
        )..end = now.subtract(const Duration(minutes: 30));
        await container.read(gymRepositoryProvider).save(session);
        if (recorded) {
          await container
              .read(activityRepositoryProvider)
              .upsert(
                GarminActivity(9)
                  ..typeKey = 'strength_training'
                  ..startLocal = DateFormat('yyyy-MM-dd HH:mm:ss').format(session.start)
                  ..durationSeconds = 1800,
              );
        }
        await Future<void>.delayed(const Duration(milliseconds: 100));
        await autoShare.run(now: now);
      });
      final detail = WorkoutDetail.fromJson(social.shared.single['detail'])!;
      expect(detail.activity != null, recorded);
      expect(detail.exercises.single.timed, isTrue);
    });
  }
}
