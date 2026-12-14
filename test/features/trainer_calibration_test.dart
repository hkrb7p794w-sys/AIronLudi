import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/indoor/trainer_calibration_views.dart';
import 'package:aironludi/features/indoor/trainer_devices_screen.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../app_test.dart' show app;
import '../support/fake_trainer_transport.dart';

/// AIronQuads › Geräte › Kalibrieren (Entscheidung vom 14.12.2026): Spin-Down über FTMS oder Hinweis auf die App des
/// Herstellers.
void main() {
  late FakeTrainerTransport transport;

  Future<void> open(WidgetTester tester, {required String name, List<int>? features}) async {
    transport = FakeTrainerTransport()..services['T1'] = {Ftms.service};
    if (features != null) transport.features['T1'] = features;
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final root = await tester.runAsync(
      () => app(onboarded: true, overrides: [trainerTransportProvider.overrideWithValue(transport)]),
    ) as UncontrolledProviderScope;
    root.container
        .read(settingsStoreProvider)
        .setJson(SettingsKeys.trainerDevice, PairedTrainerDevice(id: 'T1', name: name).toJson())
        .ignore();
    await tester.pumpWidget(root);
    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.byType(LiquidTabBar)))
        .push(MaterialPageRoute<void>(builder: (_) => const TrainerDevicesScreen()));
    await tester.pumpAndSettle();
  }

  Future<void> guidelines(WidgetTester tester) async {
    expect(tester.takeException(), isNull);
    await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
  }

  testWidgets('Trainer mit Spin-Down: antreten, aufhören auf Ansage, Ergebnis', (tester) async {
    await open(tester, name: 'KICKR CORE', features: const [0x02, 0x40, 0x00, 0x00, 0x08, 0xa0, 0x00, 0x00]);
    final start = find.byKey(const ValueKey('quads:kalibrieren'));
    expect(start, findsOneWidget);
    expect(find.text('Kalibrieren (Spin-Down)'), findsOneWidget);
    await guidelines(tester);

    final trainer = transport.links['T1']!..writes.clear();
    await tester.tap(start);
    await tester.pump();
    expect(trainer.written(Ftms.controlPoint), [Ftms.requestControl(), Ftms.spinDown()]);
    expect(find.text('Startet …'), findsOneWidget);

    trainer
      ..emit(Ftms.controlPoint, [0x80, 0x13, 0x01, 0xc4, 0x09, 0x8c, 0x0a])
      ..ride(watts: 180, cadence: 85, speedKmh: 21.5);
    await tester.pump();
    expect(find.text('Schneller treten'), findsOneWidget);
    expect(find.textContaining('Ziel 25,0–27,0 km/h · jetzt 21,5 km/h'), findsOneWidget);
    await guidelines(tester);

    trainer.ride(watts: 240, cadence: 95, speedKmh: 26);
    await tester.pump();
    expect(find.text('Tempo halten'), findsOneWidget, reason: 'erst auf die Meldung hin aufhören');

    trainer.emit(Ftms.status, [0x14, 0x04]);
    await tester.pump();
    expect(find.text('Aufhören zu treten'), findsOneWidget);

    trainer.emit(Ftms.status, [0x14, 0x02, 0x10, 0x27]);
    await tester.pumpAndSettle();
    expect(find.text('Kalibriert'), findsOneWidget);
    expect(find.textContaining('Auslaufzeit 10,0 s'), findsOneWidget);
    expect(find.text('Erneut kalibrieren'), findsOneWidget);
    await guidelines(tester);
  });

  testWidgets('Fehler des Trainers: was passiert ist und erneut versuchen; Abbrechen', (tester) async {
    await open(tester, name: 'KICKR CORE', features: const [0x02, 0x40, 0x00, 0x00, 0x08, 0xa0, 0x00, 0x00]);
    final trainer = transport.links['T1']!;
    await tester.tap(find.byKey(const ValueKey('quads:kalibrieren')));
    await tester.pump();
    trainer.writes.clear();
    await tester.tap(find.byKey(const ValueKey('quads:kalibrieren-abbrechen')));
    await tester.pumpAndSettle();
    expect(trainer.written(Ftms.controlPoint), [Ftms.startOrResume()]);
    expect(find.text('Kalibrieren (Spin-Down)'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('quads:kalibrieren')));
    await tester.pump();
    trainer.emit(Ftms.controlPoint, [0x80, 0x13, 0x01]);
    trainer.emit(Ftms.status, [0x14, 0x03]);
    await tester.pumpAndSettle();
    expect(find.text('Kalibrierung nicht abgeschlossen'), findsOneWidget);
    expect(find.text(spinDownFailureText(SpinDownFailure.error)), findsOneWidget);
    expect(find.text('Erneut kalibrieren'), findsOneWidget);
    await guidelines(tester);
  });

  testWidgets('Van Rysel D100 ohne Spin-Down über Bluetooth: Hinweis auf OneLap FIT', (tester) async {
    await open(tester, name: 'D100');
    expect(find.byKey(const ValueKey('quads:kalibrieren')), findsNothing);
    expect(find.text('In der App des Herstellers'), findsOneWidget);
    expect(find.textContaining('OneLap FIT'), findsOneWidget);
    expect(manufacturerCalibrationHint('Smart Trainer'), isNot(contains('OneLap')));
    await guidelines(tester);
  });
}
