// Offline-Karten: welche Kartenkacheln eine Route braucht (Korridor entlang der Linie, mehrere Zoomstufen).
import 'dart:math' as math;

import 'geo.dart';

/// Kachel im Web-Mercator-Raster (wie `{z}/{x}/{y}` der Kartendienste).
final class TileKey implements Comparable<TileKey> {
  const TileKey(this.z, this.x, this.y);

  final int z;
  final int x;
  final int y;

  /// Kachel, in der ein Punkt liegt.
  factory TileKey.at(GeoPoint point, int zoom) {
    final size = 1 << zoom;
    final latitude = point.latitude.clamp(-85.0511, 85.0511) * math.pi / 180;
    final x = ((point.longitude + 180) / 360 * size).floor().clamp(0, size - 1);
    final y = ((1 - math.log(math.tan(latitude) + 1 / math.cos(latitude)) / math.pi) / 2 * size).floor().clamp(
      0,
      size - 1,
    );
    return TileKey(zoom, x, y);
  }

  /// Pfad wie im Kachel-URL, z. B. `14/8802/5373`.
  String get path => '$z/$x/$y';

  /// Gegenstück zu [path]; `null` bei anderem Text.
  static TileKey? parse(String text) {
    final parts = text.split('/');
    if (parts.length != 3) return null;
    final values = parts.map(int.tryParse).toList();
    if (values.any((value) => value == null || value < 0)) return null;
    return TileKey(values[0]!, values[1]!, values[2]!);
  }

  @override
  bool operator ==(Object other) => other is TileKey && other.z == z && other.x == x && other.y == y;

  @override
  int get hashCode => Object.hash(z, x, y);

  @override
  int compareTo(TileKey other) => z != other.z
      ? z.compareTo(other.z)
      : x != other.x
      ? x.compareTo(other.x)
      : y.compareTo(other.y);

  @override
  String toString() => path;
}

/// Kacheln für eine Route offline: in den Zoomstufen [minZoom] bis [maxZoom] alle Kacheln, die ein Korridor von
/// [corridorMeters] links und rechts der Linie berührt. Grobe Stufen decken die Übersicht ab, die feinste Stufe das
/// Folgen unterwegs (wie Navigationsapps: Korridor statt ganzer Fläche, damit es klein bleibt).
abstract final class OfflineTiles {
  static const minZoom = 10;
  static const maxZoom = 16;
  static const corridorMeters = 400.0;

  /// Obergrenze je Route (etwa 25–40 MB); längere Routen speichern die feinste Stufe nicht.
  static const maxTiles = 3000;

  /// Grobe Größe einer Rasterkachel (256 px PNG) für die Anzeige vor dem Laden.
  static const averageTileBytes = 12000;

  /// Kacheln der Route, sortiert nach Zoom. Ist die Menge über [maxTiles], fallen die feinsten Stufen weg (bis
  /// mindestens [minZoom] + 2 bleibt).
  static List<TileKey> forRoute(List<GeoPoint> points, {double corridor = corridorMeters}) {
    if (points.isEmpty) return const [];
    var top = maxZoom;
    while (true) {
      final tiles = _forZooms(points, minZoom, top, corridor);
      if (tiles.length <= maxTiles || top <= minZoom + 2) return tiles;
      top--;
    }
  }

  /// Höchste Zoomstufe in [tiles] (zeigt an, ob die Route in voller Schärfe gespeichert ist).
  static int? topZoom(Iterable<TileKey> tiles) => tiles.isEmpty ? null : tiles.map((tile) => tile.z).reduce(math.max);

  static List<TileKey> _forZooms(List<GeoPoint> points, int from, int to, double corridor) {
    final result = <TileKey>{};
    // Punkte dicht genug, dass zwischen zwei Punkten keine Kachel der feinsten Stufe übersprungen wird.
    final dense = _densified(points, 100);
    for (var zoom = from; zoom <= to; zoom++) {
      for (final point in dense) {
        // Ecken des Korridors um den Punkt: Kacheln dazwischen vollständig.
        final north = TileKey.at(Geo.destination(point, 0, corridor), zoom);
        final south = TileKey.at(Geo.destination(point, 180, corridor), zoom);
        final west = TileKey.at(Geo.destination(point, 270, corridor), zoom);
        final east = TileKey.at(Geo.destination(point, 90, corridor), zoom);
        for (var x = west.x; x <= east.x; x++) {
          for (var y = north.y; y <= south.y; y++) {
            result.add(TileKey(zoom, x, y));
          }
        }
      }
    }
    return result.toList()..sort();
  }

  static List<GeoPoint> _densified(List<GeoPoint> points, double spacing) {
    final result = <GeoPoint>[points.first];
    for (var index = 1; index < points.length; index++) {
      final from = points[index - 1];
      final to = points[index];
      final distance = Geo.distance(from, to);
      final steps = (distance / spacing).ceil();
      for (var step = 1; step <= steps; step++) {
        final fraction = step / steps;
        result.add(
          GeoPoint(
            from.latitude + (to.latitude - from.latitude) * fraction,
            from.longitude + (to.longitude - from.longitude) * fraction,
          ),
        );
      }
    }
    return result;
  }
}
