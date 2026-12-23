part of 'nutrition_screen.dart';

/// Karte „Mahlzeiten“: alle Mahlzeiten des Tages mit eigenem „+“, Menge direkt am Eintrag, dazu das Wasser-Blatt.
extension _MealsCard on _NutritionScreenState {
  /// Eine Karte für den ganzen Tag; leere Mahlzeiten bleiben als Zeile mit „+“ stehen. Wasser hat seinen eigenen Balken.
  List<Widget> _mealsSection() {
    final shown = _todaysMeals.where((meal) => !meal.isWater).toList();
    return [
      FormSection(
        header: 'Mahlzeiten',
        footer: shown.isEmpty ? 'Noch nichts erfasst. Mit „+“ gleich in die passende Mahlzeit eintragen.' : null,
        children: [
          for (final category in MealCategory.values)
            if (shown.where((meal) => meal.category == category).toList() case final meals
                when meals.isNotEmpty || category != MealCategory.other) ...[
              _CategoryRow(
                category: category,
                kilocalories: meals.isEmpty
                    ? null
                    : NutritionSummary.totals([for (final meal in meals) ...meal.items])[Nutrient.kcal] ?? 0,
                onAdd: () => unawaited(_showLogger(category: category)),
              ),
              for (final meal in meals) _mealRow(meal),
            ],
        ],
      ),
    ];
  }

  Widget _mealRow(StoredMeal meal) => Dismissible(
    key: ValueKey(meal.id),
    direction: DismissDirection.endToStart,
    background: Container(
      color: AppColors.of(context).alert,
      alignment: Alignment.centerRight,
      padding: const EdgeInsets.only(right: 16),
      child: const Icon(Icons.delete, color: AppPalette.onColor),
    ),
    onDismissed: (_) => _removeNow(meal),
    child: _MealRow(
      meal: meal,
      onTap: () => _controller.edit(meal),
      onPortion: () => unawaited(_changePortion(meal)),
      onActions: () => unawaited(_mealActions(meal)),
    ),
  );

  /// Gleich aus der Liste nehmen: Eine weggewischte Zeile darf im nächsten Bild nicht mehr da sein.
  void _removeNow(StoredMeal meal) {
    _meals = _meals.where((other) => other.id != meal.id).toList();
    unawaited(_after(_controller.delete(meal)));
  }

  Future<void> _changePortion(StoredMeal meal) async {
    final choice = await showModalBottomSheet<MealPortionChoice>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (_) => MealPortionSheet(meal: meal, controller: _controller),
    );
    if (choice == null || !mounted) return;
    final items = choice.items;
    if (items == null) {
      _controller.edit(meal);
    } else {
      await _after(_controller.changePortion(meal, items));
    }
  }

  Future<void> _showWater() async {
    final choice = await showModalBottomSheet<Object>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (_) => WaterSheet(entries: _todaysMeals.where((meal) => meal.isWater).toList()),
    );
    if (!mounted) return;
    switch (choice) {
      case final double amount:
        _logWater(amount);
      case final StoredMeal entry:
        await _after(_controller.delete(entry));
    }
  }
}
