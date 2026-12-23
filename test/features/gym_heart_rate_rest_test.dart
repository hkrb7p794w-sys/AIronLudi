import 'package:aironludi/data/db/database.dart';
import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/features/gym/gym_controller.dart';
import 'package:aironludi/features/gym/gym_heart_rate_rest.dart';
import 'package:aironludi/services/gym/rest_alarm.dart';
import 'package:aironludi/services/heart_rate/heart_rate_monitor.dart';
import 'package:coach_core/coach_core.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../support/fake_heart_rate_transport.dart';

/// Pause nach Puls (Verbesserung 22): Die Satzpause endet, sobald der Puls gesunken ist – nur mit Option und Puls.
void main() {
  late CoachDatabase db;
  late SettingsStore store;
  late FakeHeartRateTransport transport;
  late FakeRestAlarm alarm;
  late DateTime now;
  late GymSettings settings;
  late HeartRateMonitor monitor;
  late GymController gym;
  late GymHeartRateRest rest;

  setUpAll(() => initializeDateFormatting('de_DE'));

  setUp(() async {
    db = CoachDatabase(NativeDatabase.memory());
    store = await SettingsStore.open(db);
    transport = FakeHeartRateTransport();
    alarm = FakeRestAlarm();
    now = DateTime(2026, 12, 10, 18);
    settings = GymSettings()
      ..usesHeartRate = true
      ..restByHeartRate = true;
    await store.setJson(
      SettingsKeys.heartRateSensor,
      const PairedHeartRateSensor(id: 'AA:01', name: 'HRM-Pro').toJson(),
    );
    monitor = HeartRateMonitor(transport: transport, store: store, clock: () => now);
    gym = GymController(store: store, alarm: alarm, sound: alarm, clock: () => now);
    // HFmax 190 → automatische Schwelle 115 bpm.
    rest = GymHeartRateRest(gym: gym, monitor: monitor, settings: () => settings, maxHeartRate: () => 190);
    await monitor.connectPaired();
    gym.startEmpty(now: now);
    gym.addExercise(ExerciseLibrary.byID['bankdruecken']!);
  });

  tearDown(() async {
    rest.dispose();
    monitor.dispose();
    await store.close();
    await db.close();
  });

  /// Satz erledigt: Die Pause läuft (Bankdrücken 120 s).
  void finishSet() => gym.complete(set: 0, of: gym.active!.exercises.first.id, now: now);

  void beats(int bpm, {required int seconds}) {
    for (var second = 0; second < seconds; second++) {
      now = now.add(const Duration(seconds: 1));
      transport.link!.beat(bpm);
    }
  }

  test('Puls sinkt unter die Schwelle: Pause endet mit Signal, vor Ablauf der Zeit', () {
    finishSet();
    final restStart = now;
    final end = gym.restEndsAt!;
    expect(end.difference(now), const Duration(seconds: 120));
    beats(150, seconds: 20);
    beats(110, seconds: 9);
    expect(gym.restEndsAt, end, reason: 'frühestens nach 30 s');
    beats(110, seconds: 2);
    expect(gym.restEndsAt, isNull);
    expect(gym.restFinishedCount, 1, reason: 'Vibration wie nach Ablauf');
    expect(alarm.played, hasLength(1), reason: 'Ton wie nach Ablauf');
    expect(alarm.scheduled.last, isNull, reason: 'Mitteilung zum Pausenende abgesagt');
    expect(gym.activeSince, restStart.add(const Duration(seconds: 30)), reason: 'Satz-Uhr ab dem Ende nach Puls');
  });

  test('eigene Schwelle', () {
    settings.restReadyHeartRate = 100;
    finishSet();
    beats(110, seconds: 60);
    expect(gym.restEndsAt, isNotNull);
    beats(98, seconds: 3);
    expect(gym.restEndsAt, isNotNull, reason: 'erst nach 3 s ruhigem Puls');
    beats(98, seconds: 1);
    expect(gym.restEndsAt, isNull);
  });

  test('Option aus: nur die Zeit zählt', () {
    settings.restByHeartRate = false;
    finishSet();
    beats(90, seconds: 60);
    expect(gym.restEndsAt, isNotNull);
    expect(gym.restFinishedCount, 0);
  });

  test('ohne Puls (Gurt ohne Hautkontakt) läuft die Zeit weiter', () {
    finishSet();
    for (var second = 0; second < 60; second++) {
      now = now.add(const Duration(seconds: 1));
      transport.link!.beat(0, contact: false);
    }
    expect(gym.restEndsAt, isNotNull);
  });

  test('außerhalb der Pause passiert nichts; nächste Pause beginnt von vorn', () {
    beats(90, seconds: 40);
    expect(gym.restFinishedCount, 0);
    finishSet();
    beats(90, seconds: 31);
    expect(gym.restEndsAt, isNull);
    // Zweiter Satz: wieder mindestens 30 s Pause, obwohl der Puls die ganze Zeit niedrig ist.
    gym.complete(set: 1, of: gym.active!.exercises.first.id, now: now);
    final second = gym.restEndsAt!;
    beats(90, seconds: 20);
    expect(gym.restEndsAt, second);
    beats(90, seconds: 10);
    expect(gym.restEndsAt, isNull);
    expect(gym.restFinishedCount, 2);
  });

  test('Pause um 15 s verlängert: Beginn bleibt, Puls beendet sie trotzdem', () {
    finishSet();
    beats(140, seconds: 10);
    gym.adjustRest(15, now: now);
    beats(100, seconds: 25);
    expect(gym.restEndsAt, isNull);
  });
}
