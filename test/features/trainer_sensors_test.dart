// AIronQuads (Auftrag vom 23.12.2026): eigenen Wattmesser und Trittfrequenzsensor unter „Geräte“ koppeln.
import 'package:aironludi/features/indoor/trainer_devices_screen.dart';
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
import '../support/memory_indoor_route_store.dart';

void main() {
  testWidgets('Wattmesser suchen, koppeln, Werte prüfen, vergessen', (tester) async {
    final semantics = tester.ensureSemantics();
    final transport = FakeTrainerTransport()..services['P1'] = {CyclingPower.service};
    tester.view.physicalSize = const Size(1170, 5000);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final root = await tester.runAsync(
      () => app(
        onboarded: true,
        overrides: [
          trainerTransportProvider.overrideWithValue(transport),
          heartRateTransportProvider.overrideWithValue(FakeHeartRateTransport()),
          indoorRouteStoreProvider.overrideWithValue(MemoryIndoorRouteStore()),
        ],
      ),
    ) as UncontrolledProviderScope;
    await tester.pumpWidget(root);
    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.byType(LiquidTabBar)))
        .push(MaterialPageRoute<void>(builder: (_) => const TrainerDevicesScreen()));
    await tester.pumpAndSettle();
    final devices = root.container.read(trainerDevicesProvider);

    await tester.tap(find.byKey(const ValueKey('quads:suchen')));
    await tester.pump();
    transport.found(
      FoundTrainerDevice(id: 'P1', name: 'Assioma', rssi: -60, services: {fullBleUuid(CyclingPower.service)}),
    );
    await tester.pump();
    expect(find.text('Wattmesser · Empfang gut'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('quads:P1')));
    await tester.pumpAndSettle();
    expect(find.text('Verbunden · Wattmesser · dreh die Kurbel zum Prüfen'), findsOneWidget);

    transport.links['P1']!.emit(CyclingPower.measurement, [0x00, 0x00, 0xdc, 0x00]);
    await tester.pump();
    expect(find.text('Verbunden · Wattmesser · 220 W'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));

    await tester.tap(find.text('Vergessen'));
    await tester.pumpAndSettle();
    expect(devices.sensors, isEmpty);
    expect(devices.power, isNull);
    await tester.pump(const Duration(seconds: 5));
    semantics.dispose();
  });
}
