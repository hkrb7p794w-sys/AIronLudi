import 'dart:convert';

import 'package:aironludi/data/db/database.dart';
import 'package:aironludi/data/repositories/gym_repository.dart';
import 'package:aironludi/data/repositories/meal_repository.dart';
import 'package:aironludi/data/repositories/metrics_repository.dart';
import 'package:aironludi/data/secure/secret_store.dart';
import 'package:aironludi/data/settings/coach_settings.dart';
import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/services/account/account_service.dart';
import 'package:aironludi/services/ai/ai_client.dart';
import 'package:aironludi/services/http/http_transport.dart';
import 'package:aironludi/services/social/game_service.dart';
import 'package:aironludi/services/social/social_service.dart';
import 'package:aironludi/services/social/trophy_service.dart';
import 'package:coach_core/coach_core.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late CoachDatabase db;
  late SettingsStore store;
  late ActivityRepository activities;
  late FakeHttpTransport transport;
  late Object? Function(HttpRequest request) handler;
  var demo = false;
  var id = 0;

  TrophyService service() {
    final ai = AIClient(
      secrets: Secrets.memory({SecretKey.accountSession: 's1.x'}),
      settings: store,
      transport: transport,
    );
    final account = AccountService(ai: ai, settings: store, device: 'Test');
    final social = SocialService(ai: ai, account: account, sharedPosts: SharedPostStore(store));
    final game = GameService(ai: ai, account: account);
    return TrophyService(
      store: store,
      settings: CoachSettings(store),
      ai: ai,
      account: account,
      social: () => social,
      game: () => game,
      activities: activities,
      gym: GymRepository(db),
      meals: MealRepository(db),
      motivation: (days) => MotivationSummary.compute(
        schedule: (_) => WeekSchedule(),
        trainingDays: days,
        today: CalendarDay.tryParse('2026-12-20')!,
      ),
      isDemo: () => demo,
      clock: () => DateTime(2026, 12, 20, 12),
    );
  }

  Future<void> run(String day, double km) => activities.upsert(
    GarminActivity(++id)
      ..typeKey = 'running'
      ..startLocal = '$day 08:00:00'
      ..durationSeconds = 3600
      ..distanceMeters = km * 1000,
  );

  Iterable<HttpRequest> sent(String method) => transport.requests.where((request) => request.method == method);

  setUp(() async {
    demo = false;
    db = CoachDatabase(NativeDatabase.memory());
    store = await SettingsStore.open(db);
    activities = ActivityRepository(db);
    handler = (request) => <String, Object?>{};
    transport = FakeHttpTransport((request) => HttpResponse(200, utf8.encode(jsonEncode(handler(request)))));
    await store.setString(SettingsKeys.workerURL, 'https://w.example');
    await store.setJson(SettingsKeys.accountProfile, {
      'id': 'a',
      'username': 'ich',
      'displayName': 'Ich',
      'isAdmin': false,
    });
  });

  tearDown(() async {
    await store.close();
    await db.close();
  });

  test('erster Durchlauf wertet den Verlauf aus, danach nur Neues; gemeldet wird nur bei Änderung', () async {
    await run('2026-05-01', 5);
    final trophies = service();
    await trophies.refresh();
    final first = trophies.news!;
    expect(first.first, isTrue);
    expect(first.trophies.map((trophy) => trophy.id), containsAll(['run.count.1', 'run.longest.5', 'workout.1']));
    expect(sent('PUT'), hasLength(1));
    expect(service().news?.trophies, first.trophies, reason: 'ungesehen: bleibt nach einem Neustart');
    trophies.clearNews();
    await trophies.refresh();
    expect(trophies.news, isNull);
    expect(sent('PUT'), hasLength(1));

    await run('2026-12-19', 21.2);
    await trophies.refresh();
    final news = trophies.news!;
    expect(news.first, isFalse);
    expect(news.trophies.map((trophy) => trophy.id), unorderedEquals(['run.longest.10', 'run.longest.21']));
    expect(sent('PUT'), hasLength(2));
  });

  test('Erreichtes übersteht Neustart und gelöschte Aktivität', () async {
    await run('2026-05-01', 5);
    final before = service();
    await before.refresh();
    before.clearNews();
    await activities.delete([id]);
    final again = service();
    await again.refresh();
    expect(again.collection.earned['run.longest.5'], CalendarDay.tryParse('2026-05-01'));
    expect(again.news, isNull);
  });

  test('neues Gerät: Trophäen vom Worker kommen zurück, ohne Hinweis', () async {
    handler = (request) => {
      'items': {'run.longest.42': '2025-04-01'},
    };
    final trophies = service();
    await trophies.refresh();
    expect(trophies.collection.earned.keys, contains('run.longest.42'));
    expect(trophies.news, isNull);
    expect(store.json(SettingsKeys.trophies), {'run.longest.42': '2025-04-01'});
  });

  test('verbergen entfernt den Stand vom Worker, wieder zeigen meldet ihn neu', () async {
    await run('2026-05-01', 5);
    final trophies = service();
    await trophies.refresh();
    await trophies.setVisible(false);
    expect(sent('DELETE'), hasLength(1));
    await trophies.refresh();
    expect(sent('PUT'), hasLength(1));
    expect(sent('DELETE'), hasLength(1));
    await trophies.setVisible(true);
    expect(sent('PUT'), hasLength(2));
  });

  test('ohne Netz bleibt alles auf dem Gerät und wird später nachgemeldet', () async {
    await run('2026-05-01', 5);
    var offline = true;
    transport = FakeHttpTransport(
      (request) => offline ? HttpResponse(503, const []) : HttpResponse(200, utf8.encode('{}')),
    );
    final trophies = service();
    await trophies.refresh();
    expect(trophies.collection.points, greaterThan(0));
    expect(store.string(SettingsKeys.trophiesPublished), isNull);
    offline = false;
    await trophies.refresh();
    expect(store.string(SettingsKeys.trophiesPublished), isNotNull);
  });

  test('Demo rechnet, speichert und meldet aber nichts', () async {
    demo = true;
    await run('2026-05-01', 5);
    final trophies = service();
    await trophies.refresh();
    expect(trophies.collection.points, greaterThan(0));
    expect(trophies.news, isNull);
    expect(store.json(SettingsKeys.trophies), isNull);
    expect(transport.requests, isEmpty);
  });

  test('Freunde laden, sich selbst nicht zeigen; Fehler bleibt sichtbar', () async {
    handler = (request) => {
      'people': [
        {'username': 'ich', 'displayName': 'Ich', 'me': true, 'items': <String, String>{}},
        {
          'username': 'lena',
          'displayName': 'Lena',
          'me': false,
          'items': {'run.longest.42': '2025-04-01', 'run.count.1': '2024-04-01'},
        },
      ],
    };
    final trophies = service();
    await trophies.loadFriends();
    expect(trophies.friends.single.collection.points, 60);
    expect(trophies.friend('lena')?.displayName, 'Lena');
    handler = (request) => <String, Object?>{};
    await trophies.loadFriends();
    expect(trophies.lastError, isNotNull);
    expect(trophies.friends, hasLength(1));
  });

  test('Trophäen stehen in der Sicherung, der gemeldete Stand nicht', () {
    expect(AppBackup.isBackedUp(SettingsKeys.trophies), isTrue);
    expect(AppBackup.isBackedUp(SettingsKeys.trophyWins), isTrue);
    expect(AppBackup.isBackedUp(SettingsKeys.trophiesHidden), isTrue);
    expect(AppBackup.isBackedUp(SettingsKeys.trophiesPublished), isFalse);
  });
}
