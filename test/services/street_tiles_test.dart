// Straßenkarte des Routenplaners: Kacheladresse, Laden, Zeichnen und Ausweichen auf die bisherige Karte.
import 'dart:convert';
import 'dart:io' show gzip;
import 'dart:ui' as ui;

import 'package:aironludi/services/http/http_transport.dart';
import 'package:aironludi/services/routing/street_tiles.dart';
import 'package:aironludi/ui/street_map_painter.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/vector_tile_writer.dart';

/// Links Wald, rechts Wasser, quer hindurch eine Hauptstraße.
final _tile = encodeTile({
  'landcover': [
    (type: 3, tags: {'class': 'wood'}, points: [(0, 0), (2048, 0), (2048, 4096), (0, 4096)]),
  ],
  'water': [
    (type: 3, tags: {'class': 'lake'}, points: [(2048, 0), (4096, 0), (4096, 4096), (2048, 4096)]),
  ],
  'transportation': [
    (type: 2, tags: {'class': 'primary'}, points: [(0, 2048), (4096, 2048)]),
  ],
  'transportation_name': [
    (type: 2, tags: {'class': 'primary', 'name': 'Hauptstraße'}, points: [(0, 2048), (4096, 2048)]),
  ],
});

HttpResponse _description() => HttpResponse(
  200,
  utf8.encode(
    jsonEncode({
      'tiles': ['https://karte.example/{z}/{x}/{y}.pbf'],
      'maxzoom': 14,
    }),
  ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<Color> pixel(ui.Image image, int x, int y) async {
    final data = (await image.toByteData())!;
    final at = (y * image.width + x) * 4;
    return Color.fromARGB(255, data.getUint8(at), data.getUint8(at + 1), data.getUint8(at + 2));
  }

  test('Kachel laden und zeichnen: Wald, Wasser und Straße in ihren Farben', () async {
    final transport = FakeHttpTransport(
      (request) => request.url.path.endsWith('planet') ? _description() : HttpResponse(200, gzip.encode(_tile)),
    );
    final source = (await StreetTileSource.connect(transport))!;
    final image = await StreetTileImage(source, z: 15, x: 8, y: 9, density: 2).render();
    expect(transport.requests.last.url.toString(), 'https://karte.example/14/8/9.pbf');
    expect(image.width, 1024);
    expect(await pixel(image, 200, 200), StreetMapColors.wood);
    expect(await pixel(image, 800, 200), StreetMapColors.water);
    expect(await pixel(image, 20, 512), StreetMapColors.mainRoad);
  });

  test('Über der höchsten Stufe: Ausschnitt derselben Kachel, nur einmal geladen', () async {
    final transport = FakeHttpTransport(
      (request) => request.url.path.endsWith('planet') ? _description() : HttpResponse(200, _tile),
    );
    final source = (await StreetTileSource.connect(transport))!;
    // Stufe 16 teilt die Kachel 14/8/9 in vier: links oben nur Wald, rechts oben nur Wasser.
    final left = await StreetTileImage(source, z: 16, x: 16, y: 18, density: 1).render();
    final right = await StreetTileImage(source, z: 16, x: 17, y: 18, density: 1).render();
    expect(await pixel(left, 400, 100), StreetMapColors.wood);
    expect(await pixel(right, 100, 100), StreetMapColors.water);
    expect(transport.requests, hasLength(2));
  });

  test('Fehlgeschlagene Kachel wird beim nächsten Mal neu geladen', () async {
    var broken = true;
    final transport = FakeHttpTransport(
      (request) => request.url.path.endsWith('planet')
          ? _description()
          : broken
          ? HttpResponse(503, const [])
          : HttpResponse(200, _tile),
    );
    final source = (await StreetTileSource.connect(transport))!;
    final tile = StreetTileImage(source, z: 15, x: 1, y: 1, density: 1);
    await expectLater(tile.render(), throwsA(isA<Exception>()));
    broken = false;
    expect((await tile.render()).width, 512);
  });

  test('Dienst gestört oder Antwort unbrauchbar: keine Quelle, die bisherige Karte bleibt', () async {
    for (final response in [
      HttpResponse(500, const []),
      HttpResponse(200, utf8.encode('<html>')),
      HttpResponse(200, utf8.encode('{"tiles": []}')),
    ]) {
      expect(await StreetTileSource.connect(FakeHttpTransport((_) => response)), isNull);
    }
    expect(
      await StreetTileSource.connect(FakeHttpTransport((_) => throw const HttpTransportException('offline'))),
      isNull,
    );
  });

  test('Schrift bleibt in der Kachel und überlappt nicht', () async {
    final source = (await StreetTileSource.connect(
      FakeHttpTransport((request) => request.url.path.endsWith('planet') ? _description() : HttpResponse(200, _tile)),
    ))!;
    final tile = await source.tile(const TileKey(14, 8, 9));
    final labels = StreetMapPainter.place(tile, zoom: 16, scale: 2);
    expect(labels, isNotEmpty);
    expect(labels.map((label) => label.text).toSet(), {'Hauptstraße'});
    const area = Rect.fromLTWH(0, 0, 1024, 1024);
    for (final (index, label) in labels.indexed) {
      expect(area.contains(label.bounds.topLeft) && area.contains(label.bounds.bottomRight), isTrue);
      for (final other in labels.skip(index + 1)) {
        expect(label.bounds.overlaps(other.bounds), isFalse);
      }
    }
  });
}
