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
}
