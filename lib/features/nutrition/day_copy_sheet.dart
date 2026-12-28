import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';

import '../../data/repositories/meal_repository.dart';
import '../../ui/dates.dart';
import '../../ui/tokens.dart';

/// Ganzen Tag kopieren: Tag wählen, abwählen, was nicht mit soll, in einem Schritt übernehmen. Liefert die gewählten
/// Einträge. Wasser und Verpflegung aus dem Training sind zunächst abgewählt – sie gehören zu jenem Tag.
class DayCopySheet extends StatefulWidget {
  const DayCopySheet({super.key, required this.meals, required this.to, required this.today, this.from});

  final List<StoredMeal> meals;
  final CalendarDay to;
  final CalendarDay today;

  /// Vorgewählter Tag; sonst der letzte vor [to].
  final CalendarDay? from;

  static const _limit = 14;

  /// Platzhalter des Fuel Planners sind keine gegessene Mahlzeit.
  static bool _copyable(StoredMeal meal) =>
      meal.items.isNotEmpty && !FuelDiary.isPlaceholder(hint: meal.hint, items: meal.items);

  /// Tage mit mindestens einer Mahlzeit, neueste zuerst; [to] selbst zählt nicht.
  static List<CalendarDay> sources(List<StoredMeal> meals, {required CalendarDay to}) {
    final days = {
      for (final meal in meals)
        if (meal.day != to && !meal.isWater && _copyable(meal)) meal.day,
    }.toList()..sort((a, b) => b.compareTo(a));
    return days.take(_limit).toList();
  }

  @override
  State<DayCopySheet> createState() => _DayCopySheetState();
}

class _DayCopySheetState extends State<DayCopySheet> {
  late final List<CalendarDay> _days = {?widget.from, ...DayCopySheet.sources(widget.meals, to: widget.to)}.toList();
  late CalendarDay _day =
      widget.from ?? _days.where((day) => day < widget.to).firstOrNull ?? _days.firstOrNull ?? widget.today;
  late Set<String> _selected = _preselected;

  List<StoredMeal> get _entries => [
    for (final meal in widget.meals)
      if (meal.day == _day && DayCopySheet._copyable(meal)) meal,
  ];
  List<StoredMeal> get _food => _entries.where((meal) => !meal.isWater).toList();
  List<StoredMeal> get _water => _entries.where((meal) => meal.isWater).toList();

  Set<String> get _preselected => {
    for (final meal in _food)
      if (FuelDiary.marker(meal.hint) == null) meal.id,
  };

  String _name(CalendarDay day) => day == widget.today
      ? tr('Heute')
      : day == widget.today.adding(-1)
      ? tr('Gestern')
      : dateFormat('EEE, d. MMM').format(day.referenceDate);

  void _toggle(Iterable<String> ids, bool on) => setState(() => on ? _selected.addAll(ids) : _selected.removeAll(ids));

  @override
  Widget build(BuildContext context) {
    final chosen = _entries.where((meal) => _selected.contains(meal.id)).toList();
    final kcal = NutritionSummary.totals([for (final meal in chosen) ...meal.items])[Nutrient.kcal] ?? 0;
    final existing = widget.meals.where((meal) => meal.day == widget.to && !meal.isWater).length;
    final muted = AppText.footnote(context).copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
    final water = _water;
    final waterMilliliters = water.expand((meal) => meal.items).fold(0.0, (sum, item) => sum + item.grams);
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              tr('Tag kopieren nach: {0}', [_name(widget.to)]),
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Row(
              spacing: 8,
              children: [
                for (final day in _days)
                  ChoiceChip(
                    label: Text(_name(day)),
                    selected: day == _day,
                    onSelected: (_) => setState(() {
                      _day = day;
                      _selected = _preselected;
                    }),
                  ),
              ],
            ),
          ),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final meal in _food)
                  CheckboxListTile(
                    value: _selected.contains(meal.id),
                    onChanged: (on) => _toggle([meal.id], on ?? false),
                    title: Text(meal.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                    subtitle: Text(
                      tr(
                        '{0} · '
                        '{1} kcal'
                        '{2}',
                        [
                          meal.category.label,
                          GermanFormat.grouped(NutritionSummary.totals(meal.items)[Nutrient.kcal] ?? 0),
                          FuelDiary.marker(meal.hint) == null ? '' : tr(' · Verpflegung im Training'),
                        ],
                      ),
                    ),
                  ),
                if (water.isNotEmpty)
                  CheckboxListTile(
                    value: water.every((meal) => _selected.contains(meal.id)),
                    onChanged: (on) => _toggle(water.map((meal) => meal.id), on ?? false),
                    title: Text(tr('Wasser')),
                    subtitle: Text(
                      '${GermanFormat.grouped(Units.fromMilliliters(waterMilliliters))} ${Units.fluidUnit}',
                    ),
                  ),
              ],
            ),
          ),
          if (existing > 0)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              child: Text(
                existing == 1
                    ? tr('Dort steht schon 1 Mahlzeit. Sie bleibt, die Kopien kommen dazu.')
                    : tr('Dort stehen schon {0} Mahlzeiten. Sie bleiben, die Kopien kommen dazu.', [existing]),
                style: muted,
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
              onPressed: chosen.isEmpty ? null : () => Navigator.of(context).pop(chosen),
              child: Text(
                chosen.isEmpty ? tr('Nichts gewählt') : tr('Kopieren · {0} kcal', [GermanFormat.grouped(kcal)]),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
