// Saisonplan automatisch übertragen: Schwimmen in den Garmin-Kalender, Rad über intervals.icu an Zwift.
import 'dart:convert';
import 'dart:io';

import 'package:aironludi/data/db/database.dart';
import 'package:aironludi/data/secure/secret_store.dart';
import 'package:aironludi/data/settings/coach_settings.dart';
import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/services/endurance/season_transfer_service.dart';
import 'package:aironludi/services/garmin/garmin_connect_session.dart';
import 'package:aironludi/services/http/http_transport.dart';
import 'package:coach_core/coach_core.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

final _schedule = SeasonSchedule.load(File('packages/coach_core/assets/season-plan.json').readAsStringSync())!;

/// JWT mit `client_id` und Ablauf 2100 (Signatur egal).
const _connectToken =
    'eyJhbGciOiJSUzI1NiJ9.eyJjbGllbnRfaWQiOiJHQVJNSU5fQ09OTkVDVF9NT0JJTEVfSU9TX0RJIiwiZXhwIjo0MTAyNDQ0ODAwfQ.c2ln';

void main() {
  late CoachDatabase db;
  late SettingsStore store;
  late CoachSettings settings;

  setUp(() async {
    db = CoachDatabase(NativeDatabase.memory());
    store = await SettingsStore.open(db);
    settings = CoachSettings(store)..profile = UserProfile(mode: ProfileMode.season, onboardingDone: true);
  });

  tearDown(() async {
    await store.close();
    await db.close();
  });

  ({SeasonTransferService service, List<HttpRequest> garmin, FakeHttpTransport intervals}) make({
    bool garminLogin = true,
    String? intervalsKey = 'geheim',
    int intervalsStatus = 200,
  }) {
    final token = ConnectToken(
      accessToken: _connectToken,
      refreshToken: 'r1',
      clientID: 'GARMIN_CONNECT_MOBILE_IOS_DI',
      expiresAt: DateTime.fromMillisecondsSinceEpoch(4102444800 * 1000, isUtc: true),
    );
    final secrets = Secrets.memory({
      if (garminLogin) SecretKey.garminConnectToken: jsonEncode(token.toJson()),
      SecretKey.intervalsApiKey: ?intervalsKey,
    });
    final garmin = <HttpRequest>[];
    var garminID = 500;
    final session = GarminConnectSession(
      secrets: secrets,
      settings: store,
      makeTransport: ({bool cookies = false}) => FakeHttpTransport((request) {
        garmin.add(request);
        final body = request.method == 'POST' && request.url.path == GarminWorkout.createPath
            ? '{"workoutId": ${garminID++}}'
            : '{}';
        return HttpResponse(200, utf8.encode(body));
      }),
      pause: () async {},
    );
    var eventID = 900;
    final intervals = FakeHttpTransport(
      (request) => HttpResponse(
        intervalsStatus,
        utf8.encode(request.method == 'POST' ? '{"id": ${eventID++}}' : '{"name": "Alex"}'),
      ),
    );
    final service = SeasonTransferService(
      settings: settings,
      connect: session,
      secrets: secrets,
      intervalsTransport: intervals,
      clock: () => DateTime(2027, 1, 5, 9),
    );
    return (service: service, garmin: garmin, intervals: intervals);
  }

  test('Schwimmen in den Garmin-Kalender, Rad als .zwo zu intervals.icu; danach nur Änderungen', () async {
    final (:service, :garmin, :intervals) = make();
    final schedule = SeasonPlanRules.apply(_schedule, config: settings.season, settings: settings.seasonPlan);
    final summary = await service.run(schedule: schedule, activities: const [], gymDays: const {});
    expect(summary, 'Uhr: 4 neu. Zwift: 2 neu.');

    // Garmin: Workout anlegen, dann einplanen (Dienstag).
    final created = garmin.where((request) => request.url.path == GarminWorkout.createPath).toList();
    expect(created, hasLength(4));
    final payload = jsonDecode(utf8.decode(created.first.body!)) as Map<String, Object?>;
    expect(payload['workoutName'], 'Schwimmen: CSS 100er');
    expect(payload['poolLength'], 25);
    final scheduled = garmin.firstWhere((request) => request.url.path == GarminWorkout.schedulePath(500));
    expect(jsonDecode(utf8.decode(scheduled.body!)), {'date': '2027-01-05'});

    // intervals.icu: Basic-Auth mit API_KEY, Ride mit Zwift-Datei am Samstag.
    final ride = intervals.requests.first;
    expect(ride.method, 'POST');
    expect(ride.url.toString(), 'https://intervals.icu/api/v1/athlete/0/events');
    expect(ride.headers['Authorization'], 'Basic ${base64Encode(utf8.encode('API_KEY:geheim'))}');
    final event = jsonDecode(utf8.decode(ride.body!)) as Map<String, Object?>;
    expect(event['category'], 'WORKOUT');
    expect(event['type'], 'Ride');
    expect(event['start_date_local'], '2027-01-09T00:00:00');
    expect(event['name'], 'Z05 Sweet Spot 3×15');
    expect(event['file_contents'], contains('<workout_file>'));
    expect(event['filename'], endsWith('.zwo'));

    // Stand gespeichert, zweiter Lauf ändert nichts.
    expect(settings.seasonPlan.garmin.keys, [
      '2027-01-04|swim',
      '2027-01-11|swim',
      '2027-01-18|swim',
      '2027-01-25|swim',
    ]);
    expect(settings.seasonPlan.intervals['2027-01-04|bike']!.workoutID, 900);
    final requests = garmin.length + intervals.requests.length;
    expect(
      await service.run(schedule: schedule, activities: const [], gymDays: const {}),
      'Uhr: aktuell. Zwift: aktuell.',
    );
    expect(garmin.length + intervals.requests.length, requests);

    // Zwift ausgeschaltet: kommende Einträge werden gelöscht.
    settings.seasonPlan = settings.seasonPlan.copy()..syncZwift = false;
    expect(
      await service.run(schedule: schedule, activities: const [], gymDays: const {}),
      'Uhr: aktuell. Zwift: 2 entfernt.',
    );
    expect(intervals.requests.last.method, 'DELETE');
    expect(intervals.requests.last.url.path, '/api/v1/athlete/0/events/901');
    expect(settings.seasonPlan.intervals, isEmpty);
  });

  test('Ohne Garmin-Konto und ohne Key passiert nichts; falscher Key wird gemeldet', () async {
    final none = make(garminLogin: false, intervalsKey: null);
    expect(await none.service.run(schedule: _schedule, activities: const [], gymDays: const {}), isNull);
    expect(none.intervals.requests, isEmpty);

    final wrong = make(garminLogin: false, intervalsStatus: 401);
    expect(
      await wrong.service.run(schedule: _schedule, activities: const [], gymDays: const {}),
      'Zwift: hat nicht geklappt: intervals.icu lehnt den API-Key ab – bitte prüfen.',
    );
    expect(wrong.service.lastSucceeded, isFalse);
    expect(await wrong.service.checkIntervals(), 'intervals.icu lehnt den API-Key ab – bitte prüfen.');
    expect(wrong.service.lastSucceeded, isFalse);
    expect(settings.seasonPlan.intervals, isEmpty);
  });

  test('Nur im Modus Saisonplan', () async {
    settings.profile = UserProfile(mode: ProfileMode.personal, onboardingDone: true);
    final (:service, :garmin, :intervals) = make();
    expect(await service.run(schedule: _schedule, activities: const [], gymDays: const {}), isNull);
    expect(garmin, isEmpty);
    expect(intervals.requests, isEmpty);
  });

  test('Key speichern und Verbindung prüfen', () async {
    final (:service, garmin: _, :intervals) = make(intervalsKey: null);
    expect(service.hasIntervalsKey, isFalse);
    await service.setIntervalsKey('  neu  ');
    expect(service.hasIntervalsKey, isTrue);
    expect(await service.checkIntervals(), 'Verbunden als Alex.');
    expect(service.lastSucceeded, isTrue);
    expect(intervals.requests.single.url.path, '/api/v1/athlete/0');
  });
}
