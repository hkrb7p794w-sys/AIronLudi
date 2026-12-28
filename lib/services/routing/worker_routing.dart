import 'dart:convert';

import 'package:coach_core/coach_core.dart';

import '../ai/ai_client.dart';
import 'routing_service.dart';

final class WorkerRouting {
  WorkerRouting(this._ai, {String server = '', Duration interval = const Duration(milliseconds: 700)})
    : _server = server.isEmpty ? null : server,
      _gates = {for (final group in MapGroup.values) group: RateGate(interval)};

  final AIClient _ai;
  final String? _server;
  final Map<MapGroup, RateGate> _gates;

  Future<MapServices>? _asking;

  Future<MapServices> services() => _asking ??= _askServices().whenComplete(() => _asking = null);

  Future<MapServices> _askServices() async => MapServices.fromHealth(
    _decode(
      await _ai.send(
        'v1/health',
        method: 'GET',
        auth: AIAuth.none,
        server: _server,
        timeout: const Duration(seconds: 8),
      ),
    ),
  );

  Future<Object?> ask(
    MapOperation operation,
    Map<String, Object?> body, {
    Duration timeout = const Duration(seconds: 40),
  }) => _gates[operation.group]!.run(() async {
    try {
      return _decode(
        await _ai.send(
          operation.path,
          method: 'POST',
          body: utf8.encode(jsonEncode(body)),
          auth: AIAuth.none,
          server: _server,
          timeout: timeout,
        ),
      );
    } on AIHttpError catch (error) {
      final refused = operation == MapOperation.route && error.code == 'bad_request';
      if (error.code == 'no_route' || refused) throw NoRouteFound(error.message);
      if (error.code != 'rate_limited') throw RoutingUnavailable(error.message, saysWhatToDo: true);
      const pause = Duration(seconds: 20);
      _gates[operation.group]!.backOff(pause);
      throw RoutingUnavailable(error.message, retryAfter: pause, saysWhatToDo: true);
    } on AIClientError catch (error) {
      throw RoutingUnavailable(error.message, saysWhatToDo: true);
    }
  });

  static Object? _decode(List<int> body) {
    try {
      return jsonDecode(utf8.decode(body));
    } on FormatException {
      return null;
    }
  }
}

final class _Remembered<T> {
  _Remembered(this._capacity);

  final int _capacity;
  final Map<String, T> _values = {};

  Future<T> of(String key, Future<T> Function() load) async {
    if (_values[key] case final known?) return known;
    final value = await load();
    if (_values.length >= _capacity) _values.remove(_values.keys.first);
    return _values[key] = value;
  }
}

final class WorkerRoutingEngine implements RoutingEngine {
  WorkerRoutingEngine(this._worker);

  final WorkerRouting _worker;

  @override
  String get name => 'Worker';

  @override
  bool get supportsElevation => true;

  @override
  Future<RoutedPath> route(
    List<GeoPoint> waypoints, {
    required RouteDiscipline discipline,
    required RouteVariant variant,
    double? elevationGain,
    double? distanceMeters,
    Set<RoutePreference> preferences = const {},
  }) async {
    final parts = [
      for (final part in WorkerRoutingFormat.routeParts(waypoints))
        ValhallaFormat.parseRoute(
          await _worker.ask(
            MapOperation.route,
            ValhallaFormat.routeBody(
              part,
              discipline: discipline,
              variant: variant,
              elevationGain: elevationGain,
              distanceMeters: distanceMeters,
              preferences: preferences,
            ),
          ),
        ),
    ];
    if (parts.length == 1) return parts.single;
    return RoutedPath(
      points: [...parts.first.points, for (final part in parts.skip(1)) ...part.points.skip(1)],
      distanceMeters: parts.fold(0, (sum, part) => sum + part.distanceMeters),
      engine: parts.first.engine,
    );
  }

  @override
  Future<List<double?>> elevations(List<GeoPoint> points) async => ValhallaFormat.parseHeight(
    await _worker.ask(MapOperation.height, ValhallaFormat.heightBody(points)),
    points.length,
  );
}

final class WorkerPlaceSearch implements PlaceSearch {
  WorkerPlaceSearch(this._worker);

  final WorkerRouting _worker;
  final _known = _Remembered<List<Place>>(50);

  @override
  Future<List<Place>> search(String query, {GeoPoint? near, bool typing = false}) async {
    if (GeocodingFormat.coordinates(query) case final point?) {
      return [Place(title: tr('Koordinaten'), detail: query.trim(), point: point)];
    }
    final text = GeocodingFormat.normalized(query);
    if (text == null) return const [];
    final body = WorkerRoutingFormat.places(text, near: near);
    return _known.of(
      jsonEncode(body),
      () async => GeocodingFormat.parsePhoton(
        await _worker.ask(MapOperation.places, body, timeout: const Duration(seconds: 15)),
      ),
    );
  }
}

final class WorkerFeatureSource implements RouteFeatureSource {
  WorkerFeatureSource(this._worker);

  final WorkerRouting _worker;
  final _known = _Remembered<RouteFeatures>(20);

  Future<RouteFeatures> _ask(Map<String, Object?> body) => _known.of(
    jsonEncode(body),
    () async =>
        OverpassFormat.parse(await _worker.ask(MapOperation.features, body, timeout: OverpassFeatureSource.timeout)),
  );

  @override
  Future<RouteFeatures> features(
    GeoPoint center,
    double radiusMeters,
    Set<RoutePreference> preferences, {
    RouteDiscipline discipline = RouteDiscipline.run,
  }) async {
    final area = WorkerRoutingFormat.area(center, radiusMeters, preferences, discipline: discipline);
    if (area == null) return RouteFeatures.empty;
    final first = await _ask(area);
    if (!preferences.contains(RoutePreference.water)) return first;
    final lines = OverpassFormat.shoreLines(first.water, center, radiusMeters);
    if (lines.isEmpty) return first;
    return OverpassFormat.withShore(first, await _ask(WorkerRoutingFormat.shore(lines)));
  }
}

final class WorkerPoiSource implements RoutePoiSource {
  WorkerPoiSource(this._worker);

  final WorkerRouting _worker;
  final _known = _Remembered<List<RoutePoi>>(30);

  @override
  Future<List<RoutePoi>> pois(List<GeoPoint> route, {required Set<PoiKind> kinds}) async {
    if (route.length < 2 || kinds.isEmpty) return const [];
    final found = <RoutePoi>{};
    for (final body in WorkerRoutingFormat.pois(route, kinds)) {
      found.addAll(
        await _known.of(jsonEncode(body), () async => PoiFormat.parse(await _worker.ask(MapOperation.features, body))),
      );
    }
    return PoiFormat.along(route, found.toList());
  }
}

Future<List<T>> _perChunk<T>(
  List<GeoPoint> points,
  Future<T> Function(List<GeoPoint> chunk, double lengthMeters, double offsetMeters) load,
) async {
  final results = <T>[];
  var offset = 0.0;
  for (final chunk in ValhallaTraceFormat.chunks(points)) {
    final length = Geo.length(chunk);
    results.add(await load(chunk, length, offset));
    offset += length;
  }
  return results;
}

String _lineKey(List<GeoPoint> points, RouteDiscipline discipline) =>
    '${discipline.rawValue}|${Geo.encodePolyline(points)}';

final class WorkerSurfaceSource implements RouteSurfaceSource {
  WorkerSurfaceSource(this._worker);

  final WorkerRouting _worker;
  final _known = _Remembered<RouteSurface>(30);

  @override
  Future<RouteSurface> surface(List<GeoPoint> points, {required RouteDiscipline discipline}) async {
    if (points.length < 2) return RouteSurface.empty;
    return _known.of(_lineKey(points, discipline), () async {
      final chunks = await _perChunk(
        points,
        (chunk, length, offset) async => ValhallaTraceFormat.parse(
          await _worker.ask(MapOperation.surface, ValhallaTraceFormat.body(chunk, discipline: discipline)),
          lengthMeters: length,
          offsetMeters: offset,
        ),
      );
      return RouteSurface([for (final segments in chunks) ...segments]);
    });
  }
}

final class WorkerDirectionsSource implements RouteDirectionsSource {
  WorkerDirectionsSource(this._worker);

  final WorkerRouting _worker;
  final _known = _Remembered<RouteDirections>(20);

  @override
  Future<RouteDirections> directions(List<GeoPoint> points, {required RouteDiscipline discipline}) async {
    if (points.length < 2) return RouteDirections.empty;
    return _known.of(_lineKey(points, discipline), () async {
      final chunks = await _perChunk(
        points,
        (chunk, length, offset) async => ValhallaDirectionsFormat.parse(
          await _worker.ask(MapOperation.directions, ValhallaDirectionsFormat.body(chunk, discipline: discipline)),
          lengthMeters: length,
          offsetMeters: offset,
        ),
      );
      return RouteDirections(ValhallaDirectionsFormat.joined(chunks), fromStreetData: true);
    });
  }
}

final class NoWatchNetwork implements WatchNetworkSource {
  const NoWatchNetwork();

  @override
  Future<OsmWays> network(List<List<GeoPoint>> lines, {double radius = WatchNetworkFormat.corridorMeters}) =>
      Future.error(RoutingUnavailable(tr('Dieser Kartendienst ist nicht eingerichtet.')));
}
