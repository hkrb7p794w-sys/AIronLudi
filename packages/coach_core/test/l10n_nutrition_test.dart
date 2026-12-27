import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

void main() {
  setUp(() => L10n.language = AppLanguage.english);
  tearDown(() => L10n.language = AppLanguage.german);

  test('Wasser und Portionen werden deutsch gespeichert und englisch angezeigt', () {
    final water = MealItem.water(milliliters: 250);
    expect(water.toJson()['name'], 'Wasser');
    expect(water.label, 'Water');
    expect(const Portion('Scheibe', 30).label, 'Slice');
    expect(PortionGuess.serving(grams: 30)!.name, 'Portion');
  });

  test('Portionsnamen der Produktsuche erscheinen englisch und bleiben deutsch gespeichert', () {
    final oil = FoodProduct.bls(BLSFood(code: 'Q120000', name: 'Olivenöl', per100g: NutrientValues({})));
    expect(oil.servingText, 'EL');
    expect(oil.servingLabel, 'tbsp');
    final bread = FoodProduct.own(
      MealItem(name: 'Brot', grams: 50, source: MealItemSource.manual, per100g: NutrientValues({}))
        ..portion = const Portion('Scheibe', 50),
    );
    expect(bread.servingText, 'Scheibe');
    expect(bread.servingLabel, 'Slice');
    L10n.language = AppLanguage.german;
    expect(oil.servingLabel, 'EL');
    expect(bread.servingLabel, 'Scheibe');
  });

  test('Einkaufshinweis bei knappem Vorrat nennt das Produkt englisch', () {
    final plan = FuelPlanner.plan(
      const FuelScenario(sport: FuelSport.run, minutes: 180, weightKilograms: 70, day: CalendarDay(2026, 12, 6)),
      setup: [FuelSnacks.banana.product],
      stock: {FuelSnacks.banana.productId: 1},
    );
    expect(
      plan.infos.map((note) => note.text),
      contains(matches(RegExp(r'^Your stock isn.t quite enough – still to buy: \d+ × Banana\.$'))),
    );
  });

  test('Jede erkannte Portion hat eine englische Fassung', () {
    expect([
      for (final name in PortionGuess.singular.values.toSet())
        if (!englishCatalog.containsKey(name)) name,
    ], isEmpty);
  });

  test('Eigene Lebensmittel: angezeigt englisch, gefunden unter beiden Namen, gespeichert deutsch', () {
    final own = [MealItem(name: 'Banane', grams: 120, source: MealItemSource.manual, per100g: NutrientValues({}))];
    for (final query in ['banana', 'banane']) {
      final hit = ProductSearch.local(query, own: own, filter: const ProductFilter()).first;
      expect((hit.source, hit.title, hit.name), (ProductSource.own, 'Banana', 'Banane'), reason: query);
      expect(hit.item().name, 'Banane');
    }
    L10n.language = AppLanguage.german;
    expect(FoodProduct.own(own.single).title, 'Banane');
    expect(ProductSearch.local('banana', own: own, filter: const ProductFilter()), isEmpty);
  });

  test('Vorschläge fürs Essen lesen sich englisch', () {
    expect(FuelMeals.amountText(FuelFoods.toast, 3), '3 slices of Toast bread');
    expect(FuelMeals.amountText(FuelFoods.banana, 0.5), '½ Banana');
    expect(FuelMeals.amountText(FuelFoods.banana, 2), '2 Bananas');
    expect(FuelMeals.templates.first.name, 'Toast with honey, banana and juice');
  });

  test('Platzhalter im Tagebuch bleiben erkennbar', () {
    final hint = FuelDiary.hint('plan', FuelPhase.pre);
    expect(FuelDiary.marker(hint), (planID: 'plan', phase: FuelPhase.pre));
    expect(FuelDiary.visibleHint(hint), startsWith('Placeholder from your fuelling plan'));
  });

  test('Unpassende Zutaten: Grund auf Englisch, erkannt am deutschen Namen', () {
    expect(RecipePlanner.violations('Lachsfilet', diet: Diet.vegan, allergens: {Allergen.fish}), ['Fish']);
  });

  test('Mobility: Übungen, Schritte und Tests haben englische Texte', () {
    for (final drill in MobilityLibrary.drills) {
      expect(englishCatalog.values, contains(drill.name));
      for (final step in drill.steps) {
        expect(englishCatalog.values, contains(step));
      }
    }
    for (final test in MobilityTest.all) {
      expect(englishCatalog.values, contains(test.name));
    }
  });
}
