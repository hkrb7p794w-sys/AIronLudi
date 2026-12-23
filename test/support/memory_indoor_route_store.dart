import 'dart:io';
import 'dart:typed_data';

import 'package:aironludi/services/trainer/indoor_route_store.dart';
import 'package:coach_core/coach_core.dart';

/// Strecken in AIronQuads im Speicher statt in Dateien (Datei-Ein-/Ausgabe läuft in Widget-Tests nicht von selbst weiter).
class MemoryIndoorRouteStore extends IndoorRouteStore {
  MemoryIndoorRouteStore() : super(() async => Directory.systemTemp);

  final routes = <SavedIndoorRoute, IndoorRoute>{};
  final downloads = <String>[];

  /// Datei, die „Rennstrecke laden“ liefert.
  Uint8List Function(RaceCourse course)? downloadFile;

  @override
  Future<List<SavedIndoorRoute>> list() async => routes.keys.toList().reversed.toList();

  @override
  Future<SavedIndoorRoute> import(
    Uint8List bytes, {
    required String fileName,
    String? courseId,
    RouteHeights? heights,
    DateTime? now,
  }) async {
    final text = IndoorRouteStore.gpxText(bytes);
    final route = IndoorRoute.fromGpx(text, fallbackTitle: fileName);
    final flat = RouteTerrain.needsTerrain(GpxReader.parse(text).points);
    final course = RaceCourses.byId(courseId);
    final saved = SavedIndoorRoute(
      id: route.hash,
      title: course?.title ?? route.title,
      length: route.length,
      elevationGain: flat ? 0 : route.elevationGain,
      isLoop: route.isLoop,
      added: DateTime(2026, 12, 13),
      courseId: courseId,
      heights: flat ? RouteHeights.none : heights ?? RouteHeights.file,
      grades: GradeProfile.of(route),
    );
    _put(saved, route);
    return saved;
  }

  @override
  Future<SavedIndoorRoute> download(RaceCourse course, {DateTime? now}) async {
    downloads.add(course.id);
    final bytes = downloadFile?.call(course);
    if (bytes == null) throw const IndoorRouteDownloadException('Kein Netz im Test.');
    return import(bytes, fileName: '${course.id}.gpx', courseId: course.id);
  }

  @override
  Future<SavedIndoorRoute> fillHeights(
    SavedIndoorRoute saved,
    Future<List<double?>> Function(List<GeoPoint> points) elevations, {
    void Function(double share)? onProgress,
  }) async {
    final points = routes.entries.firstWhere((entry) => entry.key.id == saved.id).value.rawPoints;
    final samples = RouteTerrain.samples(points);
    final heights = <double?>[];
    for (final batch in RouteTerrain.batches(samples)) {
      heights.addAll(await elevations(batch));
    }
    final route = IndoorRoute.fromPoints(RouteTerrain.apply(points, samples, heights), title: saved.title);
    final updated = saved.withNewHeights(
      elevationGain: route.elevationGain,
      heights: RouteHeights.terrain,
      grades: GradeProfile.of(route),
    );
    _put(updated, route, keepSharing: false);
    onProgress?.call(1);
    return updated;
  }

  @override
  Future<IndoorRoute> load(SavedIndoorRoute saved, {int smoothing = RouteSmoothing.defaultLevel}) async =>
      routes.entries.firstWhere((entry) => entry.key.id == saved.id).value.withSmoothing(smoothing);

  @override
  Future<void> delete(String id) async => routes.removeWhere((saved, _) => saved.id == id);

  @override
  Future<SavedIndoorRoute> importShared(SharedRoute shared, IndoorRoute route, {DateTime? now}) async {
    final saved = SavedIndoorRoute(
      id: route.hash,
      title: shared.title,
      length: route.length,
      elevationGain: route.hasElevation ? shared.elevationGain : 0,
      isLoop: route.isLoop,
      added: DateTime(2026, 12, 15),
      courseId: RaceCourses.byId(shared.courseId)?.id,
      heights: route.hasElevation ? RouteHeights.file : RouteHeights.none,
      sharedId: shared.id,
      sharedBy: shared.mine ? null : shared.byName,
      grades: GradeProfile.of(route),
    );
    _put(saved, route);
    return saved;
  }

  @override
  Future<void> update(SavedIndoorRoute saved) async {
    final entries = routes.entries.toList();
    routes
      ..clear()
      ..addEntries([for (final entry in entries) entry.key.id == saved.id ? MapEntry(saved, entry.value) : entry]);
  }

  void _put(SavedIndoorRoute saved, IndoorRoute route, {bool keepSharing = true}) {
    final previous = routes.keys.where((old) => old.id == saved.id).firstOrNull;
    final entry = keepSharing && previous != null && saved.sharedId == null && saved.isOwn && !saved.private
        ? saved.keepingSharing(previous)
        : saved;
    routes
      ..removeWhere((old, _) => IndoorRouteStore.supersedes(saved, old))
      ..[entry] = route;
  }
}
