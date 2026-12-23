// Aufzeichnung unterwegs (Auftrag vom 23.12.2026): Laufen und Radfahren mit dem Telefon, frei oder entlang einer Route.
import 'dart:async';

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

  Future<void> launch(WidgetTester tester, {Size size = const Size(1170, 2532), double ratio = 3}) async {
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

    await tester.tap(find.byKey(const ValueKey('aufzeichnen:start')));
    await settle(tester);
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
    await tester.tap(find.byKey(const ValueKey('aufzeichnen:start')));
    await settle(tester);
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
    await tester.tap(find.byKey(const ValueKey('aufzeichnen:start')));
    await settle(tester);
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
}
