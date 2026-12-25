import 'dart:convert';

import 'package:coach_core/coach_core.dart';

import '../ai/ai_client.dart';

/// Ergebnis von „Auf die Uhr“.
final class WatchExportResult {
  const WatchExportResult({
    required this.bytes,
    required this.chunks,
    required this.variants,
    required this.nodes,
    this.withoutNetwork = false,
  });

  final int bytes;
  final int chunks;

  /// Mitgegebene Varianten (kürzer/länger).
  final int variants;

  /// Knoten im Wegenetz.
  final int nodes;

  /// Wegenetz war nicht erreichbar: nur Route und Varianten, Abbiegungen aus der Form der Route.
  final bool withoutNetwork;
}

/// Kein Worker eingerichtet oder die Uhr-Funktion dort nicht erreichbar.
final class WatchExportFailed implements Exception {
  const WatchExportFailed(this.message);

  final String message;

  @override
  String toString() => message;
}

/// „Auf die Uhr“: Route mit Varianten (kürzer/länger) und dem Wegenetz rundherum als Paket für das Datenfeld
/// `garmin/` packen und beim eigenen Worker ablegen; die Uhr holt es vor dem Lauf, unterwegs braucht sie kein Handy.
final class WatchExportService {
  WatchExportService({required this.ai, required this.backend, required this.network, this.features});

  final AIClient ai;
  final RoutingBackend backend;
  final WatchNetworkSource network;
  final RouteFeatureSource? features;

  /// Varianten in Kilometern gegenüber der Route (nur Rundwege).
  static const variantDeltas = [-4.0, -2.0, 2.0, 4.0];

  bool get isAvailable => ai.isConfigured;

  /// Varianten derselben Gegend: gleicher Start, gleiche Richtung, andere Länge. Scheitert eine, fehlt nur sie.
  Future<List<(WatchRouteKind, String, PlannedRoute)>> variants(
    PlannedRoute route, {
    void Function(String message)? onProgress,
  }) async {
    if (!route.isLoop || route.request.shape == RouteShape.direction) return const [];
    final start = route.points.first;
    final center = GeoPoint(
      route.points.fold(0.0, (sum, point) => sum + point.latitude) / route.points.length,
      route.points.fold(0.0, (sum, point) => sum + point.longitude) / route.points.length,
    );
    final bearing = Geo.distance(start, center) < 50 ? null : Geo.bearing(start, center);
    final kilometers = route.stats.distanceMeters / 1000;
    final max = RouteRequest.maxDistance(route.discipline) / 1000;
    final planner = RoutePlanner(backend, features: features);
    final result = <(WatchRouteKind, String, PlannedRoute)>[];
    for (final delta in variantDeltas) {
      final target = ((kilometers + delta) * 2).round() / 2;
      if (target < 1 || target > max) continue;
      final label = '${delta > 0 ? '+' : '−'}${GermanFormat.decimal(delta.abs())} km';
      onProgress?.call(tr('Variante {0} wird geplant …', [label]));
      try {
        final routes = await planner.generate(
          RouteRequest(
            discipline: route.discipline,
            // „Runden“ und „Hin & zurück“ bleiben auch in der Variante so.
            shape: route.request.shape.repeats ? route.request.shape : RouteShape.loop,
            start: start,
            bearingDegrees: bearing,
            distanceMeters: target * 1000,
            preferences: route.request.preferences,
          ),
          username: route.username,
          seed: route.id.codeUnits.fold(7, (hash, unit) => (hash * 31 + unit) & 0xffff),
          variants: const [RouteVariant.balanced],
        );
        result.add((delta < 0 ? WatchRouteKind.shorter : WatchRouteKind.longer, label, routes.first));
      } on Object {
        // Variante fehlt; die Route selbst geht trotzdem auf die Uhr.
      }
    }
    return result;
  }

  /// Paket bauen und hochladen. Wirft [WatchExportFailed] mit verständlicher Meldung.
  Future<WatchExportResult> export(PlannedRoute route, {void Function(String message)? onProgress}) async {
    if (!ai.isConfigured) {
      throw WatchExportFailed(tr('Dafür ist der eigene Worker nötig (Ich › Technik › KI-Worker).'));
    }
    final variants = await this.variants(route, onProgress: onProgress);
    onProgress?.call(tr('Wegenetz wird geladen …'));
    // Ohne Wegenetz geht die Route trotzdem auf die Uhr (Overpass ist ein öffentlicher Dienst und öfter überlastet).
    var osm = const OsmWays(nodes: {}, ways: []);
    var withoutNetwork = false;
    try {
      osm = await network.network([route.points, for (final (_, _, variant) in variants) variant.points]);
    } on RoutingUnavailable {
      withoutNetwork = true;
    }
    final WatchPackage package;
    try {
      onProgress?.call(tr('Paket für die Uhr wird gepackt …'));
      package = WatchPackage.build(route: route, variants: variants, osm: osm);
    } on WatchPackageTooLarge catch (error) {
      throw WatchExportFailed(error.message);
    }
    final bytes = package.encode();
    final chunks = WatchPackage.chunks(bytes);
    onProgress?.call(tr('Wird hochgeladen …'));
    try {
      await ai.send(
        'v1/watch/routes/${route.id}',
        method: 'PUT',
        body: utf8.encode(
          jsonEncode({
            'name': route.name,
            'distanceMeters': route.stats.distanceMeters.round(),
            'bytes': bytes.length,
            'chunks': chunks,
          }),
        ),
        timeout: const Duration(seconds: 60),
      );
    } on AIClientError catch (error) {
      throw WatchExportFailed(tr('Hochladen hat nicht geklappt: {0}', [error.message]));
    }
    return WatchExportResult(
      bytes: bytes.length,
      chunks: chunks.length,
      variants: variants.length,
      nodes: package.nodes.length,
      withoutNetwork: withoutNetwork,
    );
  }

  /// Uhr mit dem Code koppeln, den das Datenfeld anzeigt. Wirft [WatchExportFailed].
  Future<void> pair(String code) async {
    final cleaned = code.trim().toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');
    if (cleaned.length != 6) throw WatchExportFailed(tr('Der Code hat sechs Zeichen.'));
    try {
      await ai.send('v1/watch/pair', method: 'POST', body: utf8.encode(jsonEncode({'code': cleaned})));
    } on AIHttpError catch (error) {
      throw WatchExportFailed(
        error.status == 404 ? tr('Code unbekannt oder abgelaufen – öffne das Datenfeld erneut.') : error.message,
      );
    } on AIClientError catch (error) {
      throw WatchExportFailed(error.message);
    }
  }

  /// Alle Routen für die Uhr löschen („Von der Uhr nehmen“): Die Uhr vergisst ihre Route bei der nächsten Abfrage
  /// (Datenfeld geöffnet, Handy in der Nähe). Liefert, wie viele gelöscht wurden. Wirft [WatchExportFailed].
  Future<int> clear() async {
    if (!ai.isConfigured) {
      throw WatchExportFailed(tr('Dafür ist der eigene Worker nötig (Ich › Technik › KI-Worker).'));
    }
    try {
      try {
        final body = jsonDecode(utf8.decode(await ai.send('v1/watch/routes', method: 'DELETE')));
        return body is Map && body['removed'] is int ? body['removed'] as int : 0;
      } on AIHttpError catch (error) {
        // Älterer Worker: kennt nur das Löschen einzelner Routen.
        if (error.status != 405) rethrow;
      }
      final body = jsonDecode(utf8.decode(await ai.send('v1/watch/routes', method: 'GET')));
      final routes = body is Map && body['routes'] is List ? body['routes'] as List : const <Object?>[];
      var removed = 0;
      for (final route in routes) {
        if (route case {'id': final String id}) {
          await ai.send('v1/watch/routes/${Uri.encodeComponent(id)}', method: 'DELETE');
          removed++;
        }
      }
      return removed;
    } on AIClientError catch (error) {
      throw WatchExportFailed(tr('Löschen hat nicht geklappt: {0}', [error.message]));
    } on FormatException {
      throw WatchExportFailed(tr('Antwort des Workers unlesbar – später noch einmal versuchen.'));
    }
  }
}
