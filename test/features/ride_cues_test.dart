import 'dart:async';

import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/indoor/indoor_providers.dart';
import 'package:aironludi/features/indoor/indoor_ride_controller.dart';
import 'package:aironludi/features/indoor/indoor_screen.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/services/trainer/ride_voice.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../app_test.dart' show app;
import '../support/fake_heart_rate_transport.dart';
import '../support/fake_trainer_transport.dart';

const _workout = TrainerWorkout(
  title: 'Kurz und hart',
  segments: [
    TrainerSegment(seconds: 5, startWatts: 150, kind: WorkoutStepKind.warmup),
    TrainerSegment(seconds: 4, startWatts: 250, kind: WorkoutStepKind.interval, label: 'Sprint'),
  ],
);

/// Ansagen und Töne während der Fahrt (Auftrag vom 14.12.2026, Punkt 3).
void main() {
  late FakeTrainerTransport transport;
  late FakeRideVoice voice;

  Future<ProviderContainer> open(WidgetTester tester) async {
    transport = FakeTrainerTransport()
      ..services['T1'] = {Ftms.service}
      ..services['C1'] = {ZwiftProtocol.service};
    voice = FakeRideVoice();
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final root = await tester.runAsync(
      () => app(
        onboarded: true,
        overrides: [
          trainerTransportProvider.overrideWithValue(transport),
          heartRateTransportProvider.overrideWithValue(FakeHeartRateTransport()),
          rideVoiceProvider.overrideWithValue(voice),
        ],
      ),
    ) as UncontrolledProviderScope;
    final container = root.container;
    container.read(settingsStoreProvider)
      ..setJson(SettingsKeys.trainerDevice, const PairedTrainerDevice(id: 'T1', name: 'D100').toJson()).ignore()
      ..setJson(
        SettingsKeys.trainerController,
        const PairedTrainerDevice(id: 'C1', name: 'Zwift Click', zwiftKind: ZwiftDeviceKind.clickV2Right).toJson(),
      ).ignore()
      ..setJson(
        SettingsKeys.trainerButtons,
        ControllerMapping.standard
            .withBinding(ZwiftButton.y, const ButtonBinding(short: ControllerAction.announce))
            .toJson(),
      ).ignore();
    await tester.pumpWidget(root);
    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.byType(LiquidTabBar)))
        .push(MaterialPageRoute<void>(builder: (_) => const IndoorScreen()));
    await tester.pumpAndSettle();
    return container;
  }

  Future<void> second(WidgetTester tester) async {
    transport.links['T1']!.ride(watts: 200, cadence: 90);
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> openSettings(WidgetTester tester) async {
    final row = find.byKey(const ValueKey('quads:einstellungen'));
    await tester.scrollUntilVisible(row, 200);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    unawaited(Scrollable.ensureVisible(tester.element(row), alignment: 0.5));
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pumpAndSettle();
  }

  Future<void> closeSettings(WidgetTester tester) async {
    Navigator.of(tester.element(find.byKey(const ValueKey('quads:ansagen')))).pop();
    await tester.pumpAndSettle();
  }

  testWidgets('Einheit mit Ansagen und Countdown, Stand per Taste, während der Fahrt nur Töne, Wahl gemerkt', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final container = await open(tester);
    final store = container.read(settingsStoreProvider);
    final choice = find.byKey(const ValueKey('quads:ansagen'));
    await openSettings(tester);
    expect(tester.widget<SegmentedButton<RideCueMode>>(choice).selected, {RideCueMode.voice}, reason: 'ohne Wahl');
    await closeSettings(tester);

    final ride = container.read(indoorRideProvider)..start(kind: RideKind.workout, workout: _workout);
    await tester.pump();
    expect(voice.played, [const RideCue(tone: CueTone.change, speech: 'Aufwärmen: 5 Sekunden, 150 Watt.')]);

    // Sekunde 2 bis 4: Countdown, Sekunde 5: der nächste Abschnitt.
    for (var index = 0; index < 5; index++) {
      await second(tester);
    }
    expect(voice.played.skip(1), [
      for (var index = 0; index < 3; index++) const RideCue(tone: CueTone.countdown),
      const RideCue(tone: CueTone.change, speech: 'Sprint: 4 Sekunden, 250 Watt.'),
    ]);

    // „Y“ sagt den Stand an.
    transport.links['C1']!
      ..emit(ZwiftProtocol.measurement, [0x23, 0x08, 0xbf, 0xff, 0xff, 0xff, 0x0f])
      ..emit(ZwiftProtocol.measurement, [0x23, 0x08, 0xff, 0xff, 0xff, 0xff, 0x0f]);
    await tester.pump();
    expect(voice.speech.last, 'Sprint, noch 4 Sekunden, 250 Watt.');

    // Während der Fahrt umschalten: nur noch Töne, gemerkt für die nächste Fahrt.
    final toggle = find.byKey(const ValueKey('quads:ansagen-wechseln'));
    expect(find.byTooltip('Ansagen an – tippen für nur Töne'), findsOneWidget);
    await tester.tap(toggle);
    await tester.pump();
    expect(ride.cues, RideCueMode.tones);
    expect(store.string(SettingsKeys.trainerCues), 'tones');
    voice.played.clear();
    for (var index = 0; index < 4; index++) {
      await second(tester);
    }
    // Im letzten Abschnitt kein Countdown, am Ende der Ton ohne Ansage.
    expect(voice.played, [const RideCue(tone: CueTone.done)]);
    expect(ride.phase, RidePhase.finished);
    await tester.pumpAndSettle();

    // Stumm: nichts mehr; „Ansagen“ wieder gewählt entfernt den Schlüssel (Vorgabe).
    ride.reset();
    await tester.pumpAndSettle();
    await openSettings(tester);
    expect(tester.widget<SegmentedButton<RideCueMode>>(choice).selected, {RideCueMode.tones});
    await tester.tap(find.descendant(of: choice, matching: find.text('Aus')));
    await tester.pumpAndSettle();
    expect(store.string(SettingsKeys.trainerCues), 'off');
    await closeSettings(tester);
    voice.played.clear();
    ride.start(kind: RideKind.workout, workout: _workout);
    await tester.pump();
    for (var index = 0; index < 6; index++) {
      await second(tester);
    }
    expect(voice.played, isEmpty);
    ride.finish();
    await tester.pumpAndSettle();
    ride.reset();
    await tester.pumpAndSettle();
    await openSettings(tester);
    await tester.tap(find.descendant(of: choice, matching: find.text('Ansagen')));
    await tester.pumpAndSettle();
    expect(store.contains(SettingsKeys.trainerCues), isFalse);
    expect(tester.takeException(), isNull);
    semantics.dispose();
  });
}
