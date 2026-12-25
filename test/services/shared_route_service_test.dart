import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:aironludi/data/db/database.dart';
import 'package:aironludi/data/secure/secret_store.dart';
import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/services/account/account_service.dart';
import 'package:aironludi/services/ai/ai_client.dart';
import 'package:aironludi/services/http/http_transport.dart';
import 'package:aironludi/services/trainer/indoor_route_store.dart';
import 'package:aironludi/services/trainer/shared_route_service.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

/// GPX nach Norden, je 0,001° (≈ 111 m); ohne [elevations] ohne Höhen.
Uint8List _gpx(String name, {double lat = 50, List<double>? elevations}) => Uint8List.fromList(
  utf8.encode(
    '<gpx><metadata><name>$name</name></metadata><trk><trkseg>'
    '${[for (var i = 0; i < 5; i++) '<trkpt lat="${lat + i * 0.001}" lon="8">${elevations == null ? '' : '<ele>${elevations[i % elevations.length]}</ele>'}</trkpt>'].join()}'
    '</trkseg></trk></gpx>',
  ),
);

void main() {
  late CoachDatabase db;
  late SettingsStore settings;
  late Directory folder;
  late IndoorRouteStore store;
  late List<String> requests;
  late Map<String, Object?> Function(String id, Map<String, Object?> body) answer;
  late int Function(HttpRequest request) status;

  setUp(() async {
    db = CoachDatabase(NativeDatabase.memory());
    settings = await SettingsStore.open(db);
    folder = Directory.systemTemp.createTempSync('shared_routes');
    store = IndoorRouteStore(() async => folder);
    requests = [];
    status = (_) => 200;
    answer = (id, body) => {
      ...body,
      'id': id,
      'by': {'username': 'lena', 'displayName': 'Lena'},
      'mine': true,
    };
  });

  tearDown(() async {
    await settings.close();
    await db.close();
    folder.deleteSync(recursive: true);
  });

  Future<SharedRouteService> service({bool signedIn = true}) async {
    await settings.setString(SettingsKeys.workerURL, 'https://worker.test');
    await settings.setJson(SettingsKeys.accountProfile, {
      'id': 'a-lena',
      'username': 'lena',
      'displayName': 'Lena',
      'isAdmin': false,
    });
    final transport = FakeHttpTransport((request) {
      final path = request.url.path;
      requests.add('${request.method} $path');
      final code = status(request);
      if (code != 200) return HttpResponse(code, utf8.encode(jsonEncode({'error': 'Fehler $code'})));
      final id = path.substring('/v1/routes/'.length);
      final body = request.body == null
          ? const <String, Object?>{}
          : jsonDecode(utf8.decode(request.body!)) as Map<String, Object?>;
      return HttpResponse(200, utf8.encode(jsonEncode({'route': answer(id, body), 'ok': true})));
    });
    final ai = AIClient(
      secrets: Secrets.memory({if (signedIn) SecretKey.accountSession: 's1.lena'}),
      settings: settings,
      transport: transport,
    );
    return SharedRouteService(
      ai: ai,
      account: AccountService(ai: ai, settings: settings, device: 'Test'),
      store: store,
    );
  }

  test('eigene Strecken teilen: alle schon gespeicherten, auch ohne Höhen, einmal, nicht „Nur für mich“', () async {
    final shared = await service();
    final hill = await store.import(_gpx('Hügel', elevations: [100, 110, 120]), fileName: 'h.gpx');
    final private = await store.import(_gpx('Daheim', lat: 51, elevations: [10, 11]), fileName: 'd.gpx');
    await store.update(private.copyWith(private: true));
    final flat = await store.import(_gpx('Flach', lat: 52), fileName: 'f.gpx');
    final bodies = <Map<String, Object?>>[];
    answer = (id, body) {
      bodies.add(body);
      return {
        ...body,
        'id': id,
        'by': {'username': 'lena', 'displayName': 'Lena'},
        'mine': true,
      };
    };

    expect(await shared.shareOwn(), 2);
    expect(requests, unorderedEquals(['PUT /v1/routes/${hill.id}', 'PUT /v1/routes/${flat.id}']));
    final listed = {for (final route in await store.list()) route.title: route};
    expect(listed['Hügel']!.sharedId, hill.id);
    expect(listed['Hügel']!.isOwn, isTrue);
    expect(listed['Daheim']!.sharedId, isNull);
    expect(listed['Flach']!.heights, RouteHeights.none);
    expect(listed['Flach']!.sharedId, flat.id);
    final flatBody = bodies.firstWhere((body) => body['title'] == 'Flach');
    expect((flatBody['elevations'], flatBody['gain']), ('', 0));

    // Schon geteilt: kein zweites Mal.
    expect(await shared.shareOwn(), 0);
    expect(requests, hasLength(2));
  });

  test('älterer Worker ohne geteilte Strecken: Teilen still übersprungen, Liste mit Hinweis', () async {
    final shared = await service();
    await store.import(_gpx('Hügel', elevations: [1, 2]), fileName: 'h.gpx');
    status = (_) => 404;
    expect(await shared.shareOwn(), 0);
    expect((await store.list()).single.needsSharing, isTrue);
    await expectLater(
      shared.list(),
      throwsA(
        isA<AIHttpError>()
            .having((error) => error.code, 'code', SharedRouteService.unsupported)
            .having((error) => error.message, 'message', contains('ab Version 0.9.0')),
      ),
    );
  });

  test('schon von anderen geteilt, gesperrt, kaputt; Netzfehler bricht ab', () async {
    final shared = await service();
    final anna = await store.import(_gpx('Annas', elevations: [1, 2]), fileName: 'a.gpx');
    final blocked = await store.import(_gpx('Gesperrt', lat: 51, elevations: [1, 2]), fileName: 'b.gpx');
    final broken = await store.import(_gpx('Kaputt', lat: 52, elevations: [1, 2]), fileName: 'k.gpx');
    answer = (id, body) => {
      ...body,
      'id': id,
      'title': 'Original',
      'by': {'username': 'anna', 'displayName': 'Anna'},
      'mine': false,
    };
    status = (request) => switch (request.url.path) {
      final path when path.endsWith(blocked.id) => 409,
      final path when path.endsWith(broken.id) => 400,
      _ => 200,
    };
    expect(await shared.shareOwn(), 2);
    final listed = {for (final route in await store.list()) route.id: route};
    expect(listed[anna.id]!.sharedBy, 'Anna');
    expect(listed[anna.id]!.isOwn, isFalse);
    expect(listed[blocked.id]!.sharedBy, '');
    expect(listed[blocked.id]!.sharedId, blocked.id);
    expect(listed[broken.id]!.needsSharing, isTrue, reason: 'beim nächsten Mal noch einmal');

    status = (_) => 500;
    await expectLater(shared.shareOwn(), throwsA(isA<AIHttpError>()));
  });

  test('Store-Ausgabe: neue Strecken bleiben privat, bis man sie teilt; neu geladen bleibt es dabei', () async {
    store = IndoorRouteStore(() async => folder, startsPrivate: true);
    final shared = await service();
    final file = _gpx('Hügel', elevations: [1, 2]);
    final saved = await store.import(file, fileName: 'h.gpx');
    expect(saved.private, isTrue);
    expect(await shared.shareOwn(), 0);
    expect(requests, isEmpty);

    expect((await shared.setPrivate(saved, private: false)).sharedId, saved.id);
    expect(requests, ['PUT /v1/routes/${saved.id}']);
    final again = await store.import(file, fileName: 'h.gpx');
    expect((again.private, again.sharedId), (false, saved.id));
  });

  test('ohne Konto: nichts geteilt; „Nur für mich“ einer geteilten Strecke braucht das Konto', () async {
    final shared = await service(signedIn: false);
    expect(shared.isAvailable, isFalse);
    final saved = await store.import(_gpx('Hügel', elevations: [1, 2]), fileName: 'h.gpx');
    expect(await shared.shareOwn(), 0);
    expect(requests, isEmpty);

    // Ohne geteilte Fassung geht „Nur für mich“ auch ohne Konto.
    expect((await shared.setPrivate(saved, private: true)).private, isTrue);
    final linked = saved.copyWith(sharedId: () => saved.id);
    await expectLater(shared.setPrivate(linked, private: true), throwsA(AIClientError.signedOut));
    // Löschen ohne Konto: nur auf dem Telefon.
    await shared.delete(linked);
    expect(await store.list(), isEmpty);
    expect(requests, isEmpty);
  });

  test('„Nur für mich“, wieder teilen und löschen; schon entfernt gilt als erledigt', () async {
    final shared = await service();
    await store.import(_gpx('Hügel', elevations: [1, 2]), fileName: 'h.gpx');
    await shared.shareOwn();
    var saved = (await store.list()).single;

    status = (request) => request.method == 'DELETE' ? 404 : 200;
    saved = await shared.setPrivate(saved, private: true);
    expect((saved.private, saved.sharedId), (true, null));
    expect(requests.last, 'DELETE /v1/routes/${saved.id}');

    status = (_) => 200;
    saved = await shared.setPrivate(saved, private: false);
    expect((saved.private, saved.sharedId), (false, saved.id));
    expect(requests.last, 'PUT /v1/routes/${saved.id}');

    status = (request) => request.method == 'DELETE' ? 500 : 200;
    await expectLater(shared.delete(saved), throwsA(isA<AIHttpError>()));
    expect(await store.list(), hasLength(1), reason: 'bleibt, bis der Server sie entfernt hat');
    status = (_) => 200;
    await shared.delete(saved);
    expect(await store.list(), isEmpty);
  });
}
