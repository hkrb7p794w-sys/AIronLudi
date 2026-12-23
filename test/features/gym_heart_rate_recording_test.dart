import 'package:aironludi/data/db/database.dart';
import 'package:aironludi/data/repositories/gym_repository.dart';
import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/features/gym/gym_controller.dart';
import 'package:aironludi/features/gym/gym_heart_rate_recording.dart';
import 'package:aironludi/services/heart_rate/heart_rate_monitor.dart';
import 'package:aironludi/services/heart_rate/heart_rate_transport.dart';
import 'package:coach_core/coach_core.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../support/fake_heart_rate_transport.dart';
import 'gym_controller_test.dart' show StubWriter;

/// Puls in der gespeicherten Gym-Einheit (Verbesserung 20): Aufzeichnung während der Einheit, Zwischenstand,
/// Speichern mit der Einheit und Verbindung nur, solange eine Einheit offen ist.
void main() {
  late CoachDatabase db;
  late SettingsStore store;
  late GymRepository repository;
  late FakeHeartRateTransport transport;
  late DateTime now;
  late bool enabled;
  final disposers = <void Function()>[];

  setUpAll(() => initializeDateFormatting('de_DE'));

  setUp(() async {
    db = CoachDatabase(NativeDatabase.memory());
    store = await SettingsStore.open(db);
    repository = GymRepository(db);
    transport = FakeHeartRateTransport();
    now = DateTime(2026, 12, 10, 18);
    enabled = true;
  });

  tearDown(() async {
    for (final dispose in disposers.reversed) {
      dispose();
    }
    disposers.clear();
    await store.close();
    await db.close();
  });

  Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 10));

  Future<void> pair() =>
      store.setJson(SettingsKeys.heartRateSensor, const PairedHeartRateSensor(id: 'AA:01', name: 'HRM-Pro').toJson());

  /// Wie `gymControllerProvider`: Controller, Monitor und Aufzeichnung mit fester Uhr; HFmax 200.
  ({GymController gym, HeartRateMonitor monitor, GymHeartRateRecording recording}) open({int? maxHeartRate = 200}) {
    final monitor = HeartRateMonitor(transport: transport, store: store, clock: () => now);
    final gym = GymController(store: store, clock: () => now);
    final recording = GymHeartRateRecording(
      gym: gym,
      monitor: monitor,
      store: store,
      enabled: () => enabled,
      clock: () => now,
    );
    gym.heartRateFor = (session) => recording.finish(session, () async => maxHeartRate);
    disposers.addAll([monitor.dispose, recording.dispose]);
    return (gym: gym, monitor: monitor, recording: recording);
  }

  /// Ein Schlag je Sekunde.
  void beats(int bpm, {required int seconds}) {
    for (var second = 0; second < seconds; second++) {
      now = now.add(const Duration(seconds: 1));
      transport.link!.beat(bpm);
    }
  }

  void logOneSet(GymController gym) {
    gym.addExercise(ExerciseLibrary.byID['bankdruecken']!);
    gym.complete(set: 0, of: gym.active!.exercises.first.id, now: now);
  }

  test('gekoppelter Sender: verbindet mit der Einheit, Puls kommt mit in die gespeicherte Einheit', () async {
    await pair();
    final (:gym, :monitor, :recording) = open();
    expect(transport.connectedIds, isEmpty, reason: 'ohne offene Einheit keine Verbindung');

    gym.startEmpty(now: now);
    await settle();
    expect(transport.connectedIds, ['AA:01']);
    expect(recording.recorder?.sessionId, gym.active!.id);

    beats(100, seconds: 60);
    beats(150, seconds: 60);
    logOneSet(gym);
    final writer = StubWriter();
    await gym.finish(repository: repository, writer: writer, now: now);

    final saved = (await repository.all()).single.session;
    final heartRate = saved.heartRate!;
    // 100 bpm 60 s (der erste Schlag zählt bis zum zweiten), 150 bpm 60 s inklusive letztem Schlag.
    expect(heartRate.averageBpm, 125);
    expect(heartRate.maximumBpm, 150);
    expect(heartRate.seconds, 120);
    expect(heartRate.maxHeartRate, 200);
    // 100/200 = 50 % → Zone 1, 150/200 = 75 % → Zone 3.
    expect(heartRate.zoneSeconds, [0, 60, 0, 60, 0, 0]);
    expect(gym.finished!.heartRate, heartRate);
    expect(writer.saved.single.heartRate, heartRate, reason: 'Health bekommt die Minutenwerte');

    await settle();
    expect(recording.recorder, isNull);
    expect(store.json(GymHeartRateRecording.key), isNull);
    expect(transport.link!.closed, isTrue, reason: 'nach der Einheit trennt die Aufzeichnung (Akku)');
    expect(monitor.state, HeartRateLinkState.disconnected);
  });

  test('ohne maximale Herzfrequenz: Puls ohne Zonen', () async {
    await pair();
    final (:gym, monitor: _, recording: _) = open(maxHeartRate: null);
    gym.startEmpty(now: now);
    await settle();
    beats(120, seconds: 90);
    logOneSet(gym);
    await gym.finish(repository: repository, writer: StubWriter(), now: now);
    final heartRate = (await repository.all()).single.session.heartRate!;
    expect(heartRate.averageBpm, 120);
    expect(heartRate.zoneSeconds, isEmpty);
  });

  test('Puls ausgeschaltet: keine Verbindung; Einschalten verbindet, Ausschalten trennt', () async {
    await pair();
    enabled = false;
    final (:gym, monitor: _, :recording) = open();
    gym.startEmpty(now: now);
    await settle();
    expect(transport.connectedIds, isEmpty);

    enabled = true;
    recording.settingsChanged();
    await settle();
    expect(transport.connectedIds, ['AA:01']);

    enabled = false;
    recording.settingsChanged();
    await settle();
    expect(transport.link!.closed, isTrue);
    gym.cancelActive();
  });

  test('ohne gekoppelten Sender: keine Verbindung, Einheit ohne Puls', () async {
    final (:gym, monitor: _, :recording) = open();
    gym.startEmpty(now: now);
    await settle();
    expect(transport.connectedIds, isEmpty);
    logOneSet(gym);
    await gym.finish(repository: repository, writer: StubWriter(), now: now);
    expect((await repository.all()).single.session.heartRate, isNull);
    expect(gym.finished!.heartRate, isNull);
    expect(recording.recorder, isNull);
  });

  test('weniger als eine Minute Puls: Einheit ohne Puls', () async {
    await pair();
    final (:gym, monitor: _, recording: _) = open();
    gym.startEmpty(now: now);
    await settle();
    beats(120, seconds: 30);
    logOneSet(gym);
    await gym.finish(repository: repository, writer: StubWriter(), now: now);
    expect((await repository.all()).single.session.heartRate, isNull);
  });

  test('Sender während der Einheit gekoppelt: Aufzeichnung übernimmt die Verbindung, trennt am Ende', () async {
    final (:gym, :monitor, :recording) = open();
    gym.startEmpty(now: now);
    await monitor.connect(const FoundHeartRateSensor(id: 'AA:01', name: 'HRM-Pro', rssi: -50));
    await settle();
    beats(120, seconds: 70);
    expect(recording.recorder!.recorded, const Duration(seconds: 69));
    gym.cancelActive();
    await settle();
    expect(transport.link!.closed, isTrue);
    expect(recording.recorder, isNull);
  });

  test('Zwischenstand übersteht den Neustart der App', () async {
    await pair();
    final first = open();
    first.gym.startEmpty(now: now);
    await settle();
    // Erster Schlag sichert sofort, danach alle 30 s: gesichert sind 30 s.
    beats(110, seconds: 45);
    final stored = HeartRateRecorder.fromJson(store.json(GymHeartRateRecording.key))!;
    expect(stored.sessionId, first.gym.active!.id);
    expect(stored.recorded, const Duration(seconds: 30));

    // System beendet die App: alles neu, die offene Einheit kommt aus den Einstellungen.
    first.recording.dispose();
    first.monitor.dispose();
    disposers.clear();
    transport.link = null;
    final second = open();
    expect(second.recording.recorder?.recorded, const Duration(seconds: 30));
    await settle();
    expect(transport.connectedIds, ['AA:01', 'AA:01'], reason: 'die offene Einheit verbindet wieder');
    beats(110, seconds: 40);
    logOneSet(second.gym);
    await second.gym.finish(repository: repository, writer: StubWriter(), now: now);
    // 30 s gesichert + 39 s Abstände + 1 s für den letzten Schlag.
    expect((await repository.all()).single.session.heartRate!.seconds, 70);
  });

  test('fremder Zwischenstand (Einheit nicht mehr offen) wird verworfen', () async {
    final old = HeartRateRecorder(sessionId: 'ALT', start: now)..add(100, now);
    await store.setJson(GymHeartRateRecording.key, old.toJson());
    final (gym: _, monitor: _, :recording) = open();
    expect(recording.recorder, isNull);
    expect(store.json(GymHeartRateRecording.key), isNull);
  });

  test('Verbindung verloren: die Zeit ohne Puls zählt nicht', () async {
    await pair();
    final (:gym, monitor: _, :recording) = open();
    gym.startEmpty(now: now);
    await settle();
    beats(120, seconds: 40);
    // Gurt abgenommen: Sender meldet keinen Hautkontakt mehr.
    for (var second = 0; second < 20; second++) {
      now = now.add(const Duration(seconds: 1));
      transport.link!.beat(0, contact: false);
    }
    expect(recording.recorder!.isMeasuring, isFalse);
    beats(120, seconds: 40);
    // 39 s + 1 s für den letzten Schlag vor der Lücke, 39 s danach.
    expect(recording.recorder!.recorded, const Duration(seconds: 79));
  });
}
