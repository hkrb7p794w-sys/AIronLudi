import 'dart:convert';

import '../l10n/l10n.dart';
import 'geo.dart';
import 'route_planning.dart';

/// Ergebnis eines Routers: Linie (mit Höhe, falls geliefert) und Länge.
final class RoutedPath {
  const RoutedPath({required this.points, required this.distanceMeters, required this.engine});

  final List<GeoPoint> points;
  final double distanceMeters;

  /// Name des Routers für die Quellenangabe.
  final String engine;

  bool get hasElevation => points.isNotEmpty && points.every((point) => point.elevation != null);
}

/// Der Router fand keinen Weg (z. B. Punkt im See) – anderer Wegpunkt hilft, ein anderer Router selten.
final class NoRouteFound implements Exception {
  const NoRouteFound(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Antwort unbrauchbar oder Dienst gestört (Rate-Limit, Wartung) – ein anderer Router kann helfen.
final class RoutingUnavailable implements Exception {
  const RoutingUnavailable(this.message, {this.retryAfter, this.saysWhatToDo = false});

  final String message;
  final Duration? retryAfter;
  final bool saysWhatToDo;

  @override
  String toString() => message;
}

/// Valhalla (öffentlicher Server der FOSSGIS: `valhalla1.openstreetmap.de`, ohne Schlüssel): Anfrage und Antwort.
abstract final class ValhallaFormat {
  static final routeUri = Uri.parse('https://valhalla1.openstreetmap.de/route');
  static final heightUri = Uri.parse('https://valhalla1.openstreetmap.de/height');
  static const engineName = 'Valhalla (FOSSGIS)';

  /// Höchstens so viele Punkte je Höhenanfrage.
  static const maxHeightPoints = 400;

  /// Höchstens so viele Wegpunkte (mit Start und Ende) je Route; mehr lehnt der Server ab („Exceeded max locations:
  /// 10“, Fehler 150 – gemessen am 5.12.2026).
  static const maxLocations = 10;

  /// Kosten und Vorlieben je Disziplin und Variante. Werte 0…1; `use_hills` hoch = Hügel willkommen.
  static ({String costing, Map<String, Object?> options}) costing(
    RouteDiscipline discipline,
    RouteVariant variant, {
    double? elevationGain,
    double? distanceMeters,
    Set<RoutePreference> preferences = const {},
  }) {
    final base = _costing(discipline, variant, elevationGain: elevationGain, distanceMeters: distanceMeters);
    return (costing: base.costing, options: {...base.options, ..._preferenceOptions(discipline, preferences)});
  }

  /// Gewichtung der gewählten Wegearten (überschreibt die Werte der Variante).
  static Map<String, Object?> _preferenceOptions(RouteDiscipline discipline, Set<RoutePreference> preferences) {
    final nature = preferences.contains(RoutePreference.nature);
    final paved = preferences.contains(RoutePreference.paved);
    final water = preferences.contains(RoutePreference.water);
    switch (discipline) {
      case RouteDiscipline.run || RouteDiscipline.walk:
        return {
          if (nature) ...{'use_tracks': 1.0, 'walkway_factor': 0.6, 'sidewalk_factor': 1.6, 'use_living_streets': 0.3},
          if (paved) ...{'use_tracks': 0.0, 'walkway_factor': 1.0, 'sidewalk_factor': 0.8, 'use_living_streets': 0.8},
          if (water && !nature && !paved) ...{'use_tracks': 0.8, 'walkway_factor': 0.7},
        };
      case RouteDiscipline.roadBike:
        return {
          if (nature) ...{'use_roads': 0.0, 'avoid_bad_surfaces': 0.6, 'use_living_streets': 0.9},
          if (paved) ...{'use_roads': 0.6, 'avoid_bad_surfaces': 1.0},
          if (water && !paved) 'avoid_bad_surfaces': 0.7,
        };
      case RouteDiscipline.gravel:
        return {
          if (nature) ...{'bicycle_type': 'Mountain', 'use_roads': 0.0, 'avoid_bad_surfaces': 0.0},
          if (paved) ...{'bicycle_type': 'Hybrid', 'use_roads': 0.5, 'avoid_bad_surfaces': 0.8},
          if (water && !paved) ...{'use_roads': 0.1, 'avoid_bad_surfaces': 0.1},
        };
    }
  }

  static ({String costing, Map<String, Object?> options}) _costing(
    RouteDiscipline discipline,
    RouteVariant variant, {
    double? elevationGain,
    double? distanceMeters,
  }) {
    // Höhenmeter-Fokus: bei flacher Vorgabe Hügel meiden, sonst suchen.
    final hillsForTarget = switch ((elevationGain, distanceMeters)) {
      (final gain?, final distance?) when distance > 0 => (gain / (distance / 1000) / 20).clamp(0.0, 1.0),
      _ => null,
    };
    final hills = switch (variant) {
      RouteVariant.balanced => hillsForTarget ?? 0.4,
      RouteVariant.hilly => hillsForTarget ?? 1.0,
      RouteVariant.green => hillsForTarget ?? 0.5,
    };
    switch (discipline) {
      case RouteDiscipline.run:
        // Lauffreundlich: Fuß- und Parkwege, Wald- und Uferwege, ruhige Straßen vor Hauptstraßen mit Gehweg
        // (`sidewalk_factor` > 1), Einfahrten und Hinterhöfe meiden. „Im Grünen“ noch deutlicher.
        final green = variant == RouteVariant.green;
        return (
          costing: 'pedestrian',
          options: {
            'use_hills': hills,
            'use_tracks': green ? 1.0 : 0.75,
            'use_living_streets': green ? 0.9 : 0.75,
            'walkway_factor': green ? 0.6 : 0.75,
            'sidewalk_factor': green ? 1.4 : 1.2,
            'alley_factor': 2.0,
            'driveway_factor': 5.0,
            'use_ferry': 0.0,
          },
        );
      case RouteDiscipline.walk:
        // Spazieren/Gassi: ruhig und grün, wenig Hauptstraßen, sanfte Steigungen.
        return (
          costing: 'pedestrian',
          options: {
            'use_hills': hillsForTarget ?? (variant == RouteVariant.hilly ? 0.7 : 0.2),
            'use_tracks': 0.8,
            'use_living_streets': 0.9,
            'walkway_factor': 0.7,
            'sidewalk_factor': 1.2,
            'alley_factor': 2.0,
            'use_ferry': 0.0,
          },
        );
      case RouteDiscipline.roadBike:
        return (
          costing: 'bicycle',
          options: {
            'bicycle_type': 'Road',
            'use_roads': variant == RouteVariant.green ? 0.1 : 0.5,
            'use_hills': hills,
            'avoid_bad_surfaces': 0.9,
            'use_living_streets': variant == RouteVariant.green ? 0.8 : 0.5,
            'use_ferry': 0.0,
          },
        );
      case RouteDiscipline.gravel:
        return (
          costing: 'bicycle',
          options: {
            'bicycle_type': variant == RouteVariant.green ? 'Mountain' : 'Cross',
            'use_roads': variant == RouteVariant.green ? 0.0 : 0.25,
            'use_hills': hills,
            'avoid_bad_surfaces': 0.0,
            'use_living_streets': 0.7,
            'use_ferry': 0.0,
          },
        );
    }
  }

  static Map<String, Object?> routeBody(
    List<GeoPoint> waypoints, {
    required RouteDiscipline discipline,
    required RouteVariant variant,
    double? elevationGain,
    double? distanceMeters,
    Set<RoutePreference> preferences = const {},
  }) {
    final cost = costing(
      discipline,
      variant,
      elevationGain: elevationGain,
      distanceMeters: distanceMeters,
      preferences: preferences,
    );
    return {
      'locations': [
        for (final (index, point) in waypoints.indexed)
          {
            'lat': point.latitude,
            'lon': point.longitude,
            // Zwischenpunkte ohne Wenden (`through`), damit keine Stichwege zum Wegpunkt entstehen.
            'type': index == 0 || index == waypoints.length - 1 ? 'break' : 'through',
            'radius': 150,
          },
      ],
      'costing': cost.costing,
      'costing_options': {cost.costing: cost.options},
      'directions_type': 'none',
      'units': 'kilometers',
    };
  }

  static RoutedPath parseRoute(Object? json) {
    if (json is! Map) throw RoutingUnavailable(tr('Antwort des Routers unlesbar.'));
    if (json['error'] != null || json['error_code'] != null) {
      final code = json['error_code'];
      // 4xx-Fehler zum Weg (z. B. 171 „No suitable edges“, 442 „No path could be found“).
      if (code is num && code >= 100 && code < 500) {
        throw NoRouteFound(tr('Kein Weg gefunden. Verschiebe einen Punkt.'));
      }
      throw RoutingUnavailable(tr('Der Router ist gerade gestört.'));
    }
    final trip = json['trip'];
    if (trip is! Map) throw RoutingUnavailable(tr('Antwort des Routers ohne Strecke.'));
    final legs = trip['legs'];
    if (legs is! List || legs.isEmpty) throw NoRouteFound(tr('Kein Weg gefunden. Verschiebe einen Punkt.'));
    final points = <GeoPoint>[];
    for (final leg in legs) {
      final shape = leg is Map ? leg['shape'] : null;
      if (shape is! String) continue;
      final decoded = Geo.decodePolyline(shape);
      points.addAll(points.isEmpty ? decoded : decoded.skip(1));
    }
    if (points.length < 2) throw NoRouteFound(tr('Kein Weg gefunden. Verschiebe einen Punkt.'));
    final summary = trip['summary'];
    // Nie übers Wasser: Fähren sind abgewertet (`use_ferry` 0), aber nicht verboten – eine Route mit Fähre verwerfen.
    if (summary is Map && summary['has_ferry'] == true) {
      throw NoRouteFound(tr('Die Route würde eine Fähre nutzen.'));
    }
    final kilometers = summary is Map ? summary['length'] : null;
    return RoutedPath(
      points: points,
      distanceMeters: kilometers is num ? kilometers * 1000 : Geo.length(points),
      engine: json['engine'] is String ? json['engine'] as String : engineName,
    );
  }

  static Map<String, Object?> heightBody(List<GeoPoint> points) => {
    'encoded_polyline': Geo.encodePolyline(points),
    'shape_format': 'polyline6',
    'range': false,
  };

  /// Höhen zu den angefragten Punkten (gleiche Reihenfolge); Lücken (`null`) bleiben.
  static List<double?> parseHeight(Object? json, int count) {
    if (json is! Map) throw RoutingUnavailable(tr('Höhendaten unlesbar.'));
    final heights = json['height'];
    if (heights is! List || heights.length != count) throw RoutingUnavailable(tr('Höhendaten unvollständig.'));
    return [for (final value in heights) value is num && value > -1000 ? value.toDouble() : null];
  }
}

/// BRouter (`brouter.de`, ohne Schlüssel) als Ausweich-Router: liefert Höhen gleich mit.
abstract final class BRouterFormat {
  static const engineName = 'BRouter';

  /// Natur-Bewertung gefragt („Wald & Natur“, „Am Wasser“ oder die Variante „Im Grünen“ ohne Asphalt-Wunsch): Dann
  /// plant BRouter zuerst, weil seine Profile Wald, Wasser und Verkehr je Wegstück kennen (Pseudo-Merkmale
  /// `estimated_forest_class`, `estimated_river_class`, `estimated_traffic_class`). Valhalla kennt nur Wegarten und
  /// führt deshalb oft über Straßen am Wald vorbei – im Echttest am 22.12.2026 sank der Hauptstraßen-Anteil mit
  /// BRouter von 52–59 % auf 2–18 %.
  static bool prefersNature(RouteVariant variant, Set<RoutePreference> preferences) =>
      preferences.contains(RoutePreference.nature) ||
      preferences.contains(RoutePreference.water) ||
      (variant == RouteVariant.green && !preferences.contains(RoutePreference.paved));

  static String profile(
    RouteDiscipline discipline,
    RouteVariant variant, {
    Set<RoutePreference> preferences = const {},
  }) {
    final nature = prefersNature(variant, preferences);
    final paved = preferences.contains(RoutePreference.paved);
    // Nur Profile mit den Schaltern `consider_*` (im Echttest geprüft); „noferries“ ohne Fähren.
    return switch (discipline) {
      RouteDiscipline.run || RouteDiscipline.walk => paved && !nature ? 'shortest' : 'hiking-mountain',
      RouteDiscipline.roadBike => nature ? 'fastbike-lowtraffic' : 'fastbike',
      RouteDiscipline.gravel =>
        nature
            ? 'trekking-noferries'
            : paved
            ? 'trekking'
            : 'gravel',
    };
  }

  /// Schalter des Profils (`profile:<name>=1` in der Anfrage): Wald, Wasser, wenig Verkehr und Lärm.
  static Map<String, String> profileOptions(
    RouteDiscipline discipline,
    RouteVariant variant, {
    Set<RoutePreference> preferences = const {},
  }) {
    if (!prefersNature(variant, preferences)) return const {};
    final green = variant == RouteVariant.green;
    return {
      if (preferences.contains(RoutePreference.nature) || green) 'consider_forest': '1',
      if (preferences.contains(RoutePreference.water) || green) 'consider_river': '1',
      'consider_noise': '1',
      // Nur die Radprofile kennen den Verkehr.
      if (discipline.isBike) 'consider_traffic': '1',
      // Zu Fuß: Straßen kosten im Profil sonst nur 10 % mehr als Wald- und Uferwege – die kürzere Straße gewann fast
      // immer. So darf ein Weg abseits der Straßen fast dreimal so lang sein.
      if (discipline.onFoot && !preferences.contains(RoutePreference.paved)) 'path_preference': '2',
      // Höhenmeter-Fokus: Steigungen nicht meiden.
      if (variant == RouteVariant.hilly) 'consider_elevation': '0',
      // Das Rennrad-Profil nimmt sonst Fähren (Hamburg: jede Runde am Wasser verworfen, im Echttest am 22.12.2026).
      if (discipline == RouteDiscipline.roadBike) 'allow_ferries': '0',
    };
  }

  static Uri uri(
    List<GeoPoint> waypoints, {
    required RouteDiscipline discipline,
    required RouteVariant variant,
    Set<RoutePreference> preferences = const {},
  }) => Uri.https('brouter.de', '/brouter', {
    'lonlats': [
      for (final point in waypoints) '${point.longitude.toStringAsFixed(6)},${point.latitude.toStringAsFixed(6)}',
    ].join('|'),
    'profile': profile(discipline, variant, preferences: preferences),
    'alternativeidx': '0',
    'format': 'geojson',
    for (final MapEntry(:key, :value) in profileOptions(discipline, variant, preferences: preferences).entries)
      'profile:$key': value,
  });

  /// Antwort, die auf Überlast deutet (Anfragebremse 403/429, Serverfehler, „thread-priority-watchdog“): ein Fall
  /// für den Ausweich-Router, kein „kein Weg“.
  static bool isBusy(int status, String body) =>
      status == 403 ||
      status == 429 ||
      status >= 500 ||
      body.contains('watchdog') ||
      body.contains('<html') ||
      body.toLowerCase().contains('busy');

  static RoutedPath parse(String body) {
    final Object? json;
    try {
      json = jsonDecode(body);
    } on FormatException {
      // BRouter antwortet bei Fehlern mit Klartext („target island detected …“).
      throw NoRouteFound(tr('Kein Weg gefunden. Verschiebe einen Punkt.'));
    }
    if (json is! Map) throw RoutingUnavailable(tr('Antwort von BRouter unlesbar.'));
    final features = json['features'];
    final feature = features is List && features.isNotEmpty ? features.first : null;
    final geometry = feature is Map ? feature['geometry'] : null;
    final coordinates = geometry is Map ? geometry['coordinates'] : null;
    if (coordinates is! List || coordinates.length < 2) {
      throw NoRouteFound(tr('Kein Weg gefunden. Verschiebe einen Punkt.'));
    }
    final points = <GeoPoint>[
      for (final item in coordinates)
        if (item case [final num longitude, final num latitude, ...final rest])
          GeoPoint(
            latitude.toDouble(),
            longitude.toDouble(),
            elevation: rest.firstOrNull is num ? (rest.first as num).toDouble() : null,
          ),
    ];
    if (points.length < 2) throw NoRouteFound(tr('Kein Weg gefunden. Verschiebe einen Punkt.'));
    final properties = feature is Map ? feature['properties'] : null;
    // BRouter kann Fähren nicht ausschließen: steht `route=ferry` in den Wegmerkmalen, die Route verwerfen.
    final messages = properties is Map ? properties['messages'] : null;
    if (messages is List<Object?>) {
      for (final message in messages.skip(1)) {
        if (message is List<Object?> && message.any((field) => '$field'.contains('route=ferry'))) {
          throw NoRouteFound(tr('Die Route würde eine Fähre nutzen.'));
        }
      }
    }
    final length = properties is Map ? double.tryParse('${properties['track-length']}') : null;
    return RoutedPath(points: points, distanceMeters: length ?? Geo.length(points), engine: engineName);
  }
}

/// Rundwege von openrouteservice über den eigenen Worker (`/v1/maps/roundtrip`, Schlüssel nur im Worker). Der Planer
/// nimmt sie, wenn Valhalla und BRouter für einen Rundweg nichts liefern.
abstract interface class RoundTripSource {
  /// Wirft [NoRouteFound] oder [RoutingUnavailable].
  Future<RoutedPath> roundTrip(
    GeoPoint start, {
    required RouteDiscipline discipline,
    required double lengthMeters,
    required int seed,
  });
}

/// Anfrage und Antwort von `/v1/maps/roundtrip` (siehe `worker/src/maps.ts`).
abstract final class WorkerRoundTripFormat {
  static const path = 'v1/maps/roundtrip';

  static Map<String, Object?> body(
    GeoPoint start, {
    required RouteDiscipline discipline,
    required double lengthMeters,
    required int seed,
  }) => {
    'lat': start.latitude,
    'lon': start.longitude,
    'lengthMeters': lengthMeters.round().clamp(500, 100000),
    'discipline': discipline.name,
    'seed': seed.abs() % 1000,
  };

  /// `{points: [[lat, lon, ele?], …], distanceMeters, engine}`; wirft [RoutingUnavailable] bei unbrauchbarer Antwort.
  static RoutedPath parse(Object? json) {
    if (json case {'points': final List<Object?> raw, 'distanceMeters': final num distance}) {
      final points = <GeoPoint>[
        for (final point in raw)
          if (point case [final num lat, final num lon, ...final rest])
            GeoPoint(
              lat.toDouble(),
              lon.toDouble(),
              elevation: rest.isNotEmpty && rest.first is num ? (rest.first! as num).toDouble() : null,
            ),
      ];
      if (points.length >= 2) {
        return RoutedPath(
          points: points,
          distanceMeters: distance.toDouble(),
          engine: json['engine'] is String ? json['engine']! as String : 'openrouteservice',
        );
      }
    }
    throw RoutingUnavailable(tr('Unerwartete Antwort für den Rundweg.'));
  }
}
