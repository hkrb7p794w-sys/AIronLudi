import 'dart:io';

import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/indoor/indoor_providers.dart';
import 'package:aironludi/features/indoor/indoor_ride_controller.dart';
import 'package:aironludi/features/indoor/indoor_route_views.dart';
import 'package:aironludi/features/indoor/indoor_screen.dart';
import 'package:aironludi/features/routes/route_parts.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

import '../app_test.dart' show app;
import '../support/fake_heart_rate_transport.dart';
import '../support/fake_trainer_transport.dart';
import '../support/fake_web_view.dart';

/// Karte der Fahrt in 3D (Wunsch vom 22.12.2026). Eigene Datei: Eine gesetzte WebView-Plattform bleibt im ganzen Lauf.
void main() {
  late FakeTrainerTransport transport;

  setUp(() => OsmTiles.cacheDisabled = true);

  Future<ProviderContainer> open(WidgetTester tester) async {
    transport = FakeTrainerTransport()..services['T1'] = {Ftms.service, ZwiftProtocol.service};
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final root = await tester.runAsync(
      () => app(
        onboarded: true,
        overrides: [
          trainerTransportProvider.overrideWithValue(transport),
          heartRateTransportProvider.overrideWithValue(FakeHeartRateTransport()),
        ],
      ),
    ) as UncontrolledProviderScope;
    final container = root.container;
    container
        .read(settingsStoreProvider)
        .setJson(SettingsKeys.trainerDevice, const PairedTrainerDevice(id: 'T1', name: 'D100').toJson())
        .ignore();
    await tester.pumpWidget(root);
    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.byType(LiquidTabBar)))
        .push(MaterialPageRoute<void>(builder: (_) => const IndoorScreen()));
    await tester.pumpAndSettle();
    return container;
  }

  Future<void> guidelines(WidgetTester tester) async {
    expect(tester.takeException(), isNull);
    await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  }

  testWidgets('Karte in 3D (22.12.2026): folgt der Fahrt, umschaltbar, bei Fehler 2D', (tester) async {
    final web = FakeWebViewPlatform();
    WebViewPlatform.instance = web;
    final container = await open(tester);
    final store = container.read(settingsStoreProvider);
    final ride = container.read(indoorRideProvider)
      ..setAutoPause(false)
      ..start(
        kind: RideKind.route,
        route: IndoorRoute.fromPoints(const [GeoPoint(50, 8), GeoPoint(50.01, 8), GeoPoint(50.02, 8)], title: 'T'),
      );
    // Die Seite kommt aus den Assets (außerhalb der Testuhr).
    Future<FakeWebViewController> loaded(int count) async {
      for (var index = 0; index < 50; index++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
        if (web.controllers.length == count && web.controllers.last.page != null) break;
      }
      return web.controllers.last;
    }

    final first = await loaded(1);
    expect(find.text('3D-Karte lädt …'), findsOneWidget);
    expect(first.baseUrl, startsWith('https://'));
    expect(first.page, contains('maplibregl'));
    expect(first.page, contains('rideWorld'));
    expect(first.page, isNot(matches(RegExp(r'\{\{[A-Z_]+\}\}'))));
    var last = -1;
    for (final name in const [
      'maplibre-gl.js',
      'three.js',
      'stage.js',
      'sky.js',
      'water.js',
      'relief.js',
      'road.js',
      'rider.js',
      'film.js',
      'world.js',
      'ride.js',
    ]) {
      final at = first.page!.indexOf('<script>${File('assets/map3d/$name').readAsStringSync()}</script>');
      expect(at, greaterThan(last), reason: name);
      last = at;
    }
    first.say('page');
    expect(first.scripts.single, startsWith('ride3d.setRoute([[8.0,50.0],'));
    expect(first.scripts.single, contains('ride3d.start({"lng":8.0,"lat":50.0,"bearing":0.0,'));
    first.say('ready');
    await tester.pump();
    expect(find.text('3D-Karte lädt …'), findsNothing);
    transport.links['T1']!.ride(watts: 250, cadence: 90);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(first.scripts.last, startsWith('ride3d.move('));
    // Die Beine treten mit der echten Trittfrequenz, in der Pause ruhen sie.
    expect(first.scripts.last, contains('"cadence":90'));
    ride.pause();
    await tester.pump();
    expect(first.scripts.last, contains('"cadence":0'));
    ride.resume();
    await tester.pump();
    expect(find.textContaining('OpenStreetMap'), findsWidgets);
    await guidelines(tester);

    // Auf 2D und zurück; die Wahl bleibt gespeichert.
    final toggle = find.byKey(const ValueKey('quads:karte-3d'));
    await tester.tap(toggle);
    await tester.pump();
    expect(find.byType(IndoorRouteMap), findsOneWidget);
    expect(store.boolValue(SettingsKeys.trainerMap3d), isFalse);
    await tester.tap(toggle);
    await tester.pump();
    expect(find.byType(IndoorRouteMap), findsNothing);
    expect(store.boolValue(SettingsKeys.trainerMap3d), isTrue);

    // Lädt 3D nicht, kommt die 2D-Karte mit Hinweis.
    await loaded(2);
    await tester.pump(const Duration(seconds: 25));
    await tester.pump();
    expect(find.byType(IndoorRouteMap), findsOneWidget);
    expect(find.textContaining('Die 3D-Karte lädt nicht'), findsOneWidget);
    ride.finish();
    await tester.pumpAndSettle();
  });
}
