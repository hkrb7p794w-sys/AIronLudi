// Angebote der Woche: Einstieg in den Rezeptideen, Prospekt-Bildschirm, Preise in der Einkaufsliste.
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/recipes/offer_controller.dart';
import 'package:aironludi/features/recipes/offer_views.dart';
import 'package:aironludi/features/recipes/recipe_controller.dart';
import 'package:aironludi/features/recipes/recipe_views.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../app_test.dart' show app;

void main() {
  setUpAll(() => initializeDateFormatting('de_DE'));

  late Directory folder;
  setUp(() => folder = Directory.systemTemp.createTempSync('offer_views'));
  tearDown(() => folder.deleteSync(recursive: true));

  Future<ProviderContainer> start(WidgetTester tester) async {
    // Hoch genug, dass Suche, Prospekt und Angebote ohne Scrollen sichtbar sind.
    tester.view.physicalSize = const Size(1170, 6000);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(await tester.runAsync(() => app(onboarded: true)) as Widget);
    await tester.pumpAndSettle();
    return ProviderScope.containerOf(tester.element(find.byType(LiquidTabBar)));
  }

  Future<void> push(WidgetTester tester, Widget screen) async {
    unawaited(
      Navigator.of(tester.element(find.byType(LiquidTabBar))).push(MaterialPageRoute<void>(builder: (_) => screen)),
    );
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
  }

  OfferCatalog catalog() {
    final today = CalendarDay.today();
    return OfferCatalog(
      store: 'Lidl',
      validFrom: today,
      validTo: today.adding(6),
      created: DateTime.now(),
      source: OfferSource.photo,
      offers: [
        GroceryOffer(name: 'Rispentomaten', price: 1.49, regularPrice: 1.99, quantity: '500 g', group: 'gemuese'),
        GroceryOffer(name: 'Hähnchenbrustfilet', brand: 'Metzgerfrisch', price: 6.99, group: 'fleisch'),
      ],
    );
  }

  testWidgets('Rezeptideen: Lieblingsmarkt eintragen, „Jetzt suchen“; ohne Worker ein Hinweis', (tester) async {
    await start(tester);
    await push(tester, const RecipesScreen());
    expect(find.text('ANGEBOTE DER WOCHE'), findsOneWidget);
    expect(find.text('Die Angebote kommen dann jede Woche von selbst'), findsOneWidget);
    await tester.tap(find.text('Lieblingsmarkt eintragen'));
    await tester.pumpAndSettle();
    expect(find.byType(OfferScreen), findsOneWidget);
    expect(find.text('AUTOMATISCH'), findsOneWidget);
    expect(find.text('PROSPEKT SELBST HINZUFÜGEN'), findsOneWidget);
    expect(find.textContaining('Trag oben deinen Markt ein'), findsOneWidget);
    ListTile searchTile() => tester.widget<ListTile>(find.widgetWithText(ListTile, 'Jetzt suchen'));
    expect(searchTile().enabled, isFalse);

    await tester.enterText(find.byType(TextField), 'Lidl, Edeka');
    await tester.pumpAndSettle();
    expect(searchTile().enabled, isTrue);
    expect(find.textContaining('Tippe auf „Jetzt suchen“'), findsOneWidget);
    await tester.tap(find.text('Jetzt suchen'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pumpAndSettle();
    expect(find.text('Angebote nicht gefunden'), findsOneWidget);
    expect(find.textContaining('KI-Worker ist nicht eingerichtet'), findsOneWidget);

    // Zurück in den Rezeptideen: die eingetragenen Märkte.
    Navigator.of(tester.element(find.byType(OfferScreen))).pop();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pumpAndSettle();
    expect(find.text('Lidl, Edeka'), findsOneWidget);
    // Die Suche ist eben fehlgeschlagen (kein Worker): Die Kurzfassung sagt es.
    expect(find.text('Angebote nicht gefunden – tippen für Details'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Automatisch gefundene Angebote mit Suchvorschlägen der Google-Suche', (tester) async {
    final container = await start(tester);
    final today = CalendarDay.today();
    final controller = OfferController(store: container.read(settingsStoreProvider), folder: () async => folder)
      ..setStore('Lidl')
      ..catalogs = [
        OfferCatalog(
          store: 'Lidl',
          validFrom: today,
          validTo: today.adding(3),
          created: DateTime.now(),
          source: OfferSource.web,
          offers: [GroceryOffer(name: 'Lachsfilet', price: 3.99, group: 'fisch')],
          searchQueries: const ['Lidl Angebote diese Woche'],
        ),
      ];
    final opened = <String>[];
    await push(tester, OfferScreen(controller: controller, openSearch: (query) async => opened.add(query)));
    expect(find.textContaining('automatisch gefunden'), findsOneWidget);
    expect(find.textContaining('Zuletzt gesucht: heute'), findsOneWidget);
    expect(find.text('Gefunden mit der Google-Suche'), findsOneWidget);
    await tester.tap(find.text('Lidl Angebote diese Woche'));
    await tester.pumpAndSettle();
    expect(opened, ['Lidl Angebote diese Woche']);

    await tester.tap(find.text('Angebote entfernen'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pumpAndSettle();
    expect(controller.current, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Angebote-Bildschirm läuft auf 360 dp mit doppelter Schrift nicht über', (tester) async {
    final container = await start(tester);
    tester.view.physicalSize = const Size(720, 8000);
    tester.view.devicePixelRatio = 2;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    final today = CalendarDay.today();
    final controller = OfferController(store: container.read(settingsStoreProvider), folder: () async => folder)
      ..setStore('Edeka Südwest, Lidl, Netto Marken-Discount')
      ..searchError = 'Für Netto Marken-Discount wurden gerade keine aktuellen Angebote gefunden.'
      ..catalogs = [
        OfferCatalog(
          store: 'Edeka Südwest',
          validFrom: today,
          validTo: today.adding(3),
          created: DateTime.now(),
          source: OfferSource.web,
          offers: [
            GroceryOffer(
              name: 'Hähnchenbrustfilet aus Deutschland, frisch, Teilstück',
              brand: 'Gut & Günstig',
              price: 6.99,
              regularPrice: 9.99,
              quantity: '1 kg',
              condition: 'nur Freitag und Samstag, mit App',
            ),
          ],
          searchQueries: const ['Edeka Südwest Angebote diese Woche Prospekt KW 51 Freiburg im Breisgau Innenstadt'],
        ),
      ];
    await push(tester, OfferScreen(controller: controller, openSearch: (_) async {}));
    // Bis ans Ende scrollen, damit jede Zeile einmal gebaut und gemessen wird.
    final list = find.descendant(of: find.byType(OfferScreen), matching: find.byType(Scrollable)).first;
    for (final text in ['Gefunden mit der Google-Suche', 'Angebote entfernen']) {
      await tester.scrollUntilVisible(find.text(text), 300, scrollable: list);
      await tester.pumpAndSettle();
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('Prospekt-Bildschirm: Angebote prüfen, entfernen, Fehler beim Einlesen', (tester) async {
    final container = await start(tester);
    final controller = OfferController(store: container.read(settingsStoreProvider), folder: () async => folder)
      ..catalogs = [catalog()];
    var picked = 0;
    await push(
      tester,
      OfferScreen(
        controller: controller,
        pickPages: () async {
          picked++;
          return [
            Uint8List.fromList([1, 2, 3]),
          ];
        },
      ),
    );
    expect(find.textContaining('LIDL · BIS'), findsOneWidget);
    expect(find.text('Rispentomaten'), findsOneWidget);
    expect(find.text('500 g · 1,49 € statt 1,99 € (−25 %)'), findsOneWidget);
    // Standard ist pescetarisch: Das Fleisch-Angebot wird gezeigt, aber nicht verwendet.
    expect(find.text('Metzgerfrisch · 6,99 € · passt nicht'), findsOneWidget);
    expect(find.textContaining('1 passt nicht zu Ernährungsweise'), findsOneWidget);

    await tester.tap(find.byTooltip('Hähnchenbrustfilet entfernen'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pumpAndSettle();
    expect(find.text('Hähnchenbrustfilet'), findsNothing);
    expect(controller.current.single.offers, hasLength(1));

    // Ohne eingerichteten Worker: verständlicher Fehler mit „Erneut versuchen“.
    await tester.tap(find.text('Fotos oder Screenshots wählen'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pumpAndSettle();
    expect(picked, 1);
    expect(find.text('Prospekt nicht gelesen'), findsOneWidget);
    expect(find.text('Erneut versuchen'), findsOneWidget);

    await tester.tap(find.text('Prospekt entfernen'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pumpAndSettle();
    expect(controller.current, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Einkaufsliste zeigt passende Angebote mit Preis und Markt', (tester) async {
    final container = await start(tester);
    final store = container.read(settingsStoreProvider);
    final today = CalendarDay.today();
    MealItem item(String name, double grams) =>
        MealItem(name: name, grams: grams, source: MealItemSource.ai, per100g: NutrientValues({Nutrient.kcal: 50}))
          ..group = 'gemuese';
    final recipes = RecipeController(store: store, folder: () async => folder)
      ..plan = WeeklyRecipePlan(
        created: DateTime.now(),
        source: 'KI',
        notes: const [],
        days: [
          RecipeDay(
            day: today,
            scale: 1,
            recipes: [
              Recipe(
                meal: MealCategory.dinner,
                title: 'Tomatensalat',
                minutes: 10,
                ingredients: [item('Tomaten', 300), item('Gurke', 200)],
                steps: const [],
              ),
            ],
          ),
        ],
      );
    final offers = OfferController(store: store, folder: () async => folder)..catalogs = [catalog()];
    await push(tester, ShoppingListScreen(controller: recipes, offers: offers));
    expect(find.text('1 Zutat im Angebot'), findsOneWidget);
    expect(find.text('ca. 1,49 €, gespart ca. 0,50 €'), findsOneWidget);
    expect(find.text('Angebot: Rispentomaten · 500 g · 1,49 € statt 1,99 € (−25 %) · Lidl'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
