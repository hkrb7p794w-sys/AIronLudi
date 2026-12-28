// AIronQuads (Auftrag vom 23.12.2026): Vorschlag für heute, Workout-Bibliothek, Workouts mit Freunden teilen.
import 'dart:convert';

import 'package:aironludi/data/secure/secret_store.dart';
import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/indoor/custom_workout_screens.dart';
import 'package:aironludi/features/indoor/indoor_providers.dart';
import 'package:aironludi/features/indoor/indoor_ride_controller.dart';
import 'package:aironludi/features/indoor/indoor_screen.dart';
import 'package:aironludi/features/indoor/workout_library_screen.dart';
import 'package:aironludi/services/http/http_transport.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../app_test.dart' show app;
import '../support/fake_heart_rate_transport.dart';
import '../support/fake_trainer_transport.dart';
import '../support/memory_indoor_route_store.dart';

/// Nachgebauter Worker `/v1/workouts`; mit [fail] nicht erreichbar.
final class _Worker {
  final workouts = <Map<String, Object?>>[];
  final requests = <String>[];
  bool fail = false;

  late final transport = FakeHttpTransport((request) {
    final path = request.url.path;
    HttpResponse json(Object body, [int status = 200]) => HttpResponse(status, utf8.encode(jsonEncode(body)));
    if (!path.startsWith('/v1/workouts')) return json({'error': 'Nicht gefunden'}, 404);
    requests.add('${request.method} $path');
    if (fail) return json({'error': 'Gerade nicht möglich', 'code': 'x'}, 500);
    if (request.method == 'GET') return json({'workouts': workouts});
    final id = path.substring('/v1/workouts/'.length);
    workouts.removeWhere((item) => item['id'] == id && item['mine'] == true);
    if (request.method == 'PUT') {
      workouts.add({
        ...jsonDecode(utf8.decode(request.body!)) as Map<String, Object?>,
        'id': id,
        'by': {'username': 'lena', 'displayName': 'Lena'},
        'mine': true,
      });
    }
    return json({'ok': true});
  });
}

const _own = CustomWorkout(
  id: 'w1',
  title: 'Mein Block',
  blocks: [
    CustomBlock(steps: [CustomStep(kind: WorkoutStepKind.interval, seconds: 600, value: 80)]),
  ],
);

Future<void> _guidelines(WidgetTester tester) async {
  expect(tester.takeException(), isNull);
  await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
  await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  await expectLater(tester, meetsGuideline(textContrastGuideline));
}

void main() {
  late _Worker worker;
  late WorkoutDay day;

  setUp(() {
    worker = _Worker();
    day = (
      today: CalendarDay.today(),
      level: RecoveryLevel.normal,
      hardDaysAgo: null,
      trainedToday: false,
      rodeThisWeek: true,
      sick: false,
    );
  });

  Future<ProviderContainer> open(WidgetTester tester, {bool signedIn = true, bool realDay = false}) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final root = await tester.runAsync(
      () => app(
        onboarded: true,
        overrides: [
          trainerTransportProvider.overrideWithValue(FakeTrainerTransport()..services['T1'] = {Ftms.service}),
          heartRateTransportProvider.overrideWithValue(FakeHeartRateTransport()),
          indoorRouteStoreProvider.overrideWithValue(MemoryIndoorRouteStore()),
          indoorPlanOptionsProvider.overrideWithValue(const []),
          workerTransportProvider.overrideWithValue(worker.transport),
          if (!realDay) workoutDayProvider.overrideWith((ref) async => day),
          if (signedIn) secretsProvider.overrideWithValue(Secrets.memory({SecretKey.accountSession: 's1.lena'})),
        ],
      ),
    ) as UncontrolledProviderScope;
    final container = root.container;
    final settings = container.read(settingsStoreProvider)
      ..setJson(SettingsKeys.trainerDevice, const PairedTrainerDevice(id: 'T1', name: 'D100').toJson()).ignore()
      ..setString(SettingsKeys.workerURL, 'https://worker.test').ignore();
    if (signedIn) {
      settings.setJson(SettingsKeys.accountProfile, {
        'id': 'a-lena',
        'username': 'lena',
        'displayName': 'Lena',
        'isAdmin': false,
      }).ignore();
    }
    await tester.pumpWidget(root);
    await tester.pumpAndSettle();
    return container;
  }

  Future<void> push(WidgetTester tester, Widget screen) async {
    Navigator.of(tester.element(find.byType(LiquidTabBar))).push(MaterialPageRoute<void>(builder: (_) => screen));
    await tester.pumpAndSettle();
  }

  Future<void> show(WidgetTester tester, String key) async {
    await tester.scrollUntilVisible(find.byKey(ValueKey(key)), 200, scrollable: find.byType(Scrollable).last);
    await tester.pumpAndSettle();
    await Scrollable.ensureVisible(tester.element(find.byKey(ValueKey(key))), alignment: 0.5);
    await tester.pumpAndSettle();
  }

  testWidgets('Vorschlag nach Erholung und Zeit; Vorschau, losfahren', (tester) async {
    final semantics = tester.ensureSemantics();
    final container = await open(tester);
    await push(tester, const IndoorScreen());
    await show(tester, 'quads:vorschlag');
    expect(find.textContaining('Zeit für Intervalle'), findsOneWidget);
    expect(find.textContaining('· Hart'), findsOneWidget);
    await _guidelines(tester);

    await tester.tap(find.byKey(const ValueKey('quads:zeit')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('30 min').last);
    await tester.pumpAndSettle();
    expect(container.read(settingsStoreProvider).intValue(SettingsKeys.trainerMinutes), 30);
    expect(find.text('VO2max 8 × 1 min'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('quads:vorschlag')));
    await tester.pumpAndSettle();
    expect(find.text('8 × 1:00 · 240 W · 95 U/min / 1:00 · 100 W'), findsOneWidget);
    await _guidelines(tester);
    await tester.tap(find.byKey(const ValueKey('quads:workout-fahren')));
    await tester.pumpAndSettle();
    final ride = container.read(indoorRideProvider);
    expect((ride.kind, ride.workout?.title), (RideKind.workout, 'VO2max 8 × 1 min'));
    ride.reset();
    await tester.pumpAndSettle();
    semantics.dispose();
  });

  testWidgets('Krank gemeldet: kein Vorschlag', (tester) async {
    day = (
      today: day.today,
      level: RecoveryLevel.normal,
      hardDaysAgo: null,
      trainedToday: false,
      rodeThisWeek: true,
      sick: true,
    );
    await open(tester);
    await push(tester, const IndoorScreen());
    await show(tester, 'quads:vorschlag-krank');
    expect(find.byKey(const ValueKey('quads:vorschlag')), findsNothing);
  });

  testWidgets('Vorschlag aus der echten, leeren Datenbank: ohne Werte mittel', (tester) async {
    await open(tester, realDay: true);
    Navigator.of(tester.element(find.byType(LiquidTabBar)))
        .push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: WorkoutSuggestionSection())));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pumpAndSettle();
    expect(find.textContaining('· Mittel'), findsOneWidget);
  });

  test('Tageswerte: Ampel unbekannt, letzte harte Ausdauereinheit, diese Woche gefahren', () {
    const today = CalendarDay(2026, 12, 23);
    GarminActivity activity(int id, String type, String name, CalendarDay day) => GarminActivity(id)
      ..typeKey = type
      ..name = name
      ..startLocal = '${day.iso} 18:00:00'
      ..durationSeconds = 3600;
    final result = workoutDay(
      days: const [],
      activities: [
        activity(1, 'strength_training', 'Lower', today.adding(-1)),
        activity(2, 'indoor_cycling', 'VO2max Intervalle', today.adding(-2)),
        activity(3, 'running', 'Intervalle', today.adding(-5)),
      ],
      today: today,
      sickDay: today.adding(-1),
      gym: const [],
    );
    expect(
      (result.level, result.hardDaysAgo, result.trainedToday, result.rodeThisWeek, result.sick),
      (null, 2, false, true, false),
    );
    final sick = workoutDay(days: const [], activities: const [], today: today, sickDay: today, gym: const []);
    expect((sick.sick, sick.hardDaysAgo, sick.rodeThisWeek), (true, null, false));
  });

  testWidgets('Bibliothek: suchen, filtern, leer, speichern', (tester) async {
    final semantics = tester.ensureSemantics();
    final container = await open(tester);
    await push(tester, const WorkoutLibraryScreen());
    await _guidelines(tester);
    await tester.tap(find.byKey(const ValueKey('quads:bib-stufe:easy')));
    await tester.tap(find.byKey(const ValueKey('quads:bib-zeit:30')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('quads:bib:bib-locker-30')), findsOneWidget);
    expect(find.byKey(const ValueKey('quads:bib:bib-vo2-30')), findsNothing);
    await tester.enterText(find.byKey(const ValueKey('quads:bib-suche')), 'sprint');
    await tester.pumpAndSettle();
    expect(find.text('Kein Workout passt zu deiner Auswahl.'), findsOneWidget);
    await tester.tap(find.text('Filter zurücksetzen'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('quads:bib:bib-locker-30')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('quads:workout-merken')));
    await tester.pumpAndSettle();
    expect(container.read(customWorkoutsProvider).single.id, 'bib-locker-30');
    semantics.dispose();
  });

  testWidgets('Workout von Freunden speichern', (tester) async {
    final semantics = tester.ensureSemantics();
    worker.workouts.add({
      ...SharedWorkout.request(_own),
      'title': 'Annas Rampe',
      'id': 'w9',
      'by': {'username': 'anna', 'displayName': 'Anna'},
      'mine': false,
    });
    final container = await open(tester);
    await push(tester, const CustomWorkoutsScreen());
    await show(tester, 'quads:freunde-workout:anna-w9');
    expect(find.textContaining('von Anna · 10 min'), findsOneWidget);
    await _guidelines(tester);
    await tester.tap(find.text('Annas Rampe'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('quads:workout-fahren')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('quads:workout-merken')));
    await tester.pumpAndSettle();
    expect(container.read(customWorkoutsProvider).single.id, 'anna-w9');
    expect(find.text('Keine neuen Workouts von Freunden.'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('Teilen: Schalter, neuer Stand nach dem Sichern, Fehler, Löschen beendet das Teilen', (tester) async {
    final semantics = tester.ensureSemantics();
    final container = await open(tester);
    container.read(customWorkoutsProvider.notifier).save(_own).ignore();
    await push(tester, const CustomWorkoutsScreen());
    Future<void> edit(String title) async {
      await tester.scrollUntilVisible(find.text(title), -300, scrollable: find.byType(Scrollable).last);
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
    }

    await edit('Mein Block');
    await show(tester, 'quads:workout-teilen');
    await _guidelines(tester);
    worker.fail = true;
    await tester.tap(find.byKey(const ValueKey('quads:workout-teilen')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Nicht geteilt.'), findsOneWidget);
    worker.fail = false;
    await tester.tap(find.byKey(const ValueKey('quads:workout-teilen')));
    await tester.pumpAndSettle();
    expect(worker.workouts.single['title'], 'Mein Block');
    expect(tester.widget<SwitchListTile>(find.byKey(const ValueKey('quads:workout-teilen'))).value, isTrue);

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('quads:workout-titel')),
      -300,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.enterText(find.byKey(const ValueKey('quads:workout-titel')), 'Neuer Block');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('quads:workout-sichern')));
    await tester.pumpAndSettle();
    expect(worker.workouts.single['title'], 'Neuer Block');

    // Hinweis „Nicht geteilt“ ausblenden lassen (liegt sonst über „Löschen“).
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await edit('Neuer Block');
    await show(tester, 'quads:workout-loeschen');
    await tester.tap(find.byKey(const ValueKey('quads:workout-loeschen')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Löschen'));
    await tester.pumpAndSettle();
    expect(container.read(customWorkoutsProvider), isEmpty);
    expect(worker.workouts, isEmpty);
    semantics.dispose();
  });

  testWidgets('Ohne Konto: Hinweis statt Liste', (tester) async {
    await open(tester, signedIn: false);
    await push(tester, const CustomWorkoutsScreen());
    expect(find.textContaining('Mit einem Konto siehst du Workouts deiner Freunde'), findsOneWidget);
    expect(worker.requests, isEmpty);
  });
}
