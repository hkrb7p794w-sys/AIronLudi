import 'dart:math' as math;

import 'package:collection/collection.dart';

import '../calendar/calendar_day.dart';
import '../json/json_value.dart';
import '../l10n/l10n.dart';
import '../profile/week_schedule.dart';
import '../util/german_format.dart';
import 'grocery_offers.dart';
import 'meal.dart';
import 'meal_category.dart';
import 'meal_planning.dart';
import 'nutrient.dart';
import 'nutrition_settings.dart';
import 'recipe_plan.dart';

/// Ein geplantes Gericht im Wochenmenü: nur Mahlzeit, Titel und Hauptzutaten.
final class MenuDish {
  const MenuDish({required this.meal, required this.title, required this.ingredients});

  final MealCategory meal;
  final String title;
  final List<String> ingredients;

  @override
  bool operator ==(Object other) =>
      other is MenuDish &&
      other.meal == meal &&
      other.title == title &&
      const ListEquality<String>().equals(other.ingredients, ingredients);

  @override
  int get hashCode => Object.hash(meal, title, Object.hashAll(ingredients));

  @override
  String toString() => 'MenuDish(${meal.rawValue}: $title)';
}

/// Wochenmenü (Worker-Aufgabe `weekly_menu`): erst Titel und Hauptzutaten für den ganzen Zeitraum in einer Anfrage,
/// danach die Rezepte in Teilen. Jeder Teil kennt das Menü – so wiederholt sich nichts, Zutaten werden über die Woche
/// aufgebraucht, und Meal-Prep-Reste passen auch über die Grenzen der Teile.
final class WeeklyMenu {
  const WeeklyMenu(this.days);

  static const task = 'weekly_menu';

  /// Höchstens so viele Gerichte des bisherigen Plans gehen als „diesmal andere“ mit.
  static const maxAvoid = 40;

  /// Höchstens so viele Hauptzutaten der Woche gehen an jeden Teil der Rezepte.
  static const maxIngredients = 40;

  static const _maxDishes = 6;
  static const _maxDishIngredients = 6;

  final Map<CalendarDay, List<MenuDish>> days;

  bool get isEmpty => days.values.every((dishes) => dishes.isEmpty);

  /// Eingabe: dieselbe wie für die Rezepte (ohne Belege) plus die Gerichte des bisherigen Plans.
  static Map<String, Object?> input({required Map<String, Object?> recipeInput, required List<String> avoid}) => {
    for (final entry in recipeInput.entries)
      if (entry.key != 'evidence') entry.key: entry.value,
    if (avoid.isNotEmpty) 'vermeiden': avoid.take(maxAvoid).toList(),
  };

  /// Gerichte eines Plans (eindeutig, in Reihenfolge) – für „diesmal andere“ und beim Tauschen.
  static List<String> titles(WeeklyRecipePlan? plan) {
    final seen = <String>{};
    return [
      for (final recipe in plan?.days.expand((day) => day.recipes) ?? const <Recipe>[])
        if (seen.add(RecipeLeftovers.key(recipe.title))) recipe.title,
    ];
  }

  /// Liest die Antwort; nur Tage aus [targets], je Tag Gerichte mit Titel. `null` ohne ein einziges Gericht.
  static WeeklyMenu? parse(JsonValue output, {required List<RecipeDayTarget> targets}) {
    final rawDays = output['tage']?.arrayValue;
    if (rawDays == null) return null;
    final days = <CalendarDay, List<MenuDish>>{};
    for (final target in targets) {
      final raw = rawDays.firstWhereOrNull((day) => day['datum']?.stringValue == target.day.iso);
      final dishes = [
        for (final dish in raw?['gerichte']?.arrayValue ?? const <JsonValue>[])
          if (dish['titel']?.stringValue?.trim() case final title? when title.isNotEmpty)
            MenuDish(
              meal: MealCategory.fromRaw(dish['mahlzeit']?.stringValue) ?? MealCategory.other,
              title: title.length > 60 ? title.substring(0, 60) : title,
              ingredients: [
                for (final item in dish['hauptzutaten']?.arrayValue ?? const <JsonValue>[])
                  if (item.stringValue?.trim() case final name? when name.isNotEmpty && name.length <= 60) name,
              ].take(_maxDishIngredients).toList(),
            ),
      ].take(_maxDishes).toList();
      if (dishes.isNotEmpty) days[target.day] = dishes;
    }
    final menu = WeeklyMenu(days);
    return menu.isEmpty ? null : menu;
  }

  /// Zeilen für die Rezepte der Tage [only]: „2026-11-02 Abendessen: Linsen-Dal (Hauptzutaten: Linsen, Spinat)“.
  List<String> lines(Iterable<CalendarDay> only) => [
    for (final day in only)
      for (final dish in days[day] ?? const <MenuDish>[])
        '${day.iso} ${L10n.inGerman(() => dish.meal.label)}: ${dish.title}'
            '${dish.ingredients.isEmpty ? '' : ' (Hauptzutaten: ${dish.ingredients.join(', ')})'}',
  ];

  /// Alle Hauptzutaten der Woche, jede einmal (in der ersten Schreibweise), die häufigsten zuerst.
  List<String> get ingredients {
    final counts = <String, int>{};
    final names = <String, String>{};
    for (final name in days.values.expand((dishes) => dishes).expand((dish) => dish.ingredients)) {
      final key = name.toLowerCase();
      names.putIfAbsent(key, () => name);
      counts[key] = (counts[key] ?? 0) + 1;
    }
    final keys = counts.keys.toList();
    // Stabil sortiert: bei gleicher Häufigkeit bleibt die Reihenfolge im Menü.
    mergeSort(keys, compare: (a, b) => counts[b]!.compareTo(counts[a]!));
    return [for (final key in keys.take(maxIngredients)) names[key]!];
  }
}

/// Meal-Prep: Das Abendessen wird am nächsten Tag als Mittagessen gegessen. Die Rezepte eines Tages entstehen in
/// verschiedenen Teilen; damit beide Mahlzeiten wirklich dasselbe Gericht sind (gleiche Zutaten, eine Einkaufsmenge),
/// übernimmt das Mittagessen das Rezept des Vorabends, skaliert auf seine eigene Energie.
abstract final class RecipeLeftovers {
  static final _brackets = RegExp(r'\([^)]*\)');
  static final _restWords = RegExp(
    r'\b(reste?|vom vortag|von gestern|leftovers?|from yesterday|from the day before)\b',
  );
  static final _space = RegExp(r'\s+');
  static final _edges = RegExp(r'^[\s:–-]+|[\s:–-]+$');

  /// Vergleichsschlüssel eines Titels: ohne Klammern, „Reste“ und „vom Vortag“, Groß-/Kleinschreibung egal.
  static String key(String title) => title
      .toLowerCase()
      .replaceAll(_brackets, ' ')
      .replaceAll(_restWords, ' ')
      .replaceAll(_edges, '')
      .replaceAll(_space, ' ');

  /// Verknüpft Abendessen und Mittagessen am Folgetag mit gleichem Titel; gibt die Zahl der verknüpften Tage zurück.
  static int link(WeeklyRecipePlan plan) {
    var linked = 0;
    for (final day in plan.days) {
      final next = plan.day(day.day.adding(1));
      if (next == null) continue;
      final dinner = day.recipes.firstWhereOrNull((recipe) => recipe.meal == MealCategory.dinner);
      if (dinner == null) continue;
      final index = next.recipes.indexWhere(
        (recipe) => recipe.meal == MealCategory.lunch && key(recipe.title) == key(dinner.title),
      );
      if (index < 0) continue;
      final lunch = next.recipes[index];
      // Schon verknüpft (z. B. beim Ergänzen fehlender Tage): so lassen, damit Haken und ID bleiben.
      if (!isLeftover(lunch, of: dinner)) {
        next.recipes[index] = leftover(dinner, kcal: lunch.totals[Nutrient.kcal] ?? 0);
      }
      linked++;
    }
    return linked;
  }

  static const leftoverStep = 'Rest vom Vorabend aufwärmen (Rezept dort).';

  /// Ist [lunch] schon der Rest von [dinner] (gleiche Zutaten, Schritt „Rest vom Vorabend“)?
  static bool isLeftover(Recipe lunch, {required Recipe of}) =>
      lunch.steps.length == 1 &&
      lunch.steps.single == leftoverStep &&
      const ListEquality<String>().equals(
        [for (final item in lunch.ingredients) item.name],
        [for (final item in of.ingredients) item.name],
      );

  /// Das Rezept des Vorabends als Mittagessen, auf [kcal] skaliert (in den Grenzen der Rezeptideen).
  static Recipe leftover(Recipe dinner, {required double kcal}) {
    final total = dinner.totals[Nutrient.kcal] ?? 0;
    final factor = total <= 0 || kcal <= 0
        ? 1.0
        : (kcal / total).clamp(RecipePlanner.scaleLower, RecipePlanner.scaleUpper);
    return Recipe(
      meal: MealCategory.lunch,
      title: dinner.title,
      minutes: 5,
      ingredients: factor == 1
          ? [for (final item in dinner.ingredients) item.copy()]
          : RecipePlanner.scaledItems(dinner.ingredients, factor),
      steps: [leftoverStep],
    );
  }
}

/// Ein Gericht im Wochenplan tauschen: drei andere Vorschläge für dieselbe Mahlzeit und dieselbe Energie (Worker-
/// Aufgabe `meal_now`), ohne Gerichte, die schon im Plan stehen, bevorzugt mit Zutaten, die diese Woche ohnehin
/// gekauft werden.
abstract final class RecipeSwap {
  static const task = 'meal_now';

  static Map<String, Object?> input({
    required Recipe recipe,
    required WeeklyRecipePlan plan,
    required Diet diet,
    required RecipePreferences preferences,
    required List<String> pantry,
    required List<String> favorites,
    List<String> offers = const [],
  }) {
    final totals = recipe.totals;
    double rounded(Nutrient nutrient) => math.max(0, (totals[nutrient] ?? 0).roundToDouble());
    final allergens = preferences.allergens.toList()..sort((a, b) => a.rawValue.compareTo(b.rawValue));
    final shopping = RecipePlanner.shoppingList(
      plan,
      servings: 1,
    ).where((item) => item.aisle != ShoppingAisle.spices).toList();
    mergeSort(shopping, compare: (a, b) => b.grams.compareTo(a.grams));
    return {
      'mahlzeit': (recipe.meal == MealCategory.other ? MealCategory.lunch : recipe.meal).rawValue,
      'kcal': rounded(Nutrient.kcal),
      'protein_g': rounded(Nutrient.protein),
      'carbs_g': rounded(Nutrient.carbs),
      'fat_g': rounded(Nutrient.fat),
      'diet': diet.rawValue,
      'allergens': [for (final allergen in allergens) allergen.germanLabel],
      'dislikes': preferences.dislikes.length > 200 ? preferences.dislikes.substring(0, 200) : preferences.dislikes,
      'maxMinutes': preferences.maxMinutes.toDouble(),
      'pantry': pantry.take(30).toList(),
      'favorites': favorites.take(15).toList(),
      'vermeiden': WeeklyMenu.titles(plan).take(60).toList(),
      'einkauf': [for (final item in shopping.take(40)) item.name],
      if (offers.isNotEmpty) 'angebote': offers.take(GroceryOffers.maxForRecipes).toList(),
    };
  }

  /// Antwort prüfen (Ernährungsweise, Allergene, Nährwerte), auf die Energie des alten Gerichts skalieren; was schon im
  /// Plan steht, fällt weg.
  static ({List<Recipe> recipes, List<String> notes}) suggestions(
    JsonValue output, {
    required Recipe replacing,
    required WeeklyRecipePlan plan,
    required Diet diet,
    required Set<Allergen> allergens,
  }) {
    final notes = <String>[];
    final taken = {for (final title in WeeklyMenu.titles(plan)) RecipeLeftovers.key(title)};
    final kcal = replacing.totals[Nutrient.kcal] ?? 0;
    final recipes = <Recipe>[];
    for (final raw in output['gerichte']?.arrayValue ?? const <JsonValue>[]) {
      final recipe = RecipePlanner.recipe(raw);
      if (recipe == null || !RecipePlanner.accept(recipe, diet: diet, allergens: allergens, notes: notes)) continue;
      if (!taken.add(RecipeLeftovers.key(recipe.title))) continue;
      recipes.add(MealNow.scaled(recipe, kcal)..meal = replacing.meal);
    }
    return (recipes: recipes.take(3).toList(), notes: notes);
  }

  /// Ersetzt [recipeId] im Plan durch [recipe] (gleiche Mahlzeit). War es ein Abendessen, dessen Rest am Folgetag
  /// eingeplant ist, wird der Rest mit getauscht. `false`, wenn das Gericht nicht (mehr) im Plan steht.
  static bool replace(WeeklyRecipePlan plan, {required String recipeId, required Recipe recipe}) {
    for (final day in plan.days) {
      final index = day.recipes.indexWhere((entry) => entry.id == recipeId);
      if (index < 0) continue;
      final old = day.recipes[index];
      day.recipes[index] = recipe..meal = old.meal;
      if (old.meal == MealCategory.dinner) {
        final next = plan.day(day.day.adding(1));
        final rest = next?.recipes.indexWhere(
          (entry) =>
              entry.meal == MealCategory.lunch && RecipeLeftovers.key(entry.title) == RecipeLeftovers.key(old.title),
        );
        if (next != null && rest != null && rest >= 0) {
          next.recipes[rest] = RecipeLeftovers.leftover(recipe, kcal: next.recipes[rest].totals[Nutrient.kcal] ?? 0);
        }
      }
      return true;
    }
    return false;
  }
}

/// Mengen im Rezept so, wie man kocht: „2 Ei (120 g)“, „1½ EL (15 g)“, sonst Gramm bzw. ml.
abstract final class RecipeAmounts {
  static String label(MealItem item) {
    final unit = item.isDrink ? 'ml' : 'g';
    final grams = '${GermanFormat.number(item.grams)} $unit';
    final portion = item.portion;
    if (portion == null || portion.grams <= 0) return grams;
    // Auf halbe Einheiten gerundet: „2½ Ei“ statt „2,4 Ei“; mindestens ½.
    final count = math.max(0.5, (item.grams / portion.grams * 2).roundToDouble() / 2);
    return '${PortionGuess.format(count)} ${portion.label} ($grams)';
  }
}

/// Prüfungen des fertigen Plans, die über die Regeln der Swift-App hinausgehen.
abstract final class RecipeChecks {
  /// Unter diesem Anteil des Proteinziels gibt es einen Hinweis (die Mengen passen nur die Energie an).
  static const proteinShare = 0.85;

  static const _proteinAdvice = 'g Protein – Proteinquelle vergrößern oder eine eiweißreiche Beilage ergänzen.';

  /// Tage, deren Rezepte deutlich weniger Protein liefern als das Tagesziel.
  static List<String> protein(WeeklyRecipePlan plan, List<RecipeDayTarget> targets) => [
    for (final target in targets)
      if (plan.day(target.day) case final day? when day.recipes.isNotEmpty && target.protein > 0)
        if (day.totals[Nutrient.protein] ?? 0 case final protein when protein < proteinShare * target.protein)
          tr('{0}: ca. {1} statt {2} {3}', [
            Weekday.of(target.day).long,
            protein.round(),
            target.protein.round(),
            tr(_proteinAdvice),
          ]),
  ];

  /// Ein Hinweis aus [protein] (beim Neuberechnen ersetzt).
  static bool isProteinNote(String note) => note.endsWith(_proteinAdvice) || note.endsWith(tr(_proteinAdvice));

  /// Hinweise des Plans mit aktuellen Protein-Hinweisen (nach dem Tauschen oder Ergänzen).
  static List<String> refreshed(WeeklyRecipePlan plan, List<RecipeDayTarget> targets) => [
    for (final note in plan.notes)
      if (!isProteinNote(note)) note,
    ...protein(plan, targets),
  ];
}
