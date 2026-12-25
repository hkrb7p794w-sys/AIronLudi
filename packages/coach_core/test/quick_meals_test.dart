import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

const today = CalendarDay(2026, 11, 20);

MealItem food(String name, [double grams = 100]) =>
    MealItem(name: name, grams: grams, source: MealItemSource.manual, per100g: NutrientValues({Nutrient.kcal: 100}));

MealEntry meal(
  int daysAgo,
  String title,
  List<MealItem> items, {
  MealCategory category = MealCategory.breakfast,
  int hour = 8,
}) {
  final day = today.adding(-daysAgo);
  return MealEntry(
    day: day,
    date: DateTime(day.year, day.month, day.day, hour),
    category: category,
    title: title,
    items: items,
  );
}

List<String> titles(List<MealEntry> entries, {int limit = 3}) => [
  for (final suggestion in MealSuggestions.quick(entries, category: MealCategory.breakfast, today: today, limit: limit))
    suggestion.title,
];

void main() {
  test('zuerst gestern, dann Häufiges; einmal Gegessenes fehlt', () {
    final entries = [
      for (final daysAgo in [3, 4, 5]) meal(daysAgo, 'Porridge', [food('Haferflocken')]),
      for (final daysAgo in [6, 7]) meal(daysAgo, 'Skyr', [food('Skyr')]),
      meal(2, 'Einmalig', [food('Croissant')]),
      meal(1, 'Brot', [food('Brot')], hour: 9),
      meal(1, 'Ei', [food('Ei')], hour: 7),
    ];
    expect(titles(entries, limit: 10), ['Ei', 'Brot', 'Porridge', 'Skyr']);
    expect(titles(entries), ['Ei', 'Brot', 'Porridge']);
  });

  test('nur diese Kategorie und die letzten 60 Tage', () {
    final entries = [
      meal(60, 'Grenze', [food('Grenze')]),
      meal(59, 'Grenze', [food('Grenze')]),
      meal(61, 'Alt', [food('Alt')]),
      meal(62, 'Alt', [food('Alt')]),
      meal(1, 'Abends', [food('Pasta')], category: MealCategory.dinner),
    ];
    expect(titles(entries), ['Grenze']);
  });

  test('keine Doppelten nach Signatur, Menge ist die letzte', () {
    final entries = [
      meal(1, 'Porridge gestern', [food('Haferflocken', 62)]),
      meal(3, 'Porridge', [food('Haferflocken', 60)]),
      meal(4, 'Porridge', [food('Haferflocken', 60)]),
    ];
    final result = MealSuggestions.quick(entries, category: MealCategory.breakfast, today: today);
    expect(result.map((suggestion) => suggestion.title), ['Porridge gestern']);
    expect(result.single.items.single.grams, 62);
  });

  test('zweimal gestern mit gleicher Signatur: die letzte Menge', () {
    final entries = [
      meal(1, 'Früh', [food('Haferflocken', 58)], hour: 6),
      meal(1, 'Spät', [food('Haferflocken', 62)], hour: 9),
    ];
    final result = MealSuggestions.quick(entries, category: MealCategory.breakfast, today: today);
    expect(result.single.title, 'Spät');
    expect(result.single.items.single.grams, 62);
  });

  test('heute schon Gegessenes fehlt, auch in einem gemeinsamen Eintrag „Wie gestern“', () {
    final history = [
      meal(1, 'Brot', [food('Brot'), food('Butter', 10)]),
      meal(1, 'Ei', [food('Ei', 60)]),
      meal(2, 'Skyr', [food('Skyr', 250)]),
      meal(3, 'Skyr', [food('Skyr', 250)]),
    ];
    final combined = meal(0, 'Brot, Ei', [food('Brot', 102), food('Butter', 10), food('Ei', 60)]);
    expect(titles([...history, combined]), ['Skyr']);
    expect(
      titles([
        ...history,
        meal(0, 'Skyr', [food('Skyr', 150)]),
      ]),
      ['Brot', 'Ei', 'Skyr'],
    );
    expect(
      titles([
        ...history,
        meal(0, 'Brot', [food('Brot')]),
      ]),
      ['Brot', 'Ei', 'Skyr'],
    );
    expect(
      titles([
        ...history,
        meal(0, 'Skyr', [food('Skyr', 250)], category: MealCategory.dinner),
      ]),
      ['Brot', 'Ei', 'Skyr'],
    );
  });

  test('doppelte Position braucht heute zwei Einträge', () {
    final history = [
      meal(1, 'Zwei Kaffee', [food('Kaffee'), food('Kaffee')]),
    ];
    expect(
      titles([
        ...history,
        meal(0, 'Kaffee', [food('Kaffee')]),
      ]),
      ['Zwei Kaffee'],
    );
  });

  test('Wasser nie', () {
    final water = food('Wasser', 250)..isDrink = true;
    final entries = [
      for (final daysAgo in [1, 2, 3]) meal(daysAgo, 'Wasser', [water]),
    ];
    expect(titles(entries), isEmpty);
  });
}
