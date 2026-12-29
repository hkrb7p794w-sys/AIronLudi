// Freunde: ohne Konto Hinweis, Beitrag mit Inhalt und Reaktionen, Teilen ohne Konto, automatisches Teilen.
import 'dart:async';
import 'dart:convert';

import 'package:aironludi/data/secure/secret_store.dart';
import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/game/game_views.dart';
import 'package:aironludi/features/social/social_views.dart';
import 'package:aironludi/services/http/http_transport.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/services/social/social_auto_share.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:aironludi/ui/state_views.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../app_test.dart' show app;

Future<ProviderContainer> _open(WidgetTester tester, Widget screen) async {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(await tester.runAsync(() => app(onboarded: true)) as Widget);
  await tester.pumpAndSettle();
  final container = ProviderScope.containerOf(tester.element(find.byType(LiquidTabBar)));
  unawaited(
    Navigator.of(tester.element(find.byType(LiquidTabBar))).push(MaterialPageRoute<void>(builder: (_) => screen)),
  );
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
  await tester.pumpAndSettle();
  return container;
}

SocialPost _post({bool mine = false, String kind = 'workout', String id = 'p1'}) => SocialPost.fromJson({
  'id': id,
  'kind': kind,
  'createdAt': DateTime.now().toUtc().subtract(const Duration(hours: 2)).toIso8601String(),
  'author': {'username': 'anna', 'displayName': 'Anna'},
  'mine': mine,
  'payload': {
    'sport': 'strength',
    'title': 'Push-Tag',
    'durationMin': 55,
    'sets': 18,
    'exercises': ['Bankdrücken', 'Schulterdrücken'],
    'records': ['Bankdrücken 80 kg × 5'],
    'note': 'Endlich wieder stark!',
  },
  'reactions': 3,
  'myReaction': '🔥',
  'topReactions': '🔥👏',
  'comments': 2,
})!;

const _mia = {'username': 'mia', 'displayName': 'Mia'};
const _tom = {'username': 'tom', 'displayName': 'Tom Lange'};

Map<String, Object?> _comment(String id, String username, String name, String text) => {
  'id': id,
  'text': text,
  'createdAt': '2026-12-01T10:00:00Z',
  'author': {'username': username, 'displayName': name},
  'canDelete': username == 'lena',
};

final class _Worker {
  final requests = <String>[];
  final failing = <String>{};
  final gates = <String, Completer<void>>{};
  List<Map<String, Object?>> incoming = [_tom];
  List<Map<String, Object?>> friends = [_mia];
  List<Map<String, Object?>> outgoing = [];
  List<SocialPost> feed = [_post(mine: true)];
  List<Map<String, Object?>> comments = [
    _comment('c1', 'tom', 'Tom Lange', 'Na, schon müde?'),
    _comment('c2', 'lena', 'Lena', 'Nein!'),
  ];
  final blocked = <String>{};
  int hits = 1;

  late final transport = FakeHttpTransport(_handle);

  HttpResponse _json(Object body, {int status = 200}) => HttpResponse(status, utf8.encode(jsonEncode(body)));

  Future<HttpResponse> _handle(HttpRequest request) async {
    final path = request.url.path;
    final call = '${request.method} $path';
    final query = request.url.queryParameters['q'];
    final key = query == null ? call : '$call?q=$query';
    requests.add(key);
    final response = _respond(request);
    await gates[key]?.future;
    return response;
  }

  HttpResponse _respond(HttpRequest request) {
    final path = request.url.path;
    final call = '${request.method} $path';
    final query = request.url.queryParameters['q'];
    if (failing.contains(call)) return _json({'error': 'Server nicht erreichbar.'}, status: 503);
    if (path.startsWith('/v1/social/blocks/')) {
      final username = path.split('/').last;
      if (request.method == 'POST') {
        blocked.add(username);
        incoming = [...incoming.where((person) => person['username'] != username)];
        friends = [...friends.where((person) => person['username'] != username)];
      } else {
        blocked.remove(username);
      }
      return _json({'relation': 'none'});
    }
    if (path.startsWith('/v1/social/people/')) {
      final username = path.split('/').last;
      final relation = blocked.contains(username)
          ? 'blocked'
          : friends.any((person) => person['username'] == username)
          ? 'friends'
          : 'none';
      return _json({'username': username, 'displayName': username, 'relation': relation, 'posts': <Object?>[]});
    }
    return switch (call) {
      'GET /v1/social/friends' => _json({'friends': friends, 'incoming': incoming, 'outgoing': outgoing}),
      'GET /v1/social/feed' => _json({
        'posts': [for (final post in feed) post.toJson()],
      }),
      'GET /v1/social/search' => _json({
        'people': [
          for (var i = 1; i < hits; i++) {'username': 'p$i', 'displayName': 'Person $i', 'relation': 'none'},
          {
            'username': '${query}x',
            'displayName': 'Treffer $query',
            'relation': blocked.contains('${query}x') ? 'blocked' : 'none',
          },
        ],
      }),
      'GET /v1/social/posts/p1/comments' => _json({'comments': comments}),
      'GET /v1/game/leaderboard' => _json({'entries': <Object?>[]}),
      'GET /v1/game/challenges' => _json({
        'challenges': [
          {
            'id': 'ch1',
            'title': 'Dezemberduell',
            'metric': 'minutes',
            'metricTitle': 'Minuten',
            'max': 600,
            'week': '2026-12-21',
            'finished': false,
            'status': 'joined',
            'mineCreated': false,
            'members': [
              for (final (username, name) in [('lena', 'Lena'), ('tom', 'Tom Lange')])
                {
                  'username': username,
                  'displayName': name,
                  'status': 'joined',
                  'progress': 120,
                  'me': username == 'lena',
                  'winner': false,
                },
            ],
          },
        ],
      }),
      _ when request.method == 'DELETE' => _json({'ok': true}),
      _ => _json({'error': 'Nicht gefunden'}, status: 404),
    };
  }
}

Future<void> _settle(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
  await tester.pumpAndSettle();
}

Future<ProviderContainer> _signedIn(WidgetTester tester, _Worker worker, Widget screen) async {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final root = await tester.runAsync(
    () => app(
      onboarded: true,
      overrides: [
        secretsProvider.overrideWithValue(Secrets.memory({SecretKey.accountSession: 's1.lena'})),
        workerTransportProvider.overrideWithValue(worker.transport),
      ],
    ),
  ) as UncontrolledProviderScope;
  final container = root.container;
  final settings = container.read(settingsStoreProvider);
  settings.setString(SettingsKeys.workerURL, 'https://worker.test').ignore();
  settings.setJson(SettingsKeys.accountProfile, {
    'id': 'a-lena',
    'username': 'lena',
    'displayName': 'Lena',
    'isAdmin': false,
  }).ignore();
  container
    ..invalidate(accountServiceProvider)
    ..invalidate(socialServiceProvider)
    ..invalidate(gameServiceProvider);
  await tester.pumpWidget(root);
  await tester.pumpAndSettle();
  unawaited(
    Navigator.of(tester.element(find.byType(LiquidTabBar))).push(MaterialPageRoute<void>(builder: (_) => screen)),
  );
  await _settle(tester);
  return container;
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await _settle(tester);
}

Future<void> _block(WidgetTester tester) async {
  await _tap(tester, find.widgetWithText(ListTile, 'Sperren'));
  await _tap(tester, find.widgetWithText(TextButton, 'Sperren'));
}

Future<void> _search(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField), text);
  await tester.pump(const Duration(milliseconds: 350));
  await _settle(tester);
}

void main() {
  testWidgets('Anfrage: Person öffnen, sperren und melden; danach ist die Anfrage weg', (tester) async {
    final worker = _Worker();
    final container = await _signedIn(tester, worker, const FriendsScreen(initialPage: FriendsPage.friends));
    container.read(trophyServiceProvider).people = [
      TrophyPerson(username: 'tom', displayName: 'Tom Lange', me: false, collection: TrophyCollection({})),
    ];
    expect(find.text('Tippe auf eine Person, um sie zu sperren oder zu melden.'), findsOneWidget);
    await _tap(tester, find.text('Tom Lange'));
    expect(find.text('Person melden'), findsOneWidget);
    expect(find.text('Freundschaft beenden'), findsNothing);
    expect(find.text('TROPHÄEN'), findsNothing);
    expect(find.text('LETZTE BEITRÄGE'), findsNothing);
    await _block(tester);
    expect(worker.blocked, {'tom'});
    expect(find.byType(PersonScreen), findsNothing);
    expect(find.text('ANFRAGEN AN DICH'), findsNothing);
    expect(find.text('Tom Lange'), findsNothing);
  });

  testWidgets('Gesendete Anfrage: Person öffnen, Sperren und Melden sind erreichbar', (tester) async {
    final worker = _Worker()
      ..incoming = []
      ..outgoing = [_tom];
    await _signedIn(tester, worker, const FriendsScreen(initialPage: FriendsPage.friends));
    await _tap(tester, find.text('Tom Lange'));
    expect(find.byType(PersonScreen), findsOneWidget);
    expect(find.text('Sperren'), findsOneWidget);
    expect(find.text('Person melden'), findsOneWidget);
  });

  testWidgets('Sperren während des Ladens: die ältere Antwort bringt die Person nicht zurück', (tester) async {
    final worker = _Worker()..outgoing = [_tom];
    final container = await _signedIn(tester, worker, const SizedBox());
    final social = container.read(socialServiceProvider);
    Future<void> blockWhile(Future<void> Function() load, String call) async {
      await tester.runAsync(() async {
        final gate = worker.gates[call] = Completer<void>();
        final loading = load();
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await social.block('tom');
        await social.block('anna');
        gate.complete();
        await loading;
        worker.gates.remove(call);
      });
      expect(social.friends.incoming, isEmpty, reason: call);
      expect(social.friends.outgoing, isEmpty, reason: call);
      expect(social.feed, isEmpty, reason: call);
      await tester.runAsync(() async {
        await social.unblock('tom');
        await social.unblock('anna');
        worker
          ..incoming = [_tom]
          ..outgoing = [_tom];
        await social.refresh();
      });
    }

    await tester.runAsync(social.refresh);
    await blockWhile(social.refresh, 'GET /v1/social/friends');
    await blockWhile(social.refresh, 'GET /v1/social/feed');
    social.hasMore = true;
    await blockWhile(social.loadMore, 'GET /v1/social/feed');
  });

  testWidgets('Sperren fertig, während der Melde-Bogen offen ist: Bogen und Seite bleiben', (tester) async {
    final gate = Completer<void>();
    final worker = _Worker()..gates['POST /v1/social/blocks/mia'] = gate;
    await _signedIn(tester, worker, const PersonScreen(username: 'mia', displayName: 'Mia'));
    await _tap(tester, find.widgetWithText(ListTile, 'Sperren'));
    await tester.tap(find.widgetWithText(TextButton, 'Sperren'));
    await tester.pumpAndSettle();
    await _tap(tester, find.text('Person melden'));
    gate.complete();
    await _settle(tester);
    expect(find.byKey(const ValueKey('melden:spam')), findsOneWidget);
    expect(find.byType(PersonScreen, skipOffstage: false), findsOneWidget);
  });

  testWidgets('Entsperren in der Suche scheitert: „Erneut versuchen“ holt es nach', (tester) async {
    final worker = _Worker()
      ..blocked.add('nex')
      ..failing.add('DELETE /v1/social/blocks/nex');
    await _signedIn(tester, worker, const FriendsScreen(initialPage: FriendsPage.friends));
    await _search(tester, 'ne');
    await _tap(tester, find.widgetWithText(TextButton, 'Entsperren'));
    expect(find.text('Nicht entsperrt'), findsOneWidget);
    worker.failing.clear();
    await _tap(tester, find.text('Erneut versuchen'));
    expect(find.text('Nicht entsperrt'), findsNothing);
    expect(find.text('Hinzufügen'), findsOneWidget);
  });

  testWidgets('Fehler beim Löschen bleibt am Beitrag, auch wenn darüber ein neuer erscheint', (tester) async {
    final worker = _Worker()..failing.add('DELETE /v1/social/posts/p1');
    final container = await _signedIn(tester, worker, const FriendsScreen());
    await _tap(tester, find.byTooltip('Optionen'));
    await _tap(tester, find.text('Beitrag löschen'));
    await _tap(tester, find.widgetWithText(TextButton, 'Löschen'));
    worker.feed = [_post(mine: true, id: 'p2'), _post(mine: true)];
    await tester.runAsync(container.read(socialServiceProvider).refresh);
    await tester.pumpAndSettle();
    final owner = find.ancestor(
      of: find.text('Beitrag nicht gelöscht', skipOffstage: false),
      matching: find.byType(PostCard, skipOffstage: false),
    );
    expect(tester.widget<PostCard>(owner).post.id, 'p1');
  });

  testWidgets('Kommentare: Fehler beim Senden und Löschen steht auch bei langer Liste über dem Eingabefeld', (
    tester,
  ) async {
    final worker = _Worker()
      ..comments = [for (var i = 0; i < 9; i++) _comment('c$i', 'lena', 'Lena', 'Kommentar $i')]
      ..failing.addAll(['DELETE /v1/social/comments/c0', 'POST /v1/social/posts/p1/comments']);
    await _signedIn(tester, worker, CommentsScreen(post: _post()));
    tester.view.physicalSize = const Size(1080, 1920);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Löschen').first);
    await _settle(tester);
    final input = tester.getRect(find.byType(TextField));
    expect(find.text('Kommentar nicht gelöscht').hitTestable(), findsOneWidget);
    expect(tester.getRect(find.text('Kommentar nicht gelöscht')).bottom, lessThan(input.top));
    await tester.enterText(find.byType(TextField), 'Hallo');
    await tester.pump();
    await tester.tap(find.byTooltip('Senden'));
    await _settle(tester);
    expect(find.text('Kommentar nicht gesendet').hitTestable(), findsOneWidget);
    tester.view.viewInsets = const FakeViewPadding(bottom: 900);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    tester.view.resetViewInsets();
  });

  testWidgets('Annehmen, Ablehnen, Hinzufügen und Zurückziehen scheitern: „Erneut versuchen“', (tester) async {
    final worker = _Worker()
      ..outgoing = [_mia]
      ..friends = []
      ..failing.addAll([
        'POST /v1/social/friends/tom',
        'DELETE /v1/social/friends/tom',
        'DELETE /v1/social/friends/mia',
        'POST /v1/social/friends/nex',
      ]);
    await _signedIn(tester, worker, const FriendsScreen(initialPage: FriendsPage.friends));
    await _search(tester, 'ne');
    Future<void> failsAndRetries(Finder button, String title, String call) async {
      await _tap(tester, button);
      expect(find.text(title), findsOneWidget);
      final before = worker.requests.where((request) => request == call).length;
      await _tap(tester, find.text('Erneut versuchen'));
      expect(worker.requests.where((request) => request == call).length, before + 1);
    }

    await failsAndRetries(find.text('Hinzufügen'), 'Anfrage nicht gesendet', 'POST /v1/social/friends/nex');
    expect(
      tester.getTopLeft(find.text('Anfrage nicht gesendet')).dy,
      lessThan(tester.getTopLeft(find.text('Treffer ne')).dy),
    );
    await failsAndRetries(find.text('Annehmen'), 'Anfrage nicht angenommen', 'POST /v1/social/friends/tom');
    await failsAndRetries(find.byTooltip('Ablehnen'), 'Anfrage nicht abgelehnt', 'DELETE /v1/social/friends/tom');
    await failsAndRetries(find.text('Zurückziehen'), 'Anfrage nicht zurückgezogen', 'DELETE /v1/social/friends/mia');
    worker.failing.clear();
    await _tap(tester, find.text('Erneut versuchen'));
    expect(find.text('Anfrage nicht zurückgezogen'), findsNothing);
  });

  testWidgets('Suche: Scheitert der zehnte Treffer, steht der Fehler direkt über ihm und ist zu sehen', (tester) async {
    final worker = _Worker()
      ..hits = 10
      ..failing.add('POST /v1/social/friends/nex');
    await _signedIn(tester, worker, const FriendsScreen(initialPage: FriendsPage.friends));
    await _search(tester, 'ne');
    await _tap(tester, find.text('Hinzufügen').last);
    final failure = find.text('Anfrage nicht gesendet');
    expect(failure.hitTestable(), findsOneWidget);
    final top = tester.getTopLeft(failure).dy;
    expect(top, greaterThan(tester.getTopLeft(find.text('Person 9')).dy));
    expect(top, lessThan(tester.getTopLeft(find.text('Treffer ne')).dy));
  });

  testWidgets('Challenge ohne Freunde: Fußtext widerspricht der laufenden Challenge nicht', (tester) async {
    await _signedIn(tester, _Worker()..friends = [], const Scaffold(body: GameScreen()));
    await tester.scrollUntilVisible(find.text('Dezemberduell'), 200, scrollable: find.byType(Scrollable).last);
    expect(find.textContaining('Challenges gibt es mit Freunden'), findsNothing);
    expect(find.textContaining('Für eine neue Challenge'), findsOneWidget);
  });

  testWidgets('Suche: Treffer sperren, er bleibt und zeigt „Entsperren“', (tester) async {
    final worker = _Worker();
    await _signedIn(tester, worker, const FriendsScreen(initialPage: FriendsPage.friends));
    await _search(tester, 'ne');
    await _tap(tester, find.text('Treffer ne'));
    await _block(tester);
    expect(find.text('Treffer ne'), findsOneWidget);
    expect(find.widgetWithText(TextButton, 'Entsperren'), findsOneWidget);
    expect(find.text('Hinzufügen'), findsNothing);
    await _tap(tester, find.widgetWithText(TextButton, 'Entsperren'));
    expect(find.text('Hinzufügen'), findsOneWidget);
  });

  testWidgets('Kommentar: nur andere lassen sich öffnen; nach dem Sperren sind ihre Kommentare weg', (tester) async {
    final worker = _Worker();
    await _signedIn(tester, worker, CommentsScreen(post: _post()));
    await _tap(tester, find.text('Nein!'));
    expect(find.byType(PersonScreen), findsNothing);
    await _tap(tester, find.text('Na, schon müde?'));
    expect(find.byType(PersonScreen), findsOneWidget);
    await _block(tester);
    expect(find.text('Na, schon müde?'), findsNothing);
    expect(find.text('Nein!'), findsOneWidget);
  });

  testWidgets('Challenge: Teilnehmer öffnen, man selbst nicht', (tester) async {
    await _signedIn(tester, _Worker(), const Scaffold(body: GameScreen()));
    await tester.scrollUntilVisible(find.text('Dezemberduell'), 200, scrollable: find.byType(Scrollable).last);
    expect(find.byKey(const ValueKey('challenge:ch1:lena')), findsNothing);
    await _tap(tester, find.byKey(const ValueKey('challenge:ch1:tom')));
    expect(find.byType(PersonScreen), findsOneWidget);
    expect(find.text('Person melden'), findsOneWidget);
  });

  testWidgets('Sperren und Freundschaft beenden scheitern: Seite bleibt, „Erneut versuchen“ holt es nach', (
    tester,
  ) async {
    final worker = _Worker()..failing.addAll(['POST /v1/social/blocks/mia', 'DELETE /v1/social/friends/mia']);
    await _signedIn(tester, worker, const PersonScreen(username: 'mia', displayName: 'Mia'));
    await _block(tester);
    expect(find.byType(PersonScreen), findsOneWidget);
    expect(find.text('Nicht gesperrt'), findsOneWidget);
    expect(tester.widget<ErrorNotice>(find.byType(ErrorNotice)).message, isNotEmpty);
    await _tap(tester, find.text('Freundschaft beenden'));
    expect(find.byType(PersonScreen), findsOneWidget);
    expect(find.text('Freundschaft nicht beendet'), findsOneWidget);
    worker.failing.clear();
    await _tap(tester, find.text('Erneut versuchen'));
    expect(find.byType(PersonScreen), findsNothing);
    expect(worker.requests, contains('DELETE /v1/social/friends/mia'));
  });

  testWidgets('Beitrag löschen scheitert: Fehler am Beitrag, erneuter Versuch löscht', (tester) async {
    final worker = _Worker()..failing.add('DELETE /v1/social/posts/p1');
    final container = await _signedIn(tester, worker, const FriendsScreen());
    await _tap(tester, find.byTooltip('Optionen'));
    await _tap(tester, find.text('Beitrag löschen'));
    await _tap(tester, find.widgetWithText(TextButton, 'Löschen'));
    expect(find.text('Beitrag nicht gelöscht'), findsOneWidget);
    expect(find.text('Push-Tag'), findsWidgets);
    worker.failing.clear();
    await _tap(tester, find.text('Erneut versuchen'));
    expect(container.read(socialServiceProvider).feed, isEmpty);
  });

  testWidgets('Kommentare: Laden, Fehler, dann leer ohne alten Fehler', (tester) async {
    final gate = Completer<void>();
    final worker = _Worker()
      ..comments = []
      ..gates['GET /v1/social/posts/p1/comments'] = gate
      ..failing.add('GET /v1/social/posts/p1/comments');
    final container = await _signedIn(tester, worker, const SizedBox());
    unawaited(
      Navigator.of(tester.element(find.byType(SizedBox).last))
          .push(MaterialPageRoute<void>(builder: (_) => CommentsScreen(post: _post()))),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(container.read(socialServiceProvider).isAvailable, isTrue);
    expect(find.text('Kommentare werden geladen …'), findsOneWidget);
    expect(find.text('Noch keine Kommentare.'), findsNothing);
    gate.complete();
    await _settle(tester);
    expect(find.text('Kommentare nicht geladen'), findsOneWidget);
    expect(find.text('Noch keine Kommentare.'), findsNothing);
    worker.failing.clear();
    await _tap(tester, find.text('Erneut versuchen'));
    expect(find.text('Kommentare nicht geladen'), findsNothing);
    expect(find.byType(ErrorNotice), findsNothing);
    expect(find.text('Noch keine Kommentare.'), findsOneWidget);
    expect(find.text('Kommentar schreiben'), findsOneWidget);
  });

  testWidgets('Kommentar löschen scheitert: Fehler bleibt bis zum erfolgreichen Versuch', (tester) async {
    final worker = _Worker()..failing.add('DELETE /v1/social/comments/c2');
    await _signedIn(tester, worker, CommentsScreen(post: _post()));
    await _tap(tester, find.byTooltip('Löschen'));
    expect(find.text('Kommentar nicht gelöscht'), findsOneWidget);
    expect(find.text('Nein!'), findsOneWidget);
    worker.failing.clear();
    worker.comments = [worker.comments.first];
    await _tap(tester, find.text('Erneut versuchen'));
    expect(find.text('Kommentar nicht gelöscht'), findsNothing);
    expect(find.text('Nein!'), findsNothing);
  });

  testWidgets('Suche: eine verspätete Antwort überschreibt die neuere nicht', (tester) async {
    final slow = Completer<void>();
    final worker = _Worker()..gates['GET /v1/social/search?q=al'] = slow;
    await _signedIn(tester, worker, const FriendsScreen(initialPage: FriendsPage.friends));
    await _search(tester, 'al');
    await _search(tester, 'neu');
    expect(find.text('Treffer neu'), findsOneWidget);
    slow.complete();
    await _settle(tester);
    expect(find.text('Treffer neu'), findsOneWidget);
    expect(find.text('Treffer al'), findsNothing);
  });

  testWidgets('Teilen: Fehler nach dem Schließen der Seite bleibt folgenlos', (tester) async {
    final gate = Completer<void>();
    final worker = _Worker()
      ..gates['POST /v1/social/posts'] = gate
      ..failing.add('POST /v1/social/posts');
    await _signedIn(
      tester,
      worker,
      ShareWithFriendsScreen(
        content: ShareWorkout(WorkoutShare(sport: 'run', title: 'Lauf')),
      ),
    );
    await tester.tap(find.text('Teilen'));
    await tester.pump();
    await tester.tap(find.text('Abbrechen'));
    await tester.pumpAndSettle();
    gate.complete();
    await _settle(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Freunde ohne Konto: Hinweis mit Anmelden', (tester) async {
    await _open(tester, const FriendsScreen());
    expect(find.text('Freunde brauchen ein Konto'), findsOneWidget);
    expect(find.text('Anmelden'), findsOneWidget);
    expect(find.text('Konto erstellen'), findsOneWidget);
  });

  testWidgets('Beitrag: Kopf, Inhalt, Rekord, Notiz, Reaktionen', (tester) async {
    await _open(
      tester,
      Scaffold(
        body: ListView(children: [PostCard(post: _post())]),
      ),
    );
    expect(find.text('Anna'), findsOneWidget);
    expect(find.text('Endlich wieder stark!'), findsOneWidget);
    expect(find.text('Bankdrücken 80 kg × 5'), findsOneWidget);
    expect(find.text('Bankdrücken · Schulterdrücken'), findsOneWidget);
    expect(find.text('🔥👏 3'), findsOneWidget);
    expect(find.bySemanticsLabel('Stark, gewählt'), findsOneWidget);
    expect(find.byTooltip('Optionen'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Teilen ohne Konto: Hinweis', (tester) async {
    await _open(
      tester,
      ShareWithFriendsScreen(
        content: ShareWorkout(WorkoutShare(sport: 'run', title: 'Lauf')),
      ),
    );
    expect(find.text('Zum Teilen mit Freunden brauchst du ein Konto.'), findsOneWidget);
  });

  testWidgets('automatisches Teilen: Schalter merkt den Zeitpunkt, ohne Konto kein Teilen', (tester) async {
    final container = await _open(tester, const SizedBox());
    final autoShare = container.read(socialAutoShareProvider);
    expect(autoShare.isEnabled, isFalse);
    await tester.runAsync(() => autoShare.setEnabled(true));
    expect(autoShare.isEnabled, isTrue);
    final store = container.read(socialServiceProvider);
    expect(store.isAvailable, isFalse);
    await tester.runAsync(autoShare.run);
    expect(store.feed, isEmpty);
    expect(SocialAutoShare.sinceKey, 'social.autoShareSince');
  });
}
