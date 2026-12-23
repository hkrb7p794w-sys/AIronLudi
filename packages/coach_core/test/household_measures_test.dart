import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

void main() {
  String? first(String name, {bool isDrink = false}) => switch (HouseholdMeasures.of(name, isDrink: isDrink)) {
    [final portion, ...] => '${portion.name} ${portion.grams.round()}',
    _ => null,
  };

  test('übliche Maße nach Lebensmittel', () {
    expect(first('Olivenöl'), 'EL 10');
    expect(first('Vollkornbrot'), 'Scheibe 50');
    expect(first('Toastbrot Weizen'), 'Scheibe 25');
    expect(first('Banane roh'), 'Stück 120');
    expect(first('Hühnerei roh'), 'Stück 55');
    expect(first('Gouda 48 % Fett i. Tr.'), 'Scheibe 30');
    expect(first('Butter mild gesäuert'), 'TL 5');
    expect(first('Joghurt mild, mit Fruchtzubereitung'), 'Becher 150');
    expect(first('Mineralwasser', isDrink: true), 'Glas 200');
    expect(first('Rum 40 Vol.-%', isDrink: true), 'Glas 20');
    expect(first('Reis poliert, roh'), 'Portion 60');
    expect(first('Reis poliert, gekocht'), 'Portion 180');
  });

  test('ähnliche Wörter führen nicht in die Irre', () {
    expect(first('Haferbrei'), isNull);
    expect(first('Schwein Schnitzel'), isNull);
    expect(first('Apfel getrocknet'), isNull);
    expect(first('Hühnerei Eigelb, roh'), isNull);
    expect(first('Erdnussbutter'), 'EL 15');
    expect(first('Butterkäse mind. 50 % Fett i. Tr.'), 'Scheibe 30');
    expect(first('Butter Keks'), 'Stück 10');
    expect(first('Apfelstrudel'), 'Stück 100');
    expect(first('Kartoffelpüree mit Butter'), isNull);
    expect(first('Brokkoli roh'), isNull);
    expect(first('Tomaten-Paprikasalat mit Essigmarinade'), isNull);
    expect(first('Eier-Frischteigwaren Ravioli'), isNull);
    expect(first('Schwein Nuss'), isNull);
    expect(first('Fruchtsaftschorle Apfel', isDrink: true), 'Glas 200');
    expect(first('Cornflakes mit Sojadrink', isDrink: true), isNull);
  });

  test('BLS-Treffer beginnt mit dem üblichen Maß statt 100 g', () {
    final oil = FoodProduct.bls(
      BLSFood(code: 'Q120000', name: 'Olivenöl', per100g: NutrientValues({Nutrient.kcal: 900})),
    );
    expect(oil.defaultGrams, 10);
    expect(oil.item(grams: 20).amountLabel, '2 × EL (20 g)');
    expect(oil.measures.map((measure) => measure.name), ['EL', 'TL']);
    final broccoli = FoodProduct.bls(
      BLSFood(code: 'G310100', name: 'Brokkoli roh', per100g: NutrientValues({Nutrient.kcal: 30})),
    );
    expect(broccoli.defaultGrams, 100);
    expect(broccoli.measures, isEmpty);
  });
}
