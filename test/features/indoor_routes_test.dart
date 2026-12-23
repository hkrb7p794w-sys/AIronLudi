import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/indoor/indoor_providers.dart';
import 'package:aironludi/features/indoor/indoor_ride_controller.dart';
import 'package:aironludi/features/indoor/indoor_route_detail_screen.dart';
import 'package:aironludi/features/indoor/indoor_routes_screen.dart';
import 'package:aironludi/features/indoor/indoor_screen.dart';
import 'package:aironludi/features/routes/route_parts.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/services/routing/route_weather_service.dart';
import 'package:aironludi/services/routing/routing_providers.dart';
import 'package:aironludi/services/trainer/indoor_route_store.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../app_test.dart' show app;
import '../support/fake_heart_rate_transport.dart';
import '../support/fake_trainer_transport.dart';
import '../support/memory_indoor_route_store.dart';
import '../support/road_simulation.dart';

/// GPX nach Norden, je 0,001° (≈ 111 m).
Uint8List _gpx(String name, List<double> elevations, {double lat = 50}) => Uint8List.fromList(
  utf8.encode(
    '<gpx><metadata><name>$name</name></metadata><trk><trkseg>'
    '${[for (final (i, ele) in elevations.indexed) '<trkpt lat="${lat + i * 0.001}" lon="8"><ele>$ele</ele></trkpt>'].join()}'
    '</trkseg></trk></gpx>',
  ),
);

/// Geländemodell im Test: 4 % Steigung nach Norden ab 50° Breite; mit [fail] nicht erreichbar.
final class _Terrain implements RoutingBackend {
  bool fail = false;
  int calls = 0;

  @override
  Future<RoutedPath> route(
    List<GeoPoint> waypoints, {
    required RouteDiscipline discipline,
    required RouteVariant variant,
    double? elevationGain,
    double? distanceMeters,
    Set<RoutePreference> preferences = const {},
  }) => throw UnimplementedError();

  @override
  Future<List<double?>> elevations(List<GeoPoint> points) async {
    calls++;
    if (fail) throw const RoutingUnavailable('Kein Netz');
    return [for (final point in points) 100 + (point.latitude - 50) * 111195 * 0.04];
  }
}

/// Wind den ganzen Tag 20 km/h aus Süden.
final class _Weather implements WeatherSource {
  @override
  Future<List<WeatherHour>> forecast(GeoPoint point, CalendarDay day) async => [
    for (var hour = 0; hour < 24; hour++)
      WeatherHour(time: DateTime(day.year, day.month, day.day, hour), temperature: 8, windSpeed: 20, windFrom: 180),
  ];
}

/// GPX nach Norden ohne Höhen.
Uint8List _flat(String name, int count) => Uint8List.fromList(
  utf8.encode(
    '<gpx><trk><name>$name</name><trkseg>'
    '${[for (var i = 0; i < count; i++) '<trkpt lat="${50 + i * 0.001}" lon="8"/>'].join()}'
    '</trkseg></trk></gpx>',
  ),
);

/// GPX erst ≈ 540 m nach Osten, dann ≈ 550 m nach Norden.
Uint8List _corner() => Uint8List.fromList(
  utf8.encode(
    '<gpx><trk><name>Ecke</name><trkseg>'
    '${[for (var i = 0; i < 6; i++) '<trkpt lat="50" lon="${8 + i * 0.0015}"><ele>100</ele></trkpt>'].join()}'
    '${[for (var i = 1; i < 6; i++) '<trkpt lat="${50 + i * 0.001}" lon="8.0075"><ele>100</ele></trkpt>'].join()}'
    '</trkseg></trk></gpx>',
  ),
);

Future<void> _guidelines(WidgetTester tester) async {
  expect(tester.takeException(), isNull);
  await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
  await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  await expectLater(tester, meetsGuideline(textContrastGuideline));
}

void main() {
  late FakeTrainerTransport transport;
  late MemoryIndoorRouteStore store;
  late _Terrain terrain;

  setUp(() => OsmTiles.cacheDisabled = true);

  Future<ProviderContainer> open(WidgetTester tester, {Widget screen = const IndoorScreen()}) async {
    transport = FakeTrainerTransport()..services['T1'] = {Ftms.service};
    store = MemoryIndoorRouteStore()..downloadFile = (_) => _gpx('Roth', [350, 360, 355], lat: 49.2);
    terrain = _Terrain();
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final root = await tester.runAsync(
      () => app(
        onboarded: true,
        overrides: [
          trainerTransportProvider.overrideWithValue(transport),
          heartRateTransportProvider.overrideWithValue(FakeHeartRateTransport()),
          indoorRouteStoreProvider.overrideWithValue(store),
          routingBackendProvider.overrideWithValue(terrain),
          weatherSourceProvider.overrideWithValue(_Weather()),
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
    Navigator.of(tester.element(find.byType(LiquidTabBar))).push(MaterialPageRoute<void>(builder: (_) => screen));
    await tester.pumpAndSettle();
    return container;
  }

  testWidgets('Strecke fahren: Liste, Vorschau mit Glättung, Steigung aus der Strecke, Ziel', (tester) async {
    final semantics = tester.ensureSemantics();
    final container = await open(tester);
    // 222 m: erst 5 % bergauf, dann flach.
    await store.import(_gpx('Hausrunde', [100, 105.56, 105.56]), fileName: 'haus.gpx');

    await tester.tap(find.byKey(const ValueKey('quads:strecken')));
    await tester.pumpAndSettle();
    expect(find.text('Strecken'), findsOneWidget);
    expect(find.text('Hausrunde'), findsOneWidget);
    expect(find.text('0,2 km · 6 hm · ≈ 1 min'), findsOneWidget);
    expect(find.text('Challenge Roth'), findsOneWidget);
    await _guidelines(tester);

    await tester.tap(find.text('Hausrunde'));
    await tester.pumpAndSettle();
    expect(find.text('Steilste Stelle'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('^Höhenprofil')), findsOneWidget);
    await _guidelines(tester);
    await tester.ensureVisible(find.byKey(const ValueKey('quads:glaettung')));
    await tester.pumpAndSettle();
    // Glättung aus: die Höhen wie in der Datei; gemerkt für das nächste Mal.
    final slider = tester.widget<Slider>(find.byKey(const ValueKey('quads:glaettung')));
    slider.onChanged!(0);
    await tester.pumpAndSettle();
    expect(find.text('Aus: Höhen wie in der Datei.'), findsOneWidget);
    expect(container.read(settingsStoreProvider).intValue(SettingsKeys.trainerSmoothing), 0);

    await tester.scrollUntilVisible(find.byKey(const ValueKey('quads:losfahren')), 200);
    await tester.pumpAndSettle();
    // Mitte des Bildschirms: unten liegt die Reiterleiste, und Abschnitte darüber verschieben den Knopf.
    unawaited(Scrollable.ensureVisible(tester.element(find.byKey(const ValueKey('quads:losfahren'))), alignment: 0.5));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('quads:losfahren')));
    await tester.pumpAndSettle();
    expect(find.text('Hausrunde'), findsOneWidget, reason: 'Titel der Fahrt');
    expect(find.bySemanticsLabel(RegExp(r'^Steigung 5 Prozent\. Noch 0,2 km')), findsOneWidget);
    expect(find.byKey(const ValueKey('quads:steigung')), findsNothing, reason: 'Steigung kommt aus der Strecke');
    await _guidelines(tester);

    // Mit 250 W ist die Strecke in unter einer Minute geschafft; danach die Auswertung.
    final ride = container.read(indoorRideProvider);
    expect(ride.route?.title, 'Hausrunde');
    for (var second = 0; second < 90 && ride.phase == RidePhase.riding; second++) {
      transport.links['T1']!.ride(watts: 250, cadence: 90);
      await tester.pump(const Duration(seconds: 1));
    }
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('quads:fertig')), findsOneWidget);
    expect(find.text('Nicht gespeichert'), findsOneWidget, reason: 'unter einer Minute nicht in den Verlauf');
    semantics.dispose();
  });

  testWidgets('Navigationskarte: Fahrtrichtung oben, folgt der Fahrt um die Ecke', (tester) async {
    final semantics = tester.ensureSemantics();
    final container = await open(tester);
    final saved = await store.import(_corner(), fileName: 'ecke.gpx');
    final ride = container.read(indoorRideProvider)..start(kind: RideKind.route, route: store.routes[saved]);
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel(RegExp('^Karte der Strecke in Fahrtrichtung')), findsOneWidget);
    expect(find.byIcon(Icons.navigation), findsOneWidget, reason: 'Fahrer als Pfeil');
    MapCamera camera() => tester.widget<FlutterMap>(find.byType(FlutterMap)).mapController!.camera;
    double heading() => (-camera().rotation % 360 + 360) % 360;
    // Nach Osten: die Karte ist um 90° gedreht, damit die Fahrtrichtung oben liegt.
    expect(heading(), closeTo(90, 1));
    await _guidelines(tester);

    // Um die Ecke: die Karte dreht sich mit, bis Norden wieder oben ist.
    for (var second = 0; second < 120 && ride.distanceMeters < 800; second++) {
      transport.links['T1']!.ride(watts: 250, cadence: 90);
      await tester.pump(const Duration(seconds: 1));
    }
    await tester.pump(const Duration(seconds: 1));
    expect(ride.distanceMeters, greaterThan(800));
    expect(heading(), anyOf(closeTo(0, 1), closeTo(360, 1)));
    ride.reset();
    await tester.pumpAndSettle();
    semantics.dispose();
  });

  testWidgets('Rennstrecke laden, kaputte Datei, Strecke löschen', (tester) async {
    final semantics = tester.ensureSemantics();
    var file = (name: 'kaputt.gpx', bytes: Uint8List.fromList(utf8.encode('<html></html>')));
    await open(tester, screen: IndoorRoutesScreen(pickFile: () async => file));
    expect(find.text('Noch keine Strecke gespeichert.'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('quads:strecke-laden')));
    await tester.pumpAndSettle();
    expect(find.text('Strecke nicht geladen'), findsOneWidget);
    expect(find.textContaining('Keine GPX-Datei'), findsOneWidget);
    await _guidelines(tester);

    file = (name: 'gut.gpx', bytes: _gpx('Seerunde', [10, 12, 11]));
    await tester.tap(find.text('Erneut versuchen'));
    await tester.pumpAndSettle();
    expect(find.text('Strecke nicht geladen'), findsNothing);
    expect(find.text('Seerunde'), findsOneWidget);

    // Hinweis „gespeichert“ ausblenden lassen (liegt sonst über Roth).
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('quads:rennen:challenge-roth')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('quads:rennen:challenge-roth')));
    await tester.pumpAndSettle();
    expect(store.downloads, ['challenge-roth']);
    expect(find.text('„Challenge Roth (Langdistanz)“ gespeichert'), findsOneWidget);

    // Gespeichert: Roth steht mit seiner Strecke da und öffnet sie, statt noch einmal zu laden.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    final rothRow = find.byKey(const ValueKey('quads:rennen:challenge-roth'));
    expect(
      find.descendant(of: rothRow, matching: find.textContaining('Langdistanz · Strecke gespeichert · ')),
      findsOneWidget,
    );
    expect(find.descendant(of: rothRow, matching: find.byIcon(Icons.download)), findsNothing);
    await tester.tap(rothRow);
    await tester.pumpAndSettle();
    expect(find.byType(IndoorRouteDetailScreen), findsOneWidget);
    expect(store.downloads, ['challenge-roth']);
    Navigator.of(tester.element(find.byType(IndoorRouteDetailScreen))).pop();
    await tester.pumpAndSettle();

    // Hinweis ausblenden lassen (liegt sonst über dem Knopf unten).
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    tester.state<ScrollableState>(find.byType(Scrollable).first).position.jumpTo(0);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Seerunde'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Seerunde'));
    await tester.pumpAndSettle();
    // Ohne verbundenen Trainer kein Losfahren.
    await tester.scrollUntilVisible(find.byKey(const ValueKey('quads:strecke-loeschen')), 200);
    expect(find.text('Verbinde zuerst den Trainer.'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('quads:strecke-loeschen')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('quads:strecke-loeschen')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Löschen'));
    await tester.pumpAndSettle();
    expect(find.text('Seerunde'), findsNothing);
    expect(store.routes.keys.map((saved) => saved.courseId), ['challenge-roth']);
    semantics.dispose();
  });

  testWidgets('Tour de France 2027 (22.12.2026): Etappen in Reihenfolge, Tippen lädt die Datei; Mallorca 312', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await open(tester, screen: IndoorRoutesScreen(pickFile: () async => null));
    final mallorca = find.byKey(const ValueKey('quads:rennen:mallorca-312'));
    await tester.ensureVisible(mallorca);
    expect(find.descendant(of: mallorca, matching: find.byIcon(Icons.download)), findsOneWidget);
    final entry = find.byKey(const ValueKey('quads:tour-de-france'));
    await tester.ensureVisible(entry);
    await tester.pumpAndSettle();
    await tester.tap(entry);
    await tester.pumpAndSettle();
    expect(find.text('TOUR DE FRANCE 2027 (21)'), findsOneWidget);
    double top(int stage) => tester.getTopLeft(find.byKey(ValueKey('quads:rennen:tour-de-france-2027-$stage'))).dy;
    expect(top(2), greaterThan(top(1)));
    expect(find.textContaining('184 km, flach · Edinburgh – Carlisle'), findsOneWidget);
    await _guidelines(tester);

    await tester.enterText(find.byKey(const ValueKey('quads:rennen-suche')), 'grand colombier');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('quads:rennen:tour-de-france-2027-9')));
    await tester.pumpAndSettle();
    expect(store.downloads, ['tour-de-france-2027-9']);
    expect(store.routes.keys.single.title, 'Tour de France 2027, Etappe 9 (Villars-les-Dombes – Grand Colombier)');
    semantics.dispose();
  });

  testWidgets('Alle Rennen: Suche, Filter, Seite öffnen, die nächste Datei bekommt den Namen des Rennens', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final opened = <Uri>[];
    var file = (name: 'bike.gpx', bytes: _gpx('Track 1', [120, 140, 130]));
    await open(
      tester,
      screen: IndoorRoutesScreen(
        pickFile: () async => file,
        openUrl: (url) async {
          opened.add(url);
          return true;
        },
      ),
    );
    await tester.ensureVisible(find.byKey(const ValueKey('quads:alle-rennen')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Rennen: Ironman, 70.3, Challenge und Radrennen'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('quads:alle-rennen')));
    await tester.pumpAndSettle();
    expect(find.text('Alle Rennen'), findsOneWidget);
    expect(find.textContaining(RegExp(r'^EUROPA \(\d+\)$')), findsOneWidget);
    await _guidelines(tester);

    // Trainingsrunde von Almere öffnet die Seite des Veranstalters.
    await tester.enterText(find.byKey(const ValueKey('quads:rennen-suche')), 'almere');
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Langdistanz · Almere, Niederlande · Die Datei gibt der Veranstalter erst am Renntag frei; bis dahin die '
        'Trainingsrunde.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('quads:training:challenge-almere')));
    await tester.pumpAndSettle();
    expect(opened.single.host, 'afstandmeten.nl');

    // Filter: Challenge mit 100er-Distanz; Ironman findet Walchsee nicht.
    await tester.enterText(find.byKey(const ValueKey('quads:rennen-suche')), 'walchsee');
    await tester.pumpAndSettle();
    expect(find.text('100er-Distanz · Walchsee, Österreich'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('quads:filter:ironman')));
    await tester.pumpAndSettle();
    expect(find.text('Kein Rennen gefunden.'), findsOneWidget);
    await tester.tap(find.text('Im Web nach der Radstrecke suchen'));
    await tester.pumpAndSettle();
    expect(opened.last.queryParameters['q'], 'walchsee Bike Course GPX');

    // Ironman 70.3 ohne Datei des Veranstalters: Strecke bei Ride with GPS öffnen, zurück zu den Strecken.
    await tester.tap(find.byKey(const ValueKey('quads:filter:ironman703')));
    await tester.enterText(find.byKey(const ValueKey('quads:rennen-suche')), 'Bad Schönborn');
    await tester.pumpAndSettle();
    expect(find.text('Ironman 70.3 Kraichgau'), findsOneWidget);
    expect(find.text('Ironman Frankfurt'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('quads:rennen:ironman-703-kraichgau')));
    await tester.pumpAndSettle();
    expect(opened.last.host, 'ridewithgps.com');
    expect(opened.last.path, '/routes/${RaceCourseLinks.rideWithGps['ironman-703-kraichgau']}');
    expect(find.text('Nächste Datei: Ironman 70.3 Kraichgau'), findsOneWidget);
    expect(find.textContaining('Bei Ride with GPS anmelden (kostenlos)'), findsOneWidget);
    await _guidelines(tester);

    // Die geladene Datei heißt wie das Rennen; danach gilt die Zuordnung nicht mehr.
    await tester.tap(find.byKey(const ValueKey('quads:strecke-laden')));
    await tester.pumpAndSettle();
    expect(store.routes.keys.single.courseId, 'ironman-703-kraichgau');
    expect(find.text('Ironman 70.3 Kraichgau (Mitteldistanz)'), findsOneWidget);
    expect(find.byKey(const ValueKey('quads:zuordnung')), findsNothing);

    // Danach öffnet Kraichgau im Katalog die gespeicherte Strecke statt Ride with GPS.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('quads:alle-rennen')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('quads:alle-rennen')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('quads:rennen-suche')), 'Bad Schönborn');
    await tester.pumpAndSettle();
    expect(find.textContaining(RegExp(r'Mitteldistanz · Strecke gespeichert · .* · ≈ ')), findsOneWidget);
    final pages = opened.length;
    await tester.tap(find.byKey(const ValueKey('quads:rennen:ironman-703-kraichgau')));
    await tester.pumpAndSettle();
    expect(opened, hasLength(pages));
    expect(find.byType(IndoorRouteDetailScreen), findsOneWidget);
    expect(find.byKey(const ValueKey('quads:zuordnung')), findsNothing);
    Navigator.of(tester.element(find.byType(IndoorRouteDetailScreen))).pop();
    await tester.pumpAndSettle();

    // Zuordnung aufheben: die nächste Datei behält ihren eigenen Namen.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('quads:alle-rennen')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('quads:alle-rennen')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('quads:rennen-suche')), 'kona');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('quads:rennen:ironman-kona')));
    await tester.pumpAndSettle();
    expect(find.text('Nächste Datei: Ironman World Championship Kona'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('quads:zuordnung-aufheben')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('quads:zuordnung')), findsNothing);
    file = (name: 'eigene.gpx', bytes: _gpx('Track 2', [80, 90, 85], lat: 51));
    await tester.tap(find.byKey(const ValueKey('quads:strecke-laden')));
    await tester.pumpAndSettle();
    expect(store.routes.keys.map((saved) => saved.courseId), containsAll(['ironman-703-kraichgau', null]));
    expect(find.text('Track 2'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('Steile Strecke: Grenze des Trainers, Teilstück am Anstieg, nächster Anstieg und Widerstand', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final container = await open(tester);
    // ≈ 1,1 km flach, ≈ 1,1 km mit 10 %, ≈ 1,1 km flach.
    final heights = [
      for (var i = 0; i < 10; i++) 100.0,
      for (var i = 1; i <= 10; i++) 100 + i * 11.12,
      for (var i = 0; i < 10; i++) 211.2,
    ];
    await store.import(_gpx('Wand', heights), fileName: 'wand.gpx');
    await tester.tap(find.byKey(const ValueKey('quads:strecken')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Wand'));
    await tester.pumpAndSettle();

    // D100: etwa 6 % – die Strecke ist steiler, deshalb rechnet die App.
    await tester.scrollUntilVisible(find.byKey(const ValueKey('quads:steigungsgrenze')), 200);
    await tester.pumpAndSettle();
    expect(find.text('6 %'), findsOneWidget);
    expect(find.textContaining('mehr, als der Trainer schafft. Deshalb rechnet die App'), findsOneWidget);
    final ride = container.read(indoorRideProvider);
    expect(ride.maxGrade, 6);
    await tester.tap(find.byKey(const ValueKey('quads:steigungsgrenze')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Keine Grenze').last);
    await tester.pumpAndSettle();
    expect(find.text('Die Steigung geht so an den Trainer, wie sie ist.'), findsOneWidget);
    expect(container.read(settingsStoreProvider).intValue(SettingsKeys.trainerMaxGrade), 0);
    await tester.tap(find.byKey(const ValueKey('quads:steigungsgrenze')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('6 %').last);
    await tester.pumpAndSettle();
    expect(container.read(settingsStoreProvider).intValue(SettingsKeys.trainerMaxGrade), 6);

    // Teilstück: nur den Anstieg (mit Anlauf).
    await tester.scrollUntilVisible(find.byKey(const ValueKey('quads:anstieg:0')), 200);
    await tester.pumpAndSettle();
    // Die Glättung macht den Anstieg etwas länger und im Mittel flacher als in der Datei.
    expect(find.textContaining(RegExp(r'^Ab km 0,9: 1,[0-9] km · Ø [7-9],[0-9] %$')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('quads:anstieg:0')));
    await tester.pumpAndSettle();
    expect(find.textContaining(RegExp(r'^km 0,[0-9]–2,[0-9] · ')), findsOneWidget);
    final choice = tester.widget<SegmentedButton<RideGoalKind>>(find.byKey(const ValueKey('quads:ziel')));
    expect(choice.selected, {RideGoalKind.distance});
    await _guidelines(tester);

    // Die Anstiege stehen jetzt über dem Knopf.
    await tester.scrollUntilVisible(find.byKey(const ValueKey('quads:losfahren')), 200);
    await tester.pumpAndSettle();
    // Mitte des Bildschirms: unten liegt die Reiterleiste, und Abschnitte darüber verschieben den Knopf.
    unawaited(Scrollable.ensureVisible(tester.element(find.byKey(const ValueKey('quads:losfahren'))), alignment: 0.5));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('quads:losfahren')));
    await tester.pumpAndSettle();
    expect(ride.route!.title, startsWith('Wand (km 0,'));
    expect(ride.route!.length, lessThan(2500));
    expect(ride.routeBeyondTrainer, isTrue);
    expect(ride.shifting, ShiftingMode.simulated);

    // Vor dem Anstieg: wie weit noch, wie lang, wie steil; der Trainer bekommt berechnete Watt.
    transport.links['T1']!.ride(watts: 250, cadence: 90);
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining(RegExp(r'^Nächster Anstieg in 0,[0-9] km: 1[,0-9]* km · Ø')), findsOneWidget);
    expect(find.textContaining(RegExp(r'^Trainer: \d+ W \(berechnet\)')), findsOneWidget);
    for (var second = 0; second < 150 && !(ride.climbAhead?.inside ?? false); second++) {
      transport.links['T1']!.ride(watts: 400, cadence: 90);
      await tester.pump(const Duration(seconds: 1));
    }
    expect(ride.climbAhead?.inside, isTrue);
    expect(find.textContaining(RegExp(r'^Anstieg: noch [0-9,]+ km · Ø [0-9,]+ % · \d+ hm bis oben$')), findsOneWidget);
    ride.finish();
    await tester.pumpAndSettle();
    semantics.dispose();
  });

  testWidgets('Wie weit: nach Zeit endet die Fahrt sauber, nach Kilometern ab einem Startpunkt', (tester) async {
    final semantics = tester.ensureSemantics();
    final container = await open(tester);
    // ≈ 5 km flach.
    await store.import(_gpx('Lang', [for (var i = 0; i < 46; i++) 100.0]), fileName: 'lang.gpx');
    await tester.tap(find.byKey(const ValueKey('quads:strecken')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lang'));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.byKey(const ValueKey('quads:ziel')), 200);
    await tester.pumpAndSettle();
    expect(find.text('Ganze Strecke · 5,0 km'), findsOneWidget);
    await tester.tap(find.text('Zeit'));
    await tester.pumpAndSettle();
    expect(find.text('60 min'), findsWidgets);
    await tester.tap(find.byKey(const ValueKey('quads:dauer-weniger')));
    await tester.pumpAndSettle();
    expect(find.text('55 min'), findsWidgets);
    tester.widget<Slider>(find.byKey(const ValueKey('quads:dauer'))).onChanged!(5);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('quads:ziel-text')), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const ValueKey('quads:ziel-text'))).data, '5 min');
    await _guidelines(tester);

    await tester.scrollUntilVisible(find.byKey(const ValueKey('quads:losfahren')), 200);
    await tester.pumpAndSettle();
    // Mitte des Bildschirms: unten liegt die Reiterleiste, und Abschnitte darüber verschieben den Knopf.
    unawaited(Scrollable.ensureVisible(tester.element(find.byKey(const ValueKey('quads:losfahren'))), alignment: 0.5));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('quads:losfahren')));
    await tester.pumpAndSettle();
    final ride = container.read(indoorRideProvider);
    expect(ride.route!.title, 'Lang (5 min)');
    expect(ride.limit, (meters: null, seconds: 300));
    expect(find.bySemanticsLabel(RegExp(r'^Steigung 0 Prozent\. Ziel in 5:00 min · Noch 5 km')), findsOneWidget);
    // 150 W: nach fünf Minuten ist die Zeit um, lange vor dem Ende der Strecke.
    for (var second = 0; second < 400 && ride.phase == RidePhase.riding; second++) {
      transport.links['T1']!.ride(watts: 150, cadence: 85);
      await tester.pump(const Duration(seconds: 1));
    }
    await tester.pumpAndSettle();
    expect(ride.phase, RidePhase.finished);
    expect(ride.elapsed, 300);
    expect(ride.distanceMeters, lessThan(4000));
    expect(ride.goalReached, isTrue);
    expect(find.byKey(const ValueKey('quads:ziel-erreicht')), findsOneWidget);
    expect(ride.recording!.title, 'Lang (5 min)');
    await tester.scrollUntilVisible(find.byKey(const ValueKey('quads:fertig')), 200);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('quads:fertig')));
    await tester.pumpAndSettle();

    // Nach Kilometern: 2 km ab km 1.
    await tester.tap(find.byKey(const ValueKey('quads:strecken')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lang'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(const ValueKey('quads:ziel')), 200);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kilometer'));
    await tester.pumpAndSettle();
    expect(find.text('5 km'), findsOneWidget, reason: 'höchstens bis zum Ende der Strecke');
    tester.widget<Slider>(find.byKey(const ValueKey('quads:startpunkt'))).onChanged!(1000);
    await tester.pumpAndSettle();
    expect(find.text('Start: bei km 1'), findsOneWidget);
    tester.widget<Slider>(find.byKey(const ValueKey('quads:distanz'))).onChanged!(2);
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const ValueKey('quads:ziel-text'))).data, 'km 1,0–3,0 · 2,0 km');
    await tester.scrollUntilVisible(find.byKey(const ValueKey('quads:losfahren')), 200);
    await tester.pumpAndSettle();
    // Mitte des Bildschirms: unten liegt die Reiterleiste, und Abschnitte darüber verschieben den Knopf.
    unawaited(Scrollable.ensureVisible(tester.element(find.byKey(const ValueKey('quads:losfahren'))), alignment: 0.5));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('quads:losfahren')));
    await tester.pumpAndSettle();
    expect(ride.route!.title, 'Lang (km 1,0–3,0)');
    expect(ride.route!.length, closeTo(2000, 230));
    expect(ride.route!.points.first.latitude, closeTo(50.009, 0.0011));
    expect(ride.limit, (meters: null, seconds: null));
    ride.finish();
    await tester.pumpAndSettle();
    expect(ride.goalReached, isFalse, reason: 'selbst beendet');
    expect(find.byKey(const ValueKey('quads:ziel-erreicht')), findsNothing);
    semantics.dispose();
  });

  testWidgets('Am Ziel weiterfahren: nach Kilometern bzw. Zeit geht es weiter, Bestzeit am Ziel, eine Fahrt', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final container = await open(tester);
    // ≈ 5 km flach.
    await store.import(_gpx('Lang', [for (var i = 0; i < 46; i++) 100.0]), fileName: 'lang.gpx');
    final settings = container.read(settingsStoreProvider);

    Future<void> preview() async {
      await tester.tap(find.byKey(const ValueKey('quads:strecken')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lang'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.byKey(const ValueKey('quads:ziel')), 200);
      await tester.pumpAndSettle();
    }

    Future<void> go() async {
      await tester.scrollUntilVisible(find.byKey(const ValueKey('quads:losfahren')), 200);
      await tester.pumpAndSettle();
      unawaited(
        Scrollable.ensureVisible(tester.element(find.byKey(const ValueKey('quads:losfahren'))), alignment: 0.5),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('quads:losfahren')));
      await tester.pumpAndSettle();
    }

    // Ganze Strecke: kein Schalter (danach kommt nichts mehr).
    await preview();
    expect(find.byKey(const ValueKey('quads:weiterfahren')), findsNothing);

    // 1 km ab km 1, danach weiter.
    await tester.tap(find.text('Kilometer'));
    await tester.pumpAndSettle();
    tester.widget<Slider>(find.byKey(const ValueKey('quads:startpunkt'))).onChanged!(1000);
    await tester.pumpAndSettle();
    tester.widget<Slider>(find.byKey(const ValueKey('quads:distanz'))).onChanged!(1);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(const ValueKey('quads:weiterfahren')), 100);
    await tester.pumpAndSettle();
    expect(find.text('Nach den Kilometern endet die Fahrt nicht'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('quads:weiterfahren')));
    await tester.pumpAndSettle();
    expect(settings.boolValue(SettingsKeys.trainerOnward), isTrue);
    expect(find.textContaining('danach fährst du weiter, bis du beendest – spätestens bis zum Ende'), findsOneWidget);
    await _guidelines(tester);
    await go();

    final ride = container.read(indoorRideProvider);
    final part = ride.route!;
    expect(part.title, 'Lang (km 1,0–2,0)');
    final key = RideRecords.keyOf(part, ride.limit);
    for (var second = 0; second < 400 && !ride.pastGoal; second++) {
      transport.links['T1']!.ride(watts: 200, cadence: 85);
      await tester.pump(const Duration(seconds: 1));
    }
    expect(ride.pastGoal, isTrue);
    expect(ride.phase, RidePhase.riding, reason: 'am Ziel geht es weiter');
    expect(ride.goalReached, isTrue);
    expect(ride.route!.title, 'Lang (ab km 1,0)');
    expect(ride.route!.points.first.latitude, part.points.first.latitude);
    final atGoal = ride.distanceMeters;
    expect(atGoal, closeTo(part.length, 15));
    // Bestzeit für das Teilstück schon am Ziel gespeichert.
    final records = RideRecords.fromJson(settings.json(SettingsKeys.trainerRecords));
    expect(records.best[key]!.meters, closeTo(part.length, 15));
    expect(find.bySemanticsLabel(RegExp(r'^Steigung 0 Prozent\. Ziel erreicht · weiter · Noch')), findsOneWidget);

    // Eine Minute weiter, dann selbst beenden: eine Fahrt mit allem, Ziel erreicht.
    for (var second = 0; second < 60; second++) {
      transport.links['T1']!.ride(watts: 200, cadence: 85);
      await tester.pump(const Duration(seconds: 1));
    }
    expect(ride.distanceMeters, greaterThan(atGoal + 300));
    expect(ride.phase, RidePhase.riding);
    ride.finish();
    await tester.pumpAndSettle();
    expect(ride.recording!.title, 'Lang (ab km 1,0)');
    expect(ride.recording!.samples.last.distance, ride.distanceMeters);
    expect(find.byKey(const ValueKey('quads:ziel-erreicht')), findsOneWidget);
    // Die Bestzeit bleibt die vom Ziel, nicht die ganze Fahrt.
    final after = RideRecords.fromJson(settings.json(SettingsKeys.trainerRecords));
    expect(after.best[key]!.meters, closeTo(part.length, 15));
    await tester.scrollUntilVisible(find.byKey(const ValueKey('quads:fertig')), 200);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('quads:fertig')));
    await tester.pumpAndSettle();

    // Zeit: Schalter bleibt an, nach fünf Minuten geht es weiter.
    await preview();
    await tester.tap(find.text('Zeit'));
    await tester.pumpAndSettle();
    tester.widget<Slider>(find.byKey(const ValueKey('quads:dauer'))).onChanged!(5);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(const ValueKey('quads:weiterfahren')), 100);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(find.byKey(const ValueKey('quads:weiterfahren'))).value, isTrue);
    expect(find.text('Nach Ablauf der Zeit endet die Fahrt nicht'), findsOneWidget);
    await go();
    expect(ride.limit, (meters: null, seconds: 300));
    for (var second = 0; second < 310; second++) {
      transport.links['T1']!.ride(watts: 150, cadence: 85);
      await tester.pump(const Duration(seconds: 1));
    }
    expect(ride.phase, RidePhase.riding);
    expect(ride.pastGoal, isTrue);
    expect(ride.limit, (meters: null, seconds: null));
    expect(ride.elapsed, 310);
    ride.finish();
    await tester.pumpAndSettle();
    expect(ride.recording!.title, 'Lang');
    semantics.dispose();
  });

  testWidgets('Strecke ohne Höhen: Geländemodell, Wind und Steigungsgefühl gehen an den Trainer', (tester) async {
    final semantics = tester.ensureSemantics();
    final container = await open(tester);
    // ≈ 2,2 km nach Norden ohne Höhen.
    final flat = await store.import(_flat('Polder', 21), fileName: 'polder.gpx');
    expect(flat.heights, RouteHeights.none);

    await tester.tap(find.byKey(const ValueKey('quads:strecken')));
    await tester.pumpAndSettle();
    expect(find.text('Polder'), findsOneWidget);
    await tester.tap(find.text('Polder'));
    await tester.pumpAndSettle();
    expect(find.text('Höhen aus dem Geländemodell laden'), findsOneWidget);
    expect(find.text('Die Datei hat keine Höhen – ohne sie ist die Strecke flach.'), findsOneWidget);

    // Geländemodell nicht erreichbar: Fehler mit „Erneut versuchen“.
    terrain.fail = true;
    await tester.ensureVisible(find.byKey(const ValueKey('quads:hoehen')));
    await tester.tap(find.byKey(const ValueKey('quads:hoehen')));
    await tester.pumpAndSettle();
    expect(find.text('Höhen nicht geladen'), findsOneWidget);
    await _guidelines(tester);
    terrain.fail = false;
    await tester.tap(find.text('Erneut versuchen'));
    await tester.pumpAndSettle();
    expect(find.text('Höhen nicht geladen'), findsNothing);
    expect(find.text('Höhen kommen aus dem Geländemodell.'), findsOneWidget);
    expect(store.routes.keys.single.heights, RouteHeights.terrain);
    expect(store.routes.keys.single.elevationGain, closeTo(89, 1));

    // Wind aus dem Wetter am Start.
    await tester.ensureVisible(find.byKey(const ValueKey('quads:wind')));
    await tester.tap(find.byKey(const ValueKey('quads:wind')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Wetter am Start').last);
    await tester.pumpAndSettle();
    expect(find.text('Heute um diese Uhrzeit am Start: 20 km/h aus Süd.'), findsOneWidget);

    // Selbst einstellen: 40 km/h aus Nord – die Strecke führt nach Norden, also voll von vorn.
    await tester.tap(find.byKey(const ValueKey('quads:wind')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Selbst einstellen').last);
    await tester.pumpAndSettle();
    tester.widget<Slider>(find.byKey(const ValueKey('quads:windstaerke'))).onChanged!(40);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('quads:windrichtung')));
    await tester.tap(find.byKey(const ValueKey('quads:windrichtung')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('aus Nord').last);
    await tester.pumpAndSettle();
    expect(find.text('40 km/h aus Nord. Gegenwind bremst, Rückenwind schiebt.'), findsOneWidget);
    expect(
      WindSetting.fromJson(container.read(settingsStoreProvider).json(SettingsKeys.trainerWind)),
      const WindSetting(mode: WindMode.manual, manual: RideWind(speedKmh: 40, fromDegrees: 0)),
    );

    // Steigungsgefühl 150 %: Anstiege steiler, gemerkt.
    await tester.ensureVisible(find.byKey(const ValueKey('quads:steigungsgefuehl')));
    tester.widget<Slider>(find.byKey(const ValueKey('quads:steigungsgefuehl'))).onChanged!(150);
    await tester.pumpAndSettle();
    expect(find.text('Steigungsgefühl: 150 %'), findsOneWidget);
    expect(container.read(settingsStoreProvider).intValue(SettingsKeys.trainerGradeFeel), 150);
    await _guidelines(tester);

    final link = transport.links['T1']!;
    await tester.scrollUntilVisible(find.byKey(const ValueKey('quads:losfahren')), 200);
    await tester.pumpAndSettle();
    // Mitte des Bildschirms: unten liegt die Reiterleiste, und Abschnitte darüber verschieben den Knopf.
    unawaited(Scrollable.ensureVisible(tester.element(find.byKey(const ValueKey('quads:losfahren'))), alignment: 0.5));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('quads:losfahren')));
    await tester.pumpAndSettle();
    final ride = container.read(indoorRideProvider);
    expect(ride.wind, const RideWind(speedKmh: 40, fromDegrees: 0));
    // 40 km/h in 10 m Höhe → 20 km/h in Fahrerhöhe ≈ 5,6 m/s.
    expect(ride.headwind, closeTo(5.56, 0.01));
    expect(
      find.bySemanticsLabel(RegExp(r'^Steigung 4 Prozent\. Noch 2,2 km · Gegenwind 20 km/h · Steigungsgefühl 150 %$')),
      findsOneWidget,
    );
    await _guidelines(tester);

    // Automatische Pause: bis zum ersten Tritt leicht, dann die Strecke.
    expect(ride.autoPaused, isTrue);
    expect(link.written(Ftms.controlPoint).last, roadSimulation(0));
    link.ride(watts: 150, cadence: 0);
    await tester.pump(const Duration(seconds: 1));
    expect(ride.autoPaused, isFalse);

    // Ohne Trittfrequenz: SIM mit 4 % × 1,5 = 6 % und 5,5 m/s Gegenwind.
    final command = link.written(Ftms.controlPoint).lastWhere((bytes) => bytes.first == 0x11);
    expect(command.sublist(1, 3), [5500 & 0xff, 5500 >> 8]);
    expect((command[3] | command[4] << 8) / 100, closeTo(6, 0.3));
    ride.setGradeFeel(100);
    await tester.pump();
    final normal = link.written(Ftms.controlPoint).lastWhere((bytes) => bytes.first == 0x11);
    expect((normal[3] | normal[4] << 8) / 100, closeTo(4, 0.2));
    expect(container.read(settingsStoreProvider).intValue(SettingsKeys.trainerGradeFeel), 100);
    ride.finish();
    await tester.pumpAndSettle();
    semantics.dispose();
  });

  testWidgets('Datei ohne Höhen: beim Laden gleich aus dem Geländemodell, sonst flach mit Hinweis', (tester) async {
    var file = (name: 'polder.gpx', bytes: _flat('Polder', 12));
    await open(tester, screen: IndoorRoutesScreen(pickFile: () async => file));
    await tester.tap(find.byKey(const ValueKey('quads:strecke-laden')));
    await tester.pumpAndSettle();
    expect(find.text('„Polder“ gespeichert, Höhen aus dem Geländemodell'), findsOneWidget);
    expect(store.routes.keys.single.heights, RouteHeights.terrain);
    expect(terrain.calls, 1);

    terrain.fail = true;
    file = (name: 'deich.gpx', bytes: _flat('Deich', 30));
    await tester.tap(find.byKey(const ValueKey('quads:strecke-laden')));
    await tester.pumpAndSettle();
    expect(find.textContaining('„Deich“ gespeichert, aber ohne Höhen'), findsOneWidget);
    expect(store.routes.keys.map((saved) => saved.heights), containsAll([RouteHeights.terrain, RouteHeights.none]));
    // In der Liste steht, dass die Höhen fehlen (0 hm ist kein Messwert).
    expect(find.textContaining(RegExp(r'km · 0 hm · ≈ \d+ min · ohne Höhen$')), findsOneWidget);
  });
}
