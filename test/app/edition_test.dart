// Store-Ausgabe (`--dart-define=EDITION=store`): Dienste und Screens ohne die Funktionen, die nur privat erlaubt sind.
// Jeder Test zeigt dieselbe Stelle auch in der privaten App, damit dort nichts verloren geht.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:aironludi/app/bootstrap.dart';
import 'package:aironludi/app/edition.dart';
import 'package:aironludi/data/secure/secret_store.dart';
import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/endurance/endurance_screens.dart';
import 'package:aironludi/features/evidence/evidence_views.dart';
import 'package:aironludi/features/indoor/indoor_routes_screen.dart';
import 'package:aironludi/features/onboarding/personalization_widgets.dart';
import 'package:aironludi/features/recipes/recipe_views.dart';
import 'package:aironludi/features/routes/route_parts.dart';
import 'package:aironludi/features/routes/watch_map_tile.dart';
import 'package:aironludi/features/settings/settings_screen.dart';
import 'package:aironludi/features/subscription/plus_views.dart';
import 'package:aironludi/features/today/today_dashboard_editor.dart';
import 'package:aironludi/services/ai/ai_client.dart';
import 'package:aironludi/services/garmin/garmin_connect_session.dart';
import 'package:aironludi/services/http/http_transport.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/services/routing/routing_providers.dart';
import 'package:aironludi/services/store/subscription_service.dart';
import 'package:aironludi/services/store/test_app_store.dart';
import 'package:aironludi/ui/balance_card.dart';
import 'package:aironludi/ui/kpi_ring.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:aironludi/ui/platform_names.dart';
import 'package:aironludi/ui/strain_card.dart';
import 'package:coach_core/coach_core.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../app_test.dart' show app;
import '../support/fake_store.dart';

final _route = PlannedRoute(
  id: 'r',
  username: 'anna',
  name: 'Runde',
  request: const RouteRequest(
    discipline: RouteDiscipline.roadBike,
    shape: RouteShape.toDestination,
    start: GeoPoint(52.52, 13.405),
    distanceMeters: 1000,
  ),
  variant: RouteVariant.balanced,
  points: const [GeoPoint(52.52, 13.405), GeoPoint(52.53, 13.405)],
  engine: 'Test',
  createdAt: DateTime.utc(2026, 12, 22),
);

void main() {
  setUpAll(() => initializeDateFormatting('de_DE'));

  Future<ProviderContainer> start(
    WidgetTester tester,
    AppEdition edition, {
    bool? storeTest,
    List<Override> overrides = const [],
  }) async {
    AppTerms.edition = edition;
    addTearDown(() => AppTerms.edition = AppEdition.private);
    tester.view.physicalSize = const Size(1170, 9000);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final scope = await tester.runAsync(
      () => app(
        onboarded: true,
        overrides: [
          editionProvider.overrideWithValue(edition),
          if (storeTest == null)
            appStoreProvider.overrideWith((ref) => FakeStore())
          else
            storeTestProvider.overrideWithValue(storeTest),
          ...overrides,
          workerTilesProvider.overrideWith((ref) async => null),
          streetTilesProvider.overrideWith((ref) async => null),
        ],
      ),
    );
    await tester.pumpWidget(scope!);
    await tester.pumpAndSettle();
    return ProviderScope.containerOf(tester.element(find.byType(LiquidTabBar)));
  }

  Future<void> push(WidgetTester tester, Widget screen) async {
    unawaited(
      Navigator.of(tester.element(find.byType(LiquidTabBar))).push(MaterialPageRoute<void>(builder: (_) => screen)),
    );
    // Feste Schritte statt `pumpAndSettle`: Laden ohne Dateisystem dreht den Ladekreis endlos.
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump(const Duration(milliseconds: 150));
    }
  }

  test('Ringe auf „Heute“ nur privat', () {
    expect(AppEdition.private.usesRings, isTrue);
    expect(AppEdition.store.usesRings, isFalse);
  });

  for (final edition in AppEdition.values) {
    final rings = edition == AppEdition.private;
    testWidgets('Heute und „Heute anpassen“: ${rings ? 'drei Ringe' : 'Balance-Karte statt Ringe'}', (tester) async {
      await start(tester, edition);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pumpAndSettle();
      expect(find.byType(KpiRing), findsNWidgets(rings ? 3 : 0));
      expect(find.byType(BalanceCard), rings ? findsNothing : findsOneWidget);
      expect(find.descendant(of: find.byType(BalanceCard), matching: find.byType(ProgressRing)), findsNothing);
      await push(tester, const TodayDashboardEditor());
      expect(find.textContaining('Drei Ringe'), rings ? findsOneWidget : findsNothing);
      expect(find.textContaining('Mit Ampelfarben;'), rings ? findsNothing : findsOneWidget);
    });
  }

  group('Testversion der Store-Ausgabe', () {
    test('nur mit STORE_TEST=true und nur in der Store-Ausgabe', () {
      expect(AppEdition.parseStoreTest('true', AppEdition.store), isTrue);
      for (final edition in AppEdition.values) {
        expect(AppEdition.parseStoreTest('', edition), isFalse);
        expect(AppEdition.parseStoreTest('false', edition), isFalse);
        expect(() => AppEdition.parseStoreTest('ja', edition), throwsArgumentError);
      }
      expect(() => AppEdition.parseStoreTest('true', AppEdition.private), throwsArgumentError);
    });

    test('ohne Angabe beim Bauen aus: die echten Käufe bleiben, auch in der Store-Ausgabe', () {
      final container = ProviderContainer(overrides: [editionProvider.overrideWithValue(AppEdition.store)]);
      addTearDown(container.dispose);
      expect(container.read(storeTestProvider), isFalse);
      expect(container.read(testAppStoreProvider), isNull);
    });

    test('in der privaten App gibt es den Test-Store selbst mit gesetztem Schalter nicht', () {
      final container = ProviderContainer(
        overrides: [editionProvider.overrideWithValue(AppEdition.private), storeTestProvider.overrideWithValue(true)],
      );
      addTearDown(container.dispose);
      expect(container.read(testAppStoreProvider), isNull);
    });

    test('verbotene Kombination bricht den Start ab', () async {
      final forbidden = AppEdition.build == AppEdition.private ? 'true' : 'ja';
      await expectLater(createAppContainer(storeTest: forbidden), throwsArgumentError);
    });

    testWidgets('„Abo verwalten“ nennt den Schalter unter Ich › Allgemein', (tester) async {
      final container = await start(tester, AppEdition.store, storeTest: true);
      await container.read(testAppStoreProvider)!.setActive(true);
      await container.read(subscriptionProvider).refresh();
      await push(tester, const SubscriptionScreen());
      await tester.tap(find.text('Abo verwalten oder kündigen'));
      await tester.pumpAndSettle();
      expect(find.text('In der Testversion schaltest du das Abo unter Ich › Allgemein um.'), findsOneWidget);
    });

    testWidgets('Schalter unter Allgemein schaltet das Abo ein und aus', (tester) async {
      final container = await start(tester, AppEdition.store, storeTest: true);
      expect(container.read(appStoreProvider), isA<TestAppStore>());
      await push(tester, const SettingsScreen());
      await tester.tap(find.text('Allgemein'));
      await tester.pumpAndSettle();
      final row = find.widgetWithText(SwitchListTile, 'Testversion: Abo aktiv');
      for (final active in [true, false]) {
        await tester.tap(row);
        await tester.pumpAndSettle();
        expect(tester.widget<SwitchListTile>(row).value, active);
        expect(container.read(appAccessProvider).hasEverything, active);
      }
    });

    for (final storeTest in [true, false]) {
      final shown = storeTest ? findsOneWidget : findsNothing;

      testWidgets('Schalter, Server und Einladungen: ${storeTest ? 'da' : 'nicht im echten Store'}', (tester) async {
        final container = await start(
          tester,
          AppEdition.store,
          storeTest: storeTest,
          overrides: [if (!storeTest) appStoreProvider.overrideWith((ref) => FakeStore())],
        );
        expect(container.read(ssoSignInProvider).providers, isEmpty);
        await push(tester, const SettingsScreen());
        await tester.tap(find.text('Allgemein'));
        await tester.pumpAndSettle();
        expect(find.text('Datensicherung'), findsOneWidget);
        expect(find.textContaining('Testversion'), shown);
        Navigator.of(tester.element(find.byType(Scaffold).last)).pop();
        await tester.pumpAndSettle();
        await tester.tap(find.text('Technik'));
        await tester.pumpAndSettle();
        expect(find.text('Fehlerprotokoll'), findsOneWidget);
        expect(find.text('Speichern und testen'), shown);
        Navigator.of(tester.element(find.byType(Scaffold).last)).pop();
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField).first, 'ki-worker');
        await tester.pumpAndSettle();
        expect(find.text('KI-Worker'), shown);
      });

      test('Update-Hinweis und Bewertung: ${storeTest ? 'aus' : 'an'}', () async {
        final paths = <String>[];
        final storage = await AppStorage.open(executor: NativeDatabase.memory(), secrets: InMemorySecretStore());
        final container = ProviderContainer(
          overrides: [
            editionProvider.overrideWithValue(AppEdition.store),
            storeTestProvider.overrideWithValue(storeTest),
            appStorageProvider.overrideWithValue(storage),
            installedBuildProvider.overrideWithValue(() async => 1),
            aiClientProvider.overrideWith(
              (ref) => AIClient(
                secrets: Secrets.memory(),
                settings: ref.watch(settingsStoreProvider),
                transport: FakeHttpTransport((request) {
                  paths.add(request.url.path);
                  return HttpResponse(200, utf8.encode('{}'));
                }),
              ),
            ),
          ],
        );
        addTearDown(container.dispose);
        await container.read(aiClientProvider).configure(url: 'https://coach.example', token: 'test');
        paths.clear();
        await container.read(storeVersionServiceProvider).check();
        expect(paths, storeTest ? isEmpty : ['/v1/app/store']);
        expect(container.read(reviewServiceProvider).canOpenStore, !storeTest && !Platform.isIOS);
      });
    }
  });

  for (final edition in AppEdition.values) {
    final isPrivate = edition == AppEdition.private;
    final shown = isPrivate ? findsWidgets : findsNothing;

    group('Ausgabe ${edition.name}', () {
      testWidgets('Belastung im Detail: Skala und Begriffe der Ausgabe', (tester) async {
        AppTerms.edition = edition;
        addTearDown(() => AppTerms.edition = AppEdition.private);
        tester.view.physicalSize = const Size(1170, 6000);
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);
        const strain = DailyStrain(
          done: 40,
          planned: 0,
          typical: 60,
          fatigue: 40,
          level: StrainLevel.moderate,
          recovery: null,
          headline: '',
          advice: '',
          week: [0, 0, 0, 0, 0, 0, 40],
          measured: 10.5,
          source: StrainSource.heartRate,
        );
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(body: DailyStrainDetails(strain: strain)),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text(isPrivate ? '10,5 von 21' : '50 von 100'), findsOneWidget);
        expect(find.textContaining('WHOOP'), shown);
      });

      testWidgets('gespeicherte Zugänge gelten nur privat', (tester) async {
        final container = await start(tester, edition);
        final secrets = container.read(secretsProvider);
        await tester.runAsync(() async {
          await secrets.set(SecretKey.garminAPIKey, 'test');
          await secrets.set(SecretKey.anthropicApiKey, 'test');
          await secrets.set(
            SecretKey.garminConnectToken,
            '{"accessToken":"a","refreshToken":"r","clientID":"c","expiresAt":"2099-01-01T00:00:00Z"}',
          );
        });
        expect(container.read(garminClientProvider).hasKey, isPrivate);
        expect(container.read(garminClientProvider).isConfigured, isPrivate);
        expect(container.read(aiClientProvider).hasClaudeKey, isPrivate);
        expect(container.read(trainerDevicesProvider).leftKeepAlive, isPrivate);
        if (!isPrivate) {
          expect(container.read(garminConnectProvider).isLoggedIn, isFalse);
          await expectLater(
            container.read(garminConnectProvider).login(email: 'a@example.com', password: 'x'),
            throwsA(isA<GarminConnectError>()),
          );
        }
      });

      testWidgets('„Ich“ ohne Benutzerwechsel', (tester) async {
        await start(tester, edition);
        await push(tester, const SettingsScreen());
        expect(find.text('Benutzer dieses Geräts: wechseln, hinzufügen'), shown);
        expect(find.text('Mitteilungen'), findsWidgets);
        await tester.tap(find.text('Training und Fitness'));
        await tester.pumpAndSettle();
        expect(find.textContaining(RegExp('garmin-konto', caseSensitive: false)), shown);
        Navigator.of(tester.element(find.byType(Scaffold).last)).pop();
        await tester.pumpAndSettle();
        await tester.tap(find.text('Technik'));
        await tester.pumpAndSettle();
        expect(find.text('Garmin-Diagnose'), shown);
        expect(find.text('Fehlerprotokoll'), findsOneWidget);
      });

      testWidgets('Rezeptideen: Angebote der Woche', (tester) async {
        await start(tester, edition);
        await push(tester, const RecipesScreen());
        expect(find.textContaining(RegExp('angebote der woche', caseSensitive: false)), shown);
        expect(find.text('Kochen planen: für wen, wie viel'), findsOneWidget);
      });

      testWidgets('Strecken: eigene Dateien immer, Rennkatalog nur privat', (tester) async {
        await start(tester, edition);
        await push(tester, const IndoorRoutesScreen());
        expect(find.byKey(const ValueKey('quads:alle-rennen')), shown);
        expect(find.byKey(const ValueKey('quads:tour-de-france')), shown);
        expect(find.byKey(const ValueKey('quads:strecke-laden')), findsOneWidget);
      });

      testWidgets('Einrichtung: nur Datenquellen, die sich verbinden lassen', (tester) async {
        await start(tester, edition);
        await push(
          tester,
          Scaffold(
            body: ListView(
              children: [TrackerPicker(setup: const TrackerSetup(usesTracker: true), onChanged: (_) {})],
            ),
          ),
        );
        expect(find.text('Garmin'), shown);
        expect(find.text('WHOOP'), shown);
        expect(find.text('Fitbit'), shown);
        expect(find.text(healthStoreName), findsOneWidget);
      });

      testWidgets('Karte auf die Uhr nur privat', (tester) async {
        await start(tester, edition);
        await push(
          tester,
          Scaffold(
            body: ListView(children: [WatchMapTile(route: _route)]),
          ),
        );
        expect(find.text('Karte auf die Uhr (Garmin)'), shown);
      });

      testWidgets('Eigene Quellen: im Store spricht nur die KI, privat Gemini Flash', (tester) async {
        await start(tester, edition);
        await push(tester, const UserSourcesScreen());
        expect(find.textContaining('Gemini Flash'), shown);
        expect(find.textContaining('Die KI bekommt passende Quellen'), isPrivate ? findsNothing : findsOneWidget);
        Navigator.of(tester.element(find.byType(UserSourcesScreen))).pop();
        await tester.pumpAndSettle();
        L10n.language = AppLanguage.english;
        addTearDown(() => L10n.language = AppLanguage.german);
        await push(tester, const UserSourcesScreen());
        expect(find.textContaining('Gemini Flash'), shown);
        expect(find.textContaining('AI receives matching sources'), isPrivate ? findsNothing : findsOneWidget);
      });

      testWidgets('Einheit im Detail: an die Uhr nur mit Garmin-Zugang, als Datei immer', (tester) async {
        await start(tester, edition);
        final workout = EnduranceWorkouts.build(
          sport: EnduranceSport.run,
          type: EnduranceWorkoutType.endurance,
          minutes: 45,
          thresholds: const AthleteThresholds(),
        );
        await push(
          tester,
          Scaffold(
            body: ListView(
              children: [WorkoutDetailSections(workout: workout, day: CalendarDay.today(), onSend: () async => '')],
            ),
          ),
        );
        expect(find.text('Einheit an Uhr senden'), shown);
        expect(find.textContaining('Garmin'), shown);
        expect(find.text('FIT-Datei teilen'), findsOneWidget);
      });

      testWidgets('Karte ohne Worker: öffentliche OSM-Kacheln nur privat', (tester) async {
        OsmTiles.cacheDisabled = true;
        addTearDown(() => OsmTiles.cacheDisabled = false);
        await start(tester, edition);
        await push(tester, FlutterMap(options: const MapOptions(), children: const [BaseTiles()]));
        expect(find.byType(TileLayer), shown);
      });
    });
  }
}
