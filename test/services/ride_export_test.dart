// Fahrt in AIronQuads speichern und übertragen: Verlauf, Garmin Connect, Health, intervals.icu.
import 'dart:convert';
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
import 'package:aironludi/services/trainer/ride_restore.dart';
import 'package:coach_core/coach_core.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

/// JWT mit `client_id` und Ablauf 2100 (Signatur egal).
const _connectToken =
    'eyJhbGciOiJSUzI1NiJ9.eyJjbGllbnRfaWQiOiJHQVJNSU5fQ09OTkVDVF9NT0JJTEVfSU9TX0RJIiwiZXhwIjo0MTAyNDQ0ODAwfQ.c2ln';

final class _Health implements RideSaving {
  bool available = true;
  bool broken = false;
  final rides = <RideRecording>[];

  @override
  Future<bool> get isAvailable async => available;

  @override
  Future<void> saveRide(RideRecording ride) async {
    if (broken) throw StateError('HKErrorDomain 5');
    rides.add(ride);
  }
}

RideRecording _ride() {
  final start = DateTime.utc(2026, 12, 13, 17);
  return RideRecording(
    title: 'Challenge Roth',
    route: true,
    ftp: 250,
    samples: [
      for (var second = 1; second <= 90; second++)
        RideSample(
          power: 220,
          cadence: 88,
          heartRate: 135,
          speed: 9,
          distance: second * 9.0,
          time: start.add(Duration(seconds: second)),
          latitude: 49.2 + second * 0.00008,
          longitude: 11.1,
          altitude: 360,
        ),
    ],
  );
}

void main() {
  late CoachDatabase db;
  late SettingsStore store;
  late List<HttpRequest> garminRequests;
  late List<HttpRequest> intervalsRequests;
  late _Health health;
  var garminStatus = 201;
  var intervalsStatus = 201;

  setUp(() async {
    db = CoachDatabase(NativeDatabase.memory());
    store = await SettingsStore.open(db);
    garminRequests = [];
    intervalsRequests = [];
    health = _Health();
    garminStatus = 201;
    intervalsStatus = 201;
  });

  tearDown(() async {
    await store.close();
    await db.close();
  });

  RideExport make({bool garminLogin = true, String? intervalsKey = 'geheim', String? folder}) {
    final token = ConnectToken(
      accessToken: _connectToken,
      refreshToken: 'r1',
      clientID: 'GARMIN_CONNECT_MOBILE_IOS_DI',
      expiresAt: DateTime.fromMillisecondsSinceEpoch(4102444800 * 1000, isUtc: true),
    );
    final secrets = Secrets.memory({if (garminLogin) SecretKey.garminConnectToken: jsonEncode(token.toJson())});
    return RideExport(
      activities: ActivityRepository(db),
      reports: ActivityReportStore(folder: folder, cacheFolder: folder),
      garmin: GarminConnectSession(
        secrets: secrets,
        settings: store,
        makeTransport: ({bool cookies = false}) => FakeHttpTransport((request) {
          garminRequests.add(request);
          return HttpResponse(garminStatus, utf8.encode('{}'));
        }),
        pause: () async {},
      ),
      health: health,
      intervals: IntervalsClient(
        apiKey: () => intervalsKey,
        transport: FakeHttpTransport((request) {
          intervalsRequests.add(request);
          return HttpResponse(intervalsStatus, utf8.encode('[]'));
        }),
      ),
      intervalsAthlete: 'i123',
    );
  }

  test('Verlauf: Aktivität mit Bericht aus der FIT-Datei, wieder löschbar', () async {
    final export = make();
    final ride = _ride();
    final activity = await export.saveToHistory(ride);
    final stored = await ActivityRepository(db).byID(activity.id);
    expect(stored?.typeKey, 'virtual_ride');
    expect(stored?.distanceMeters, 810);
    expect(stored?.averagePower, 220);
    final report = export.reports.report(activity.id);
    expect(report, isNotNull);
    expect(report!.sport, ActivitySport.bike);
    expect(report.samples, isNotEmpty);
    await export.remove(activity);
    expect(await ActivityRepository(db).byID(activity.id), isNull);
  });

  test('Fehlende Fahrt aus der FIT-Datei zurückholen, ausblenden, nicht doppelt', () async {
    final folder = Directory.systemTemp.createTempSync('fahrten');
    addTearDown(() => folder.deleteSync(recursive: true));
    final export = make(folder: folder.path);
    final restore = RideRestore(export: export, settings: store);
    final activities = ActivityRepository(db);
    final saved = await export.saveToHistory(_ride());
    expect(await restore.find(), isEmpty);

    // Aus dem Verlauf verschwunden, die Datei liegt noch da.
    await activities.delete([saved.id]);
    final lost = await restore.find();
    expect(lost.single.id, saved.id);
    await restore.restore(lost);
    final back = (await activities.byID(saved.id))!;
    expect(back.startLocal, saved.startLocal);
    expect(back.typeKey, 'virtual_ride');
    expect(back.durationSeconds, 90);
    expect(back.distanceMeters, closeTo(810, 0.1));
    expect(back.averagePower, 220);
    expect(back.averageHeartRate, 135);
    expect(back.trainingLoad, saved.trainingLoad, reason: 'FTP steht in der Datei');
    expect(export.reports.report(saved.id), isNotNull);
    expect(await restore.find(), isEmpty);

    // Die Kopie aus Garmin Connect steht schon im Verlauf: nichts anbieten.
    await activities.delete([saved.id]);
    final copy = GarminActivity(4711)
      ..typeKey = 'virtual_ride'
      ..startLocal = saved.startLocal
      ..durationSeconds = 90;
    await activities.upsert(copy);
    expect(await restore.find(), isEmpty);
    await activities.delete([copy.id]);
    await restore.ignore(await restore.find());
    expect(await restore.find(), isEmpty);
    expect(export.reports.cachedFile(saved.id), isNotNull, reason: 'Ausblenden löscht nichts');

    // Absichtlich gelöscht: Die Datei geht mit.
    await store.remove(SettingsKeys.trainerIgnoredRides);
    await export.remove(await export.saveToHistory(_ride()));
    expect(await restore.find(), isEmpty);
  });

  test('Garmin Connect: FIT-Datei hochladen, doppelt erkannt, ohne Anmeldung kein Knopf', () async {
    final export = make();
    expect(export.garminConnected, isTrue);
    expect(await export.uploadToGarmin(_ride()), 'Nach Garmin Connect übertragen.');
    final upload = garminRequests.single;
    expect(upload.method, 'POST');
    expect(utf8.decode(upload.body!, allowMalformed: true), contains('aironludi-rolle-2026-12-13-'));
    garminStatus = 409;
    expect(await export.uploadToGarmin(_ride()), 'War in Garmin Connect schon vorhanden.');
    expect(make(garminLogin: false).garminConnected, isFalse);
  });

  test('Health: Fahrt eintragen, sonst Hinweis', () async {
    final export = make();
    expect(await export.saveToHealth(_ride(), storeName: 'Apple Health'), 'In Apple Health eingetragen.');
    expect(health.rides.single.title, 'Challenge Roth');
    health.available = false;
    expect(
      await export.saveToHealth(_ride(), storeName: 'Apple Health'),
      'Apple Health ist auf diesem Gerät nicht verfügbar.',
    );
  });

  test('intervals.icu: Datei als multipart/form-data mit Name, doppelt und abgelehnt', () async {
    final export = make();
    expect(export.intervalsConnected, isTrue);
    final ride = _ride();
    expect(await export.uploadToIntervals(ride), 'Zu intervals.icu hochgeladen.');
    final request = intervalsRequests.single;
    expect(request.method, 'POST');
    expect(request.url.path, '/api/v1/athlete/i123/activities');
    expect(request.url.queryParameters['name'], 'Challenge Roth');
    expect(request.headers['Authorization'], 'Basic ${base64Encode(utf8.encode('API_KEY:geheim'))}');
    final type = request.headers['Content-Type']!;
    expect(type, startsWith('multipart/form-data; boundary='));
    final boundary = type.split('boundary=').last;
    final body = request.body!;
    final text = latin1.decode(body);
    expect(text, startsWith('--$boundary\r\nContent-Disposition: form-data; name="file"; filename="${ride.fileName}"'));
    expect(text, endsWith('\r\n--$boundary--\r\n'));
    final fit = ride.fit();
    final head = utf8.encode(text.substring(0, text.indexOf('\r\n\r\n') + 4)).length;
    expect(body.sublist(head, head + fit.length), fit, reason: 'FIT-Datei unverändert im Teil „file“');

    intervalsStatus = 200;
    expect(await export.uploadToIntervals(ride), 'War bei intervals.icu schon vorhanden.');
    intervalsStatus = 401;
    expect(await export.uploadToIntervals(ride), 'intervals.icu: intervals.icu lehnt den API-Key ab – bitte prüfen.');
    expect(make(intervalsKey: null).intervalsConnected, isFalse);
  });

  test('unbekannte Fehler: sagen, was passiert ist, ohne Rohtext', () async {
    final export = make();
    health.broken = true;
    expect(
      await export.saveToHealth(_ride(), storeName: 'Apple Health'),
      'Apple Health: Nicht eingetragen. Erlaube den Zugriff in den Einstellungen des Geräts.',
    );
    intervalsStatus = -1;
    garminStatus = -1;
    expect(await export.uploadToGarmin(_ride()), isNot(contains('Bad state')));
  });
}
