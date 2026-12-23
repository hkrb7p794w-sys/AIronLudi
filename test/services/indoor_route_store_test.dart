import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:aironludi/services/http/http_transport.dart';
import 'package:aironludi/services/trainer/indoor_route_store.dart';
import 'package:archive/archive.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter_test/flutter_test.dart';

/// GPX: nach Norden, je 0,001° (≈ 111 m), Höhen wie angegeben.
Uint8List gpxBytes(List<double> elevations, {String name = 'Testrunde', double lat = 50}) => Uint8List.fromList(
  utf8.encode(
    '﻿<gpx><metadata><name>$name</name></metadata><trk><trkseg>'
    '${[for (final (i, ele) in elevations.indexed) '<trkpt lat="${lat + i * 0.001}" lon="8"><ele>$ele</ele></trkpt>'].join()}'
    '</trkseg></trk></gpx>',
  ),
);

Uint8List zipped(Map<String, Uint8List> files) {
  final archive = Archive();
  for (final MapEntry(:key, :value) in files.entries) {
    archive.addFile(ArchiveFile.bytes(key, value));
  }
  return Uint8List.fromList(ZipEncoder().encodeBytes(archive));
}

void main() {
  late Directory folder;
  late IndoorRouteStore store;

  setUp(() {
    folder = Directory.systemTemp.createTempSync('indoor_routes');
    store = IndoorRouteStore(() async => folder);
  });

  tearDown(() => folder.deleteSync(recursive: true));

  test('GPX importieren, auflisten, laden, ersetzen und löschen', () async {
    expect(await store.list(), isEmpty);
    final first = await store.import(gpxBytes([100, 105, 110]), fileName: 'egal.gpx', now: DateTime.utc(2026, 12, 1));
    expect(first.title, 'Testrunde');
    expect(first.length, closeTo(222.4, 0.1));
    expect(first.elevationGain, closeTo(10, 1e-9));
    expect(first.isLoop, isFalse);

    final second = await store.import(
      gpxBytes([1, 2, 3], name: 'Zweite', lat: 51),
      fileName: 'b.gpx',
      now: DateTime.utc(2026, 12, 2),
    );
    expect([for (final route in await store.list()) route.title], ['Zweite', 'Testrunde']);

    // Dieselbe Strecke noch einmal: ersetzt den Eintrag.
    await store.import(
      gpxBytes([100, 105, 110], name: 'Neu'),
      fileName: 'c.gpx',
      now: DateTime.utc(2026, 12, 3),
    );
    final routes = await store.list();
    expect(routes, hasLength(2));
    expect(routes.first.title, 'Neu');
    expect(routes.first.id, first.id);

    final route = await store.load(routes.first, smoothing: 0);
    expect(route.title, 'Neu');
    expect(route.points, hasLength(3));
    expect(route.smoothing, 0);
    expect((await store.load(routes.first)).smoothing, RouteSmoothing.defaultLevel);

    await store.delete(second.id);
    expect([for (final route in await store.list()) route.id], [first.id]);
    expect(File('${folder.path}/${IndoorRouteStore.directory}/${second.id}.gpx').existsSync(), isFalse);
  });

  test('Steigungen für die Fahrzeit: beim Import gespeichert, ältere Einträge beim ersten Öffnen ergänzt', () async {
    final saved = await store.import(gpxBytes([100, 105, 110]), fileName: 'a.gpx');
    expect(saved.hasGrades, isTrue);
    expect((await store.list()).single.hasGrades, isTrue);
    final json = saved.toJson()..remove('grades');
    final old = SavedIndoorRoute.fromJson(json)!;
    expect(old.hasGrades, isFalse);
    expect(old.grades.length, closeTo(old.length, 0.01), reason: 'geschätzt aus Länge und Höhenmetern');
    await store.update(old);
    expect((await store.list()).single.hasGrades, isFalse);
    await store.load(old);
    final again = (await store.list()).single;
    expect(again.hasGrades, isTrue);
    expect(again.grades.toJson(), saved.grades.toJson());
  });

  test('Neue Datei zum selben Rennen ersetzt die alte; Strecke je Rennen', () async {
    final old = await store.import(
      gpxBytes([100, 105, 110]),
      fileName: 'alt.gpx',
      courseId: 'ironman-703-kraichgau',
      now: DateTime.utc(2026, 12, 1),
    );
    final own = await store.import(
      gpxBytes([1, 2, 3], name: 'Eigene', lat: 52),
      fileName: 'eigene.gpx',
      now: DateTime.utc(2026, 12, 2),
    );
    final roth = await store.import(
      gpxBytes([5, 6, 7], lat: 53),
      fileName: 'roth.gpx',
      courseId: 'challenge-roth',
      now: DateTime.utc(2026, 12, 3),
    );
    final fresh = await store.import(
      gpxBytes([200, 210, 220], lat: 51),
      fileName: 'neu.gpx',
      courseId: 'ironman-703-kraichgau',
      now: DateTime.utc(2026, 12, 4),
    );
    expect(fresh.id, isNot(old.id));
    final routes = await store.list();
    expect([for (final route in routes) route.id], [fresh.id, roth.id, own.id]);
    expect(File('${folder.path}/${IndoorRouteStore.directory}/${old.id}.gpx').existsSync(), isFalse);
    expect(File('${folder.path}/${IndoorRouteStore.directory}/${fresh.id}.gpx').existsSync(), isTrue);

    final byCourse = IndoorRouteStore.byCourse(routes);
    expect(byCourse.keys, unorderedEquals(['ironman-703-kraichgau', 'challenge-roth']));
    expect(byCourse['ironman-703-kraichgau']!.id, fresh.id);
    // Ältere Einträge aus der Zeit vor dem Ersetzen: Die neueste Datei gilt.
    expect(IndoorRouteStore.byCourse([fresh, old])['ironman-703-kraichgau']!.id, fresh.id);
    expect(IndoorRouteStore.byCourse([own]), isEmpty);
  });

  test('ZIP: erste GPX-Datei, macOS-Beiwerk übersprungen; ohne GPX Fehler', () async {
    final zip = zipped({
      '__MACOSX/._Bike.gpx': Uint8List.fromList([0, 1, 2]),
      'readme.txt': Uint8List.fromList(utf8.encode('hallo')),
      'Bike Course.gpx': gpxBytes([10, 20, 30], name: 'Bike'),
    });
    final saved = await store.import(zip, fileName: 'course.zip');
    expect(saved.title, 'Bike');
    expect(
      () => store.import(
        zipped({
          'a.txt': Uint8List.fromList([1]),
        }),
        fileName: 'x.zip',
      ),
      throwsA(isA<GpxFormatException>()),
    );
    expect(
      () => store.import(Uint8List.fromList(utf8.encode('<kml/>')), fileName: 'x.kml'),
      throwsA(isA<GpxFormatException>()),
    );
  });

  test('Titel aus dem Dateinamen, wenn die Datei keinen hat', () async {
    const text = '<gpx><trk><trkseg><trkpt lat="50" lon="8"/><trkpt lat="50.001" lon="8"/></trkseg></trk></gpx>';
    final saved = await store.import(Uint8List.fromList(utf8.encode(text)), fileName: 'IM_Frankfurt-bike%202026.gpx');
    expect(saved.title, 'IM Frankfurt bike 2026');
    expect(IndoorRouteStore.titleFromFileName('%E0%A4%A.gpx'), '%E0%A4%A');
    expect(IndoorRouteStore.titleFromFileName('ordner/__.gpx'), 'Strecke');
  });

  test('Rennstrecke direkt beim Veranstalter laden', () async {
    final roth = RaceCourses.byId('challenge-roth')!;
    final transport = FakeHttpTransport(
      (request) => HttpResponse(
        200,
        zipped({
          'DATEV Challenge Roth Bike Course.gpx': gpxBytes([350, 360, 355]),
        }),
      ),
    );
    final online = IndoorRouteStore(() async => folder, transport: transport);
    final saved = await online.download(roth);
    expect(transport.requests.single.url.toString(), roth.download);
    expect(saved.title, 'Challenge Roth (Langdistanz)');
    expect(saved.courseId, 'challenge-roth');
    expect((await online.list()).single.courseId, 'challenge-roth');
  });

  test('Download: Fehlerstatus, kein Netz, kein direkter Download', () async {
    final roth = RaceCourses.byId('challenge-roth')!;
    final missing = IndoorRouteStore(
      () async => folder,
      transport: FakeHttpTransport((_) => HttpResponse(404, const [])),
    );
    await expectLater(missing.download(roth), throwsA(isA<IndoorRouteDownloadException>()));
    final offline = IndoorRouteStore(
      () async => folder,
      transport: FakeHttpTransport((_) => throw const HttpTransportException('Keine Verbindung zum Server.')),
    );
    await expectLater(
      offline.download(roth),
      throwsA(isA<IndoorRouteDownloadException>().having((error) => error.message, 'message', contains('Verbindung'))),
    );
    await expectLater(
      offline.download(RaceCourses.byId('ironman-frankfurt')!),
      throwsA(isA<IndoorRouteDownloadException>()),
    );
    expect(await offline.list(), isEmpty);
  });

  test('kaputtes Verzeichnis: leere Liste', () async {
    final index = File('${folder.path}/${IndoorRouteStore.directory}/index.json');
    await index.parent.create(recursive: true);
    await index.writeAsString('{kaputt');
    expect(await store.list(), isEmpty);
    await index.writeAsString('[{"id": 1}, {"id": "a", "title": "A", "length": 10}]');
    expect([for (final route in await store.list()) route.title], ['A']);
  });

  test('Datei ohne Höhen: Höhen aus dem Geländemodell, in Gruppen zu 400, Datei neu geschrieben', () async {
    // 60 Punkte ≈ 6,6 km ohne Höhen: flach, bis das Geländemodell antwortet.
    final flat = Uint8List.fromList(
      utf8.encode(
        '<gpx><trk><name>Polder</name><trkseg>'
        '${[for (var i = 0; i < 60; i++) '<trkpt lat="${52.3 + i * 0.001}" lon="5.2"/>'].join()}'
        '</trkseg></trk></gpx>',
      ),
    );
    final saved = await store.import(flat, fileName: 'polder.gpx');
    expect(saved.heights, RouteHeights.none);
    expect(saved.elevationGain, 0);
    expect((await store.list()).single.heights, RouteHeights.none);

    final asked = <int>[];
    final shares = <double>[];
    // Geländemodell: 2 % Steigung über die ganze Strecke; Wasser (null) am Anfang.
    final filled = await store.fillHeights(saved, (points) async {
      asked.add(points.length);
      return [for (final point in points) point.latitude < 52.3005 ? null : (point.latitude - 52.3) * 111195 * 0.02];
    }, onProgress: shares.add);
    expect(asked.fold(0, (a, b) => a + b), RouteTerrain.samples(GpxReader.parse(utf8.decode(flat)).points).length);
    expect(asked.every((count) => count <= 400), isTrue);
    expect(shares.last, 1);
    expect(filled.id, saved.id);
    expect(filled.heights, RouteHeights.terrain);
    expect(filled.elevationGain, closeTo(saved.length * 0.02, 5));

    final listed = (await store.list()).single;
    expect(listed.heights, RouteHeights.terrain);
    expect(listed.elevationGain, filled.elevationGain.roundToDouble());
    final route = await store.load(listed, smoothing: 0);
    expect(route.title, 'Polder');
    expect(route.hasElevation, isTrue);
    expect(route.at(3000).slope, closeTo(2, 0.2));
  });

  test('Geländemodell ohne Antwort: Fehler, Strecke bleibt flach', () async {
    final saved = await store.import(
      Uint8List.fromList(
        utf8.encode('<gpx><trk><trkseg><trkpt lat="50" lon="8"/><trkpt lat="50.01" lon="8"/></trkseg></trk></gpx>'),
      ),
      fileName: 'flach.gpx',
    );
    await expectLater(
      store.fillHeights(saved, (points) async => [for (final _ in points) null]),
      throwsA(isA<TerrainUnavailable>()),
    );
    expect((await store.list()).single.heights, RouteHeights.none);
  });

  test('Route aus dem Planer: Punkte mit Höhen werden zur Strecke', () async {
    final points = [for (var i = 0; i < 20; i++) GeoPoint(48 + i * 0.001, 11, elevation: 500 + i * 3.0)];
    final saved = await store.importPoints(points, title: 'Ammersee & zurück', now: DateTime(2026, 12, 13));
    expect(saved.title, 'Ammersee & zurück');
    expect(saved.heights, RouteHeights.terrain);
    expect(saved.elevationGain, closeTo(57, 0.5));
    final route = await store.load(saved, smoothing: 0);
    expect(route.title, 'Ammersee & zurück');
    expect(route.length, closeTo(19 * 111.2, 2));
  });

  test('Verzeichnis: Herkunft der Höhen bleibt erhalten, alte Einträge gelten als Datei', () {
    final entry = SavedIndoorRoute(
      id: 'a',
      title: 'A',
      length: 1000,
      elevationGain: 10,
      isLoop: false,
      added: DateTime.utc(2026, 12, 13),
      heights: RouteHeights.terrain,
    );
    expect(SavedIndoorRoute.fromJson(entry.toJson())?.heights, RouteHeights.terrain);
    expect(SavedIndoorRoute.fromJson({'id': 'b', 'title': 'B', 'length': 5})?.heights, RouteHeights.file);
    expect(entry.copyWith(heights: RouteHeights.file).toJson().containsKey('heights'), isFalse);
  });

  test('Geteilte Strecken: Verzeichnis merkt Teilen, „Nur für mich“ und wer geteilt hat', () async {
    final saved = await store.import(gpxBytes([10, 12, 14]), fileName: 'a.gpx');
    expect(saved.needsSharing, isTrue);
    await store.update(saved.copyWith(sharedId: () => saved.id));
    var listed = (await store.list()).single;
    expect(listed.sharedId, saved.id);
    expect(listed.needsSharing, isFalse);

    // Dieselbe Datei noch einmal: bleibt geteilt bzw. „Nur für mich“.
    await store.import(gpxBytes([10, 12, 14]), fileName: 'a.gpx');
    listed = (await store.list()).single;
    expect(listed.sharedId, saved.id);
    await store.update(listed.copyWith(private: true, sharedId: () => null));
    await store.import(gpxBytes([10, 12, 14]), fileName: 'a.gpx');
    listed = (await store.list()).single;
    expect(listed.private, isTrue);
    expect(listed.needsSharing, isFalse);

    // Fehlt die Strecke, ändert sich nichts.
    await store.delete(saved.id);
    await store.update(listed);
    expect(await store.list(), isEmpty);

    final entry = SavedIndoorRoute.fromJson(listed.copyWith(sharedId: () => 'x', sharedBy: () => 'Anna').toJson())!;
    expect((entry.sharedId, entry.sharedBy, entry.private, entry.isOwn), ('x', 'Anna', true, false));
    expect(listed.copyWith(private: false).toJson().keys, isNot(contains('private')));
    // Ältere Einträge (vor dem Teilen gespeichert) werden geteilt, auch ohne Höhen.
    expect(SavedIndoorRoute.fromJson({'id': 'b', 'title': 'B', 'length': 5})?.needsSharing, isTrue);
    expect(SavedIndoorRoute.fromJson({'id': 'b', 'title': 'B', 'length': 5, 'heights': 'none'})?.needsSharing, isTrue);
  });

  test(
    'Neue Höhen: von hier geteilte Strecke wird neu geteilt, geladene fremde und eigene von anderswo nicht',
    () async {
      final saved = await store.import(gpxBytes([10, 12, 14]), fileName: 'a.gpx');
      final grades = GradeProfile.approximate(length: 1000, gain: 5);
      final heights = (elevationGain: 5.0, heights: RouteHeights.terrain);
      final mine = saved.copyWith(sharedId: () => saved.id);
      expect(
        mine
            .withNewHeights(elevationGain: heights.elevationGain, heights: heights.heights, grades: grades)
            .needsSharing,
        isTrue,
      );
      final elsewhere = saved.copyWith(sharedId: () => 'aaaaaaaaaaaaaaaa');
      expect(
        elsewhere.withNewHeights(elevationGain: 5, heights: RouteHeights.terrain, grades: grades).sharedId,
        'aaaaaaaaaaaaaaaa',
      );
      final foreign = saved.copyWith(sharedId: () => saved.id, sharedBy: () => 'Anna');
      final filled = foreign.withNewHeights(elevationGain: 5, heights: RouteHeights.terrain, grades: grades);
      expect(
        (filled.sharedId, filled.sharedBy, filled.elevationGain, filled.heights),
        (saved.id, 'Anna', 5, RouteHeights.terrain),
      );

      // Im Speicher: Höhen aus dem Geländemodell setzen die geteilte Strecke zurück.
      await store.update(mine);
      final updated = await store.fillHeights(mine, (points) async => [for (final _ in points) 100]);
      expect(updated.sharedId, isNull);
      expect((await store.list()).single.needsSharing, isTrue);
    },
  );

  test('Geteilte Strecke speichern: Punkte, Rennen, Name; ohne Höhen flach', () async {
    final route = IndoorRoute.fromGpx(
      IndoorRouteStore.gpxText(gpxBytes([350, 360, 355], lat: 49.2)),
      fallbackTitle: 'x',
    );
    final request = SharedRoute.request(route, title: 'Roth', elevationGain: 10, courseId: 'challenge-roth');
    final json = {
      ...request,
      'id': 'aaaaaaaaaaaaaaaa',
      'by': {'username': 'anna', 'displayName': 'Anna'},
      'mine': false,
    };
    final shared = SharedRoute.fromJson(json)!;
    final saved = await store.importShared(shared, shared.decode()!);
    expect(saved.title, 'Roth');
    expect(saved.courseId, 'challenge-roth');
    expect(saved.sharedId, 'aaaaaaaaaaaaaaaa');
    expect(saved.sharedBy, 'Anna');
    expect(saved.heights, RouteHeights.file);
    expect(saved.elevationGain, 10);
    expect(saved.needsSharing, isFalse);
    final loaded = await store.load(saved, smoothing: 0);
    expect(loaded.points.first.elevation, closeTo(350, 0.1));
    expect(loaded.length, closeTo(route.length, 5));

    // Eigene Strecke ohne Höhen (z. B. von einem anderen Gerät): flach, bleibt eigene.
    final flat = SharedRoute.fromJson({...json, 'elevations': '', 'course': null, 'mine': true})!;
    final own = await store.importShared(flat, flat.decode()!);
    expect(own.heights, RouteHeights.none);
    expect(own.elevationGain, 0);
    expect(own.isOwn, isTrue);
    expect(own.courseId, isNull);
    expect((await store.load(own)).hasElevation, isFalse);
  });
}
