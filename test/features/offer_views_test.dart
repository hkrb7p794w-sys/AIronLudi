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
    tester.view.physicalSize = const Size(1170, 3600);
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

  testWidgets('Rezeptideen: Prospekt hinzufügen öffnet die Angebote; ohne Worker ein Hinweis', (tester) async {
    await start(tester);
    await push(tester, const RecipesScreen());
    expect(find.text('ANGEBOTE DER WOCHE'), findsOneWidget);
    await tester.tap(find.text('Prospekt hinzufügen'));
    await tester.pumpAndSettle();
    expect(find.byType(OfferScreen), findsOneWidget);
    expect(find.textContaining('Noch keine Angebote'), findsOneWidget);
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
