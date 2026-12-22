// Offline-Karten: Kacheln entlang der Route laden, wiederverwenden, entfernen, nach 30 Tagen aufräumen.
import 'dart:io';

import 'package:aironludi/services/http/http_transport.dart';
import 'package:aironludi/services/routing/offline_maps.dart';
import 'package:aironludi/services/routing/worker_maps.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

const start = GeoPoint(52.52, 13.405);

PlannedRoute route(String id, double bearing) => PlannedRoute(
  id: id,
  username: 'anna',
  name: 'Runde $id',
  request: const RouteRequest(
    discipline: RouteDiscipline.run,
    shape: RouteShape.toDestination,
    start: start,
    distanceMeters: 2000,
  ),
  variant: RouteVariant.balanced,
  points: [for (var index = 0; index <= 20; index++) Geo.destination(start, bearing, index * 100.0)],
  engine: 'Test',
  createdAt: DateTime.utc(2026, 12, 22),
);

final tiles = WorkerTiles(base: Uri.parse('https://worker.example'), token: 't');

void main() {
  late Directory folder;
  late DateTime now;
  late bool failSome;
  late FakeHttpTransport transport;

  OfflineMapStore store() => OfflineMapStore(folder: () async => folder, transport: transport, now: () => now);

  setUp(() {
    folder = Directory.systemTemp.createTempSync('offline_maps');
    now = DateTime.utc(2026, 12, 22, 10);
    failSome = false;
    transport = FakeHttpTransport((request) {
      if (failSome && request.url.path.endsWith('0.png')) return HttpResponse(502, const []);
      return HttpResponse(200, List.filled(100, 1));
    });
  });

  tearDown(() => folder.deleteSync(recursive: true));

  test('speichern: Kacheln über den Worker mit Anmeldung, Eintrag und Index, danach ohne Netz lesbar', () async {
    final first = store();
    await first.save(route('a', 0), tiles, dark: false);
    final entry = first.entry('a')!;
    final expected = OfflineTiles.forRoute(route('a', 0).points);
    expect(entry.complete, isTrue);
    expect(entry.tiles.length, expected.length);
    expect(entry.bytes, expected.length * 100);
    expect(transport.requests.first.headers['Authorization'], 'Bearer t');
    expect(transport.requests.first.url.path, startsWith('/v1/maps/tiles/light/'));
    expect(first.tileFile(expected.last, style: 'light')!.existsSync(), isTrue);
    // Dunkler Stil fehlt: der helle wird genommen.
    expect(first.tileFile(expected.last, style: 'dark'), isNotNull);
    expect(first.tileFile(const TileKey(3, 1, 1), style: 'light'), isNull);

    // Neuer Start: aus dem Index, ohne Anfragen.
    final requests = transport.requests.length;
    final second = store();
    await second.load();
    expect(second.entry('a')!.tiles.length, expected.length);
    expect(second.tileFile(expected.first, style: 'light'), isNotNull);
    expect(transport.requests.length, requests);
  });

  test('gemeinsame Kacheln: zweite Route lädt nur Fehlendes, Entfernen lässt Kacheln der anderen', () async {
    final maps = store();
    await maps.save(route('a', 0), tiles, dark: false);
    final afterFirst = transport.requests.length;
    await maps.save(route('b', 10), tiles, dark: false);
    final shared = maps.entry('a')!.tiles.toSet().intersection(maps.entry('b')!.tiles.toSet());
    expect(shared, isNotEmpty);
    expect(transport.requests.length - afterFirst, maps.entry('b')!.tiles.length - shared.length);

    await maps.remove('a');
    expect(maps.entry('a'), isNull);
    for (final tile in shared) {
      expect(maps.tileFile(tile, style: 'light')!.existsSync(), isTrue);
    }
    final onlyA = maps.entry('b')!.tiles.toSet();
    final removed = OfflineTiles.forRoute(route('a', 0).points).where((tile) => !onlyA.contains(tile)).first;
    expect(
      File(p.join(folder.path, 'offline_karten', 'light', '${removed.z}', '${removed.x}', '${removed.y}.png'))
          .existsSync(),
      isFalse,
    );
  });

  test('fehlende Kacheln: teilweise gespeichert mit Hinweis, erneut versuchen lädt nur die fehlenden', () async {
    failSome = true;
    final maps = store();
    await maps.save(route('a', 0), tiles, dark: true);
    expect(maps.entry('a')!.complete, isFalse);
    expect(maps.error('a'), contains('Kacheln fehlen'));
    failSome = false;
    final before = transport.requests.length;
    await maps.save(route('a', 0), tiles, dark: true);
    expect(maps.entry('a')!.complete, isTrue);
    expect(maps.error('a'), isNull);
    expect(transport.requests.length - before, lessThan(maps.entry('a')!.tiles.length));
  });

  void expectAllThere(OfflineMapStore maps, String id) {
    for (final tile in maps.entry(id)!.tiles) {
      expect(maps.tileFile(tile, style: 'light')?.existsSync(), isTrue, reason: '$id ${tile.path}');
    }
  }

  test('zwei Downloads gleichzeitig, Entfernen dabei: keine Kachel geht verloren', () async {
    transport = FakeHttpTransport((request) async {
      await Future<void>.delayed(const Duration(milliseconds: 1));
      return HttpResponse(200, List.filled(100, 1));
    });
    final maps = store();
    await maps.save(route('alt', 180), tiles, dark: false);
    final long = maps.save(route('a', 0), tiles, dark: false);
    final other = maps.save(route('b', 90), tiles, dark: false);
    await maps.remove('alt');
    await Future.wait([long, other]);
    expect(maps.entry('a')!.complete && maps.entry('b')!.complete, isTrue);
    expectAllThere(maps, 'a');
    expectAllThere(maps, 'b');
    // Nichts Überflüssiges bleibt liegen.
    final files = folder.listSync(recursive: true).whereType<File>().where((file) => file.path.endsWith('.png'));
    expect(files.length, {...maps.entry('a')!.tiles, ...maps.entry('b')!.tiles}.length);
  });

  test('Aktualisieren lädt neu; ohne Netz bleibt die alte Karte mit ihrem Ablauf', () async {
    final maps = store();
    await maps.save(route('a', 0), tiles, dark: false);
    final count = transport.requests.length;
    now = now.add(const Duration(days: 10));
    await maps.save(route('a', 0), tiles, dark: false);
    expect(transport.requests.length, count * 2);
    expect(maps.entry('a')!.savedAt, now);
    final saved = now;
    now = now.add(const Duration(days: 10));
    transport = FakeHttpTransport((_) => throw const HttpTransportException('offline'));
    final offline = store();
    await offline.save(route('a', 0), tiles, dark: false);
    expect(offline.entry('a')!.savedAt.isAtSameMomentAs(saved), isTrue);
    expect(offline.error('a'), contains('bisherige Karte bleibt'));
    expectAllThere(offline, 'a');
  });

  test('fehlende Datei: Kachel kommt aus dem Netz', () async {
    final maps = store();
    await maps.save(route('a', 0), tiles, dark: false);
    final tile = maps.entry('a')!.tiles.first;
    maps.tileFile(tile, style: 'light')!.deleteSync();
    expect(maps.tileFile(tile, style: 'light'), isNull);
  });

  test('kein Netz: nichts gespeichert, Fehler mit Hinweis', () async {
    transport = FakeHttpTransport((_) => throw const HttpTransportException('offline'));
    final maps = store();
    await maps.save(route('a', 0), tiles, dark: false);
    expect(maps.entry('a'), isNull);
    expect(maps.error('a'), contains('Keine Kartenkacheln'));
  });

  test('nach 30 Tagen beim Start entfernt', () async {
    await store().save(route('a', 0), tiles, dark: false);
    now = now.add(const Duration(days: 29));
    final kept = store();
    await kept.load();
    expect(kept.entry('a'), isNotNull);
    now = now.add(const Duration(days: 2));
    final later = store();
    await later.load();
    expect(later.entry('a'), isNull);
    expect(
      Directory(p.join(folder.path, 'offline_karten', 'light')).listSync(recursive: true).whereType<File>(),
      isEmpty,
    );
  });
}
