// Echttest „Am Wasser“ gegen die öffentlichen Dienste (Overpass, Valhalla), läuft in CI (`routing-live.yml`) und von
// Hand:
//   cd packages/coach_core && dart run tool/water_check.dart
//   dart run tool/water_check.dart --server https://overpass.osm.ch/api/interpreter --place Zürich,47.378,8.532
// Je Ort (öffentliche Orte an Kanälen und Flüssen, nicht der Wohnort von jemandem): beide Overpass-Abfragen
// (Gewässer, dann Wege an den Ufern) mit Dauer, Größe und Fehlermeldung, beim ersten Server, der antwortet;
// Uferpunkte und Einstiege ans Wasser, dann drei 10-km-Rundwege mit Valhalla und ihr Anteil am Wasser. Ergebnisse als GitHub-Annotationen (`::notice`), damit sie ohne Actions-API lesbar sind.
// Schlägt nie fehl (öffentliche Dienste sind wechselhaft) – es geht um die Zahlen.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:coach_core/coach_core.dart';

const _userAgent = 'AIronLudi-Routenplaner/1.0 (CI-Pruefung)';
final _client = HttpClient()
  ..userAgent = _userAgent
  ..connectionTimeout = const Duration(seconds: 20);
// Wie die App (`OverpassFeatureSource.timeout`).
const _timeout = Duration(seconds: 75);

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

/// Overpass-Abfrage an einen Server; schreibt Dauer, Größe und Inhalt nach [lines], wirft bei Fehlern.
Future<RouteFeatures> _overpass(Uri server, String query, List<String> lines) async {
  final watch = Stopwatch()..start();
  final step = query.contains('->.ws;') ? 'Ufer' : 'Gewässer';
  String head([int? status, String? text]) =>
      '${server.host} $step: ${status ?? '–'}, ${(watch.elapsedMilliseconds / 100).round() / 10} s'
      '${text == null ? '' : ', ${(text.length / 1024).round()} KB, Abfrage ${(query.length / 1024).round()} KB'}';
  try {
    Future<(int, String)> send() =>
        _post(server, 'data=${Uri.encodeQueryComponent(query)}', type: 'application/x-www-form-urlencoded');
    var (status, text) = await send();
    // Wie die App: ausgelastet („at capacity“) oder Fehlerseite statt JSON – nach kurzer Pause bis zu zweimal
    // noch einmal beim selben Server.
    bool busy() =>
        status == 429 || (status >= 502 && status <= 504) || (status == 200 && !text.trimLeft().startsWith('{'));
    for (var retry = 0; retry < 2 && busy(); retry++) {
      lines.add('${head(status, text)} – ${status == 200 ? 'Fehlerseite' : 'ausgelastet'}, noch ein Versuch');
      await _pause(4000);
      (status, text) = await send();
    }
    if (status != 200) throw '${head(status, text)} – ${_short(text)}';
    Object? json;
    try {
      json = jsonDecode(text);
    } on FormatException {
      throw '${head(status, text)} – kein JSON: ${_short(text)}';
    }
    final elements = json is Map && json['elements'] is List ? json['elements'] as List : const <Object?>[];
    final nodes = elements.where((element) => element is Map && element['type'] == 'node').length;
    final ways = elements.where((element) => element is Map && element['type'] == 'way').length;
    final found = OverpassFormat.parse(json);
    lines.add('${head(status, text)}, $nodes Knoten, $ways Gewässerlinien → ${found.attractors.length} Punkte');
    await _pause(2000);
    return found;
  } on RoutingUnavailable catch (error) {
    throw '${head()} – ${error.message}';
  } on TimeoutException {
    throw '${head()} – Zeitüberschreitung';
  } on SocketException catch (error) {
    throw '${head()} – ${error.message}';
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

/// Ohne Argumente die Orte oben gegen [OverpassFormat.uris]; sonst `--server <URL>` und `--place <Name>,<Breite>,<Länge>`
/// (z. B. ein Spiegel mit Teildaten wie overpass.osm.ch und ein Ort in dessen Gebiet).
Future<void> main(List<String> args) async {
  final servers = [
    for (var index = 0; index < args.length - 1; index++)
      if (args[index] == '--server') Uri.parse(args[index + 1]),
  ];
  final places = [
    for (var index = 0; index < args.length - 1; index++)
      if (args[index] == '--place')
        if (args[index + 1].split(',') case [final name, final latitude, final longitude])
          (name, GeoPoint(double.parse(latitude), double.parse(longitude))),
  ];
  for (final (name, start) in places.isEmpty ? _places : places) {
    final request = RouteRequest(
      discipline: RouteDiscipline.run,
      shape: RouteShape.loop,
      start: start,
      distanceMeters: 10000,
      preferences: const {RoutePreference.water},
    );
    final area = RoutePlanner.searchArea(request);
    final lines = <String>[];
    RouteFeatures? found;
    for (final server in servers.isEmpty ? OverpassFormat.uris : servers) {
      try {
        found = await OverpassFormat.load(
          (query) => _overpass(server, query, lines),
          area.center,
          area.radius,
          request.preferences,
        );
        break;
      } on Object catch (error) {
        lines.add('$error');
        await _pause(3000);
      }
    }
    if (found == null) {
      lines.forEach(stdout.writeln);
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
