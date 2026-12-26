import 'dart:async';
import 'dart:convert';
import 'dart:io' show HttpException, gzip;
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:coach_core/coach_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_map/flutter_map.dart';

import '../../ui/street_map_painter.dart';
import '../http/http_transport.dart';

/// Vektorkacheln von OpenFreeMap (OpenStreetMap-Daten, ohne Konto und Schlüssel) für die Straßenkarte.
final class StreetTileSource {
  StreetTileSource({
    required this.transport,
    required this.template,
    required this.maxZoom,
    MapCachingProvider? Function()? cache,
  }) : _openCache = cache;

  /// Kurztext für die Quellenangabe auf der Karte.
  static const attribution = '© OpenStreetMap · OpenMapTiles · OpenFreeMap';

  static final _description = Uri.parse('https://tiles.openfreemap.org/planet');
  static final _headers = {'User-Agent': '${AppTerms.userAgent}-Routenplaner/1.0 (Flutter)'};

  final HttpTransport transport;

  /// Adresse mit `{z}`, `{x}` und `{y}`; enthält den Stand der Daten und ändert sich etwa wöchentlich.
  final String template;
  final int maxZoom;

  /// Erst mit der ersten Kachel geholt (legt den Ordner auf dem Gerät an).
  final MapCachingProvider? Function()? _openCache;
  late final MapCachingProvider? _cache = switch (_openCache?.call()) {
    final cache? when cache.isSupported => cache,
    _ => null,
  };

  /// Zuletzt gebrauchte Kacheln, damit benachbarte Ausschnitte (über Stufe 15) nicht neu gelesen werden.
  final _tiles = <TileKey, Future<VectorTile>>{};
  static const _kept = 32;

  final _labels = Expando<Map<double, List<StreetLabel>>>();

  /// Fragt die aktuelle Kacheladresse ab; `null`, wenn der Dienst nicht antwortet (dann bleibt die bisherige Karte).
  static Future<StreetTileSource?> connect(HttpTransport transport, {MapCachingProvider? Function()? cache}) async {
    try {
      final response = await transport.send(
        HttpRequest(method: 'GET', url: _description, headers: _headers, timeout: const Duration(seconds: 8)),
      );
      if (response.status != 200) return null;
      final json = jsonDecode(utf8.decode(response.body));
      if (json is! Map) return null;
      final template = json['tiles'] is List ? (json['tiles'] as List).firstOrNull : null;
      if (template is! String || !template.startsWith('https://')) return null;
      final maxZoom = json['maxzoom'];
      return StreetTileSource(
        transport: transport,
        template: template,
        maxZoom: maxZoom is num ? maxZoom.toInt() : 14,
        cache: cache,
      );
    } on Object {
      return null;
    }
  }

  Future<VectorTile> tile(TileKey key) {
    final known = _tiles.remove(key);
    final result = known ?? _load(key);
    _tiles[key] = result;
    if (known == null) {
      // Fehlschläge nicht behalten: Beim nächsten Versuch wird neu geladen.
      unawaited(
        result.then<void>(
          (_) {},
          onError: (Object _) {
            _tiles.remove(key);
          },
        ),
      );
      while (_tiles.length > _kept) {
        _tiles.remove(_tiles.keys.first);
      }
    }
    return result;
  }

  /// Beschriftung von [tile] bei [zoom]; je Kachel und Stufe einmal berechnet, damit alle Ausschnitte zusammenpassen.
  List<StreetLabel> labels(VectorTile tile, double zoom, int scale) =>
      (_labels[tile] ??= {})[zoom] ??= StreetMapPainter.place(tile, zoom: zoom, scale: scale);

  Future<VectorTile> _load(TileKey key) async {
    final url = template.replaceAll('{z}', '${key.z}').replaceAll('{x}', '${key.x}').replaceAll('{y}', '${key.y}');
    final cache = _cache;
    if (cache != null) {
      try {
        // Die Adresse enthält den Datenstand, der Inhalt ändert sich also nie.
        if (await cache.getTile(url) case final stored?) return await compute(_decode, stored.bytes);
      } on Object {
        // Beschädigter Eintrag: neu laden.
      }
    }
    final response = await transport.send(
      HttpRequest(method: 'GET', url: Uri.parse(url), headers: _headers, timeout: const Duration(seconds: 15)),
    );
    // Leere Kacheln (Meer) liefert der Dienst ohne Inhalt.
    if (response.status == 204) return const VectorTile({});
    if (response.status != 200) throw HttpException('Kartenkachel: HTTP ${response.status}');
    final bytes = Uint8List.fromList(response.body);
    final tile = await compute(_decode, bytes);
    if (cache != null) unawaited(_store(cache, url, bytes));
    return tile;
  }

  static Future<void> _store(MapCachingProvider cache, String url, Uint8List bytes) async {
    try {
      final metadata = CachedMapTileMetadata(
        staleAt: DateTime.timestamp().add(const Duration(days: 30)),
        lastModified: null,
        etag: null,
      );
      await cache.putTile(url: url, metadata: metadata, bytes: bytes);
    } on Object {
      // Ohne Zwischenspeicher geht es auch.
    }
  }

  static VectorTile _decode(Uint8List bytes) {
    final zipped = bytes.length > 2 && bytes[0] == 0x1f && bytes[1] == 0x8b;
    return VectorTile.decode(zipped ? Uint8List.fromList(gzip.decode(bytes)) : bytes, only: StreetMapPainter.layers);
  }
}

/// Zeichnet die Vektorkacheln als Bilder für `flutter_map` (Kacheln mit 512 Bildpunkten, `zoomOffset` −1).
final class StreetTileProvider extends TileProvider {
  StreetTileProvider(this.source, {required this.density});

  final StreetTileSource source;

  /// Bildpunkte des Geräts je Kartenpunkt.
  final double density;

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) =>
      StreetTileImage(source, z: coordinates.z, x: coordinates.x, y: coordinates.y, density: density);
}

@immutable
final class StreetTileImage extends ImageProvider<StreetTileImage> {
  const StreetTileImage(this.source, {required this.z, required this.x, required this.y, required this.density});

  final StreetTileSource source;

  /// Stufe der Karte; die Kachel selbst ist doppelt so breit wie eine übliche mit 256 Bildpunkten.
  final int z;
  final int x;
  final int y;
  final double density;

  @override
  Future<StreetTileImage> obtainKey(ImageConfiguration configuration) => SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(StreetTileImage key, ImageDecoderCallback decode) =>
      OneFrameImageStreamCompleter(render().then((image) => ImageInfo(image: image, scale: density)));

  Future<ui.Image> render() async {
    final level = math.max(0, z - 1);
    // Über der höchsten Stufe des Dienstes: Ausschnitt der letzten Kachel, scharf neu gezeichnet.
    final scale = 1 << math.max(0, level - source.maxZoom);
    final tile = await source.tile(TileKey(math.min(level, source.maxZoom), x ~/ scale, y ~/ scale));
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder)..scale(density);
    StreetMapPainter.paint(
      canvas,
      tile,
      zoom: z.toDouble(),
      scale: scale,
      column: x % scale,
      row: y % scale,
      labels: source.labels(tile, z.toDouble(), scale),
    );
    final picture = recorder.endRecording();
    try {
      final pixels = (StreetMapPainter.tileSize * density).round();
      return await picture.toImage(pixels, pixels);
    } finally {
      picture.dispose();
    }
  }

  @override
  bool operator ==(Object other) =>
      other is StreetTileImage &&
      other.source.template == source.template &&
      other.z == z &&
      other.x == x &&
      other.y == y &&
      other.density == density;

  @override
  int get hashCode => Object.hash(source.template, z, x, y, density);
}
