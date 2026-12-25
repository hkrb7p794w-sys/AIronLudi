import 'dart:async';
import 'dart:convert';

import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/indoor/indoor_providers.dart';
import 'package:aironludi/features/indoor/indoor_ride_controller.dart';
import 'package:aironludi/features/indoor/indoor_screen.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../app_test.dart' show app;
import '../support/fake_heart_rate_transport.dart';
import '../support/fake_trainer_transport.dart';
import '../support/memory_indoor_route_store.dart';

const _planned = IndoorPlanOption(
  title: 'Sweet Spot',
  caption: 'Heute · 45 min',
  workout: TrainerWorkout(
    title: 'Sweet Spot',
    segments: [TrainerSegment(seconds: 60, startWatts: 180, kind: WorkoutStepKind.interval)],
  ),
);

Future<void> _guidelines(WidgetTester tester) async {
  expect(tester.takeException(), isNull);
  await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
  await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  await expectLater(tester, meetsGuideline(textContrastGuideline));
}

Future<void> _settle(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
  await tester.pumpAndSettle();
}

void main() {
  late FakeTrainerTransport transport;
  late MemoryIndoorRouteStore routes;

  Future<void> show(WidgetTester tester) async {
    unawaited(
      Navigator.of(tester.element(find.byType(LiquidTabBar)))
          .push(MaterialPageRoute<void>(builder: (_) => const IndoorScreen())),
    );
    await tester.pump();
    await _settle(tester);
  }

  Future<ProviderContainer> open(
    WidgetTester tester, {
    bool trainer = true,
    bool controller = false,
    bool heartRate = false,
    List<IndoorPlanOption> plan = const [],
    int? ftp,
    bool resume = false,
    bool denied = false,
    double height = 2532,
  }) async {
    transport = FakeTrainerTransport()
      ..services['T1'] = {Ftms.service}
      ..services['C1'] = {ZwiftProtocol.service}
      ..permissionGranted = !denied;
    routes = MemoryIndoorRouteStore();
    tester.view.physicalSize = Size(1170, height);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final root = await tester.runAsync(
      () => app(
        onboarded: true,
        overrides: [
          trainerTransportProvider.overrideWithValue(transport),
          heartRateTransportProvider.overrideWithValue(FakeHeartRateTransport()),
          indoorRouteStoreProvider.overrideWithValue(routes),
          indoorPlanOptionsProvider.overrideWithValue(plan),
          indoorFtpProvider.overrideWithValue(ftp),
        ],
      ),
    ) as UncontrolledProviderScope;
    final container = root.container;
    final store = container.read(settingsStoreProvider);
    if (trainer) {
      store.setJson(SettingsKeys.trainerDevice, const PairedTrainerDevice(id: 'T1', name: 'D100').toJson()).ignore();
    }
    if (controller) {
      store
          .setJson(
            SettingsKeys.trainerController,
            const PairedTrainerDevice(id: 'C1', name: 'Zwift Click', zwiftKind: ZwiftDeviceKind.clickV2Right).toJson(),
          )
          .ignore();
    }
    if (heartRate) {
      store
          .setJson(SettingsKeys.heartRateSensor, const PairedHeartRateSensor(id: 'H1', name: 'HRM-Dual').toJson())
          .ignore();
    }
    if (resume) {
      final saved = (await tester.runAsync(
        () => routes.import(Uint8List.fromList(utf8.encode(_gpx)), fileName: 'kanal.gpx'),
      ))!;
      container
          .read(routeProgressProvider.notifier)
          .update(
            RouteProgress(
              id: saved.id,
              title: saved.title,
              at: 1000,
              covered: 1000,
              remaining: 2000,
              gain: 0,
              date: DateTime(2026, 12, 20),
            ),
          );
    }
    await tester.pumpWidget(root);
    await tester.pumpAndSettle();
    await show(tester);
    return container;
  }

  Finder row(String key) => find.byKey(ValueKey(key));

  double top(WidgetTester tester, Finder finder) => tester.getTopLeft(finder).dy;

  Future<void> openSettings(WidgetTester tester) async {
    await tester.scrollUntilVisible(row('quads:einstellungen'), 200);
    unawaited(Scrollable.ensureVisible(tester.element(row('quads:einstellungen')), alignment: 0.5));
    await tester.pumpAndSettle();
    await tester.tap(row('quads:einstellungen'));
    await tester.pumpAndSettle();
  }

  testWidgets('Reihenfolge: Fehler, Geräte, Plan, Weiterfahren, Fahren, dann der Rest', (tester) async {
    await open(tester, plan: const [_planned], resume: true, denied: true, height: 12000);
    final order = [
      find.text('Keine Erlaubnis für Bluetooth'),
      find.text('GERÄTE'),
      find.text('AUS DEINEM PLAN'),
      find.text('WEITERFAHREN'),
      find.text('FAHREN'),
      find.text('EIGENE WORKOUTS'),
    ];
    final tops = [for (final finder in order) top(tester, finder)];
    expect(tops, [...tops]..sort());
    expect(top(tester, row('quads:plan:0')), lessThan(top(tester, row('quads:frei'))));
    expect(top(tester, row('quads:frei')), lessThan(top(tester, row('quads:fahrt-ftp'))));
    expect(top(tester, row('quads:fahrt-ftp')), lessThan(top(tester, row('quads:einstellungen'))));
    expect(top(tester, row('quads:einstellungen')), lessThan(top(tester, find.text('EIGENE WORKOUTS'))));
    expect(row('quads:autopause'), findsNothing);
    expect(row('quads:ansagen'), findsNothing);
    expect(row('quads:rad'), findsNothing);
    expect(row('quads:rad-spueren'), findsNothing);
  });

  testWidgets('Mit Trainer: Geräte sind eine Zeile und öffnen die Geräteseite mit Pulssender', (tester) async {
    final semantics = tester.ensureSemantics();
    await open(tester, controller: true, heartRate: true, height: 12000);
    final devices = row('quads:geraete');
    expect(devices, findsOneWidget);
    expect(find.descendant(of: devices, matching: find.text('D100')), findsOneWidget);
    final status = find.descendant(of: devices, matching: find.textContaining('Verbunden'));
    expect(status, findsOneWidget);
    final text = tester.widget<Text>(status).data!;
    expect(text, contains('Zwift Click: Verbunden'));
    expect(text, contains('HRM-Dual: '));
    expect(find.byIcon(Icons.monitor_heart_outlined), findsNothing);
    expect(find.byIcon(Icons.gamepad_outlined), findsNothing);
    await _guidelines(tester);

    await tester.tap(devices);
    await tester.pumpAndSettle();
    expect(find.text('Geräte für AIronQuads'), findsOneWidget);
    final sensor = row('quads:pulssender');
    await tester.scrollUntilVisible(sensor, 200, scrollable: find.byType(Scrollable).last);
    expect(top(tester, sensor), greaterThan(top(tester, find.text('GERÄTE IN DER NÄHE'))));
    expect(find.text('PULS'), findsOneWidget);
    await _guidelines(tester);
    await tester.tap(sensor);
    await _settle(tester);
    expect(find.text('Pulssender'), findsWidgets);
    expect(find.text('Geräte für AIronQuads'), findsNothing);
    semantics.dispose();
  });

  testWidgets('Nur Trainer: keine Angaben zu Click und Puls', (tester) async {
    await open(tester);
    expect(find.descendant(of: row('quads:geraete'), matching: find.text('Verbunden')), findsOneWidget);
    expect(find.textContaining('Zwift Click'), findsNothing);
  });

  testWidgets('Ohne Trainer: Hinweis zum Koppeln steht oben', (tester) async {
    await open(tester, trainer: false, controller: true, height: 12000);
    expect(row('quads:geraete'), findsNothing);
    expect(find.text('Koppel deinen Smart-Trainer, um zu fahren.'), findsOneWidget);
    expect(find.text('Trainer koppeln'), findsOneWidget);
    expect(find.textContaining('Zwift Click'), findsNothing);
    expect(find.textContaining('Fahren geht, sobald'), findsNothing);
    expect(top(tester, find.text('Trainer koppeln')), lessThan(top(tester, find.text('FAHREN'))));
  });

  testWidgets('Ohne geplante Einheit: kein Plan-Abschnitt, Freie Fahrt zuerst, Fußzeile ohne FTP', (tester) async {
    await open(tester, height: 12000);
    expect(find.text('AUS DEINEM PLAN'), findsNothing);
    expect(find.textContaining('keine Rad-Einheit geplant'), findsNothing);
    final first = tester.widgetList<ListTile>(find.byType(ListTile)).skip(1).first;
    expect((first.title! as Text).data, 'Freie Fahrt');
    final footer = find.text('Ohne FTP rechnet die App mit 200 W. Ein FTP-Test ermittelt deine.');
    expect(top(tester, footer), greaterThan(top(tester, row('quads:einstellungen'))));
    expect(find.descendant(of: row('quads:fahrt-ftp'), matching: find.text('Nicht bekannt')), findsOneWidget);
  });

  testWidgets('Mit FTP steht sie als Fußzeile unter „Fahren“', (tester) async {
    await open(tester, ftp: 250, plan: const [_planned], height: 12000);
    expect(top(tester, find.text('FTP 250 W')), greaterThan(top(tester, row('quads:einstellungen'))));
  });

  testWidgets('Geplante Einheit startet wie bisher', (tester) async {
    final container = await open(tester, plan: const [_planned]);
    await tester.tap(row('quads:plan:0'));
    await tester.pump();
    final ride = container.read(indoorRideProvider);
    expect(ride.kind, RideKind.workout);
    expect(ride.workout?.title, 'Sweet Spot');
    ride.finish();
    await tester.pumpAndSettle();
  });

  testWidgets('Einstellungen zur Fahrt: gelten sofort und bleiben gespeichert', (tester) async {
    final semantics = tester.ensureSemantics();
    final container = await open(tester);
    final store = container.read(settingsStoreProvider);
    await openSettings(tester);
    expect(find.text('Einstellungen zur Fahrt'), findsWidgets);
    await _guidelines(tester);

    await tester.tap(row('quads:autopause'));
    await tester.tap(find.descendant(of: row('quads:ansagen'), matching: find.text('Töne')));
    await tester.tap(row('quads:rad-spueren'));
    await tester.pumpAndSettle();
    await tester.tap(row('quads:rad'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(row('quads:rad-mtb'));
    await tester.pumpAndSettle();
    await tester.tap(row('quads:rad-mtb'));
    await tester.pumpAndSettle();

    final ride = container.read(indoorRideProvider);
    expect(ride.autoPause, isFalse);
    expect(ride.cues, RideCueMode.tones);
    expect(ride.setup.bike, BikeType.mtb);
    expect(store.boolValue(SettingsKeys.trainerAutoPause), isFalse);
    expect(store.string(SettingsKeys.trainerCues), 'tones');
    expect(store.string(SettingsKeys.trainerBike), 'mtb');
    expect(store.boolValue(SettingsKeys.trainerBikeFeel), isFalse);

    final navigator = Navigator.of(tester.element(find.byType(IndoorScreen, skipOffstage: false)));
    navigator.pop();
    await tester.pumpAndSettle();
    navigator.pop();
    await tester.pumpAndSettle();
    expect(find.byType(IndoorScreen), findsNothing);
    await show(tester);
    await openSettings(tester);
    expect(tester.widget<SwitchListTile>(row('quads:autopause')).value, isFalse);
    expect(tester.widget<SegmentedButton<RideCueMode>>(row('quads:ansagen')).selected, {RideCueMode.tones});
    expect(tester.widget<SwitchListTile>(row('quads:rad-spueren')).value, isFalse);
    expect(find.textContaining(BikeType.mtb.label), findsWidgets);
    semantics.dispose();
  });

  for (final scale in [1.0, 1.3, 2.0]) {
    testWidgets('Ansagen und Töne: schmal bei Schriftgröße $scale bricht kein Wort um', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await open(tester);
      tester.view.physicalSize = const Size(960, 1920);
      await tester.pumpAndSettle();
      await openSettings(tester);
      final choice = row('quads:ansagen');
      for (final label in ['Aus', 'Töne', 'Ansagen']) {
        final paragraph = tester.renderObject<RenderParagraph>(
          find.descendant(
            of: find.descendant(of: choice, matching: find.text(label)),
            matching: find.byType(RichText),
          ),
        );
        final boxes = paragraph.getBoxesForSelection(TextSelection(baseOffset: 0, extentOffset: label.length));
        expect({for (final box in boxes) box.top}, hasLength(1), reason: label);
        expect(paragraph.didExceedMaxLines, isFalse, reason: label);
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Große Schrift: Startseite und Einstellungen ohne Überlauf', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await open(tester, controller: true, heartRate: true, plan: const [_planned]);
    expect(tester.takeException(), isNull);
    await openSettings(tester);
    expect(tester.takeException(), isNull);
  });
}

const _gpx = '''<?xml version="1.0"?>
<gpx version="1.1" creator="test"><trk><name>Kanalweg</name><trkseg>
<trkpt lat="50.000" lon="8.000"><ele>100</ele></trkpt>
<trkpt lat="50.014" lon="8.000"><ele>100</ele></trkpt>
<trkpt lat="50.027" lon="8.000"><ele>100</ele></trkpt>
</trkseg></trk></gpx>''';
