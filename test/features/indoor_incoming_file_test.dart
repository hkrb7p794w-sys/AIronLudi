// GPX-Dateien von außen (Wunsch vom 14.12.2026): Tippen auf die heruntergeladene Datei bzw. „Teilen › AIronLudi“
// speichert die Strecke – mit dem Namen des zuletzt gewählten Rennens – und öffnet ihre Vorschau.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:aironludi/data/secure/secret_store.dart';
import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/ai/coach_exchange.dart';
import 'package:aironludi/features/indoor/indoor_providers.dart';
import 'package:aironludi/features/indoor/indoor_ride_controller.dart';
import 'package:aironludi/features/indoor/indoor_route_detail_screen.dart';
import 'package:aironludi/features/indoor/indoor_screen.dart';
import 'package:aironludi/features/routes/route_parts.dart';
import 'package:aironludi/services/ai/ai_client.dart';
import 'package:aironludi/services/files/incoming_files.dart';
import 'package:aironludi/services/http/http_transport.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/services/routing/route_weather_service.dart';
import 'package:aironludi/services/routing/routing_providers.dart';
import 'package:aironludi/services/routing/worker_routing.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../app_test.dart' show app;
import '../support/fake_heart_rate_transport.dart';
import '../support/fake_trainer_transport.dart';
import '../support/memory_indoor_route_store.dart';

/// Geländemodell im Test: überall 120 m.
final class _Terrain implements RoutingBackend {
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
    return [for (final _ in points) 120];
  }
}

final class _Weather implements WeatherSource {
  @override
  Future<List<WeatherHour>> forecast(GeoPoint point, CalendarDay day) async => [
    for (var hour = 0; hour < 24; hour++)
      WeatherHour(time: DateTime(day.year, day.month, day.day, hour), temperature: 15, windSpeed: 0, windFrom: 0),
  ];
}

/// GPX nach Norden, je 0,001° (≈ 111 m); ohne [elevation] ohne Höhen.
String _gpx(String name, int points, {double? elevation}) =>
    '<gpx><trk><name>$name</name><trkseg>'
    '${[for (var i = 0; i < points; i++) '<trkpt lat="${49 + i * 0.001}" lon="8.7">${elevation == null ? '' : '<ele>$elevation</ele>'}</trkpt>'].join()}'
    '</trkseg></trk></gpx>';

void main() {
  late FakeTrainerTransport transport;
  late MemoryIndoorRouteStore store;
  late FakeIncomingFiles files;
  late _Terrain terrain;
  late Directory temp;

  setUp(() {
    OsmTiles.cacheDisabled = true;
    files = FakeIncomingFiles();
    temp = Directory.systemTemp.createTempSync('aironludi-incoming-');
  });

  tearDown(() {
    if (temp.existsSync()) temp.deleteSync(recursive: true);
  });

  /// Kopie wie von iOS bzw. Android: eigener Ordner unter `incoming`.
  IncomingFile copy(String name, String content) {
    final folder = Directory(p.join(temp.path, 'incoming', 'f${temp.listSync(recursive: true).length}'))
      ..createSync(recursive: true);
    final file = File(p.join(folder.path, name))..writeAsStringSync(content);
    return (path: file.path, name: name);
  }

  /// Echte Datei-Ein-/Ausgabe laufen lassen und die Oberfläche nachziehen.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 30; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }

  Future<ProviderContainer> open(WidgetTester tester, {HttpResponse? health}) async {
    transport = FakeTrainerTransport()..services['T1'] = {Ftms.service};
    store = MemoryIndoorRouteStore();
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
          incomingFilesProvider.overrideWithValue(files),
          if (health != null) ...[
            publicMapServicesProvider.overrideWithValue(false),
            releasedMapServicesProvider.overrideWith((ref) => Completer<MapServices>().future),
            workerRoutingProvider.overrideWith(
              (ref) => WorkerRouting(
                AIClient(
                  secrets: Secrets.memory({}),
                  settings: ref.watch(settingsStoreProvider),
                  transport: FakeHttpTransport((_) => health),
                ),
                server: 'https://w.example',
              ),
            ),
          ],
        ],
      ),
    ) as UncontrolledProviderScope;
    final container = root.container;
    container
        .read(settingsStoreProvider)
        .setJson(SettingsKeys.trainerDevice, const PairedTrainerDevice(id: 'T1', name: 'D100').toJson())
        .ignore();
    await tester.pumpWidget(root);
    await settle(tester);
    return container;
  }

  testWidgets('Datei nach dem Download: Name des Rennens, Höhen aus dem Geländemodell, Vorschau, Kopie gelöscht', (
    tester,
  ) async {
    final container = await open(tester);
    expect(files.takes, greaterThanOrEqualTo(1), reason: 'beim Start nachsehen');
    final course = RaceCourses.all.firstWhere((course) => course.download == null);
    // In AIronQuads › Strecken das Rennen gewählt; die Seite des Veranstalters ist offen.
    container.read(pendingRaceCourseProvider.notifier).set(course);

    final file = copy('bike-course.gpx', _gpx('Bike Course', 30));
    files.arrive(file);
    await settle(tester);

    final saved = store.routes.keys.single;
    expect(saved.title, '${course.name} (${course.distanceClass})');
    expect(saved.courseId, course.id);
    expect(terrain.calls, greaterThan(0), reason: 'Datei ohne Höhen');
    expect(find.text('„${saved.title}“ gespeichert, Höhen aus dem Geländemodell'), findsOneWidget);
    expect(container.read(pendingRaceCourseProvider), isNull);
    expect(Directory(p.dirname(file.path)).existsSync(), isFalse);

    // Vorschau der neuen Strecke über AIronQuads; zurück landet man in AIronQuads.
    expect(find.byType(IndoorRouteDetailScreen), findsOneWidget);
    expect(find.text(saved.title), findsWidgets);
    Navigator.of(tester.element(find.byType(IndoorRouteDetailScreen))).pop();
    await tester.pumpAndSettle();
    expect(find.byType(IndoorScreen), findsOneWidget);
    expect(find.byType(IndoorRouteDetailScreen), findsNothing);
  });

  final answers = {
    'freigegeben': (200, '{"maps": {"store": {"height": true}}}', 1, 'Höhen aus dem Geländemodell'),
    'nicht erreichbar': (503, '{}', 1, 'Höhen aus dem Geländemodell'),
    'nicht freigegeben': (200, '{"maps": {"store": {}}}', 0, 'gespeichert. Die Datei hat keine Höhen'),
  };
  for (final MapEntry(key: name, value: (status, body, calls, message)) in answers.entries) {
    testWidgets('Store, Datei wartet schon beim Start, Höhendienst $name', (tester) async {
      files.waiting.add(copy('runde.gpx', _gpx('Hausrunde', 20)));
      await open(tester, health: HttpResponse(status, utf8.encode(body)));

      expect(terrain.calls, calls);
      expect(find.textContaining(message), findsOneWidget);
    });
  }

  testWidgets('Schon beim Start wartend, kaputte Datei daneben: Fehler mit Hinweis, gute Datei gespeichert', (
    tester,
  ) async {
    files.waiting
      ..add(copy('kaputt.gpx', 'kein gpx'))
      ..add(copy('runde.gpx', _gpx('Hausrunde', 20, elevation: 100)));
    await open(tester);

    expect(store.routes.keys.map((route) => route.title), ['Hausrunde']);
    expect(terrain.calls, 0, reason: 'Datei mit Höhen');
    expect(find.text('„Hausrunde“ gespeichert'), findsOneWidget);
    expect(find.byType(IndoorRouteDetailScreen), findsOneWidget);
    expect(temp.listSync(recursive: true).whereType<File>(), isEmpty);
  });

  testWidgets('Nur eine kaputte Datei: Hinweis, was zu tun ist; nichts geöffnet', (tester) async {
    files.waiting.add(copy('notizen.xml', 'kein gpx'));
    await open(tester);

    expect(store.routes, isEmpty);
    expect(find.textContaining('„notizen.xml“ nicht geladen.'), findsOneWidget);
    expect(find.textContaining('Wähle eine GPX-Datei oder ein ZIP mit einer GPX-Datei.'), findsOneWidget);
    expect(find.byType(IndoorScreen), findsNothing);
  });

  testWidgets('Während einer Fahrt: Strecke gespeichert, die Fahrt bleibt im Vordergrund', (tester) async {
    final container = await open(tester);
    Navigator.of(tester.element(find.byType(LiquidTabBar)))
        .push(MaterialPageRoute<void>(builder: (_) => const IndoorScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('quads:frei')));
    await tester.pump();
    expect(container.read(indoorRideProvider).phase, RidePhase.riding);

    files.arrive(copy('runde.gpx', _gpx('Hausrunde', 20, elevation: 100)));
    await settle(tester);

    expect(store.routes.keys.single.title, 'Hausrunde');
    expect(find.text('„Hausrunde“ gespeichert'), findsOneWidget);
    expect(find.byType(IndoorRouteDetailScreen), findsNothing);
    expect(find.byType(IndoorScreen), findsOneWidget);
    expect(container.read(indoorRideProvider).phase, RidePhase.riding);
    container.read(indoorRideProvider).finish();
    await tester.pumpAndSettle();
  });

  testWidgets('Trainingsplan aus Claude (Textdatei) öffnet den KI-Import mit dem Text, Kopie gelöscht', (tester) async {
    await open(tester);
    const plan = '# Trainingsplan ab 21.12.2026\n\nMontag: Schwimmen 2.000 m';
    final file = copy('Trainingsplan-ab-2026-12-21.txt', '\uFEFF$plan');
    files.arrive(file);
    await settle(tester);

    expect(find.byType(CoachImportScreen), findsOneWidget);
    final field = tester.widget<TextField>(find.byType(TextField).first);
    expect(field.controller?.text, plan);
    expect(store.routes, isEmpty);
    expect(Directory(p.dirname(file.path)).existsSync(), isFalse);
  });
}
