import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

/// Reste-Foto nach dem Essen (Wunsch vom 21.12.2026).
void main() {
  MealItem item(String name, double grams, double kcal) =>
      MealItem(name: name, grams: grams, source: MealItemSource.ai, per100g: NutrientValues({Nutrient.kcal: kcal}));

  final meal = [item('Nudeln gekocht', 250, 150), item('Tomatensoße', 150, 60), item('Parmesan', 10, 400)];

  test('Eingabe nennt die ursprünglichen Mengen', () {
    final eaten = MealPortion.adjusted(meal, 0.5);
    final input = MealLeftovers.input(eaten);
    expect(input['positionen'], [
      {'name': 'Nudeln gekocht', 'menge_g': 250.0},
      {'name': 'Tomatensoße', 'menge_g': 150.0},
      {'name': 'Parmesan', 'menge_g': 10.0},
    ]);
  });

  test('Antwort lesen: Nummern ab 1, Unbekanntes und Doppeltes entfällt', () {
    final output = JsonValue.parse(
      '{"reste":[{"nr":1,"rest_g":100},{"nr":2,"rest_g":-5},{"nr":1,"rest_g":3},{"nr":9,"rest_g":20}],'
      '"hinweis":"Soße schwer zu sehen"}',
    );
    final parsed = MealLeftovers.parse(output, count: meal.length);
    expect(parsed.rests, {0: 100.0, 1: 0.0});
    expect(parsed.hint, 'Soße schwer zu sehen');
  });

  test('Reste abziehen: Kalorien sinken anteilig, ursprüngliche Menge bleibt', () {
    final after = MealLeftovers.apply(meal, {0: 100, 2: 10});
    expect(after[0].grams, 150);
    expect(after[0].plannedGrams, 250);
    expect(after[1].grams, 150);
    expect(after[1].plannedGrams, isNull);
    expect(after[2].grams, 0);
    final kcal = NutritionSummary.totals(after)[Nutrient.kcal]!;
    expect(kcal, closeTo(150 * 1.5 + 150 * 0.6, 0.01));
    // Zurück auf 100 % stellt alles wieder her.
    expect(MealPortion.adjusted(after, 1).map((item) => item.grams), [250, 150, 10]);
  });

  test('Rest nie über der ursprünglichen Menge, auch nach vorheriger Anpassung', () {
    final half = MealPortion.adjusted(meal, 0.5);
    final after = MealLeftovers.apply(half, {0: 400, 1: 50});
    expect(after[0].grams, 0);
    expect(after[1].grams, 100);
    expect(after[1].plannedGrams, 150);
  });

  test('Zusammenfassung', () {
    expect(MealLeftovers.summary(meal, {0: 100, 1: 0.4}), 'Übrig: 100 g Nudeln gekocht');
    expect(MealLeftovers.summary(meal, const {}), 'Nichts übrig – alles gegessen.');
  });
}
