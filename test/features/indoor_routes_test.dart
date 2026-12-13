import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/indoor/indoor_providers.dart';
import 'package:aironludi/features/indoor/indoor_ride_controller.dart';
import 'package:aironludi/features/indoor/indoor_routes_screen.dart';
import 'package:aironludi/features/indoor/indoor_screen.dart';
import 'package:aironludi/features/routes/route_parts.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/services/trainer/indoor_route_store.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../app_test.dart' show app;
import '../support/fake_heart_rate_transport.dart';
import '../support/fake_trainer_transport.dart';

/// GPX nach Norden, je 0,001° (≈ 111 m).
Uint8List _gpx(String name, List<double> elevations, {double lat = 50}) => Uint8List.fromList(
  utf8.encode(
    '<gpx><metadata><name>$name</name></metadata><trk><trkseg>'
    '${[for (final (i, ele) in elevations.indexed) '<trkpt lat="${lat + i * 0.001}" lon="8"><ele>$ele</ele></trkpt>'].join()}'
    '</trkseg></trk></gpx>',
  ),
);

/// Strecken im Speicher statt in Dateien (Datei-Ein-/Ausgabe läuft in Widget-Tests nicht von selbst weiter).
class _MemoryRouteStore extends IndoorRouteStore {
  _MemoryRouteStore() : super(() async => Directory.systemTemp);

  final routes = <SavedIndoorRoute, IndoorRoute>{};
  final downloads = <String>[];

  @override
  Future<List<SavedIndoorRoute>> list() async => routes.keys.toList().reversed.toList();

  @override
  Future<SavedIndoorRoute> import(Uint8List bytes, {required String fileName, String? courseId, DateTime? now}) async {
    final route = IndoorRoute.fromGpx(IndoorRouteStore.gpxText(bytes), fallbackTitle: fileName);
    final course = RaceCourses.byId(courseId);
    final saved = SavedIndoorRoute(
      id: route.hash,
      title: course == null ? route.title : '${course.name} (${course.distanceClass})',
      length: route.length,
      elevationGain: route.elevationGain,
      isLoop: route.isLoop,
      added: DateTime(2026, 12, 13),
      courseId: courseId,
    );
    routes
      ..removeWhere((old, _) => old.id == saved.id)
      ..[saved] = route;
    return saved;
  }

  @override
  Future<SavedIndoorRoute> download(RaceCourse course, {DateTime? now}) async {
    downloads.add(course.id);
    return import(_gpx('Roth', [350, 360, 355], lat: 49.2), fileName: 'roth.gpx', courseId: course.id);
  }

  @override
  Future<IndoorRoute> load(SavedIndoorRoute saved, {int smoothing = RouteSmoothing.defaultLevel}) async =>
      routes[saved]!.withSmoothing(smoothing);

  @override
  Future<void> delete(String id) async => routes.removeWhere((saved, _) => saved.id == id);
}

Future<void> _guidelines(WidgetTester tester) async {
  expect(tester.takeException(), isNull);
  await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
  await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  await expectLater(tester, meetsGuideline(textContrastGuideline));
}

void main() {
  late FakeTrainerTransport transport;
  late _MemoryRouteStore store;

  setUp(() => OsmTiles.cacheDisabled = true);

  Future<ProviderContainer> open(WidgetTester tester, {Widget screen = const IndoorScreen()}) async {
    transport = FakeTrainerTransport()..services['T1'] = {Ftms.service};
    store = _MemoryRouteStore();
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

    await tester.tap(find.byKey(const ValueKey('rolle:strecken')));
    await tester.pumpAndSettle();
    expect(find.text('Strecken'), findsOneWidget);
    expect(find.text('Hausrunde'), findsOneWidget);
    expect(find.text('0,2 km · 6 hm'), findsOneWidget);
    expect(find.text('Challenge Roth'), findsOneWidget);
    await _guidelines(tester);

    await tester.tap(find.text('Hausrunde'));
    await tester.pumpAndSettle();
    expect(find.text('Steilste Stelle'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('^Höhenprofil')), findsOneWidget);
    await _guidelines(tester);
    await tester.scrollUntilVisible(find.byKey(const ValueKey('rolle:losfahren')), 200);
    // Glättung aus: die Höhen wie in der Datei; gemerkt für das nächste Mal.
    final slider = tester.widget<Slider>(find.byKey(const ValueKey('rolle:glaettung')));
    slider.onChanged!(0);
    await tester.pumpAndSettle();
    expect(find.text('Aus: Höhen wie in der Datei.'), findsOneWidget);
    expect(container.read(settingsStoreProvider).intValue(SettingsKeys.trainerSmoothing), 0);

    await tester.tap(find.byKey(const ValueKey('rolle:losfahren')));
    await tester.pumpAndSettle();
    expect(find.text('Hausrunde'), findsOneWidget, reason: 'Titel der Fahrt');
    expect(find.bySemanticsLabel(RegExp(r'^Steigung 5 Prozent\. Noch 0,2 km')), findsOneWidget);
    expect(find.byKey(const ValueKey('rolle:steigung')), findsNothing, reason: 'Steigung kommt aus der Strecke');
    await _guidelines(tester);

    // Mit 250 W ist die Strecke in unter einer Minute geschafft; danach die Auswertung.
    final ride = container.read(indoorRideProvider);
    expect(ride.route?.title, 'Hausrunde');
    for (var second = 0; second < 90 && ride.phase == RidePhase.riding; second++) {
      transport.links['T1']!.ride(watts: 250, cadence: 90);
      await tester.pump(const Duration(seconds: 1));
    }
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('rolle:fertig')), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('Rennstrecke laden, kaputte Datei, Strecke löschen', (tester) async {
    final semantics = tester.ensureSemantics();
    var file = (name: 'kaputt.gpx', bytes: Uint8List.fromList(utf8.encode('<html></html>')));
    await open(tester, screen: IndoorRoutesScreen(pickFile: () async => file));
    expect(find.text('Noch keine Strecke gespeichert.'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('rolle:strecke-laden')));
    await tester.pumpAndSettle();
    expect(find.text('Strecke nicht geladen'), findsOneWidget);
    expect(find.textContaining('Keine GPX-Datei'), findsOneWidget);
    await _guidelines(tester);

    file = (name: 'gut.gpx', bytes: _gpx('Seerunde', [10, 12, 11]));
    await tester.tap(find.text('Erneut versuchen'));
    await tester.pumpAndSettle();
    expect(find.text('Strecke nicht geladen'), findsNothing);
    expect(find.text('Seerunde'), findsOneWidget);

    await tester.scrollUntilVisible(find.byKey(const ValueKey('rolle:rennen:challenge-roth')), 200);
    await tester.tap(find.byKey(const ValueKey('rolle:rennen:challenge-roth')));
    await tester.pumpAndSettle();
    expect(store.downloads, ['challenge-roth']);
    expect(find.text('„Challenge Roth (Langdistanz)“ gespeichert'), findsOneWidget);
    expect(find.byKey(const ValueKey('rolle:training:challenge-almere')), findsOneWidget);
    expect(
      find.text('Langdistanz · Die Datei gibt der Veranstalter erst am Renntag frei; bis dahin die Trainingsrunde.'),
      findsOneWidget,
    );

    // Hinweis ausblenden lassen (liegt sonst über dem Knopf unten).
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Seerunde'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Seerunde'));
    await tester.pumpAndSettle();
    // Ohne verbundenen Trainer kein Losfahren.
    await tester.scrollUntilVisible(find.byKey(const ValueKey('rolle:strecke-loeschen')), 200);
    expect(find.text('Verbinde zuerst den Trainer.'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('rolle:strecke-loeschen')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Löschen'));
    await tester.pumpAndSettle();
    expect(find.text('Seerunde'), findsNothing);
    expect(store.routes.keys.map((saved) => saved.courseId), ['challenge-roth']);
    semantics.dispose();
  });
}
