import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';

import '../../data/repositories/meal_repository.dart';
import '../../ui/components.dart';
import '../../ui/liquid.dart';
import '../../ui/tokens.dart';
import 'meal_leftovers_views.dart';
import 'nutrition_controller.dart';

/// Wie viel gegessen: ¼, ½, ¾, 1, 1½ oder 2 Portionen antippen, dazwischen mit dem Regler. Gerechnet wird immer von
/// der ganzen Portion aus, mehrmaliges Ändern summiert sich nicht auf.
class EatenAmountSection extends StatelessWidget {
  const EatenAmountSection({super.key, required this.items, required this.onChanged, this.header, this.leftovers});

  final List<MealItem> items;
  final ValueChanged<List<MealItem>> onChanged;
  final String? header;

  /// „Reste fotografieren“ unter dem Regler.
  final Widget? leftovers;

  static const _min = 0.05;
  static const _max = 2.0;

  @override
  Widget build(BuildContext context) {
    final fraction = MealPortion.eatenFraction(items);
    return FormSection(
      header: header ?? tr('Wie viel hast du gegessen?'),
      footer: tr('Nachschlag genommen? Dann 1½ oder 2 wählen. Gilt nur für diesen Eintrag.'),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(MealPortion.label(items), style: AppText.headline(context)),
              const SizedBox(height: LiquidSpacing.s),
              Wrap(
                spacing: 4,
                children: [
                  for (final preset in MealPortion.presets)
                    ChoiceChip(
                      label: Text(
                        MealPortion.text(preset),
                        semanticsLabel:
                            '${GermanFormat.number(preset)} ${preset > 1 ? tr('Portionen') : tr('Portion')}',
                      ),
                      showCheckmark: false,
                      // Alle sechs in eine Zeile, auch auf schmalen iPhones.
                      labelPadding: const EdgeInsets.symmetric(horizontal: 2),
                      selected: MealPortion.text(fraction) == MealPortion.text(preset),
                      onSelected: (_) => onChanged(MealPortion.adjusted(items, preset)),
                    ),
                ],
              ),
            ],
          ),
        ),
        Slider(
          value: fraction.clamp(_min, _max),
          min: _min,
          max: _max,
          divisions: 39,
          label: GermanFormat.percent((fraction * 100).round()),
          semanticFormatterCallback: (value) => tr('{0} Prozent der Portion', [(value * 100).round()]),
          onChanged: (value) => onChanged(MealPortion.adjusted(items, (value * 20).round() / 20)),
        ),
        ?leftovers,
      ],
    );
  }
}

/// Ergebnis von [MealPortionSheet]: neue Mengen oder „einzeln ändern“ (`items == null`).
typedef MealPortionChoice = ({List<MealItem>? items});

/// Gegessene Menge eines Eintrags direkt aus dem Tagebuch ändern, mit Kalorien und Makros zum Mitlesen.
class MealPortionSheet extends StatefulWidget {
  const MealPortionSheet({super.key, required this.meal, required this.controller});

  final StoredMeal meal;
  final NutritionController controller;

  @override
  State<MealPortionSheet> createState() => _MealPortionSheetState();
}

class _MealPortionSheetState extends State<MealPortionSheet> {
  late List<MealItem> _items = [for (final item in widget.meal.items) item.copy()];

  @override
  Widget build(BuildContext context) {
    final totals = NutritionSummary.totals(_items);
    final muted = AppText.footnote(context).copyWith(color: AppColors.muted(context));
    void change(List<MealItem> items) => setState(() => _items = items);
    return SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.meal.title,
                    style: AppText.headline(context),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    tr('{0} kcal', [GermanFormat.grouped(totals[Nutrient.kcal] ?? 0)]),
                    key: const ValueKey('nutrition:portion-kcal'),
                    style: LiquidText.kpi(context, size: 28),
                  ),
                  Text(macroSummary(_items), style: muted),
                ],
              ),
            ),
            EatenAmountSection(
              items: _items,
              onChanged: change,
              leftovers: LeftoversTile(items: _items, controller: widget.controller, onChanged: change),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 4,
                children: [
                  FilledButton(
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                    onPressed: () => Navigator.of(context).pop<MealPortionChoice>((items: _items)),
                    child: Text(tr('Übernehmen')),
                  ),
                  TextButton(
                    style: TextButton.styleFrom(minimumSize: const Size.fromHeight(44)),
                    onPressed: () => Navigator.of(context).pop<MealPortionChoice>((items: null)),
                    child: Text(tr('Lebensmittel einzeln ändern')),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// „32 g Protein · 57 g KH · 6 g Fett“; ohne Angabe „–“ statt einer vorgetäuschten 0.
String macroSummary(List<MealItem> items) {
  final totals = NutritionSummary.totals(items);
  String part(Nutrient nutrient, String label) {
    final unknown = items.isNotEmpty && NutrientCheck.missing(nutrient, items) == items.length;
    return '${unknown ? '–' : '${(totals[nutrient] ?? 0).round()} g'} $label';
  }

  return [
    part(Nutrient.protein, tr('Protein')),
    part(Nutrient.carbs, tr('KH')),
    part(Nutrient.fat, tr('Fett')),
  ].join(' · ');
}

/// Wasser: Menge wählen oder einen Eintrag von heute löschen. Gibt die Menge in ml oder den Eintrag zurück.
class WaterSheet extends StatelessWidget {
  const WaterSheet({super.key, required this.entries});

  final List<StoredMeal> entries;

  static const amounts = [150.0, 200.0, 250.0, 330.0, 500.0, 750.0, 1000.0];

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FormSection(
            header: tr('Wasser eintragen'),
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: Wrap(
                  spacing: 8,
                  children: [
                    for (final amount in amounts)
                      ActionChip(
                        label: Text(amount >= 1000 ? '1 l' : '${amount.round()} ml'),
                        onPressed: () => Navigator.of(context).pop<Object>(amount),
                      ),
                  ],
                ),
              ),
            ],
          ),
          if (entries.isNotEmpty)
            FormSection(
              header: tr('Eingetragen'),
              children: [
                for (final entry in entries.reversed)
                  ListTile(
                    leading: const Icon(Icons.water_drop_outlined, color: AppPalette.cyan),
                    title: Text('${entry.items.fold<double>(0, (sum, item) => sum + item.grams).round()} ml'),
                    subtitle: Text(TimeOfDay.fromDateTime(entry.createdAt.toLocal()).format(context)),
                    trailing: IconButton(
                      tooltip: tr('Wasser löschen'),
                      icon: Icon(Icons.delete_outline, color: AppColors.of(context).alert),
                      onPressed: () => Navigator.of(context).pop<Object>(entry),
                    ),
                  ),
              ],
            ),
          const SizedBox(height: 12),
        ],
      ),
    ),
  );
}

/// Rückfrage vor dem Verwerfen; `true` = verwerfen.
Future<bool> confirmDiscard(BuildContext context, {required String title, required String message}) async =>
    await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(true),
            child: Text(tr('Verwerfen'), style: TextStyle(color: AppColors.of(dialog).alert)),
          ),
          TextButton(onPressed: () => Navigator.of(dialog).pop(false), child: Text(tr('Weiter bearbeiten'))),
        ],
      ),
    ) ??
    false;
