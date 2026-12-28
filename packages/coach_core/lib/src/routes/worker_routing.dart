import 'dart:math' as math;

import '../l10n/l10n.dart';
import 'geo.dart';
import 'route_planning.dart';
import 'route_pois.dart';
import 'route_surface.dart';
import 'routing_formats.dart';

final class MapServices {
  const MapServices({
    this.route = false,
    this.height = false,
    this.surface = false,
    this.directions = false,
    this.places = false,
    this.features = false,
    this.roundTrip = false,
    this.tiles = false,
  });

  factory MapServices.fromHealth(Object? health) {
    final store = switch (health) {
      {'maps': {'store': final Map<Object?, Object?> store}} => store,
      _ => const <Object?, Object?>{},
    };
    bool released(String name) => store[name] == true;
    return MapServices(
      route: released('route'),
      height: released('height'),
      surface: released('surface'),
      directions: released('directions'),
      places: released('places'),
      features: released('features'),
      roundTrip: released('roundTrip'),
      tiles: released('tiles'),
    );
  }

  static const none = MapServices();
  static const all = MapServices(
    route: true,
    height: true,
    surface: true,
    directions: true,
    places: true,
    features: true,
    roundTrip: true,
    tiles: true,
  );

  final bool route;
  final bool height;
  final bool surface;
  final bool directions;
  final bool places;
  final bool features;
  final bool roundTrip;
  final bool tiles;
}

enum MapGroup { routing, places, features }

enum MapOperation {
  route(MapGroup.routing),
  height(MapGroup.routing),
  surface(MapGroup.routing),
  directions(MapGroup.routing),
  places(MapGroup.places),
  features(MapGroup.features);

  const MapOperation(this.group);

  final MapGroup group;

  String get path => 'v1/routing/$name';
}

abstract final class WorkerRoutingFormat {
  static const _boxMargin = 0.002;
  static const maxBoxDegrees = 1.9;
  static const maxBoxes = 5;

  static List<List<GeoPoint>> routeParts(List<GeoPoint> waypoints) {
    const step = ValhallaFormat.maxLocations - 1;
    return [
      for (var from = 0; from == 0 || from < waypoints.length - 1; from += step)
        waypoints.sublist(from, math.min(from + step + 1, waypoints.length)),
    ];
  }

  static List<double> _pair(GeoPoint point) => [point.latitude, point.longitude];

  static Map<String, Object?> places(String query, {GeoPoint? near}) => {
    'query': query,
    'language': L10n.language.code,
    if (near != null) 'near': _pair(near),
  };

  static Map<String, Object?>? area(
    GeoPoint center,
    double radiusMeters,
    Set<RoutePreference> preferences, {
    required RouteDiscipline discipline,
  }) {
    final wishes = [
      if (preferences.contains(RoutePreference.water)) 'water',
      if (preferences.contains(RoutePreference.nature)) 'nature',
      if (preferences.contains(RoutePreference.paved) && discipline.isBike) 'paved',
      if (preferences.contains(RoutePreference.dogPark)) 'dogPark',
    ];
    if (wishes.isEmpty) return null;
    return {'kind': 'area', 'center': _pair(center), 'radius': radiusMeters, 'wishes': wishes};
  }

  static Map<String, Object?> shore(List<List<GeoPoint>> lines) => {
    'kind': 'shore',
    'lines': [
      for (final line in lines) [for (final point in line) _pair(point)],
    ],
  };

  static List<Map<String, Object?>> pois(List<GeoPoint> route, Set<PoiKind> kinds) {
    final parts = _boxParts(route);
    if (parts.length > maxBoxes) throw RoutingUnavailable(tr('Punkte unterwegs sind gerade nicht abrufbar.'));
    return [
      for (final bounds in parts.map(Geo.bounds))
        {
          'kind': 'pois',
          'box': [
            bounds.south - _boxMargin,
            bounds.west - _boxMargin,
            bounds.north + _boxMargin,
            bounds.east + _boxMargin,
          ],
          'kinds': [for (final kind in kinds) kind.name],
        },
    ];
  }

  static bool _fitsBox(List<GeoPoint> points) {
    final bounds = Geo.bounds(points);
    return bounds.north - bounds.south <= maxBoxDegrees && bounds.east - bounds.west <= maxBoxDegrees;
  }

  static List<List<GeoPoint>> _boxParts(List<GeoPoint> route) {
    if (_fitsBox(route)) return [route];
    final parts = <List<GeoPoint>>[];
    var corners = <GeoPoint>[];
    for (final point in ValhallaTraceFormat.densified(route)) {
      if (!_fitsBox([...corners, point])) {
        parts.add(corners);
        corners = [corners.last];
      }
      corners.add(point);
      if (corners.length > 2) {
        final bounds = Geo.bounds(corners);
        corners = [GeoPoint(bounds.south, bounds.west), GeoPoint(bounds.north, bounds.east), point];
      }
    }
    return [...parts, corners];
  }
}
