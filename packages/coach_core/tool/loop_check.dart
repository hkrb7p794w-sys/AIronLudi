// Echttest für Rundwege im Wald und am Wasser gegen die öffentlichen Dienste (nur von Hand, nicht Teil der CI):
//   cd packages/coach_core && dart run tool/loop_check.dart --out <Ordner> [--place <Name>,<Breite>,<Länge>]
//     [--shape loop|laps|outAndBack] [--km 10] [--wish nature|water|mix|both] [--discipline run] [--seed 0] [--brouter <URL>] [--server <Overpass-URL>]
// Plant wie die App (BRouter zuerst, Valhalla als Ausweich) und schreibt je Vorschlag eine JSON-Datei mit der Linie.
// Antworten der Dienste bleiben im Ordner liegen, damit wiederholte Läufe die Server schonen.
import 'dart:convert';
import 'dart:io';

import 'package:coach_core/coach_core.dart';

const _userAgent = 'AIronLudi-Routenplaner/1.0 (Flutter)';
final _client = HttpClient()
  ..userAgent = _userAgent
  ..connectionTimeout = const Duration(seconds: 20);

Future<(int, String)> _send(Uri uri, {String? body, String type = 'application/json'}) async {
  final request = body == null ? await _client.getUrl(uri) : await _client.postUrl(uri);
  if (body != null) {
    request.headers.contentType = ContentType.parse(type);
    request.write(body);
  }
  final response = await request.close().timeout(const Duration(seconds: 90));
  return (response.statusCode, await response.transform(const Utf8Decoder(allowMalformed: true)).join());
}

int _hash(String text) => text.codeUnits.fold(7, (value, unit) => (value * 31 + unit) & 0x3fffffffffff);

Future<void> _pause(int milliseconds) => Future<void>.delayed(Duration(milliseconds: milliseconds));

/// BRouter bei Natur-Wunsch zuerst, sonst Valhalla – wie `FallbackRoutingBackend` der App.
final class _Live implements RoutingBackend {
  _Live(this.folder, this.router);

  /// Eigener BRouter (`--brouter http://127.0.0.1:17777`) statt brouter.de, ohne Pausen.
  final Uri? router;

  final Directory folder;
  int requests = 0;
  int fallbacks = 0;

  @override
  Future<RoutedPath> route(
    List<GeoPoint> waypoints, {
    required RouteDiscipline discipline,
    required RouteVariant variant,
    double? elevationGain,
    double? distanceMeters,
    Set<RoutePreference> preferences = const {},
  }) async {
    requests++;
    if (BRouterFormat.prefersNature(variant, preferences)) {
      var uri = BRouterFormat.uri(waypoints, discipline: discipline, variant: variant, preferences: preferences);
      if (router case final router?) uri = uri.replace(scheme: router.scheme, host: router.host, port: router.port);
      final file = File('${folder.path}/brouter_${_hash('$uri')}.json');
      if (file.existsSync()) return _log(waypoints, variant, BRouterFormat.parse(file.readAsStringSync()));
      for (var attempt = 0; attempt < 2; attempt++) {
        if (router == null) await _pause(attempt == 0 ? 2000 : 3500);
        final (status, text) = await _send(uri);
        if (status == 200) {
          file.writeAsStringSync(text);
          return _log(waypoints, variant, BRouterFormat.parse(text));
        }
        if (!BRouterFormat.isBusy(status, text)) break;
      }
      fallbacks++;
    }
    await _pause(1100);
    final body = ValhallaFormat.routeBody(
      waypoints,
      discipline: discipline,
      variant: variant,
      elevationGain: elevationGain,
      distanceMeters: distanceMeters,
      preferences: preferences,
    );
    final (status, text) = await _send(ValhallaFormat.routeUri, body: jsonEncode(body));
    if (status >= 500) throw RoutingUnavailable('Status $status');
    return ValhallaFormat.parseRoute(jsonDecode(text));
  }

  RoutedPath _log(List<GeoPoint> waypoints, RouteVariant variant, RoutedPath path) {
    final cut = RouteSpurs.remove(path.points);
    stdout.writeln(
      '    ${variant.rawValue}: ${waypoints.length} Wegpunkte, Luftlinie ${Geo.length(waypoints).round()} m → '
      '${path.distanceMeters.round()} m, ohne Stiche ${Geo.length(cut).round()} m',
    );
    return path;
  }

  @override
  Future<List<double?>> elevations(List<GeoPoint> points) async => List.filled(points.length, null);
}

final class _CachedOverpass implements RouteFeatureSource {
  _CachedOverpass(this.server, this.folder);

  final Uri server;
  final Directory folder;

  @override
  Future<RouteFeatures> features(
    GeoPoint center,
    double radiusMeters,
    Set<RoutePreference> preferences, {
    RouteDiscipline discipline = RouteDiscipline.run,
  }) => OverpassFormat.load(_ask, center, radiusMeters, preferences, discipline: discipline);

  Future<RouteFeatures> _ask(String query) async {
    final file = File('${folder.path}/overpass_${_hash(query)}.json');
    if (!file.existsSync()) {
      final watch = Stopwatch()..start();
      Future<(int, String)> ask() =>
          _send(server, body: 'data=${Uri.encodeQueryComponent(query)}', type: 'application/x-www-form-urlencoded');
      var (status, text) = await ask();
      for (var retry = 0; retry < 12 && status != 200; retry++) {
        await _pause(4000);
        (status, text) = await ask();
      }
      stdout.writeln('  Overpass $status, ${text.length ~/ 1024} KB, ${watch.elapsedMilliseconds} ms');
      if (status != 200 || !text.trimLeft().startsWith('{')) throw RoutingUnavailable('Overpass: Status $status');
      file.writeAsStringSync(text);
    }
    return OverpassFormat.parse(jsonDecode(file.readAsStringSync()));
  }
}

Future<void> main(List<String> args) async {
  String option(String name, String fallback) {
    final index = args.indexOf('--$name');
    return index < 0 || index + 1 >= args.length ? fallback : args[index + 1];
  }

  final [name, latitude, longitude] = option('place', 'Gelsenkirchen,51.5300,7.0800').split(',');
  final wish = option('wish', 'nature');
  final kilometers = double.parse(option('km', '10'));
  final out = Directory(option('out', Directory.systemTemp.path))..createSync(recursive: true);
  final request = RouteRequest(
    discipline: RouteDiscipline.values.byName(option('discipline', 'run')),
    shape: RouteShape.values.byName(option('shape', 'loop')),
    start: GeoPoint(double.parse(latitude), double.parse(longitude)),
    distanceMeters: kilometers * 1000,
    preferences: switch (wish) {
      'water' => {RoutePreference.water},
      'both' => {RoutePreference.nature, RoutePreference.water},
      'mix' => {},
      _ => {RoutePreference.nature},
    },
  );
  final backend = _Live(out, args.contains('--brouter') ? Uri.parse(option('brouter', '')) : null);
  final source = _CachedOverpass(Uri.parse(option('server', '${OverpassFormat.uri}')), out);
  final watch = Stopwatch()..start();
  try {
    final routes = await RoutePlanner(backend, features: source).generate(
      request,
      username: 'test',
      seed: int.parse(option('seed', '0')),
      onNotice: (notice) => stdout.writeln('  Hinweis: $notice'),
    );
    for (final route in routes) {
      final share = route.preferenceShare;
      stdout.writeln(
        '$name $wish ${route.variant.rawValue}: ${RouteFormat.distance(route.stats.distanceMeters)}, ${route.headline}, '
        'Wunsch ${share == null ? '–' : '${(share * 100).round()} %'}, '
        'doppelt ${(RouteScore.overlap(route.points) * 100).round()} %, ${route.engine}',
      );
      File('${out.path}/${name}_${wish}_${kilometers.round()}_${route.variant.rawValue}.json').writeAsStringSync(
        jsonEncode([
          for (final point in route.points) [point.latitude, point.longitude],
        ]),
      );
    }
  } on Object catch (error) {
    stdout.writeln('$name $wish: $error');
  }
  stdout.writeln(
    '  ${backend.requests} Anfragen, ${backend.fallbacks}× Valhalla statt BRouter, ${watch.elapsed.inSeconds} s',
  );
  _client.close();
}
