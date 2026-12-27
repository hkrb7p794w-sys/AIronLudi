import '../app/app_terms.dart';
import '../json/json_value.dart';
import '../l10n/l10n.dart';
import 'meal.dart';
import 'nutrient.dart';

/// Produkt aus Open Food Facts.
final class OpenFoodFactsProduct {
  const OpenFoodFactsProduct({
    required this.barcode,
    required this.name,
    required this.brand,
    required this.servingGrams,
    required this.servingText,
    required this.per100g,
  });

  final String barcode;
  final String name;
  final String? brand;
  final double? servingGrams;

  /// Packungsangabe zur Portion, z. B. „1 Riegel (45 g)“.
  final String? servingText;
  final NutrientValues per100g;

  MealItem item({double? grams}) => MealItem(
    name: brand == null ? name : '$name ($brand)',
    grams: grams ?? servingGrams ?? 100,
    source: MealItemSource.openFoodFacts,
    per100g: per100g.copy(),
    barcode: barcode,
    portion: PortionGuess.serving(text: servingText, grams: servingGrams),
  );
}

/// Open Food Facts – Produktabfrage per Barcode (API v2).
///
/// Regeln laut OFF-Doku: eigener User-Agent, höchstens 15 Produktabfragen je Minute. Daten unter Open Database
/// License (ODbL), © Open Food Facts contributors. Werte in `nutriments` sind je 100 g; Mineralstoffe und Vitamine
/// stehen dort in Gramm.
abstract final class OpenFoodFacts {
  static final userAgent = AppTerms.pick('AIronLudi/2.0 (Flutter; privat)', '${AppTerms.userAgent}/2.0 (Flutter)');
  static const fields =
      'code,product_name,product_name_de,product_name_en,generic_name_de,brands,quantity,serving_quantity,serving_size,nutriments';

  /// Prüfziffer nach GS1 für EAN-8, UPC-A, EAN-13 und GTIN-14.
  static bool isValidBarcode(String text) {
    if (!RegExp(r'^[0-9]+$').hasMatch(text) || !const [8, 12, 13, 14].contains(text.length)) return false;
    final digits = text.split('').map(int.parse).toList();
    final check = digits.last;
    final body = digits.sublist(0, digits.length - 1).reversed.toList();
    var sum = 0;
    for (var offset = 0; offset < body.length; offset++) {
      sum += body[offset] * (offset.isEven ? 3 : 1);
    }
    return (10 - sum % 10) % 10 == check;
  }

  static String? typedBarcode(String text) => isValidBarcode(text) ? text : expandUpcE(text);

  static String? scannedBarcode(String text, {required bool isUpcE}) {
    if (!isUpcE) return isValidBarcode(text) ? text : null;
    return expandUpcE(text) ?? (text.length == 12 && isValidBarcode(text) ? text : null);
  }

  static bool sameBarcode(String? stored, String code) =>
      stored != null && _withoutUpcZero(stored) == _withoutUpcZero(code);

  static String _withoutUpcZero(String code) => code.length == 13 && code.startsWith('0') ? code.substring(1) : code;

  static String? expandUpcE(String text) {
    if (!RegExp(r'^[01][0-9]{7}$').hasMatch(text)) return null;
    final code = '${text[0]}${_upcABody(text.substring(1, 7))}${text[7]}';
    return isValidBarcode(code) ? code : null;
  }

  static String _upcABody(String digits) => switch (digits[5]) {
    '0' || '1' || '2' => '${digits.substring(0, 2)}${digits[5]}0000${digits.substring(2, 5)}',
    '3' => '${digits.substring(0, 3)}00000${digits.substring(3, 5)}',
    '4' => '${digits.substring(0, 4)}00000${digits[4]}',
    _ => '${digits.substring(0, 5)}0000${digits[5]}',
  };

  static Uri productUri(String barcode) =>
      Uri.https('world.openfoodfacts.org', '/api/v2/product/$barcode', {'fields': fields});

  static const _mapping = <(String, Nutrient, double)>[
    ('energy-kcal', Nutrient.kcal, 1),
    ('proteins', Nutrient.protein, 1),
    ('carbohydrates', Nutrient.carbs, 1),
    ('sugars', Nutrient.sugar, 1),
    ('fat', Nutrient.fat, 1),
    ('saturated-fat', Nutrient.saturatedFat, 1),
    ('fiber', Nutrient.fiber, 1),
    ('sodium', Nutrient.sodium, 1000),
    ('potassium', Nutrient.potassium, 1000),
    ('magnesium', Nutrient.magnesium, 1000),
    ('calcium', Nutrient.calcium, 1000),
    ('iron', Nutrient.iron, 1000),
    ('zinc', Nutrient.zinc, 1000),
    ('vitamin-d', Nutrient.vitaminD, 1000000),
    ('vitamin-b12', Nutrient.vitaminB12, 1000000),
    ('vitamin-c', Nutrient.vitaminC, 1000),
    ('iodine', Nutrient.iodine, 1000000),
  ];

  /// Liest die API-Antwort. `null`, wenn das Produkt unbekannt ist oder keine Kalorienangabe hat.
  static OpenFoodFactsProduct? product(JsonValue json, {required String barcode}) {
    final product = json['product'];
    final nutriments = product?['nutriments'];
    if (json['status']?.doubleValue == 0 || product == null || nutriments == null) return null;
    var values = NutrientValues();
    for (final (key, nutrient, factor) in _mapping) {
      final value = nutriments['${key}_100g']?.doubleValue;
      if (value != null && value >= 0) values[nutrient] = value * factor;
    }
    if (values[Nutrient.kcal] == null) {
      final kilojoule = nutriments['energy_100g']?.doubleValue;
      if (kilojoule != null) values[Nutrient.kcal] = (kilojoule / 4.184).roundToDouble();
    }
    final omega3 = [
      'eicosapentaenoic-acid',
      'docosahexaenoic-acid',
    ].map((key) => nutriments['${key}_100g']?.doubleValue).nonNulls.toList();
    if (omega3.isNotEmpty) values[Nutrient.omega3] = omega3.reduce((a, b) => a + b) * 1000;
    // Nur Salz angegeben (Pflichtangabe in der EU): Natrium = Salz / 2,5 (g → mg).
    final salt = nutriments['salt_100g']?.doubleValue;
    if (values[Nutrient.sodium] == null && salt != null && salt >= 0) values[Nutrient.sodium] = salt / 2.5 * 1000;
    values = NutrientPlausibility.per100g(values);
    if (values[Nutrient.kcal] == null) return null;
    final names = [
      ...L10n.pick(
        german: const ['product_name_de', 'product_name'],
        english: const ['product_name_en', 'product_name'],
      ),
      'product_name_de',
      'generic_name_de',
    ].map((key) => product[key]?.stringValue).nonNulls;
    final name = names.where((candidate) => candidate.trim().isNotEmpty).firstOrNull ?? tr('Produkt {0}', [barcode]);
    // Klassische API: „Marke A, Marke B“; Search-a-licious: Liste der Marken.
    final brands = product['brands'];
    final brand = (brands?.arrayValue?.firstOrNull?.stringValue ?? brands?.stringValue)?.split(',').first.trim();
    final serving = product['serving_quantity']?.doubleValue;
    return OpenFoodFactsProduct(
      barcode: barcode,
      name: name,
      brand: brand == null || brand.isEmpty ? null : brand,
      servingGrams: serving != null && serving > 0 ? serving : null,
      servingText: product['serving_size']?.stringValue,
      per100g: values,
    );
  }
}
