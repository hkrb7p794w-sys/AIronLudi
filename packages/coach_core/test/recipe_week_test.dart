// Wochenmenü vor den Rezepten, Meal-Prep-Reste, Gericht tauschen und Mengen wie beim Kochen (Erweiterung ohne
// Swift-Gegenstück, docs/decisions.md „Wochenrezepte: erst das Menü“).
import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

const monday = CalendarDay(2026, 11, 2);

RecipeDayTarget target(CalendarDay day, {double kcal = 2000}) => RecipeDayTarget(
  day: day,
  sessions: const [],
  dayType: DayType.moderate,
  kcal: kcal,
  protein: 120,
  carbs: 250,
  fat: 60,
);

/// Zutat mit Testnamen, damit kein BLS-Eintrag die Werte ersetzt.
MealItem item(String name, double grams, {double kcal = 200, double protein = 10, Portion? portion, String? group}) =>
    MealItem(
      name: name,
      grams: grams,
      source: MealItemSource.ai,
      per100g: NutrientValues({Nutrient.kcal: kcal, Nutrient.protein: protein}),
      portion: portion,
      group: group,
    );

Recipe recipe(String title, MealCategory meal, {double grams = 300, String ingredient = 'Testzutat'}) => Recipe(
  meal: meal,
  title: title,
  minutes: 20,
  ingredients: [item(ingredient, grams, group: 'gemuese')],
  steps: const ['Kochen.'],
);

WeeklyRecipePlan plan(Map<CalendarDay, List<Recipe>> days) => WeeklyRecipePlan(
  created: DateTime(2026, 11, 1),
  days: [for (final entry in days.entries) RecipeDay(day: entry.key, recipes: entry.value, scale: 1)],
  source: 'Test',
  notes: [],
);

Map<String, Object?> dishJson(String title, {String meal = 'abendessen', double grams = 300, double kcal = 200}) => {
  'titel': title,
  'mahlzeit': meal,
  'minuten': 15,
  'zubereitung': ['Kochen.'],
  'zutaten': [
    {
      'name': 'Testzutat $title',
      'menge_g': grams,
      'naehrwerte_100g': {'kcal': kcal, 'protein_g': 10},
    },
  ],
};

void main() {
  group('Wochenmenü', () {
    final targets = [target(monday), target(monday.adding(1))];

    test('liest nur angefragte Tage, Gerichte mit Titel und höchstens sechs Hauptzutaten', () {
      final menu = WeeklyMenu.parse(
        JsonValue({
          'tage': [
            {
              'datum': monday.iso,
              'gerichte': [
                {
                  'mahlzeit': 'abendessen',
                  'titel': 'Linsen-Dal',
                  'hauptzutaten': ['Linsen', 'Spinat', '', 'A', 'B', 'C', 'D', 'E'],
                },
                {'mahlzeit': 'snack', 'titel': ' '},
                {'mahlzeit': 'unbekannt', 'titel': 'Joghurt mit Beeren'},
              ],
            },
            {
              'datum': '2030-01-01',
              'gerichte': [
                {'titel': 'X'},
              ],
            },
          ],
        }),
        targets: targets,
      )!;
      expect(menu.days.keys, [monday]);
      final dishes = menu.days[monday]!;
      expect(dishes.map((dish) => dish.title), ['Linsen-Dal', 'Joghurt mit Beeren']);
      expect(dishes.first.ingredients, ['Linsen', 'Spinat', 'A', 'B', 'C', 'D']);
      expect(dishes.last.meal, MealCategory.other);
      expect(WeeklyMenu.parse(const JsonValue(<String, Object?>{}), targets: targets), isNull);
      expect(WeeklyMenu.parse(JsonValue({'tage': <Object?>[]}), targets: targets), isNull);
    });

    test('Zeilen je Tag und Zutaten der Woche, die häufigsten zuerst', () {
      final menu = WeeklyMenu({
        monday: const [
          MenuDish(meal: MealCategory.breakfast, title: 'Porridge', ingredients: ['Haferflocken', 'Apfel']),
          MenuDish(meal: MealCategory.dinner, title: 'Linsen-Dal', ingredients: ['Linsen', 'Spinat']),
        ],
        monday.adding(1): const [
          MenuDish(meal: MealCategory.lunch, title: 'Linsen-Dal', ingredients: ['linsen', 'Spinat']),
          MenuDish(meal: MealCategory.snack, title: 'Skyr', ingredients: []),
        ],
      });
      expect(menu.lines([monday.adding(1)]), [
        '2026-11-03 Mittagessen: Linsen-Dal (Hauptzutaten: linsen, Spinat)',
        '2026-11-03 Snack: Skyr',
      ]);
      expect(menu.ingredients, ['Linsen', 'Spinat', 'Haferflocken', 'Apfel']);
    });

    test('Eingabe: wie die Rezepte ohne Belege, dazu der bisherige Plan', () {
      final recipeInput = RecipePlanner.input(
        days: targets,
        preferences: RecipePreferences(),
        diet: Diet.vegetarian,
        goal: 'Gewicht halten',
        gaps: const [],
        favorites: const ['Skyr'],
        pantry: const ['Reis'],
      );
      expect(recipeInput['pantry'], ['Reis']);
      expect(recipeInput.containsKey('menue'), isFalse);
      final input = WeeklyMenu.input(recipeInput: recipeInput, avoid: List.generate(50, (i) => 'Gericht $i'));
      expect(input.containsKey('evidence'), isFalse);
      expect(input['diet'], 'vegetarisch');
      expect(input['pantry'], ['Reis']);
      expect((input['vermeiden']! as List).length, WeeklyMenu.maxAvoid);
      expect(WeeklyMenu.input(recipeInput: recipeInput, avoid: const []).containsKey('vermeiden'), isFalse);
    });

    test('Rezepte bekommen das Menü ihrer Tage und die Zutaten der Woche', () {
      final input = RecipePlanner.input(
        days: targets,
        preferences: RecipePreferences(),
        diet: Diet.omnivore,
        goal: 'Gewicht halten',
        gaps: const [],
        favorites: const [],
        menu: const ['2026-11-02 Abendessen: Linsen-Dal'],
        weekIngredients: const ['Linsen'],
      );
      expect(input['menue'], ['2026-11-02 Abendessen: Linsen-Dal']);
      expect(input['wochenzutaten'], ['Linsen']);
    });

    test('Titel des Plans eindeutig (auch Reste)', () {
      final value = plan({
        monday: [recipe('Linsen-Dal', MealCategory.dinner)],
        monday.adding(1): [recipe('Linsen-Dal (Rest)', MealCategory.lunch), recipe('Ofengemüse', MealCategory.dinner)],
      });
      expect(WeeklyMenu.titles(value), ['Linsen-Dal', 'Ofengemüse']);
      expect(WeeklyMenu.titles(null), isEmpty);
    });
  });

  group('Meal-Prep-Reste', () {
    test('Schlüssel ohne Klammern, „Rest“ und „vom Vortag“', () {
      expect(RecipeLeftovers.key('Linsen-Dal (Rest vom Vortag)'), 'linsen-dal');
      expect(RecipeLeftovers.key('Reste: Linsen-Dal'), 'linsen-dal');
      expect(RecipeLeftovers.key('Linsen-Dal vom Vortag'), 'linsen-dal');
      expect(RecipeLeftovers.key('  Linsen-Dal  '), 'linsen-dal');
    });

    test('Mittagessen übernimmt das Abendessen vom Vortag, skaliert auf seine Energie', () {
      final dinner = recipe('Linsen-Dal', MealCategory.dinner, grams: 400, ingredient: 'Testlinsen');
      final value = plan({
        monday: [dinner],
        monday.adding(1): [
          // 300 g × 200 kcal/100 g = 600 kcal; das Abendessen hat 800 kcal → Faktor 0,75.
          recipe('Linsen-Dal (Rest)', MealCategory.lunch, grams: 300, ingredient: 'Andere Zutat'),
          recipe('Ofengemüse', MealCategory.dinner),
        ],
        // Kein Folgetag im Plan: nichts zu verknüpfen.
        monday.adding(3): [recipe('Ofengemüse', MealCategory.dinner)],
      });
      expect(RecipeLeftovers.link(value), 1);
      final lunch = value.day(monday.adding(1))!.recipes.first;
      expect(lunch.meal, MealCategory.lunch);
      expect(lunch.title, 'Linsen-Dal');
      expect(lunch.ingredients.single.name, 'Testlinsen');
      expect(lunch.ingredients.single.grams, 300);
      expect(lunch.id, isNot(dinner.id));
      expect(lunch.steps.single, contains('Rest vom Vorabend'));
      // Das Abendessen bleibt unverändert.
      expect(value.day(monday)!.recipes.single.ingredients.single.grams, 400);
      // Noch einmal verknüpfen (fehlende Tage ergänzt): Der Rest bleibt derselbe, samt ID.
      expect(RecipeLeftovers.link(value), 1);
      expect(value.day(monday.adding(1))!.recipes.first.id, lunch.id);
    });

    test('ohne gleichen Titel bleibt alles, wie es ist', () {
      final value = plan({
        monday: [recipe('Linsen-Dal', MealCategory.dinner)],
        monday.adding(1): [recipe('Nudelsalat', MealCategory.lunch)],
      });
      expect(RecipeLeftovers.link(value), 0);
      expect(value.day(monday.adding(1))!.recipes.single.title, 'Nudelsalat');
    });
  });

  group('Gericht tauschen', () {
    final dinner = recipe('Linsen-Dal', MealCategory.dinner, grams: 400);
    WeeklyRecipePlan week() => plan({
      monday: [recipe('Porridge', MealCategory.breakfast, ingredient: 'Testhafer'), dinner],
      monday.adding(1): [
        RecipeLeftovers.leftover(dinner, kcal: 600),
        recipe('Ofengemüse', MealCategory.dinner, ingredient: 'Testbrokkoli', grams: 500),
      ],
    });

    test('Eingabe: Ziel des Gerichts, Plan meiden, Einkauf der Woche nutzen', () {
      final input = RecipeSwap.input(
        recipe: dinner,
        plan: week(),
        diet: Diet.vegan,
        preferences: RecipePreferences(allergens: {Allergen.soy}, maxMinutes: 25),
        pantry: const ['Reis'],
        favorites: const ['Tofu'],
        offers: const ['Brokkoli · 0,99 € (Lidl)'],
      );
      expect(input['mahlzeit'], 'abendessen');
      expect(input['kcal'], 800);
      expect(input['protein_g'], 40);
      expect(input['diet'], 'vegan');
      expect(input['allergens'], ['Soja']);
      expect(input['maxMinutes'], 25);
      expect(input['vermeiden'], ['Porridge', 'Linsen-Dal', 'Ofengemüse']);
      // Größte Mengen zuerst.
      expect(input['einkauf'], ['Testzutat', 'Testbrokkoli', 'Testhafer']);
      expect(input['angebote'], ['Brokkoli · 0,99 € (Lidl)']);
      expect(input['pantry'], ['Reis']);
    });

    test('Vorschläge: geprüft, ohne Gerichte des Plans, auf die Energie skaliert', () {
      final result = RecipeSwap.suggestions(
        JsonValue({
          'gerichte': [
            dishJson('Ofengemüse'),
            dishJson('Chili sin Carne', grams: 200),
            dishJson('Hähnchen-Curry'),
            dishJson('Gemüsepfanne', meal: 'snack', grams: 400),
            dishJson('Bowl'),
          ],
        }),
        replacing: dinner,
        plan: week(),
        diet: Diet.vegetarian,
        allergens: const {},
      );
      expect(result.recipes.map((recipe) => recipe.title), ['Chili sin Carne', 'Gemüsepfanne', 'Bowl']);
      // 200 g à 200 kcal = 400 kcal → 800 kcal (Faktor 1,6 ist die Obergrenze von „Was jetzt?“: 640 kcal).
      expect(result.recipes.first.totals[Nutrient.kcal], 640);
      expect(result.recipes[1].totals[Nutrient.kcal], 800);
      expect(result.recipes.every((recipe) => recipe.meal == MealCategory.dinner), isTrue);
      expect(result.notes.single, contains('Hähnchen-Curry'));
    });

    test('ersetzt das Gericht und seinen Rest am Folgetag', () {
      final value = week();
      final replacement = recipe('Chili sin Carne', MealCategory.snack, grams: 400, ingredient: 'Testbohnen');
      expect(RecipeSwap.replace(value, recipeId: dinner.id, recipe: replacement), isTrue);
      final monDinner = value.day(monday)!.recipes.last;
      expect(monDinner.title, 'Chili sin Carne');
      expect(monDinner.meal, MealCategory.dinner);
      final tuesdayLunch = value.day(monday.adding(1))!.recipes.first;
      expect(tuesdayLunch.title, 'Chili sin Carne');
      expect(tuesdayLunch.ingredients.single.name, 'Testbohnen');
      expect(tuesdayLunch.totals[Nutrient.kcal], 600);
      // Das andere Abendessen bleibt.
      expect(value.day(monday.adding(1))!.recipes.last.title, 'Ofengemüse');
      expect(RecipeSwap.replace(value, recipeId: 'gibt es nicht', recipe: replacement), isFalse);
    });

    test('ein Mittagessen tauschen lässt das Abendessen vom Vortag in Ruhe', () {
      final value = week();
      final lunch = value.day(monday.adding(1))!.recipes.first;
      expect(RecipeSwap.replace(value, recipeId: lunch.id, recipe: recipe('Bowl', MealCategory.lunch)), isTrue);
      expect(value.day(monday)!.recipes.last.title, 'Linsen-Dal');
      expect(value.day(monday.adding(1))!.recipes.first.title, 'Bowl');
    });
  });

  group('Mengen wie beim Kochen', () {
    test('Stück und Löffel auf halbe Einheiten, sonst Gramm', () {
      expect(RecipeAmounts.label(item('Testei', 120, portion: const Portion('Ei', 50))), '2½ Ei (120 g)');
      expect(RecipeAmounts.label(item('Testöl', 10, portion: const Portion('EL', 10))), '1 EL (10 g)');
      expect(RecipeAmounts.label(item('Testsalz', 1, portion: const Portion('Prise', 1))), '1 Prise (1 g)');
      expect(RecipeAmounts.label(item('Testzimt', 1, portion: const Portion('TL', 3))), '½ TL (1 g)');
      expect(RecipeAmounts.label(item('Testreis', 75)), '75 g');
      final drink = item('Testmilch', 200)..isDrink = true;
      expect(RecipeAmounts.label(drink), '200 ml');
    });

    test('kleine Mengen bleiben beim Skalieren klein', () {
      final scaled = RecipePlanner.scaledItems([item('Testsalz', 2), item('Testöl', 8), item('Testreis', 72)], 1.2);
      expect([for (final entry in scaled) entry.grams], [2, 10, 85]);
      expect(RecipePlanner.scaledItems([item('Testsalz', 1)], 0.75).single.grams, 1);
    });
  });

  group('Protein und Einkauf in Stück', () {
    test('Hinweis, wenn ein Tag deutlich unter dem Proteinziel liegt', () {
      // 300 g à 10 g Protein je 100 g = 30 g; Ziel 120 g.
      final value =
          plan({
              monday: [recipe('Gemüsepfanne', MealCategory.dinner)],
              monday.adding(1): [
                Recipe(
                  meal: MealCategory.dinner,
                  title: 'Linsen',
                  minutes: 20,
                  ingredients: [item('Testlinsen', 500, protein: 25)],
                  steps: const [],
                ),
              ],
            })
            ..notes = [
              'Alter Hinweis',
              'Montag: ca. 10 statt 120 g Protein – Proteinquelle vergrößern oder eine eiweißreiche Beilage ergänzen.',
            ];
      final targets = [target(monday), target(monday.adding(1)), target(monday.adding(2))];
      expect(RecipeChecks.protein(value, targets), [
        'Montag: ca. 30 statt 120 g Protein – Proteinquelle vergrößern oder eine eiweißreiche Beilage ergänzen.',
      ]);
      expect(RecipeChecks.isProteinNote(RecipeChecks.protein(value, targets).single), isTrue);
      expect(RecipeChecks.refreshed(value, targets), [
        'Alter Hinweis',
        'Montag: ca. 30 statt 120 g Protein – Proteinquelle vergrößern oder eine eiweißreiche Beilage ergänzen.',
      ]);
    });

    test('Einkaufsliste zählt Stück, aber keine Löffel', () {
      final value = plan({
        monday: [
          Recipe(
            meal: MealCategory.breakfast,
            title: 'Rührei',
            minutes: 10,
            ingredients: [
              item('Testei', 120, portion: const Portion('Ei', 60)),
              item('Testöl', 10, portion: const Portion('EL', 10)),
            ],
            steps: const [],
          ),
        ],
        monday.adding(1): [
          Recipe(
            meal: MealCategory.breakfast,
            title: 'Omelett',
            minutes: 10,
            ingredients: [item('Testei', 130)],
            steps: const [],
          ),
        ],
      });
      final list = RecipePlanner.shoppingList(value, servings: 2);
      final eggs = list.firstWhere((entry) => entry.name == 'Testei');
      // (120 + 130) × 2 = 500 g → 500 / 60 = 8,3 → 9 Eier.
      expect(eggs.grams, 500);
      expect(eggs.portion, const Portion('Ei', 60));
      expect(eggs.count, 9);
      final oil = list.firstWhere((entry) => entry.name == 'Testöl');
      expect(oil.portion, isNull);
      expect(oil.count, isNull);
      // Knapp über einem Vielfachen: nicht gleich ein Stück mehr.
      expect(const ShoppingItem(name: 'x', grams: 122, portion: Portion('Ei', 60)).count, 2);
    });
  });
}
