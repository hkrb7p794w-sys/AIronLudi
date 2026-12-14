import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:aironludi/app/deep_links.dart';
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
import 'package:aironludi/services/http/http_transport.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/services/routing/route_weather_service.dart';
import 'package:aironludi/services/routing/routing_providers.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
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
        return _json({
          'squads': [if (exists && !ended && members.containsKey('lena')) _squad(withRoute: false)],
        });
      case ('POST', '/v1/squads'):
        route = body['route'] as Map<String, Object?>?;
        workout = body['workout'] as Map<String, Object?>?;
        title = body['title']! as String;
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

Future<void> _guidelines(WidgetTester tester) async {
  expect(tester.takeException(), isNull);
  await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
  await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  await expectLater(tester, meetsGuideline(textContrastGuideline));
}

void main() {
  late FakeTrainerTransport transport;
  late MemoryIndoorRouteStore store;
  late _SquadWorker worker;
  late DateTime now;

  setUp(() {
    OsmTiles.cacheDisabled = true;
    now = DateTime(2026, 12, 13, 18);
    worker = _SquadWorker(() => now);
  });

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
}
