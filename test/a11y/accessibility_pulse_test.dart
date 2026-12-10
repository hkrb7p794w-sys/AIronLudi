// Barrierefreiheit und große Schrift der Puls-Funktionen (Verbesserungen Punkt 25): Seite „Pulssender“, HRV-Messung
// (Start, läuft, Ergebnis, Fehlschlag) und Pulsleiste der Live-Einheit. Je zweimal: iPhone mit normaler Schrift und
// kleines Android-Gerät (360 × 640 dp) mit großer Schrift (1,3), dazu das iPhone im Dunkelmodus. Geprüft werden dieselben Richtlinien wie in
// `accessibility_test.dart`, dazu Überläufe und abgeschnittene Texte (gemessen mit der Prüfstand-Schrift Inter).
import 'dart:io';

import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/gym/active_workout_screen.dart';
import 'package:aironludi/features/gym/gym_providers.dart';
import 'package:aironludi/features/health/hrv_measurement_controller.dart';
import 'package:aironludi/features/health/hrv_measurement_screen.dart';
import 'package:aironludi/features/settings/heart_rate_sensor_screen.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../app_test.dart' show app;
import '../support/fake_heart_rate_transport.dart';

enum _Device {
  iPhone(Size(1170, 2532), 3, 1),
  iPhoneDark(Size(1170, 2532), 3, 1, Brightness.dark),
  smallLargeText(Size(720, 1280), 2, 1.3);

  const _Device(this.size, this.ratio, this.textScale, [this.brightness = Brightness.light]);
  final Size size;
  final double ratio;
  final double textScale;
  final Brightness brightness;
}

Future<void> _loadInter() async {
  final weights = [
    for (final w in [400, 500, 600, 700]) File('test/screenshots/fonts/Inter-$w.ttf').readAsBytesSync(),
  ];
  for (final family in ['Roboto', 'Inter', 'FlutterTest']) {
    final loader = FontLoader(family);
    for (final bytes in weights) {
      loader.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    await loader.load();
  }
}

/// Sichtbare Texte, die mit Auslassungspunkten oder nach `maxLines` enden (wie im Prüfstand).
List<String> _truncated(WidgetTester tester) => [
  for (final element in find.byType(RichText).evaluate())
    if (element.renderObject case final RenderParagraph paragraph when paragraph.didExceedMaxLines)
      paragraph.text.toPlainText(),
];

/// Richtlinien, kein Überlauf, nichts abgeschnitten.
Future<void> _check(WidgetTester tester, String where) async {
  expect(tester.takeException(), isNull, reason: '$where: Überlauf');
  expect(_truncated(tester), isEmpty, reason: '$where: abgeschnitten');
  await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
  await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  await expectLater(tester, meetsGuideline(textContrastGuideline));
}

void main() {
  late FakeHeartRateTransport transport;
  late DateTime now;

  setUpAll(_loadInter);

  Future<ProviderContainer> open(WidgetTester tester, _Device device) async {
    transport = FakeHeartRateTransport();
    now = DateTime(2026, 12, 11, 7);
    tester.view.physicalSize = device.size;
    tester.view.devicePixelRatio = device.ratio;
    tester.platformDispatcher.textScaleFactorTestValue = device.textScale;
    tester.platformDispatcher.platformBrightnessTestValue = device.brightness;
    addTearDown(() {
      tester.view.reset();
      tester.platformDispatcher.clearAllTestValues();
    });
    final root = await tester.runAsync(
      () => app(
        onboarded: true,
        overrides: [
          heartRateTransportProvider.overrideWithValue(transport),
          maxHeartRateProvider.overrideWith((ref) async => (value: 190, source: MaxHeartRateSource.own)),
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
    root.container
        .read(settingsStoreProvider)
        .setJson(SettingsKeys.heartRateSensor, const PairedHeartRateSensor(id: 'AA:01', name: 'HRM-Pro').toJson())
        .ignore();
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

  /// [seconds] Sekunden messen: je Sekunde ein Schlag, mit RR-Intervall (abwechselnd um 1000 ms) oder ohne.
  Future<void> run(WidgetTester tester, int seconds, {bool intervals = true}) async {
    for (var second = 0; second < seconds; second++) {
      now = now.add(const Duration(seconds: 1));
      transport.link!.beat(60, rr: intervals ? [second.isEven ? 1050 : 998] : const []);
      await tester.pump(const Duration(seconds: 1));
    }
  }

  for (final device in _Device.values) {
    group(device.name, () {
      testWidgets('Pulssender: gekoppelt, verbunden, mit Puls', (tester) async {
        final semantics = tester.ensureSemantics();
        await open(tester, device);
        await push(tester, const HeartRateSensorScreen());
        transport.link!.beat(72);
        await tester.pump();
        expect(find.text('72'), findsOneWidget);
        await _check(tester, 'Pulssender');
        await pop(tester);
        semantics.dispose();
      });

      testWidgets('HRV-Messung: Start, läuft, Ergebnis', (tester) async {
        final semantics = tester.ensureSemantics();
        await open(tester, device);
        await push(tester, const HrvMeasurementScreen());
        transport.link!.beat(60, rr: const [1024]);
        // Der Knopf blendet beim Freigeben über; erst danach den Kontrast messen.
        await tester.pumpAndSettle();
        await _check(tester, 'HRV-Messung, Start');

        await tester.tap(find.text('Messung starten'));
        await tester.pump();
        await run(tester, 70);
        expect(find.text('Messen'), findsOneWidget);
        await _check(tester, 'HRV-Messung, läuft');

        await run(tester, 51);
        await tester.pumpAndSettle();
        expect(find.text('HRV (RMSSD)'), findsOneWidget);
        await _check(tester, 'HRV-Messung, Ergebnis');
        await pop(tester);
        semantics.dispose();
      });

      testWidgets('HRV-Messung: Sender ohne Schlagabstände', (tester) async {
        final semantics = tester.ensureSemantics();
        await open(tester, device);
        await push(tester, const HrvMeasurementScreen());
        transport.link!.beat(60);
        await tester.pump();
        await tester.tap(find.text('Messung starten'));
        await tester.pump();
        await run(tester, 121, intervals: false);
        await tester.pumpAndSettle();
        expect(find.text('Dein Sender liefert keine Schlagabstände'), findsOneWidget);
        await _check(tester, 'HRV-Messung, Fehlschlag');
        await pop(tester);
        semantics.dispose();
      });

      testWidgets('Live-Einheit: Pulsleiste im Satz und in der Pause nach Puls', (tester) async {
        final semantics = tester.ensureSemantics();
        final container = await open(tester, device);
        final settings = container.read(coachSettingsProvider);
        settings.gym = settings.gym..restByHeartRate = true;
        final gym = container.read(gymControllerProvider)
          ..startEmpty()
          ..addExercise(ExerciseLibrary.byID['bankdruecken']!);
        await push(tester, const ActiveWorkoutScreen());
        transport.link!.beat(140);
        await tester.pump();
        expect(find.text('Zone 3'), findsOneWidget);
        await _check(tester, 'Live-Einheit, Satz');

        gym.complete(set: 0, of: gym.active!.exercises.first.id);
        await tester.pump();
        transport.link!.beat(138);
        await tester.pump();
        expect(find.text(' · bereit unter 115'), findsOneWidget);
        await _check(tester, 'Live-Einheit, Pause');
        gym.cancelActive();
        await pop(tester);
        semantics.dispose();
      });
    });
  }
}
