import 'package:coach_core/coach_core.dart';
import 'package:flutter/foundation.dart';

import 'route_stores.dart';

/// Berechnet die Höhenmeter früher gespeicherter Routen neu (Entscheidung vom 22.12.2026): Beim Speichern gingen Hügel
/// auf geraden Straßen verloren. Die Höhen kommen aus demselben Geländemodell wie beim Planen; der Verlauf der Route
/// bleibt, wie er ist.
final class RouteHeightRefresh extends ChangeNotifier {
  RouteHeightRefresh(this._store, this._backend);

  final RouteStore _store;
  final RoutingBackend _backend;

  bool _running = false;
  bool _disposed = false;
  int _done = 0;
  int _total = 0;
  String? _message;

  bool get isRunning => _running;
  int get done => _done;
  int get total => _total;

  /// Ergebnis des letzten Laufs.
  String? get message => _message;

  /// Routen, die noch neu zu berechnen sind (geplante und gespeicherte zuerst, dann das Archiv).
  List<PlannedRoute> get pending => [
    for (final route in [..._store.openRoutes, ..._store.archive])
      if (route.hasCoarseHeights && route.stats.hasElevation) route,
  ];

  Future<void> run() async {
    if (_running) return;
    final routes = pending;
    _running = true;
    _done = 0;
    _total = routes.length;
    _message = null;
    notifyListeners();
    var failed = 0;
    for (final route in routes) {
      try {
        await _refresh(route);
        _done += 1;
      } on Object catch (error) {
        debugPrint('Höhen neu berechnen: $error');
        failed += 1;
        // Der Dienst ist nicht erreichbar: nicht für jede Route erneut warten.
        if (failed >= 2 && _done == 0) break;
      }
      if (_disposed) return;
      notifyListeners();
    }
    _running = false;
    final left = _total - _done;
    _message = left == 0
        ? (_done == 1 ? tr('1 Route neu berechnet.') : tr('{0} Routen neu berechnet.', [_done]))
        : tr('{0} von {1} neu berechnet. Der Höhendienst hat nicht für alle geantwortet, versuche es später erneut.', [
            _done,
            _total,
          ]);
    notifyListeners();
  }

  /// [points] mit Höhen aus dem Geländemodell, dazu Stützpunkte alle 50 m. Wirft, wenn der Dienst nicht antwortet oder
  /// mehr als 10 % der Höhen fehlen.
  static Future<List<GeoPoint>> refine(
    List<GeoPoint> points,
    Future<List<double?>> Function(List<GeoPoint> points) elevations,
  ) async {
    final samples = RouteTerrain.samples(points);
    final heights = <double?>[];
    for (final batch in RouteTerrain.batches(samples)) {
      final answer = await elevations(batch);
      heights.addAll([for (var i = 0; i < batch.length; i++) i < answer.length ? answer[i] : null]);
    }
    // Viele Lücken ergäben wieder zu wenig Höhenmeter.
    if (heights.nonNulls.length * 10 < samples.length * 9) {
      throw TerrainUnavailable(tr('Für diese Strecke gibt es keine vollständigen Höhendaten.'));
    }
    return RouteTerrain.refine(points, samples, heights);
  }

  Future<void> _refresh(PlannedRoute route) async {
    final points = await refine(route.points, _backend.elevations);
    // Zwischenzeitlich umbenannt, verplant oder umgedreht: nur bei gleichem Verlauf übernehmen.
    await _store.replace(
      route.id,
      (current) => identical(current.points, route.points) ? current.withHeights(points) : current,
    );
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
