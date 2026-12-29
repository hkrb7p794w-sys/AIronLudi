import 'dart:async';

import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/indoor/indoor_providers.dart';
import 'package:aironludi/features/indoor/indoor_ride_controller.dart';
import 'package:aironludi/features/indoor/indoor_screen.dart';
import 'package:aironludi/features/settings/lock_screen_settings.dart';
import 'package:aironludi/services/activities/live_activities.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/services/widgets/widget_providers.dart';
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

/// Fahrt auf dem Sperrbildschirm (Auftrag vom 14.12.2026, Punkt 6).
void main() {
  late FakeTrainerTransport transport;
  late FakeLiveActivityHost host;
  late List<bool> awake;

  Future<ProviderContainer> open(WidgetTester tester) async {
    transport = FakeTrainerTransport()..services['T1'] = {Ftms.service};
    host = FakeLiveActivityHost();
    awake = [];
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final root = await tester.runAsync(
      () => app(
        onboarded: true,
        overrides: [
          trainerTransportProvider.overrideWithValue(transport),
          heartRateTransportProvider.overrideWithValue(FakeHeartRateTransport()),
          liveActivityHostProvider.overrideWithValue(host),
          screenAwakeProvider.overrideWithValue((on) async => awake.add(on)),
        ],
      ),
    ) as UncontrolledProviderScope;
    final container = root.container;
    container.read(settingsStoreProvider)
      ..setJson(SettingsKeys.trainerDevice, const PairedTrainerDevice(id: 'T1', name: 'D100').toJson()).ignore()
      // Ohne automatische Pause: Die Fahrt läuft sofort.
      ..setBool(SettingsKeys.trainerAutoPause, false).ignore()
      ..setString(SettingsKeys.trainerCues, RideCueMode.off.name).ignore();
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

  testWidgets('Einheit auf dem Sperrbildschirm: Abschnitt sofort, Pause per Knopf, Ende räumt auf, Schalter', (
    tester,
  ) async {
    final container = await open(tester);
    final store = container.read(settingsStoreProvider);
    // Beim Start räumt die App eine liegengebliebene Fahrt ab.
    expect(host.ride, [null]);
    expect(host.rideRunning, [false]);
    host.ride.clear();
    host.rideTitles.clear();
    host.rideRunning.clear();

    final ride = container.read(indoorRideProvider)..start(kind: RideKind.workout, workout: _workout);
    await tester.pump();
    expect(host.ride, hasLength(1));
    final first = host.ride.single!;
    expect(host.rideTitles.single, 'Kurz und hart');
    expect(first.headline, 'Aufwärmen · 150 W');
    expect(first.detail, 'Abschnitt 1 von 2');
    expect(first.next, 'Danach: Sprint · 250 W');
    expect(first.paused, isFalse);
    expect(first.startedAt, isNotNull);
    expect(first.segmentEndsAt, isNotNull);
    expect(container.read(rideLiveActivityProvider).shown, isTrue);
    // Während der Fahrt hat sie Vorrang vor „Mahlzeiten heute“.
    expect(container.read(widgetPublisherProvider).showsMealsActivity(), isFalse);

    // Watt allein warten (gedrosselt); der neue Abschnitt geht sofort.
    await second(tester);
    await second(tester);
    expect(host.ride, hasLength(1));
    for (var index = 0; index < 3; index++) {
      await second(tester);
    }
    expect(host.ride.last!.headline, 'Sprint · 250 W');
    expect(host.ride.last!.next, isNull);
    expect(host.ride.last!.target, 250);

    // Knopf auf dem Sperrbildschirm: Pause und weiter.
    host.rideHandler!(ControllerAction.pauseResume);
    await tester.pump();
    expect(ride.phase, RidePhase.paused);
    expect(host.ride.last!.paused, isTrue);
    expect(host.ride.last!.startedAt, isNull);
    host.rideHandler!(ControllerAction.pauseResume);
    await tester.pump();
    expect(ride.phase, RidePhase.riding);
    expect(host.ride.last!.paused, isFalse);

    // Ende der Fahrt: Sperrbildschirm frei.
    ride.finish();
    await tester.pumpAndSettle();
    expect(host.ride.last, isNull);
    expect(host.rideRunning.last, isFalse);
    expect(container.read(rideLiveActivityProvider).shown, isFalse);
    ride.reset();
    await tester.pumpAndSettle();

    // Schalter unter Ich › Sperrbildschirm: aus = keine Fahrt auf dem Sperrbildschirm.
    unawaited(
      Navigator.of(tester.element(find.byType(IndoorScreen)))
          .push(MaterialPageRoute<void>(builder: (_) => const LockScreenSettingsScreen())),
    );
    await tester.pumpAndSettle();
    final toggle = find.byKey(const ValueKey('sperrbildschirm:fahrt'));
    expect(tester.widget<SwitchListTile>(toggle).value, isTrue, reason: 'ohne Wahl an');
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(store.boolValue(SettingsKeys.trainerLiveActivity), isFalse);
    expect(store.contains(SettingsKeys.trainerLiveActivity), isTrue);
    host.ride.clear();
    host.rideTitles.clear();
    host.rideRunning.clear();
    ride.start(kind: RideKind.workout, workout: _workout);
    await tester.pump();
    await second(tester);
    // Ohne Anzeige, aber die Fahrt läuft: Android hält damit die Verbindung bei gesperrtem Bildschirm (einmal).
    expect(host.ride, [null]);
    expect(host.rideRunning, [true]);
    expect(host.rideTitles, ['Kurz und hart']);
    expect(container.read(rideLiveActivityProvider).shown, isFalse);

    // Während der Fahrt wieder an: erscheint sofort; wieder aus: endet sofort.
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(store.contains(SettingsKeys.trainerLiveActivity), isFalse);
    expect(host.ride.last?.headline, 'Aufwärmen · 150 W');
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(host.ride.last, isNull);
    expect(host.rideRunning.last, isTrue);
    ride.finish();
    await tester.pumpAndSettle();
    // Erst das Ende der Fahrt gibt den Dienst frei.
    expect(host.ride.last, isNull);
    expect(host.rideRunning.last, isFalse);
    ride.reset();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('Seite während der Fahrt verlassen: Anzeige endet, „Mahlzeiten heute“ kommt wieder', (tester) async {
    final container = await open(tester);
    container.read(settingsStoreProvider).setBool(SettingsKeys.mealsLiveActivity, true).ignore();
    container.read(indoorRideProvider).start(kind: RideKind.workout, workout: _workout);
    Future<void> published() async {
      for (var round = 0; round < 10; round++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    await published();
    expect(container.read(rideLiveActivityProvider).shown, isTrue);
    expect(host.meals.last, isNull);
    Navigator.of(tester.element(find.byType(IndoorScreen))).pop();
    await published();
    expect(tester.takeException(), isNull);
    expect(host.ride.last, isNull);
    expect(host.meals.last, isNotNull);
  });

  testWidgets('Bildschirm bleibt während der Fahrt an, auch in der Pause; danach frei', (tester) async {
    final container = await open(tester);
    awake.clear();
    final ride = container.read(indoorRideProvider)..start(kind: RideKind.workout, workout: _workout);
    await tester.pump();
    expect(awake, [true]);
    // Jede Sekunde ändert sich die Fahrt, umgeschaltet wird nur beim Wechsel.
    await second(tester);
    ride.perform(ControllerAction.pauseResume);
    await tester.pump();
    expect(ride.phase, RidePhase.paused);
    expect(awake, [true]);
    ride.finish();
    await tester.pumpAndSettle();
    expect(awake, [true, false]);
    ride.reset();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
