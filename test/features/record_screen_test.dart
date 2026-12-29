// Aufzeichnung unterwegs (Auftrag vom 23.12.2026): Laufen und Radfahren mit dem Telefon, frei oder entlang einer Route.
import 'dart:async';
import 'dart:io';

import 'package:aironludi/app/user_providers.dart';
import 'package:aironludi/features/record/record_controller.dart';
import 'package:aironludi/features/record/record_live_view.dart';
import 'package:aironludi/features/record/record_providers.dart';
import 'package:aironludi/features/record/record_ready_view.dart';
import 'package:aironludi/features/record/record_screen.dart';
import 'package:aironludi/features/record/record_settings_screen.dart';
import 'package:aironludi/features/record/record_summary_view.dart';
import 'package:aironludi/features/routes/follow_route_screen.dart';
import 'package:aironludi/features/routes/route_parts.dart';
import 'package:aironludi/services/activities/live_activities.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/services/routing/location_source.dart';
import 'package:aironludi/services/routing/routing_providers.dart';
import 'package:aironludi/services/trainer/ride_voice.dart';
import 'package:aironludi/services/widgets/widget_providers.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../app_test.dart' show app;
import '../support/fake_heart_rate_transport.dart';
import '../support/fake_track_location.dart';
import 'route_planner_screen_test.dart' show FakeDirections;

const _start = GeoPoint(52.52, 13.405);

PlannedRoute _route({String username = 'anna'}) => PlannedRoute(
  id: 'r',
  username: username,
  name: 'Parkrunde',
  request: const RouteRequest(
    discipline: RouteDiscipline.run,
    shape: RouteShape.toDestination,
    start: _start,
    distanceMeters: 1000,
  ),
  variant: RouteVariant.balanced,
  points: [for (var index = 0; index <= 20; index++) Geo.destination(_start, 0, index * 50.0)],
  engine: 'Test',
  createdAt: DateTime.utc(2026, 12, 22),
);

void main() {
  late FakeTrackLocation location;
  late FakeRideVoice voice;
  late FakeLiveActivityHost host;
  late ProviderContainer container;
  late DateTime now;
  late double meters;
  late List<RecordAlert> alerts;

  Future<void> launch(
    WidgetTester tester, {
    Size size = const Size(1170, 2532),
    double ratio = 3,
    Directory? folder,
  }) async {
    OsmTiles.cacheDisabled = true;
    location = FakeTrackLocation();
    voice = FakeRideVoice();
    host = FakeLiveActivityHost();
    alerts = [];
    now = DateTime(2026, 12, 23, 8);
    meters = 0;
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = ratio;
    addTearDown(tester.view.reset);
    final root = await tester.runAsync(
      () => app(
        onboarded: true,
        overrides: [
          trackLocationProvider.overrideWithValue(location),
          if (folder != null) userDirectoryProvider.overrideWithValue(() async => folder),
          recordTicksProvider.overrideWithValue(false),
          recordClockProvider.overrideWithValue(() => now),
          recordAlertProvider.overrideWithValue(alerts.add),
          rideVoiceProvider.overrideWithValue(voice),
          liveActivityHostProvider.overrideWithValue(host),
          heartRateTransportProvider.overrideWithValue(FakeHeartRateTransport()),
          screenAwakeProvider.overrideWithValue((_) async {}),
          routeDirectionsSourceProvider.overrideWithValue(FakeDirections()),
        ],
      ),
    ) as UncontrolledProviderScope;
    container = root.container;
    await tester.pumpWidget(root);
    await tester.pumpAndSettle();
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
  }

  Future<void> open(WidgetTester tester, {PlannedRoute? route}) async {
    unawaited(
      Navigator.of(
        tester.element(find.byType(LiquidTabBar)),
        rootNavigator: true,
      ).push(MaterialPageRoute<void>(builder: (_) => RecordScreen(route: route))),
    );
    await settle(tester);
  }

  /// Start mit Countdown (drei Sekunden).
  Future<void> begin(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('aufzeichnen:start')));
    await tester.pump();
    for (var second = 0; second < 3; second++) {
      await tester.pump(const Duration(seconds: 1));
    }
    await settle(tester);
  }

  TrackFix fix({double speed = 0, double accuracy = 5}) {
    final point = Geo.destination(_start, 0, meters);
    return TrackFix(
      time: now,
      latitude: point.latitude,
      longitude: point.longitude,
      accuracy: accuracy,
      altitude: 40,
      altitudeAccuracy: 4,
      speed: speed,
    );
  }

  Future<void> run(WidgetTester tester, int seconds, {double speed = 2.5}) async {
    for (var second = 0; second < seconds; second++) {
      now = now.add(const Duration(seconds: 1));
      meters += speed;
      location.send(fix(speed: speed));
      await tester.idle();
      container.read(recordProvider).tick();
    }
    await settle(tester);
  }

  testWidgets('Freier Lauf: Start, Ansage je Kilometer, Leiste, Pause, Ende und Verlauf', (tester) async {
    await launch(tester);
    final record = container.read(recordProvider);
    await open(tester);
    expect(find.byType(RecordReadyView), findsOneWidget);
    expect(find.textContaining('GPS wird gesucht'), findsOneWidget);
    expect(location.watches, [false]);
    location.send(fix());
    await settle(tester);
    expect(find.textContaining('GPS gut'), findsOneWidget);

    await begin(tester);
    expect(find.byType(RecordLiveView), findsOneWidget);
    // Ab jetzt auch bei gesperrtem Bildschirm.
    expect(location.watches, [false, true]);
    expect(voice.speech, ['Aufzeichnung gestartet.']);

    await run(tester, 410);
    expect(voice.speech, contains('Kilometer 1. Pace 6 Minuten 40 Sekunden. Gesamtzeit 6 Minuten 40 Sekunden.'));
    expect(record.distance, closeTo(1025, 5));
    expect(find.textContaining('Runde 1: 6:40'), findsOneWidget);
    final live = host.ride.last!;
    expect(live.badge, 'Lauf');
    expect(live.paused, isFalse);

    // Zurück zur App: Die Aufzeichnung läuft weiter und ist über die Leiste erreichbar.
    await tester.tap(find.byTooltip('Zurück zur App (läuft weiter)'));
    await settle(tester);
    expect(find.byType(RecordScreen), findsNothing);
    await run(tester, 10);
    expect(record.distance, closeTo(1050, 6));
    expect(find.text('Lauf läuft'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('aufzeichnen:leiste')));
    await settle(tester);
    expect(find.byType(RecordLiveView), findsOneWidget);
    expect(record.isRunning, isTrue);

    // Beenden gibt es erst in der Pause; der Knopf auf dem Sperrbildschirm pausiert ebenso.
    expect(find.byKey(const ValueKey('aufzeichnen:beenden')), findsNothing);
    host.rideHandler!(ControllerAction.pauseResume);
    await settle(tester);
    expect(record.isPaused, isTrue);
    expect(host.ride.last!.paused, isTrue);
    await tester.tap(find.byKey(const ValueKey('aufzeichnen:beenden')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await settle(tester);
    expect(find.byType(RecordSummaryView), findsOneWidget);
    expect(find.text('Im Verlauf gespeichert'), findsOneWidget);
    expect(host.ride.last, isNull);
    expect(location.isListening, isFalse);
    expect(voice.speech.last, 'Aufzeichnung beendet. 1,1 Kilometer in 7 Minuten.');
    final saved = container.read(recordHistoryProvider).saved!;
    expect(saved.typeKey, 'running');
    expect(saved.durationSeconds, 420);
    // Volle Runde und der angefangene Rest.
    await tester.scrollUntilVisible(find.textContaining('1 · 1'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.textContaining('2 · '), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Route ablaufen: Hinweise, Warnung abseits, als erledigt markieren', (tester) async {
    await launch(tester);
    final route = _route(username: container.read(routeStoreProvider).username);
    unawaited(container.read(routeStoreProvider).save(route));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await settle(tester);
    await open(tester, route: route);
    final record = container.read(recordProvider);
    expect(record.sport, TrackSport.run);
    expect(find.textContaining('Parkrunde'), findsOneWidget);
    location.send(fix());
    await settle(tester);
    await begin(tester);
    await run(tester, 20);
    expect(find.byType(ManeuverBanner), findsOneWidget);
    expect(voice.speech, contains(startsWith('In ')));
    expect(record.progress, closeTo(0.05, 0.02));

    // 100 m neben die Linie.
    final side = Geo.destination(Geo.destination(_start, 0, meters), 90, 100);
    for (var second = 0; second < 40; second++) {
      now = now.add(const Duration(seconds: 1));
      final point = Geo.destination(Geo.destination(_start, 0, meters), 90, second * 2.5);
      location.send(TrackFix(time: now, latitude: point.latitude, longitude: point.longitude, accuracy: 5, speed: 2.5));
      await tester.idle();
      record.tick();
    }
    await settle(tester);
    expect(Geo.distance(record.position!, side), lessThan(5));
    expect(alerts.map((alert) => alert.kind), [RecordAlertKind.offRoute]);
    expect(find.textContaining('Abseits der Route'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('aufzeichnen:pause')));
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('aufzeichnen:beenden')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await settle(tester);
    final done = find.byKey(const ValueKey('aufzeichnen:route-erledigt'));
    await tester.scrollUntilVisible(done, 200, scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(done);
    await settle(tester);
    await tester.tap(done);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await settle(tester);
    final stored = container.read(routeStoreProvider).route('r')!;
    expect(stored.isCompleted, isTrue);
    expect(stored.activityID, container.read(recordHistoryProvider).saved!.id);
    expect(find.text('Route erledigt'), findsOneWidget);
  });

  testWidgets('Ohne Freigabe kein Start; ungefährer Standort wird gemeldet', (tester) async {
    await launch(tester);
    location.precise = false;
    await open(tester);
    expect(find.textContaining('Nur ungefährer Standort'), findsOneWidget);
    location.fail(const LocationProblem('Ohne Standortfreigabe geht es nicht.', canOpenSettings: true));
    await settle(tester);
    expect(find.text('Ohne Standortfreigabe geht es nicht.'), findsOneWidget);
    expect(find.text('Einstellungen'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.byKey(const ValueKey('aufzeichnen:start'))).onPressed, isNull);
    // Seite zu ohne Start: Die Ortung ist aus.
    Navigator.of(tester.element(find.byType(RecordReadyView))).pop();
    await settle(tester);
    expect(location.isListening, isFalse);
  });

  testWidgets('Einstellungen: Runden, Ansagen und Sperrbildschirm wirken und bleiben', (tester) async {
    await launch(tester, size: const Size(1170, 4500));
    unawaited(
      Navigator.of(tester.element(find.byType(LiquidTabBar)))
          .push(MaterialPageRoute<void>(builder: (_) => const RecordSettingsScreen())),
    );
    await settle(tester);
    expect(find.textContaining('„Kilometer 3. Pace 5 Minuten 32 Sekunden.'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('aufzeichnung:ansagen')));
    await settle(tester);
    expect(find.byKey(const ValueKey('aufzeichnung:zeitansage')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('aufzeichnung:sperrbildschirm')));
    await settle(tester);
    container.invalidate(recordProvider);
    final settings = container.read(recordProvider).settings;
    expect(settings.voice, isFalse);
    expect(settings.liveActivity, isFalse);
  });

  testWidgets('Kleines Gerät mit großer Schrift: nichts läuft über, Knöpfe bleiben erreichbar', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await launch(tester, size: const Size(720, 1280), ratio: 2);
    await open(tester, route: _route());
    expect(tester.takeException(), isNull);
    location.send(fix());
    await settle(tester);
    await begin(tester);
    await run(tester, 70);
    expect(tester.takeException(), isNull);
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await tester.tap(find.byKey(const ValueKey('aufzeichnen:pause')));
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('aufzeichnen:beenden')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await settle(tester);
    expect(find.byType(RecordSummaryView), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Countdown lässt sich abbrechen und abschalten', (tester) async {
    await launch(tester);
    await open(tester);
    final record = container.read(recordProvider);
    await tester.tap(find.byKey(const ValueKey('aufzeichnen:start')));
    await tester.pump();
    expect(find.text('Start in 3 – abbrechen'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Start in 2 – abbrechen'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('aufzeichnen:start')));
    await tester.pump(const Duration(seconds: 5));
    expect(record.phase, RecordPhase.ready);
    record
      ..updateSettings(record.settings.copyWith(countdown: false))
      ..launch();
    expect(record.phase, RecordPhase.running);
  });

  testWidgets('Intervalle: einstellen, führen, Schritte als Runden, große Werte', (tester) async {
    await launch(tester);
    await open(tester);
    final record = container.read(recordProvider);
    record.updateSettings(
      record.settings.copyWith(
        intervals: const TrackIntervals(
          count: 2,
          workMeters: 200,
          restSeconds: 30,
          warmupMinutes: 0,
          cooldownMinutes: 0,
          pace: 300,
        ),
      ),
    );
    final tile = find.byKey(const ValueKey('aufzeichnen:einheit'));
    await tester.ensureVisible(tile);
    await settle(tester);
    await tester.tap(tile);
    await settle(tester);
    await tester.tap(find.byTooltip('Mehr'));
    await settle(tester);
    expect(find.text('3 Wiederholungen'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('intervalle:uebernehmen')));
    await settle(tester);
    expect(record.workout!.name, '3 × 200 m');
    // Intervalle bestimmen Ziel und Pace selbst.
    expect(find.byKey(const ValueKey('aufzeichnen:ziel')), findsNothing);
    location.send(fix());
    await settle(tester);
    await begin(tester);
    expect(voice.speech, contains(startsWith('Intervall 1 von 3: 200 Meter.')));
    expect(find.textContaining('Intervall 1 von 3 · noch'), findsOneWidget);
    await run(tester, 60);
    expect(record.step!.kind, WorkoutStepKind.interval);
    expect(voice.speech, contains(startsWith('Etwas schneller.')));
    expect(host.ride.last!.detail, startsWith('Intervall 1 von 3 · noch'));
    await run(tester, 25);
    expect(record.step!.kind, WorkoutStepKind.recovery);
    expect(voice.speech, contains(startsWith('Geschafft in 1 Minute')));
    // Erholung im Stehen zählt weiter.
    await run(tester, 32, speed: 0);
    expect(record.step!.name, 'Intervall 2 von 3');
    await tester.tap(find.byKey(const ValueKey('aufzeichnen:runde')));
    await settle(tester);
    expect(record.step!.kind, WorkoutStepKind.recovery);

    await tester.tap(find.byKey(const ValueKey('aufzeichnen:ansicht')));
    await settle(tester);
    expect(find.byTooltip('Karte zeigen'), findsOneWidget);
    expect(tester.takeException(), isNull);
    record.togglePause();
    record.finish();
    expect(record.recording!.title, '3 × 200 m');
    expect(record.recording!.laps.map((lap) => lap.kind).take(3), [
      WorkoutStepKind.interval, WorkoutStepKind.recovery, WorkoutStepKind.interval, //
    ]);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await settle(tester);
  });

  testWidgets('Nach dem Ende: Name und Sportart ändern, Anstrengung, doch weiterlaufen', (tester) async {
    await launch(tester);
    await open(tester);
    final record = container.read(recordProvider);
    location.send(fix());
    await settle(tester);
    await begin(tester);
    await run(tester, 90);
    record
      ..togglePause()
      ..finish();
    Future<void> save() async {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await settle(tester);
    }

    await save();
    final first = container.read(recordHistoryProvider).saved!;
    expect(first.name, 'Lauf am Morgen');
    await tester.tap(find.byKey(const ValueKey('aufzeichnen:bearbeiten')));
    await settle(tester);
    await tester.enterText(find.byKey(const ValueKey('aufzeichnen:name')), 'Mit dem Hund');
    await tester.tap(find.text('Gehen').last);
    await tester.tap(find.byKey(const ValueKey('aufzeichnen:sichern')));
    await save();
    final edited = container.read(recordHistoryProvider).saved!;
    expect((edited.id, edited.name, edited.typeKey), (first.id, 'Mit dem Hund', 'walking'));

    final effort = find.bySemanticsLabel('Anstrengung 4 von 10');
    await tester.scrollUntilVisible(effort, 200, scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(effort);
    await settle(tester);
    await tester.tap(effort);
    await settle(tester);
    expect(container.read(coachSettingsProvider).efforts['${first.id}'], 4);

    now = now.add(const Duration(minutes: 5));
    final more = find.byKey(const ValueKey('aufzeichnen:doch-weiter'));
    await tester.scrollUntilVisible(more, 300, scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(more);
    await settle(tester);
    await tester.tap(more);
    await settle(tester);
    expect(record.isRunning, isTrue);
    await run(tester, 60);
    record
      ..togglePause()
      ..finish();
    await save();
    final last = container.read(recordHistoryProvider).saved!;
    expect((last.id, last.name), (first.id, 'Mit dem Hund'));
    expect(last.durationSeconds, closeTo(150, 3));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Unterbrochen: eine frische Aufzeichnung geht weiter, eine alte kommt in den Verlauf', (tester) async {
    final folder = Directory.systemTemp.createTempSync('aufzeichnung');
    addTearDown(() => folder.deleteSync(recursive: true));
    await launch(tester, folder: folder);
    final log = container.read(recordLogProvider);
    var ready = false;
    unawaited(log.ready.then((_) => ready = true));
    for (var round = 0; !ready && round < 50; round++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    List<RideSample> samples(DateTime from) => [
      for (var second = 1; second <= 120; second++)
        RideSample(
          time: from.add(Duration(seconds: second)),
          distance: second * 2.5,
          latitude: Geo.destination(_start, 0, second * 2.5).latitude,
          longitude: _start.longitude,
          altitude: 40,
        ),
    ];
    final fresh = now.subtract(const Duration(minutes: 10));
    final old = now.subtract(const Duration(hours: 5));
    for (final from in [old, fresh]) {
      log
        ..begin(
          start: from,
          header: RideLogFormat.header(title: 'Lauf am Morgen', route: true, sport: TrackSport.run),
        )
        ..append(samples(from))
        ..release();
    }
    final record = container.read(recordProvider);
    final history = container.read(recordHistoryProvider);
    // Der Ordner entsteht außerhalb der Testuhr, darum nicht direkt auf das Ergebnis warten.
    Future<List<GarminActivity>> recover() async {
      List<GarminActivity>? found;
      unawaited(history.recover(adopt: record.restore).then((value) => found = value));
      for (var round = 0; found == null && round < 50; round++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
      return found!;
    }

    final saved = await recover();
    expect(saved, hasLength(1));
    expect(record.isPaused, isTrue);
    expect(record.distance, closeTo(300, 1));
    // Erst mit „Weiter“ wird wieder geortet.
    expect(location.isListening, isFalse);
    // Beim nächsten Zurückkehren ist sie nicht noch einmal dran.
    expect(await recover(), isEmpty);
    await settle(tester);
    expect(find.text('Lauf: Pause'), findsOneWidget);
    record.togglePause();
    expect(location.watches.last, isTrue);
    meters = 300;
    await run(tester, 40);
    expect(record.distance, closeTo(400, 8));
    record
      ..togglePause()
      ..finish();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    expect(history.saved!.durationSeconds, closeTo(160, 2));
    await settle(tester);
  });

  testWidgets('Aufzeichnung verworfen, während die Anzeige steht: Sperrbildschirm endet ohne Fehler', (tester) async {
    await launch(tester);
    await open(tester);
    await begin(tester);
    await run(tester, 5);
    expect(container.read(recordLiveProvider).shown, isTrue);
    Navigator.of(tester.element(find.byType(RecordScreen))).pop();
    await settle(tester);
    container.invalidate(recordProvider);
    await settle(tester);
    expect(tester.takeException(), isNull);
    expect(host.ride.last, isNull);
  });
}
