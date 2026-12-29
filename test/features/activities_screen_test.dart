// Verlauf: Meine/Freunde, Filter, Detailseite; „Nach dem Training“ auf Heute.
import 'dart:async';
import 'dart:io';

import 'package:aironludi/data/db/database.dart';
import 'package:aironludi/data/repositories/metrics_repository.dart';
import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/activities/activities_screen.dart';
import 'package:aironludi/features/activities/activity_detail_screen.dart';
import 'package:aironludi/features/activities/activity_parts.dart';
import 'package:aironludi/features/activities/post_workout_section.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../app_test.dart' show app;

GarminActivity _run(int id, DateTime start, {String name = 'Morgenlauf'}) {
  String two(int value) => value.toString().padLeft(2, '0');
  return GarminActivity(id)
    ..typeKey = 'running'
    ..name = name
    ..startLocal = '${start.year}-${two(start.month)}-${two(start.day)} ${two(start.hour)}:${two(start.minute)}:00'
    ..durationSeconds = 2700
    ..distanceMeters = 8200
    ..trainingLoad = 80;
}

Future<ProviderContainer> _start(WidgetTester tester, List<GarminActivity> activities) async {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(await tester.runAsync(() => app(onboarded: true)) as Widget);
  await tester.pumpAndSettle();
  final container = ProviderScope.containerOf(tester.element(find.byType(LiquidTabBar)));
  unawaited(container.read(activityRepositoryProvider).upsertAll(activities));
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
  await tester.pump();
  return container;
}

void main() {
  testWidgets('Datenbankfehler: Hinweis mit „Erneut versuchen“ statt „Noch keine Aktivitäten“', (tester) async {
    final broken = CoachDatabase(NativeDatabase.memory());
    addTearDown(broken.close);
    await tester.runAsync(() => broken.customStatement('DROP TABLE activity_records'));
    await tester.pumpWidget(
      await tester.runAsync(
        () =>
            app(onboarded: true, overrides: [activityRepositoryProvider.overrideWithValue(ActivityRepository(broken))]),
      ) as Widget,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(LiquidTabBar), matching: find.text('Verlauf')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
    expect(find.text('Noch keine Aktivitäten'), findsNothing);
    expect(find.text('Erneut versuchen'), findsOneWidget);
  });

  testWidgets('Meine mit 2 000 Aktivitäten: nur sichtbare Wochen gebaut, Suche rechnet den Feed nicht neu', (
    tester,
  ) async {
    final now = DateTime.now();
    final container = await _start(tester, const []);
    final runs = [
      for (var index = 0; index < 2000; index++)
        _run(
          1000 + index,
          now.subtract(Duration(hours: 12 * index + 1)),
          name: index == 1500 ? 'Seltener Lauf' : 'Lauf $index',
        ),
    ];
    await tester.runAsync(() => container.read(activityRepositoryProvider).upsertAll(runs));
    await tester.tap(find.descendant(of: find.byType(LiquidTabBar), matching: find.text('Verlauf')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pumpAndSettle();

    expect(find.text('Lauf 0'), findsOneWidget);
    expect(find.textContaining('KW '), findsWidgets);
    expect(find.byType(FeedRow, skipOffstage: false).evaluate().length, lessThan(100));

    final builds = ActivitiesScreen.debugFeedBuilds;
    await tester.tap(find.byTooltip('Suchen'));
    await tester.pumpAndSettle();
    for (final text in ['S', 'Se', 'Seltener']) {
      await tester.enterText(find.byType(TextField), text);
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(ActivitiesScreen.debugFeedBuilds, builds);
    expect(find.text('Seltener Lauf'), findsOneWidget);
    expect(find.byType(FeedRow), findsOneWidget);
    expect(find.text('1 von 2000 Aktivitäten · Filter oben rechts'), findsOneWidget);
  });

  // Ein Health- oder WHOOP-Import, eine gespeicherte Gym-Einheit oder ein nachgetragenes Training schreibt nur in die
  // Datenbank, ohne Garmin-Abruf: Der geöffnete Reiter Verlauf zeigt es trotzdem sofort.
  testWidgets('Verlauf lädt bei neuen Trainingsdaten ohne Garmin-Abruf neu', (tester) async {
    final now = DateTime.now();
    final container = await _start(tester, [_run(1, now.subtract(const Duration(days: 2)))]);
    await tester.tap(find.descendant(of: find.byType(LiquidTabBar), matching: find.text('Verlauf')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
    expect(find.text('Morgenlauf'), findsOneWidget);
    expect(find.text('Neuer Lauf'), findsNothing);

    await tester.runAsync(
      () => container
          .read(activityRepositoryProvider)
          .upsert(_run(2, now.subtract(const Duration(hours: 1)), name: 'Neuer Lauf')),
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
    expect(find.text('Neuer Lauf'), findsOneWidget);
  });

  testWidgets('Reiter Aktivitäten: Meine mit Filter, Detailseite', (tester) async {
    final now = DateTime.now();
    await _start(tester, [
      _run(1, now.subtract(const Duration(days: 2))),
      _run(2, now.subtract(const Duration(days: 200)), name: 'Alter Lauf'),
    ]);
    await tester.tap(find.descendant(of: find.byType(LiquidTabBar), matching: find.text('Verlauf')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
    expect(find.byType(ActivitiesScreen), findsOneWidget);
    // Standard „Meine“, „Alle“ gibt es nicht mehr (zu unübersichtlich); der Hinweis auf Freunde steht nur unter
    // „Freunde“.
    expect(find.text('Alle'), findsNothing);
    expect(find.text('Meine'), findsOneWidget);
    expect(find.text('Morgenlauf'), findsOneWidget);
    expect(find.textContaining('KW '), findsWidgets);
    expect(find.text('Mit Freunden wird daraus ein Feed'), findsNothing);
    await tester.tap(find.text('Freunde'));
    await tester.pumpAndSettle();
    expect(find.text('Mit Freunden wird daraus ein Feed'), findsOneWidget);

    await tester.tap(find.text('Meine'));
    await tester.pumpAndSettle();
    expect(find.text('Alter Lauf'), findsOneWidget);
    await tester.tap(find.text('4 Wo.'));
    await tester.pumpAndSettle();
    expect(find.text('Alter Lauf'), findsNothing);
    expect(find.text('Morgenlauf'), findsOneWidget);

    await tester.tap(find.text('Morgenlauf'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
    expect(find.byType(ActivityDetailScreen), findsOneWidget);
    expect(find.text('Garmin'), findsWidgets);
    expect(tester.takeException(), isNull);
    Navigator.of(tester.element(find.byType(ActivityDetailScreen))).pop();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Freunde').last);
    await tester.pumpAndSettle();
    expect(find.text('Noch nichts von Freunden'), findsOneWidget);
  });

  testWidgets('Nach dem Training: Anstrengung, Auswertung, schließen', (tester) async {
    final now = DateTime.now();
    final start = DateTime(now.year, now.month, now.day, now.hour >= 1 ? now.hour - 1 : 0);
    final container = await _start(tester, const []);
    unawaited(
      Navigator.of(tester.element(find.byType(LiquidTabBar))).push(
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(
            body: ListView(
              children: [
                PostWorkoutSection(activities: [_run(7, start, name: 'Feierabendlauf')], sessions: null),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('NACH DEM TRAINING'), findsOneWidget);
    expect(find.text('Wie anstrengend war es?'), findsOneWidget);
    await tester.ensureVisible(find.bySemanticsLabel('Anstrengung 5 von 10'));
    await tester.tap(find.bySemanticsLabel('Anstrengung 5 von 10'));
    await tester.pumpAndSettle();
    final settings = container.read(coachSettingsProvider);
    expect(settings.efforts['7'], 5);
    expect(find.text('Anstrengung ändern (5/10)'), findsOneWidget);
    await tester.ensureVisible(find.text('Fertig'));
    await tester.tap(find.text('Fertig'));
    await tester.pumpAndSettle();
    expect(settings.closedReviews, contains('7'));
    expect(find.text('NACH DEM TRAINING'), findsNothing);
  });

  testWidgets('Detailseite mit gespeichertem Bericht: Auswertung, Verlauf, Runden, Kilometer', (tester) async {
    final container = await _start(tester, const []);
    final activity = _run(9, DateTime.now().subtract(const Duration(days: 1)));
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
    container
        .read(garminSyncServiceProvider)
        .reportStore
        .store(ActivityReportBuilder.build(activity, fit), today: CalendarDay.today());
    unawaited(
      Navigator.of(tester.element(find.byType(LiquidTabBar)))
          .push(MaterialPageRoute<void>(builder: (_) => ActivityDetailScreen(activity: activity))),
    );
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pumpAndSettle();
    expect(find.text('AUSWERTUNG'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('VERLAUF'), 300, scrollable: find.byType(Scrollable).first);
    expect(find.text('Herzfrequenz (bpm)'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('RUNDEN'), 300, scrollable: find.byType(Scrollable).first);
    await tester.scrollUntilVisible(find.text('KILOMETER'), 300, scrollable: find.byType(Scrollable).first);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Suchtext steht nach „Freunde“ und zurück wieder im Feld', (tester) async {
    await _start(tester, [
      _run(1, DateTime.now().subtract(const Duration(days: 2))),
      _run(2, DateTime.now().subtract(const Duration(days: 3)), name: 'Abendlauf'),
    ]);
    await tester.tap(find.descendant(of: find.byType(LiquidTabBar), matching: find.text('Verlauf')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Suchen'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Abend');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Freunde'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Meine'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, 'Abend');
    expect(find.byType(FeedRow), findsOneWidget);
    await tester.tap(find.byTooltip('Suche schließen'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Suchen'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
    expect(find.byType(FeedRow), findsNWidgets(2));
  });

  testWidgets('Aktivität sofort verlassen: kein Fehler, der Bericht ist gespeichert', (tester) async {
    final folder = await tester.runAsync(() => Directory.systemTemp.createTemp('aktivitaet'));
    addTearDown(() => folder!.deleteSync(recursive: true));
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      await tester.runAsync(
        () => app(
          onboarded: true,
          overrides: [activityFoldersProvider.overrideWithValue((support: folder!.path, cache: folder.path))],
        ),
      ) as Widget,
    );
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(tester.element(find.byType(LiquidTabBar)));
    final store = container.read(garminSyncServiceProvider).reportStore;
    final activity = _run(9, DateTime.now().subtract(const Duration(days: 1)));
    store.cacheFile(File('packages/coach_core/test/fixtures/run.zip').readAsBytesSync(), id: activity.id);
    final navigator = Navigator.of(tester.element(find.byType(LiquidTabBar)));
    unawaited(navigator.push(MaterialPageRoute<void>(builder: (_) => ActivityDetailScreen(activity: activity))));
    await tester.pump();
    navigator.pop();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(ActivityDetailScreen), findsNothing);
    for (var round = 0; round < 20 && store.report(activity.id) == null; round++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
    }
    expect(tester.takeException(), isNull);
    expect(store.report(activity.id), isNotNull);
  });

  for (final (system, assisted) in const [(UnitSystem.metric, '-20 kg × 8'), (UnitSystem.imperial, '-44,1 lb × 8')]) {
    testWidgets('Sätze in der Aktivität: Haltezeit in Sekunden, Unterstützung mit Gewicht (${system.name})', (
      tester,
    ) async {
      final container = await _start(tester, const []);
      Units.system = system;
      addTearDown(() => Units.system = UnitSystem.metric);
      final activity = _run(11, DateTime.now().subtract(const Duration(days: 1)))..typeKey = 'strength_training';
      final session = GymSession(
        workoutKey: null,
        title: 'Halten und Hilfe',
        start: DateTime.now().subtract(const Duration(days: 1)),
        exercises: [
          for (final (id, reps, weightKg) in const [('klimmzug', 8, -20.0), ('plank', 60, 0.0)])
            LoggedExercise(
              exerciseID: id,
              name: ExerciseLibrary.byID[id]!.name,
              group: ExerciseLibrary.byID[id]!.group,
              sets: [LoggedSet(reps: reps, weightKg: weightKg, done: true)],
            ),
        ],
      )..garmin = GarminLink(status: GarminLinkStatus.enriched, activityID: activity.id, updatedAt: DateTime.now());
      unawaited(container.read(gymRepositoryProvider).save(session));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      unawaited(
        Navigator.of(tester.element(find.byType(LiquidTabBar)))
            .push(MaterialPageRoute<void>(builder: (_) => ActivityDetailScreen(activity: activity))),
      );
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pumpAndSettle();
      expect(find.text(assisted, skipOffstage: false), findsOneWidget);
      expect(find.text('60 s', skipOffstage: false), findsOneWidget);
    });
  }
}
