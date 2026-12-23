// AIronQuads (Auftrag vom 23.12.2026): Strecke weiterfahren, ERG und Simulation während der Fahrt, Leistungsband, nach
// dem Workout weiter, geschätzte Zeit, FTP nur für diese Fahrt.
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

/// Flache GPX nach Norden, je 0,001° (≈ 111 m).
Uint8List _flat(String name, int count) => Uint8List.fromList(
  utf8.encode(
    '<gpx><metadata><name>$name</name></metadata><trk><trkseg>'
    '${[for (var i = 0; i < count; i++) '<trkpt lat="${50 + i * 0.001}" lon="8"><ele>100</ele></trkpt>'].join()}'
    '</trkseg></trk></gpx>',
  ),
);

const _short = CustomWorkout(
  id: 'kurz',
  title: 'Kurz',
  blocks: [
    CustomBlock(
      steps: [CustomStep(kind: WorkoutStepKind.interval, seconds: 20, target: CustomTarget.watts, value: 200)],
    ),
  ],
);

Future<void> _guidelines(WidgetTester tester) async {
  expect(tester.takeException(), isNull);
  await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
  await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  await expectLater(tester, meetsGuideline(textContrastGuideline));
}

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
    return container;
  }

  Future<void> show(WidgetTester tester) async {
    Navigator.of(tester.element(find.byType(LiquidTabBar)))
        .push(MaterialPageRoute<void>(builder: (_) => const IndoorScreen()));
    await tester.pumpAndSettle();
  }

  Future<void> ride(WidgetTester tester, int seconds, {int watts = 200}) async {
    for (var second = 0; second < seconds; second++) {
      transport.links['T1']!.ride(watts: watts, cadence: 90);
      await tester.pump(const Duration(seconds: 1));
    }
  }

  Future<void> tapKey(WidgetTester tester, String key) async {
    final target = find.byKey(ValueKey(key));
    if (target.evaluate().isEmpty) await tester.scrollUntilVisible(target, 200);
    unawaited(Scrollable.ensureVisible(tester.element(target), alignment: 0.5));
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  testWidgets('Strecke weiterfahren: Stand auf der Startseite, Vorschau mit Startpunkt, danach fertig', (tester) async {
    final semantics = tester.ensureSemantics();
    final container = await open(tester);
    final saved = await store.import(_flat('Kanalweg', 28), fileName: 'kanal.gpx');
    await show(tester);
    expect(find.text('Weiterfahren'), findsNothing);
    await tapKey(tester, 'quads:strecken');
    final facts = tester.widget<ListTile>(find.byKey(ValueKey('quads:strecke:${saved.id}'))).subtitle! as Text;
    expect(facts.data, matches(r'^3 km · 0 hm · ≈ \d+ min'));
    await tester.tap(find.text('Kanalweg'));
    await tester.pumpAndSettle();
    expect(find.textContaining('bei 75 % FTP'), findsOneWidget);
    await tapKey(tester, 'quads:losfahren');
    final controller = container.read(indoorRideProvider);
    await ride(tester, 150);
    expect(container.read(routeProgressProvider).single.id, saved.id, reason: 'schon während der Fahrt gemerkt');
    final first = controller.distanceMeters;
    controller.finish();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    await tapKey(tester, 'quads:fertig');

    final row = find.byKey(ValueKey('quads:weiter:${saved.id}'));
    expect(row, findsOneWidget);
    final km = GermanFormat.decimal(first / 1000);
    expect(find.textContaining(RegExp('^Weiter ab km $km · noch .* km · ≈ \\d+ min\$')), findsOneWidget);
    await _guidelines(tester);
    await tester.tap(row);
    await tester.pumpAndSettle();
    await tapKey(tester, 'quads:losfahren');
    expect(controller.route!.length, closeTo(saved.length - first, 120));
    await ride(tester, 400);
    expect(controller.phase, RidePhase.finished);
    expect(container.read(routeProgressProvider), isEmpty, reason: 'zu Ende gefahren');
    semantics.dispose();
  });

  testWidgets('Angefangene Strecke nicht mehr anbieten', (tester) async {
    final container = await open(tester);
    final saved = await store.import(_flat('Kanalweg', 28), fileName: 'kanal.gpx');
    container
        .read(routeProgressProvider.notifier)
        .update(
          RouteOrigin.at(
            store.routes[saved]!,
            id: saved.id,
            title: 'Kanalweg',
            wanted: 0,
          ).progress(1200, date: DateTime(2026, 12, 23)),
        );
    await show(tester);
    await tester.tap(find.byKey(ValueKey('quads:weiter-entfernen:${saved.id}')));
    await tester.pumpAndSettle();
    expect(find.text('Weiterfahren'), findsNothing);
    expect(container.read(settingsStoreProvider).json(SettingsKeys.trainerProgress), isEmpty);
  });

  testWidgets('ERG und Simulation während der Fahrt; Leistungsband mit Zone', (tester) async {
    final semantics = tester.ensureSemantics();
    final container = await open(tester);
    await show(tester);
    final controller = container.read(indoorRideProvider)..start();
    await ride(tester, 12, watts: 203);
    expect(controller.isErg, isFalse);
    expect(find.bySemanticsLabel(RegExp('^Leistung der letzten 5 Minuten, jetzt Zone 4 · Schwelle')), findsOneWidget);
    final trainer = transport.links['T1']!..writes.clear();

    // Freie Fahrt: ERG hält die Watt von eben, Schalten verschiebt sie.
    await tapKey(tester, 'quads:modus');
    controller.setErg(true);
    await tester.pump();
    expect(controller.isErg, isTrue);
    expect(controller.targetWatts, 205);
    expect(trainer.written(Ftms.controlPoint).last, Ftms.targetPower(205));
    controller.shift(1);
    expect(controller.targetWatts, 210);
    await tester.pumpAndSettle();
    await _guidelines(tester);
    controller.setErg(false);
    await tester.pumpAndSettle();
    expect(controller.targetWatts, isNull);
    expect(find.text('Schwerste Gänge'), findsOneWidget);

    // Einheit: In der Simulation bleibt das Ziel stehen.
    controller
      ..reset()
      ..start(kind: RideKind.workout, workout: _short.toTrainer(ftp: 250));
    await ride(tester, 2);
    expect(controller.isErg, isTrue);
    controller.setErg(false);
    expect((controller.isErg, controller.targetWatts), (false, 200));
    // FTP-Test: immer ERG.
    controller
      ..reset()
      ..start(kind: RideKind.rampTest);
    expect(controller.canSwitchErg, isFalse);
    controller.setErg(false);
    expect(controller.isErg, isTrue);
    controller.reset();
    await tester.pumpAndSettle();
    semantics.dispose();
  });

  testWidgets('Nach dem Workout geht es auf der Strecke in der Simulation weiter', (tester) async {
    final container = await open(tester);
    final saved = await store.import(_flat('Kanalweg', 10), fileName: 'kanal.gpx');
    container.read(customWorkoutsProvider.notifier).save(_short).ignore();
    await show(tester);
    await tapKey(tester, 'quads:strecken');
    await tester.tap(find.text('Kanalweg'));
    await tester.pumpAndSettle();
    await tapKey(tester, 'quads:strecke-workout');
    await tester.tap(find.text('Kurz').last);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(const ValueKey('quads:nach-workout')), 100);
    expect(find.textContaining('danach fährst du die Strecke in der Simulation weiter'), findsOneWidget);
    await tapKey(tester, 'quads:losfahren');
    final controller = container.read(indoorRideProvider);
    expect(controller.isErg, isTrue);
    await ride(tester, 25);
    expect(controller.phase, RidePhase.riding);
    expect((controller.workout, controller.isErg), (null, false));
    await ride(tester, 200);
    expect(controller.phase, RidePhase.finished);
    expect(controller.goalReached, isTrue);
    expect(controller.recording!.title, 'Kurz · Kanalweg');
    expect(controller.recording!.laps, [(start: 0, kind: WorkoutStepKind.interval), (start: 20, kind: null)]);

    // Ohne den Schalter endet die Fahrt wie bisher mit dem Workout.
    controller
      ..reset()
      ..start(kind: RideKind.route, route: store.routes[saved], workout: _short.toTrainer(ftp: 250));
    await ride(tester, 22);
    expect(controller.phase, RidePhase.finished);
    controller.reset();
    await tester.pumpAndSettle();
  });

  testWidgets('FTP nur für diese Fahrt: Einheiten rechnen damit, danach gilt wieder das Profil', (tester) async {
    final semantics = tester.ensureSemantics();
    final container = await open(tester);
    await container.read(indoorSaveFtpProvider)(250);
    await show(tester);
    // Der Vorschlag für heute liest die Datenbank; sie antwortet nur in echter Zeit.
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tapKey(tester, 'quads:fahrt-ftp');
    await tester.tap(find.byKey(const ValueKey('quads:fahrt-ftp-weniger')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('quads:fahrt-ftp-weniger')));
    await tester.pumpAndSettle();
    expect(find.text('240 W'), findsOneWidget);
    await _guidelines(tester);
    await tester.tap(find.text('Fertig'));
    await tester.pumpAndSettle();
    expect(find.text('240 W – nur für die nächste Fahrt'), findsOneWidget);
    expect(container.read(indoorFtpProvider), 240);
    expect(container.read(profileFtpProvider), 250);

    final controller = container.read(indoorRideProvider)..start();
    expect(controller.ftp, 240);
    await ride(tester, 3);
    controller.finish();
    expect(controller.recording!.ftp, 250, reason: 'Belastung zählt mit der FTP aus dem Profil');
    await tester.pumpAndSettle();
    expect(container.read(indoorFtpProvider), 250);
    controller.reset();
    await tester.pumpAndSettle();
    semantics.dispose();
  });
}
