import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/health/hrv_measurement_controller.dart';
import 'package:aironludi/features/health/hrv_measurement_screen.dart';
import 'package:aironludi/features/health/morning_report_views.dart';
import 'package:aironludi/features/settings/heart_rate_sensor_screen.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../app_test.dart' show app;
import '../support/fake_heart_rate_transport.dart';

/// HRV-Messung am Morgen mit Pulssender (Verbesserung 23).
void main() {
  late FakeHeartRateTransport transport;
  late DateTime now;

  Future<ProviderContainer> open(
    WidgetTester tester, {
    bool paired = true,
    PairedHeartRateSensor sensor = const PairedHeartRateSensor(id: 'AA:01', name: 'HRM-Pro'),
  }) async {
    transport = FakeHeartRateTransport();
    now = DateTime(2026, 12, 11, 7);
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final root = await tester.runAsync(
      () => app(
        onboarded: true,
        overrides: [
          heartRateTransportProvider.overrideWithValue(transport),
          // Uhr der Messung: der Test stellt sie zusammen mit den Timern vor.
          hrvMeasurementControllerProvider.overrideWith(
            (ref) => HrvMeasurementController(
              monitor: ref.watch(heartRateMonitorProvider.notifier),
              store: ref.watch(sourceStoreProvider),
              clock: () => now,
            ),
          ),
        ],
      ),
    ) as UncontrolledProviderScope;
    if (paired) {
      root.container.read(settingsStoreProvider).setJson(SettingsKeys.heartRateSensor, sensor.toJson()).ignore();
    }
    await tester.pumpWidget(root);
    await tester.pumpAndSettle();
    return root.container;
  }

  Future<void> push(WidgetTester tester, Widget screen) async {
    Navigator.of(tester.element(find.byType(LiquidTabBar))).push(MaterialPageRoute<void>(builder: (_) => screen));
    await tester.pumpAndSettle();
  }

  Future<void> pop(WidgetTester tester) async {
    Navigator.of(tester.element(find.byType(Scaffold).last)).pop();
    await tester.pumpAndSettle();
  }

  /// [seconds] Sekunden messen: je Sekunde ein Schlag mit RR-Intervall (abwechselnd ±25 ms um 1000 ms) oder ohne.
  Future<void> run(WidgetTester tester, int seconds, {bool intervals = true, int from = 0}) async {
    for (var second = from; second < from + seconds; second++) {
      now = now.add(const Duration(seconds: 1));
      transport.link!.beat(60, rr: intervals ? [second.isEven ? 1050 : 998] : const []);
      await tester.pump(const Duration(seconds: 1));
    }
  }

  FilledButton startButton(WidgetTester tester) =>
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Messung starten'));

  testWidgets('ohne gekoppelten Sender: Hinweis mit Weg zum Koppeln', (tester) async {
    await open(tester, paired: false);
    await push(tester, const HrvMeasurementScreen());
    expect(find.text('Für die Messung brauchst du einen Brustgurt mit Bluetooth.'), findsOneWidget);
    await tester.tap(find.text('Pulssender koppeln'));
    await tester.pumpAndSettle();
    expect(find.byType(HeartRateSensorScreen), findsOneWidget);
    // Die Zeile steht da (Suche), ist ohne Sender aber gesperrt.
    await tester.scrollUntilVisible(find.text('HRV am Morgen messen'), 200, scrollable: find.byType(Scrollable).last);
    expect(tester.widget<ListTile>(find.widgetWithText(ListTile, 'HRV am Morgen messen')).enabled, isFalse);
    expect(find.text('Erst einen Brustgurt koppeln'), findsOneWidget);
    await pop(tester);
    await pop(tester);
  });

  testWidgets('schweigender Brustgurt: Rat beginnt mit dem Gurt, „Erneut versuchen“ verbindet sofort neu', (
    tester,
  ) async {
    await open(tester);
    await push(tester, const HrvMeasurementScreen());
    await tester.pump(const Duration(seconds: 10));
    await tester.pump();
    expect(find.textContaining(RegExp(r'^Brustgurt anfeuchten und anlegen\.')), findsOneWidget);
    expect(transport.connectedIds, hasLength(2));

    final retry = find.widgetWithText(ListTile, 'Erneut versuchen');
    expect(tester.widget<ListTile>(retry).enabled, isTrue);
    transport.connectDelay = const Duration(seconds: 1);
    await tester.tap(retry);
    await tester.pump();
    expect(transport.connectedIds, hasLength(3));
    expect(tester.widget<ListTile>(retry).enabled, isFalse);
    expect(find.text('Verbindet neu …'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(tester.widget<ListTile>(retry).enabled, isTrue);
    await pop(tester);
  });

  testWidgets('Brustgurt nicht erreichbar: „Erneut versuchen“ bleibt gesperrt, solange die App selbst sucht', (
    tester,
  ) async {
    await open(tester);
    transport.failConnects = 100;
    await push(tester, const HrvMeasurementScreen());
    for (final seconds in [2, 5, 10]) {
      await tester.pump(Duration(seconds: seconds));
      await tester.pump();
    }
    expect(find.text('Pulssender nicht erreichbar'), findsOneWidget);
    expect(tester.widget<ListTile>(find.widgetWithText(ListTile, 'Erneut versuchen')).enabled, isFalse);
    await pop(tester);
  });

  testWidgets('Erlaubnis fehlt: „Erneut versuchen“ geht auch, während noch nach Sendern gesucht wird', (tester) async {
    final container = await open(tester);
    final monitor = container.read(heartRateMonitorProvider);
    await monitor.scan();
    transport.permissionGranted = false;
    await push(tester, const HrvMeasurementScreen());
    expect(monitor.isScanning, isTrue);
    expect(find.text('Keine Erlaubnis für Bluetooth'), findsOneWidget);
    expect(tester.widget<ListTile>(find.widgetWithText(ListTile, 'Erneut versuchen')).enabled, isTrue);
    await monitor.stopScan();
    await pop(tester);
  });

  testWidgets('Garmin-Uhr: Statuszeile passt zur Uhr, nirgends „Gurt anlegen“', (tester) async {
    await open(
      tester,
      sensor: const PairedHeartRateSensor(id: 'AA:02', name: 'Forerunner 265'),
    );
    await push(tester, const HrvMeasurementScreen());
    expect(find.text('Verbunden – wartet auf Puls'), findsOneWidget);
    expect(find.textContaining('Gurt anlegen'), findsNothing);
    transport.link!.beat(0);
    await tester.pump();
    expect(find.text('Verbunden – die Uhr misst noch keinen Puls'), findsOneWidget);
    expect(find.textContaining('Gurt anlegen'), findsNothing);
    transport.link!.beat(60);
    await tester.pump();
    expect(find.text('Puls 60 bpm'), findsOneWidget);
    await pop(tester);
  });

  testWidgets('Messung: Start erst mit Puls, 2 Minuten, Ergebnis gespeichert', (tester) async {
    final semantics = tester.ensureSemantics();
    final container = await open(tester);
    await push(tester, const HeartRateSensorScreen());
    await tester.scrollUntilVisible(find.text('HRV am Morgen messen'), 200, scrollable: find.byType(Scrollable).last);
    await tester.tap(find.text('HRV am Morgen messen'));
    await tester.pumpAndSettle();
    expect(find.byType(HrvMeasurementScreen), findsOneWidget);
    expect(transport.connectedIds, ['AA:01']);
    expect(find.text('Verbunden – wartet auf Puls'), findsOneWidget);
    expect(startButton(tester).onPressed, isNull, reason: 'ohne Puls kein Start');

    transport.link!.beat(60, rr: const [1024]);
    await tester.pump();
    expect(find.text('Puls 60 bpm'), findsOneWidget);
    await tester.tap(find.text('Messung starten'));
    await tester.pump();
    await run(tester, 1);
    expect(find.bySemanticsLabel(RegExp('Messung läuft: Zur Ruhe kommen, noch 1:59')), findsOneWidget);
    await run(tester, 60, from: 1);
    expect(find.text('Messen'), findsOneWidget);
    await run(tester, 59, from: 61);
    await tester.pumpAndSettle();

    expect(find.text('ERGEBNIS'), findsOneWidget);
    expect(find.text('HRV (RMSSD)'), findsOneWidget);
    expect(find.text('51 ms', findRichText: true), findsOneWidget); // Differenzen ≈ ±50,8 ms
    expect(find.textContaining('Ab 5 Messungen'), findsOneWidget);
    expect(find.text('LETZTE MESSUNGEN'), findsOneWidget);
    expect(find.text('51 ms · 60 bpm'), findsOneWidget);
    final saved = container.read(sourceStoreProvider).hrvMeasurements.entries.single;
    expect(saved.rmssd, closeTo(50.8, 0.2));
    expect(saved.heartRate, 60);
    // Dass der Tag die HRV bekommt, prüft der Test der Quellen (`repositories_test.dart`).
    await pop(tester);
    await pop(tester);
    semantics.dispose();
  });

  testWidgets('Fehlschläge: Sender ohne Schlagabstände; Abbrechen speichert nichts', (tester) async {
    final container = await open(tester);
    await push(tester, const HrvMeasurementScreen());
    transport.link!.beat(60);
    await tester.pump();
    await tester.tap(find.text('Messung starten'));
    await tester.pump();
    await run(tester, 121, intervals: false);
    await tester.pumpAndSettle();
    expect(find.text('Dein Sender liefert keine Schlagabstände'), findsOneWidget);
    expect(find.text('Erneut versuchen'), findsOneWidget);

    await tester.tap(find.text('Erneut versuchen'));
    await tester.pump();
    await run(tester, 10);
    expect(find.text('Abbrechen'), findsOneWidget);
    await tester.tap(find.text('Abbrechen'));
    await tester.pump();
    expect(find.text('Messung starten'), findsOneWidget);
    expect(container.read(sourceStoreProvider).hrvMeasurements.entries, isEmpty);
    await pop(tester);
  });

  testWidgets('Morgenbericht: mit Sender der Weg zur Messung', (tester) async {
    await open(tester);
    await push(tester, const MorningReportScreen());
    final entry = find.text('HRV mit Pulssender messen');
    await tester.scrollUntilVisible(entry, 200, scrollable: find.byType(Scrollable).last);
    await tester.ensureVisible(entry);
    await tester.pumpAndSettle();
    await tester.tap(entry);
    await tester.pumpAndSettle();
    expect(find.byType(HrvMeasurementScreen), findsOneWidget);
    await pop(tester);
    await pop(tester);
  });
}
