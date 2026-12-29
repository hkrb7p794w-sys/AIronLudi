import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:aironludi/app/deep_links.dart';
import 'package:aironludi/data/db/database.dart';
import 'package:aironludi/data/secure/secret_store.dart';
import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/indoor/indoor_providers.dart';
import 'package:aironludi/features/indoor/indoor_ride_controller.dart';
import 'package:aironludi/features/indoor/indoor_route_views.dart';
import 'package:aironludi/features/indoor/indoor_screen.dart';
import 'package:aironludi/features/indoor/squad_controller.dart';
import 'package:aironludi/features/indoor/squad_lobby_screen.dart';
import 'package:aironludi/features/routes/route_parts.dart';
import 'package:aironludi/features/social/social_views.dart';
import 'package:aironludi/platform/notifications.dart';
import 'package:aironludi/services/account/account_service.dart';
import 'package:aironludi/services/ai/ai_client.dart';
import 'package:aironludi/services/http/http_transport.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/services/routing/route_weather_service.dart';
import 'package:aironludi/services/routing/routing_providers.dart';
import 'package:aironludi/services/squads/squad_service.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../app_test.dart' show app;
import '../support/fake_heart_rate_transport.dart';
import '../support/fake_trainer_transport.dart';
import '../support/memory_indoor_route_store.dart';

const _worker = 'https://worker.test';

/// GPX nach Norden, flach, je 0,001° (≈ 111 m).
Uint8List _gpx(String name, int points) => Uint8List.fromList(
  utf8.encode(
    '<gpx><metadata><name>$name</name></metadata><trk><trkseg>'
    '${[for (var i = 0; i < points; i++) '<trkpt lat="${50 + i * 0.001}" lon="8"><ele>100</ele></trkpt>'].join()}'
    '</trkseg></trk></gpx>',
  ),
);

final class _Terrain implements RoutingBackend {
  @override
  Future<RoutedPath> route(
    List<GeoPoint> waypoints, {
    required RouteDiscipline discipline,
    required RouteVariant variant,
    double? elevationGain,
    double? distanceMeters,
    Set<RoutePreference> preferences = const {},
  }) => throw UnimplementedError();

  @override
  Future<List<double?>> elevations(List<GeoPoint> points) async => [for (final _ in points) 100];
}

final class _Weather implements WeatherSource {
  @override
  Future<List<WeatherHour>> forecast(GeoPoint point, CalendarDay day) async => [
    for (var hour = 0; hour < 24; hour++)
      WeatherHour(time: DateTime(day.year, day.month, day.day, hour), temperature: 15, windSpeed: 0, windFrom: 0),
  ];
}

/// Nachgebauter Worker für Squads (Antworten wie `worker/src/squads.ts`) und die Freundesliste. Ich bin „lena“, Mia
/// ist befreundet und fährt mit 8,5 m/s ab dem gemeinsamen Start.
final class _SquadWorker {
  _SquadWorker(this.now);

  final DateTime Function() now;
  final requests = <String>[];
  final states = <Map<String, Object?>>[];
  Map<String, Object?>? route;

  /// Workout des Squads (Auftrag vom 14.12.2026, Punkt 5); Mia fährt dann mit 200 W als Ziel.
  Map<String, Object?>? workout;
  String title = 'Squad';

  bool get exists => route != null || workout != null;
  bool lenaHost = true;
  final members = <String, String>{'lena': 'joined'};
  DateTime? startAt;
  bool ended = false;

  /// Event mit fester Startzeit; offen: für alle mit Konto in der Liste.
  bool planned = false;
  bool isPublic = false;

  /// Liste schlägt fehl (Fehlerzustand unter „Events“).
  bool failList = false;
  Map<String, Object?>? created;

  late final transport = FakeHttpTransport(_handle);

  HttpResponse _json(Object body, {int status = 200}) => HttpResponse(status, utf8.encode(jsonEncode(body)));

  Map<String, Object?> _member(String username) {
    final status = members[username]!;
    final start = startAt;
    final riding = username == 'mia' && status == 'joined' && start != null && !now().isBefore(start);
    final seconds = riding ? now().difference(start).inSeconds : 0;
    return {
      'username': username,
      'displayName': username == 'lena' ? 'Lena' : 'Mia',
      'status': status,
      'host': (username == 'lena') == lenaHost,
      if (riding) ...{
        'state': {
          'meters': seconds * 8.5,
          'watts': 210,
          'speed': 30.6,
          'wkg': 3.0,
          'elapsed': seconds,
          if (workout != null) 'target': 200,
        },
        'age': 1,
      },
    };
  }

  Map<String, Object?> _squad({bool withRoute = true}) => {
    'code': 'ABC234',
    'title': title,
    'host': lenaHost ? {'username': 'lena', 'displayName': 'Lena'} : {'username': 'mia', 'displayName': 'Mia'},
    'isHost': lenaHost,
    'status': members['lena'] ?? 'none',
    'startsIn': startAt == null ? null : (startAt!.difference(now()).inMilliseconds / 1000).round(),
    'expiresIn': 36000,
    'length': route?['length'] ?? 0,
    'loop': false,
    'limit': route?['limit'] ?? const <String, Object?>{},
    'hasRoute': route != null,
    'public': isPublic,
    'planned': planned,
    if (workout != null) 'workoutTitle': workout!['title'],
    'members': [for (final username in members.keys) _member(username)],
    if (withRoute && route != null) 'route': {'polyline': route!['polyline'], 'elevations': route!['elevations']},
    if (withRoute && workout != null) 'workout': workout,
  };

  HttpResponse _handle(HttpRequest request) {
    final path = request.url.path;
    requests.add('${request.method} $path');
    final body = request.body == null || request.body!.isEmpty
        ? const <String, Object?>{}
        : jsonDecode(utf8.decode(request.body!)) as Map<String, Object?>;
    if (request.headers['Authorization'] != 'Bearer s1.lena') return _json({'error': 'Kein Konto'}, status: 401);
    switch ((request.method, path)) {
      case ('GET', '/v1/social/friends'):
        return _json({
          'friends': [
            {'username': 'mia', 'displayName': 'Mia', 'relation': 'friends'},
          ],
          'incoming': <Object?>[],
          'outgoing': <Object?>[],
        });
      case ('GET', '/v1/social/feed'):
        return _json({'posts': <Object?>[]});
      case ('GET', '/v1/squads'):
        if (failList) return _json({'error': 'Der Server ist gerade nicht erreichbar.'}, status: 503);
        return _json({
          'squads': [if (exists && !ended && members.containsKey('lena')) _squad(withRoute: false)],
          'events': [if (exists && !ended && isPublic) _squad(withRoute: false)],
        });
      case ('POST', '/v1/squads'):
        created = body;
        route = body['route'] as Map<String, Object?>?;
        workout = body['workout'] as Map<String, Object?>?;
        title = body['title']! as String;
        if (body['startsIn'] case final int seconds) {
          startAt = now().add(Duration(seconds: seconds));
          planned = true;
          isPublic = body['public'] == true;
        }
        return _json({'squad': _squad()}, status: 201);
    }
    if (ended || !exists || !path.startsWith('/v1/squads/ABC234')) {
      return _json({'error': 'Diesen Squad gibt es nicht (mehr).'}, status: 404);
    }
    switch ((request.method, path.substring('/v1/squads/ABC234'.length))) {
      case ('GET', ''):
        return _json({'squad': _squad()});
      case ('DELETE', ''):
        ended = true;
        return _json({'ok': true});
      case ('POST', '/join'):
        members['lena'] = 'joined';
        return _json({'squad': _squad()});
      case ('POST', '/invite'):
        for (final username in (body['invite']! as List).cast<String>()) {
          members[username] = 'invited';
        }
        return _json({'squad': _squad(withRoute: false)});
      case ('POST', '/start'):
        startAt ??= now().add(Duration(seconds: body['delay']! as int));
        return _json({'squad': _squad(withRoute: false)});
      case ('PUT', '/state'):
        states.add(body);
        return _json({
          'startsIn': _squad()['startsIn'],
          'members': [for (final username in members.keys) _member(username)],
        });
      case ('DELETE', '/membership'):
        members['lena'] = 'left';
        return _json({'ok': true});
    }
    return _json({'error': 'Nicht gefunden'}, status: 404);
  }
}

final class _HeldLobbyWorker {
  final pollArrived = Completer<void>();
  final _pollAnswer = Completer<HttpResponse>();
  var _lobbyRequests = 0;

  late final transport = FakeHttpTransport((request) {
    final code = request.url.pathSegments.last;
    if (request.method == 'GET' && code == 'ABC234') {
      _lobbyRequests += 1;
      if (_lobbyRequests == 1) return _squad(code);
      if (_lobbyRequests > 2) return _squad(code, status: 'none');
      pollArrived.complete();
      return _pollAnswer.future;
    }
    if (request.method == 'GET' && code == 'XYZ789') return _squad(code);
    if (request.method == 'GET') return _json({'squads': <Object?>[], 'events': <Object?>[]});
    return _json({'ok': true});
  });

  static HttpResponse _json(Object body, {int status = 200}) => HttpResponse(status, utf8.encode(jsonEncode(body)));

  static HttpResponse _squad(String code, {String status = 'joined'}) => _json({
    'squad': {
      'code': code,
      'title': 'Squad $code',
      'host': {'username': 'mia', 'displayName': 'Mia'},
      'isHost': false,
      'status': status,
      'expiresIn': 36000,
      'length': 0,
      'loop': false,
      'limit': <String, Object?>{},
      'hasRoute': false,
      'members': <Object?>[],
    },
  });

  void answerPoll() => _pollAnswer.complete(_squad('ABC234'));

  void breakPoll() => _pollAnswer.completeError(StateError('errno 7'));

  void failPoll() => _pollAnswer.complete(_json({'error': 'Diesen Squad gibt es nicht (mehr).'}, status: 404));
}

Future<void> _guidelines(WidgetTester tester) async {
  expect(tester.takeException(), isNull);
  await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
  await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  await expectLater(tester, meetsGuideline(textContrastGuideline));
}

void main() {
  group('Späte Antwort des Wartebereichs', () {
    late CoachDatabase db;
    late SettingsStore settings;
    late _HeldLobbyWorker worker;
    late SquadController squads;

    setUp(() async {
      db = CoachDatabase(NativeDatabase.memory());
      settings = await SettingsStore.open(db);
      await settings.setString(SettingsKeys.workerURL, _worker);
      worker = _HeldLobbyWorker();
      final ai = AIClient(
        secrets: Secrets.memory({SecretKey.accountSession: 's1.lena'}),
        settings: settings,
        transport: worker.transport,
      );
      squads = SquadController(
        service: SquadService(
          ai: ai,
          account: AccountService(ai: ai, settings: settings, device: 'Test'),
        ),
        settings: settings,
        tick: const Duration(milliseconds: 1),
      );
      expect(await squads.open('ABC234'), isTrue);
      squads.watchLobby();
      await worker.pollArrived.future;
      squads.stopLobby();
    });

    tearDown(() async {
      squads.dispose();
      await settings.close();
      await db.close();
    });

    test('nach dem Verlassen: der Squad bleibt geschlossen', () async {
      expect(await squads.leave(), isTrue);
      worker.answerPoll();
      await pumpEventQueue();
      expect(squads.squad, isNull);
    });

    test('nach dem Öffnen eines anderen Squads: der andere bleibt', () async {
      expect(await squads.open('XYZ789'), isTrue);
      worker.answerPoll();
      await pumpEventQueue();
      expect(squads.squad?.code, 'XYZ789');
    });

    test('nach Verlassen und erneutem Öffnen desselben Squads: der neue Stand bleibt', () async {
      expect(await squads.leave(), isTrue);
      expect(await squads.open('ABC234'), isTrue);
      worker.answerPoll();
      await pumpEventQueue();
      expect(squads.squad?.status, SquadStatus.none);
    });

    test('als Fehler nach Verlassen und erneutem Öffnen desselben Squads: keine Meldung', () async {
      expect(await squads.leave(), isTrue);
      expect(await squads.open('ABC234'), isTrue);
      worker.failPoll();
      await pumpEventQueue();
      expect(squads.squad?.code, 'ABC234');
      expect(squads.error, isNull);
    });

    test('unbekannter Fehler beim Abgleich: eigener Satz', () async {
      worker.breakPoll();
      await pumpEventQueue();
      expect(squads.error, 'Der Abgleich hat nicht geklappt.');
    });

    test('als Fehler nach dem Verlassen: keine Meldung', () async {
      expect(await squads.leave(), isTrue);
      worker.failPoll();
      await pumpEventQueue();
      expect(squads.error, isNull);
    });
  });

  late FakeTrainerTransport transport;
  late MemoryIndoorRouteStore store;
  late _SquadWorker worker;
  late DateTime now;
  late FakeNotificationCenter notifications;

  setUp(() {
    OsmTiles.cacheDisabled = true;
    now = DateTime(2026, 12, 13, 18);
    worker = _SquadWorker(() => now);
    notifications = FakeNotificationCenter();
  });

  /// Zeile antippen, die unter den Reitern oder am Rand liegen könnte: erst in die Mitte holen.
  Future<void> tapCentered(WidgetTester tester, Finder finder) async {
    await tester.scrollUntilVisible(finder, 200, scrollable: find.byType(Scrollable).first);
    unawaited(Scrollable.ensureVisible(tester.element(finder), alignment: 0.5));
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  /// Eine Sekunde weiter: Uhr des Squads und Takt der App.
  Future<void> second(WidgetTester tester, {int watts = 0}) async {
    if (watts > 0) transport.links['T1']!.ride(watts: watts, cadence: 90);
    now = now.add(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
  }

  Future<ProviderContainer> open(WidgetTester tester, {bool showIndoor = true}) async {
    transport = FakeTrainerTransport()..services['T1'] = {Ftms.service};
    store = MemoryIndoorRouteStore();
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final root = await tester.runAsync(
      () => app(
        onboarded: true,
        overrides: [
          trainerTransportProvider.overrideWithValue(transport),
          heartRateTransportProvider.overrideWithValue(FakeHeartRateTransport()),
          indoorRouteStoreProvider.overrideWithValue(store),
          routingBackendProvider.overrideWithValue(_Terrain()),
          weatherSourceProvider.overrideWithValue(_Weather()),
          maxHeartRateProvider.overrideWith((ref) async => (value: 190, source: MaxHeartRateSource.own)),
          secretsProvider.overrideWithValue(Secrets.memory({SecretKey.accountSession: 's1.lena'})),
          workerTransportProvider.overrideWithValue(worker.transport),
          squadProvider.overrideWith(
            (ref) => SquadController(
              service: ref.watch(squadServiceProvider),
              settings: ref.watch(settingsStoreProvider),
              notifications: notifications,
              clock: () => now,
            ),
          ),
        ],
      ),
    ) as UncontrolledProviderScope;
    final container = root.container;
    final settings = container.read(settingsStoreProvider);
    settings.setJson(SettingsKeys.trainerDevice, const PairedTrainerDevice(id: 'T1', name: 'D100').toJson()).ignore();
    settings.setString(SettingsKeys.workerURL, _worker).ignore();
    settings.setJson(SettingsKeys.accountProfile, {
      'id': 'a-lena',
      'username': 'lena',
      'displayName': 'Lena',
      'isAdmin': false,
    }).ignore();
    // Das Konto liest die Einstellungen beim Erstellen: neu aufbauen, damit Lena angemeldet ist.
    container
      ..invalidate(accountServiceProvider)
      ..invalidate(squadServiceProvider);
    // 70 kg für W/kg.
    container.read(coachSettingsProvider).weights = [
      const WeightEntry(day: CalendarDay(2026, 12, 1), kilograms: 70, source: WeightSource.manual),
    ];
    await tester.pumpWidget(root);
    await tester.pumpAndSettle();
    if (showIndoor) {
      Navigator.of(tester.element(find.byType(LiquidTabBar)))
          .push(MaterialPageRoute<void>(builder: (_) => const IndoorScreen()));
      await tester.pumpAndSettle();
    }
    await tester.runAsync(() => container.read(maxHeartRateProvider.future));
    return container;
  }

  testWidgets('Lobby: Mitglied zum Sperren und Melden öffnen; der gemeinsame Start schließt Profil und Lobby', (
    tester,
  ) async {
    final container = await open(tester);
    worker
      ..lenaHost = false
      ..members.clear()
      ..members['lena'] = 'joined'
      ..members['mia'] = 'joined'
      ..workout = {
        'title': 'Intervalle',
        'erg': true,
        'segments': [
          {'s': 600, 'a': 700, 'k': 'interval'},
        ],
      };
    container
        .read(incomingLinkProvider.notifier)
        .open(Uri.parse('coach://squad?worker=${Uri.encodeComponent(_worker)}&code=abc234'));
    await tester.pumpAndSettle();
    final mia = find.byKey(const ValueKey('quads:squad-mitglied:mia'));
    await tester.scrollUntilVisible(mia, 200, scrollable: find.byType(Scrollable).first);
    expect(tester.widget<ListTile>(find.byKey(const ValueKey('quads:squad-mitglied:lena'))).onTap, isNull);
    await tapCentered(tester, mia);
    expect(find.byType(PersonScreen), findsOneWidget);
    expect(find.text('Sperren'), findsOneWidget);
    expect(find.text('Person melden'), findsOneWidget);

    worker.startAt = now.add(const Duration(seconds: 8));
    for (var i = 0; i < 12; i++) {
      await second(tester);
    }
    await tester.pump(const Duration(milliseconds: 500));
    expect(container.read(indoorRideProvider).phase, RidePhase.riding);
    expect(find.byType(PersonScreen), findsNothing);
    expect(find.byType(SquadLobbyScreen), findsNothing);
    container.read(indoorRideProvider).finish();
    await tester.pumpAndSettle();
    container.read(indoorRideProvider).reset();
    await second(tester);
    container.read(squadProvider).close();
    await tester.pumpAndSettle();
  });

  testWidgets('Squad beitreten auf Englisch: Beispielcode ohne „z. B.“', (tester) async {
    await open(tester);
    L10n.language = AppLanguage.english;
    addTearDown(() => L10n.language = AppLanguage.german);
    final join = find.byKey(const ValueKey('quads:squad-beitreten'));
    await tester.scrollUntilVisible(join, 200);
    await tester.ensureVisible(join);
    await tester.pumpAndSettle();
    await tester.tap(join);
    await tester.pumpAndSettle();
    expect(find.text('e.g. ABC 234'), findsOneWidget);
  });

  testWidgets('Squad erstellen, Mia einladen, gemeinsam starten, Mia live auf Karte, Profil und in der Liste', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final container = await open(tester);
    await store.import(_gpx('Seerunde', 30), fileName: 'see.gpx');

    // Startseite: Bereich „Squads“ mit Beitreten.
    await tester.scrollUntilVisible(find.byKey(const ValueKey('quads:squad-beitreten')), 200);
    await tester.pumpAndSettle();
    expect(find.text('SQUADS'), findsOneWidget);

    // Vorschau der Strecke: „Mit Freunden fahren“.
    final strecken = find.byKey(const ValueKey('quads:strecken'));
    await tester.scrollUntilVisible(strecken, -200);
    await tester.ensureVisible(strecken);
    await tester.pumpAndSettle();
    await tester.tap(strecken);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Seerunde'));
    await tester.pumpAndSettle();
    final withFriends = find.byKey(const ValueKey('quads:mit-freunden'));
    await tester.scrollUntilVisible(withFriends, 200);
    await tester.ensureVisible(withFriends);
    await tester.pumpAndSettle();
    await tester.tap(withFriends);
    await tester.pumpAndSettle();

    // Wartebereich: Code, Link, wer dabei ist.
    expect(worker.requests, contains('POST /v1/squads'));
    expect(worker.title, 'Seerunde');
    expect(find.byType(SquadLobbyScreen), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const ValueKey('quads:squad-code'))).data, 'ABC 234');
    expect(find.byKey(const ValueKey('quads:squad-teilen')), findsOneWidget);
    expect(container.read(squadProvider).shareURL.toString(), '$_worker/q/ABC234');
    expect(find.text('Lena (du)'), findsOneWidget);
    expect(find.text('hat den Squad erstellt'), findsOneWidget);
    await _guidelines(tester);

    // Mia einladen.
    await tester.tap(find.byKey(const ValueKey('quads:squad-einladen')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('quads:einladen:mia')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('quads:einladen-senden')));
    await tester.pumpAndSettle();
    expect(worker.members['mia'], 'invited');
    expect(find.text('eingeladen'), findsOneWidget);

    // Mia tritt bei; der Wartebereich fragt alle drei Sekunden nach.
    worker.members['mia'] = 'joined';
    for (var i = 0; i < 3; i++) {
      await second(tester);
    }
    await tester.pump();
    expect(find.text('eingeladen'), findsNothing);
    expect(find.text('dabei'), findsOneWidget);

    // W/kg teilen, dann gemeinsam starten.
    final wkg = find.byKey(const ValueKey('quads:squad-wkg'));
    await tester.scrollUntilVisible(wkg, 200);
    await tester.tap(wkg);
    await tester.pump();
    expect(container.read(settingsStoreProvider).boolValue(SettingsKeys.squadShareWkg), isTrue);
    final start = find.byKey(const ValueKey('quads:squad-start'));
    await tester.scrollUntilVisible(start, 200);
    await tester.tap(start);
    await tester.pump();
    await tester.pump();
    expect(tester.widget<Text>(find.byKey(const ValueKey('quads:squad-start-text'))).data, 'Start in 10 s');
    for (var i = 0; i < 10; i++) {
      await second(tester);
    }
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    // Losgefahren: Wartebereich zu, eigener Stand geht an den Squad.
    expect(find.byType(SquadLobbyScreen), findsNothing);
    final ride = container.read(indoorRideProvider);
    expect(ride.phase, RidePhase.riding);
    expect(ride.route?.title, 'Seerunde');
    for (var i = 0; i < 20; i++) {
      await second(tester, watts: 280);
    }
    expect(worker.states, isNotEmpty);
    expect(worker.states.last.keys, containsAll(['meters', 'watts', 'speed', 'elapsed', 'wkg', 'finished']));
    expect(worker.states.last.containsKey('heartRate'), isFalse);
    expect(worker.states.last['wkg'], 4.0);

    // Mia auf Karte und Profil, in der Liste mit Abstand, Watt, W/kg und km/h.
    expect(find.bySemanticsLabel(RegExp(r'Karte der Strecke.*\bMia\b', dotAll: true)), findsOneWidget);
    final profile = tester.widget<Semantics>(
      find.descendant(of: find.byType(IndoorElevationProfile), matching: find.byType(Semantics)).first,
    );
    expect(profile.properties.label, contains('Mia bei'));
    final mia = find.byKey(const ValueKey('quads:squad-fahrer:mia'));
    await tester.scrollUntilVisible(mia, 200, scrollable: find.byType(Scrollable).first);
    final row = tester.widget<ListTile>(find.descendant(of: mia, matching: find.byType(ListTile)));
    final text = (row.subtitle! as Text).data!;
    expect(text, matches(RegExp(r'^\d+ m · \d+:\d\d · (vor|hinter) dir\n210 W · 3 W/kg · 30,6 km/h$')));
    await _guidelines(tester);

    // Fahrt beenden: Der Squad meldet nichts mehr.
    ride.finish();
    await tester.pumpAndSettle();
    ride.reset();
    await second(tester);
    expect(container.read(squadProvider).isRiding, isFalse);
    container.read(squadProvider).close();
    await tester.pumpAndSettle();
    semantics.dispose();
  });

  testWidgets('Squad von Mia über den Link: beitreten, schon losfahren, verlassen', (tester) async {
    final semantics = tester.ensureSemantics();
    final container = await open(tester, showIndoor: false);
    final route = IndoorRoute.fromPoints([
      for (var i = 0; i < 20; i++) GeoPoint(50 + i * 0.001, 8, elevation: 100),
    ], title: 'Mias Runde');
    final encoded = SquadRoute.encode(route);
    worker
      ..lenaHost = false
      ..title = 'Mias Runde'
      ..members.clear()
      ..members['mia'] = 'joined'
      ..route = {
        'polyline': encoded.polyline,
        'elevations': encoded.elevations,
        'length': route.length.round(),
        'limit': <String, Object?>{},
      };

    // Link aus der Nachricht von Mia.
    container
        .read(incomingLinkProvider.notifier)
        .open(Uri.parse('coach://squad?worker=${Uri.encodeComponent(_worker)}&code=abc234'));
    await tester.pumpAndSettle();
    expect(find.byType(SquadLobbyScreen), findsOneWidget);
    expect(find.text('Mias Runde'), findsWidgets);
    expect(find.byKey(const ValueKey('quads:squad-start')), findsNothing);
    final join = find.byKey(const ValueKey('quads:squad-mitfahren'));
    await tester.scrollUntilVisible(join, 200);
    await tester.tap(join);
    await tester.pumpAndSettle();
    expect(worker.members['lena'], 'joined');
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('quads:squad-start-text'))).data,
      'Wartet auf den Start von Mia.',
    );
    await _guidelines(tester);

    // Nicht warten: schon losfahren (AIronQuads liegt darunter).
    final go = find.byKey(const ValueKey('quads:squad-losfahren'));
    await tester.scrollUntilVisible(go, 200);
    await tester.ensureVisible(go);
    await tester.pumpAndSettle();
    await tester.tap(go);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(SquadLobbyScreen), findsNothing);
    expect(find.byType(IndoorScreen), findsOneWidget);
    final ride = container.read(indoorRideProvider);
    expect(ride.phase, RidePhase.riding);
    expect(ride.route?.title, 'Mias Runde');
    for (var i = 0; i < 4; i++) {
      await second(tester, watts: 200);
    }
    // Ohne Freigabe kein W/kg.
    expect(worker.states.last.containsKey('wkg'), isFalse);

    // Fahrt beenden, zurück zur Startseite; der Squad bleibt offen und lässt sich verlassen.
    ride.finish();
    await tester.pumpAndSettle();
    ride.reset();
    await tester.pumpAndSettle();
    await second(tester);
    await second(tester);
    expect(container.read(squadProvider).isRiding, isFalse);
    final listed = find.byKey(const ValueKey('quads:squad:ABC234'));
    await tester.scrollUntilVisible(listed, 200);
    // Mitte des Bildschirms: unten liegen die Reiter darüber.
    unawaited(Scrollable.ensureVisible(tester.element(listed), alignment: 0.5));
    await tester.pumpAndSettle();
    await tester.tap(listed);
    await tester.pumpAndSettle();
    final leave = find.byKey(const ValueKey('quads:squad-verlassen'));
    await tester.scrollUntilVisible(leave, 200);
    await tester.ensureVisible(leave);
    await tester.pumpAndSettle();
    expect(find.text('Squad verlassen'), findsOneWidget);
    await tester.tap(leave);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Verlassen').last);
    await tester.pumpAndSettle();
    expect(worker.members['lena'], 'left');
    expect(find.byType(SquadLobbyScreen), findsNothing);
    expect(container.read(squadProvider).squad, isNull);
    semantics.dispose();
  });

  testWidgets('Zu Mia springen: an ihrer Stelle weiter, nur Gefahrenes zählt, keine Bestzeit', (tester) async {
    final semantics = tester.ensureSemantics();
    final container = await open(tester);
    // ≈ 2,1 km, stetig bergauf.
    final route = IndoorRoute.fromPoints([
      for (var i = 0; i < 20; i++) GeoPoint(50 + i * 0.001, 8, elevation: 100.0 + i),
    ], title: 'Mias Runde');
    final encoded = SquadRoute.encode(route);
    worker
      ..lenaHost = false
      ..title = 'Mias Runde'
      ..members['mia'] = 'joined'
      ..route = {
        'polyline': encoded.polyline,
        'elevations': encoded.elevations,
        'length': route.length.round(),
        'limit': <String, Object?>{},
      }
      ..startAt = now.subtract(const Duration(seconds: 60));
    final squad = container.read(squadProvider);
    expect(await squad.open('ABC234'), isTrue);
    final ride = container.read(indoorRideProvider)
      ..setAutoPause(false)
      ..start(kind: RideKind.route, route: squad.route);
    squad.attach(
      ride,
      () => SquadRiderState(
        meters: ride.distanceMeters,
        watts: 200,
        speedKmh: ride.speedKmh,
        elapsed: ride.elapsed,
        finished: false,
      ),
    );
    for (var i = 0; i < 4; i++) {
      await second(tester, watts: 200);
    }
    await tester.pump(const Duration(milliseconds: 500));

    final jump = find.byKey(const ValueKey('quads:springen:mia'));
    await tester.scrollUntilVisible(jump, 200, scrollable: find.byType(Scrollable).first);
    unawaited(Scrollable.ensureVisible(tester.element(jump), alignment: 0.5));
    await tester.pump(const Duration(milliseconds: 500));
    await _guidelines(tester);
    await tester.tap(jump);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Zu Mia springen?'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('quads:springen-ok')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Du fährst jetzt bei Mia.'), findsOneWidget);
    expect(ride.hasJumped, isTrue);
    expect(ride.distanceMeters, greaterThan(500));
    expect(ride.riddenMeters, lessThan(100));
    // Neben ihr gibt es nichts mehr zu springen.
    expect(jump, findsNothing);

    for (var i = 0; i < 3; i++) {
      await second(tester, watts: 200);
    }
    expect(worker.states.last['meters'], greaterThan(500));
    // Ans Ziel oder darüber hinaus geht es nicht.
    expect(ride.jumpTo(squad.route!.length), isFalse);
    ride.finish();
    await tester.pumpAndSettle();
    expect(ride.recording!.summary.distanceMeters, lessThan(150));
    expect(ride.recording!.elevationGain, lessThan(3));
    expect(ride.recordNews, isEmpty);
    ride.reset();
    await second(tester);
    squad.close();
    await tester.pumpAndSettle();
    semantics.dispose();
  });

  testWidgets('Squad-Link während einer Fahrt (14.12.2026): die laufende Fahrt bleibt, kein Start im Squad', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final container = await open(tester);
    final route = IndoorRoute.fromPoints([
      for (var i = 0; i < 20; i++) GeoPoint(50 + i * 0.001, 8, elevation: 100),
    ], title: 'Mias Runde');
    final encoded = SquadRoute.encode(route);
    worker
      ..lenaHost = false
      ..title = 'Mias Runde'
      ..members.clear()
      ..members['mia'] = 'joined'
      ..startAt = now
      ..route = {
        'polyline': encoded.polyline,
        'elevations': encoded.elevations,
        'length': route.length.round(),
        'limit': <String, Object?>{},
      };

    // Freie Fahrt läuft schon.
    await tester.tap(find.byKey(const ValueKey('quads:frei')));
    await tester.pump();
    for (var i = 0; i < 3; i++) {
      await second(tester, watts: 180);
    }
    final ride = container.read(indoorRideProvider);
    expect(ride.kind, RideKind.free);

    container
        .read(incomingLinkProvider.notifier)
        .open(Uri.parse('coach://squad?worker=${Uri.encodeComponent(_worker)}&code=abc234'));
    await tester.pumpAndSettle();
    final join = find.byKey(const ValueKey('quads:squad-mitfahren'));
    await tester.scrollUntilVisible(join, 200);
    await tester.tap(join);
    await tester.pumpAndSettle();
    // Der Squad fährt schon: ohne laufende Fahrt ginge es jetzt von selbst los.
    await second(tester, watts: 180);
    await tester.pumpAndSettle();
    expect(find.byType(SquadLobbyScreen), findsOneWidget);
    expect(ride.kind, RideKind.free, reason: 'nicht durch die Strecke des Squads ersetzt');
    expect(ride.phase, RidePhase.riding);
    final hint = find.byKey(const ValueKey('quads:squad-hinweis'));
    await tester.scrollUntilVisible(hint, 200);
    expect(tester.widget<Text>(hint).data, 'Du fährst gerade. Beende die Fahrt, dann fährst du hier mit.');
    expect(tester.widget<OutlinedButton>(find.byKey(const ValueKey('quads:squad-losfahren'))).onPressed, isNull);
    await _guidelines(tester);

    // Auch nach dem Beenden nicht von selbst: Die Auswertung bliebe sonst ungesehen.
    ride.finish();
    await second(tester);
    await tester.pumpAndSettle();
    expect(ride.phase, RidePhase.finished);
    expect(find.byType(SquadLobbyScreen), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('Workout mit Freunden (14.12.2026, Punkt 5): Vorlage wählen, gemeinsam im ERG, Ziel-Watt der anderen', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final container = await open(tester);
    final entry = find.byKey(const ValueKey('quads:squad-workout'));
    await tester.scrollUntilVisible(entry, 200);
    unawaited(Scrollable.ensureVisible(tester.element(entry), alignment: 0.5));
    await tester.pumpAndSettle();
    await tester.tap(entry);
    await tester.pumpAndSettle();

    // Auswahl: ohne eigene Workouts die Vorlagen.
    expect(find.text('VORLAGEN'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('quads:squad-workout:vorlage-sweetspot')));
    await tester.pumpAndSettle();

    // Wartebereich: Workout statt Strecke, in Promille der FTP an den Worker.
    expect(worker.requests, contains('POST /v1/squads'));
    expect(worker.route, isNull);
    expect(worker.title, 'Sweet Spot 3 × 10 min');
    final segments = (worker.workout!['segments']! as List).cast<Map<String, Object?>>();
    expect(segments.where((segment) => segment['k'] == 'interval').map((segment) => segment['a']), everyElement(900));
    expect(find.byType(SquadLobbyScreen), findsOneWidget);
    expect(find.byKey(const ValueKey('quads:squad-workout-profil')), findsOneWidget);
    expect(find.textContaining('jede Person nach ihrer FTP'), findsOneWidget);
    await _guidelines(tester);

    // Mia ist dabei; gemeinsam starten.
    worker.members['mia'] = 'joined';
    final start = find.byKey(const ValueKey('quads:squad-start'));
    await tester.scrollUntilVisible(start, 200);
    unawaited(Scrollable.ensureVisible(tester.element(start), alignment: 0.5));
    await tester.pumpAndSettle();
    await tester.tap(start);
    await tester.pump();
    await tester.pump();
    for (var i = 0; i < 10; i++) {
      await second(tester);
    }
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(SquadLobbyScreen), findsNothing);
    final ride = container.read(indoorRideProvider);
    expect(ride.phase, RidePhase.riding);
    expect(ride.kind, RideKind.workout);
    expect(ride.workout?.title, 'Sweet Spot 3 × 10 min');
    expect(ride.isErg, isTrue);
    for (var i = 0; i < 6; i++) {
      await second(tester, watts: 120);
    }

    // Eigenes Ziel geht mit; Mia mit ihrem Ziel und wie nah sie dran ist, ohne Platz und km/h.
    expect(worker.states.last['target'], ride.targetWatts);
    final mia = find.byKey(const ValueKey('quads:squad-fahrer:mia'));
    await tester.scrollUntilVisible(mia, 200, scrollable: find.byType(Scrollable).first);
    final row = tester.widget<ListTile>(find.descendant(of: mia, matching: find.byType(ListTile)));
    expect((row.subtitle! as Text).data, 'Ziel 200 W · 105 %\n210 W · 3 W/kg');
    ride.finish();
    await tester.pumpAndSettle();
    ride.reset();
    await second(tester);
    container.read(squadProvider).close();
    await tester.pumpAndSettle();
    semantics.dispose();
  });

  testWidgets('Workout-Squad von Mia: beitreten und mit der eigenen FTP fahren', (tester) async {
    final container = await open(tester);
    worker
      ..lenaHost = false
      ..title = 'Mias Intervalle'
      ..members.clear()
      ..members['mia'] = 'joined'
      ..workout = {
        'title': 'Mias Intervalle',
        'erg': true,
        'segments': [
          {'s': 120, 'a': 500, 'b': 750, 'k': 'warmup'},
          {'s': 60, 'a': 1100, 'k': 'interval', 'l': 'Hart'},
        ],
      };
    container
        .read(incomingLinkProvider.notifier)
        .open(Uri.parse('coach://squad?worker=${Uri.encodeComponent(_worker)}&code=abc234'));
    await tester.pumpAndSettle();
    final join = find.byKey(const ValueKey('quads:squad-mitfahren'));
    await tester.scrollUntilVisible(join, 200);
    await tester.tap(join);
    await tester.pumpAndSettle();
    final go = find.byKey(const ValueKey('quads:squad-losfahren'));
    await tester.scrollUntilVisible(go, 200);
    await tester.ensureVisible(go);
    await tester.pumpAndSettle();
    await tester.tap(go);
    await tester.pump();
    final ride = container.read(indoorRideProvider);
    expect(ride.kind, RideKind.workout);
    // Ohne FTP rechnet die App mit 200 W: 50–75 % und 110 %.
    final segments = ride.workout!.segments;
    expect((segments.first.startWatts, segments.first.endWatts), (100, 150));
    expect((segments.last.startWatts, segments.last.label), (220, 'Hart'));
    ride.finish();
    await tester.pumpAndSettle();
    ride.reset();
    await second(tester);
    container.read(squadProvider).close();
    await tester.pumpAndSettle();
  });

  testWidgets(
    'Event auf einer Strecke planen: Startzeit, für alle, Erinnerung, Start zur festen Zeit, Mia auf der Karte',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final container = await open(tester);
      await store.import(_gpx('Seerunde', 30), fileName: 'see.gpx');

      // Vorschau der Strecke: „Als Event planen“.
      final strecken = find.byKey(const ValueKey('quads:strecken'));
      await tester.scrollUntilVisible(strecken, -200);
      await tester.ensureVisible(strecken);
      await tester.pumpAndSettle();
      await tester.tap(strecken);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Seerunde'));
      await tester.pumpAndSettle();
      final asEvent = find.byKey(const ValueKey('quads:als-event'));
      await tester.scrollUntilVisible(asEvent, 200);
      await tester.ensureVisible(asEvent);
      await tester.pumpAndSettle();
      await tester.tap(asEvent);
      await tester.pumpAndSettle();

      // Vorschlag: nächste volle Stunde, für alle mit Konto.
      expect(find.text('Heute, 19:00'), findsOneWidget);
      expect(tester.widget<SwitchListTile>(find.byKey(const ValueKey('quads:event-offen'))).value, isTrue);
      await _guidelines(tester);
      await tester.tap(find.byKey(const ValueKey('quads:event-planen-fertig')));
      await tester.pumpAndSettle();

      // An den Worker: Start in einer Stunde, offen; Wartebereich mit Startzeit und Hinweis.
      expect(worker.created?['startsIn'], 3600);
      expect(worker.created?['public'], isTrue);
      expect(find.byType(SquadLobbyScreen), findsOneWidget);
      expect(find.text('hat das Event geplant'), findsOneWidget);
      expect(find.textContaining('Offenes Event'), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const ValueKey('quads:squad-start-text'))).data, 'Start heute um 19:00');
      expect(find.textContaining('Zehn Minuten vorher kommt eine Erinnerung.'), findsOneWidget);
      expect(find.byKey(const ValueKey('quads:squad-start')), findsNothing);
      expect(find.byKey(const ValueKey('quads:squad-losfahren')), findsNothing);
      await tester.pump();
      final reminder = notifications.pending['coach.squadEvent.ABC234'];
      expect(reminder, isNotNull);
      expect((reminder!.hour, reminder.minute), (18, 50));
      expect(reminder.title, '„Seerunde“ startet um 19:00');
      expect(reminder.info, {'kind': 'squadEvent', 'code': 'ABC234', 'worker': _worker});
      await _guidelines(tester);

      // Mia tritt dem Event bei; kurz vor dem Start zählt der Wartebereich herunter.
      worker.members['mia'] = 'joined';
      now = now.add(const Duration(minutes: 59, seconds: 50));
      for (var i = 0; i < 3; i++) {
        await second(tester);
      }
      final startText = find.byKey(const ValueKey('quads:squad-start-text'));
      await tester.scrollUntilVisible(startText, 200);
      expect(tester.widget<Text>(startText).data, 'Start in 7 s');
      expect(find.text('dabei'), findsOneWidget);
      for (var i = 0; i < 7; i++) {
        await second(tester);
      }
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      // Zur festen Zeit von selbst losgefahren; Mia auf Karte und Profil.
      expect(find.byType(SquadLobbyScreen), findsNothing);
      final ride = container.read(indoorRideProvider);
      expect(ride.phase, RidePhase.riding);
      expect(ride.route?.title, 'Seerunde');
      for (var i = 0; i < 6; i++) {
        await second(tester, watts: 250);
      }
      expect(worker.states, isNotEmpty);
      expect(find.bySemanticsLabel(RegExp(r'Karte der Strecke.*\bMia\b', dotAll: true)), findsOneWidget);
      expect(find.text('Event · Seerunde'), findsOneWidget);
      ride.finish();
      await tester.pumpAndSettle();
      ride.reset();
      await second(tester);
      container.read(squadProvider).close();
      await tester.pumpAndSettle();
      semantics.dispose();
    },
  );

  testWidgets('Offenes Event von Mia: in der Liste, beitreten ohne Code, Erinnerung, verlassen', (tester) async {
    final semantics = tester.ensureSemantics();
    final route = IndoorRoute.fromPoints([
      for (var i = 0; i < 30; i++) GeoPoint(50 + i * 0.001, 8, elevation: 100),
    ], title: 'Mias Sonntagsrunde');
    final encoded = SquadRoute.encode(route);
    worker
      ..lenaHost = false
      ..title = 'Mias Sonntagsrunde'
      ..members.clear()
      ..members['mia'] = 'joined'
      ..planned = true
      ..isPublic = true
      ..startAt = now.add(const Duration(days: 2))
      ..route = {
        'polyline': encoded.polyline,
        'elevations': encoded.elevations,
        'length': route.length.round(),
        'limit': <String, Object?>{},
      };
    final container = await open(tester);

    // Unter „Events“ (nicht unter „Squads“): Start, wer dabei ist, Länge, von wem.
    final listed = find.byKey(const ValueKey('quads:event:ABC234'));
    await tester.scrollUntilVisible(listed, 200, scrollable: find.byType(Scrollable).first);
    final row = tester.widget<ListTile>(listed);
    expect((row.subtitle! as Text).data, 'Di., 15.12., 18:00 · 1 dabei · 3,2 km · von Mia');
    expect(find.byKey(const ValueKey('quads:squad:ABC234')), findsNothing);
    expect(find.text('EVENTS'), findsOneWidget);
    await _guidelines(tester);
    await tapCentered(tester, listed);

    // Wartebereich: Startzeit, mitfahren ohne Code.
    expect(find.byType(SquadLobbyScreen), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('quads:event-start-text'))).data,
      'Start Di., 15.12. um 18:00',
    );
    final join = find.byKey(const ValueKey('quads:squad-mitfahren'));
    await tester.scrollUntilVisible(join, 200);
    await tester.tap(join);
    await tester.pumpAndSettle();
    expect(worker.members['lena'], 'joined');
    expect(notifications.pending['coach.squadEvent.ABC234']?.day, const CalendarDay(2026, 12, 15));
    expect(
      (
        notifications.pending['coach.squadEvent.ABC234']?.hour,
        notifications.pending['coach.squadEvent.ABC234']?.minute,
      ),
      (17, 50),
    );
    await _guidelines(tester);

    // Verlassen: Erinnerung weg, das Event bleibt in der Liste.
    final leave = find.byKey(const ValueKey('quads:squad-verlassen'));
    await tester.scrollUntilVisible(leave, 200);
    await tester.ensureVisible(leave);
    await tester.pumpAndSettle();
    expect(find.text('Event verlassen'), findsOneWidget);
    await tester.tap(leave);
    await tester.pumpAndSettle();
    expect(find.textContaining('Unter „Events“ kommst du wieder hinein.'), findsOneWidget);
    await tester.tap(find.text('Verlassen').last);
    await tester.pumpAndSettle();
    expect(worker.members['lena'], 'left');
    expect(find.byType(SquadLobbyScreen), findsNothing);
    expect(notifications.pending, isEmpty);
    expect(container.read(squadProvider).events.map((event) => event.code), ['ABC234']);
    semantics.dispose();
  });

  testWidgets('Events: leer mit „Event planen“, Workout-Event nur mit Code, Fehler mit „Erneut versuchen“', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final container = await open(tester);

    // Leer: ein Satz und „Event planen“.
    final empty = find.byKey(const ValueKey('quads:events-leer'));
    await tester.scrollUntilVisible(empty, 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('Gerade ist kein Event geplant.'), findsOneWidget);
    await tapCentered(tester, find.text('Event planen'));

    // Mit einem Workout, nur mit Code, Start morgen.
    await tester.tap(find.byKey(const ValueKey('quads:event-art:workout')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('quads:squad-workout:vorlage-sweetspot')));
    await tester.pumpAndSettle();
    expect(find.text('Sweet Spot 3 × 10 min'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('quads:event-offen')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Nur mit Code, Link oder Einladung'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('quads:event-start')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('14'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    // Uhrzeit bleibt.
    expect(find.text('Uhrzeit auswählen'), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('Morgen, 19:00'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('quads:event-planen-fertig')));
    await tester.pumpAndSettle();
    expect(worker.created?['startsIn'], 25 * 3600);
    expect(worker.created?.containsKey('public'), isFalse);
    expect(worker.route, isNull);
    expect(find.byType(SquadLobbyScreen), findsOneWidget);
    expect(find.textContaining('Mit Code oder Link'), findsOneWidget);
    final cancel = find.byKey(const ValueKey('quads:squad-verlassen'));
    await tester.scrollUntilVisible(cancel, 200);
    expect(find.text('Event absagen'), findsOneWidget);
    Navigator.of(tester.element(find.byType(SquadLobbyScreen))).pop();
    await tester.pumpAndSettle();

    // Liste: Das Event nur mit Code steht unter „Squads“ mit Startzeit.
    await tester.runAsync(container.read(squadProvider).refreshList);
    await tester.pumpAndSettle();
    final squadRow = find.byKey(const ValueKey('quads:squad:ABC234'));
    await tester.scrollUntilVisible(squadRow, 200, scrollable: find.byType(Scrollable).first);
    expect((tester.widget<ListTile>(squadRow).subtitle! as Text).data, '1 dabei · Workout · Morgen, 19:00');

    // Fehler beim Laden: was passiert ist, „Erneut versuchen“.
    worker.failList = true;
    await tester.runAsync(container.read(squadProvider).refreshList);
    await tester.pumpAndSettle();
    expect(find.text('Events nicht geladen'), findsOneWidget);
    final message = container.read(squadProvider).listError;
    expect(message, isNotNull);
    expect(find.text(message!), findsOneWidget);
    worker.failList = false;
    await tapCentered(tester, find.text('Erneut versuchen'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(find.text('Events nicht geladen'), findsNothing);
    expect(find.text('Gerade ist kein Event geplant.'), findsOneWidget);
    container.read(squadProvider).close();
    await tester.pumpAndSettle();
    semantics.dispose();
  });
}
