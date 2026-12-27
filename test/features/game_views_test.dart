// Spiel: Fortschritt auf Heute, Wettkampf mit Stand, Rangliste ohne Freunde, Trophäen, neue Challenge.
import 'dart:async';
import 'dart:convert';

import 'package:aironludi/app/day_change.dart';
import 'package:aironludi/app/training_data_reload.dart';
import 'package:aironludi/data/repositories/meal_repository.dart';
import 'package:aironludi/data/secure/secret_store.dart';
import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/game/game_views.dart';
import 'package:aironludi/features/game/trophy_views.dart';
import 'package:aironludi/features/motivation/motivation_views.dart';
import 'package:aironludi/features/social/social_views.dart';
import 'package:aironludi/services/http/http_transport.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/services/social/game_service.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../app_test.dart' show app;

Future<ProviderContainer> _start(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1170, 3600);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(await tester.runAsync(() => app(onboarded: true)) as Widget);
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
  await tester.pumpAndSettle();
  return ProviderScope.containerOf(tester.element(find.byType(LiquidTabBar)));
}

const _today = CalendarDay(2026, 12, 23);

final class _FixedDay extends CurrentDay {
  @override
  CalendarDay build() => _today;

  @override
  void check() {}
}

final class _Worker {
  final gates = <String, Completer<void>>{};

  late final transport = FakeHttpTransport((request) async {
    final call = '${request.method} ${request.url.path}';
    await gates[call]?.future;
    final (status, body) = switch (call) {
      'GET /v1/game/leaderboard' => (200, {'entries': <Object?>[]}),
      'GET /v1/game/challenges' => (
        200,
        {
          'challenges': [
            {
              'id': 'c1',
              'title': 'Duell',
              'metric': 'meals',
              'metricTitle': 'Tage',
              'max': 7,
              'week': PlanAdjustments.monday(_today).iso,
              'finished': false,
              'status': 'joined',
              'mineCreated': false,
              'members': <Object?>[],
            },
          ],
        },
      ),
      'GET /v1/social/friends' => (
        200,
        {
          'friends': [
            {'username': 'mia', 'displayName': 'Mia'},
          ],
          'incoming': <Object?>[],
          'outgoing': <Object?>[],
        },
      ),
      _ when request.method == 'PUT' => (200, <String, Object?>{}),
      _ => (503, {'error': 'Server nicht erreichbar.'}),
    };
    return HttpResponse(status, utf8.encode(jsonEncode(body)));
  });

  List<String> get gameCalls => [
    for (final request in transport.requests)
      if (request.url.path.startsWith('/v1/game/') && !request.url.path.endsWith('trophies'))
        '${request.method} ${request.url.path}',
  ];

  List<String> get reports => [
    for (final request in transport.requests)
      if (request.method == 'PUT' && (request.url.path.endsWith('score') || request.url.path.endsWith('progress')))
        '${request.url.path.split('/').last} ${_shown(jsonDecode(utf8.decode(request.body!)) as Map)}',
  ];

  static Object? _shown(Map<Object?, Object?> body) => body['value'] ?? body['dayStreak'];
}

final class _FailingSecretStore implements SecretStore {
  final gate = Completer<void>();
  bool written = false;

  @override
  Future<String?> read(SecretKey key) async => null;

  @override
  Future<void> write(SecretKey key, String? value) async {
    written = true;
    await gate.future;
    throw StateError('Schlüsselbund gesperrt');
  }
}

Future<void> _settle(WidgetTester tester) async {
  for (var round = 0; round < 3; round++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pumpAndSettle();
  }
}

Future<ProviderContainer> _startWithWorker(
  WidgetTester tester,
  _Worker worker, {
  bool signedIn = true,
  bool demo = false,
  Secrets? secrets,
}) async {
  tester.view.physicalSize = const Size(1170, 3600);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final root = await tester.runAsync(() async {
    final root = await app(
      onboarded: true,
      overrides: [
        secretsProvider.overrideWithValue(
          secrets ?? Secrets.memory({if (signedIn) SecretKey.accountSession: 's1.lena'}),
        ),
        workerTransportProvider.overrideWithValue(worker.transport),
        currentDayProvider.overrideWith(_FixedDay.new),
      ],
    ) as UncontrolledProviderScope;
    final settings = root.container.read(settingsStoreProvider);
    await settings.setString(SettingsKeys.workerURL, 'https://worker.test');
    if (demo) await settings.setBool(SettingsKeys.demo, true);
    if (signedIn) {
      await settings.setJson(SettingsKeys.accountProfile, {
        'id': 'a-lena',
        'username': 'lena',
        'displayName': 'Lena',
        'isAdmin': false,
      });
    }
    root.container.invalidate(accountServiceProvider);
    return root;
  });
  await tester.pumpWidget(root!);
  await _settle(tester);
  return root.container;
}

Future<void> _logMeal(WidgetTester tester, ProviderContainer container, {CalendarDay day = _today}) async {
  await tester.runAsync(
    () => container
        .read(mealRepositoryProvider)
        .save(
          StoredMeal(
            day: day,
            createdAt: DateTime(2026, 12, 23, 12),
            category: MealCategory.lunch,
            title: 'Suppe',
            items: [],
          ),
        ),
  );
  await _settle(tester);
}

Future<void> _openTab(WidgetTester tester, String label) async {
  await tester.tap(find.descendant(of: find.byType(LiquidTabBar), matching: find.text(label)));
  await _settle(tester);
}

void _push(WidgetTester tester, Widget screen) => unawaited(
  Navigator.of(tester.element(find.byType(LiquidTabBar))).push(MaterialPageRoute<void>(builder: (_) => screen)),
);

void main() {
  testWidgets('Heute im Standard-Dashboard meldet Punkte und Challenge, unverändert nur einmal', (tester) async {
    final worker = _Worker();
    final container = await _startWithWorker(tester, worker);
    expect(container.read(coachSettingsProvider).todayDashboard.shows(TodayModule.motivation), isFalse);
    expect(worker.reports, ['score 0', 'progress 0']);
    await _openTab(tester, 'Ernährung');
    await _openTab(tester, 'Heute');
    expect(worker.reports, hasLength(2));
    await _openTab(tester, 'Ernährung');
    await _logMeal(tester, container);
    expect(worker.reports, hasLength(2));
    await _openTab(tester, 'Heute');
    expect(worker.reports.skip(2), ['score 1', 'progress 1']);
  });

  testWidgets('Wettkampf meldet beim Öffnen', (tester) async {
    final worker = _Worker();
    final container = await _startWithWorker(tester, worker);
    await _openTab(tester, 'Ernährung');
    await _logMeal(tester, container);
    expect(worker.reports, hasLength(2));
    _push(tester, const Scaffold(body: GameScreen()));
    await _settle(tester);
    expect(worker.reports.skip(2), ['score 1', 'progress 1']);
    expect(worker.gameCalls.skip(3), [
      'PUT /v1/game/score',
      'PUT /v1/game/challenges/c1/progress',
      'GET /v1/game/leaderboard',
      'GET /v1/game/challenges',
    ]);
  });

  testWidgets('Änderungen am selben Konto lösen keine zweite Meldung aus', (tester) async {
    final worker = _Worker();
    final container = await _startWithWorker(tester, worker);
    final game = container.read(gameServiceProvider);
    container.read(accountServiceProvider).notifyListeners();
    await _settle(tester);
    expect(container.read(gameServiceProvider), same(game));
    await _openTab(tester, 'Ernährung');
    await _openTab(tester, 'Heute');
    expect(worker.reports, hasLength(2));
  });

  testWidgets('ohne Konto wird kein Stand berechnet und nichts gemeldet', (tester) async {
    final worker = _Worker();
    final container = await _startWithWorker(tester, worker, signedIn: false);
    expect(container.read(gameServiceProvider).snapshot, isNull);
    expect(worker.transport.requests.where((request) => request.url.path.startsWith('/v1/game/')), isEmpty);
  });

  testWidgets('Neue Challenge: Fehler nach dem Schließen stört nicht', (tester) async {
    final worker = _Worker();
    await _startWithWorker(tester, worker);
    _push(tester, const NewChallengeScreen());
    await _settle(tester);
    await tester.tap(find.text('Mia'));
    await tester.pumpAndSettle();
    final gate = worker.gates['POST /v1/game/challenges'] = Completer<void>();
    await tester.tap(find.text('Challenge starten'));
    await tester.pump();
    Navigator.of(tester.element(find.byType(NewChallengeScreen))).pop();
    await tester.pumpAndSettle();
    gate.complete();
    await _settle(tester);
    expect(worker.transport.requests.map((request) => request.method), contains('POST'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Rangliste beitreten: Fehler nach dem Schließen stört nicht', (tester) async {
    final store = _FailingSecretStore();
    final secrets = await tester.runAsync(() => Secrets.load(store));
    await _startWithWorker(tester, _Worker(), signedIn: false, secrets: secrets);
    final invite = LeagueInvite.fromUri(
      Uri.parse('coach://join?worker=https%3A%2F%2Fliga.test&league=${LeagueCode.generate()}&token=abc'),
    )!;
    _push(tester, JoinLeagueScreen(invite: invite));
    await _settle(tester);
    await tester.enterText(find.byType(TextField), 'Lena');
    await tester.pump();
    await tester.tap(find.text('Beitreten'));
    await _settle(tester);
    expect(store.written, isTrue);
    Navigator.of(tester.element(find.byType(JoinLeagueScreen))).pop();
    await _settle(tester);
    store.gate.complete();
    await _settle(tester);
    expect(find.byType(JoinLeagueScreen), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Kaltstart auf Heute: genau drei Anfragen ans Spiel', (tester) async {
    final worker = _Worker();
    await _startWithWorker(tester, worker);
    expect(worker.gameCalls, ['GET /v1/game/challenges', 'PUT /v1/game/score', 'PUT /v1/game/challenges/c1/progress']);
  });

  testWidgets('Demo-Daten gehen nicht an die Rangliste', (tester) async {
    final worker = _Worker();
    final container = await _startWithWorker(tester, worker, demo: true);
    expect(container.read(gameServiceProvider).snapshot, isNotNull);
    expect(worker.reports, isEmpty);
  });

  testWidgets('Mahlzeiten auf Heute melden den Stand gebündelt neu', (tester) async {
    final worker = _Worker();
    final container = await _startWithWorker(tester, worker);
    await _logMeal(tester, container, day: _today.adding(-1));
    await _logMeal(tester, container);
    expect(worker.reports, hasLength(2));
    await tester.pump(TrainingDataReload.settle);
    await _settle(tester);
    expect(worker.reports.skip(2), ['score 2', 'progress 2']);
  });

  testWidgets('Heute: Fortschritt mit Serie und Stufe', (tester) async {
    final container = await _start(tester);
    container.read(coachSettingsProvider).todayDashboard = TodayDashboard()..set(TodayModule.motivation, visible: true);
    await tester.pumpAndSettle();
    final section = find.text('FORTSCHRITT');
    await tester.scrollUntilVisible(section, 300, scrollable: find.byType(Scrollable).first);
    expect(find.textContaining('Tage in Folge'), findsOneWidget);
    expect(find.textContaining('Stufe'), findsWidgets);
  });

  testWidgets('Wettkampf: Stand, Rangliste, Trophäen, Challenge erst mit Freunden', (tester) async {
    final container = await _start(tester);
    final game = container.read(gameServiceProvider);
    final summary = container.read(appModelProvider).motivation({CalendarDay.today()});
    game.snapshot = GameSnapshot(
      streak: DailyStreak.compute(activeDays: {CalendarDay.today()}, today: CalendarDay.today()),
      summary: summary,
    );
    unawaited(
      Navigator.of(tester.element(find.byType(LiquidTabBar)))
          .push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: GameScreen()))),
    );
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pumpAndSettle();
    expect(find.text('Tage in Folge'), findsOneWidget);
    expect(find.text('Füge Freunde hinzu, um euch in der Rangliste zu vergleichen.'), findsOneWidget);
    expect(find.text('Challenges gibt es mit Freunden – füge zuerst jemanden hinzu.'), findsOneWidget);
    expect(tester.widget<ListTile>(find.widgetWithText(ListTile, 'Neue Challenge')).enabled, isFalse);
    await tester.scrollUntilVisible(find.byType(TrophyBoardSection), 300, scrollable: find.byType(Scrollable).first);
    expect(find.text('TROPHÄEN'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Freunde ohne Konto auch auf der Seite Wettkampf: Hinweis', (tester) async {
    await _start(tester);
    unawaited(
      Navigator.of(tester.element(find.byType(LiquidTabBar)))
          .push(MaterialPageRoute<void>(builder: (_) => const FriendsScreen(initialPage: FriendsPage.game))),
    );
    await tester.pumpAndSettle();
    expect(find.text('Freunde brauchen ein Konto'), findsOneWidget);
  });
}
