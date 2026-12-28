import 'dart:convert';
import 'dart:io';

import 'package:aironludi/data/db/database.dart';
import 'package:aironludi/data/secure/secret_store.dart';
import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/services/ai/ai_client.dart';
import 'package:aironludi/services/http/http_transport.dart';
import 'package:aironludi/services/routing/worker_routing.dart';
import 'package:coach_core/coach_core.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

const _update = bool.fromEnvironment('UPDATE_FIXTURES');
final _fixture = File(p.join('worker', 'test', 'fixtures', 'app-routing-requests.json'));

const _start = GeoPoint(52.52, 13.405);
const _end = GeoPoint(52.53, 13.42);

Future<List<Object?>> _appRequests() async {
  final db = CoachDatabase(NativeDatabase.memory());
  final settings = await SettingsStore.open(db);
  await settings.setString(SettingsKeys.workerURL, 'https://w.example');
  final sent = <String>{};
  final ai = AIClient(
    secrets: Secrets.memory({}),
    settings: settings,
    transport: FakeHttpTransport((request) {
      final body = jsonDecode(utf8.decode(request.body!)) as Map<String, Object?>;
      sent.add(jsonEncode({'operation': request.url.pathSegments.last, 'body': body}));
      final canal = {
        'tags': {'waterway': 'canal'},
        'geometry': [
          for (var step = 0; step <= 20; step++) {'lat': 52.521, 'lon': 13.39 + step / 500},
        ],
      };
      return HttpResponse(
        200,
        utf8.encode(
          jsonEncode({
            'elements': [if (body['kind'] == 'area') canal],
          }),
        ),
      );
    }),
  );
  final worker = WorkerRouting(ai, interval: Duration.zero);

  Future<void> ask(Future<Object?> Function() action) async {
    try {
      await action();
    } on RoutingUnavailable {
      return;
    } on NoRouteFound {
      return;
    }
  }

  final engine = WorkerRoutingEngine(worker);
  final wishes = [
    <RoutePreference>{},
    for (final wish in RoutePreference.values) {wish},
    RoutePreference.values.toSet(),
  ];
  final stroke = [for (var step = 0; step < FreehandStroke.maxWaypoints; step++) GeoPoint(52.5 + step / 500, 13.4)];
  for (final discipline in RouteDiscipline.values) {
    for (final variant in RouteVariant.values) {
      for (final preferences in wishes) {
        await ask(
          () => engine.route(
            const [_start, _end],
            discipline: discipline,
            variant: variant,
            preferences: preferences,
            elevationGain: 150,
            distanceMeters: 9000,
          ),
        );
      }
    }
    await ask(() => engine.route(stroke, discipline: discipline, variant: RouteVariant.balanced));
    await ask(() => engine.route(stroke.sublist(0, 10), discipline: discipline, variant: RouteVariant.balanced));
    for (final preferences in wishes) {
      await ask(() => WorkerFeatureSource(worker).features(_start, 20000, preferences, discipline: discipline));
    }
    await ask(() => WorkerSurfaceSource(worker).surface(const [_start, _end], discipline: discipline));
    for (final language in AppLanguage.values) {
      L10n.language = language;
      await ask(() => WorkerDirectionsSource(worker).directions(const [_start, _end], discipline: discipline));
      await ask(() => WorkerPlaceSearch(worker).search('Am Markt 5', near: _start));
    }
    L10n.language = AppLanguage.german;
  }
  await ask(() => engine.elevations(const [_start, _end]));
  await ask(() => WorkerPlaceSearch(worker).search('Hafen'));
  for (final meters in [2000.0, 500000.0]) {
    final route = [_start, Geo.destination(_start, 180, meters)];
    await ask(() => WorkerPoiSource(worker).pois(route, kinds: PoiKind.values.toSet()));
  }
  await settings.close();
  await db.close();
  return [for (final request in sent) jsonDecode(request)];
}

void main() {
  test('Kartenanfragen der App stehen in der Datei, die der Worker prüft (sonst UPDATE_FIXTURES=true)', () async {
    final requests = await _appRequests();
    expect(
      {for (final request in requests) (request! as Map<String, Object?>)['operation']},
      {for (final operation in MapOperation.values) operation.name},
    );
    if (_update) {
      await _fixture.parent.create(recursive: true);
      await _fixture.writeAsString('${jsonEncode(requests)}\n');
    }
    expect(requests, jsonDecode(await _fixture.readAsString()));
  });
}
