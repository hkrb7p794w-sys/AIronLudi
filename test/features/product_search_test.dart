// Ernährung: Erfassen mit Suche zuerst – Vorschläge zur Mahlzeit, „+“ in den Korb, Markenprodukte (Open Food Facts,
// hier ohne Netz), Filter, Menge wählen, alles auf einmal eintragen.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:aironludi/features/nutrition/capture_views.dart';
import 'package:aironludi/features/nutrition/product_search_screen.dart';
import 'package:aironludi/services/http/http_transport.dart';
import 'package:aironludi/services/nutrition/open_food_facts_client.dart';
import 'package:aironludi/services/providers.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

FakeHttpTransport _skyr() => FakeHttpTransport(
  (request) => HttpResponse(
    200,
    utf8.encode(
      jsonEncode({
        'products': [
          {
            'code': '4000000000001',
            'product_name_de': 'Skyr Natur',
            'brands': 'Molkerei',
            'serving_quantity': 150,
            'serving_size': '1 Becher (150 g)',
            'nutriments': {'energy-kcal_100g': 63, 'proteins_100g': 11, 'carbohydrates_100g': 4, 'fat_100g': 0.2},
          },
        ],
      }),
    ),
  ),
);

Future<FoodLogResult? Function()> _open(WidgetTester tester, FakeHttpTransport transport, Widget screen) async {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  FoodLogResult? result;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [openFoodFactsProvider.overrideWithValue(OpenFoodFactsClient(transport: transport))],
      child: MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async =>
                result = await Navigator.of(context).push<FoodLogResult>(MaterialPageRoute(builder: (_) => screen)),
            child: const Text('öffnen'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('öffnen'));
  await tester.pumpAndSettle();
  return () => result;
}

void main() {
  setUpAll(() => BLS.load(File('packages/coach_core/assets/bls.tsv').readAsStringSync()));

  final banana = MealItem(
    name: 'Banane',
    grams: 120,
    source: MealItemSource.manual,
    per100g: NutrientValues({Nutrient.kcal: 90, Nutrient.protein: 1, Nutrient.carbs: 20, Nutrient.fat: 0.3}),
  );

  testWidgets('Portionsname auf Englisch in der Trefferzeile und bei der Menge', (tester) async {
    L10n.language = AppLanguage.english;
    addTearDown(() => L10n.language = AppLanguage.german);
    final bread = banana.copy()
      ..name = 'Brot'
      ..grams = 50
      ..portion = const Portion('Scheibe', 50);
    await _open(tester, _skyr(), ProductSearchScreen(picks: [bread], category: MealCategory.lunch));
    expect(find.textContaining('50 g (Slice)'), findsOneWidget);
    await tester.tap(find.textContaining('50 g (Slice)'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ChoiceChip, 'Slice (50 g)'), findsOneWidget);
    expect(find.textContaining('Scheibe'), findsNothing);
  });

  testWidgets('Favorit in den Korb: Name der Mahlzeit bleibt, Rezept verringert den Vorrat', (tester) async {
    final chili = OwnRecipe(
      name: 'Chili',
      ingredients: [banana.copy()..name = 'Bohnen'],
      portions: 2,
      remainingPortions: 2,
    );
    final result = await _open(
      tester,
      _skyr(),
      ProductSearchScreen(
        category: MealCategory.lunch,
        meals: ProductSearch.mealHits(
          favorites: [
            FavoriteMeal(title: 'Bananenteller', items: [banana, banana.copy()..name = 'Nüsse']),
          ],
          recipes: [chili],
          entries: const [],
        ),
      ),
    );
    expect(find.text('Favoriten und Rezepte'), findsOneWidget);
    await tester.tap(find.byTooltip('Bananenteller hinzufügen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Eintragen (2)'));
    await tester.pumpAndSettle();
    final logged = result()! as FoodLogItems;
    expect(logged.title, 'Bananenteller');
    expect(logged.recipes, isEmpty);

    await tester.tap(find.text('öffnen'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Chili hinzufügen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Eintragen (1)'));
    await tester.pumpAndSettle();
    expect((result()! as FoodLogItems).recipes.single, (chili, 60.0));
  });

  testWidgets('Mehrere Produkte nacheinander scannen, alles in einem Korb', (tester) async {
    final codes = ['4000000000001', '4000000000002'];
    MealItem known(String name, String code) => banana.copy()
      ..name = name
      ..barcode = code;
    final result = await _open(
      tester,
      _skyr(),
      ProductSearchScreen(
        own: [known('Skyr', codes[0]), known('Müsli', codes[1])],
        category: MealCategory.breakfast,
        scan: (_) async => codes.isEmpty ? null : codes.removeAt(0),
      ),
    );
    await tester.tap(find.text('Scannen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hinzufügen und weiter scannen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Zur Mahlzeit hinzufügen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Eintragen (2)'));
    await tester.pumpAndSettle();
    expect((result()! as FoodLogItems).items.map((item) => item.name), ['Skyr', 'Müsli']);
  });

  testWidgets('Unbekannter Barcode: geht mit dem Korb zurück zum Anlegen', (tester) async {
    final result = await _open(
      tester,
      FakeHttpTransport((request) => HttpResponse(404, utf8.encode('{"status":0}'))),
      ProductSearchScreen(picks: [banana], category: MealCategory.snack, scan: (_) async => '4000000000006'),
    );
    await tester.tap(find.byTooltip('Banane hinzufügen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Scannen'));
    await tester.pumpAndSettle();
    final other = result()! as FoodLogOther;
    expect(other.unknownBarcode, '4000000000006');
    expect(other.basket!.items.single.name, 'Banane');
  });

  testWidgets('Vertippt: ähnliche Treffer mit Hinweis', (tester) async {
    await _open(tester, _skyr(), const ProductSearchScreen(category: MealCategory.breakfast));
    await tester.enterText(find.byType(TextField), 'Haferfloken');
    await tester.pumpAndSettle(const Duration(seconds: 1));
    expect(find.text('Lebensmittel'), findsWidgets);
    expect(find.text('Ähnliche Treffer für „haferflocken“'), findsOneWidget);
    expect(find.textContaining('Haferflocken'), findsWidgets);
  });

  testWidgets('Vorschläge mit „+“, Markenprodukt mit Menge, Korb, Eintragen', (tester) async {
    final transport = _skyr();
    final result = await _open(
      tester,
      transport,
      ProductSearchScreen(
        own: [banana],
        picks: [banana],
        category: MealCategory.lunch,
        eaten: NutrientValues({Nutrient.kcal: 1600}),
        targets: NutrientValues({Nutrient.kcal: 2800}),
      ),
    );
    // Oben Mahlzeit und Tageskalorien, Vorschläge ohne Suchbegriff.
    expect(find.text('Mittagessen'), findsOneWidget);
    expect(find.text('1.600 / 2.800'), findsOneWidget);
    expect(find.text('Vorschläge · Mittagessen'), findsOneWidget);
    expect(find.text('108 kcal · 1 P · 24 K · 0 F · 120 g'), findsOneWidget);

    // „+“ legt mit der letzten Menge in den Korb; die Tageskalorien zählen ihn mit.
    await tester.tap(find.byTooltip('Banane hinzufügen'));
    await tester.pumpAndSettle();
    expect(find.text('Eintragen (1)'), findsOneWidget);
    expect(find.text('1.708 / 2.800'), findsOneWidget);

    // Suche: online erst nach der Pause beim Tippen.
    await tester.enterText(find.byType(TextField), 'Skyr');
    await tester.pump();
    expect(transport.requests, isEmpty);
    await tester.pump(const Duration(milliseconds: 800));
    await tester.pumpAndSettle();
    // Zuerst die Volltextsuche (Search-a-licious); mit Treffern keine zweite Anfrage.
    expect(transport.requests.single.url.host, 'search.openfoodfacts.org');
    expect(transport.requests.single.url.queryParameters['q'], 'Skyr');
    expect(find.text('Skyr Natur (Molkerei)'), findsOneWidget);
    expect(find.text('95 kcal · 17 P · 6 K · 0 F · 150 g (1 Becher (150 g))'), findsOneWidget);

    // Filter: nur Lebensmittel blendet Markenprodukte aus.
    await tester.tap(find.widgetWithText(FilterChip, 'Lebensmittel'));
    await tester.pumpAndSettle();
    expect(find.text('Skyr Natur (Molkerei)'), findsNothing);
    await tester.tap(find.widgetWithText(FilterChip, 'Lebensmittel'));
    await tester.pumpAndSettle();

    // Antippen: Menge wählen.
    await tester.tap(find.text('Skyr Natur (Molkerei)'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, '100 g'));
    await tester.pumpAndSettle();
    expect(find.textContaining('63 kcal · Protein 11 g'), findsOneWidget);
    await tester.tap(find.text('Zur Mahlzeit hinzufügen'));
    await tester.pumpAndSettle();
    expect(find.text('Eintragen (2)'), findsOneWidget);
    expect(find.textContaining('2 Positionen · 171 kcal'), findsOneWidget);

    // Eine Position wieder entfernen, dann eintragen.
    await tester.tap(find.byTooltip('Entfernen').first);
    await tester.pumpAndSettle();
    expect(find.text('Eintragen (1)'), findsOneWidget);
    await tester.tap(find.text('Eintragen (1)'));
    await tester.pumpAndSettle();
    final logged = result() as FoodLogItems;
    expect(logged.category, MealCategory.lunch);
    expect(logged.items.single.barcode, '4000000000001');
    expect(logged.items.single.grams, 100);
    expect(transport.requests, hasLength(1));
  });

  testWidgets('Korb: „+“ zweimal, Menge ändern, Rückfrage beim Schließen, bleibt beim Wechsel erhalten', (
    tester,
  ) async {
    final result = await _open(tester, _skyr(), ProductSearchScreen(own: [banana], picks: [banana]));
    await tester.tap(find.byTooltip('Banane hinzufügen'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Banane hinzufügen'));
    await tester.pumpAndSettle();
    expect(find.text('Banane · 240 g'), findsOneWidget);
    expect(find.text('Eintragen (1)'), findsOneWidget);

    await tester.tap(find.text('Banane · 240 g'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('½ ×'));
    await tester.pumpAndSettle();
    // Ohne Menge lässt sich nichts übernehmen.
    final field = find.widgetWithText(TextField, 'Menge');
    await tester.enterText(field, '');
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<ButtonStyleButton>(
            find.ancestor(of: find.text('Menge ändern'), matching: find.bySubtype<FilledButton>()),
          )
          .onPressed,
      isNull,
    );
    await tester.enterText(field, '90');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Menge ändern'));
    await tester.pumpAndSettle();
    expect(find.text('Banane · 90 g'), findsOneWidget);

    await tester.tap(find.byTooltip('Schließen'));
    await tester.pumpAndSettle();
    expect(find.text('Auswahl verwerfen?'), findsOneWidget);
    await tester.tap(find.text('Weiter bearbeiten'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.bySemanticsLabel('Nur kcal'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Nur kcal'));
    await tester.pumpAndSettle();
    expect((result() as FoodLogOther).other, CaptureOther.quick);
  });

  testWidgets('Haushaltsmaß: Öl mit einem EL im Korb, Banane aus der Packung in Stück', (tester) async {
    final result = await _open(tester, _skyr(), ProductSearchScreen(own: [banana]));
    await tester.enterText(find.byType(TextField), 'Olivenöl');
    await tester.pumpAndSettle(const Duration(seconds: 1));
    await tester.tap(find.byTooltip('Olivenöl hinzufügen'));
    await tester.pumpAndSettle();
    expect(find.text('Olivenöl · 10 g'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Banane');
    await tester.pumpAndSettle(const Duration(seconds: 1));
    await tester.tap(find.text('Banane').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Stück (120 g)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('2 ×'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Zur Mahlzeit hinzufügen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Eintragen (2)'));
    await tester.pumpAndSettle();
    final items = (result() as FoodLogItems).items;
    expect(items.map((item) => item.amountLabel), ['1 × EL (10 g)', '2 × Stück (240 g)']);
  });

  testWidgets('Überholte Suche ändert weder Ladeanzeige noch Fehler des neuen Begriffs', (tester) async {
    final pending = <Completer<HttpResponse>>[];
    await _open(
      tester,
      FakeHttpTransport((request) => (pending..add(Completer())).last.future),
      const ProductSearchScreen(category: MealCategory.lunch),
    );
    Future<void> type(String text) async {
      await tester.enterText(find.byType(TextField), text);
      await tester.pump(const Duration(seconds: 1));
    }

    HttpResponse empty() => HttpResponse(200, utf8.encode(jsonEncode({'products': <Object>[]})));
    Future<void> answer(int index, HttpResponse response) async {
      pending[index].complete(response);
      await tester.pump();
      await tester.pump();
    }

    await type('quark');
    await type('skyr');
    expect(pending, hasLength(2));
    await answer(0, HttpResponse(500, const []));
    await answer(2, HttpResponse(500, const []));
    expect(find.text('Suche bei Open Food Facts …'), findsOneWidget);
    await answer(1, empty());
    await answer(3, empty());
    await tester.pumpAndSettle();
    expect(find.text('Markenprodukte nicht geladen'), findsNothing);
    expect(find.text('Keine Markenprodukte gefunden.'), findsOneWidget);
  });

  testWidgets('Scan findet das eigene Lebensmittel auch mit führender Null im Code', (tester) async {
    final codes = ['049000006346'];
    final own = banana.copy()
      ..name = 'Cola'
      ..barcode = '0049000006346';
    final transport = _skyr();
    await _open(
      tester,
      transport,
      ProductSearchScreen(
        own: [own],
        category: MealCategory.lunch,
        scan: (_) async => codes.isEmpty ? null : codes.removeAt(0),
      ),
    );
    await tester.tap(find.text('Scannen'));
    await tester.pumpAndSettle();
    expect(find.text('Cola'), findsWidgets);
    expect(find.text('Hinzufügen und weiter scannen'), findsOneWidget);
    expect(transport.requests, isEmpty);
  });
}
