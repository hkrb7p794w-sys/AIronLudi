// Offline-Karten: Kacheln entlang einer gespeicherten Route auf dem Gerät ablegen, damit „Route folgen“ ohne Netz
// eine Karte zeigt. Nur über den Worker (MapTiler erlaubt einen persönlichen App-Zwischenspeicher je Person); die
// OSM-Kachelserver verbieten das Vorab-Laden ganzer Gebiete.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:path/path.dart' as p;

import '../http/http_transport.dart';
import 'worker_maps.dart';

/// Eine offline gespeicherte Route.
@immutable
final class OfflineMapEntry {
  const OfflineMapEntry({
    required this.routeId,
    required this.name,
    required this.style,
    required this.savedAt,
    required this.bytes,
    required this.tiles,
    required this.complete,
  });

  final String routeId;
  final String name;

  /// Kartenstil der Kacheln (`light` oder `dark`).
  final String style;
  final DateTime savedAt;
  final int bytes;
  final List<TileKey> tiles;

  /// Alle Kacheln geladen (sonst fehlte unterwegs das Netz oder der Dienst).
  final bool complete;

  int? get topZoom => OfflineTiles.topZoom(tiles);

  Map<String, Object?> toJson() => {
    'routeId': routeId,
    'name': name,
    'style': style,
    'savedAt': savedAt.toUtc().toIso8601String(),
    'bytes': bytes,
    'complete': complete,
    'tiles': [for (final tile in tiles) tile.path],
  };

  static OfflineMapEntry? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['routeId'];
    final savedAt = DateTime.tryParse('${json['savedAt']}');
    if (id is! String || savedAt == null) return null;
    return OfflineMapEntry(
      routeId: id,
      name: json['name'] is String ? json['name'] as String : '',
      style: json['style'] == 'dark' ? 'dark' : 'light',
      savedAt: savedAt,
      bytes: json['bytes'] is int ? json['bytes'] as int : 0,
      complete: json['complete'] != false,
      tiles: [
        if (json['tiles'] case final List<Object?> list)
          for (final item in list)
            if (TileKey.parse('$item') case final TileKey tile) tile,
      ],
    );
  }
}

/// Fortschritt eines laufenden Downloads.
@immutable
final class OfflineDownload {
  const OfflineDownload({required this.done, required this.total});

  final int done;
  final int total;

  double get fraction => total == 0 ? 0 : done / total;
}

/// Ablage der Offline-Karten je Benutzer: `offline_karten/<stil>/<z>/<x>/<y>.png` und `index.json`.
final class OfflineMapStore extends ChangeNotifier {
  OfflineMapStore({
    required Future<Directory> Function() folder,
    required HttpTransport transport,
    DateTime Function()? now,
  }) : _folder = folder, // ignore: prefer_initializing_formals
       _transport = transport, // ignore: prefer_initializing_formals
       _now = now ?? DateTime.now;

  /// Gespeicherte Karten gelten als Zwischenspeicher und werden nach 30 Tagen entfernt (MapTiler: „temporary cache“);
  /// vorher lassen sie sich mit „Aktualisieren“ neu laden.
  static const keepFor = Duration(days: 30);

  /// Gleichzeitige Anfragen beim Laden (schont Worker und Kontingent).
  static const parallel = 4;

  final Future<Directory> Function() _folder;
  final HttpTransport _transport;
  final DateTime Function() _now;

  Directory? _root;
  Future<void>? _loading;
  final Map<String, OfflineMapEntry> _entries = {};
  final Map<String, Set<TileKey>> _stored = {'light': {}, 'dark': {}};
  final Map<String, OfflineDownload> _downloads = {};
  final Set<String> _cancelled = {};
  final Map<String, String> _errors = {};

  /// Laufendes Aufräumen und Schreiben des Index, nacheinander.
  Future<void> _housekeeping = Future.value();

  List<OfflineMapEntry> get entries => _entries.values.toList()..sort((a, b) => b.savedAt.compareTo(a.savedAt));

  OfflineMapEntry? entry(String routeId) => _entries[routeId];
  OfflineDownload? download(String routeId) => _downloads[routeId];
  String? error(String routeId) => _errors[routeId];

  /// Ablaufdatum einer gespeicherten Karte.
  DateTime expiresAt(OfflineMapEntry entry) => entry.savedAt.add(keepFor);

  /// Datei einer gespeicherten Kachel (bevorzugt im gewünschten Stil, sonst im anderen); `null`, wenn keine da ist.
  File? tileFile(TileKey tile, {required String style}) {
    final root = _root;
    if (root == null) return null;
    for (final candidate in [style, if (style == 'dark') 'light' else 'dark']) {
      if (!_stored[candidate]!.contains(tile)) continue;
      // Fehlt die Datei (z. B. vom System gelöscht), kommt die Kachel aus dem Netz.
      final file = File(_tilePath(root, candidate, tile));
      if (file.existsSync()) return file;
    }
    return null;
  }

  /// Index lesen und Abgelaufenes entfernen; mehrfacher Aufruf lädt nur einmal.
  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    final Directory root;
    try {
      root = Directory(p.join((await _folder()).path, 'offline_karten'));
    } on Object {
      // Kein Speicherordner (Tests ohne Plattform): Offline-Karten nicht verfügbar.
      return;
    }
    _root = root;
    final index = File(p.join(root.path, 'index.json'));
    if (await index.exists()) {
      try {
        final json = jsonDecode(await index.readAsString());
        if (json case {'routes': final List<Object?> routes}) {
          for (final item in routes) {
            if (OfflineMapEntry.fromJson(item) case final OfflineMapEntry entry) _entries[entry.routeId] = entry;
          }
        }
      } on FormatException {
        // Beschädigter Index: neu beginnen, die Dateien räumt das nächste Entfernen auf.
      }
    }
    final expired = [
      for (final entry in _entries.values)
        if (!_now().isBefore(expiresAt(entry))) entry.routeId,
    ];
    for (final id in expired) {
      _entries.remove(id);
    }
    _rebuildStored();
    if (expired.isNotEmpty) {
      await _writeIndex(root);
      await _deleteUnused(root);
    }
    notifyListeners();
  }

  /// Kacheln für [route] laden (fehlende aus dem Netz, vorhandene wiederverwenden). Ersetzt eine frühere Ablage. Ist
  /// die Route schon vollständig gespeichert, ist es „Aktualisieren“: Dann kommt jede Kachel neu aus dem Netz.
  Future<void> save(PlannedRoute route, WorkerTiles tiles, {required bool dark}) async {
    await load();
    final root = _root;
    if (root == null) {
      _errors[route.id] = tr('Auf diesem Gerät lässt sich nichts speichern.');
      notifyListeners();
      return;
    }
    if (_downloads.containsKey(route.id)) return;
    final previous = _entries[route.id];
    final style = dark ? 'dark' : 'light';
    final refresh = previous != null && previous.complete && previous.style == style;
    final keys = OfflineTiles.forRoute(route.points);
    _cancelled.remove(route.id);
    _errors.remove(route.id);
    _downloads[route.id] = OfflineDownload(done: 0, total: keys.length);
    notifyListeners();
    await _housekeeping;
    var done = 0;
    var bytes = 0;
    var failed = 0;
    final loaded = <TileKey>[];
    final queue = keys.toList();
    // Beim Aktualisieren bleibt eine Kachel, die gerade nicht kommt, in der alten Fassung.
    Future<void> keepOld(TileKey tile, File file) async {
      if (!refresh || !file.existsSync()) return;
      bytes += file.lengthSync();
      loaded.add(tile);
    }

    Future<void> worker() async {
      while (queue.isNotEmpty && !_cancelled.contains(route.id)) {
        final tile = queue.removeLast();
        final file = File(_tilePath(root, style, tile));
        try {
          if (!refresh && await file.exists()) {
            bytes += await file.length();
            loaded.add(tile);
          } else {
            final response = await _transport.send(
              HttpRequest(
                method: 'GET',
                url: tiles.tileUri(tile, dark: dark),
                headers: tiles.headers,
                timeout: const Duration(seconds: 20),
              ),
            );
            if (response.isSuccess && response.body.isNotEmpty) {
              await file.parent.create(recursive: true);
              // Erst daneben schreiben: Ein Abbruch hinterlässt keine halbe Kachel, die als geladen gilt.
              final part = File('${file.path}.${route.id}.part');
              await part.writeAsBytes(response.body, flush: true);
              await part.rename(file.path);
              bytes += response.body.length;
              loaded.add(tile);
            } else {
              failed++;
              await keepOld(tile, file);
            }
          }
        } on HttpTransportException {
          failed++;
          await keepOld(tile, file);
        } on FileSystemException {
          failed++;
        }
        done++;
        _downloads[route.id] = OfflineDownload(done: done, total: keys.length);
        if (done % 25 == 0 || done == keys.length) notifyListeners();
      }
    }

    await Future.wait([for (var index = 0; index < parallel; index++) worker()]);
    _downloads.remove(route.id);
    if (_cancelled.remove(route.id)) {
      // Abgebrochen: frühere Ablage bleibt, neue Kacheln ohne Eintrag räumen.
      _rebuildStored();
      await _deleteUnused(root);
      notifyListeners();
      return;
    }
    if (loaded.isEmpty) {
      _errors[route.id] = tr('Keine Kartenkacheln geladen. Prüfe die Verbindung und versuche es erneut.');
      notifyListeners();
      return;
    }
    _entries[route.id] = OfflineMapEntry(
      routeId: route.id,
      name: route.name,
      style: style,
      // Nur ganz Aktualisiertes gilt wieder volle 30 Tage.
      savedAt: refresh && failed > 0 ? previous.savedAt : _now(),
      bytes: bytes,
      tiles: loaded..sort(),
      complete: failed == 0 || loaded.length == keys.length,
    );
    if (failed > 0) {
      _errors[route.id] = loaded.length == keys.length
          ? tr('{0} von {1} Kacheln ließen sich nicht aktualisieren. Die bisherige Karte bleibt.', [
              failed,
              keys.length,
            ])
          : tr('{0} von {1} Kacheln fehlen. Erneut versuchen lädt nur die fehlenden.', [failed, keys.length]);
    }
    _rebuildStored();
    await _writeIndex(root);
    await _deleteUnused(root);
    notifyListeners();
  }

  /// Laufenden Download abbrechen.
  void cancel(String routeId) {
    if (_downloads.containsKey(routeId)) _cancelled.add(routeId);
  }

  /// Gespeicherte Karte einer Route löschen (Kacheln, die andere Routen nutzen, bleiben).
  Future<void> remove(String routeId) async {
    await load();
    final root = _root;
    _errors.remove(routeId);
    if (root == null) return;
    if (_entries.remove(routeId) == null) return;
    _rebuildStored();
    await _writeIndex(root);
    await _deleteUnused(root);
    notifyListeners();
  }

  void _rebuildStored() {
    for (final set in _stored.values) {
      set.clear();
    }
    for (final entry in _entries.values) {
      _stored[entry.style]!.addAll(entry.tiles);
    }
  }

  Future<void> _writeIndex(Directory root) => _next(() => _writeIndexNow(root));

  Future<void> _deleteUnused(Directory root) => _next(() => _deleteUnusedNow(root));

  /// Datei-Arbeiten mehrerer Vorgänge nacheinander; ein Fehler hält die folgenden nicht auf.
  Future<void> _next(Future<void> Function() work) {
    final result = _housekeeping.then((_) => work());
    _housekeeping = result.catchError((Object _) {});
    return result;
  }

  Future<void> _writeIndexNow(Directory root) async {
    await root.create(recursive: true);
    final index = File(p.join(root.path, 'index.json'));
    await index.writeAsString(
      jsonEncode({
        'routes': [for (final entry in _entries.values) entry.toJson()],
      }),
      flush: true,
    );
  }

  /// Kacheldateien ohne Eintrag löschen (nach Entfernen oder Abbruch). Läuft noch ein Download, wartet das bis zu
  /// dessen Ende: Seine Kacheln haben noch keinen Eintrag und gingen sonst verloren.
  Future<void> _deleteUnusedNow(Directory root) async {
    for (final style in _stored.keys) {
      final folder = Directory(p.join(root.path, style));
      if (!await folder.exists()) continue;
      await for (final item in folder.list(recursive: true)) {
        if (_downloads.isNotEmpty) return;
        if (item is! File) continue;
        final relative = p.split(p.relative(item.path, from: folder.path));
        if (relative.length != 3) continue;
        final tile = TileKey.parse('${relative[0]}/${relative[1]}/${p.basenameWithoutExtension(relative[2])}');
        if (tile == null || !_stored[style]!.contains(tile)) {
          try {
            await item.delete();
          } on FileSystemException {
            // Wird beim nächsten Aufräumen erneut versucht.
          }
        }
      }
    }
  }

  static String _tilePath(Directory root, String style, TileKey tile) =>
      p.join(root.path, style, '${tile.z}', '${tile.x}', '${tile.y}.png');
}

/// Kacheln zuerst aus den Offline-Karten, sonst wie bisher aus dem Netz.
final class OfflineFirstTileProvider extends NetworkTileProvider {
  OfflineFirstTileProvider({
    required this.store,
    required this.style,
    this.loadsMissing = true,
    super.headers,
    super.cachingProvider,
  });

  final OfflineMapStore store;
  final String style;

  /// Aus: Was nicht gespeichert ist, bleibt leer, statt aus dem Netz zu kommen.
  final bool loadsMissing;

  @override
  ImageProvider getImageWithCancelLoadingSupport(
    TileCoordinates coordinates,
    TileLayer options,
    Future<void> cancelLoading,
  ) {
    final file = store.tileFile(TileKey(coordinates.z, coordinates.x, coordinates.y), style: style);
    if (file != null) return FileImage(file);
    if (!loadsMissing) return MemoryImage(TileProvider.transparentImage);
    return super.getImageWithCancelLoadingSupport(coordinates, options, cancelLoading);
  }
}
