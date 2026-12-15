import 'dart:convert';
import 'dart:typed_data';

import 'package:aironludi/data/secure/secret_store.dart';
import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/indoor/indoor_route_detail_screen.dart';
import 'package:aironludi/features/indoor/indoor_routes_screen.dart';
import 'package:aironludi/features/routes/route_parts.dart';
import 'package:aironludi/services/http/http_transport.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/services/trainer/indoor_route_store.dart';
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

/// GPX nach Norden, je 0,001° (≈ 111 m), Höhe steigt um 2 m je Punkt.
Uint8List _gpx(String name, int count, {double lat = 50}) => Uint8List.fromList(
  utf8.encode(
    '<gpx><metadata><name>$name</name></metadata><trk><trkseg>'
    '${[for (var i = 0; i < count; i++) '<trkpt lat="${lat + i * 0.001}" lon="8"><ele>${100 + i * 2}</ele></trkpt>'].join()}'
    '</trkseg></trk></gpx>',
  ),
);

/// Nachgebauter Worker für geteilte Strecken (Antworten wie `worker/src/shared-routes.ts`). Ich bin „lena“; Anna hat
/// Roth und ihre Hausrunde geteilt.
final class _RouteWorker {
  _RouteWorker() {
    for (final (id, title, course, lat) in [
      ('aaaaaaaaaaaaaaaa', 'Challenge Roth Radstrecke', 'challenge-roth', 49.2),
      ('bbbbbbbbbbbbbbbb', 'Annas Hausrunde', null, 51.0),
    ]) {
      final route = IndoorRoute.fromGpx(utf8.decode(_gpx(title, 30, lat: lat)), fallbackTitle: title);
      routes[id] = {
        ...SharedRoute.request(route, title: title, elevationGain: route.elevationGain, courseId: course),
        'id': id,
        'course': course,
        'by': {'username': 'anna', 'displayName': 'Anna'},
        'mine': false,
        'created': '2026-12-15T10:00:00.000Z',
      };
    }
  }

  final requests = <String>[];
  final routes = <String, Map<String, Object?>>{};
  late final transport = FakeHttpTransport(_handle);

  HttpResponse _json(Object body, {int status = 200}) => HttpResponse(status, utf8.encode(jsonEncode(body)));

  HttpResponse _handle(HttpRequest request) {
    final path = request.url.path;
    if (request.headers['Authorization'] != 'Bearer s1.lena') return _json({'error': 'Kein Konto'}, status: 401);
    if (!path.startsWith('/v1/routes')) return _json({'error': 'Nicht gefunden'}, status: 404);
    requests.add('${request.method} $path');
    if (path == '/v1/routes') {
      return _json({
        'routes': [
          for (final route in routes.values.toList().reversed)
            {
              for (final MapEntry(:key, :value) in route.entries)
                if (key != 'polyline' && key != 'elevations') key: value,
            },
        ],
      });
    }
    final id = path.substring('/v1/routes/'.length);
    switch (request.method) {
      case 'GET':
        final route = routes[id];
        return route == null ? _json({'error': 'Strecke nicht gefunden'}, status: 404) : _json({'route': route});
      case 'PUT':
        final body = jsonDecode(utf8.decode(request.body!)) as Map<String, Object?>;
        routes[id] = {
          ...body,
          'id': id,
          'by': {'username': 'lena', 'displayName': 'Lena'},
          'mine': true,
          'created': '2026-12-15T18:00:00.000Z',
        };
        return _json({'route': routes[id]!}, status: 201);
      case 'DELETE':
        routes.remove(id);
        return _json({'ok': true});
    }
    return _json({'error': 'Methode nicht erlaubt'}, status: 405);
  }
}

Future<void> _guidelines(WidgetTester tester) async {
  expect(tester.takeException(), isNull);
  await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
  await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  await expectLater(tester, meetsGuideline(textContrastGuideline));
}

void main() {
  late MemoryIndoorRouteStore store;
  late _RouteWorker worker;

  setUp(() {
    OsmTiles.cacheDisabled = true;
    worker = _RouteWorker();
  });

  Future<ProviderContainer> open(WidgetTester tester, {bool signedIn = true}) async {
    store = MemoryIndoorRouteStore();
    await store.import(_gpx('Seerunde', 20), fileName: 'seerunde.gpx');
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final root = await tester.runAsync(
      () => app(
        onboarded: true,
        overrides: [
          trainerTransportProvider.overrideWithValue(FakeTrainerTransport()),
          heartRateTransportProvider.overrideWithValue(FakeHeartRateTransport()),
          indoorRouteStoreProvider.overrideWithValue(store),
          workerTransportProvider.overrideWithValue(worker.transport),
          if (signedIn) secretsProvider.overrideWithValue(Secrets.memory({SecretKey.accountSession: 's1.lena'})),
        ],
      ),
    ) as UncontrolledProviderScope;
    final container = root.container;
    final settings = container.read(settingsStoreProvider);
    settings.setString(SettingsKeys.workerURL, _worker).ignore();
    if (signedIn) {
      settings.setJson(SettingsKeys.accountProfile, {
        'id': 'a-lena',
        'username': 'lena',
        'displayName': 'Lena',
        'isAdmin': false,
      }).ignore();
      // Das Konto liest die Einstellungen beim Erstellen: neu aufbauen, damit Lena angemeldet ist.
      container.invalidate(accountServiceProvider);
    }
    await tester.pumpWidget(root);
    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.byType(LiquidTabBar)))
        .push(MaterialPageRoute<void>(builder: (_) => const IndoorRoutesScreen()));
    await tester.pumpAndSettle();
    return container;
  }

  Finder row(String key) => find.byKey(ValueKey(key));

  /// Zeile ganz ins Bild holen (nicht unter die Reiterleiste) und antippen.
  Future<void> tapRow(WidgetTester tester, String key) async {
    // Hinweis „gespeichert“ ausblenden lassen (liegt sonst über den Zeilen unten).
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(row(key), 200);
    await tester.ensureVisible(row(key));
    await tester.pumpAndSettle();
    await tester.tap(row(key));
    await tester.pumpAndSettle();
  }

  testWidgets('Geteilte Strecken: eigene teilen, Rennstrecke von Anna laden, „Nur für mich“, Löschen', (tester) async {
    final semantics = tester.ensureSemantics();
    await open(tester);

    // Beim Öffnen wird die schon gespeicherte Seerunde geteilt.
    final seerunde = store.routes.keys.single;
    expect(worker.requests, contains('PUT /v1/routes/${seerunde.id}'));
    expect(store.routes.keys.single.sharedId, seerunde.id);
    expect(worker.routes[seerunde.id]?['title'], 'Seerunde');

    // Annas Strecken stehen unter „Geteilte Strecken“, Roth auch beim Rennen.
    await tester.scrollUntilVisible(row('quads:geteilt:bbbbbbbbbbbbbbbb'), 200);
    expect(find.text('Annas Hausrunde'), findsOneWidget);
    expect(
      find.descendant(of: row('quads:geteilt:bbbbbbbbbbbbbbbb'), matching: find.textContaining('von Anna · ')),
      findsOneWidget,
    );
    await tester.scrollUntilVisible(row('quads:rennen:challenge-roth'), 200);
    expect(
      find.descendant(
        of: row('quads:rennen:challenge-roth'),
        matching: find.textContaining('Langdistanz · Strecke von Anna · '),
      ),
      findsOneWidget,
    );
    await _guidelines(tester);

    // Rennen antippen: lädt Annas Strecke statt der Seite des Veranstalters und öffnet sie.
    await tapRow(tester, 'quads:rennen:challenge-roth');
    expect(worker.requests, contains('GET /v1/routes/aaaaaaaaaaaaaaaa'));
    expect(store.downloads, isEmpty);
    expect(find.byType(IndoorRouteDetailScreen), findsOneWidget);
    final roth = store.routes.keys.firstWhere((saved) => saved.courseId == 'challenge-roth');
    expect(roth.sharedId, 'aaaaaaaaaaaaaaaa');
    expect(roth.sharedBy, 'Anna');
    await tester.scrollUntilVisible(row('quads:geteilt-von'), 200);
    expect(find.text('Geteilt von Anna'), findsOneWidget);
    expect(row('quads:nur-fuer-mich'), findsNothing);
    Navigator.of(tester.element(find.byType(IndoorRouteDetailScreen))).pop();
    await tester.pumpAndSettle();
    // Nicht noch einmal geteilt (gehört Anna).
    expect(worker.requests.where((request) => request.startsWith('PUT')), hasLength(1));

    // Roth ist jetzt gespeichert und fehlt unter „Geteilte Strecken“.
    expect(row('quads:geteilt:aaaaaaaaaaaaaaaa'), findsNothing);
    await tester.scrollUntilVisible(row('quads:rennen:challenge-roth'), 200);
    expect(
      find.descendant(of: row('quads:rennen:challenge-roth'), matching: find.textContaining('Strecke gespeichert')),
      findsOneWidget,
    );

    // Seerunde: „Nur für mich“ nimmt sie vom Server, aus schaltet sie wieder frei.
    tester.state<ScrollableState>(find.byType(Scrollable).first).position.jumpTo(0);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tapRow(tester, 'quads:strecke:${seerunde.id}');
    await tester.scrollUntilVisible(row('quads:nur-fuer-mich'), 200);
    await tester.ensureVisible(row('quads:nur-fuer-mich'));
    await tester.pumpAndSettle();
    expect(find.text('Alle mit AIronLudi-Konto sehen und fahren sie'), findsOneWidget);
    await tester.tap(row('quads:nur-fuer-mich'));
    await tester.pumpAndSettle();
    expect(worker.requests, contains('DELETE /v1/routes/${seerunde.id}'));
    expect(worker.routes.containsKey(seerunde.id), isFalse);
    expect(find.text('Nur auf diesem Telefon'), findsOneWidget);
    final private = store.routes.keys.firstWhere((saved) => saved.id == seerunde.id);
    expect(private.private, isTrue);
    expect(private.sharedId, isNull);

    await tester.tap(row('quads:nur-fuer-mich'));
    await tester.pumpAndSettle();
    expect(worker.requests.where((request) => request == 'PUT /v1/routes/${seerunde.id}'), hasLength(2));
    expect(find.text('Alle mit AIronLudi-Konto sehen und fahren sie'), findsOneWidget);

    // Löschen nimmt die geteilte Strecke auch für alle anderen weg.
    await tapRow(tester, 'quads:strecke-loeschen');
    expect(find.textContaining('auch für alle anderen nicht mehr zu sehen'), findsOneWidget);
    await tester.tap(find.text('Löschen'));
    await tester.pumpAndSettle();
    expect(worker.requests.where((request) => request == 'DELETE /v1/routes/${seerunde.id}'), hasLength(2));
    expect(store.routes.keys.map((saved) => saved.id), isNot(contains(seerunde.id)));
    semantics.dispose();
  });

  testWidgets('Geteilte Strecke ohne Rennen laden; Löschen entfernt sie nur hier', (tester) async {
    await open(tester);
    await tapRow(tester, 'quads:geteilt:bbbbbbbbbbbbbbbb');
    expect(find.byType(IndoorRouteDetailScreen), findsOneWidget);
    final hausrunde = store.routes.keys.firstWhere((saved) => saved.sharedId == 'bbbbbbbbbbbbbbbb');
    expect(hausrunde.title, 'Annas Hausrunde');
    expect(hausrunde.courseId, isNull);
    expect(hausrunde.heights, RouteHeights.file);

    // Löschen entfernt Annas Strecke nur hier.
    await tapRow(tester, 'quads:strecke-loeschen');
    expect(find.textContaining('auch für alle anderen'), findsNothing);
    await tester.tap(find.text('Löschen'));
    await tester.pumpAndSettle();
    expect(worker.requests.where((request) => request.startsWith('DELETE')), isEmpty);
    expect(worker.routes.containsKey('bbbbbbbbbbbbbbbb'), isTrue);
  });

  testWidgets('Zurück in die App: schon gespeicherte Strecken werden geteilt, ohne die Strecken zu öffnen', (
    tester,
  ) async {
    await open(tester);
    // Eine Datei, die schon vor dem Teilen auf dem Telefon lag (ohne Höhen).
    final old = await store.import(
      Uint8List.fromList(
        utf8.encode(
          '<gpx><trk><name>Alte Runde</name><trkseg>'
          '${[for (var i = 0; i < 12; i++) '<trkpt lat="${52 + i * 0.001}" lon="8"/>'].join()}'
          '</trkseg></trk></gpx>',
        ),
      ),
      fileName: 'alt.gpx',
    );
    expect(old.heights, RouteHeights.none);
    expect(worker.requests, isNot(contains('PUT /v1/routes/${old.id}')));

    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    // Die Schritte beim Zurückkehren lesen und schreiben die Datenbank (echte Ein-/Ausgabe).
    for (var i = 0; i < 20 && !worker.requests.contains('PUT /v1/routes/${old.id}'); i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle();
    expect(worker.requests, contains('PUT /v1/routes/${old.id}'));
    expect(worker.routes[old.id]?['elevations'], '');
    expect(store.routes.keys.firstWhere((saved) => saved.id == old.id).sharedId, old.id);
  });

  testWidgets('Ohne Konto: Hinweis zum Anmelden, nichts wird geteilt', (tester) async {
    await open(tester, signedIn: false);
    await tester.scrollUntilVisible(
      find.text('Mit einem Konto siehst du die Strecken der anderen und teilst deine.'),
      200,
    );
    expect(worker.requests, isEmpty);
    expect(store.routes.keys.single.sharedId, isNull);
  });
}
