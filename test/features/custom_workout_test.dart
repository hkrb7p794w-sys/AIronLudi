import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/indoor/custom_workout_screens.dart';
import 'package:aironludi/features/indoor/indoor_providers.dart';
import 'package:aironludi/features/indoor/indoor_ride_controller.dart';
import 'package:aironludi/features/indoor/indoor_screen.dart';
import 'package:aironludi/features/routes/route_parts.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/services/routing/route_weather_service.dart';
import 'package:aironludi/services/routing/routing_providers.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../app_test.dart' show app;
import '../support/fake_heart_rate_transport.dart';
import '../support/fake_trainer_transport.dart';
import '../support/memory_indoor_route_store.dart';
import '../support/road_simulation.dart';

/// Flache GPX nach Norden, je 0,001° (≈ 111 m).
Uint8List _flat(String name, int count) => Uint8List.fromList(
  utf8.encode(
    '<gpx><metadata><name>$name</name></metadata><trk><trkseg>'
    '${[for (var i = 0; i < count; i++) '<trkpt lat="${50 + i * 0.001}" lon="8"><ele>100</ele></trkpt>'].join()}'
    '</trkseg></trk></gpx>',
  ),
);

/// Flaches Geländemodell im Test.
final class _Terrain implements RoutingBackend {
  @override
  Future<RoutedPath> route(
    List<GeoPoint> waypoints, {
    required RouteDiscipline discipline,
    required RouteVariant variant,
    double? elevationGain,
    double? distanceMeters,
    Set<RoutePreference> preferences = const {},
  }) => throw UnimplementedError();

  @override
  Future<List<double?>> elevations(List<GeoPoint> points) async => [for (final _ in points) 100];
}

/// Windstill den ganzen Tag.
final class _Weather implements WeatherSource {
  @override
  Future<List<WeatherHour>> forecast(GeoPoint point, CalendarDay day) async => [
    for (var hour = 0; hour < 24; hour++)
      WeatherHour(time: DateTime(day.year, day.month, day.day, hour), temperature: 15, windSpeed: 0, windFrom: 0),
  ];
}

Future<void> _guidelines(WidgetTester tester) async {
  expect(tester.takeException(), isNull);
  await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
  await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  await expectLater(tester, meetsGuideline(textContrastGuideline));
}

/// Zwei Minuten mit 200 W, dann Zone 2.
const _short = CustomWorkout(
  id: 'kurz',
  title: 'Kurz',
  blocks: [
    CustomBlock(
      steps: [
        CustomStep(kind: WorkoutStepKind.interval, seconds: 120, target: CustomTarget.watts, value: 200),
        CustomStep(kind: WorkoutStepKind.interval, seconds: 180, target: CustomTarget.heartRateZone, value: 2),
      ],
    ),
  ],
);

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
          routingBackendProvider.overrideWithValue(_Terrain()),
          weatherSourceProvider.overrideWithValue(_Weather()),
          maxHeartRateProvider.overrideWith((ref) async => (value: 190, source: MaxHeartRateSource.own)),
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
    // Höchste Herzfrequenz laden (für Pulszonen).
    await tester.runAsync(() => container.read(maxHeartRateProvider.future));
    return container;
  }

  testWidgets('Nur der Name geändert: „Zurück“ fragt nach, statt still zu verwerfen', (tester) async {
    await open(tester);
    final workout = CustomWorkout.templates().first;
    final navigator = Navigator.of(tester.element(find.byType(IndoorScreen)));
    unawaited(navigator.push(MaterialPageRoute<void>(builder: (_) => CustomWorkoutEditorScreen(workout: workout))));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('quads:workout-titel')), 'Neuer Name');
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Änderungen verwerfen?'), findsOneWidget);
    await tester.tap(find.text('Weiter bearbeiten'));
    await tester.pumpAndSettle();
    expect(find.byType(CustomWorkoutEditorScreen), findsOneWidget);
  });

  testWidgets('Eigene Workouts: Vorlage anpassen, sichern, im ERG fahren', (tester) async {
    final semantics = tester.ensureSemantics();
    final container = await open(tester);

    await tester.scrollUntilVisible(find.text('Workout erstellen'), 200);
    await tester.ensureVisible(find.text('Workout erstellen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Workout erstellen'));
    await tester.pumpAndSettle();
    expect(find.text('Noch kein eigenes Workout.'), findsOneWidget);
    await _guidelines(tester);
    final template = find.text('Sweet Spot 3 × 10 min');
    await tester.scrollUntilVisible(template, 200);
    await tester.ensureVisible(template);
    await tester.pumpAndSettle();
    expect(template, findsOneWidget);
    await _guidelines(tester);

    await tester.tap(find.byKey(const ValueKey('quads:vorlage:vorlage-sweetspot')));
    await tester.pumpAndSettle();
    expect(find.text('Neues Workout'), findsOneWidget);
    expect(find.text('1:05 h · Ø 72 % FTP · 8 Abschnitte'), findsOneWidget);
    expect(find.text('Watt mit deiner FTP von 200 W.'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('quads:workout-titel')), 'Mein Sweet Spot');

    // Intervall: eine Minute länger, Ziel in Watt statt % FTP.
    await tester.tap(find.byKey(const ValueKey('quads:abschnitt:1:0')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Dauer erhöhen'));
    await tester.pump();
    expect(find.text('11:00'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilterChip, 'Watt'));
    await tester.pump();
    expect(find.text('180 W'), findsOneWidget);
    await _guidelines(tester);
    await tester.tap(find.byKey(const ValueKey('quads:abschnitt-uebernehmen')));
    await tester.pumpAndSettle();
    expect(find.text('Intervall · 11:00'), findsOneWidget);
    expect(find.text('180 W'), findsOneWidget);
    expect(find.text('1:08 h · Ø 73 % FTP · 8 Abschnitte'), findsOneWidget);

    // Eine Erholung weniger: Durchgänge 3 → 2.
    final repeat = find.byKey(const ValueKey('quads:wiederholung:1'));
    await tester.scrollUntilVisible(repeat, 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.descendant(of: repeat, matching: find.byTooltip('Durchgänge verringern')));
    await tester.pumpAndSettle();
    expect(find.descendant(of: repeat, matching: find.text('2 ×')), findsOneWidget);
    await _guidelines(tester);

    await tester.tap(find.byKey(const ValueKey('quads:workout-sichern')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Mein Sweet Spot'), -200);
    await tester.pumpAndSettle();
    expect(find.text('Mein Sweet Spot'), findsOneWidget);
    final stored = CustomWorkout.listFromJson(container.read(settingsStoreProvider).json(SettingsKeys.trainerWorkouts));
    expect(stored.single.title, 'Mein Sweet Spot');
    expect(stored.single.blocks[1].repeat, 2);
    expect(AppBackup.isBackedUp(SettingsKeys.trainerWorkouts), isTrue);

    Navigator.of(tester.element(find.byType(CustomWorkoutsScreen))).pop();
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Mein Sweet Spot'), 200);
    await tester.tap(find.text('Mein Sweet Spot'));
    await tester.pumpAndSettle();
    final ride = container.read(indoorRideProvider);
    expect(ride.kind, RideKind.workout);
    expect(ride.workout!.title, 'Mein Sweet Spot');
    expect(ride.isErg, isTrue);
    expect(find.text('Aufwärmen'), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const ValueKey('quads:workout-ziel'))).data, 'Ziel 100 W · 50–75 % FTP');
    transport.links['T1']!.ride(watts: 100, cadence: 90);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('jetzt 100 W'), findsOneWidget);
    expect(find.textContaining('Danach: Intervall 1/2 · 180 W · 11:00'), findsOneWidget);
    await _guidelines(tester);
    expect(ride.canSkipSegment, isTrue);

    // Automatische Pause (14.12.2026): drei Sekunden ohne Treten, dann steht die Uhr der Einheit, und der Trainer
    // lässt los; mit dem nächsten Tritt geht es mit dem Ziel weiter.
    final trainer = transport.links['T1']!;
    for (var index = 0; index < AutoPause.seconds; index++) {
      trainer.ride(watts: 0, cadence: 0);
      await tester.pump(const Duration(seconds: 1));
    }
    expect(ride.autoPaused, isTrue);
    final paused = ride.elapsed;
    expect(trainer.written(Ftms.controlPoint).last, roadSimulation(0));
    await tester.pump(const Duration(seconds: 5));
    expect(ride.elapsed, paused);
    expect(find.text('Pause – tritt an, dann geht es weiter.'), findsOneWidget);
    trainer.ride(watts: 100, cadence: 90);
    await tester.pump(const Duration(seconds: 1));
    expect(ride.autoPaused, isFalse);
    expect(ride.elapsed, paused + 1);
    expect(trainer.written(Ftms.controlPoint).last, Ftms.targetPower(100));
    ride.finish();
    await tester.pumpAndSettle();
    semantics.dispose();
  });

  testWidgets('Watt um 5 % ändern und Abschnitt überspringen', (tester) async {
    final container = await open(tester);
    final ride = container.read(indoorRideProvider);
    final trainer = transport.links['T1']!;
    ride.start(
      kind: RideKind.workout,
      workout: const TrainerWorkout(
        title: 'Test',
        segments: [
          TrainerSegment(seconds: 300, startWatts: 200, kind: WorkoutStepKind.interval, label: 'Hart'),
          TrainerSegment(seconds: 300, startWatts: 100, kind: WorkoutStepKind.recovery, label: 'Locker'),
        ],
      ),
    );
    trainer.ride(watts: 200, cadence: 90);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    final more = find.byKey(const ValueKey('quads:watt-mehr'));
    await tester.ensureVisible(more);
    await tester.tap(more);
    await tester.pump();
    expect(trainer.written(Ftms.controlPoint).last, Ftms.targetPower(210));
    expect(find.text('105 % Watt'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('quads:abschnitt-weiter')));
    await tester.pump();
    expect(ride.position!.segment.label, 'Locker');
    expect(trainer.written(Ftms.controlPoint).last, Ftms.targetPower(105));
    expect(ride.canSkipSegment, isFalse, reason: 'letzter Abschnitt');
    expect(find.byKey(const ValueKey('quads:abschnitt-weiter')), findsNothing);
    ride
      ..finish()
      ..start(kind: RideKind.rampTest);
    expect(ride.canChangeWorkout, isFalse);
    expect(ride.workoutIntensity, 100);
    ride.finish();
    await tester.pumpAndSettle();
  });

  testWidgets('Workout auf einer Strecke: Simulation oder ERG, Pulszone führt die Watt nach', (tester) async {
    final semantics = tester.ensureSemantics();
    final container = await open(tester);
    await container.read(customWorkoutsProvider.notifier).save(_short);
    await store.import(_flat('Lang', 91), fileName: 'lang.gpx');

    Future<void> chooseWorkout({required bool erg}) async {
      await tester.tap(find.byKey(const ValueKey('quads:strecken')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lang'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.byKey(const ValueKey('quads:strecke-workout')), 200);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('quads:strecke-workout')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byWidgetPredicate((widget) => widget is CheckedPopupMenuItem && (widget.child as Text?)?.data == 'Kurz'),
      );
      await tester.pumpAndSettle();
      if (!erg) {
        await tester.tap(find.text('Simulation'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Simulation: Die Steigung bestimmt den Widerstand'), findsOneWidget);
      } else {
        expect(find.textContaining('ERG: Der Trainer hält die Watt des Workouts'), findsOneWidget);
      }
      await _guidelines(tester);
      await tester.scrollUntilVisible(find.byKey(const ValueKey('quads:losfahren')), 200);
      await tester.pumpAndSettle();
      // Mitte des Bildschirms: unten liegt die Reiterleiste, und Abschnitte darüber verschieben den Knopf.
      unawaited(
        Scrollable.ensureVisible(tester.element(find.byKey(const ValueKey('quads:losfahren'))), alignment: 0.5),
      );
      await tester.tap(find.byKey(const ValueKey('quads:losfahren')));
      await tester.pumpAndSettle();
    }

    // Simulation: Steigung als Widerstand, das Workout zeigt nur die Ziele.
    await chooseWorkout(erg: false);
    final ride = container.read(indoorRideProvider);
    expect(ride.kind, RideKind.route);
    expect(ride.workout!.title, 'Kurz');
    expect(ride.isErg, isFalse);
    expect(ride.targetWatts, 200);
    expect(
      find.text('Die Steigung bestimmt den Widerstand – triff die Watt mit Gang und Trittfrequenz.'),
      findsOneWidget,
    );
    final gear = ride.gear;
    ride.shift(1);
    expect(ride.gear, gear + 1, reason: 'in der Simulation wird geschaltet');
    ride.finish();
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(const ValueKey('quads:fertig')), 200);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('quads:fertig')));
    await tester.pumpAndSettle();

    // ERG: der Trainer hält 200 W, die Strecke bestimmt das Tempo.
    await chooseWorkout(erg: true);
    expect(ride.isErg, isTrue);
    transport.links['T1']!.ride(watts: 200, cadence: 90, heartRate: 120);
    await tester.pump(const Duration(seconds: 1));
    expect(ride.lastCommand, const SetTargetPower(200));
    expect(ride.speedKmh, greaterThan(0));
    expect(find.text('jetzt 200 W'), findsOneWidget);
    for (var second = 1; second < 125; second++) {
      transport.links['T1']!.ride(watts: 200, cadence: 90, heartRate: 120);
      await tester.pump(const Duration(seconds: 1));
    }
    // Zone 2 bei HFmax 190: 114–132 bpm; Start mit 65 % der FTP.
    expect(find.text('Puls 114–132 bpm'), findsOneWidget);
    expect(ride.targetWatts, 130);
    // Puls zu hoch: nach einer Minute im Abschnitt 5 W weniger.
    for (var second = 0; second < 60; second++) {
      transport.links['T1']!.ride(watts: 130, cadence: 90, heartRate: 150);
      await tester.pump(const Duration(seconds: 1));
    }
    expect(ride.pulseOffset, -5);
    expect(ride.targetWatts, 125);
    expect(find.text('Watt -5 für den Puls'), findsOneWidget);
    await _guidelines(tester);
    // Das Workout endet; die Fahrt geht auf der Strecke weiter (Vorgabe seit dem 23.12.2026).
    for (var second = 0; second < 150 && ride.workout != null; second++) {
      transport.links['T1']!.ride(watts: 125, cadence: 90, heartRate: 128);
      await tester.pump(const Duration(seconds: 1));
    }
    expect(ride.phase, RidePhase.riding);
    expect(ride.elapsed, 300);
    expect(ride.isErg, isFalse);
    transport.links['T1']!.ride(watts: 125, cadence: 90, heartRate: 128);
    await tester.pump(const Duration(seconds: 1));
    ride.finish();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(ride.goalReached, isFalse, reason: 'die Strecke ist noch nicht zu Ende');
    expect(ride.recording!.title, 'Kurz · Lang');
    expect(ride.recording!.laps, hasLength(3));
    semantics.dispose();
  });
}
