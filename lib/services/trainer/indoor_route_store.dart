import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:coach_core/coach_core.dart';
import 'package:path/path.dart' as p;

import '../http/http_transport.dart';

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

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'length': length.round(),
    'gain': elevationGain.round(),
    'loop': isLoop,
    'added': added.toUtc().toIso8601String(),
    if (courseId != null) 'course': courseId,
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

/// Eigene Strecken der Rolle: GPX-Dateien im Ordner des Benutzers (`indoor_routes/<id>.gpx`) und ein Verzeichnis
/// `index.json`. Nicht in der Sicherung – die Dateien lassen sich jederzeit neu laden.
class IndoorRouteStore {
  IndoorRouteStore(this.folder, {this._transport});

  final Future<Directory> Function() folder;
  final HttpTransport? _transport;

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

  /// Liest GPX oder ZIP (erste GPX-Datei darin) und speichert die Strecke; dieselbe Strecke wird ersetzt. Wirft
  /// [GpxFormatException], wenn die Datei keine Strecke enthält.
  Future<SavedIndoorRoute> import(Uint8List bytes, {required String fileName, String? courseId, DateTime? now}) async {
    final text = gpxText(bytes);
    final fallback = titleFromFileName(fileName);
    final route = await Isolate.run(() => IndoorRoute.fromGpx(text, fallbackTitle: fallback));
    final course = RaceCourses.byId(courseId);
    final saved = SavedIndoorRoute(
      id: route.hash,
      title: course == null ? route.title : '${course.name} (${course.distanceClass})',
      length: route.length,
      elevationGain: route.elevationGain,
      isLoop: route.isLoop,
      added: now ?? DateTime.now(),
      courseId: courseId,
    );
    final file = await _file(saved.id);
    await file.parent.create(recursive: true);
    await file.writeAsString(text, flush: true);
    final routes = [
      saved,
      for (final route in await list())
        if (route.id != saved.id) route,
    ];
    await _writeIndex(routes);
    return saved;
  }

  /// Lädt die Datei einer Rennstrecke direkt beim Veranstalter und importiert sie.
  Future<SavedIndoorRoute> download(RaceCourse course, {DateTime? now}) async {
    final url = course.download;
    if (url == null) throw const IndoorRouteDownloadException('Für diese Strecke gibt es keinen direkten Download.');
    final transport = _transport ?? DioTransport();
    try {
      final response = await transport.send(
        HttpRequest(method: 'GET', url: Uri.parse(url), timeout: const Duration(seconds: 60)),
      );
      if (!response.isSuccess) {
        throw IndoorRouteDownloadException('Der Veranstalter antwortet nicht wie erwartet (${response.status}).');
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
    return Isolate.run(() {
      final track = GpxReader.parse(text);
      return IndoorRoute.fromPoints(track.points, title: title, description: track.description, smoothing: smoothing);
    });
  }

  Future<void> delete(String id) async {
    final file = await _file(id);
    if (file.existsSync()) await file.delete();
    await _writeIndex([
      for (final route in await list())
        if (route.id != id) route,
    ]);
  }

  Future<void> _writeIndex(List<SavedIndoorRoute> routes) async {
    final file = await _index();
    await file.parent.create(recursive: true);
    await file.writeAsString(jsonEncode([for (final route in routes) route.toJson()]), flush: true);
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
