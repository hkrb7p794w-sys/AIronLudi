import 'dart:async';

import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/endurance/endurance_controller.dart';
import 'package:aironludi/features/indoor/indoor_providers.dart';
import 'package:aironludi/features/indoor/indoor_ride_controller.dart';
import 'package:aironludi/features/indoor/indoor_screen.dart';
import 'package:aironludi/features/training/training_screen.dart';
import 'package:aironludi/services/health/health_writer.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/services/trainer/trainer_transport.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../app_test.dart' show app;
import '../support/fake_heart_rate_transport.dart';
import '../support/fake_trainer_transport.dart';
import '../support/road_simulation.dart';

/// Merkt sich die Fahrten, die in Health gespeichert würden.
final class _RideWriter implements RideSaving {
  final rides = <RideRecording>[];

  @override
  Future<bool> get isAvailable async => true;

  @override
  Future<void> saveRide(RideRecording ride) async => rides.add(ride);
}

/// AIronQuads (Entscheidung vom 13.12.2026): freie Fahrt mit Click, ERG und FTP-Rampentest.
/// Barrierefreiheit: Tap-Flächen, Beschriftung, Kontrast, kein Überlauf.
Future<void> _guidelines(WidgetTester tester) async {
  expect(tester.takeException(), isNull);
  await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
  await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  await expectLater(tester, meetsGuideline(textContrastGuideline));
}

void main() {
  late FakeTrainerTransport transport;
  late _RideWriter health;

  Future<ProviderContainer> open(
    WidgetTester tester, {
    bool season = false,
    bool pairController = true,
    bool bothHalves = false,
  }) async {
    transport = FakeTrainerTransport()
      ..services['T1'] = {Ftms.service}
      ..services['C1'] = {ZwiftProtocol.service}
      ..services['C2'] = {ZwiftProtocol.service};
    health = _RideWriter();
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final root = await tester.runAsync(
      () => app(
        onboarded: true,
        overrides: [
          trainerTransportProvider.overrideWithValue(transport),
          heartRateTransportProvider.overrideWithValue(FakeHeartRateTransport()),
          rideWriterProvider.overrideWithValue(health),
        ],
      ),
    ) as UncontrolledProviderScope;
    final container = root.container;
    final store = container.read(settingsStoreProvider);
    store.setJson(SettingsKeys.trainerDevice, const PairedTrainerDevice(id: 'T1', name: 'D100').toJson()).ignore();
    if (pairController) {
      store
          .setJson(
            SettingsKeys.trainerController,
            const PairedTrainerDevice(id: 'C1', name: 'Zwift Click', zwiftKind: ZwiftDeviceKind.clickV2Right).toJson(),
          )
          .ignore();
    }
    if (bothHalves) {
      store
          .setJson(
            SettingsKeys.trainerController2,
            const PairedTrainerDevice(
              id: 'C2',
              name: 'Zwift Click (links)',
              zwiftKind: ZwiftDeviceKind.clickV2Left,
            ).toJson(),
          )
          .ignore();
    }
    if (season) {
      final settings = container.read(coachSettingsProvider);
      settings.profile = settings.profile.copy()..mode = ProfileMode.season;
    }
    await tester.pumpWidget(root);
    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.byType(LiquidTabBar)))
        .push(MaterialPageRoute<void>(builder: (_) => const IndoorScreen()));
    await tester.pumpAndSettle();
    return container;
  }

  Future<void> second(WidgetTester tester, {int watts = 200, int cadence = 90}) async {
    transport.links['T1']!.ride(watts: watts, cadence: cadence);
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('Freie Fahrt: Werte, schalten mit Click und Knopf, Steigung, Auswertung', (tester) async {
    final semantics = tester.ensureSemantics();
    final container = await open(tester);
    expect(find.text('D100'), findsOneWidget);
    expect(find.textContaining('Verbunden'), findsWidgets);
    await tester.scrollUntilVisible(find.byKey(const ValueKey('quads:einstellungen')), 200);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    await _guidelines(tester);
    await tester.fling(find.byType(ListView), const Offset(0, 2000), 3000);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('quads:frei')));
    await tester.pump();
    final trainer = transport.links['T1']!;
    await second(tester);
    expect(find.text('Freie Fahrt'), findsOneWidget);
    expect(find.bySemanticsLabel('Leistung: 200 W'), findsOneWidget);
    expect(find.bySemanticsLabel('Gang 12 von 24'), findsOneWidget);
    await _guidelines(tester);

    // Click v2: „+“ drücken und loslassen.
    trainer.writes.clear();
    transport.links['C1']!
      ..emit(ZwiftProtocol.measurement, [0x23, 0x08, 0xff, 0xdf, 0xff, 0xff, 0x0f])
      ..emit(ZwiftProtocol.measurement, [0x23, 0x08, 0xff, 0xff, 0xff, 0xff, 0x0f]);
    await tester.pump();
    expect(find.bySemanticsLabel('Gang 13 von 24'), findsOneWidget);
    // Ohne Schaltung im Trainer rechnet die App die Watt für Gang und Trittfrequenz.
    final targets = trainer.written(Ftms.controlPoint);
    expect(targets, isNotEmpty);
    expect(targets.last.first, 0x05);

    await tester.tap(find.byKey(const ValueKey('quads:runter')));
    await tester.pump();
    expect(find.bySemanticsLabel('Gang 12 von 24'), findsOneWidget);

    await tester.scrollUntilVisible(find.text('Schaltung'), 200);
    await tester.tap(find.text('Schaltung'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Über die Steigung'));
    await tester.pumpAndSettle();
    expect(find.text('Über die Steigung'), findsOneWidget);
    expect(trainer.written(Ftms.controlPoint).last, roadSimulation(0));

    for (var index = 0; index < 60; index++) {
      await second(tester);
    }
    await tester.scrollUntilVisible(find.byKey(const ValueKey('quads:ende')), 200);
    await tester.tap(find.byKey(const ValueKey('quads:ende')));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Ø Leistung: 200 W'), findsOneWidget);
    expect(find.bySemanticsLabel('Beste Minute: 200 W'), findsOneWidget);

    // Aufzeichnung: ab einer Minute von selbst im Verlauf, mit FIT-Datei und Bericht.
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Im Verlauf gespeichert'), 200);
    final repository = container.read(activityRepositoryProvider);
    final saved = (await tester.runAsync(repository.all))!.where((activity) => activity.typeKey == 'indoor_cycling');
    expect(saved, hasLength(1));
    expect(saved.single.name, 'Freie Fahrt (AIronQuads)');
    expect(saved.single.durationSeconds, 61);
    expect(saved.single.averagePower, 200);
    expect(ManualActivity.isManual(saved.single.id), isTrue);
    expect(container.read(garminSyncServiceProvider).reportStore.report(saved.single.id), isNotNull);
    expect(find.byKey(const ValueKey('quads:export-intervals')), findsNothing, reason: 'ohne API-Key');
    expect(
      tester.widget<ListTile>(find.byKey(const ValueKey('quads:export-garmin'))).enabled,
      isFalse,
      reason: 'nicht bei Garmin angemeldet',
    );
    await _guidelines(tester);

    // Löschen und wieder speichern.
    await tester.tap(find.byKey(const ValueKey('quads:verlauf-loeschen')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(find.text('Nicht im Verlauf'), findsOneWidget);
    expect((await tester.runAsync(repository.all))!.where((activity) => activity.typeKey == 'indoor_cycling'), isEmpty);
    await tester.tap(find.byKey(const ValueKey('quads:verlauf-speichern')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(find.text('Im Verlauf gespeichert'), findsOneWidget);

    // Health: Rad drinnen mit Strecke und Energie.
    await tester.scrollUntilVisible(find.byKey(const ValueKey('quads:export-health')), 200);
    await tester.tap(find.byKey(const ValueKey('quads:export-health')));
    await tester.pumpAndSettle();
    expect(health.rides.single.timerSeconds, 61);
    expect(find.textContaining('eingetragen.'), findsOneWidget);

    await tester.scrollUntilVisible(find.byKey(const ValueKey('quads:fertig')), 200);
    await tester.tap(find.byKey(const ValueKey('quads:fertig')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('quads:frei')), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('Automatische Pause und Schaltung (14.12.2026): Zeit ab dem ersten Tritt, Halt im Stand, „Im Trainer“ '
      'ohne Schaltung rechnet, zurück zu „Automatisch“', (tester) async {
    final semantics = tester.ensureSemantics();
    final container = await open(tester, pairController: false);
    final store = container.read(settingsStoreProvider);
    // Mitte des Bildschirms: oben die Leiste, unten die Reiter.
    Future<void> centered(Finder finder) async {
      unawaited(Scrollable.ensureVisible(tester.element(finder), alignment: 0.5));
      await tester.pumpAndSettle();
    }

    Future<void> openSettings() async {
      final row = find.byKey(const ValueKey('quads:einstellungen'));
      await tester.scrollUntilVisible(row, 200);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await centered(row);
      await tester.tap(row);
      await tester.pumpAndSettle();
    }

    Future<void> closeSettings() async {
      Navigator.of(tester.element(find.byKey(const ValueKey('quads:autopause')))).pop();
      await tester.pumpAndSettle();
      await tester.fling(find.byType(ListView), const Offset(0, 2000), 3000);
      await tester.pumpAndSettle();
    }

    final toggle = find.byKey(const ValueKey('quads:autopause'));
    await openSettings();
    expect(tester.widget<SwitchListTile>(toggle).value, isTrue, reason: 'ohne Wahl an');
    await closeSettings();

    await centered(find.byKey(const ValueKey('quads:frei')));
    await tester.tap(find.byKey(const ValueKey('quads:frei')));
    await tester.pump();
    final ride = container.read(indoorRideProvider);
    final trainer = transport.links['T1']!;
    expect(ride.autoPaused, isTrue);
    expect(find.text('Tritt an, dann läuft die Zeit.'), findsOneWidget);
    expect(trainer.written(Ftms.controlPoint).last, roadSimulation(0), reason: 'leicht antreten');
    await _guidelines(tester);
    await tester.pump(const Duration(seconds: 4));
    expect(ride.elapsed, 0);

    for (var index = 0; index < 20; index++) {
      await second(tester);
    }
    expect(ride.autoPaused, isFalse);
    expect(ride.elapsed, 20);

    // Aufhören zu treten: Das Rad rollt aus und hält dann an.
    var coasted = 0;
    while (!ride.autoPaused && coasted < 300) {
      await second(tester, watts: 0, cadence: 0);
      coasted += 1;
    }
    expect(ride.autoPaused, isTrue);
    expect(coasted, greaterThan(AutoPause.seconds), reason: 'erst rollt es noch');
    final paused = ride.elapsed;
    final meters = ride.distanceMeters;
    await tester.pump(const Duration(seconds: 10));
    expect(ride.elapsed, paused);
    expect(ride.distanceMeters, meters);
    expect(find.text('Pause – tritt an, dann geht es weiter.'), findsOneWidget);
    await second(tester);
    expect(ride.autoPaused, isFalse);
    expect(ride.elapsed, paused + 1);

    // „Im Trainer“ gewählt, aber der Trainer hat keine Zwift-Schaltung: Die App rechnet die Watt, sonst wirkte der Gang
    // nicht.
    await tester.scrollUntilVisible(find.text('Schaltung'), 200);
    await tester.tap(find.text('Schaltung'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('quads:schaltung:trainer')));
    await tester.pumpAndSettle();
    expect(find.text('Im Trainer – die Schaltung antwortet nicht, die App rechnet'), findsOneWidget);
    expect(store.json(SettingsKeys.trainerShifting), 'trainer');
    trainer.writes.clear();
    await tester.tap(find.byKey(const ValueKey('quads:hoch')));
    await tester.pump();
    expect(trainer.written(Ftms.controlPoint).last.first, 0x05, reason: 'ERG mit berechneten Watt');

    await tester.tap(find.text('Schaltung'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('quads:schaltung:auto')));
    await tester.pumpAndSettle();
    expect(find.text('Berechnet (automatisch)'), findsOneWidget);
    expect(store.contains(SettingsKeys.trainerShifting), isFalse);

    ride.finish();
    await tester.pumpAndSettle();
    ride.reset();
    await tester.pumpAndSettle();

    // Ausgeschaltet: Die Zeit läuft sofort, gemerkt für die nächste Fahrt.
    await openSettings();
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    await closeSettings();
    expect(store.boolValue(SettingsKeys.trainerAutoPause), isFalse);
    expect(store.contains(SettingsKeys.trainerAutoPause), isTrue);
    await centered(find.byKey(const ValueKey('quads:frei')));
    await tester.tap(find.byKey(const ValueKey('quads:frei')));
    await tester.pump();
    expect(ride.autoPaused, isFalse);
    await tester.pump(const Duration(seconds: 3));
    expect(ride.elapsed, 3);
    ride.finish();
    await tester.pumpAndSettle();
    semantics.dispose();
  });

  testWidgets('FTP-Test: Rampe im ERG, Ergebnis übernehmen (Saisonplan)', (tester) async {
    final semantics = tester.ensureSemantics();
    final container = await open(tester, season: true, pairController: false);
    final before = container.read(coachSettingsProvider).season.ftpWatts;
    await tester.tap(find.byKey(const ValueKey('quads:ftp')));
    await tester.pump();
    final trainer = transport.links['T1']!;
    await second(tester, watts: 120);
    expect(find.text('FTP-Test'), findsOneWidget);
    expect(find.text('Einfahren'), findsOneWidget);
    expect(trainer.written(Ftms.controlPoint).last.first, 0x05, reason: 'ERG');

    for (var index = 1; index < RampTest.warmupSeconds; index++) {
      await second(tester, watts: 150);
    }
    for (var index = 0; index < 3 * RampTest.stepSeconds; index++) {
      await second(tester, watts: 300);
    }
    for (var index = 0; index < 12; index++) {
      await second(tester, watts: 0, cadence: 0);
    }
    // Die Fahrt wird im Verlauf gespeichert (Datenbank außerhalb der Testuhr).
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Deine FTP: 225 W'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('quads:ftp-uebernehmen')));
    await tester.pumpAndSettle();
    expect(container.read(coachSettingsProvider).season.ftpWatts, 225);
    expect(before, isNot(225));
    expect(
      container.read(coachSettingsProvider).tests.any((test) => test.kind == TestKind.ftp && test.value == 225),
      isTrue,
    );
    expect(find.textContaining('Übernommen'), findsOneWidget);
    semantics.dispose();
  });

  void rideWithoutCadence(int watts) =>
      transport.links['T1']!.emit(Ftms.indoorBikeData, [0x40, 0x00, 0, 0, watts & 0xff, watts >> 8]);

  Future<void> secondsWithoutCadence(WidgetTester tester, int count, {required int Function() watts}) async {
    for (var index = 0; index < count; index++) {
      rideWithoutCadence(watts());
      await tester.pump(const Duration(seconds: 1));
    }
  }

  Future<void> settleSummary(WidgetTester tester) async {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
  }

  testWidgets('Rampe ohne Trittfrequenz läuft über Minute 6 hinaus und endet erst nach dem Aufhören', (tester) async {
    final semantics = tester.ensureSemantics();
    final container = await open(tester, season: true, pairController: false);
    final ride = container.read(indoorRideProvider);
    await tester.tap(find.byKey(const ValueKey('quads:ftp')));
    await tester.pump();
    await secondsWithoutCadence(tester, 8 * 60, watts: () => ride.targetWatts!);
    expect(ride.phase, RidePhase.riding);
    expect(ride.samples.last.cadence, isNull);
    final best = RideSummary.bestAverage([for (final sample in ride.samples) sample.power!], 60)!;
    await secondsWithoutCadence(tester, 9, watts: () => 40);
    expect(ride.phase, RidePhase.riding);
    await secondsWithoutCadence(tester, 1, watts: () => 40);
    expect(ride.phase, RidePhase.finished);
    await settleSummary(tester);
    expect(ride.testFtp, (best * RampTest.ftpShare).round());
    expect(find.bySemanticsLabel('Deine FTP: ${ride.testFtp} W'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('Rampe: nach „Weiter“ zählen nur die Sekunden seit dem Weiterfahren', (tester) async {
    final container = await open(tester, pairController: false);
    final ride = container.read(indoorRideProvider);
    await tester.tap(find.byKey(const ValueKey('quads:ftp')));
    await tester.pump();
    await secondsWithoutCadence(tester, 400, watts: () => ride.targetWatts!);
    await secondsWithoutCadence(tester, 5, watts: () => 0);
    ride.pause();
    await tester.pump();
    ride.resume();
    await secondsWithoutCadence(tester, 9, watts: () => 0);
    expect(ride.phase, RidePhase.riding);
    await secondsWithoutCadence(tester, 1, watts: () => 0);
    expect(ride.phase, RidePhase.finished);
    await settleSummary(tester);
  });

  testWidgets('Zu kurzer Rampentest zeigt keinen Wert und kein „FTP übernehmen“', (tester) async {
    final container = await open(tester, pairController: false);
    final ride = container.read(indoorRideProvider);
    await tester.tap(find.byKey(const ValueKey('quads:ftp')));
    await tester.pump();
    await secondsWithoutCadence(tester, RampTest.warmupSeconds + 90, watts: () => ride.targetWatts!);
    await secondsWithoutCadence(tester, 10, watts: () => 0);
    expect(ride.phase, RidePhase.finished);
    await settleSummary(tester);
    expect(ride.testFtp, isNull);
    expect(find.textContaining('Der Test war zu kurz für eine FTP.'), findsOneWidget);
    expect(find.byKey(const ValueKey('quads:ftp-uebernehmen')), findsNothing);
  });

  testWidgets('Startzeile der Rampe nennt Watt passend zur FTP und die Dauer', (tester) async {
    final container = await open(tester, pairController: false);
    await container.read(indoorSaveFtpProvider)(140);
    await tester.pumpAndSettle();
    expect(find.text('Start bei 70 W, jede Minute 10 W mehr, bis es nicht mehr geht (etwa 15 min)'), findsOneWidget);
  });

  testWidgets('FTP-Test 20 Minuten (21.12.2026): ERG an der FTP, 95 % der besten 20 Minuten', (tester) async {
    final semantics = tester.ensureSemantics();
    final container = await open(tester, season: true, pairController: false);
    final ride = container.read(indoorRideProvider);
    final row = find.byKey(const ValueKey('quads:ftp20'));
    await tester.scrollUntilVisible(row, 200);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pump();
    final trainer = transport.links['T1']!;
    await second(tester, watts: 120);
    expect(ride.kind, RideKind.ftpTest20);
    expect(ride.autoPaused, isFalse, reason: 'Test ohne automatische Pause');
    expect(find.text('FTP-Test 20 min'), findsOneWidget);
    expect(trainer.written(Ftms.controlPoint).last.first, 0x05, reason: 'ERG');

    const before = TwentyMinuteTest.warmupSeconds + TwentyMinuteTest.openerSeconds + TwentyMinuteTest.easySeconds;
    for (var index = 1; index < before; index++) {
      await second(tester, watts: 150);
    }
    expect(find.text('20 Minuten so hart wie möglich'), findsWidgets);
    for (var index = 0; index < TwentyMinuteTest.testSeconds; index++) {
      await second(tester, watts: 280);
    }
    ride.finish();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Deine FTP: 266 W'), findsOneWidget);
    expect(find.text('Deine FTP (95 % der besten 20 Minuten)'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('quads:ftp-uebernehmen')));
    await tester.pumpAndSettle();
    expect(container.read(coachSettingsProvider).season.ftpWatts, 266);
    semantics.dispose();
  });

  testWidgets('Große Schrift: Die Fahrt steht genau einmal im Verlauf, mit und ohne Scrollen', (tester) async {
    final container = await open(tester, pairController: false);
    final ride = container.read(indoorRideProvider)..start();
    for (var index = 0; index < 70; index++) {
      await second(tester);
    }
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pump();
    await tester.scrollUntilVisible(find.byKey(const ValueKey('quads:runter')), 200);
    expect(tester.getSize(find.byKey(const ValueKey('quads:runter'))).width, greaterThan(64));
    // Ende ohne neues Bild (Bildschirm gesperrt).
    await tester.runAsync(() async {
      ride.finish();
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    Future<int> count() async {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      final all = await tester.runAsync(container.read(activityRepositoryProvider).all);
      return all!.where((activity) => RideRecording.isRide(activity.id)).length;
    }

    expect(await count(), 1);
    await tester.pumpAndSettle();
    for (var round = 0; round < 3; round++) {
      await tester.fling(find.byType(ListView).last, const Offset(0, -2000), 4000);
      await tester.pumpAndSettle();
      await tester.fling(find.byType(ListView).last, const Offset(0, 2000), 4000);
      await tester.pumpAndSettle();
    }
    expect(await count(), 1);
  });

  testWidgets('FTP übernehmen ohne Saisonplan und ohne Ausdauerplan: gilt sofort und für die nächste Fahrt', (
    tester,
  ) async {
    final container = await open(tester, pairController: false);
    final settings = container.read(coachSettingsProvider);
    final season = settings.season.ftpWatts;
    final ride = container.read(indoorRideProvider);
    expect(container.read(indoorFtpProvider), isNull);
    await container.read(indoorSaveFtpProvider)(225);
    await tester.pumpAndSettle();
    expect(container.read(indoorFtpProvider), 225);
    expect(settings.tests.single.value, 225);
    expect(settings.season.ftpWatts, season, reason: 'Saisonwerte bleiben unberührt');
    expect(EnduranceController.thresholdsFor(null, settings).ftpWatts, 225);
    ride.start();
    expect(ride.ftp, 225);
    ride.finish();
    await tester.pumpAndSettle();
  });

  testWidgets('Ohne gekoppelten Trainer: koppeln statt fahren', (tester) async {
    transport = FakeTrainerTransport();
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final root = await tester.runAsync(
      () => app(onboarded: true, overrides: [trainerTransportProvider.overrideWithValue(transport)]),
    ) as UncontrolledProviderScope;
    final settings = root.container.read(coachSettingsProvider);
    settings.profile = settings.profile.copy()..sports = [...settings.profile.sports, TrainingSport.bike];
    await tester.pumpWidget(root);
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(LiquidTabBar), matching: find.text('Training')));
    await tester.pumpAndSettle();
    expect(find.byType(TrainingScreen), findsOneWidget);
    await tester.scrollUntilVisible(find.text('AIronQuads'), 200);
    await tester.tap(find.text('AIronQuads'));
    await tester.pumpAndSettle();
    expect(find.text('Koppel deinen Smart-Trainer, um zu fahren.'), findsOneWidget);
    final free = tester.widget<ListTile>(
      find.descendant(of: find.byKey(const ValueKey('quads:frei')), matching: find.byType(ListTile)),
    );
    expect(free.enabled, isFalse);

    await tester.tap(find.text('Trainer koppeln'));
    await tester.pumpAndSettle();
    expect(find.text('Geräte für AIronQuads'), findsOneWidget);
    await tester.tap(find.text('Suchen'));
    await tester.pump();
    transport.found(FoundTrainerDevice(id: 'T9', name: 'D100', rssi: -50, services: {fullBleUuid(Ftms.service)}));
    await tester.pump();
    expect(find.text('Trainer · Empfang gut'), findsOneWidget);
    await tester.tap(find.text('D100'));
    await tester.pumpAndSettle();
    expect(transport.connectedIds, ['T9']);
    expect(find.textContaining('Verbunden'), findsWidgets);
  });

  testWidgets('Beide Hälften des Click v2: zwei Controller, einzeln vergessen (Wunsch vom 14.12.2026)', (tester) async {
    await open(tester, bothHalves: true);
    expect(find.textContaining('Zwift Click: '), findsOneWidget);
    expect(find.textContaining('Zwift Click (links): '), findsOneWidget);
    expect(transport.connectedIds, containsAll(['T1', 'C1', 'C2']));

    await tester.tap(find.text('D100'));
    await tester.pumpAndSettle();
    expect(find.text('Geräte für AIronQuads'), findsOneWidget);
    expect(find.text('„Zwift Click“ vergessen'), findsOneWidget);
    expect(find.text('„Zwift Click (links)“ vergessen'), findsOneWidget);
    expect(find.text('Verbunden · Drück eine Taste zum Prüfen'), findsNWidgets(2));
    await _guidelines(tester);

    // Mitte des Bildschirms: unten liegt die Reiterleiste über der Liste.
    final forget = find.text('„Zwift Click (links)“ vergessen');
    unawaited(Scrollable.ensureVisible(tester.element(forget), alignment: 0.5));
    await tester.pumpAndSettle();
    await tester.tap(forget);
    await tester.pumpAndSettle();
    expect(find.text('Zwift Click (links)'), findsNothing);
    expect(find.text('Zwift Click'), findsOneWidget);
    // Zurück nach oben: der Trainer liegt nach dem Scrollen außerhalb der Liste.
    await tester.fling(find.byType(ListView), const Offset(0, 2000), 3000);
    await tester.pumpAndSettle();
    expect(find.text('Vergessen', skipOffstage: false), findsNWidgets(2), reason: 'Trainer und der eine Controller');
  });
}
