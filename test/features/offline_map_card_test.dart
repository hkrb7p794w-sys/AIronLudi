// Offline-Karte in der Routenansicht: anbieten, speichern, entfernen; ohne Worker erklären.
import 'dart:io';

import 'package:aironludi/features/routes/offline_map_card.dart';
import 'package:aironludi/services/http/http_transport.dart';
import 'package:aironludi/services/routing/offline_maps.dart';
import 'package:aironludi/services/routing/routing_providers.dart';
import 'package:aironludi/services/routing/worker_maps.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../services/offline_maps_test.dart' show route;

/// Echte Datei-Ein-/Ausgabe laufen lassen und neu zeichnen, bis [done] gilt (höchstens etwa 10 s).
Future<void> settle(WidgetTester tester, bool Function() done) async {
  for (var round = 0; round < 500 && !done(); round++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
  }
  expect(done(), isTrue);
  // Index schreiben und Aufräumen laufen nach dem Eintrag weiter; danach meldet der Speicher die Änderung.
  for (var round = 0; round < 10; round++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
  }
}

void main() {
  late Directory folder;

  setUp(() => folder = Directory.systemTemp.createTempSync('offline_card'));
  tearDown(() => folder.deleteSync(recursive: true));

  Future<OfflineMapStore> pump(WidgetTester tester, {WorkerTiles? worker}) async {
    final store = OfflineMapStore(
      folder: () async => folder,
      transport: FakeHttpTransport((_) => HttpResponse(200, List.filled(50, 1))),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          offlineMapStoreProvider.overrideWith((ref) => store),
          workerTilesProvider.overrideWith((ref) async => worker),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: OfflineMapCard(route: route('a', 0))),
          ),
        ),
      ),
    );
    await tester.pump();
    return store;
  }

  testWidgets('anbieten mit Größe, speichern, entfernen', (tester) async {
    final store = await pump(
      tester,
      worker: WorkerTiles(base: Uri.parse('https://worker.example'), token: 't'),
    );
    expect(find.textContaining('Kacheln, etwa'), findsOneWidget);
    await tester.tap(find.text('Offline speichern'));
    await settle(tester, () => store.entry('a') != null && find.text('Offline verfügbar').evaluate().isNotEmpty);
    expect(find.text('Offline verfügbar'), findsOneWidget);
    expect(find.textContaining('bleibt bis'), findsOneWidget);
    expect(find.text('Aktualisieren'), findsOneWidget);

    await tester.tap(find.text('Entfernen'));
    await settle(tester, () => store.entry('a') == null && find.text('Offline speichern').evaluate().isNotEmpty);
    expect(find.text('Offline speichern'), findsOneWidget);
  });

  testWidgets('ohne Worker-Kacheln: Erklärung und erneut versuchen', (tester) async {
    await pump(tester);
    expect(find.textContaining('nur über den AIronLudi-Server'), findsOneWidget);
    expect(find.text('Erneut versuchen'), findsOneWidget);
    expect(find.text('Offline speichern'), findsNothing);
  });
}
