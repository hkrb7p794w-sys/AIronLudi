import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/indoor/indoor_providers.dart';
import 'package:aironludi/features/indoor/indoor_ride_controller.dart';
import 'package:aironludi/features/indoor/indoor_screen.dart';
import 'package:aironludi/features/routes/route_parts.dart';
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

/// GPX nach Norden, je 0,001° (≈ 111 m).
Uint8List _gpx(String name, List<double> elevations) => Uint8List.fromList(
  utf8.encode(
    '<gpx><metadata><name>$name</name></metadata><trk><trkseg>'
    '${[for (final (i, ele) in elevations.indexed) '<trkpt lat="${50 + i * 0.001}" lon="8"><ele>$ele</ele></trkpt>'].join()}'
    '</trkseg></trk></gpx>',
  ),
);

/// Rennplan auf einer Strecke (Wunsch vom 14.12.2026).
void main() {
  late FakeTrainerTransport transport;
  late MemoryIndoorRouteStore store;

  setUp(() => OsmTiles.cacheDisabled = true);

  Future<ProviderContainer> open(WidgetTester tester) async {
    transport = FakeTrainerTransport()..services['T1'] = {Ftms.service};
    store = MemoryIndoorRouteStore();
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final root = await tester.runAsync(
      () => app(
        onboarded: true,
        overrides: [
          trainerTransportProvider.overrideWithValue(transport),
          heartRateTransportProvider.overrideWithValue(FakeHeartRateTransport()),
          indoorRouteStoreProvider.overrideWithValue(store),
        ],
      ),
    ) as UncontrolledProviderScope;
    final container = root.container;
    container
        .read(settingsStoreProvider)
        .setJson(SettingsKeys.trainerDevice, const PairedTrainerDevice(id: 'T1', name: 'D100').toJson())
        .ignore();
    await tester.pumpWidget(root);
    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.byType(LiquidTabBar)))
        .push(MaterialPageRoute<void>(builder: (_) => const IndoorScreen()));
    await tester.pumpAndSettle();
    return container;
  }

  Future<void> centered(WidgetTester tester, Finder finder) async {
    await tester.scrollUntilVisible(finder, 200);
    await tester.pumpAndSettle();
    unawaited(Scrollable.ensureVisible(tester.element(finder), alignment: 0.5));
    await tester.pumpAndSettle();
  }

  Future<void> openRoute(WidgetTester tester) async {
    // ≈ 1,1 km flach, ≈ 1,1 km mit 5 %, ≈ 1,1 km flach.
    final heights = [
      for (var i = 0; i < 10; i++) 100.0,
      for (var i = 1; i <= 10; i++) 100 + i * 5.56,
      for (var i = 0; i < 10; i++) 155.6,
    ];
    await store.import(_gpx('Hügel', heights), fileName: 'huegel.gpx');
    await tester.tap(find.byKey(const ValueKey('quads:strecken')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hügel'));
    await tester.pumpAndSettle();
  }

  String text(WidgetTester tester, String key) => tester.widget<Text>(find.byKey(ValueKey(key))).data!;

  testWidgets('Vorschau: Rennplan mit Zeit, Kennzahlen, Watt nach Gelände und Anstieg; ERG hält die Plan-Watt', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final container = await open(tester);
    await openRoute(tester);

    await centered(tester, find.byKey(const ValueKey('quads:rennplan')));
    expect(text(tester, 'quads:rennplan-zeit'), 'Watt je Abschnitt für eine Zielintensität, mit Radzeit');
    await tester.tap(find.byKey(const ValueKey('quads:rennplan')));
    await tester.pumpAndSettle();

    // Ohne FTP rechnet die App mit 200 W; kurze Strecke: Vorschlag 85 %.
    expect(find.text('Intensität: 85 % der FTP'), findsOneWidget);
    expect(text(tester, 'quads:rennplan-zeit'), matches(RegExp(r'^≈ \d+ min · [0-9,]+ km/h$')));
    expect(text(tester, 'quads:rennplan-werte'), startsWith('NP 170 W · Ø '));
    expect(
      text(tester, 'quads:rennplan-gelaende'),
      matches(RegExp(r'^Ebene \d+ W · 3 % \d+ W · 6 % \d+ W · −4 % \d+ W$')),
    );
    await centered(tester, find.byKey(const ValueKey('quads:rennplan-anstieg-0')));
    expect(find.textContaining(RegExp(r'^Anstieg bei km [0-9,]+$')), findsOneWidget);

    // Weniger hart: neue NP, Plan neu gerechnet.
    await centered(tester, find.byKey(const ValueKey('quads:rennplan-intensitaet')));
    tester.widget<Slider>(find.byKey(const ValueKey('quads:rennplan-intensitaet'))).onChangeEnd!(70);
    await tester.pumpAndSettle();
    expect(find.text('Intensität: 70 % der FTP'), findsOneWidget);
    expect(text(tester, 'quads:rennplan-werte'), startsWith('NP 140 W · Ø '));

    await centered(tester, find.byKey(const ValueKey('quads:rennplan-erg')));
    await tester.tap(find.byKey(const ValueKey('quads:rennplan-erg')));
    await tester.pumpAndSettle();
    expect(find.textContaining('ERG: Der Trainer stellt die Watt je Abschnitt ein'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));

    await centered(tester, find.byKey(const ValueKey('quads:losfahren')));
    await tester.tap(find.byKey(const ValueKey('quads:losfahren')));
    await tester.pumpAndSettle();
    final ride = container.read(indoorRideProvider);
    final pacing = ride.pacing!;
    expect(pacing.normalizedWatts, 140);
    expect(ride.isErg, isTrue);

    // Erster Tritt: der Trainer bekommt die Plan-Watt der Ebene.
    final trainer = transport.links['T1']!;
    trainer.ride(watts: 150, cadence: 90);
    await tester.pump(const Duration(seconds: 1));
    expect(ride.targetWatts, pacing.wattsAt(ride.distanceMeters));
    expect(trainer.written(Ftms.controlPoint).last, Ftms.targetPower(ride.targetWatts!));
    expect(find.byKey(const ValueKey('quads:rennplan-fahrt')), findsOneWidget);
    expect(text(tester, 'quads:rennplan-ziel'), 'Ziel ${ride.targetWatts} W');

    // Ein paar Sekunden später: vor oder hinter dem Plan; Schalten verschiebt das Ziel.
    for (var second = 0; second < 5; second++) {
      trainer.ride(watts: 150, cadence: 90);
      await tester.pump(const Duration(seconds: 1));
    }
    expect(ride.pacingAhead, isNotNull);
    expect(text(tester, 'quads:rennplan-abstand'), matches(RegExp(r'(vor|hinter) dem Plan$|^genau im Plan$')));
    expect(ride.recentPower(), 150);
    final before = ride.targetWatts!;
    ride.shift(1);
    expect(ride.targetWatts, before + IndoorRideController.ergStep);

    // Im Anstieg mehr als in der Ebene.
    for (var second = 0; second < 300 && !(ride.climbAhead?.inside ?? false); second++) {
      trainer.ride(watts: 200, cadence: 90);
      await tester.pump(const Duration(seconds: 1));
    }
    expect(ride.climbAhead?.inside, isTrue);
    expect(ride.pacingWatts, greaterThan(pacing.wattsAt(0)));
    ride.finish();
    await tester.pumpAndSettle();
    semantics.dispose();
  });

  testWidgets('Ohne ERG: Plan-Watt als Ziel, die Steigung bestimmt den Widerstand; mit Workout kein Rennplan', (
    tester,
  ) async {
    final container = await open(tester);
    await openRoute(tester);
    await centered(tester, find.byKey(const ValueKey('quads:rennplan')));
    await tester.tap(find.byKey(const ValueKey('quads:rennplan')));
    await tester.pumpAndSettle();
    await centered(tester, find.byKey(const ValueKey('quads:losfahren')));
    await tester.tap(find.byKey(const ValueKey('quads:losfahren')));
    await tester.pumpAndSettle();

    final ride = container.read(indoorRideProvider);
    expect(ride.pacing, isNotNull);
    expect(ride.isErg, isFalse);
    expect(ride.targetWatts, isNull);
    transport.links['T1']!.ride(watts: 150, cadence: 90);
    await tester.pump(const Duration(seconds: 1));
    expect(text(tester, 'quads:rennplan-ziel'), 'Ziel ${ride.pacingWatts} W');
    expect(
      find.text('Die Steigung bestimmt den Widerstand – triff die Watt mit Gang und Trittfrequenz.'),
      findsOneWidget,
    );
    ride.finish();
    await tester.pumpAndSettle();

    // Ein Workout auf der Strecke hat Vorrang: kein Rennplan.
    ride.reset();
    ride.start(
      kind: RideKind.route,
      route: IndoorRoute.fromPoints(const [GeoPoint(50, 8), GeoPoint(50.01, 8)], title: 'T'),
      workout: const TrainerWorkout(
        title: 'W',
        segments: [TrainerSegment(seconds: 60, startWatts: 100, kind: WorkoutStepKind.interval)],
      ),
      pacing: RacePacing.plan(
        route: IndoorRoute.fromPoints(const [GeoPoint(50, 8), GeoPoint(50.01, 8)], title: 'T'),
        limit: (meters: null, seconds: null),
        ftp: 200,
        intensity: 0.7,
        setup: const RideSetup(riderKg: 75),
      ),
      pacingErg: true,
    );
    expect(ride.pacing, isNull);
    ride.reset();
    await tester.pumpAndSettle();
  });
}
