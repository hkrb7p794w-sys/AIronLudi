import 'package:collection/collection.dart';

import '../calendar/calendar_day.dart';
import '../json/json_value.dart';
import '../l10n/l10n.dart';
import '../util/german_format.dart';
import '../util/swift_date.dart';
import 'meal.dart';
import 'meal_category.dart';
import 'nutrient.dart';
import 'quick_log.dart';

/// Eine als Favorit gespeicherte Mahlzeit – eine Vorlage, getrennt von Rezepten (`OwnRecipe`) und vom Tagebuch:
/// Eintragen legt immer eine Kopie an, Änderungen am Tagebuch-Eintrag ändern den Favoriten nicht.
final class FavoriteMeal {
  FavoriteMeal({String? id, required this.title, required List<MealItem> items, this.category, DateTime? created})
    : id = id ?? newUuid(),
      // Vorlage ohne Portionsanpassung: Menge = was ursprünglich geplant war.
      items = items.map(MealPortion.restored).toList(),
      created = created ?? DateTime.now();

  FavoriteMeal._raw({
    required this.id,
    required this.title,
    required this.items,
    required this.category,
    required this.created,
  });

  final String id;
  String title;
  List<MealItem> items;
  MealCategory? category;
  final DateTime created;

  double get kilocalories => NutritionSummary.totals(items)[Nutrient.kcal] ?? 0;
  String get signature => MealSuggestions.signature(items);

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'items': [for (final item in items) item.toJson()],
    'category': ?category?.rawValue,
    'created': swiftDateToJson(created),
  };

  /// Wie das synthetisierte `Decodable` (Positionen unverändert, ohne erneutes Zurücksetzen).
  static FavoriteMeal? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final title = json['title'];
    final rawItems = json['items'];
    final created = swiftDateFromJson(json['created']);
    final rawCategory = json['category'];
    final category = rawCategory is String ? MealCategory.fromRaw(rawCategory) : null;
    if (id is! String || title is! String || rawItems is! List || created == null) return null;
    if (rawCategory != null && category == null) return null;
    final items = <MealItem>[];
    for (final raw in rawItems) {
      final item = MealItem.fromJson(raw);
      if (item == null) return null;
      items.add(item);
    }
    return FavoriteMeal._raw(id: id, title: title, items: items, category: category, created: created);
  }

  @override
  bool operator ==(Object other) =>
      other is FavoriteMeal &&
      other.id == id &&
      other.title == title &&
      const ListEquality<MealItem>().equals(other.items, items) &&
      other.category == category &&
      other.created.isAtSameMomentAs(created);

  @override
  int get hashCode => Object.hash(id, title, category);
}

/// Was beim Erfassen sofort zur Auswahl steht.
abstract final class MealShortcuts {
  /// Zuletzt erfasste Mahlzeiten, neueste zuerst, jede Zusammenstellung nur einmal.
  static List<MealEntry> recent(List<MealEntry> entries, {int limit = 8}) {
    final sorted = [...entries];
    mergeSort(sorted, compare: (a, b) => b.date.compareTo(a.date));
    final seen = <String>{};
    final result = <MealEntry>[];
    for (final entry in sorted) {
      if (entry.items.isEmpty) continue;
      if (!seen.add(MealSuggestions.signature(entry.items.map(MealPortion.restored)))) continue;
      result.add(entry);
      if (result.length == limit) break;
    }
    return result;
  }

  /// Häufigste Mahlzeiten über alle Kategorien (letzte 60 Tage), mindestens zweimal gegessen.
  static List<MealSuggestion> frequent(List<MealEntry> entries, {required CalendarDay today, int limit = 8}) {
    final merged = <String, MealSuggestion>{};
    for (final category in MealCategory.values) {
      for (final suggestion in MealSuggestions.frequent(
        entries,
        category: category,
        today: today.adding(1),
        limit: limit,
      )) {
        final existing = merged[suggestion.id];
        if (existing != null) {
          existing.count += suggestion.count;
        } else {
          merged[suggestion.id] = suggestion;
        }
      }
    }
    final result = merged.values.where((suggestion) => suggestion.count >= 2).toList();
    mergeSort(
      result,
      compare: (a, b) {
        final byCount = b.count.compareTo(a.count);
        return byCount != 0 ? byCount : b.lastDate.compareTo(a.lastDate);
      },
    );
    return result.take(limit).toList();
  }

  /// Ist diese Zusammenstellung schon ein Favorit?
  static FavoriteMeal? favorite(List<MealItem> items, {required List<FavoriteMeal> favorites}) {
    final key = MealSuggestions.signature(items.map(MealPortion.restored));
    return favorites.firstWhereOrNull((favorite) => favorite.signature == key);
  }
}

/// Nachträglich weniger (oder mehr) gegessen: Mengen anteilig ändern, die ursprüngliche Menge bleibt je Position
/// gespeichert (`plannedGrams`). Nährwerte je 100 g bleiben gleich, daher stimmen alle Summen proportional.
/// Gilt nur für den Tagebuch-Eintrag – Rezepte und Favoriten sind eigene Kopien.
abstract final class MealPortion {
  /// Schnellauswahl; über 1 = Nachschlag genommen.
  static const presets = [0.25, 0.5, 0.75, 1.0, 1.5, 2.0];

  static const _fractions = [(0.25, '¼'), (0.5, '½'), (0.75, '¾')];

  /// Anteil gegessen bezogen auf die ursprüngliche Menge (1 = alles).
  static double eatenFraction(List<MealItem> items) {
    final planned = plannedGrams(items);
    if (planned <= 0) return 1;
    return items.fold(0.0, (sum, item) => sum + item.grams) / planned;
  }

  /// Ursprüngliche Gesamtmenge.
  static double plannedGrams(List<MealItem> items) =>
      items.fold(0.0, (sum, item) => sum + (item.plannedGrams ?? item.grams));

  /// Alle Positionen auf [fraction] der ursprünglichen Menge setzen. Mehrfaches Anpassen rechnet immer von der
  /// ursprünglichen Menge aus (75 %, dann 50 % = 50 %, nicht 37,5 %); 100 % stellt den Ausgangszustand her.
  static List<MealItem> adjusted(List<MealItem> items, double fraction) {
    final clamped = fraction.clamp(0.05, 3.0);
    return [
      for (final item in items)
        () {
          final base = item.plannedGrams ?? item.grams;
          return item.copy()
            ..grams = (base * clamped * 10).roundToDouble() / 10
            ..plannedGrams = (clamped - 1).abs() < 0.001 ? null : base;
        }(),
    ];
  }

  /// Position mit ursprünglicher Menge (für Vorlagen und Vergleiche).
  static MealItem restored(MealItem item) {
    final copy = item.copy();
    if (item.plannedGrams case final planned?) copy.grams = planned;
    copy.plannedGrams = null;
    return copy;
  }

  /// 0,75 → „¾“, 1 → „1“, 1,5 → „1½“; krumme Anteile (z. B. nach dem Reste-Foto) in Prozent: „62 %“.
  static String text(double fraction) {
    final whole = fraction.round();
    if (whole > 0 && (fraction - whole).abs() < 0.01) return '$whole';
    for (final (part, sign) in _fractions) {
      final rest = fraction - part;
      final full = rest.round();
      if (full >= 0 && (rest - full).abs() < 0.01) return full == 0 ? sign : '$full$sign';
    }
    return GermanFormat.percent((fraction * 100).round());
  }

  /// „½ Portion · 250 von 500 g“, „Ganze Portion · 500 g“, „1½ Portionen · 750 statt 500 g“. „Nur Kalorien“ hat keine
  /// echte Menge, dort ohne Gramm.
  static String label(List<MealItem> items) {
    final fraction = eatenFraction(items);
    final sign = text(fraction);
    final portion = switch (sign) {
      '1' => tr('Ganze Portion'),
      _ when sign.endsWith('%') => tr('{0} der Portion', [sign]),
      _ => '$sign ${fraction > 1 ? tr('Portionen') : tr('Portion')}',
    };
    if (items.any((item) => item.isQuickEstimate)) return portion;
    String number(double value) => GermanFormat.number(value.roundToDouble());
    final planned = number(plannedGrams(items));
    if (sign == '1') return '$portion · $planned g';
    final eaten = number(items.fold(0.0, (sum, item) => sum + item.grams));
    return '$portion · $eaten ${fraction > 1 ? tr('statt') : tr('von')} $planned g';
  }
}

/// Reste-Foto nach dem Essen (Wunsch vom 21.12.2026): Die KI (`meal_leftovers`) schätzt je Position die übrigen Gramm;
/// gegessen ist die ursprüngliche Menge minus Rest. Wie bei [MealPortion] bleibt die ursprüngliche Menge erhalten
/// (`plannedGrams`), sodass sich die Anpassung jederzeit zurücknehmen lässt.
abstract final class MealLeftovers {
  /// Eingabe für die KI: Positionen mit ursprünglicher Menge (Reihenfolge = Nummer ab 1).
  static Map<String, Object?> input(List<MealItem> items) => {
    'positionen': [
      for (final item in items) {'name': item.name, 'menge_g': item.plannedGrams ?? item.grams},
    ],
  };

  /// Übrige Gramm je Position (Index ab 0) aus der Antwort; unbekannte Nummern entfallen.
  static ({Map<int, double> rests, String hint}) parse(JsonValue output, {required int count}) {
    final rests = <int, double>{};
    for (final entry in output['reste']?.arrayValue ?? const <JsonValue>[]) {
      final number = entry['nr']?.doubleValue;
      final grams = entry['rest_g']?.doubleValue;
      if (number == null || grams == null || !grams.isFinite) continue;
      final index = number.round() - 1;
      if (index < 0 || index >= count || rests.containsKey(index)) continue;
      rests[index] = grams < 0 ? 0 : grams;
    }
    return (rests: rests, hint: output['hinweis']?.stringValue ?? '');
  }

  /// Gegessene Mengen: ursprüngliche Menge minus Rest (nie unter 0, nie über die ursprüngliche Menge). Positionen ohne
  /// Angabe bleiben, wie sie sind; ganz übrig gebliebene haben danach 0 g und fallen beim Speichern weg.
  static List<MealItem> apply(List<MealItem> items, Map<int, double> rests) => [
    for (final (index, item) in items.indexed)
      switch (rests[index]) {
        null => item.copy(),
        final rest => () {
          final base = item.plannedGrams ?? item.grams;
          final eaten = ((base - rest.clamp(0, base)) * 10).roundToDouble() / 10;
          return item.copy()
            ..grams = eaten
            ..plannedGrams = (eaten - base).abs() < 0.05 ? null : base;
        }(),
      },
  ];

  /// „Reste: 120 g Nudeln, 40 g Soße“ bzw. „Nichts übrig“.
  static String summary(List<MealItem> items, Map<int, double> rests) {
    final parts = [
      for (final (index, item) in items.indexed)
        if ((rests[index] ?? 0) >= 1) '${GermanFormat.number(rests[index]!.roundToDouble())} g ${item.label}',
    ];
    return parts.isEmpty ? tr('Nichts übrig – alles gegessen.') : tr('Übrig: {0}', [parts.join(', ')]);
  }
}
