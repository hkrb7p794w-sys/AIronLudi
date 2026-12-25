import 'dart:io';

import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

List<String> problems(String name, {Diet diet = Diet.omnivore, Set<Allergen> allergens = const {}}) =>
    RecipePlanner.violations(name, diet: diet, allergens: allergens);

void main() {
  tearDown(() => L10n.language = AppLanguage.german);

  group('Allergene und Ernährungsweise mit englischen Zutaten', () {
    const hits = {
      Allergen.gluten: ['wholewheat bread', 'plain flour', 'rolled oats', 'soy sauce', 'egg noodles', 'pitta'],
      Allergen.lactose: ['semi-skimmed milk', 'double cream', 'grated cheese', 'Greek yoghurt', 'butter'],
      Allergen.nuts: ['chopped walnuts', 'almond milk', 'mixed nuts', 'pesto', 'hazelnut spread'],
      Allergen.peanuts: ['peanut butter', 'roasted peanuts', 'satay sauce'],
      Allergen.egg: ['2 eggs', 'egg yolk', 'mayonnaise', 'meringue'],
      Allergen.soy: ['soy sauce', 'soya milk', 'firm tofu', 'edamame'],
      Allergen.fish: ['smoked salmon', 'tuna', 'cod fillet', 'swordfish', 'fish sauce', 'Worcestershire sauce'],
      Allergen.shellfish: ['king prawns', 'mussels', 'oyster sauce', 'crab sticks', 'squid'],
      Allergen.sesame: ['sesame oil', 'tahini', 'hummus'],
    };
    hits.forEach((allergen, names) {
      for (final name in names) {
        test('$name: ${allergen.rawValue}', () => expect(problems(name, allergens: {allergen}), isNotEmpty));
      }
    });

    const harmless = {
      Allergen.gluten: [
        'rice flour',
        'corn tortillas',
        'gluten-free pasta',
        'vegetable broth',
        'buckwheat',
        'glass noodles',
      ],
      Allergen.lactose: [
        'coconut milk',
        'peanut butter',
        'oat milk',
        'butter beans',
        'butternut squash',
        'lactose-free milk',
      ],
      Allergen.nuts: ['peanuts', 'coconut', 'nutmeg', 'butternut squash', 'doughnut'],
      Allergen.egg: ['eggplant', 'egg-free noodles'],
      Allergen.shellfish: ['oyster mushrooms', 'king oyster mushrooms'],
      Allergen.fish: ['chicken'],
    };
    harmless.forEach((allergen, names) {
      for (final name in names) {
        test('$name ohne ${allergen.rawValue}', () => expect(problems(name, allergens: {allergen}), isEmpty));
      }
    });

    test('Ernährungsweise', () {
      for (final name in ['chicken breast', 'minced beef', 'ham', 'sausages', 'turkey']) {
        expect(problems(name, diet: Diet.vegetarian), ['Fleisch'], reason: name);
        expect(problems(name, diet: Diet.vegan), ['Fleisch'], reason: name);
      }
      for (final name in ['prawns', 'trout']) {
        expect(problems(name, diet: Diet.vegetarian), ['Fisch'], reason: name);
        expect(problems(name, diet: Diet.pescetarian), isEmpty, reason: name);
      }
      expect(problems('honey', diet: Diet.vegan), ['Honig']);
      expect(problems('lactose-free milk', diet: Diet.vegan), ['Milchprodukte']);
      for (final name in [
        'soya mince',
        'veggie sausages',
        'fermented black beans',
        'tamarind paste',
        'coconut milk',
        'peanut butter',
        'chickpeas',
        'honeydew melon',
      ]) {
        expect(problems(name, diet: Diet.vegan), isEmpty, reason: name);
      }
    });

    test('Der deutsche Name im Feld „suchbegriff“ zählt mit', () {
      final recipe = RecipePlanner.recipe(
        JsonValue(const {
          'titel': 'Crunchy bowl',
          'mahlzeit': 'mittagessen',
          'zutaten': [
            {
              'name': 'crunchy topping',
              'suchbegriff': 'Erdnüsse, geröstet',
              'menge_g': 30,
              'naehrwerte_100g': {'kcal': 600},
            },
          ],
        }),
      )!;
      expect(RecipePlanner.recipeViolations(recipe, diet: Diet.omnivore, allergens: {Allergen.peanuts}), ['Erdnüsse']);
    });
  });

  test('Englische Mengen werden zu den gespeicherten Portionen', () {
    expect(PortionGuess.fromAmountText('2 slices', grams: 60), const Portion('Scheibe', 30));
    expect(PortionGuess.fromAmountText('1 large egg (60 g)', grams: 60), const Portion('Ei', 60));
    expect(PortionGuess.fromAmountText('a handful', grams: 25), const Portion('Handvoll', 25));
    expect(PortionGuess.fromAmountText('half an avocado', grams: 70)?.grams, 140);
    expect(PortionGuess.fromAmountText('150 g', grams: 150), isNull);
  });

  test('Abteilungen der Einkaufsliste', () {
    expect(ShoppingAisle.of(name: 'wholemeal bread', group: 'vollkorn'), ShoppingAisle.bakery);
    expect(ShoppingAisle.of(name: 'olive oil', group: null), ShoppingAisle.spices);
    expect(ShoppingAisle.of(name: 'frozen peas', group: null), ShoppingAisle.frozen);
  });

  test('Der Chat ordnet englische Fragen zu', () {
    Set<ChatTopic> topics(String question) => ChatRouter.topics(question: question, history: const []);
    expect(topics('Grundsätzlich alles gut'), isNot(contains(ChatTopic.endurance)));
    L10n.language = AppLanguage.english;
    expect(topics('How was my sleep this week?'), contains(ChatTopic.recovery));
    expect(topics('Should I train hard today?'), contains(ChatTopic.recovery));
    expect(topics('How much should I eat today?'), contains(ChatTopic.nutrition));
    expect(topics('How was my last long run?'), contains(ChatTopic.endurance));
    expect(topics('Why did my bench press stall?'), contains(ChatTopic.strength));
    expect(ChatRouter.isFollowUp('And what about tomorrow if the weather is bad?'), isTrue);
  });

  test('Meldungen des Workers auf Englisch, unbekannte bleiben', () {
    expect(WorkerErrors.text('Bitte anmelden.'), 'Bitte anmelden.');
    L10n.language = AppLanguage.english;
    expect(WorkerErrors.text('Bitte anmelden.'), 'Please sign in.');
    expect(
      WorkerErrors.text('Zu viele Fehlversuche. Bitte in 15 Minuten erneut versuchen.'),
      'Too many failed attempts. Please try again in 15 minutes.',
    );
    expect(WorkerErrors.text('Etwas ganz Neues'), 'Etwas ganz Neues');
  });

  test('Jede feste Meldung im Worker hat eine englische Fassung', () {
    L10n.language = AppLanguage.english;
    final folder = Directory('../../worker/src');
    final pattern = RegExp(
      r'(?:error: |Error\(\s*\d+,\s*(?:"[a-z_]+",\s*)?|(?:fail|bad|error)\(\s*\d+,\s*(?:"[a-z_]+",\s*)?)"([^"]+)"',
    );
    final joined = RegExp(r'"\s*\+\s*"');
    const technical = {
      'claude_unavailable',
      'grant_type mit code bzw. refresh_token fehlt',
      'Nur GET',
      'Nur POST',
      'Nur GET, PUT oder DELETE',
      'Nur PUT oder DELETE',
      'Nur GET oder DELETE',
    };
    final missing = <String>{};
    var count = 0;
    for (final file in folder.listSync().whereType<File>().where((file) => file.path.endsWith('.ts'))) {
      for (final match in pattern.allMatches(file.readAsStringSync().replaceAll(joined, ''))) {
        final text = match[1]!;
        count++;
        if (!technical.contains(text) && WorkerErrors.text(text) == text) missing.add(text);
      }
    }
    expect(count, greaterThan(100));
    expect(missing, isEmpty);
  });
}
