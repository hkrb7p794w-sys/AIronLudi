import '../calendar/calendar_day.dart';
import '../json/json_value.dart';
import '../l10n/l10n.dart';
import 'bls.dart';
import 'food_search.dart';
import 'household_measures.dart';
import 'meal.dart';
import 'meal_category.dart';
import 'meal_library.dart';
import 'meal_planning.dart';
import 'nutrient.dart';
import 'open_food_facts.dart';
import 'quick_log.dart';

/// Herkunft eines Treffers der Produktsuche.
enum ProductSource {
  own('Eigene'),
  bls('Lebensmittel'),
  openFoodFacts('Markenprodukte');

  const ProductSource(this._label);

  final String _label;
  String get label => tr(_label);
}

/// Treffer der Produktsuche: eigenes Lebensmittel, BLS-Eintrag oder Produkt aus Open Food Facts.
final class FoodProduct {
  const FoodProduct({
    required this.id,
    required this.name,
    required this.source,
    required this.per100g,
    required this.item,
    required this.defaultGrams,
    this.brand,
    this.servingGrams,
    this.servingText,
  });

  /// Beginnt mit dem üblichen Haushaltsmaß (1 EL Öl, 1 Scheibe Brot), sonst mit 100 g.
  factory FoodProduct.bls(BLSFood food) {
    final measure = HouseholdMeasures.of(food.name, isDrink: BLS.isDrink(food)).firstOrNull;
    return FoodProduct(
      id: 'bls:${food.code}',
      name: food.title,
      source: ProductSource.bls,
      per100g: food.per100g,
      servingGrams: measure?.grams,
      servingText: measure?.name,
      defaultGrams: measure?.grams ?? 100,
      item: ({double grams = 100}) => food.item(grams: grams)..portion = measure,
    );
  }

  factory FoodProduct.openFoodFacts(OpenFoodFactsProduct product) => FoodProduct(
    id: 'barcode:${product.barcode}',
    name: product.name,
    brand: product.brand,
    source: ProductSource.openFoodFacts,
    per100g: product.per100g,
    servingGrams: product.servingGrams,
    servingText: product.servingText,
    defaultGrams: product.servingGrams ?? 100,
    item: ({double grams = 100}) => product.item(grams: grams),
  );

  /// Bezug ist die ganze Portion: Wer zuletzt nur die Hälfte aß, bekommt nicht künftig die Hälfte vorgeschlagen, und
  /// der Anteil von damals (`plannedGrams`) wandert nicht in den neuen Eintrag.
  factory FoodProduct.own(MealItem food) => FoodProduct._own(MealPortion.restored(food));

  factory FoodProduct._own(MealItem food) => FoodProduct(
    id: 'own:${food.name}',
    name: food.name,
    source: ProductSource.own,
    per100g: food.per100g,
    servingGrams: food.portion?.grams,
    servingText: food.portion?.name,
    // Zuletzt eingetragene Menge.
    defaultGrams: food.grams > 0 ? food.grams : food.portion?.grams ?? 100,
    item: ({double grams = 100}) => food.copy()
      ..id = newUuid()
      ..grams = grams,
  );

  final String id;
  final String name;
  final String? brand;
  final ProductSource source;
  final NutrientValues per100g;

  /// Portion laut Packung bzw. eigenem Eintrag (g), z. B. 45 g für einen Riegel.
  final double? servingGrams;
  final String? servingText;

  /// Menge für „+“: zuletzt gegessen (eigene), Packungsportion (Markenprodukte), Haushaltsmaß (BLS), sonst 100 g.
  final double defaultGrams;

  /// Position für die Mahlzeit mit dieser Menge.
  final MealItem Function({double grams}) item;

  /// Haushaltsmaße zum Lebensmittel (EL, Scheibe, Stück …).
  List<Portion> get measures => HouseholdMeasures.ofItem(item(grams: 1));

  String get title {
    final shown = source == ProductSource.own ? tr(name) : name;
    return brand == null ? shown : '$shown ($brand)';
  }

  String? get servingLabel => switch (servingText) {
    final text? when source != ProductSource.openFoodFacts => Portion(text, servingGrams ?? 0).label,
    final text => text,
  };

  /// Nährwert für [grams] Gramm.
  double? amount(Nutrient nutrient, double grams) => switch (per100g[nutrient]) {
    final value? => value * grams / 100,
    null => null,
  };
}

/// Filter der Produktsuche: Herkunft und zwei schnelle Nährwert-Filter (je 100 g).
final class ProductFilter {
  const ProductFilter({this.sources = const {}, this.highProtein = false, this.lowCalorie = false});

  /// Leer = alle Herkünfte.
  final Set<ProductSource> sources;

  /// Mindestens 15 g Protein je 100 g.
  final bool highProtein;

  /// Höchstens 100 kcal je 100 g.
  final bool lowCalorie;

  static const proteinMinimum = 15.0;
  static const kilocaloriesMaximum = 100.0;

  bool includes(ProductSource source) => sources.isEmpty || sources.contains(source);

  bool matches(FoodProduct product) {
    if (!includes(product.source)) return false;
    if (highProtein && (product.per100g[Nutrient.protein] ?? 0) < proteinMinimum) return false;
    if (lowCalorie && (product.per100g[Nutrient.kcal] ?? double.infinity) > kilocaloriesMaximum) return false;
    return true;
  }

  ProductFilter copyWith({Set<ProductSource>? sources, bool? highProtein, bool? lowCalorie}) => ProductFilter(
    sources: sources ?? this.sources,
    highProtein: highProtein ?? this.highProtein,
    lowCalorie: lowCalorie ?? this.lowCalorie,
  );
}

/// Ganze Mahlzeit als Treffer: Favorit, eigenes Rezept (eine Portion) oder frühere Mahlzeit.
final class MealHit {
  const MealHit({required this.title, required this.items, this.recipe, this.favorite = false});

  final String title;
  final List<MealItem> items;

  /// Eigenes Rezept: Eintragen verringert dessen Vorrat.
  final OwnRecipe? recipe;
  final bool favorite;

  String get label => recipe != null ? tr('Rezept') : (favorite ? tr('Favorit') : tr('Mahlzeit'));
}

/// Produktsuche über eigene Lebensmittel, den BLS (offline) und Open Food Facts (online, Markenprodukte).
abstract final class ProductSearch {
  /// Vorschläge ohne Suchbegriff: einzelne Lebensmittel, die um diese Zeit (gleiche Mahlzeit) am häufigsten gegessen
  /// wurden, mit der zuletzt gegessenen Menge; aufgefüllt mit dem Häufigsten der anderen Mahlzeiten. Wasser zählt nicht.
  static List<MealItem> picks(
    List<MealEntry> entries, {
    required MealCategory category,
    required CalendarDay today,
    int lookbackDays = 60,
    int limit = 8,
  }) {
    final start = today.adding(-lookbackDays);
    ({int count, DateTime last, MealItem item}) merge(
      ({int count, DateTime last, MealItem item})? old,
      MealEntry entry,
      MealItem item,
    ) => old == null
        ? (count: 1, last: entry.date, item: item)
        : (
            count: old.count + 1,
            last: entry.date.isAfter(old.last) ? entry.date : old.last,
            item: entry.date.isAfter(old.last) ? item : old.item,
          );
    final same = <String, ({int count, DateTime last, MealItem item})>{};
    final other = <String, ({int count, DateTime last, MealItem item})>{};
    for (final entry in entries) {
      if (entry.day < start || entry.day > today) continue;
      for (final item in entry.items) {
        if (item.name.trim().isEmpty || item.grams <= 0 || FoodSearch.normalized(item.name) == 'wasser') continue;
        final key = FoodSearch.normalized(item.name);
        final groups = entry.category == category ? same : other;
        groups[key] = merge(groups[key], entry, item);
      }
    }
    int byUse(({int count, DateTime last, MealItem item}) a, ({int count, DateTime last, MealItem item}) b) {
      final byCount = b.count.compareTo(a.count);
      return byCount != 0 ? byCount : b.last.compareTo(a.last);
    }

    final ranked = [...(same.values.toList()..sort(byUse)), ...(other.values.toList()..sort(byUse))];
    final seen = <String>{};
    return [
      for (final group in ranked)
        if (seen.add(FoodSearch.normalized(group.item.name))) group.item,
    ].take(limit).toList();
  }

  /// Open Food Facts erst ab drei Zeichen (Suchanfragen sind dort auf etwa 10 je Minute begrenzt).
  static const onlineMinimumLength = 3;

  /// Länder mit eigener Unterdomäne; Großbritannien heißt dort `uk`.
  static const _countries = {
    'DE',
    'AT',
    'CH',
    'US',
    'IE',
    'AU',
    'NZ',
    'CA',
    'FR',
    'IT',
    'ES',
    'PT',
    'NL',
    'BE',
    'LU',
    'DK',
    'SE',
    'NO',
    'FI',
    'PL', //
  };

  static String get _host => switch (L10n.country) {
    'GB' => 'uk',
    final country? when _countries.contains(country) => country.toLowerCase(),
    _ => L10n.pick(german: 'de', english: 'world'),
  };

  /// Suche bei Open Food Facts, Produkte aus dem eigenen Land zuerst (Unterdomäne), nur benötigte Felder.
  static Uri searchUri(String query, {int pageSize = 24}) => Uri.https('$_host.openfoodfacts.org', '/cgi/search.pl', {
    'search_terms': query.trim(),
    'search_simple': '1',
    'action': 'process',
    'json': '1',
    'page_size': '$pageSize',
    'fields': OpenFoodFacts.fields,
  });

  /// Volltextsuche von Open Food Facts („Search-a-licious“, `search.openfoodfacts.org`): schnell, findet auch
  /// Marken wie „Nutella“ zuverlässig. Namen in der Sprache der App bevorzugt (`langs`), nur benötigte Felder.
  static Uri fullTextUri(String query, {int pageSize = 24}) => Uri.https('search.openfoodfacts.org', '/search', {
    'q': query.trim(),
    'langs': L10n.pick(german: 'de,en', english: 'en,de'),
    'page_size': '$pageSize',
    'fields': OpenFoodFacts.fields,
  });

  /// Produkte der Antwort (`products` der klassischen Suche bzw. `hits` von Search-a-licious); ohne Kalorienangabe
  /// oder Barcode fallen sie weg, Doppelte (gleicher Barcode) einmal.
  static List<OpenFoodFactsProduct> searchResults(JsonValue json) {
    final seen = <String>{};
    return [
      for (final product in json['products']?.arrayValue ?? json['hits']?.arrayValue ?? const <JsonValue>[])
        if (product['code']?.stringValue case final code? when code.isNotEmpty && seen.add(code))
          ?OpenFoodFacts.product(JsonValue({'status': 1, 'product': product.raw}), barcode: code),
    ];
  }

  /// Durchsuchbare Mahlzeiten: Favoriten, eigene Rezepte, dann frühere Mahlzeiten aus mehreren Lebensmitteln (neueste
  /// zuerst); je Titel eine.
  static List<MealHit> mealHits({
    required List<FavoriteMeal> favorites,
    required List<OwnRecipe> recipes,
    required List<MealEntry> entries,
  }) {
    final seen = <String>{};
    bool fresh(String title) => seen.add(FoodSearch.normalized(title));
    final history = [
      for (final entry in entries)
        if (entry.items.length > 1) entry,
    ]..sort((a, b) => b.date.compareTo(a.date));
    return [
      for (final favorite in favorites)
        if (favorite.items.isNotEmpty && fresh(favorite.title))
          MealHit(title: favorite.title, items: favorite.items, favorite: true),
      for (final recipe in recipes)
        if (recipe.totalGrams > 0 && fresh(recipe.name))
          MealHit(title: recipe.name, items: [recipe.item()], recipe: recipe),
      for (final entry in history)
        if (fresh(entry.title))
          MealHit(title: entry.title, items: [for (final item in entry.items) MealPortion.restored(item)]),
    ];
  }

  /// Ohne Suchbegriff nur Favoriten und Rezepte, sonst alle, in deren Titel jedes Wort vorkommt.
  static List<MealHit> meals(String query, {required List<MealHit> hits, int limit = 5}) {
    final words = FoodSearch.words(query);
    return [
      for (final hit in hits)
        if (words.isEmpty ? hit.favorite || hit.recipe != null : words.every(FoodSearch.normalized(hit.title).contains))
          hit,
    ].take(limit).toList();
  }

  /// Berichtigter Suchbegriff bei Tippfehlern, nach eigenen Lebensmitteln und dem BLS.
  static String? corrected(String query, {required List<MealItem> own}) =>
      FoodSearch.corrected(query, [for (final food in own) ...FoodSearch.words(food.name), ...BLS.vocabulary]);

  /// Lokale Treffer (eigene Lebensmittel zuerst, dann BLS), gefiltert.
  static List<FoodProduct> local(String query, {required List<MealItem> own, required ProductFilter filter}) {
    if (FoodSearch.normalized(query).isEmpty) return [];
    final words = FoodSearch.normalized(query).split(' ').where((word) => word.isNotEmpty).toList();
    return [
      if (filter.includes(ProductSource.own))
        // Wortanfang zuerst („Ei“ vor „Reis“), sonst bleibt die Reihenfolge (häufig genutzte vorn).
        for (final atStart in const [true, false])
          for (final food in own)
            if (_nameMatch(food.name, words) == atStart) FoodProduct.own(food),
      if (filter.includes(ProductSource.bls))
        for (final food in BLS.search(query, limit: 30)) FoodProduct.bls(food),
    ].where(filter.matches).toList();
  }

  static bool? _nameMatch(String stored, List<String> words) {
    final matches = [
      for (final name in {stored, tr(stored)}.map(FoodSearch.normalized))
        if (words.every(name.contains)) words.every((word) => ' $name'.contains(' $word')),
    ];
    return matches.isEmpty ? null : matches.contains(true);
  }
}
