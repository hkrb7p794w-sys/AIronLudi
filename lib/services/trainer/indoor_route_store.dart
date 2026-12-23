import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:coach_core/coach_core.dart';
import 'package:path/path.dart' as p;

import '../http/http_transport.dart';

/// Woher die Höhen einer gespeicherten Strecke kommen.
enum RouteHeights {
  /// Aus der Datei (GPS oder Veranstalter).
  file,

  /// Aus dem Geländemodell (Höhendienst des Routenplaners).
  terrain,

  /// Keine: Die Strecke ist flach, bis die Höhen aus dem Geländemodell da sind.
  none,
}

/// Eine gespeicherte Strecke (Eintrag im Verzeichnis, ohne Punkte).
final class SavedIndoorRoute {
  const SavedIndoorRoute({
    required this.id,
    required this.title,
    required this.length,
    required this.elevationGain,
    required this.isLoop,
    required this.added,
    this.courseId,
    this.heights = RouteHeights.file,
    this.sharedId,
    this.sharedBy,
    this.private = false,
    this._grades,
  });

  /// Kennung aus den Koordinaten (`IndoorRoute.hash`); zugleich Dateiname.
  final String id;
  final String title;

  /// Meter (eine Runde bei Rundkursen).
  final double length;

  /// Höhenmeter bergauf, ohne Glättung.
  final double elevationGain;
  final bool isLoop;
  final DateTime added;

  /// Rennstrecke aus `RaceCourses`, falls daher.
  final String? courseId;
  final RouteHeights heights;

  /// Kennung der geteilten Strecke auf dem Server (`SharedRoute.id`); `null`, solange sie nicht geteilt ist. Bei einer
  /// eigenen Datei meist [id], bei einer geladenen geteilten Strecke die Kennung des Originals.
  final String? sharedId;

  /// Wer die Strecke geteilt hat, wenn nicht du (Name; leer, wenn die Person nicht sichtbar ist).
  final String? sharedBy;

  /// „Nur für mich“: wird nicht geteilt.
  final bool private;

  final GradeProfile? _grades;

  /// Steigungen für die voraussichtliche Fahrzeit; ältere Einträge schätzen sie aus Länge und Höhenmetern, bis die
  /// Strecke das nächste Mal geöffnet wird.
  GradeProfile get grades => _grades ?? GradeProfile.approximate(length: length, gain: elevationGain);
  bool get hasGrades => _grades != null;

  /// Eigene Strecke (selbst geladen oder selbst geteilt), nicht von jemand anderem.
  bool get isOwn => sharedBy == null;

  /// Eigene Strecke, die noch geteilt werden soll – auch eine ohne Höhen (wer sie lädt, holt die Höhen aus dem
  /// Geländemodell; kommen sie hier dazu, wird sie neu geteilt).
  bool get needsSharing => isOwn && !private && sharedId == null;

  /// Nach neuen Höhen: Eine von hier geteilte Strecke wird noch einmal geteilt, damit alle die Höhen bekommen.
  SavedIndoorRoute withNewHeights({
    required double elevationGain,
    required RouteHeights heights,
    required GradeProfile grades,
  }) => copyWith(
    elevationGain: elevationGain,
    heights: heights,
    sharedId: isOwn && sharedId == id ? () => null : null,
    grades: grades,
  );

  SavedIndoorRoute copyWith({
    double? elevationGain,
    RouteHeights? heights,
    String? Function()? sharedId,
    String? Function()? sharedBy,
    bool? private,
    GradeProfile? grades,
  }) => SavedIndoorRoute(
    id: id,
    title: title,
    length: length,
    elevationGain: elevationGain ?? this.elevationGain,
    isLoop: isLoop,
    added: added,
    courseId: courseId,
    heights: heights ?? this.heights,
    sharedId: sharedId == null ? this.sharedId : sharedId(),
    sharedBy: sharedBy == null ? this.sharedBy : sharedBy(),
    private: private ?? this.private,
    grades: grades ?? _grades,
  );

  /// Dieselbe Datei noch einmal geladen: Teilen und „Nur für mich“ bleiben wie bei [previous].
  SavedIndoorRoute keepingSharing(SavedIndoorRoute previous) =>
      copyWith(sharedId: () => previous.sharedId, sharedBy: () => previous.sharedBy, private: previous.private);

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'length': length.round(),
    'gain': elevationGain.round(),
    'loop': isLoop,
    'added': added.toUtc().toIso8601String(),
    if (courseId != null) 'course': courseId,
    if (heights != RouteHeights.file) 'heights': heights.name,
    'shared': ?sharedId,
    'by': ?sharedBy,
    if (private) 'private': true,
    if (_grades case final grades?) 'grades': grades.toJson(),
  };

  static SavedIndoorRoute? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final title = json['title'];
    final length = json['length'];
    if (id is! String || title is! String || length is! num) return null;
    return SavedIndoorRoute(
      id: id,
      title: title,
      length: length.toDouble(),
      elevationGain: (json['gain'] as num?)?.toDouble() ?? 0,
      isLoop: json['loop'] == true,
      added: DateTime.tryParse(json['added'] as String? ?? '') ?? DateTime.fromMillisecondsSinceEpoch(0),
      courseId: json['course'] as String?,
      heights: RouteHeights.values.asNameMap()[json['heights']] ?? RouteHeights.file,
      sharedId: json['shared'] as String?,
      sharedBy: json['by'] as String?,
      private: json['private'] == true,
      grades: GradeProfile.fromJson(json['grades']),
    );
  }
}

/// Fehler beim Laden einer Strecke aus dem Netz.
final class IndoorRouteDownloadException implements Exception {
  const IndoorRouteDownloadException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Eigene Strecken in AIronQuads: GPX-Dateien im Ordner des Benutzers (`indoor_routes/<id>.gpx`) und ein Verzeichnis
/// `index.json`. Nicht in der Sicherung – die Dateien lassen sich jederzeit neu laden.
class IndoorRouteStore {
  IndoorRouteStore(this.folder, {this._transport});

  final Future<Directory> Function() folder;
  final HttpTransport? _transport;

  /// Änderungen am Verzeichnis nacheinander, damit Teilen im Hintergrund und Import sich nicht überschreiben.
  Future<void> _pending = Future.value();

  static const directory = 'indoor_routes';

  /// Größte Datei, die geladen wird (Rennstrecken haben selten mehr als ein paar MB).
  static const maxBytes = 30 * 1024 * 1024;

  Future<Directory> _root() async => Directory(p.join((await folder()).path, directory));

  Future<File> _index() async => File(p.join((await _root()).path, 'index.json'));

  Future<File> _file(String id) async => File(p.join((await _root()).path, '$id.gpx'));

  /// Gespeicherte Strecken, neueste zuerst.
  Future<List<SavedIndoorRoute>> list() async {
    try {
      final file = await _index();
      if (!file.existsSync()) return const [];
      final json = jsonDecode(await file.readAsString());
      final routes = [
        if (json is List)
          for (final entry in json) ?SavedIndoorRoute.fromJson(entry),
      ]..sort((a, b) => b.added.compareTo(a.added));
      return routes;
    } on Object {
      return const [];
    }
  }

  /// Strecke je Rennen: die neueste gespeicherte Datei zu jedem Rennen aus `RaceCourses` ([routes] neueste zuerst wie
  /// [list]). Ein Rennen mit gespeicherter Strecke öffnet diese statt der Seite mit der Radstrecke.
  static Map<String, SavedIndoorRoute> byCourse(Iterable<SavedIndoorRoute> routes) => {
    for (final route in routes.toList().reversed) ?route.courseId: route,
  };

  /// Ob [saved] den Eintrag [old] ersetzt: dieselbe Strecke oder eine neue Datei zum selben Rennen.
  static bool supersedes(SavedIndoorRoute saved, SavedIndoorRoute old) =>
      old.id == saved.id || (saved.courseId != null && old.courseId == saved.courseId);

  /// Liest GPX oder ZIP (erste GPX-Datei darin) und speichert die Strecke; dieselbe Strecke und eine frühere Datei zum
  /// selben Rennen werden ersetzt. Wirft
  /// [GpxFormatException], wenn die Datei keine Strecke enthält. Fehlen die Höhen ([RouteHeights.none]), holt
  /// [fillHeights] sie aus dem Geländemodell.
  Future<SavedIndoorRoute> import(
    Uint8List bytes, {
    required String fileName,
    String? courseId,
    RouteHeights? heights,
    DateTime? now,
  }) async {
    final text = gpxText(bytes);
    final fallback = titleFromFileName(fileName);
    final (route, flat, grades) = await Isolate.run(() {
      final track = GpxReader.parse(text);
      final route = IndoorRoute.fromPoints(track.points, title: track.name ?? fallback, description: track.description);
      return (
        route,
        RouteTerrain.needsTerrain(track.points),
        GradeProfile.of(route.withSmoothing(RouteSmoothing.defaultLevel)),
      );
    });
    final course = RaceCourses.byId(courseId);
    final saved = SavedIndoorRoute(
      id: route.hash,
      title: course?.title ?? route.title,
      length: route.length,
      elevationGain: flat ? 0 : route.elevationGain,
      isLoop: route.isLoop,
      added: now ?? DateTime.now(),
      courseId: courseId,
      heights: flat ? RouteHeights.none : heights ?? RouteHeights.file,
      grades: grades,
    );
    await _save(saved, text);
    return saved;
  }

  /// Speichert eine Strecke aus dem Routenplaner (Punkte mit Höhen aus dem Geländemodell).
  Future<SavedIndoorRoute> importPoints(List<GeoPoint> points, {required String title, DateTime? now}) => import(
    utf8.encode(GpxWriter.xml(name: title, points: points)),
    fileName: '$title.gpx',
    heights: RouteHeights.terrain,
    now: now,
  );

  /// Ersetzt die Höhen durch Höhen aus dem Geländemodell. [elevations] fragt den Höhendienst (höchstens
  /// [RouteTerrain.batchSize] Punkte je Aufruf, z. B. `RoutingBackend.elevations`); [onProgress] meldet den Anteil.
  /// Wirft [TerrainUnavailable], wenn keine Höhe kommt, und reicht Fehler des Höhendiensts weiter.
  Future<SavedIndoorRoute> fillHeights(
    SavedIndoorRoute saved,
    Future<List<double?>> Function(List<GeoPoint> points) elevations, {
    void Function(double share)? onProgress,
  }) async {
    final text = await (await _file(saved.id)).readAsString();
    final (track, samples) = await Isolate.run(() {
      final track = GpxReader.parse(text);
      return (track, RouteTerrain.samples(track.points));
    });
    final batches = RouteTerrain.batches(samples);
    final heights = <double?>[];
    for (final (index, batch) in batches.indexed) {
      final answer = await elevations(batch);
      heights.addAll([for (var i = 0; i < batch.length; i++) i < answer.length ? answer[i] : null]);
      onProgress?.call((index + 1) / batches.length);
    }
    final title = saved.title;
    final (gpx, gain, grades) = await Isolate.run(() {
      final points = RouteTerrain.apply(track.points, samples, heights);
      final route = IndoorRoute.fromPoints(points, title: title);
      return (
        GpxWriter.xml(name: track.name ?? title, description: track.description, points: points),
        route.elevationGain,
        GradeProfile.of(route.withSmoothing(RouteSmoothing.defaultLevel)),
      );
    });
    final updated = saved.withNewHeights(elevationGain: gain, heights: RouteHeights.terrain, grades: grades);
    await _save(updated, gpx, keepSharing: false);
    return updated;
  }

  /// [keepSharing]: Ist [saved] dieselbe Strecke wie ein vorhandener Eintrag und nicht geteilt, bleiben Teilen und
  /// „Nur für mich“ wie dort (dieselbe Datei noch einmal geladen).
  Future<void> _save(SavedIndoorRoute saved, String text, {bool keepSharing = true}) => _locked(() async {
    final file = await _file(saved.id);
    await file.parent.create(recursive: true);
    await file.writeAsString(text, flush: true);
    final kept = <SavedIndoorRoute>[];
    var entry = saved;
    for (final route in await list()) {
      if (!supersedes(saved, route)) {
        kept.add(route);
      } else if (route.id != saved.id) {
        final old = await _file(route.id);
        if (old.existsSync()) await old.delete();
      } else if (keepSharing && saved.sharedId == null && saved.isOwn && !saved.private) {
        entry = saved.keepingSharing(route);
      }
    }
    await _writeIndex([entry, ...kept]);
  });

  /// Strecke, die jemand geteilt hat (`SharedRoute` mit Punkten), mit Rennen und Namen speichern. Ersetzt wie [import]
  /// dieselbe Strecke und eine frühere Datei zum selben Rennen.
  Future<SavedIndoorRoute> importShared(SharedRoute shared, IndoorRoute route, {DateTime? now}) async {
    final points = [
      for (final point in route.points) route.hasElevation ? point.geo : GeoPoint(point.latitude, point.longitude),
    ];
    final saved = SavedIndoorRoute(
      id: route.hash,
      title: shared.title,
      length: route.length,
      elevationGain: route.hasElevation ? shared.elevationGain : 0,
      isLoop: route.isLoop,
      added: now ?? DateTime.now(),
      courseId: RaceCourses.byId(shared.courseId)?.id,
      heights: route.hasElevation ? RouteHeights.file : RouteHeights.none,
      sharedId: shared.id,
      sharedBy: shared.mine ? null : shared.byName,
      grades: GradeProfile.of(route.withSmoothing(RouteSmoothing.defaultLevel)),
    );
    await _save(saved, GpxWriter.xml(name: shared.title, points: points));
    return saved;
  }

  /// Eintrag ändern (Teilen, „Nur für mich“), ohne die Datei anzufassen. Fehlt die Strecke inzwischen, passiert nichts.
  Future<void> update(SavedIndoorRoute saved) => _locked(() async {
    final routes = await list();
    if (!routes.any((route) => route.id == saved.id)) return;
    await _writeIndex([for (final route in routes) route.id == saved.id ? saved : route]);
  });

  Future<T> _locked<T>(Future<T> Function() action) {
    final result = _pending.then((_) => action());
    _pending = result.then<void>((_) {}, onError: (_) {});
    return result;
  }

  /// Lädt die Datei einer Rennstrecke direkt (Veranstalter bzw. Anbieter der Datei) und importiert sie.
  Future<SavedIndoorRoute> download(RaceCourse course, {DateTime? now}) async {
    final url = course.download;
    if (url == null) throw const IndoorRouteDownloadException('Für diese Strecke gibt es keinen direkten Download.');
    final transport = _transport ?? DioTransport();
    try {
      final response = await transport.send(
        HttpRequest(method: 'GET', url: Uri.parse(url), timeout: const Duration(seconds: 60)),
      );
      if (!response.isSuccess) {
        throw IndoorRouteDownloadException('Der Anbieter der Datei antwortet nicht wie erwartet (${response.status}).');
      }
      if (response.body.length > maxBytes) throw const IndoorRouteDownloadException('Die Datei ist zu groß.');
      return await import(response.body, fileName: p.basename(Uri.parse(url).path), courseId: course.id, now: now);
    } on HttpTransportException catch (error) {
      throw IndoorRouteDownloadException(error.message);
    } finally {
      if (_transport == null) transport.close();
    }
  }

  /// Strecke zum Fahren; Höhen mit der gewählten Glättung.
  Future<IndoorRoute> load(SavedIndoorRoute saved, {int smoothing = RouteSmoothing.defaultLevel}) async {
    final text = await (await _file(saved.id)).readAsString();
    final title = saved.title;
    final route = await Isolate.run(() {
      final track = GpxReader.parse(text);
      return IndoorRoute.fromPoints(track.points, title: title, description: track.description, smoothing: smoothing);
    });
    // Einträge von früher bekommen ihre Steigungen beim ersten Öffnen nachgetragen.
    if (!saved.hasGrades) await _addGrades(saved.id, GradeProfile.of(route));
    return route;
  }

  Future<void> _addGrades(String id, GradeProfile grades) => _locked(() async {
    await _writeIndex([for (final route in await list()) route.id == id ? route.copyWith(grades: grades) : route]);
  });

  Future<void> delete(String id) => _locked(() async {
    final file = await _file(id);
    if (file.existsSync()) await file.delete();
    await _writeIndex([
      for (final route in await list())
        if (route.id != id) route,
    ]);
  });

  Future<void> _writeIndex(List<SavedIndoorRoute> routes) async {
    final file = await _index();
    await file.parent.create(recursive: true);
    // Erst daneben schreiben, dann tauschen: Ein Abbruch mittendrin lässt das alte Verzeichnis stehen.
    final next = File('${file.path}.neu');
    await next.writeAsString(jsonEncode([for (final route in routes) route.toJson()]), flush: true);
    await next.rename(file.path);
  }

  /// Text der GPX-Datei; bei einem ZIP die erste GPX-Datei darin (ohne macOS-Beiwerk).
  static String gpxText(Uint8List bytes) {
    var data = bytes;
    if (bytes.length > 4 && bytes[0] == 0x50 && bytes[1] == 0x4b) {
      final archive = ZipDecoder().decodeBytes(bytes);
      final entry = archive.files
          .where((file) => file.isFile && !file.name.startsWith('__MACOSX'))
          .where((file) => file.name.toLowerCase().endsWith('.gpx'))
          .firstOrNull;
      if (entry == null) throw const GpxFormatException('Im ZIP ist keine GPX-Datei');
      data = entry.content;
    }
    final text = utf8.decode(data, allowMalformed: true);
    return text.startsWith('﻿') ? text.substring(1) : text;
  }

  /// Titel aus dem Dateinamen, falls die Datei keinen Namen hat („bike_course-2026.gpx“ → „bike course 2026“).
  static String titleFromFileName(String fileName) {
    String decoded;
    try {
      decoded = Uri.decodeComponent(fileName);
    } on ArgumentError {
      decoded = fileName;
    }
    final base = p.basenameWithoutExtension(decoded).replaceAll(RegExp('[_-]+'), ' ').trim();
    return base.isEmpty ? 'Strecke' : base;
  }
}
