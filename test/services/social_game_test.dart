// Social- und Spiel-Dienst gegen einen nachgebildeten Worker.
import 'dart:async';
import 'dart:convert';

import 'package:aironludi/data/db/database.dart';
import 'package:aironludi/data/secure/secret_store.dart';
import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/services/account/account_service.dart';
import 'package:aironludi/services/ai/ai_client.dart';
import 'package:aironludi/services/http/http_transport.dart';
import 'package:aironludi/services/social/game_service.dart';
import 'package:aironludi/services/social/game_stand_source.dart';
import 'package:aironludi/services/social/social_service.dart';
import 'package:coach_core/coach_core.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, Object?> post(String id, {String? myReaction, int reactions = 0}) => {
  'id': id,
  'kind': 'workout',
  'createdAt': '2026-11-1${id.length}T08:00:00.000Z',
  'author': {'username': 'lena', 'displayName': 'Lena'},
  'mine': false,
  'payload': {'sport': 'run', 'title': 'Lauf'},
  'reactions': reactions,
  'myReaction': myReaction,
  'topReactions': '',
  'comments': 0,
};

void main() {
  late CoachDatabase db;
  late SettingsStore settings;
  late (int, Object?) Function(HttpRequest request) handler;
  late FakeHttpTransport transport;
  late AccountService account;
  late AIClient ai;

  setUp(() async {
    db = CoachDatabase(NativeDatabase.memory());
    settings = await SettingsStore.open(db);
    handler = (_) => (200, <String, Object?>{});
    transport = FakeHttpTransport((request) {
      final (status, body) = handler(request);
      return HttpResponse(status, utf8.encode(jsonEncode(body)));
    });
    ai = AIClient(
      secrets: Secrets.memory({SecretKey.accountSession: 's1.x'}),
      settings: settings,
      transport: transport,
    );
    await settings.setString(SettingsKeys.workerURL, 'https://w.example');
    await settings.setJson(SettingsKeys.accountProfile, {
      'id': 'a',
      'username': 'ich',
      'displayName': 'Ich',
      'isAdmin': false,
    });
    account = AccountService(ai: ai, settings: settings, device: 'Test');
  });

  tearDown(() async {
    await settings.close();
    await db.close();
  });

  test('Reaktion sofort sichtbar, bei Fehler zurückgenommen', () async {
    final social = SocialService(ai: ai, account: account, sharedPosts: SharedPostStore(settings));
    handler = (request) => switch (request.url.path) {
      '/v1/social/friends' => (200, {'friends': <Object?>[], 'incoming': <Object?>[], 'outgoing': <Object?>[]}),
      '/v1/social/feed' => (
        200,
        {
          'posts': [post('p1')],
        },
      ),
      _ => (500, {'error': 'kaputt'}),
    };
    await social.refresh();
    expect(social.feed.single.id, 'p1');
    expect(social.hasMore, isFalse);
    await social.react(social.feed.single, SocialReaction.values.first);
    expect(social.feed.single.reactions, 0);
    expect(social.feed.single.myReaction, isNull);
    expect(social.lastError, isNotNull);

    handler = (_) => (200, <String, Object?>{});
    await social.react(social.feed.single, SocialReaction.values.first);
    expect(social.feed.single.reactions, 1);
    expect(social.feed.single.myReaction, SocialReaction.values.first.rawValue);
    expect(transport.requests.last.method, 'PUT');
  });

  test('Beitrag teilen merkt das eigene Training', () async {
    final store = SharedPostStore(settings);
    final social = SocialService(ai: ai, account: account, sharedPosts: store);
    handler = (_) => (200, {'post': post('neu')});
    final created = await social.shareWorkout(
      WorkoutShare(sport: 'run', title: 'Lauf'),
      localKeys: ['activity:7'],
    );
    expect(created.id, 'neu');
    expect(social.feed.first.id, 'neu');
    expect(store.load(), {'activity:7': 'neu'});
  });

  test('Alle Werte: einmal vom Worker, danach aus dem Speicher; ohne Werte kein Abruf', () async {
    final social = SocialService(ai: ai, account: account, sharedPosts: SharedPostStore(settings), settings: settings);
    expect(social.sharesDetails, isTrue);
    await social.setSharesDetails(false);
    expect(social.sharesDetails, isFalse);
    expect(settings.boolValue(SettingsKeys.socialShareSummaryOnly), isTrue);
    await social.setSharesDetails(true);

    var calls = 0;
    handler = (request) {
      calls += 1;
      expect(request.url.path, '/v1/social/posts/p1/detail');
      return (
        200,
        {
          'detail': {
            'activity': {'id': 3, 'typeKey': 'cycling', 'averageHeartRate': 141, 'calories': 720},
          },
        },
      );
    };
    final withDetail = SocialPost.fromJson({...post('p1'), 'hasDetail': true})!;
    final detail = await social.detail(withDetail);
    expect(detail!.activity!.averageHeartRate, 141);
    expect((await social.detail(withDetail))!.activity!.calories, 720);
    expect(calls, 1);

    expect(await social.detail(SocialPost.fromJson(post('p2'))!), isNull);
    expect(calls, 1);

    handler = (_) => (200, {'detail': null});
    expect(await social.detail(SocialPost.fromJson({...post('p3'), 'hasDetail': true})!), isNull);
  });

  test('Spielstand wird nur bei Änderung gemeldet', () async {
    final game = GameService(ai: ai, account: account);
    handler = (request) => switch (request.url.path) {
      '/v1/game/leaderboard' => (200, {'entries': <Object?>[]}),
      '/v1/game/challenges' => (200, {'challenges': <Object?>[]}),
      _ => (200, <String, Object?>{}),
    };
    const today = CalendarDay(2026, 11, 13);
    final week = WeekAdherence(monday: PlanAdjustments.monday(today), days: const []);
    final summary = MotivationSummary(week: week, weekPoints: 10, totalPoints: 40, streak: 1, level: 2);
    const streak = DailyStreak(current: 3, best: 5, jokerDays: [], activeToday: true);
    final inputs = GameInputs(today: today, minutesByDay: const {}, mealDays: const {}, adherence: week);
    await game.report(summary: summary, streak: streak, inputs: inputs);
    final score = transport.requests.firstWhere((request) => request.url.path == '/v1/game/score');
    expect(jsonDecode(utf8.decode(score.body!)), containsPair('dayStreak', 3));
    final count = transport.requests.length;
    await game.report(summary: summary, streak: streak, inputs: inputs);
    expect(transport.requests, hasLength(count));
    expect(game.lastError, isNull);
  });

  group('Stand melden', () {
    const today = CalendarDay(2026, 12, 23);
    final monday = PlanAdjustments.monday(today);
    late Map<CalendarDay, int> minutes;
    late List<Map<String, Object?>> challenges;

    Map<String, Object?> challenge(String id, {String status = 'joined'}) => {
      'id': id,
      'title': 'Duell',
      'metric': 'minutes',
      'metricTitle': 'Minuten',
      'max': 630,
      'week': monday.iso,
      'finished': false,
      'status': status,
      'mineCreated': false,
      'members': <Object?>[],
    };

    var reads = 0;

    GameService service({bool Function()? isDemo}) {
      final week = WeekAdherence(monday: monday, days: const []);
      return GameService(
        ai: ai,
        account: account,
        isDemo: isDemo,
        readStand: () async {
          reads += 1;
          return (
            snapshot: GameSnapshot(
              streak: const DailyStreak(current: 3, best: 5, jokerDays: [], activeToday: true),
              summary: MotivationSummary(week: week, weekPoints: 10, totalPoints: 40, streak: 1, level: 2),
            ),
            inputs: GameInputs(today: today, minutesByDay: minutes, mealDays: const {}, adherence: week),
          );
        },
      );
    }

    List<String> puts() => [
      for (final request in transport.requests)
        if (request.method == 'PUT')
          request.url.path.endsWith('progress')
              ? '${request.url.path.split('/')[4]} ${utf8.decode(request.body!)}'
              : request.url.path.split('/').last,
    ];

    setUp(() {
      reads = 0;
      minutes = {today: 45};
      challenges = [challenge('c1')];
      handler = (request) => switch ((request.method, request.url.path)) {
        (_, '/v1/game/leaderboard') => (200, {'entries': <Object?>[]}),
        ('GET', '/v1/game/challenges') => (200, {'challenges': challenges}),
        ('POST', '/v1/game/challenges') => (201, {'challenge': challenge('neu')}),
        _ => (200, <String, Object?>{}),
      };
    });

    test('lädt Challenges vor dem ersten Melden; unverändert folgt keine Anfrage', () async {
      final game = service();
      await game.update();
      expect(puts(), ['score', 'c1 {"value":45}']);
      final count = transport.requests.length;
      await game.update();
      expect(transport.requests, hasLength(count));
    });

    test('neue Trainingsminuten melden nur die Challenge neu', () async {
      final game = service();
      await game.update();
      minutes = {today: 60};
      await game.update();
      expect(puts(), ['score', 'c1 {"value":45}', 'c1 {"value":60}']);
    });

    test('Mitmachen meldet den Stand der Challenge', () async {
      challenges = [challenge('c1', status: 'invited')];
      final game = service();
      await game.update();
      expect(puts(), ['score']);
      challenges = [challenge('c1')];
      await game.join(game.invitations.single);
      expect(puts(), ['score', 'c1 {"value":45}']);
      expect(transport.requests.last.method, 'GET');
    });

    test('neue Challenge wird gemeldet', () async {
      challenges = [];
      final game = service();
      await game.update();
      await game.create(metric: ChallengeMetric.minutes, week: monday, title: 'Duell', invite: ['mia']);
      await game.update();
      expect(puts(), ['score', 'neu {"value":45}']);
    });

    test('nach einem Fehler meldet der nächste Durchgang mit frischen Challenges', () async {
      final working = handler;
      handler = (request) => request.url.path.endsWith('progress') ? (404, {'error': 'weg'}) : working(request);
      final game = service();
      await game.update();
      expect(game.lastError, isNotNull);
      handler = working;
      challenges = [challenge('c2')];
      await game.update();
      expect(puts(), ['score', 'c1 {"value":45}', 'c2 {"value":45}']);
      expect(game.lastError, isNull);
    });

    test('Demo-Daten zeigen den Stand, gehen aber nicht an Freunde', () async {
      final game = service(isDemo: () => true);
      await game.update();
      expect(game.snapshot, isNotNull);
      expect(transport.requests, isEmpty);
    });

    test('ohne Konto weder Anfrage noch Blick in die Datenbank', () async {
      account.account = null;
      await service().update();
      expect(reads, 0);
      expect(transport.requests, isEmpty);
    });

    for (final (name, leave) in <(String, void Function(GameService))>[
      ('verworfener Benutzer', (game) => game.dispose()),
      (
        'anderes Konto',
        (_) => account.account = const Account(id: 'b', username: 'neu', displayName: 'Neu', isAdmin: false),
      ),
    ]) {
      test('Wechsel mitten im Melden: nichts mehr für $name', () async {
        final gate = Completer<void>();
        final requests = <String>[];
        final slow = AIClient(
          secrets: Secrets.memory({SecretKey.accountSession: 's1.x'}),
          settings: settings,
          transport: FakeHttpTransport((request) async {
            requests.add('${request.method} ${request.url.path}');
            await gate.future;
            final (status, body) = handler(request);
            return HttpResponse(status, utf8.encode(jsonEncode(body)));
          }),
        );
        ai = slow;
        final game = service();
        final running = game.update();
        while (requests.isEmpty) {
          await Future<void>.delayed(Duration.zero);
        }
        leave(game);
        gate.complete();
        await running;
        expect(requests, ['GET /v1/game/challenges']);
      });
    }
  });

  test('Trainingsminuten: Kraft mit Uhr zählt nicht doppelt', () {
    const day = CalendarDay(2026, 12, 23);
    final start = DateTime(2026, 12, 23, 18);
    final session = GymSession(
      workoutKey: null,
      title: 'Push',
      start: start,
      end: start.add(const Duration(minutes: 50)),
      exercises: [],
    );
    GarminActivity activity(String type) => GarminActivity(1)
      ..typeKey = type
      ..startLocal = '2026-12-23 07:00:00'
      ..durationSeconds = 1800;
    final since = day.adding(-14);
    expect(GameStandSource.minutesByDay([activity('running')], [session], since: since), {day: 80});
    expect(GameStandSource.minutesByDay([activity('strength_training')], [session], since: since), {day: 30});
    expect(GameStandSource.minutesByDay([activity('running')], [session], since: day.adding(1)), isEmpty);
  });
}
