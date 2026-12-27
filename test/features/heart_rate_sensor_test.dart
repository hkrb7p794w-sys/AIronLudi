import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/gym/active_workout_screen.dart';
import 'package:aironludi/features/gym/gym_providers.dart';
import 'package:aironludi/features/gym/live_pulse.dart';
import 'package:aironludi/features/settings/discipline_settings.dart';
import 'package:aironludi/features/settings/heart_rate_sensor_screen.dart';
import 'package:aironludi/services/activities/live_activities.dart';
import 'package:aironludi/services/heart_rate/heart_rate_transport.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/services/widgets/widget_providers.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../app_test.dart' show app;
import '../support/fake_heart_rate_transport.dart';

/// Die senkrechte Liste unter „Ich“ (nicht das Suchfeld, das ebenfalls scrollt).
final _verticalList = find
    .byWidgetPredicate((widget) => widget is Scrollable && widget.axisDirection == AxisDirection.down)
    .first;

/// Unter „Ich“ abwärts blättern, bis [finder] gebaut ist (die Bereiche entstehen erst nach dem Ausrollen).
Future<void> _scrollTo(WidgetTester tester, Finder finder) async {
  for (var step = 0; step < 20 && finder.evaluate().isEmpty; step++) {
    await tester.drag(_verticalList, const Offset(0, -300));
    await tester.pumpAndSettle();
  }
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
}

/// Live-Puls per Bluetooth (Verbesserung 15): Seite „Pulssender“ und Puls in der Live-Einheit.
void main() {
  late FakeHeartRateTransport transport;
  const strap = FoundHeartRateSensor(id: 'AA:01', name: 'HRM-Pro', rssi: -50);
  const watch = PairedHeartRateSensor(id: 'AA:02', name: 'Forerunner 265');

  Future<ProviderContainer> open(
    WidgetTester tester, {
    bool paired = false,
    PairedHeartRateSensor sensor = const PairedHeartRateSensor(id: 'AA:01', name: 'HRM-Pro'),
    bool usesHeartRate = true,
    LiveActivityHost? activities,
  }) async {
    transport = FakeHeartRateTransport();
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final root = await tester.runAsync(
      () => app(
        onboarded: true,
        overrides: [
          heartRateTransportProvider.overrideWithValue(transport),
          maxHeartRateProvider.overrideWith((ref) async => (value: 190, source: MaxHeartRateSource.own)),
          if (activities != null) liveActivityHostProvider.overrideWithValue(activities),
        ],
      ),
    ) as UncontrolledProviderScope;
    final settings = root.container.read(coachSettingsProvider);
    settings.gym = settings.gym..usesHeartRate = usesHeartRate;
    if (paired) {
      // Gilt sofort im Speicher; das Schreiben in die Datenbank läuft nebenher.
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

  /// Schließt die oberste Seite (die Reiterleiste liegt dann verdeckt darunter und ist nicht auffindbar).
  Future<void> pop(WidgetTester tester) async {
    Navigator.of(tester.element(find.byType(Scaffold).last)).pop();
    await tester.pumpAndSettle();
  }

  testWidgets('Pulssender: suchen, koppeln, Puls sehen, vergessen', (tester) async {
    await open(tester);
    await push(tester, const HeartRateSensorScreen());
    expect(find.text('Pulssender'), findsOneWidget);
    expect(find.textContaining('190 bpm, eigener Wert'), findsOneWidget);

    await tester.tap(find.text('Suchen'));
    await tester.pump();
    expect(find.text('Suche läuft …'), findsOneWidget);
    expect(transport.scanning, isTrue);
    transport.found(strap);
    await tester.pump();
    expect(find.text('HRM-Pro'), findsOneWidget);
    expect(find.text('Empfang gut'), findsOneWidget);

    await tester.tap(find.text('HRM-Pro'));
    await tester.pump();
    await tester.pump();
    expect(transport.scanning, isFalse);
    expect(find.text('GEKOPPELT'), findsOneWidget);
    expect(find.text('Verbunden – wartet auf Puls'), findsOneWidget);
    transport.link!.beat(0);
    await tester.pump();
    expect(find.text('Verbunden – wartet auf Puls (Gurt anlegen)'), findsOneWidget);

    transport.link!.beat(72);
    await tester.pump();
    expect(find.text('72'), findsOneWidget);
    expect(find.text('Verbunden'), findsOneWidget);

    await tester.tap(find.text('Vergessen'));
    await tester.pumpAndSettle();
    expect(find.text('GEKOPPELT'), findsNothing);
    expect(transport.link!.closed, isTrue);
    await pop(tester);
  });

  testWidgets('Pulssender: verbundene Uhr ohne Puls steht mit Hinweis in der Liste', (tester) async {
    await open(tester);
    transport
      ..serviceMissing = true
      ..connected = const [
        FoundHeartRateSensor(id: 'AA:03', name: 'Forerunner 965', sendsHeartRate: false, isConnected: true),
      ];
    await push(tester, const HeartRateSensorScreen());
    await tester.tap(find.text('Suchen'));
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('erst „Herzfrequenz übertragen“ starten'), findsOneWidget);
    await tester.tap(find.text('Forerunner 965'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Das Gerät sendet keinen Puls'), findsOneWidget);
    await pop(tester);
  });

  testWidgets('Pulssender: schweigende Uhr mit Rat, danach Messungen ohne Puls', (tester) async {
    await open(tester, paired: true, sensor: watch);
    await push(tester, const HeartRateSensorScreen());
    expect(find.text('Verbunden – wartet auf Puls'), findsOneWidget);
    await tester.pump(const Duration(seconds: 10));
    await tester.pump();
    expect(transport.connectedIds, ['AA:02', 'AA:02']);
    expect(find.text('Das Gerät sendet keinen Puls'), findsOneWidget);
    expect(find.textContaining('Brustgurt anfeuchten und anlegen'), findsOneWidget);
    expect(find.text('Verbunden – wartet auf Puls'), findsOneWidget);
    transport.link!.beat(0);
    await tester.pump();
    expect(find.text('Das Gerät sendet keinen Puls'), findsNothing);
    expect(find.text('Verbunden – die Uhr misst noch keinen Puls'), findsOneWidget);
    await pop(tester);
  });

  testWidgets('Pulssender: „Erneut versuchen“ verbindet die schweigende Uhr sofort neu', (tester) async {
    await open(tester, paired: true, sensor: watch);
    await push(tester, const HeartRateSensorScreen());
    await tester.pump(const Duration(seconds: 10));
    await tester.pump();
    final retry = find.widgetWithText(ListTile, 'Erneut versuchen');
    expect(tester.widget<ListTile>(retry).enabled, isTrue);

    transport.connectDelay = const Duration(seconds: 1);
    await tester.tap(retry);
    await tester.pump();
    expect(transport.connectedIds, hasLength(3));
    expect(transport.scanning, isFalse);
    expect(tester.widget<ListTile>(retry).enabled, isFalse);
    expect(find.text('Verbindet neu …'), findsOneWidget);

    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.text('Verbunden – wartet auf Puls'), findsOneWidget);
    expect(tester.widget<ListTile>(retry).enabled, isTrue);
    await pop(tester);
  });

  for (final (sensor, start) in const [
    (PairedHeartRateSensor(id: 'AA:01', name: 'HRM-Pro'), 'Brustgurt anfeuchten und anlegen.'),
    (watch, 'Starte an der Uhr „Herzfrequenz übertragen“'),
  ]) {
    testWidgets('Pulssender: Rat zu ${sensor.name} beginnt mit dem passenden Ausweg', (tester) async {
      await open(tester, paired: true, sensor: sensor);
      await push(tester, const HeartRateSensorScreen());
      await tester.pump(const Duration(seconds: 10));
      await tester.pump();
      expect(find.textContaining(RegExp('^$start')), findsOneWidget);
      await pop(tester);
    });
  }

  for (final (sensor, silent, withoutPulse) in const [
    (watch, 'Uhr sendet noch keinen Puls', 'Puls: Uhr misst noch'),
    (PairedHeartRateSensor(id: 'AA:01', name: 'HRM-Pro'), 'Pulssender sendet keinen Puls', 'Puls: Gurt anlegen'),
  ]) {
    testWidgets('Live-Einheit: ${sensor.name} schweigt, dann Messungen ohne Puls', (tester) async {
      final container = await open(tester, paired: true, sensor: sensor);
      container.read(gymControllerProvider).startEmpty();
      await push(tester, const ActiveWorkoutScreen());
      expect(find.text('Puls: wartet auf Messung'), findsOneWidget);

      transport.closeDelay = const Duration(seconds: 1);
      await tester.pump(const Duration(seconds: 10));
      await tester.pump();
      expect(find.text(silent), findsOneWidget, reason: 'wieder verbunden');
      await tester.pump(const Duration(seconds: 30));
      expect(transport.link!.isClosing, isTrue);
      expect(find.text(silent), findsOneWidget, reason: 'während des Neuaufbaus');
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(find.text(silent), findsOneWidget);

      transport.link!.beat(0);
      await tester.pump();
      expect(find.text(withoutPulse), findsOneWidget);
      transport.link!.beat(120);
      await tester.pump();
      expect(find.text('120'), findsOneWidget);

      container.read(gymControllerProvider).cancelActive();
      await pop(tester);
      await tester.pump(const Duration(seconds: 1));
    });
  }

  testWidgets('Pulssender: nichts gefunden, Bluetooth aus, keine Erlaubnis', (tester) async {
    await open(tester);
    await push(tester, const HeartRateSensorScreen());

    await tester.tap(find.text('Suchen'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 16));
    expect(find.textContaining('Kein Pulssender gefunden.'), findsOneWidget);
    expect(find.text('Erneut suchen'), findsOneWidget);

    transport.state = BleAvailability.poweredOff;
    await tester.tap(find.text('Erneut suchen'));
    await tester.pump();
    expect(find.text('Bluetooth ist aus'), findsOneWidget);
    expect(find.text('Erneut versuchen'), findsOneWidget);
    transport.switchBluetooth(on: true);
    await tester.pump();
    expect(find.text('Bluetooth ist aus'), findsNothing);

    transport.permissionGranted = false;
    await tester.tap(find.text('Erneut suchen'));
    await tester.pump();
    expect(find.text('Keine Erlaubnis für Bluetooth'), findsOneWidget);
    await pop(tester);
  });

  testWidgets('Live-Einheit: ohne gekoppelten Sender keine Pulsleiste', (tester) async {
    final container = await open(tester);
    container.read(gymControllerProvider).startEmpty();
    await push(tester, const ActiveWorkoutScreen());
    expect(find.byType(LivePulseBar), findsOneWidget);
    expect(find.textContaining('Puls'), findsNothing);
    expect(transport.connectedIds, isEmpty, reason: 'ohne Sender kein Bluetooth');
    container.read(gymControllerProvider).cancelActive();
    await pop(tester);
  });

  testWidgets('Live-Einheit: Puls ist aus, bis man ihn in den Gym-Einstellungen einschaltet', (tester) async {
    final container = await open(tester, paired: true, usesHeartRate: false);
    container.read(gymControllerProvider).startEmpty();
    await push(tester, const ActiveWorkoutScreen());
    expect(find.byType(LivePulseBar), findsNothing);
    expect(transport.connectedIds, isEmpty);

    Navigator.of(tester.element(find.byType(ActiveWorkoutScreen)))
        .push(MaterialPageRoute<void>(builder: (_) => const GymSettingsScreen()));
    await tester.pumpAndSettle();
    final toggle = find.text('Puls anzeigen und aufzeichnen');
    await tester.scrollUntilVisible(toggle, 200, scrollable: find.byType(Scrollable).last);
    expect(find.text('Pause endet, wenn der Puls gesunken ist'), findsNothing);
    await tester.ensureVisible(toggle);
    await tester.pumpAndSettle();
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(find.text('HRM-Pro'), findsOneWidget);
    expect(transport.connectedIds, ['AA:01']);
    await pop(tester);
    expect(find.byType(LivePulseBar), findsOneWidget);
    container.read(gymControllerProvider).cancelActive();
    await pop(tester);
  });

  testWidgets('Live-Einheit: Puls mit Zone, Abbruch, Wiederverbinden, „Verbinden“', (tester) async {
    final semantics = tester.ensureSemantics();
    final container = await open(tester, paired: true);
    container.read(gymControllerProvider).startEmpty();
    await push(tester, const ActiveWorkoutScreen());
    expect(transport.connectedIds, ['AA:01'], reason: 'die Live-Einheit verbindet den gekoppelten Sender');
    expect(find.text('Puls: wartet auf Messung'), findsOneWidget);

    transport.link!.beat(140);
    await tester.pump();
    expect(find.text('140'), findsOneWidget);
    expect(find.text('Zone 3'), findsOneWidget); // 140 von 190 = 74 %
    expect(find.bySemanticsLabel('Puls 140 Schläge pro Minute, Zone 3'), findsOneWidget);

    // Kurzer Abbruch: verbindet nach 2 s von selbst wieder.
    transport.link!.drop();
    await tester.pump();
    expect(find.text('Puls: verbindet erneut …'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(find.text('Puls: wartet auf Messung'), findsOneWidget);

    // Sender bleibt weg: nach drei Versuchen „nicht erreichbar“, die App sucht aber weiter (19.12.2026).
    transport.failConnects = 100;
    transport.link!.drop();
    for (final seconds in [2, 5, 10]) {
      await tester.pump();
      await tester.pump(Duration(seconds: seconds));
    }
    await tester.pump();
    expect(find.text('Puls nicht erreichbar – sucht weiter …'), findsOneWidget);
    // Sender wieder da (z. B. Uhr sendet jetzt): spätestens nach 10 s verbunden.
    transport.failConnects = 0;
    await tester.pump(const Duration(seconds: 10));
    await tester.pump();
    expect(find.text('Puls: wartet auf Messung'), findsOneWidget);

    // Einheit schließen trennt (Akku).
    final link = transport.link!;
    container.read(gymControllerProvider).cancelActive();
    await pop(tester);
    expect(link.closed, isTrue);
    semantics.dispose();
  });

  testWidgets('Einstellungen: nach dem Koppeln zeigt die Zeile den Sender, nach dem Vergessen wieder den Hinweis', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.descendant(of: find.byType(LiquidTabBar), matching: find.text('Ich')));
    await tester.pumpAndSettle();
    await _scrollTo(tester, find.text('Training und Fitness'));
    await tester.tap(find.text('Training und Fitness'));
    await tester.pumpAndSettle();
    final row = find.text('Pulssender');
    await tester.scrollUntilVisible(row, 200, scrollable: find.byType(Scrollable).last);
    expect(find.text('Brustgurt oder Uhr per Bluetooth'), findsOneWidget);

    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Suchen'));
    await tester.pump();
    transport.found(strap);
    await tester.pump();
    await tester.tap(find.text('HRM-Pro'));
    await tester.pump();
    await tester.pump();
    await pop(tester);
    expect(find.text('HRM-Pro'), findsOneWidget, reason: 'Zeile zeigt den gekoppelten Sender');

    await tester.tap(row);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Vergessen'));
    await tester.pumpAndSettle();
    await pop(tester);
    expect(find.text('HRM-Pro'), findsNothing);
    expect(find.text('Brustgurt oder Uhr per Bluetooth'), findsOneWidget);
    await pop(tester);
  });

  testWidgets('Ich › Training und Fitness zeigt den gekoppelten Sender', (tester) async {
    final container = await open(tester, paired: true);
    expect(container.read(appStorageProvider), isNotNull);
    await tester.tap(find.descendant(of: find.byType(LiquidTabBar), matching: find.text('Ich')));
    await tester.pumpAndSettle();
    await _scrollTo(tester, find.text('Training und Fitness'));
    await tester.tap(find.text('Training und Fitness'));
    await tester.pumpAndSettle();
    final row = find.text('Pulssender');
    await tester.scrollUntilVisible(row, 200, scrollable: find.byType(Scrollable).last);
    expect(find.text('HRM-Pro'), findsOneWidget);
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(find.byType(HeartRateSensorScreen), findsOneWidget);
    expect(find.text('GEKOPPELT'), findsOneWidget);
    await pop(tester);
    await pop(tester);
  });

  testWidgets('Gym-Einstellungen: Pause nach Puls einschalten und Schwelle wählen', (tester) async {
    final container = await open(tester, paired: true);
    await push(tester, const GymSettingsScreen());
    final toggle = find.text('Pause endet, wenn der Puls gesunken ist');
    await tester.scrollUntilVisible(toggle, 200, scrollable: find.byType(Scrollable).last);
    expect(find.textContaining('60 % deiner maximalen Herzfrequenz.'), findsOneWidget);
    expect(find.text('Bereit unter'), findsNothing);
    await tester.ensureVisible(toggle);
    await tester.pumpAndSettle();
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(container.read(coachSettingsProvider).gym.restByHeartRate, isTrue);
    // HFmax 190 (eigener Wert) → 60 % = 114, gerundet 115.
    expect(find.text('Automatisch (115 bpm)'), findsOneWidget);
    await tester.ensureVisible(find.text('Automatisch (115 bpm)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Automatisch (115 bpm)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('125 bpm').last);
    await tester.pumpAndSettle();
    expect(container.read(coachSettingsProvider).gym.restReadyHeartRate, 125);
    await pop(tester);
  });

  testWidgets('Live-Einheit: in der Pause steht die Schwelle neben dem Puls', (tester) async {
    final container = await open(tester, paired: true);
    final settings = container.read(coachSettingsProvider);
    settings.gym = settings.gym..restByHeartRate = true;
    final gym = container.read(gymControllerProvider)
      ..startEmpty()
      ..addExercise(ExerciseLibrary.byID['bankdruecken']!);
    await push(tester, const ActiveWorkoutScreen());
    transport.link!.beat(140);
    await tester.pump();
    expect(find.text(' · bereit unter 115'), findsNothing, reason: 'nur während der Pause');
    gym.complete(set: 0, of: gym.active!.exercises.first.id);
    await tester.pump();
    transport.link!.beat(138);
    await tester.pump();
    expect(find.text(' · bereit unter 115'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Pause endet unter 115')), findsOneWidget);
    gym.cancelActive();
    await pop(tester);
  });

  testWidgets('Sperrbildschirm: Puls in der Live-Aktivität, gedrosselt, ohne geöffnete Live-Einheit', (tester) async {
    final activities = FakeLiveActivityHost();
    final container = await open(tester, paired: true, activities: activities);
    // Die Live-Einheit ist nicht geöffnet (Bildschirm gesperrt): Die Aufzeichnung hält den Sender trotzdem verbunden.
    final gym = container.read(gymControllerProvider)
      ..startEmpty()
      ..addExercise(ExerciseLibrary.byID['bankdruecken']!);
    gym.complete(set: 0, of: gym.active!.exercises.first.id);
    await tester.pump();
    expect(transport.connectedIds, ['AA:01']);
    expect(activities.workout.last?.tracksHeartRate, isTrue, reason: 'Android hält die App mit einem Dienst wach');
    expect(activities.workout.last?.heartRate, isNull, reason: 'noch kein Puls');

    transport.link!.beat(140);
    await tester.pump();
    expect((activities.workout.last?.heartRate, activities.workout.last?.heartRateZone), (140, 3));
    final updates = activities.workout.length;
    // Gleich danach ein neuer Wert: gedrosselt, keine neue Aktualisierung.
    transport.link!.beat(150);
    await tester.pump();
    expect(activities.workout.length, updates);
    expect(activities.workout.last?.heartRate, 140);

    // Verbindung weg: der Puls verschwindet sofort, der Dienst bleibt (verbindet erneut).
    transport.link!.drop();
    await tester.pump();
    expect(activities.workout.last?.heartRate, isNull);
    expect(activities.workout.last?.tracksHeartRate, isTrue);

    gym.cancelActive();
    await tester.pump();
    expect(activities.workout.last, isNull);
    await tester.pump(const Duration(seconds: 3));
  });
}
