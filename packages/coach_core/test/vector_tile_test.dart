// Vektorkacheln der Straßenkarte lesen.
import 'dart:typed_data';

import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

import 'vector_tile_writer.dart';

void main() {
  final bytes = encodeTile({
    'transportation': [
      (type: 2, tags: {'class': 'path', 'name': 'Waldweg'}, points: [(0, 0), (2048, 1024), (1024, 4096)]),
    ],
    'landcover': [
      (type: 3, tags: {'class': 'wood'}, points: [(-64, 0), (4096, 0), (4096, 4096)]),
    ],
    'place': [
      (type: 1, tags: {'name': 'Köln'}, points: [(2048, 2048)]),
    ],
  });

  test('Ebenen, Eigenschaften und Koordinaten als Anteil der Kachel', () {
    final tile = VectorTile.decode(bytes, only: {'transportation', 'landcover', 'place'});
    final path = tile['transportation'].single;
    expect(path.shape, VectorShape.line);
    expect(path.text('class'), 'path');
    expect(path.text('name'), 'Waldweg');
    expect(path.parts.single, [0, 0, 0.5, 0.25, 0.25, 1]);
    expect(tile['place'].single.text('name'), 'Köln');
    // Flächen sind geschlossen; der Rand ragt über die Kachel hinaus.
    expect(tile['landcover'].single.parts.single, [-64 / 4096, 0, 1, 0, 1, 1, -64 / 4096, 0]);
  });

  test('Nur gewünschte Ebenen; unbekannte sind leer', () {
    final tile = VectorTile.decode(bytes, only: {'place'});
    expect(tile.layers.keys, ['place']);
    expect(tile['transportation'], isEmpty);
    expect(VectorTile.decode(Uint8List(0), only: {'place'}).layers, isEmpty);
  });

  test('Abgeschnittene Daten: FormatException statt Absturz', () {
    for (final length in [1, 10, bytes.length ~/ 2, bytes.length - 1]) {
      expect(
        () =>
            VectorTile.decode(Uint8List.sublistView(bytes, 0, length), only: {'transportation', 'landcover', 'place'}),
        throwsFormatException,
      );
    }
  });
}
