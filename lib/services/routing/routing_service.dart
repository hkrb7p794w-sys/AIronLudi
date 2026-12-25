import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:coach_core/coach_core.dart';

import '../http/http_transport.dart';

/// Ein Router hinter dem Routenplaner (Valhalla oder BRouter).
abstract interface class RoutingEngine {
  String get name;

  bool get supportsElevation;

  Future<RoutedPath> route(
    List<GeoPoint> waypoints, {
    required RouteDiscipline discipline,
    required RouteVariant variant,
    double? elevationGain,
    double? distanceMeters,
    Set<RoutePreference> preferences = const {},
  });

  Future<List<double?>> elevations(List<GeoPoint> points);
}

/// Hält einen Mindestabstand zwischen Anfragen an denselben Dienst ein (öffentliche Server: höchstens etwa eine
/// Anfrage je Sekunde) und reiht gleichzeitige Anfragen nacheinander ein.
final class RateGate {
  RateGate(this.interval, {DateTime Function()? now, Future<void> Function(Duration)? wait})
    : _now = now ?? DateTime.now,
      _wait = wait ?? Future<void>.delayed;

  final Duration interval;
  final DateTime Function() _now;
  final Future<void> Function(Duration) _wait;
  DateTime? _next;
  Future<void> _queue = Future.value();

  /// Pause nach einem 429 („zu viele Anfragen“).
  void backOff(Duration duration) {
    final until = _now().add(duration);
    if (_next == null || until.isAfter(_next!)) _next = until;
  }

  Future<T> run<T>(Future<T> Function() action) {
    final result = _queue.then((_) async {
      final next = _next;
      if (next != null) {
        final delay = next.difference(_now());
        if (delay > Duration.zero) await _wait(delay);
      }
      _next = _now().add(interval);
      return action();
    });
    _queue = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }
}

/// Sendet; bricht die Verbindung ab (Mobilfunk, Funkloch), ein zweiter Versuch nach kurzer Pause. Im Echttest gegen
/// die öffentlichen Dienste kamen solche Abbrüche gelegentlich vor.
Future<HttpResponse> sendWithRetry(
  HttpTransport transport,
  HttpRequest request, {
  Duration pause = const Duration(milliseconds: 600),
}) async {
  try {
    return await transport.send(request);
  } on HttpTransportException {
    await Future<void>.delayed(pause);
    return transport.send(request);
  }
}

/// Gemeinsame HTTP-Behandlung: Status 429/5xx als [RoutingUnavailable] (mit `Retry-After`), fehlende Antwort ebenso.
abstract base class _HttpEngine implements RoutingEngine {
  _HttpEngine(this.transport, {required this.gate});

  final HttpTransport transport;
  final RateGate gate;

  static const userAgent = 'AIronLudi-Routenplaner/1.0 (Flutter)';

  Future<HttpResponse> send(HttpRequest request) => gate.run(() async {
    final HttpResponse response;
    try {
      response = await sendWithRetry(transport, request);
    } on HttpTransportException catch (error) {
      throw RoutingUnavailable(tr('{0} nicht erreichbar: {1}', [name, error.message]));
    }
    if (response.status == 429 || response.status >= 500) {
      final seconds = int.tryParse(response.headers['retry-after'] ?? '');
      final retry = Duration(seconds: seconds ?? (response.status == 429 ? 5 : 2));
      gate.backOff(retry);
      throw RoutingUnavailable(
        response.status == 429
            ? tr('{0}: zu viele Anfragen, bitte kurz warten.', [name])
            : tr('{0} ist gerade gestört.', [name]),
        retryAfter: retry,
      );
    }
    return response;
  });

  static Object? decode(HttpResponse response) {
    try {
      return jsonDecode(utf8.decode(response.body));
    } on FormatException {
      return null;
    }
  }
}

/// Valhalla auf dem Server der FOSSGIS (OSM-Daten, Höhen über `/height`), ohne Schlüssel.
final class ValhallaEngine extends _HttpEngine {
  ValhallaEngine(super.transport, {RateGate? gate}) : super(gate: gate ?? RateGate(const Duration(milliseconds: 1100)));

  @override
  String get name => ValhallaFormat.engineName;

  @override
  bool get supportsElevation => true;

  HttpRequest _post(Uri uri, Map<String, Object?> body) => HttpRequest(
    method: 'POST',
    url: uri,
    headers: const {'Content-Type': 'application/json', 'User-Agent': _HttpEngine.userAgent},
    body: utf8.encode(jsonEncode(body)),
    timeout: const Duration(seconds: 30),
  );

  @override
  Future<RoutedPath> route(
    List<GeoPoint> waypoints, {
    required RouteDiscipline discipline,
    required RouteVariant variant,
    double? elevationGain,
    double? distanceMeters,
    Set<RoutePreference> preferences = const {},
  }) async {
    final response = await send(
      _post(
        ValhallaFormat.routeUri,
        ValhallaFormat.routeBody(
          waypoints,
          discipline: discipline,
          variant: variant,
          elevationGain: elevationGain,
          distanceMeters: distanceMeters,
          preferences: preferences,
        ),
      ),
    );
    final json = _HttpEngine.decode(response);
    if (!response.isSuccess && json == null) {
      throw RoutingUnavailable(tr('{0} antwortet mit Status {1}.', [name, response.status]));
    }
    return ValhallaFormat.parseRoute(json);
  }

  @override
  Future<List<double?>> elevations(List<GeoPoint> points) async {
    final response = await send(_post(ValhallaFormat.heightUri, ValhallaFormat.heightBody(points)));
    if (!response.isSuccess) {
      throw RoutingUnavailable(tr('Höhendaten gerade nicht verfügbar ({0}).', [response.status]));
    }
    return ValhallaFormat.parseHeight(_HttpEngine.decode(response), points.length);
  }
}

/// BRouter (`brouter.de`) als Ausweich-Router; Höhen kommen mit der Strecke.
final class BRouterEngine extends _HttpEngine {
  BRouterEngine(super.transport, {RateGate? gate, Future<void> Function(Duration)? pause})
    : _pause = pause ?? Future<void>.delayed,
      super(gate: gate ?? RateGate(const Duration(milliseconds: 2000)));

  /// Wartezeit vor dem einen weiteren Versuch bei Überlast (brouter.de bremst kurze Folgen von Anfragen mit 403).
  static const busyPause = Duration(seconds: 3);

  final Future<void> Function(Duration) _pause;

  @override
  String get name => BRouterFormat.engineName;

  @override
  bool get supportsElevation => false;

  @override
  Future<RoutedPath> route(
    List<GeoPoint> waypoints, {
    required RouteDiscipline discipline,
    required RouteVariant variant,
    double? elevationGain,
    double? distanceMeters,
    Set<RoutePreference> preferences = const {},
  }) async {
    final request = HttpRequest(
      method: 'GET',
      url: BRouterFormat.uri(waypoints, discipline: discipline, variant: variant, preferences: preferences),
      headers: const {'User-Agent': _HttpEngine.userAgent},
      timeout: const Duration(seconds: 40),
    );
    for (var attempt = 0; ; attempt++) {
      final response = await send(request);
      final body = utf8.decode(response.body, allowMalformed: true);
      if (response.isSuccess) return BRouterFormat.parse(body);
      if (BRouterFormat.isBusy(response.status, body)) {
        // Überlast: einmal kurz warten, dann dem Ausweich-Router überlassen (nicht als „kein Weg“ werten).
        if (attempt == 0) {
          await _pause(busyPause);
          continue;
        }
        throw RoutingUnavailable(
          tr('BRouter ist gerade ausgelastet ({0}).', [response.status]),
          retryAfter: const Duration(seconds: 20),
        );
      }
      throw NoRouteFound(body.trim().isEmpty ? tr('Kein Weg gefunden.') : body.trim());
    }
  }

  @override
  Future<List<double?>> elevations(List<GeoPoint> points) =>
      Future.error(RoutingUnavailable(tr('BRouter liefert keine Höhen einzeln.')));
}

/// Router mit Ausweichen: zuerst Valhalla, bei Störung (nicht bei „kein Weg“) BRouter. Mit Natur-Wunsch („Wald &
/// Natur“, „Am Wasser“, Variante „Im Grünen“) zuerst BRouter, dessen Profile Wald, Wasser und Verkehr kennen
/// ([BRouterFormat.prefersNature]); findet BRouter keinen Weg, versucht es Valhalla. Ein gestörter Router wird
/// für [cooldown] übersprungen. Gleiche Anfragen kommen aus dem Zwischenspeicher (z. B. nach „Neu würfeln“ zurück).
final class FallbackRoutingBackend implements RoutingBackend {
  FallbackRoutingBackend(this.engines, {this.cooldown = const Duration(minutes: 2), DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final List<RoutingEngine> engines;
  final Duration cooldown;
  final DateTime Function() _now;
  final Map<String, DateTime> _disabledUntil = {};
  final Map<String, RoutedPath> _cache = {};

  static const _maxCache = 40;

  factory FallbackRoutingBackend.standard(HttpTransport transport) =>
      FallbackRoutingBackend([ValhallaEngine(transport), BRouterEngine(transport)]);

  bool _available(RoutingEngine engine) {
    final until = _disabledUntil[engine.name];
    return until == null || _now().isAfter(until);
  }

  @override
  Future<RoutedPath> route(
    List<GeoPoint> waypoints, {
    required RouteDiscipline discipline,
    required RouteVariant variant,
    double? elevationGain,
    double? distanceMeters,
    Set<RoutePreference> preferences = const {},
  }) async {
    final key = [
      discipline.rawValue,
      variant.rawValue,
      elevationGain?.round(),
      distanceMeters?.round(),
      [
        for (final preference in RoutePreference.values)
          if (preferences.contains(preference)) preference.rawValue,
      ].join(),
      Geo.encodePolyline(waypoints),
    ].join('|');
    if (_cache[key] case final cached?) return cached;
    RoutingUnavailable? lastProblem;
    NoRouteFound? noRoute;
    final nature = BRouterFormat.prefersNature(variant, preferences);
    final available = engines.where(_available).toList();
    final ordered = [...available.isEmpty ? engines : available];
    if (nature) {
      ordered.sort(
        (a, b) => (a.name == BRouterFormat.engineName ? 0 : 1) - (b.name == BRouterFormat.engineName ? 0 : 1),
      );
    }
    for (final engine in ordered) {
      try {
        final path = await engine.route(
          waypoints,
          discipline: discipline,
          variant: variant,
          elevationGain: elevationGain,
          distanceMeters: distanceMeters,
          preferences: preferences,
        );
        if (_cache.length >= _maxCache) _cache.remove(_cache.keys.first);
        return _cache[key] = path;
      } on RoutingUnavailable catch (error) {
        lastProblem = error;
        _disabledUntil[engine.name] = _now().add(
          error.retryAfter == null ? cooldown : Duration(seconds: math.max(error.retryAfter!.inSeconds, 10)),
        );
      } on NoRouteFound catch (error) {
        // Bei Natur-Wunsch darf Valhalla es noch versuchen; sonst ist „kein Weg“ endgültig.
        if (!nature) rethrow;
        noRoute ??= error;
      }
    }
    if (noRoute != null) throw noRoute;
    throw lastProblem ?? RoutingUnavailable(tr('Kein Router erreichbar.'));
  }

  @override
  Future<List<double?>> elevations(List<GeoPoint> points) async {
    RoutingUnavailable? lastProblem;
    for (final engine in engines.where((engine) => engine.supportsElevation)) {
      try {
        return await engine.elevations(points);
      } on RoutingUnavailable catch (error) {
        lastProblem = error;
      }
    }
    throw lastProblem ?? RoutingUnavailable(tr('Keine Höhendaten verfügbar.'));
  }
}

/// Wege der gewünschten Art aus OpenStreetMap über die Overpass-API (ohne Schlüssel, höchstens eine Anfrage je zwei
/// Sekunden). Fehler ergeben eine leere Liste: Der Planer routet dann nur mit der Wegbewertung.
final class OverpassFeatureSource implements RouteFeatureSource {
  OverpassFeatureSource(
    this.transport, {
    RateGate? gate,
    List<Uri>? servers,
    this.busyPause = const Duration(seconds: 4),
  }) : gate = gate ?? RateGate(const Duration(seconds: 2)),
       servers = servers ?? OverpassFormat.uris;

  final HttpTransport transport;
  final RateGate gate;

  /// Pause vor einem weiteren Versuch beim selben Server, wenn er ausgelastet ist (429, 502–504: „at capacity“ ist
  /// oft nach Sekunden vorbei) oder eine Fehlerseite statt JSON schickt; höchstens [busyRetries] weitere Versuche.
  final Duration busyPause;
  static const busyRetries = 2;

  /// Wartezeit je Anfrage: Unter Last stellt der Hauptserver Abfragen in eine Warteschlange – gemessen am 5.12.2026
  /// dauerten beide Schritte am Wasser je 35–57 s.
  static const timeout = Duration(seconds: 75);

  /// Hauptserver und Spiegel in dieser Reihenfolge; ein gestörter Server wird einige Minuten übersprungen.
  final List<Uri> servers;
  final Map<String, RouteFeatures> _cache = {};
  final Map<String, DateTime> _disabledUntil = {};

  /// Leer: keine passenden Wege in der Nähe. Wirft [RoutingUnavailable], wenn kein Server antwortet. Am Wasser zwei
  /// Abfragen ([OverpassFormat.load]).
  @override
  Future<RouteFeatures> features(
    GeoPoint center,
    double radiusMeters,
    Set<RoutePreference> preferences, {
    RouteDiscipline discipline = RouteDiscipline.run,
  }) => OverpassFormat.load(_ask, center, radiusMeters, preferences, discipline: discipline);

  /// Eine Abfrage an den ersten Server, der antwortet; gleiche Abfragen aus dem Zwischenspeicher.
  Future<RouteFeatures> _ask(String query) async {
    if (_cache[query] case final cached?) return cached;
    final now = DateTime.now();
    final available = [
      for (final server in servers)
        if (!(_disabledUntil[server.host]?.isAfter(now) ?? false)) server,
    ];
    for (final server in available.isEmpty ? servers : available) {
      try {
        Future<HttpResponse> send() => gate.run(
          () => transport.send(
            HttpRequest(
              method: 'POST',
              url: server,
              headers: const {
                'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
                'User-Agent': _HttpEngine.userAgent,
              },
              body: utf8.encode('data=${Uri.encodeQueryComponent(query)}'),
              timeout: timeout,
            ),
          ),
        );
        var response = await send();
        var json = response.isSuccess ? _HttpEngine.decode(response) : null;
        // Ausgelastet oder eine Fehlerseite statt JSON (Spiegel verteilen auf mehrere Rechner, von denen am 5.12.2026
        // die meisten einen Datenbankfehler meldeten): kurz warten und noch einmal beim selben Server.
        for (var retry = 0; retry < busyRetries && _busy(response, json); retry++) {
          await Future<void>.delayed(busyPause);
          response = await send();
          json = response.isSuccess ? _HttpEngine.decode(response) : null;
        }
        if (!response.isSuccess) {
          _disabledUntil[server.host] = DateTime.now().add(const Duration(minutes: 3));
          continue;
        }
        final found = OverpassFormat.parse(json);
        if (_cache.length >= 20) _cache.remove(_cache.keys.first);
        return _cache[query] = found;
      } on HttpTransportException {
        _disabledUntil[server.host] = DateTime.now().add(const Duration(minutes: 3));
      } on RoutingUnavailable {
        _disabledUntil[server.host] = DateTime.now().add(const Duration(minutes: 3));
      }
    }
    throw RoutingUnavailable(tr('Die Wegdaten (Overpass) sind gerade nicht erreichbar.'));
  }

  static bool _busy(HttpResponse response, Object? json) =>
      response.status == 429 ||
      (response.status >= 502 && response.status <= 504) ||
      (response.isSuccess && json == null);
}

/// Adresssuche: Photon (Vorschläge beim Tippen, nach Nähe sortiert), bei ausdrücklicher Suche ersatzweise Nominatim
/// (höchstens eine Anfrage je Sekunde, nie beim Tippen – Nutzungsregeln der OSM Foundation). Gleiche Anfragen kommen
/// aus dem Zwischenspeicher.
final class OsmPlaceSearch implements PlaceSearch {
  OsmPlaceSearch(this.transport, {RateGate? photonGate, RateGate? nominatimGate})
    : photonGate = photonGate ?? RateGate(const Duration(milliseconds: 600)),
      nominatimGate = nominatimGate ?? RateGate(const Duration(milliseconds: 1100));

  final HttpTransport transport;
  final RateGate photonGate;
  final RateGate nominatimGate;
  final Map<String, List<Place>> _cache = {};

  @override
  Future<List<Place>> search(String query, {GeoPoint? near, bool typing = false}) async {
    if (GeocodingFormat.coordinates(query) case final point?) {
      return [Place(title: tr('Koordinaten'), detail: query.trim(), point: point)];
    }
    final text = GeocodingFormat.normalized(query);
    if (text == null) return const [];
    final key =
        '$text|${near == null ? '' : '${near.latitude.toStringAsFixed(2)},${near.longitude.toStringAsFixed(2)}'}';
    if (_cache[key] case final cached?) return cached;
    RoutingUnavailable? problem;
    try {
      final places = await _get(photonGate, GeocodingFormat.photonUri(text, near: near), GeocodingFormat.parsePhoton);
      if (places.isNotEmpty || typing) return _remember(key, places);
    } on RoutingUnavailable catch (error) {
      if (typing) rethrow;
      problem = error;
    }
    try {
      return _remember(
        key,
        await _get(nominatimGate, GeocodingFormat.nominatimUri(text), GeocodingFormat.parseNominatim),
      );
    } on RoutingUnavailable {
      if (problem != null) throw problem;
      rethrow;
    }
  }

  List<Place> _remember(String key, List<Place> places) {
    if (_cache.length >= 50) _cache.remove(_cache.keys.first);
    return _cache[key] = places;
  }

  Future<List<Place>> _get(RateGate gate, Uri uri, List<Place> Function(Object? json) parse) => gate.run(() async {
    final HttpResponse response;
    try {
      response = await sendWithRetry(
        transport,
        HttpRequest(
          method: 'GET',
          url: uri,
          headers: {'User-Agent': _HttpEngine.userAgent, 'Accept-Language': L10n.language.code},
          timeout: const Duration(seconds: 15),
        ),
      );
    } on HttpTransportException catch (error) {
      throw RoutingUnavailable(tr('Adresssuche nicht erreichbar: {0}', [error.message]));
    }
    if (response.status == 429) {
      gate.backOff(const Duration(seconds: 5));
      throw RoutingUnavailable(tr('Adresssuche: zu viele Anfragen, bitte kurz warten.'));
    }
    if (!response.isSuccess) throw RoutingUnavailable(tr('Adresssuche gestört ({0}).', [response.status]));
    return parse(_HttpEngine.decode(response));
  });
}

/// Punkte unterwegs (Trinkbrunnen, Hundewiesen, Kotbeutel) über Overpass, mit denselben Ausweich-Servern wie die
/// Wegarten. Zwischengespeichert je Strecke.
final class OverpassPoiSource implements RoutePoiSource {
  OverpassPoiSource(this.transport, {RateGate? gate, List<Uri>? servers})
    : gate = gate ?? RateGate(const Duration(seconds: 2)),
      servers = servers ?? OverpassFormat.uris;

  final HttpTransport transport;
  final RateGate gate;
  final List<Uri> servers;
  final Map<String, List<RoutePoi>> _cache = {};

  @override
  Future<List<RoutePoi>> pois(List<GeoPoint> route, {required Set<PoiKind> kinds}) async {
    if (route.length < 2 || kinds.isEmpty) return const [];
    final query = PoiFormat.query(route, kinds);
    if (_cache[query] case final cached?) return cached;
    for (final server in servers) {
      try {
        final response = await gate.run(
          () => sendWithRetry(
            transport,
            HttpRequest(
              method: 'POST',
              url: server,
              headers: {
                'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
                'User-Agent': _HttpEngine.userAgent,
              },
              body: utf8.encode('data=${Uri.encodeQueryComponent(query)}'),
              timeout: const Duration(seconds: 30),
            ),
          ),
        );
        if (!response.isSuccess) continue;
        final pois = PoiFormat.along(route, PoiFormat.parse(_HttpEngine.decode(response)));
        if (_cache.length >= 30) _cache.remove(_cache.keys.first);
        return _cache[query] = pois;
      } on HttpTransportException {
        continue;
      } on RoutingUnavailable {
        continue;
      }
    }
    throw RoutingUnavailable(tr('Punkte unterwegs sind gerade nicht abrufbar.'));
  }
}

/// Wegenetz für die Karte auf der Uhr: alle begehbaren Wege im Streifen um Route und Varianten (Overpass, mit
/// Spiegeln wie [OverpassFeatureSource]).
final class OverpassNetworkSource implements WatchNetworkSource {
  OverpassNetworkSource(this.transport, {RateGate? gate, List<Uri>? servers})
    : gate = gate ?? RateGate(const Duration(seconds: 2)),
      servers = servers ?? OverpassFormat.uris;

  final HttpTransport transport;
  final RateGate gate;
  final List<Uri> servers;

  @override
  Future<OsmWays> network(List<List<GeoPoint>> lines, {double radius = WatchNetworkFormat.corridorMeters}) async {
    final query = WatchNetworkFormat.query(lines, radius: radius);
    for (final server in servers) {
      try {
        final response = await gate.run(
          () => transport.send(
            HttpRequest(
              method: 'POST',
              url: server,
              headers: const {
                'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
                'User-Agent': _HttpEngine.userAgent,
              },
              body: utf8.encode('data=${Uri.encodeQueryComponent(query)}'),
              // Abfrage-Grenze 40 s plus Übertragung; danach der nächste Spiegel.
              timeout: const Duration(seconds: 50),
            ),
          ),
        );
        if (!response.isSuccess) continue;
        return WatchNetworkFormat.parse(_HttpEngine.decode(response));
      } on HttpTransportException {
        // Nächster Spiegel.
      } on RoutingUnavailable {
        // Nächster Spiegel.
      }
    }
    throw RoutingUnavailable(tr('Das Wegenetz (Overpass) ist gerade nicht erreichbar.'));
  }
}

/// Untergrund und Wegart entlang einer Route über Valhalla `trace_attributes` (FOSSGIS, ohne Schlüssel). Lange Routen
/// in Stücken; gleiche Linien kommen aus dem Zwischenspeicher.
final class ValhallaSurfaceSource implements RouteSurfaceSource {
  ValhallaSurfaceSource(this.transport, {RateGate? gate}) : gate = gate ?? RateGate(const Duration(milliseconds: 1100));

  final HttpTransport transport;
  final RateGate gate;
  final Map<String, RouteSurface> _cache = {};

  @override
  Future<RouteSurface> surface(List<GeoPoint> points, {required RouteDiscipline discipline}) async {
    if (points.length < 2) return RouteSurface.empty;
    final key = '${discipline.rawValue}|${Geo.encodePolyline(points)}';
    if (_cache[key] case final cached?) return cached;
    final segments = <SurfaceSegment>[];
    var offset = 0.0;
    for (final chunk in ValhallaTraceFormat.chunks(points)) {
      final length = Geo.length(chunk);
      final response = await gate.run(() async {
        try {
          return await sendWithRetry(
            transport,
            HttpRequest(
              method: 'POST',
              url: ValhallaTraceFormat.uri,
              headers: const {'Content-Type': 'application/json', 'User-Agent': _HttpEngine.userAgent},
              body: utf8.encode(jsonEncode(ValhallaTraceFormat.body(chunk, discipline: discipline))),
              timeout: const Duration(seconds: 40),
            ),
          );
        } on HttpTransportException catch (error) {
          throw RoutingUnavailable(tr('Wegdaten nicht erreichbar: {0}', [error.message]));
        }
      });
      if (response.status == 429 || response.status >= 500) {
        gate.backOff(const Duration(seconds: 5));
        throw RoutingUnavailable(tr('Die Wegdaten sind gerade überlastet, bitte kurz warten.'));
      }
      final json = _HttpEngine.decode(response);
      if (!response.isSuccess && json == null) {
        throw RoutingUnavailable(tr('Wegdaten: Status {0}.', [response.status]));
      }
      segments.addAll(ValhallaTraceFormat.parse(json, lengthMeters: length, offsetMeters: offset));
      offset += length;
    }
    final result = RouteSurface(segments);
    if (_cache.length >= 30) _cache.remove(_cache.keys.first);
    return _cache[key] = result;
  }
}

/// Abbiegehinweise auf Deutsch über Valhalla `trace_route` (FOSSGIS, ohne Schlüssel), lange Routen in Stücken; gleiche
/// Linien aus dem Zwischenspeicher.
final class ValhallaDirectionsSource implements RouteDirectionsSource {
  ValhallaDirectionsSource(this.transport, {RateGate? gate})
    : gate = gate ?? RateGate(const Duration(milliseconds: 1100));

  final HttpTransport transport;
  final RateGate gate;
  final Map<String, RouteDirections> _cache = {};

  @override
  Future<RouteDirections> directions(List<GeoPoint> points, {required RouteDiscipline discipline}) async {
    if (points.length < 2) return RouteDirections.empty;
    final key = '${discipline.rawValue}|${Geo.encodePolyline(points)}';
    if (_cache[key] case final cached?) return cached;
    final chunks = <List<RouteManeuver>>[];
    var offset = 0.0;
    for (final chunk in ValhallaTraceFormat.chunks(points)) {
      final length = Geo.length(chunk);
      final response = await gate.run(() async {
        try {
          return await sendWithRetry(
            transport,
            HttpRequest(
              method: 'POST',
              url: ValhallaDirectionsFormat.uri,
              headers: const {'Content-Type': 'application/json', 'User-Agent': _HttpEngine.userAgent},
              body: utf8.encode(jsonEncode(ValhallaDirectionsFormat.body(chunk, discipline: discipline))),
              timeout: const Duration(seconds: 40),
            ),
          );
        } on HttpTransportException catch (error) {
          throw RoutingUnavailable(tr('Abbiegehinweise nicht erreichbar: {0}', [error.message]));
        }
      });
      if (response.status == 429 || response.status >= 500) {
        gate.backOff(const Duration(seconds: 5));
        throw RoutingUnavailable(tr('Die Abbiegehinweise sind gerade überlastet.'));
      }
      final json = _HttpEngine.decode(response);
      if (!response.isSuccess && json == null) {
        throw RoutingUnavailable(tr('Abbiegehinweise: Status {0}.', [response.status]));
      }
      chunks.add(ValhallaDirectionsFormat.parse(json, lengthMeters: length, offsetMeters: offset));
      offset += length;
    }
    final result = RouteDirections(ValhallaDirectionsFormat.joined(chunks), fromStreetData: true);
    if (_cache.length >= 20) _cache.remove(_cache.keys.first);
    return _cache[key] = result;
  }
}
