// Screenshot-Prüfstand: rendert die erreichbaren Screens mit Demo-Daten als PNG nach docs/roast/screenshots/.
// Nicht Teil des normalen Testlaufs (übersprungen ohne `--dart-define=SCREENSHOTS=true`):
//
//   flutter test --tags screenshots --dart-define=SCREENSHOTS=true --update-goldens test/screenshots
//
// Geräte: iPhone 15 (393 × 852 pt, Faktor 3, iOS) und kleines Android-Gerät (360 × 640 dp, Faktor 2, Android);
// je hell, dunkel und große Schrift (Textskalierung 1,3). Schrift: Inter (SIL OFL, test/screenshots/fonts) anstelle
// von SF Pro bzw. Roboto – ähnliche Laufweite, aber nicht identisch.
@Tags(['screenshots'])
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:aironludi/app/app.dart';
import 'package:aironludi/app/day_change.dart';
import 'package:aironludi/app/language.dart';
import 'package:aironludi/data/secure/secret_store.dart';
import 'package:aironludi/data/settings/appearance.dart';
import 'package:aironludi/data/settings/preferences.dart';
import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/account/account_views.dart';
import 'package:aironludi/features/account/usage_statistics_screen.dart';
import 'package:aironludi/features/activities/activities_screen.dart';
import 'package:aironludi/features/ai/ai_screen.dart';
import 'package:aironludi/features/ai/chat_screen.dart';
import 'package:aironludi/features/endurance/endurance_screens.dart';
import 'package:aironludi/features/game/game_views.dart';
import 'package:aironludi/features/game/trophy_views.dart';
import 'package:aironludi/features/gear/gear_screen.dart';
import 'package:aironludi/features/gym/gym_library.dart';
import 'package:aironludi/features/gym/gym_providers.dart';
import 'package:aironludi/features/gym/gym_screen.dart';
import 'package:aironludi/features/health/body_battery_screen.dart';
import 'package:aironludi/features/health/breathing_screen.dart';
import 'package:aironludi/features/health/habits_screen.dart';
import 'package:aironludi/features/health/health_screen.dart';
import 'package:aironludi/features/health/hrv_measurement_screen.dart';
import 'package:aironludi/features/health/mobility_screen.dart';
import 'package:aironludi/features/health/morning_report_views.dart';
import 'package:aironludi/features/indoor/indoor_map_fullscreen.dart';
import 'package:aironludi/features/indoor/indoor_providers.dart';
import 'package:aironludi/features/indoor/indoor_ride_controller.dart';
import 'package:aironludi/features/indoor/indoor_screen.dart';
import 'package:aironludi/features/indoor/indoor_settings_screen.dart';
import 'package:aironludi/features/indoor/trainer_devices_screen.dart';
import 'package:aironludi/features/indoor/workout_library_screen.dart';
import 'package:aironludi/features/me/me_screen.dart';
import 'package:aironludi/features/nutrition/body_measures_screen.dart';
import 'package:aironludi/features/nutrition/nutrition_goal_screen.dart';
import 'package:aironludi/features/nutrition/nutrition_screen.dart';
import 'package:aironludi/features/nutrition/supplements_screen.dart';
import 'package:aironludi/features/onboarding/notices_screen.dart';
import 'package:aironludi/features/onboarding/onboarding_screen.dart';
import 'package:aironludi/features/record/record_screen.dart';
import 'package:aironludi/features/routes/follow_route_screen.dart';
import 'package:aironludi/features/routes/route_detail_screen.dart';
import 'package:aironludi/features/routes/route_draw_screen.dart';
import 'package:aironludi/features/routes/route_parts.dart';
import 'package:aironludi/features/routes/route_planner_screen.dart';
import 'package:aironludi/features/routes/routes_screen.dart';
import 'package:aironludi/features/settings/backup_screen.dart';
import 'package:aironludi/features/settings/data_sources_screen.dart';
import 'package:aironludi/features/settings/discipline_settings.dart';
import 'package:aironludi/features/settings/heart_rate_sensor_screen.dart';
import 'package:aironludi/features/settings/legal_screen.dart';
import 'package:aironludi/features/settings/lock_screen_settings.dart';
import 'package:aironludi/features/settings/notification_settings_screen.dart';
import 'package:aironludi/features/settings/nutrition_settings_screen.dart';
import 'package:aironludi/features/settings/races_screen.dart';
import 'package:aironludi/features/settings/settings_screen.dart';
import 'package:aironludi/features/settings/sources_screen.dart';
import 'package:aironludi/features/social/social_views.dart';
import 'package:aironludi/features/subscription/paywall_screen.dart';
import 'package:aironludi/features/subscription/plus_views.dart';
import 'package:aironludi/features/today/today_dashboard_editor.dart';
import 'package:aironludi/features/today/today_screen.dart';
import 'package:aironludi/features/training/period_review_screen.dart';
import 'package:aironludi/features/training/training_screen.dart';
import 'package:aironludi/services/ai/ai_client.dart';
import 'package:aironludi/services/http/http_transport.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/services/routing/routing_providers.dart';
import 'package:aironludi/services/routing/worker_routing.dart';
import 'package:aironludi/services/store/subscription_service.dart';
import 'package:aironludi/services/trainer/ride_voice.dart';
import 'package:aironludi/ui/components.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import '../features/route_planner_screen_test.dart'
    show FakeDirections, FakeLocation, FakePois, FakeRouting, FakeSurface, FakeWeather;
import '../support/fake_heart_rate_transport.dart';
import '../support/fake_store.dart';
import '../support/fake_trainer_transport.dart';
import 'demo_data.dart';

const _enabled = bool.fromEnvironment('SCREENSHOTS');

/// Nur einzelne Screens (Kommagetrennt, Teil des Namens), z. B. `--dart-define=SHOTS=heute,training`.
const _only = String.fromEnvironment('SHOTS');

/// Alle Bilder auf Englisch (`--dart-define=ENGLISH=true`): nach `build/screenshots-en`, dazu `deutsch.md` mit den
/// Texten, die noch deutsch sind.
const _english = bool.fromEnvironment('ENGLISH');

/// Dazu Meilen, Pfund und amerikanische Schreibweise (`--dart-define=ENGLISH=true --dart-define=US=true`).
const _us = bool.fromEnvironment('US');

/// Store-Ausgabe (`--dart-define=EDITION=store`): nach `build/screenshots-store`, dazu `namen.md` mit allen Texten, in denen
/// ein Name der privaten App oder eine fremde Marke steht.
const _store = String.fromEnvironment('EDITION') == 'store';

/// Größe der großen Schrift in Prozent, z. B. `--dart-define=LARGE=200` (dann nach `build/screenshots-schrift`).
const _large = int.fromEnvironment('LARGE', defaultValue: 130);
const _folder = _store
    ? (_us
          ? 'build/screenshots-store-us'
          : _english
          ? 'build/screenshots-store-en'
          : 'build/screenshots-store')
    : _large != 130
    ? 'build/screenshots-schrift'
    : _english
    ? 'build/screenshots-en'
    : 'docs/roast/screenshots';

late FakeLocation _location;

List<Override> _released(MapServices services) => [
  releasedMapServicesProvider.overrideWith((ref) async => services),
  routingBackendProvider.overrideWithValue(FakeRouting()),
  routeSurfaceSourceProvider.overrideWithValue(FakeSurface()),
  routeDirectionsSourceProvider.overrideWithValue(FakeDirections()),
  routePoiSourceProvider.overrideWithValue(FakePois()),
  weatherSourceProvider.overrideWithValue(FakeWeather()),
  workerTilesProvider.overrideWith((ref) async => null),
  streetTilesProvider.overrideWith((ref) async => null),
];

PlannedRoute _demoRoute(String username) => PlannedRoute(
  id: 'demo',
  username: username,
  name: 'Runde am See',
  request: const RouteRequest(
    discipline: RouteDiscipline.run,
    shape: RouteShape.drawn,
    start: GeoPoint(52.52, 13.405),
    distanceMeters: 3300,
  ),
  variant: RouteVariant.balanced,
  points: const [GeoPoint(52.52, 13.405), GeoPoint(52.53, 13.41), GeoPoint(52.52, 13.42), GeoPoint(52.52, 13.405)],
  engine: '',
  createdAt: DateTime.utc(2026, 12, 22),
);

final class Device {
  const Device(this.name, this.size, this.ratio, this.platform);

  final String name;
  final Size size;
  final double ratio;
  final TargetPlatform platform;
}

/// Bilder für die Einträge in den Stores (`store/listing/render.sh`), in den dort verlangten Größen.
const _listing = bool.fromEnvironment('LISTING');

/// Dazu ein Tablet hoch und quer (`--dart-define=TABLET=true`), mit `EDITION=store` nach `build/screenshots-store`.
const _tablet = bool.fromEnvironment('TABLET');

const devices = [
  if (_tablet) ...[
    Device('tablet-hoch', Size(820, 1180), 1, TargetPlatform.iOS),
    Device('tablet-quer', Size(1180, 820), 1, TargetPlatform.iOS),
  ],
  if (_listing) ...[
    Device('store-iphone', Size(440, 956), 3, TargetPlatform.iOS),
    Device('store-ipad', Size(1032, 1376), 2, TargetPlatform.iOS),
    Device('store-android', Size(412, 824), 3, TargetPlatform.android),
  ],
  Device('iphone15', Size(393, 852), 3, TargetPlatform.iOS),
  Device('android-klein', Size(360, 640), 2, TargetPlatform.android),
];

enum Look { hell, dunkel, grossschrift }

final _shot = GlobalKey();

/// Schriften laden: Inter unter den Familiennamen, die Material und Cupertino anfragen; dazu die Symbolschriften.
Future<void> loadFonts() async {
  final weights = [
    for (final w in [400, 500, 600, 700]) File('test/screenshots/fonts/Inter-$w.ttf').readAsBytesSync(),
  ];
  for (final family in [
    'Roboto',
    'Inter',
    '.SF UI Text',
    '.SF UI Display',
    '.SF Pro Text',
    '.SF Pro Display',
    'CupertinoSystemText',
    'CupertinoSystemDisplay',
    'monospace',
    'FlutterTest',
    'Ahem',
  ]) {
    final loader = FontLoader(family);
    for (final bytes in weights) {
      loader.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    await loader.load();
  }
  final flutterRoot = Platform.environment['FLUTTER_ROOT'] ?? '';
  final materialIcons = File('$flutterRoot/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  if (materialIcons.existsSync()) {
    await (FontLoader(
      'MaterialIcons',
    )..addFont(Future.value(ByteData.sublistView(materialIcons.readAsBytesSync())))).load();
  }
  // Cupertino-Symbole aus dem Pub-Cache (Paket cupertino_icons).
  final config = File('.dart_tool/package_config.json');
  if (config.existsSync()) {
    final match = RegExp(r'"rootUri":\s*"([^"]*cupertino_icons[^"]*)"').firstMatch(config.readAsStringSync());
    if (match != null) {
      final root = Uri.parse('${match.group(1)!}/');
      final file = File.fromUri(root.resolve('assets/CupertinoIcons.ttf'));
      if (file.existsSync()) {
        await (FontLoader(
          'packages/cupertino_icons/CupertinoIcons',
        )..addFont(Future.value(ByteData.sublistView(file.readAsBytesSync())))).load();
      }
    }
  }
}

final _everythingReleased = jsonEncode({
  'maps': {
    'store': {for (final operation in MapOperation.values) operation.name: true},
  },
});

Future<(Widget, ProviderContainer)> demoApp({
  required bool onboarded,
  bool subscribed = false,
  List<Override> overrides = const [],
}) async {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockStreamHandler(
    const EventChannel('com.llfbandit.app_links/events'),
    MockStreamHandler.inline(onListen: (_, _) {}),
  );
  // Ordner für Kartenkacheln und Exporte (Routenplaner): ein temporärer Ordner statt des Plattformteils.
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
    const MethodChannel('plugins.flutter.io/path_provider'),
    (_) async => Directory.systemTemp.path,
  );
  SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
  final preferences = await SharedPreferencesWithCache.create(cacheOptions: const SharedPreferencesWithCacheOptions());
  final storage = await AppStorage.open(executor: NativeDatabase.memory(), secrets: InMemorySecretStore());
  final container = ProviderContainer(
    overrides: [
      preferencesProvider.overrideWithValue(preferences),
      appStorageProvider.overrideWithValue(storage),
      midnightTimerProvider.overrideWithValue(false),
      if (_store) ...[
        appStoreProvider.overrideWithValue(FakeStore()..active = subscribed),
        workerRoutingProvider.overrideWith(
          (ref) => WorkerRouting(
            AIClient(
              secrets: Secrets.memory({}),
              settings: ref.watch(settingsStoreProvider),
              transport: FakeHttpTransport((_) => HttpResponse(200, utf8.encode(_everythingReleased))),
            ),
            server: 'https://w.example',
          ),
        ),
      ],
      ...overrides,
    ],
  );
  container.read(languageProvider);
  if (onboarded) {
    await seedDemo(container);
    // Der Hinweis auf die ersten Trophäen stünde sonst auf jedem Bild von „Heute“.
    final trophies = container.read(trophyServiceProvider);
    await trophies.refresh();
    trophies.clearNews();
  }
  return (
    RepaintBoundary(
      key: _shot,
      child: UncontrolledProviderScope(container: container, child: const AIronLudiApp()),
    ),
    container,
  );
}

/// Ein Screen des Prüfstands: [open] führt von der Startansicht dorthin (Reiter wählen, Knopf tippen, Seite öffnen).
final class Shot {
  const Shot(this.name, this.open, {this.long = false, this.overrides, this.close, this.subscribed = false});

  final String name;
  final Future<void> Function(WidgetTester tester) open;

  /// Zusätzlich als Langbild (ganze Seite) für das iPhone hell.
  final bool long;

  final List<Override> Function()? overrides;
  final Future<void> Function(WidgetTester tester)? close;
  final bool subscribed;
}

/// Layoutfehler (Überlauf u. Ä.) je Bild; das Bild entsteht trotzdem, mit den gelb-schwarzen Streifen.
final layoutErrors = <String, Set<String>>{};
String _current = '';

void _collect(WidgetTester tester) {
  final error = tester.takeException();
  if (error == null) return;
  final text = error.toString().split('\n').where((line) => line.trim().isNotEmpty).take(2).join(' ');
  layoutErrors.putIfAbsent(_current, () => {}).add(text);
}

/// Abgeschnittene Texte (Auslassungspunkte, `maxLines` überschritten) je Bild – sichtbare Texte innerhalb des Bildschirms.
final truncated = <String, Set<String>>{};

void _collectTruncated(WidgetTester tester) {
  final screen = Offset.zero & tester.view.physicalSize / tester.view.devicePixelRatio;
  for (final element in find.byType(RichText).evaluate()) {
    final paragraph = element.renderObject;
    if (paragraph is! RenderParagraph || !paragraph.attached || !paragraph.hasSize) continue;
    if (!paragraph.didExceedMaxLines) continue;
    final rect = paragraph.localToGlobal(Offset.zero) & paragraph.size;
    if (!rect.overlaps(screen)) continue;
    final text = paragraph.text.toPlainText().replaceAll('\n', ' ').trim();
    if (text.isNotEmpty) truncated.putIfAbsent(_current, () => {}).add(text);
  }
}

/// Sichtbare deutsche Texte je Bild, wenn die App Englisch zeigt (Demo-Namen und Saisoninhalte bleiben deutsch).
final german = <String, Set<String>>{};
final _word = RegExp('[A-Za-zÄÖÜäöüß]{2,}');
Iterable<String> _words(String text) =>
    _word.allMatches(text.replaceAll(RegExp(r'\{\d+\}'), ' ')).map((match) => match[0]!.toLowerCase());

/// Wörter, die nur in den deutschen Texten vorkommen.
final _germanWords = englishCatalog.keys
    .expand(_words)
    .toSet()
    .difference(englishCatalog.values.expand(_words).toSet());

/// Texte der Store-Ausgabe mit Namen, die dort nichts zu suchen haben.
final names = <String, Set<String>>{};
final _names = RegExp(
  'IronLudi|IronQuads|Body Battery|Garmin|WHOOP|Zwift|Strava|Ironman|Challenge Almere|Claude|ChatGPT|Gemini|Apple|Google|'
  'TrainingPeaks|TSS|Hyrox|CrossFit|Edeka|Rewe|Lidl|Aldi|Maurten|Peloton|Fitbit|Polar|Oura|Coros|Suunto|Wahoo|Tacx|Komoot',
  caseSensitive: false,
);

void _collectGerman() {
  if (!_english && !_store) return;
  void add(String? text) {
    final line = text?.replaceAll('\n', ' ').trim() ?? '';
    if (line.isEmpty) return;
    if (_store && _names.hasMatch(line)) names.putIfAbsent(line, () => {}).add(_current.split('/').last);
    if (!_english) return;
    if (_words(line).any(_germanWords.contains) || RegExp('[äöüß]').hasMatch(line)) {
      german.putIfAbsent(line, () => {}).add(_current.split('/').last);
    }
  }

  for (final element in find.byType(RichText, skipOffstage: false).evaluate()) {
    add((element.widget as RichText).text.toPlainText());
  }
  for (final element in find.byType(Semantics, skipOffstage: false).evaluate()) {
    final properties = (element.widget as Semantics).properties;
    [properties.label, properties.value, properties.hint, properties.tooltip].forEach(add);
  }
}

Future<void> settle(WidgetTester tester, {int frames = 12}) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
    _collect(tester);
  }
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
  await tester.pump(const Duration(milliseconds: 400));
  _collect(tester);
}

Future<void> tab(WidgetTester tester, String label) async {
  await tester.tap(find.descendant(of: find.byType(LiquidTabBar), matching: find.text(tr(label))));
  await settle(tester);
}

/// Rollt [page] weiter, bis es [target] gibt (große Schrift: Listen bauen erst auf, was in die Nähe kommt).
Future<void> scrollTo(WidgetTester t, Finder page, Finder target) async {
  final list = find.descendant(of: page, matching: find.byType(Scrollable)).first;
  for (var i = 0; i < 30 && target.evaluate().isEmpty; i++) {
    await t.drag(list, const Offset(0, -200));
    await t.pump();
  }
  await Scrollable.ensureVisible(t.element(target.first), alignment: 0.3);
  await settle(t);
}

/// Seite im Navigationsstapel des Reiters öffnen, in dem [host] liegt.
Future<void> push(WidgetTester tester, Finder host, Widget page, {bool root = false}) async {
  final navigator = Navigator.of(tester.element(host.first), rootNavigator: root);
  // Absichtlich nicht abgewartet: Die Seite bleibt offen, bis der Prüfstand neu startet.
  // ignore: unawaited_futures
  navigator.push(MaterialPageRoute<void>(builder: (_) => page));
  await settle(tester);
}

/// Zeile mit [text] in die Sicht scrollen und antippen.
Future<void> tapText(WidgetTester tester, String text) async {
  final target = find.text(tr(text));
  if (target.evaluate().isEmpty) {
    final scrollables = find.byType(Scrollable);
    await tester.scrollUntilVisible(target, 250, scrollable: scrollables.last, maxScrolls: 40);
  }
  await tester.ensureVisible(target.last);
  await tester.pump();
  await tester.tap(target.last, warnIfMissed: false);
  await settle(tester);
}

/// Körpermaße über acht Wochen und zwei Supplemente, eins davon heute noch offen.
void _seedBody(WidgetTester tester) {
  final settings = ProviderScope.containerOf(tester.element(find.byType(LiquidTabBar))).read(coachSettingsProvider);
  final today = CalendarDay.today();
  var measures = const BodyMeasureLog();
  for (final (back, waist, arm) in const [
    (56, 88.0, 34.5),
    (42, 87.0, 34.5),
    (28, 86.5, 35.0),
    (14, 85.0, 35.5),
    (0, 84.5, 36.0),
  ]) {
    measures = measures
        .saving(BodyMeasure.waist, today.adding(-back), waist)
        .saving(BodyMeasure.upperArm, today.adding(-back), arm);
  }
  settings.bodyMeasures = measures;
  var log = const SupplementLog().saving(Supplement.suggestions[0].withDose('5 g')).saving(Supplement.suggestions[1]);
  for (var back = 1; back < 6; back++) {
    log = log.marking('creatine', today.adding(-back), taken: true);
  }
  settings.supplements = log.marking('vitaminD', today, taken: true);
}

/// Live-Einheit wie im Alltag: Training › Gym › „Freies Training“, dann Bankdrücken (die Demo hat keinen Gym-Plan).
Future<void> _startGym(WidgetTester tester) async {
  await tab(tester, 'Training');
  await tapText(tester, 'Gym');
  await tapText(tester, 'Freies Training');
  final container = ProviderScope.containerOf(tester.element(find.byType(LiquidTabBar)));
  container.read(gymControllerProvider).addExercise(ExerciseLibrary.byID['bankdruecken']!);
  await settle(tester);
}

Future<void> _openLibrary(WidgetTester tester) async {
  await tab(tester, 'Training');
  await tapText(tester, 'Gym');
  await tapText(tester, 'Übungen');
  // Vorschaubilder entstehen außerhalb der Testzeit.
  for (var i = 0; i < 40; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump(const Duration(milliseconds: 16));
  }
}

/// Frühere Einheiten mit Bankdrücken, damit „Zuletzt“, Bestwerte und Diagramme gefüllt sind (nicht gespeichert).
void _benchHistory(WidgetTester tester) {
  final container = ProviderScope.containerOf(tester.element(find.byType(LiquidTabBar)));
  final today = DateTime.now();
  container.read(gymControllerProvider).sessions = [
    for (final (days, weight, reps) in const [(24, 72.5, 9), (17, 75.0, 8), (10, 77.5, 8), (3, 80.0, 8)])
      GymSession(
        workoutKey: null,
        title: 'Push',
        start: today.subtract(Duration(days: days)),
        exercises: [
          LoggedExercise(
            exerciseID: 'bankdruecken',
            name: 'Bankdrücken',
            group: MuscleGroup.chest,
            sets: [
              for (var set = 0; set < 3; set++) LoggedSet(reps: reps - set, weightKg: set == 2 ? weight - 2.5 : weight),
            ],
          ),
        ],
      ),
  ];
}

Future<void> _toTop(WidgetTester tester) async {
  await tester.drag(find.byType(Scrollable).first, const Offset(0, 2000));
  await settle(tester);
}

Future<void> _todayWithoutWatch(WidgetTester tester) async {
  final container = ProviderScope.containerOf(tester.element(find.byType(LiquidTabBar)));
  final metrics = container.read(metricsRepositoryProvider);
  await tester.runAsync(() async {
    for (final day in await metrics.all()) {
      await metrics.replace(DailyMetrics(day.day));
    }
  });
  await settle(tester);
}

List<Override> _fakeBluetooth() => [
  trainerTransportProvider.overrideWithValue(FakeTrainerTransport()..services['T1'] = {Ftms.service}),
  heartRateTransportProvider.overrideWithValue(FakeHeartRateTransport()),
];

Future<void> _pairTrainer(WidgetTester tester) async {
  final container = ProviderScope.containerOf(tester.element(find.byType(LiquidTabBar)));
  await tester.runAsync(
    () => container
        .read(settingsStoreProvider)
        .setJson(SettingsKeys.trainerDevice, const PairedTrainerDevice(id: 'T1', name: 'D100').toJson()),
  );
}

final shots = <Shot>[
  Shot('01-heute', (t) async {
    if (_listing) await listingDay(t);
  }, long: true),
  Shot('01-heute-ohne-uhr', _todayWithoutWatch, long: true),
  Shot('01-heute-ohne-uhr-angabe', (t) async {
    await _todayWithoutWatch(t);
    await tapText(t, 'Müde');
    await tapText(t, 'Speichern');
    await _toTop(t);
  }, long: true),
  Shot('01-heute-ohne-uhr-ausgeblendet', (t) async {
    await _todayWithoutWatch(t);
    await tapText(t, 'Heute ausblenden');
    await _toTop(t);
  }),
  Shot('01-heute-ohne-uhr-bericht', (t) async {
    await _todayWithoutWatch(t);
    await tapText(t, 'Müde');
    await tapText(t, 'Speichern');
    await push(t, find.byType(LiquidTabBar), const MorningReportScreen());
  }, long: true),
  Shot('01-heute-ohne-uhr-gesundheit', (t) async {
    await _todayWithoutWatch(t);
    await tapText(t, 'Müde');
    await tapText(t, 'Speichern');
    await push(t, find.byType(LiquidTabBar), const HealthScreen());
  }),
  Shot('01-heute-ohne-uhr-aendern', (t) async {
    await _todayWithoutWatch(t);
    await tapText(t, 'Speichern');
    await _toTop(t);
    await tapText(t, 'Ändern');
  }),
  Shot('02-verlauf', (t) => tab(t, 'Verlauf'), long: true),
  Shot('03-plan', (t) => tab(t, 'Training'), long: true),
  Shot('04-ernaehrung', (t) => tab(t, 'Ernährung'), long: true),
  Shot('05-ich', (t) => tab(t, 'Ich'), long: true),
  // Sportliche Designs: Kopfbild zur Einheit des Tages.
  Shot('07-heute-athletisch', (t) => design(t, AppDesign.athletic)),
  Shot('08-heute-ausdauer', (t) => design(t, AppDesign.endurance)),
  Shot('09-training-athletisch', (t) async {
    await design(t, AppDesign.athletic);
    await tab(t, 'Training');
  }),
  Shot('06-auswertungen', (t) async {
    await tab(t, 'Verlauf');
    await t.tap(find.byTooltip(tr('Auswertungen')));
    await settle(t);
  }, long: true),
  // Heute
  Shot('10-ki-empfehlungen', (t) => push(t, find.byType(TodayScreen), const AIScreen()), long: true),
  Shot('11-heute-anpassen', (t) => push(t, find.byType(TodayScreen), const TodayDashboardEditor())),
  Shot('12-einstellungen', (t) => push(t, find.byType(TodayScreen), const SettingsScreen(), root: true), long: true),
  Shot(
    '17-einst-mitteilungen',
    (t) => push(t, find.byType(TodayScreen), const NotificationSettingsScreen(), root: true),
    long: true,
  ),
  Shot('13-einst-datenquellen', (t) => push(t, find.byType(TodayScreen), const DataSourcesScreen(), root: true)),
  Shot('14-einst-ernaehrung', (t) => push(t, find.byType(TodayScreen), const NutritionSettingsScreen(), root: true)),
  Shot('15-einst-sicherung', (t) => push(t, find.byType(TodayScreen), const BackupScreen(), root: true)),
  Shot(
    '16-einst-sperrbildschirm',
    (t) => push(t, find.byType(TodayScreen), const LockScreenSettingsScreen(), root: true),
  ),
  // Aktivitäten
  Shot('20-freunde', (t) async {
    await tab(t, 'Verlauf');
    await push(t, find.byType(ActivitiesScreen), const FriendsScreen());
  }),
  Shot('21-spiel', (t) async {
    await tab(t, 'Verlauf');
    await push(t, find.byType(ActivitiesScreen), const GameScreen());
  }),
  Shot('22-trophaeen', (t) async {
    await tab(t, 'Ich');
    await push(t, find.byType(MeShortcutsSection), const TrophyScreen(), root: true);
  }, long: true),
  Shot('25-trophaee-heute', (t) async {
    await tab(t, 'Heute');
    final container = ProviderScope.containerOf(t.element(find.byType(LiquidTabBar)));
    await t.runAsync(
      () => container.read(settingsStoreProvider).setJson(SettingsKeys.trophyNews, {
        'ids': ['run.longest.21', 'run.longest.10'],
        'first': false,
      }),
    );
    container.invalidate(trophyServiceProvider);
  }),
  Shot('23-trophaeen-laufen', (t) async {
    await tab(t, 'Ich');
    await push(t, find.byType(MeShortcutsSection), const TrophyScreen(), root: true);
    await push(t, find.byType(TrophyScreen), const TrophyAreaScreen(area: TrophyArea.running), root: true);
  }, long: true),
  Shot('24-trophaeen-freund', (t) async {
    await tab(t, 'Ich');
    final container = ProviderScope.containerOf(t.element(find.byType(LiquidTabBar)));
    container.read(trophyServiceProvider).people = [
      TrophyPerson(
        username: 'lena',
        displayName: 'Lena',
        me: false,
        collection: TrophyCollection({
          for (final (index, trophy) in TrophyCatalog.all.indexed)
            if (index % 3 != 2) trophy.id: CalendarDay.today().adding(-index),
        }),
      ),
    ];
    await push(
      t,
      find.byType(MeShortcutsSection),
      const PersonScreen(username: 'lena', displayName: 'Lena'),
      root: true,
    );
  }, long: true),
  // Training
  for (final (name, row) in const [
    ('30-plan-woche', 'Woche'),
    ('31-ausdauerplan', 'Ausdauerplan'),
    ('32-gym', 'Gym'),
    ('33-gesundheit', 'Gesundheit'),
    ('34-erholung', 'Erholung'),
    ('35-herzfrequenz', 'Herzfrequenz'),
    ('36-trends', 'Trends'),
    ('37-schlaf-coach', 'Schlaf-Coach'),
    ('38-fitness-form', 'Fitness & Form'),
    ('39-wochenbericht', 'Wochenbericht'),
    ('40-routen', 'Routen'),
  ])
    Shot(name, (t) async {
      const planRows = {'Woche', 'Ausdauerplan', 'Gym', 'Routen'};
      if (planRows.contains(row)) {
        await tab(t, 'Training');
      } else {
        await tab(t, 'Verlauf');
        await t.tap(find.byTooltip(tr('Auswertungen')));
        await settle(t);
      }
      await tapText(t, row);
    }, long: name == '31-ausdauerplan' || name == '32-gym'),
  Shot('41-body-battery', (t) async {
    await tab(t, 'Training');
    await push(t, find.byType(TrainingScreen), const BodyBatteryScreen());
  }),
  Shot('42-morning-report', (t) async {
    await tab(t, 'Training');
    await push(t, find.byType(TrainingScreen), const MorningReportScreen());
  }),
  Shot('43-mobility', (t) async {
    await tab(t, 'Training');
    await push(t, find.byType(TrainingScreen), const MobilityScreen());
    // Erste Übung aufklappen: 3D-Animation.
    await scrollTo(t, find.byType(MobilityScreen), find.byType(ExpansionTile));
    final tile = find.byType(ExpansionTile).first;
    await Scrollable.ensureVisible(t.element(tile), alignment: 0.15);
    await settle(t);
    await t.tap(find.descendant(of: tile, matching: find.byType(ListTile)).first);
    await settle(t);
  }),
  Shot('44-routenplaner', (t) async {
    await tab(t, 'Training');
    await push(t, find.byType(TrainingScreen), const RoutePlannerScreen());
  }),
  for (final (suffix, released) in [('mit-planer', MapServices.all), ('ohne-planer', MapServices.none)]) ...[
    Shot('44-routen-$suffix', (t) async {
      await tab(t, 'Training');
      await push(t, find.byType(TrainingScreen), const RoutesScreen());
    }, overrides: () => _released(released)),
    Shot('44-zeichnen-$suffix', (t) async {
      await tab(t, 'Training');
      await push(t, find.byType(TrainingScreen), const RouteDrawScreen(start: GeoPoint(52.52, 13.405)));
      await t.tapAt(t.getCenter(find.byType(FlutterMap)) + const Offset(40, -30));
      await settle(t);
    }, overrides: () => _released(released)),
    Shot(
      '44-route-$suffix',
      (t) async {
        await tab(t, 'Training');
        final store = ProviderScope.containerOf(t.element(find.byType(TrainingScreen))).read(routeStoreProvider);
        final route = _demoRoute(store.username);
        await t.runAsync(() async {
          unawaited(store.save(route));
          await Future<void>.delayed(const Duration(milliseconds: 100));
        });
        await push(t, find.byType(TrainingScreen), RouteDetailScreen(routeID: route.id));
      },
      long: true,
      overrides: () => _released(released),
    ),
    Shot('44-sportart-$suffix', (t) async {
      await tab(t, 'Training');
      await push(t, find.byType(TrainingScreen), const RouteDrawScreen(start: GeoPoint(52.52, 13.405)));
      await t.tap(find.byTooltip(tr(released.route || !_store ? 'Sportart und Umgebung' : 'Sportart')));
      await settle(t);
    }, overrides: () => _released(released)),
  ],
  Shot('44-gewaehlter-punkt', (t) async {
    await tab(t, 'Training');
    await push(t, find.byType(TrainingScreen), const RouteDrawScreen(start: GeoPoint(52.52, 13.405)));
    for (var tap = 0; tap < 2; tap++) {
      await t.tapAt(t.getCenter(find.byType(FlutterMap)) + const Offset(40, -30));
      await settle(t);
    }
  }, overrides: () => _released(MapServices.all)),
  Shot(
    '44-folgen',
    (t) async {
      await tab(t, 'Training');
      await push(t, find.byType(TrainingScreen), FollowRouteScreen(route: _demoRoute('demo')));
      _location.positions.add(const GeoPoint(52.52, 13.405));
      await settle(t);
    },
    overrides: () => [
      ..._released(MapServices.all),
      locationSourceProvider.overrideWithValue(_location = FakeLocation()),
      rideVoiceProvider.overrideWithValue(FakeRideVoice()),
      screenAwakeProvider.overrideWithValue((_) async {}),
    ],
  ),
  Shot('44-karte-vollbild', (t) async {
    await tab(t, 'Training');
    final route = _demoRoute('demo');
    await push(
      t,
      find.byType(TrainingScreen),
      FullscreenRouteMap(start: route.points.first, routes: [route], title: route.name),
    );
  }, overrides: () => _released(MapServices.all)),
  Shot(
    '45-fahrt-vollbild',
    (t) async {
      final container = ProviderScope.containerOf(t.element(find.byType(LiquidTabBar)));
      if (_store) await t.runAsync(() => container.read(subscriptionProvider).restore());
      await _pairTrainer(t);
      await tab(t, 'Training');
      await push(t, find.byType(TrainingScreen), const IndoorScreen());
      container.read(indoorRideProvider)
        ..setAutoPause(false)
        ..start(
          kind: RideKind.route,
          route: IndoorRoute.fromPoints(const [
            GeoPoint(50, 8),
            GeoPoint(50.01, 8),
            GeoPoint(50.02, 8),
          ], title: 'Hausrunde'),
        );
      await settle(t, frames: 20);
      await push(t, find.byType(IndoorScreen), const IndoorMapFullscreen());
    },
    subscribed: true,
    close: (t) async {
      ProviderScope.containerOf(t.element(find.byType(LiquidTabBar))).read(indoorRideProvider).finish();
      await settle(t);
    },
    overrides: () => [
      ..._fakeBluetooth(),
      ..._released(MapServices.all),
      rideVoiceProvider.overrideWithValue(FakeRideVoice()),
      screenAwakeProvider.overrideWithValue((_) async {}),
    ],
  ),
  Shot(
    '45-aironquads',
    (t) async {
      await _pairTrainer(t);
      await tab(t, 'Training');
      await push(t, find.byType(TrainingScreen), const IndoorScreen());
    },
    long: true,
    overrides: () => [
      ..._fakeBluetooth(),
      indoorPlanOptionsProvider.overrideWithValue([
        IndoorPlanOption(title: 'Sweet Spot 3 × 12 min', caption: '${tr('Heute')} · 60 min'),
      ]),
    ],
  ),
  Shot(
    '46-aironquads-einstellungen',
    (t) async {
      await _pairTrainer(t);
      await tab(t, 'Training');
      await push(t, find.byType(TrainingScreen), const IndoorScreen());
      await push(t, find.byType(IndoorScreen), const IndoorSettingsScreen());
    },
    long: true,
    overrides: _fakeBluetooth,
  ),
  Shot(
    '47-aironquads-geraete',
    (t) async {
      await _pairTrainer(t);
      await tab(t, 'Training');
      await push(t, find.byType(TrainingScreen), const TrainerDevicesScreen());
    },
    long: true,
    overrides: _fakeBluetooth,
  ),
  Shot(
    '48-pulssender',
    (t) async {
      final container = ProviderScope.containerOf(t.element(find.byType(LiquidTabBar)));
      await t.runAsync(
        () => container
            .read(settingsStoreProvider)
            .setJson(
              SettingsKeys.heartRateSensor,
              const PairedHeartRateSensor(id: 'P1', name: 'Forerunner 265').toJson(),
            ),
      );
      await tab(t, 'Training');
      await push(t, find.byType(TrainingScreen), const HeartRateSensorScreen());
      await t.pump(const Duration(seconds: 10));
      await settle(t);
    },
    long: true,
    overrides: _fakeBluetooth,
  ),
  // Ernährung
  for (final (name, row) in const [
    ('50-ernaehrung-woche', 'Woche und Auswertung'),
    ('51-fuel-planner', 'Verpflegung'),
    ('52-gewicht', 'Gewichtsverlauf'),
    ('53-rezeptideen', 'Rezeptideen für die Woche'),
    ('54-eigene-rezepte', 'Eigene Rezepte und Meal-Prep'),
  ])
    Shot(name, (t) async {
      await tab(t, 'Ernährung');
      await tapText(t, row);
    }, long: name == '51-fuel-planner'),
  Shot('55-erfassen', (t) async {
    await tab(t, 'Ernährung');
    await t.tap(find.byTooltip(tr('Erfassen')).first);
    await settle(t);
  }),
  Shot('56-ernaehrung-uebersicht', (t) async {
    await tab(t, 'Ernährung');
    await push(t, find.byType(NutritionScreen), const NutritionSettingsScreen());
  }),
  // Ernährungsziel über die Fahne in der Kopfzeile (Rückmeldung vom 06.12.2026).
  Shot('57-ernaehrungsziel', (t) async {
    await tab(t, 'Ernährung');
    await t.tap(find.byTooltip(tr('Ernährungsziel anpassen')).first);
    await settle(t);
    await settle(t);
  }, long: true),
  // Zieldatum zu knapp: Hinweis mit realistischem Zeitraum.
  Shot('58-ernaehrungsziel-zieldatum', (t) async {
    await tab(t, 'Ernährung');
    await t.tap(find.byTooltip(tr('Ernährungsziel anpassen')).first);
    await settle(t);
    final list = find.descendant(of: find.byType(NutritionGoalScreen), matching: find.byType(Scrollable)).first;
    Future<void> tapIn(Finder target) async {
      await t.scrollUntilVisible(target, 150, scrollable: list, maxScrolls: 40);
      // Mittig statt an die Oberkante: dort läge das Ziel unter der durchscheinenden Kopfzeile.
      await Scrollable.ensureVisible(t.element(target), alignment: 0.5);
      await t.pump();
      await t.tap(target, warnIfMissed: false);
      await settle(t);
    }

    await tapIn(find.text(tr('Abnehmen')));
    final field = find.widgetWithText(TextField, tr('optional'));
    await t.scrollUntilVisible(field, 150, scrollable: list, maxScrolls: 40);
    await t.enterText(field, '66');
    await tapIn(find.text(tr('Zieldatum')));
    await tapIn(find.text(tr('8 Wochen')));
    // Zurück zum Anfang des Abschnitts.
    await t.drag(list, const Offset(0, 3000));
    await settle(t);
  }, long: true),
  // Gym: Live-Einheit (Verbesserungen Punkt 8) – Satz, Pause, Abschluss.
  Shot('60-gym-live', _startGym),
  Shot('61-gym-pause', (t) async {
    await _startGym(t);
    await t.tap(find.text(tr('Satz erledigt')));
    await settle(t);
  }),
  Shot('62-gym-abschluss', (t) async {
    await _startGym(t);
    for (var set = 0; set < 2; set++) {
      await t.tap(find.text(tr('Satz erledigt')));
      await settle(t);
      await tapText(t, 'Weiter');
    }
    await tapText(t, 'Beenden');
    await tapText(t, 'Nur abgehakte speichern');
  }, long: true),
  // Übungsbibliothek mit Vorschaubildern und 3D-Animation.
  Shot('63-gym-uebungen', _openLibrary),
  Shot('64-gym-uebung', (t) async {
    await _openLibrary(t);
    await t.tap(find.text(tr('Bankdrücken')).first);
    await settle(t);
  }, long: true),
  // Gym-Überarbeitung vom 23.12.2026: Liste mit „Zuletzt“, Übungsauswahl, eigener Verlauf einer Übung.
  Shot('65-gym-liste', (t) async {
    await _startGym(t);
    _benchHistory(t);
    final gym = ProviderScope.containerOf(t.element(find.byType(LiquidTabBar))).read(gymControllerProvider);
    gym
      ..setWeight(82.5, set: 0, of: gym.active!.exercises.first.id)
      ..copyToFollowing(set: 0, of: gym.active!.exercises.first.id)
      ..addExercise(ExerciseLibrary.byID['klimmzug']!)
      ..addExercise(ExerciseLibrary.byID['plank']!);
    await settle(t);
    await tapText(t, 'Liste');
    await t.tap(find.byTooltip(tr('Satz abhaken')).first);
    await settle(t);
  }),
  Shot('66-gym-auswahl', (t) async {
    await _startGym(t);
    await t.tap(find.byTooltip(tr('Mehr')));
    await settle(t);
    await tapText(t, 'Übungen hinzufügen');
    await t.enterText(find.widgetWithText(TextField, tr('Übung suchen')), 'bench press');
    await settle(t);
    await t.tap(find.text(tr('Kurzhantel-Bankdrücken')).first, warnIfMissed: false);
    await settle(t);
  }),
  Shot('67-gym-uebung-verlauf', (t) async {
    await _openLibrary(t);
    _benchHistory(t);
    await t.tap(find.text(tr('Bankdrücken')).first);
    await settle(t);
    await t.tap(find.descendant(of: find.byType(SegmentedButton<bool>), matching: find.text(tr('Verlauf'))));
    await settle(t);
  }, long: true),
  Shot('80-aktivitaet', (t) async {
    await tab(t, 'Verlauf');
    final entry = find.text(tr(_store ? 'Grundlage drinnen' : 'Zwift Grundlage'));
    await scrollTo(t, find.byType(ActivitiesScreen), entry);
    await t.tap(entry.first);
    await settle(t);
  }, long: true),
  for (final (name, page) in [
    ('81-aufzeichnen', () => const RecordScreen()),
    ('82-trainingsplan-gym', null),
    ('83-gym-auswertung', () => const GymAnalysisScreen()),
    ('84-gym-verlauf', () => const GymHistoryScreen()),
    ('85-ausdauerplan-neu', () => const EndurancePlanSetupScreen()),
    ('86-gewohnheiten', () => const HabitsScreen()),
    ('87-schuhe-raeder', () => const GearScreen()),
    ('88-rueckblick', () => const PeriodReviewScreen()),
    ('89-wettkampf', () => const RaceEditScreen()),
    ('90-workouts', () => const WorkoutLibraryScreen()),
    ('91-hrv-messung', () => const HrvMeasurementScreen()),
    ('92-einst-gym', () => const GymSettingsScreen()),
    ('93-einst-laufen', () => const EnduranceSettingsScreen(sport: TrainingSport.run)),
    ('94-konto', () => const AccountAuthScreen(initialMode: AccountAuthMode.register)),
  ])
    Shot(name, (t) async {
      await tab(t, 'Training');
      // Die Auswertung bekommt ihre Einheiten vom Gym-Bereich.
      if (name.startsWith('83')) await push(t, find.byType(TrainingScreen), const GymScreen());
      await push(
        t,
        find.byType(name.startsWith('83') ? GymScreen : TrainingScreen),
        page?.call() ??
            GymPlanScreen(
              gym: ProviderScope.containerOf(t.element(find.byType(LiquidTabBar))).read(gymControllerProvider),
            ),
      );
    }, long: true),
  for (final (name, page) in [
    ('96-koerpermasse', () => const BodyMeasuresScreen()),
    ('97-koerpermass-taille', () => const BodyMeasureScreen(measure: BodyMeasure.waist)),
    ('98-supplemente', () => const SupplementsScreen()),
    ('99-atemuebung', () => const BreathingScreen()),
    ('99-atemuebung-laeuft', () => const BreathingScreen()),
    ('99-heute-supplemente', null),
  ])
    Shot(name, (t) async {
      _seedBody(t);
      if (page == null) return scrollTo(t, find.byType(TodayScreen), find.byType(SupplementsTodaySection));
      await push(t, find.byType(TodayScreen), page(), root: true);
      if (!name.endsWith('laeuft')) return;
      await scrollTo(t, find.byType(BreathingScreen), find.byKey(const ValueKey('atem:starten')));
      await t.tap(find.byKey(const ValueKey('atem:starten')));
      await t.pump();
      await t.pump(const Duration(seconds: 3));
    }, long: name.startsWith('98')),
  Shot('95-statistik-betreiber', (t) async {
    await tab(t, 'Ich');
    await push(
      t,
      find.byType(MeShortcutsSection),
      UsageStatisticsScreen(
        load: () async => [
          for (final (month, people) in [('2027-03', 1240), ('2027-02', 860)])
            UsageMonth(
              month: month,
              participants: people,
              answers: {
                for (final MapEntry(:key, :value) in UsageStatistics.catalog.entries)
                  key: {for (final (index, answer) in value.indexed) answer: people ~/ (index + 2)},
              },
            ),
        ],
      ),
      root: true,
    );
  }),
  Shot('70-chat', (t) => push(t, find.byType(TodayScreen), const ChatScreen(snapshot: null), root: true)),
  Shot('70-chat-fehler', (t) async {
    await push(t, find.byType(TodayScreen), const ChatScreen(snapshot: null), root: true);
    await t.tap(find.text(ChatScreen.suggestions.first));
    await settle(t);
  }),
  Shot('71-rechtliches', (t) => push(t, find.byType(TodayScreen), const LegalScreen(), root: true), long: true),
  if (_store) ...[
    Shot('71-quellen', (t) => push(t, find.byType(TodayScreen), const SourcesScreen(), root: true)),
    Shot(
      '71-quellen-thema',
      (t) => push(t, find.byType(TodayScreen), SourceTopicScreen(topic: SourceTopics.all.last), root: true),
    ),
    Shot('72-kaufen', (t) => push(t, find.byType(TodayScreen), const PaywallScreen(), root: true), long: true),
    Shot('73-abo', (t) => push(t, find.byType(TodayScreen), const SubscriptionScreen(), root: true)),
  ],
];

Future<void> listingDay(WidgetTester tester) async {
  final container = ProviderScope.containerOf(tester.element(find.byType(LiquidTabBar)));
  await tester.runAsync(() => seedListingDay(container));
  await settle(tester, frames: 20);
}

/// Design wählen (wie unter Ich › Allgemein).
Future<void> design(WidgetTester tester, AppDesign design) async {
  final container = ProviderScope.containerOf(tester.element(find.byType(LiquidTabBar)));
  await tester.runAsync(() => container.read(appDesignProvider.notifier).select(design));
  await settle(tester, frames: 20);
  // Fotos des Kopfbilds außerhalb der Testzeit dekodieren, sonst bleibt die Fläche im Bild leer.
  final context = tester.element(find.byType(LiquidTabBar));
  await tester.runAsync(() async {
    for (final hero in TrainingHero.values) {
      await precacheImage(AssetImage('assets/hero/${hero.name}.jpg'), context);
    }
  });
  await settle(tester);
}

String _path(Device device, Look look, String name) => '../../$_folder/${device.name}/${look.name}/$name.png';

/// Jeder Schritt der Einrichtung; im Store vorher die Einwilligung. Gewählt wird, was „Weiter“ freigibt.
Future<void> _setupSteps(WidgetTester tester, Device device, Look look) async {
  final next = find.text(tr('Weiter'));
  Future<void> shot(String name) async {
    await settle(tester, frames: 12);
    _current = '${device.name}/${look.name}/$name';
    _collectTruncated(tester);
    _collectGerman();
    await expectLater(find.byKey(_shot), matchesGoldenFile(_path(device, look, name)));
  }

  if (find.text(tr('Los geht’s')).evaluate().isNotEmpty) {
    await tester.tap(find.text(tr('Los geht’s')));
    await shot('00-einrichtung-einwilligung');
    for (final title in [
      tr('Ich willige ein, dass die App meine Gesundheitsdaten verarbeitet.'),
      tr('Ich bin mindestens 18 Jahre alt.'),
      tr('Ich stimme den Nutzungsbedingungen zu.'),
    ]) {
      await tester.scrollUntilVisible(find.text(title), 200, scrollable: find.byType(Scrollable).first);
      await tester.ensureVisible(find.text(title));
      await tester.pump();
      await tester.tap(find.text(title));
      await tester.pump();
    }
    await tester.tap(next);
  }
  await settle(tester, frames: 12);
  if (find.byType(NoticesScreen).evaluate().isNotEmpty) {
    await shot('00-einrichtung-hinweise');
    while (find.text(tr('Weiterlesen')).evaluate().isNotEmpty) {
      await tester.tap(find.text(tr('Weiterlesen')));
      await settle(tester, frames: 12);
    }
    await tester.tap(find.text(tr('Gelesen und verstanden')));
  }
  for (final step in OnboardingStep.values) {
    await settle(tester, frames: 12);
    if (find.text(step.title).evaluate().isEmpty) continue;
    if (step == OnboardingStep.sports) await tester.tap(find.byType(SelectionCard).at(1));
    if (step == OnboardingStep.body) {
      for (final (index, text) in const [(0, '75'), (1, '180'), (2, '35')]) {
        await tester.enterText(find.byType(TextField).at(index), text);
      }
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.ensureVisible(find.text(tr('Männlich')));
      await tester.tap(find.text(tr('Männlich')));
    }
    if (step == OnboardingStep.schedule) {
      for (final day in const [Weekday.monday, Weekday.wednesday, Weekday.saturday]) {
        await tester.tap(find.text(day.short).first);
      }
    }
    await shot('00-einrichtung-${step.index + 1}-${step.name}');
    if (step == OnboardingStep.summary) return;
    await tester.tap(next);
  }
}

void main() {
  setUpAll(() async {
    if (_enabled) await loadFonts();
  });

  final failures = <String>[];
  tearDownAll(() {
    if (_enabled && _english) {
      File('$_folder/deutsch.md')
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(
          [
            for (final entry in (german.entries.toList()..sort((a, b) => a.key.compareTo(b.key))))
              '- ${entry.key} (${entry.value.take(3).join(', ')})\n',
          ].join(),
        );
    }
    if (_enabled && _store) {
      File('$_folder/namen.md')
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(
          [
            for (final entry in (names.entries.toList()..sort((a, b) => a.key.compareTo(b.key))))
              '- ${entry.key} (${entry.value.take(3).join(', ')})\n',
          ].join(),
        );
    }
    if (_enabled && _only.isEmpty) {
      final lines = [
        '# Layoutfehler im Prüfstand',
        '',
        'Vom Prüfstand erzeugt (`test/screenshots`). Je Bild die erste Meldung des Frameworks.',
        '',
        for (final entry in (layoutErrors.entries.toList()..sort((a, b) => a.key.compareTo(b.key))))
          '- `${entry.key}`: ${entry.value.join('; ')}',
      ];
      File('$_folder/layoutfehler.md').writeAsStringSync('${lines.join('\n')}\n');
      final cut = [
        '# Abgeschnittene Texte im Prüfstand',
        '',
        'Vom Prüfstand erzeugt (`test/screenshots`): sichtbare Texte, die mit Auslassungspunkten oder nach `maxLines` '
            'enden. Bei langen Namen in Listen gewollt; bei Beschriftungen, Werten und Knöpfen ein Fehler.',
        '',
        for (final entry in (truncated.entries.toList()..sort((a, b) => a.key.compareTo(b.key))))
          '- `${entry.key}`: ${entry.value.map((text) => '„$text“').join(', ')}',
      ];
      File('$_folder/abgeschnitten.md').writeAsStringSync('${cut.join('\n')}\n');
    }
    if (failures.isNotEmpty) {
      // ignore: avoid_print
      print('Nicht erzeugt:\n${failures.join('\n')}');
    }
  });

  for (final device in devices) {
    for (final look in Look.values) {
      for (final shot in shots) {
        if (_only.isNotEmpty && !_only.split(',').any(shot.name.contains)) continue;
        final heights = [device.size.height, if (shot.long && device.name == 'iphone15' && look == Look.hell) 2600.0];
        for (final height in heights) {
          final suffix = height == device.size.height ? '' : '-lang';
          testWidgets('${device.name} ${look.name} ${shot.name}$suffix', skip: !_enabled, (tester) async {
            _current = '${device.name}/${look.name}/${shot.name}$suffix';
            debugDefaultTargetPlatformOverride = device.platform;
            // Tests zeichnen Schatten sonst als harte Kanten.
            debugDisableShadows = false;
            tester.view.physicalSize = Size(device.size.width, height) * device.ratio;
            tester.view.devicePixelRatio = device.ratio;
            tester.platformDispatcher.localeTestValue = const Locale(_english ? 'en' : 'de', _us ? 'US' : null);
            readsDeviceCountry = _us;
            tester.platformDispatcher.platformBrightnessTestValue = look == Look.dunkel
                ? Brightness.dark
                : Brightness.light;
            tester.platformDispatcher.textScaleFactorTestValue = look == Look.grossschrift ? _large / 100 : 1.0;
            try {
              final (widget, _) = (await tester.runAsync(
                () => demoApp(
                  onboarded: true,
                  subscribed: shot.subscribed,
                  overrides: shot.overrides?.call() ?? const [],
                ),
              ))!;
              await tester.pumpWidget(widget);
              await settle(tester, frames: 20);
              await shot.open(tester);
              await settle(tester);
              _collectTruncated(tester);
              _collectGerman();
              await expectLater(find.byKey(_shot), matchesGoldenFile(_path(device, look, '${shot.name}$suffix')));
              await shot.close?.call(tester);
            } on Object catch (error) {
              failures.add('${device.name}/${look.name}/${shot.name}$suffix: $error');
              rethrow;
            } finally {
              debugDefaultTargetPlatformOverride = null;
              debugDisableShadows = true;
              tester.view.reset();
              tester.platformDispatcher.clearAllTestValues();
            }
          });
        }
      }
      testWidgets(
        '${device.name} ${look.name} 00-einrichtung',
        skip: !_enabled || (_only.isNotEmpty && !_only.contains('einrichtung')),
        (tester) async {
          _current = '${device.name}/${look.name}/00-einrichtung';
          debugDefaultTargetPlatformOverride = device.platform;
          // Tests zeichnen Schatten sonst als harte Kanten.
          debugDisableShadows = false;
          tester.view.physicalSize = device.size * device.ratio;
          tester.view.devicePixelRatio = device.ratio;
          tester.platformDispatcher.localeTestValue = const Locale(_english ? 'en' : 'de', _us ? 'US' : null);
          readsDeviceCountry = _us;
          tester.platformDispatcher.platformBrightnessTestValue = look == Look.dunkel
              ? Brightness.dark
              : Brightness.light;
          tester.platformDispatcher.textScaleFactorTestValue = look == Look.grossschrift ? _large / 100 : 1.0;
          try {
            final (widget, _) = (await tester.runAsync(() => demoApp(onboarded: false)))!;
            await tester.pumpWidget(widget);
            await settle(tester, frames: 20);
            _collectTruncated(tester);
            _collectGerman();
            await expectLater(find.byKey(_shot), matchesGoldenFile(_path(device, look, '00-einrichtung')));
            await _setupSteps(tester, device, look);
          } finally {
            debugDefaultTargetPlatformOverride = null;
            debugDisableShadows = true;
            tester.view.reset();
            tester.platformDispatcher.clearAllTestValues();
          }
        },
      );
    }
  }
}
