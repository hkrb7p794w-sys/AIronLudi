import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

void main() {
  const berlin = GeoPoint(52.52, 13.405);

  test('Kachel eines Punkts wie bei OSM (Berlin, Zoom 14 → 8802/5373)', () {
    expect(TileKey.at(berlin, 14), const TileKey(14, 8802, 5373));
    expect(TileKey.at(berlin, 0), const TileKey(0, 0, 0));
    expect(TileKey.parse('14/8802/5373'), const TileKey(14, 8802, 5373));
    expect(TileKey.parse('14/x/1'), isNull);
    expect(const TileKey(14, 8802, 5373).path, '14/8802/5373');
  });

  test('Korridor: alle Zoomstufen, jede Kachel einmal, Punkte der Route abgedeckt', () {
    final line = [for (var index = 0; index <= 100; index++) Geo.destination(berlin, 45, index * 100.0)];
    final tiles = OfflineTiles.forRoute(line);
    expect(tiles.toSet().length, tiles.length);
    expect(tiles.map((tile) => tile.z).toSet(), {10, 11, 12, 13, 14, 15, 16});
    for (final point in line) {
      expect(tiles, contains(TileKey.at(point, 16)));
    }
    // 10 km diagonal: einige Hundert Kacheln, weit unter der Grenze.
    expect(tiles.length, inInclusiveRange(150, 800));
    expect(OfflineTiles.topZoom(tiles), 16);
  });

  test('lange Route: feinste Stufe fällt weg, bleibt unter der Grenze', () {
    final line = [for (var index = 0; index <= 300; index++) Geo.destination(berlin, 90, index * 1000.0)];
    final tiles = OfflineTiles.forRoute(line);
    expect(tiles.length, lessThanOrEqualTo(OfflineTiles.maxTiles));
    expect(OfflineTiles.topZoom(tiles), lessThan(16));
    expect(OfflineTiles.forRoute(const []), isEmpty);
  });
}
