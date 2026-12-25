part of 'nutrition_controller.dart';

/// Aktionen an eingetragenen Mahlzeiten: wiederholen, verschieben, Menge ändern, löschen – jeweils mit „Rückgängig“.
extension NutritionMealActions on NutritionController {
  /// Mahlzeit heute (bzw. am gewählten Tag) erneut eintragen.
  Future<void> repeatMeal(StoredMeal record, {DateTime? now}) => log(
    title: record.title,
    category: currentCategory(now ?? _clock()),
    items: record.items,
    label: tr('{0} erneut eingetragen', [record.title]),
    now: now,
  );

  /// Mahlzeiten eines anderen Tages nach [to] übernehmen, jeweils zur gleichen Uhrzeit; zeigt danach diesen Tag.
  /// Vorhandene Einträge bleiben stehen. „Rückgängig“ nimmt alle auf einmal zurück.
  Future<void> copyMeals(List<StoredMeal> meals, {required CalendarDay to}) async {
    if (meals.isEmpty) return;
    today = CalendarDay.fromDate(_clock());
    selectedDay = to == today ? null : to;
    final copies = <StoredMeal>[];
    final replaced = <StoredMeal>[];
    for (final meal in meals) {
      final at = meal.createdAt.toLocal();
      final copy = StoredMeal(
        day: to,
        createdAt: DateTime(to.year, to.month, to.day, at.hour, at.minute),
        category: meal.category,
        title: meal.title,
        items: [for (final item in meal.items) item.copy()..id = newUuid()],
      );
      await _meals.save(copy);
      copies.add(copy);
      replaced.addAll(await _meals.replaceFuelPlaceholders(copy));
    }
    await _meals.rememberFoods([for (final copy in copies) ...copy.items], at: _clock());
    lastChange = null;
    final label = copies.length == 1
        ? tr('{0} kopiert', [copies.first.title])
        : tr('{0} Einträge kopiert', [copies.length]);
    lastLogged = (
      record: copies.first,
      label: NutritionController._replacedLabel(label, replaced),
      replaced: replaced,
      also: copies.sublist(1),
    );
    _changed();
  }

  Future<void> move(StoredMeal record, MealCategory category) async {
    final previous = record.copy();
    record.category = category;
    await _meals.save(record);
    _remember(previous, tr('Verschoben nach {0}', [category.label]));
  }

  /// Gegessene Menge eines Eintrags ändern (½, ¾, 1½ …): [items] kommt aus `MealPortion.adjusted` oder dem Reste-Foto.
  /// Rezepte, Favoriten und gemerkte Mengen bleiben, wie sie sind.
  Future<bool> changePortion(StoredMeal record, List<MealItem> items) async {
    final eaten = items.where((item) => item.grams > 0).toList();
    if (eaten.isEmpty) {
      errorMessage = tr('Gar nichts davon gegessen? Dann die Mahlzeit bitte löschen.');
      _changed();
      return false;
    }
    final previous = record.copy();
    record.items = eaten;
    // Eintrag aus dem Fuel Planner geändert: gehört jetzt dir (wie beim Speichern im Editor).
    if (FuelDiary.marker(record.hint) != null) record.hint = FuelDiary.editedHint;
    await _meals.save(record);
    _remember(previous, '${record.title}: ${MealPortion.label(eaten)}');
    return true;
  }

  Future<void> delete(StoredMeal record) async {
    final previous = record.copy();
    await _meals.delete(record.id);
    _remember(previous, tr('{0} gelöscht', [record.isWater ? tr('Wasser') : record.title]));
  }

  void _remember(StoredMeal previous, String label) {
    lastLogged = null;
    lastChange = (previous: previous, label: label);
    _changed();
  }

  /// Letzte Änderung zurücknehmen: die Mahlzeit steht wieder da wie vorher.
  Future<void> undoLastChange() async {
    final last = lastChange;
    if (last == null) return;
    await _meals.save(last.previous);
    lastChange = null;
    _changed();
  }

  Future<void> undoLastLog() async {
    final last = lastLogged;
    if (last == null) return;
    for (final meal in [last.record, ...last.also]) {
      await _meals.delete(meal.id);
    }
    for (final placeholder in last.replaced) {
      await _meals.save(placeholder);
    }
    for (final cooked in _lastRecipes.reversed.where((cooked) => cooked.mealID == last.record.id)) {
      _settings.ownRecipes = [
        for (final recipe in _settings.ownRecipes)
          if (recipe.id == cooked.recipeID) (recipe..remainingPortions = cooked.remaining) else recipe,
      ];
    }
    lastLogged = null;
    _changed();
  }

  /// „Rückgängig“ ausblenden (nach einigen Sekunden).
  void clearUndo() {
    lastLogged = null;
    lastChange = null;
    _changed();
  }
}
