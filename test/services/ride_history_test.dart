// App-Prüfung vom 22.12.2026: Eine Fahrt landet genau einmal im Verlauf, auch nach einem Abbruch der App.
import 'dart:io';

import 'package:aironludi/data/db/database.dart';
import 'package:aironludi/data/repositories/metrics_repository.dart';
import 'package:aironludi/data/secure/secret_store.dart';
import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/services/endurance/intervals_client.dart';
import 'package:aironludi/services/garmin/activity_stores.dart';
import 'package:aironludi/services/garmin/garmin_connect_session.dart';
import 'package:aironludi/services/health/health_writer.dart';
import 'package:aironludi/services/http/http_transport.dart';
import 'package:aironludi/services/trainer/ride_export.dart';
import 'package:aironludi/services/trainer/ride_history.dart';
import 'package:aironludi/services/trainer/ride_log.dart';
import 'package:coach_core/coach_core.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

final class _Health implements RideSaving {
  @override
  Future<bool> get isAvailable async => false;

  @override
  Future<void> saveRide(RideRecording ride) async {}
}

void main() {
  late CoachDatabase db;
  late SettingsStore store;
  late Directory folder;
  final start = DateTime(2026, 12, 22, 18);

  setUp(() async {
    db = CoachDatabase(NativeDatabase.memory());
    store = await SettingsStore.open(db);
    folder = Directory.systemTemp.createTempSync('fahrt');
  });

  tearDown(() async {
    await store.close();
    await db.close();
    folder.deleteSync(recursive: true);
  });

  RideExport export() => RideExport(
    activities: ActivityRepository(db),
    reports: ActivityReportStore(),
    garmin: GarminConnectSession(
      secrets: Secrets.memory({}),
      settings: store,
      makeTransport: ({bool cookies = false}) => FakeHttpTransport((_) => HttpResponse(500, const [])),
      pause: () async {},
    ),
    health: _Health(),
    intervals: IntervalsClient(apiKey: () => null, transport: FakeHttpTransport((_) => HttpResponse(500, const []))),
    intervalsAthlete: '',
  );

  List<RideSample> samples(int seconds) => [
    for (var second = 1; second <= seconds; second++)
      RideSample(
        power: 200,
        speed: 9,
        distance: second * 9,
        time: start.add(Duration(seconds: second)),
      ),
  ];

  RideLog log() => RideLog(() async => folder);

  List<File> files() => folder.listSync(recursive: true).whereType<File>().toList();

  Future<List<GarminActivity>> rides() async => (await ActivityRepository(db).all(includeParallel: true)).toList();

  test('Abbruch während der Fahrt: beim nächsten Öffnen im Verlauf, danach kein zweites Mal', () async {
    final before = log()
      ..begin(
        start: start,
        header: RideLogFormat.header(title: 'Freie Fahrt', route: false, ftp: 250),
      )
      ..append(samples(120));
    await before.ready;
    expect(await before.open(), isEmpty, reason: 'die laufende Fahrt bleibt unberührt');

    final history = RideHistory(export: export, log: log());
    final recovered = await history.recover();
    expect(recovered.single.durationSeconds, 120);
    expect(recovered.single.averagePower, 200);
    expect((await rides()).single.id, recovered.single.id);
    expect(files(), isEmpty);
    expect(await history.recover(), isEmpty);
  });

  test('Normales Ende: ein Eintrag, Zwischenstand weg; erneutes Speichern verdoppelt nichts', () async {
    final rideLog = log()
      ..begin(
        start: start,
        header: RideLogFormat.header(title: 'Freie Fahrt', route: false),
      )
      ..append(samples(90));
    await rideLog.ready;
    expect(files(), hasLength(1));
    final history = RideHistory(export: export, log: rideLog);
    await history.finished(RideRecording(title: 'Freie Fahrt', samples: samples(90)));
    expect(history.saved, isNotNull);
    expect(files(), isEmpty);
    await history.save();
    expect(await rides(), hasLength(1));
    await history.remove();
    expect(history.removed, isTrue);
    expect(await rides(), isEmpty);
  });

  test('Schlägt das Speichern fehl, bleibt der Zwischenstand bis zum nächsten Versuch', () async {
    final rideLog = log()
      ..begin(
        start: start,
        header: RideLogFormat.header(title: 'Freie Fahrt', route: false),
      )
      ..append(samples(90));
    await rideLog.ready;
    var fails = true;
    final history = RideHistory(export: () => fails ? throw StateError('Speicher voll') : export(), log: rideLog);
    await history.finished(RideRecording(title: 'Freie Fahrt', samples: samples(90)));
    expect(history.error, isNotNull);
    expect(files(), hasLength(1));
    fails = false;
    await history.save();
    expect(history.error, isNull);
    expect(await rides(), hasLength(1));
    expect(files(), isEmpty);
  });

  test('Unter einer Minute: nicht im Verlauf, kein Rest auf dem Gerät', () async {
    final rideLog = log()
      ..begin(
        start: start,
        header: RideLogFormat.header(title: 'Kurz', route: false),
      )
      ..append(samples(20));
    await rideLog.ready;
    await RideHistory(export: export, log: rideLog).finished(RideRecording(title: 'Kurz', samples: samples(20)));
    expect(await rides(), isEmpty);
    expect(files(), isEmpty);
  });
}
