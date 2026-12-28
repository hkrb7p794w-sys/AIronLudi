import 'dart:math' as math;

import 'package:coach_core/coach_core.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import '../../app/edition.dart';
import '../../app/user_providers.dart';
import '../../data/repositories/route_repository.dart';
import '../../data/storage.dart';
import '../../features/endurance/endurance_controller.dart';
import '../account/sso_sign_in.dart';
import '../http/http_transport.dart';
import '../providers.dart';
import 'exploration_import.dart';
import 'garmin_course_service.dart';
import 'location_source.dart';
import 'offline_maps.dart';
import 'route_height_refresh.dart';
import 'route_stores.dart';
import 'route_weather_service.dart';
import 'routing_service.dart';
import 'run_route_suggester.dart';
import 'street_tiles.dart';
import 'watch_export.dart';
import 'worker_maps.dart';
import 'worker_routing.dart';

final publicMapServicesProvider = Provider<bool>(
  (ref) => ref.watch(editionProvider).usesPublicMapServices || ref.watch(storeTestProvider),
);

final workerRoutingProvider = Provider<WorkerRouting>(
  (ref) => WorkerRouting(ref.watch(aiClientProvider), server: SsoConfig.fromBuild.server),
);

final releasedMapServicesProvider = FutureProvider<MapServices>(
  (ref) => ref.watch(workerRoutingProvider).services(),
  retry: (count, _) => Duration(seconds: 5 << math.min(count, 6)),
);

final mapServicesProvider = Provider<MapServices>((ref) {
  if (ref.watch(publicMapServicesProvider)) return MapServices.all;
  return ref.watch(releasedMapServicesProvider).value ?? MapServices.none;
});

final confirmedMapServicesProvider = Provider<Future<MapServices?> Function()>(
  (ref) => () async {
    if (ref.read(publicMapServicesProvider)) return MapServices.all;
    if (ref.read(releasedMapServicesProvider).value case final released?) return released;
    try {
      return await ref.read(workerRoutingProvider).services();
    } on Object {
      return null;
    }
  },
);

/// Routen, Gebiete und Planer-Einstellungen des aktiven Benutzers (je Benutzer ein eigener Container).
final routeStoreProvider = ChangeNotifierProvider<RouteStore>(
  (ref) => RouteStore(
    ref.watch(settingsStoreProvider),
    username: ref.watch(currentUserProvider).username,
    routes: RouteRepository(ref.watch(databaseProvider)),
  ),
);

final routingBackendProvider = Provider<RoutingBackend>((ref) {
  if (!ref.watch(publicMapServicesProvider)) {
    return FallbackRoutingBackend([WorkerRoutingEngine(ref.watch(workerRoutingProvider))]);
  }
  final transport = DioTransport();
  ref.onDispose(transport.close);
  return FallbackRoutingBackend.standard(transport);
});

/// Höhenmeter früher gespeicherter Routen neu berechnen; läuft weiter, wenn man die Seite verlässt.
final routeHeightRefreshProvider = ChangeNotifierProvider<RouteHeightRefresh>(
  (ref) => RouteHeightRefresh(ref.read(routeStoreProvider), ref.watch(routingBackendProvider)),
);

/// Wege der gewünschten Art (Wald, Wasser, Radwege) aus OSM über Overpass; in Tests überschreibbar.
final routeFeatureSourceProvider = Provider<RouteFeatureSource?>((ref) {
  if (!ref.watch(publicMapServicesProvider)) {
    return ref.watch(mapServicesProvider).features ? WorkerFeatureSource(ref.watch(workerRoutingProvider)) : null;
  }
  final transport = DioTransport();
  ref.onDispose(transport.close);
  return OverpassFeatureSource(transport);
});

/// Adresssuche für Start und Ziel (Photon, Nominatim); in Tests überschreibbar.
final placeSearchProvider = Provider<PlaceSearch>((ref) {
  if (!ref.watch(publicMapServicesProvider)) return WorkerPlaceSearch(ref.watch(workerRoutingProvider));
  final transport = DioTransport();
  ref.onDispose(transport.close);
  return OsmPlaceSearch(transport);
});

/// Punkte unterwegs (Trinkbrunnen, Hundewiesen, Kotbeutel); in Tests überschreibbar.
final routePoiSourceProvider = Provider<RoutePoiSource>((ref) {
  if (!ref.watch(publicMapServicesProvider)) return WorkerPoiSource(ref.watch(workerRoutingProvider));
  final transport = DioTransport();
  ref.onDispose(transport.close);
  return OverpassPoiSource(transport);
});

/// Punkte unterwegs für eine Route (leer, wenn der Dienst nicht antwortet – sie sind nur eine Ergänzung).
final routePoisProvider = FutureProvider.autoDispose.family<List<RoutePoi>, PlannedRoute>((ref, route) async {
  if (!ref.watch(mapServicesProvider).features) return const [];
  try {
    return await ref
        .read(routePoiSourceProvider)
        .pois(route.points, kinds: PoiFormat.kindsFor(walk: route.discipline == RouteDiscipline.walk));
  } on Object {
    return const [];
  }
});

/// Untergrund und Wegart entlang einer Route (Valhalla); in Tests überschreibbar.
final routeSurfaceSourceProvider = Provider<RouteSurfaceSource>((ref) {
  if (!ref.watch(publicMapServicesProvider)) return WorkerSurfaceSource(ref.watch(workerRoutingProvider));
  final transport = DioTransport();
  ref.onDispose(transport.close);
  return ValhallaSurfaceSource(transport);
});

/// Aufschlüsselung nach Belag und Wegart für eine Route. Ohne automatische Wiederholung (öffentlicher Server): bei
/// Fehlern zeigt die Karte „Erneut versuchen“.
final routeSurfaceProvider = FutureProvider.autoDispose.family<RouteSurface, PlannedRoute>(
  (ref, route) async => ref.watch(mapServicesProvider).surface
      ? ref.read(routeSurfaceSourceProvider).surface(route.points, discipline: route.discipline)
      : RouteSurface.empty,
  retry: (_, _) => null,
);

/// Hervorgehobene Kategorie je Route (`SurfaceKind` oder `WayType`, sonst `null`): Antippen in „Untergrund &
/// Schwierigkeit“ markiert die passenden Stücke auf der Karte.
final surfaceHighlightProvider = StateProvider.autoDispose.family<Object?, String>((ref, routeID) => null);

/// Abbiegehinweise aus dem Straßennetz (Valhalla); in Tests überschreibbar.
final routeDirectionsSourceProvider = Provider<RouteDirectionsSource>((ref) {
  if (!ref.watch(publicMapServicesProvider)) return WorkerDirectionsSource(ref.watch(workerRoutingProvider));
  final transport = DioTransport();
  ref.onDispose(transport.close);
  return ValhallaDirectionsSource(transport);
});

/// Abbiegehinweise für „Route folgen“: aus dem Straßennetz, ohne Netz aus der Form der Linie (scheitert nie).
final routeDirectionsProvider = FutureProvider.autoDispose.family<RouteDirections, PlannedRoute>((ref, route) async {
  final link = ref.keepAlive();
  try {
    final released = await ref.watch(confirmedMapServicesProvider)();
    if (released?.directions != true) return ManeuverDetector.fromGeometry(route.points);
    return await ref.read(routeDirectionsSourceProvider).directions(route.points, discipline: route.discipline);
  } on Object {
    return ManeuverDetector.fromGeometry(route.points);
  } finally {
    link.close();
  }
}, retry: (_, _) => null);

final locationSourceProvider = Provider<LocationSource>((ref) => const DeviceLocationSource());

final explorationImportProvider = Provider<ExplorationImport>(
  (ref) => ExplorationImport(
    store: ref.watch(routeStoreProvider),
    files: GarminActivityFiles(ref.watch(garminSyncServiceProvider)),
  ),
);

/// Kurse direkt in Garmin Connect anlegen (Garmin-Konto aus den Einstellungen); in Tests überschreibbar.
final garminCourseTargetProvider = Provider<GarminCourseTarget>((ref) {
  final connect = ref.watch(garminConnectProvider);
  return GarminCourseTarget(isLoggedIn: () => connect.isLoggedIn, sender: connect.sendJson);
});

/// Rundweg-Ausweich über den Worker (openrouteservice); in Tests überschreibbar.
final roundTripSourceProvider = Provider<RoundTripSource?>(
  (ref) => ref.watch(mapServicesProvider).roundTrip ? WorkerRoundTripSource(ref.watch(aiClientProvider)) : null,
);

/// Kacheln über den Worker (mit dunklem Stil), sonst `null` = OSM-Kacheln. Einmal je Sitzung gefragt.
final workerTilesProvider = FutureProvider<WorkerTiles?>(
  (ref) => WorkerTiles.probe(ref.watch(aiClientProvider), forStore: !ref.watch(publicMapServicesProvider)),
);

/// Straßenkarte (OpenFreeMap), sonst `null` = [workerTilesProvider] bzw. OSM. Einmal gelungen, bleibt die Quelle für
/// die Sitzung; nach einem Fehler fragt erst die nächste Karte wieder.
final streetTilesProvider = FutureProvider.autoDispose<StreetTileSource?>((ref) async {
  final transport = DioTransport();
  ref.onDispose(transport.close);
  final source = await StreetTileSource.connect(transport, cache: BuiltInMapCachingProvider.getOrCreateInstance);
  if (source != null) ref.keepAlive();
  return source;
}, retry: (_, _) => null);

/// Offline-Karten des Benutzers (Kacheln entlang gespeicherter Routen); lädt den Index beim ersten Lesen.
final offlineMapStoreProvider = ChangeNotifierProvider<OfflineMapStore>((ref) {
  final shared = ref.watch(workerTransportProvider);
  final transport = shared ?? DioTransport();
  if (shared == null) ref.onDispose(transport.close);
  return OfflineMapStore(folder: ref.watch(userDirectoryProvider), transport: transport)..load();
});

/// Wetter für den geplanten Tag; in Tests überschreibbar.
final weatherSourceProvider = Provider<WeatherSource>((ref) {
  if (!ref.watch(editionProvider).usesOpenMeteo) return WorkerWeather(ref.watch(aiClientProvider));
  final transport = DioTransport();
  ref.onDispose(transport.close);
  return OpenMeteoWeather(transport);
});

/// Stündliche Vorhersage am Start einer Route für einen Tag.
final routeForecastProvider = FutureProvider.autoDispose.family<List<WeatherHour>, (GeoPoint, CalendarDay)>(
  (ref, key) => ref.read(weatherSourceProvider).forecast(key.$1, key.$2),
);

/// Routenvorschläge für geplante Läufe.
final runRouteSuggesterProvider = Provider<RunRouteSuggester>(
  (ref) => RunRouteSuggester(
    store: ref.watch(routeStoreProvider),
    backend: ref.watch(routingBackendProvider),
    location: ref.watch(locationSourceProvider),
    features: ref.watch(routeFeatureSourceProvider),
    roundTrips: ref.watch(roundTripSourceProvider),
    runThresholdPace: EnduranceController.thresholdsFor(
      ref.watch(enduranceControllerProvider).plan,
      ref.watch(coachSettingsProvider),
    ).runThresholdPace,
  ),
);

/// Wegenetz für die Karte auf der Uhr (Overpass); in Tests überschreibbar.
final watchNetworkSourceProvider = Provider<WatchNetworkSource>((ref) {
  if (!ref.watch(publicMapServicesProvider)) return const NoWatchNetwork();
  final transport = DioTransport();
  ref.onDispose(transport.close);
  return OverpassNetworkSource(transport);
});

/// „Auf die Uhr“: Paket für das Garmin-Datenfeld packen und beim Worker ablegen.
final watchExportProvider = Provider<WatchExportService>(
  (ref) => WatchExportService(
    ai: ref.watch(aiClientProvider),
    backend: ref.watch(routingBackendProvider),
    network: ref.watch(watchNetworkSourceProvider),
    features: ref.watch(routeFeatureSourceProvider),
  ),
);
