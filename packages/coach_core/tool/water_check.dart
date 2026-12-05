// Echttest „Am Wasser“ gegen die öffentlichen Dienste (Overpass, Valhalla), läuft in CI (`routing-live.yml`) und von
// Hand:
//   cd packages/coach_core && dart run tool/water_check.dart
// Je Ort (öffentliche Orte an Kanälen und Flüssen, nicht der Wohnort von jemandem): Abfrage an alle Overpass-Server
// mit Dauer, Größe und Fehlermeldung, Uferpunkte und Einstiege ans Wasser, dann drei 10-km-Rundwege mit Valhalla und
// ihr Anteil am Wasser. Ergebnisse als GitHub-Annotationen (`::notice`), damit sie ohne Actions-API lesbar sind.
// Schlägt nie fehl (öffentliche Dienste sind wechselhaft) – es geht um die Zahlen.
import 'dart:convert';
import 'dart:io';

import 'package:coach_core/coach_core.dart';

const _userAgent = 'AIronLudi-Routenplaner/1.0 (CI-Pruefung)';
final _client = HttpClient()
  ..userAgent = _userAgent
  ..connectionTimeout = const Duration(seconds: 20);
const _timeout = Duration(seconds: 60);

const _places = [
  ('Berlin Landwehrkanal', GeoPoint(52.4960, 13.4180)),
  ('Münster Dortmund-Ems-Kanal', GeoPoint(51.9550, 7.6450)),
  ('Gelsenkirchen Rhein-Herne-Kanal', GeoPoint(51.5300, 7.0800)),
  ('Hannover Leine', GeoPoint(52.3700, 9.7100)),
];

Future<(int, String)> _post(Uri uri, String body, {String type = 'application/json'}) async {
  final request = await _client.postUrl(uri);
  request.headers.contentType = ContentType.parse(type);
  request.write(body);
  final response = await request.close().timeout(_timeout);
  return (response.statusCode, await response.transform(utf8.decoder).join().timeout(_timeout));
}

Future<void> _pause([int milliseconds = 1300]) => Future<void>.delayed(Duration(milliseconds: milliseconds));

void _notice(String title, String message) {
  stdout.writeln('::notice title=$title::${message.replaceAll('\n', '%0A')}');
}

String _short(String text) {
  final plain = text.replaceAll(RegExp('<[^>]*>'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  return plain.length > 160 ? plain.substring(0, 160) : plain;
}

/// Overpass-Abfrage an einen Server: (Zusammenfassung, Ergebnis oder null).
Future<(String, RouteFeatures?)> _overpass(Uri server, String query) async {
  final watch = Stopwatch()..start();
  try {
    final (status, text) = await _post(
      server,
      'data=${Uri.encodeQueryComponent(query)}',
      type: 'application/x-www-form-urlencoded',
    );
    final seconds = (watch.elapsedMilliseconds / 100).round() / 10;
    final head = '${server.host}: $status, $seconds s, ${(text.length / 1024).round()} KB';
    if (status != 200) return ('$head – ${_short(text)}', null);
    Object? json;
    try {
      json = jsonDecode(text);
    } on FormatException {
      return ('$head – kein JSON: ${_short(text)}', null);
    }
    final remark = json is Map ? json['remark'] : null;
    final elements = json is Map && json['elements'] is List ? json['elements'] as List : const <Object?>[];
    final nodes = elements.where((element) => element is Map && element['type'] == 'node').length;
    final ways = elements.where((element) => element is Map && element['type'] == 'way').length;
    final found = OverpassFormat.parse(json);
    return (
      '$head, $nodes Knoten, $ways Gewässerlinien → ${found.attractors.length} Punkte'
          '${remark != null ? ' – Hinweis: ${_short('$remark')}' : ''}',
      remark != null && '$remark'.contains('error') ? null : found,
    );
  } on Object catch (error) {
    return ('${server.host}: Fehler nach ${watch.elapsed.inSeconds} s – $error', null);
  }
}

/// Valhalla mit Pause zwischen den Anfragen.
final class _LiveValhalla implements RoutingBackend {
  int requests = 0;

  @override
  Future<RoutedPath> route(
    List<GeoPoint> waypoints, {
    required RouteDiscipline discipline,
    required RouteVariant variant,
    double? elevationGain,
    double? distanceMeters,
    Set<RoutePreference> preferences = const {},
  }) async {
    await _pause(1200);
    requests++;
    final body = ValhallaFormat.routeBody(
      waypoints,
      discipline: discipline,
      variant: variant,
      elevationGain: elevationGain,
      distanceMeters: distanceMeters,
      preferences: preferences,
    );
    final (status, text) = await _post(ValhallaFormat.routeUri, jsonEncode(body));
    if (status >= 500) throw RoutingUnavailable('Status $status');
    return ValhallaFormat.parseRoute(jsonDecode(text));
  }

  @override
  Future<List<double?>> elevations(List<GeoPoint> points) async => List.filled(points.length, null);
}

/// Liefert immer das schon geladene Ergebnis.
final class _Fixed implements RouteFeatureSource {
  _Fixed(this.found);

  final RouteFeatures found;

  @override
  Future<RouteFeatures> features(
    GeoPoint center,
    double radiusMeters,
    Set<RoutePreference> preferences, {
    RouteDiscipline discipline = RouteDiscipline.run,
  }) async => found;
}

Future<void> main() async {
  for (final (name, start) in _places) {
    final request = RouteRequest(
      discipline: RouteDiscipline.run,
      shape: RouteShape.loop,
      start: start,
      distanceMeters: 10000,
      preferences: const {RoutePreference.water},
    );
    final area = RoutePlanner.searchArea(request);
    final query = OverpassFormat.query(area.center, area.radius, request.preferences);
    final lines = <String>[];
    RouteFeatures? found;
    for (final server in OverpassFormat.uris) {
      final (summary, result) = await _overpass(server, query);
      lines.add(summary);
      stdout.writeln('$name · $summary');
      await _pause(3000);
      if (result != null) {
        found = result;
        break;
      }
    }
    if (found == null) {
      _notice('Wasser $name', [...lines, 'Kein Server lieferte Daten.'].join('\n'));
      continue;
    }
    final course = WaterCourse.of(found, start);
    if (course == null) {
      _notice('Wasser $name', [...lines, 'Keine Uferpunkte (Punkte liegen nicht an den Gewässerlinien).'].join('\n'));
      continue;
    }
    final anchors = course.anchors(start, within: request.distanceMeters * WaterLoop.reachShare);
    lines.add(
      '${course.points.length} Uferpunkte, ${anchors.length} Einstiege, nächster '
      '${anchors.isEmpty ? '–' : '${Geo.distance(start, course.points[anchors.first]).round()} m'} vom Start',
    );
    for (var variant = 0; variant < 3; variant++) {
      final loop = WaterLoop.plan(course, start: start, distanceMeters: request.distanceMeters, variant: variant);
      if (loop == null) {
        lines.add('Variante $variant: kein Ufer mit genug Länge');
        continue;
      }
      final waypoints = loop.waypoints(loop.initialLength(request.distanceMeters));
      lines.add(
        'Variante $variant: ${waypoints.length} Wegpunkte, Ufer ${Geo.length(waypoints.sublist(1, waypoints.length - 1)).round()} m',
      );
    }
    final backend = _LiveValhalla();
    final watch = Stopwatch()..start();
    try {
      final notices = <String>[];
      final routes = await RoutePlanner(
        backend,
        features: _Fixed(found),
      ).generate(request, username: 'test', onNotice: notices.add);
      for (final route in routes) {
        lines.add(
          '${route.variant.label}: ${(route.stats.distanceMeters / 100).round() / 10} km, '
          '${((route.preferenceShare ?? 0) * 100).round()} % am Wasser',
        );
      }
      lines.addAll(notices);
      lines.add('${backend.requests} Router-Anfragen, ${watch.elapsed.inSeconds} s');
    } on Object catch (error) {
      lines.add('Planer: $error');
    }
    _notice('Wasser $name', lines.join('\n'));
    for (final line in lines) {
      stdout.writeln('$name · $line');
    }
  }
  _client.close();
}
