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
