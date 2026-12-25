import 'dart:async';
import 'dart:math' as math;

import 'package:coach_core/coach_core.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/repositories/meal_repository.dart';
import '../../data/storage.dart';
import '../../services/providers.dart';
import '../../ui/chart_axes.dart';
import '../../ui/components.dart';
import '../../ui/tokens.dart';
import 'nutrition_controller.dart';
import 'nutrition_screen.dart' show mealSummary;

/// „Was esse ich jetzt?“: drei Ideen zu den übrigen Makros, auf Wunsch mit dem Vorrat aus der Einkaufsliste
/// (Port von `MealNowSheet`). Gibt das übernommene Rezept zurück.
class MealNowScreen extends StatefulWidget {
  const MealNowScreen({super.key, required this.controller, required this.pantry, required this.generate});

  final NutritionController controller;
  final List<String> pantry;
  final Future<void> Function() generate;

  @override
  State<MealNowScreen> createState() => _MealNowScreenState();
}

class _MealNowScreenState extends State<MealNowScreen> {
  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_changed);
    if (widget.controller.nowSuggestions.isEmpty) unawaited(widget.generate());
  }

  @override
  void dispose() {
    widget.controller.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final theme = Theme.of(context);
    final secondary = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final targets = controller.targets;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Was jetzt?')),
        leading: BarTextButton(tr('Schließen'), onPressed: () => Navigator.of(context).pop()),
        leadingWidth: 100,
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          FormSection(
            children: [
              if (targets != null)
                ListTile(
                  title: Text(
                    tr('Noch übrig: {0}', [
                      [
                        for (final nutrient in const [Nutrient.kcal, Nutrient.protein, Nutrient.carbs, Nutrient.fat])
                          '${math.max(0.0, (targets.values[nutrient] ?? 0) - (controller.totals[nutrient] ?? 0)).round()} '
                              '${nutrient.unit}${nutrient == Nutrient.kcal ? '' : ' ${nutrient.label}'}',
                      ].join(' · '),
                    ]),
                  ),
                ),
              ListTile(
                title: Text(
                  widget.pantry.isEmpty
                      ? tr('Tipp: In der Einkaufsliste „Habe ich da“ abhaken – dann kocht die KI mit deinem Vorrat.')
                      : tr('Vorrat: {0}', [widget.pantry.take(8).join(', ')]),
                  style: secondary,
                ),
              ),
              ListTile(
                leading: const Icon(Icons.auto_awesome),
                title: Text(controller.nowSuggestions.isEmpty ? tr('Ideen holen') : tr('Neue Ideen')),
                enabled: !controller.isWorking,
                onTap: widget.generate,
                trailing: controller.isWorking
                    ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
                    : null,
              ),
            ],
          ),
          for (final recipe in controller.nowSuggestions)
            FormSection(
              children: [
                ListTile(
                  title: Text(recipe.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr(
                          '{0} min · {1} kcal · '
                          '{2} g Protein',
                          [
                            recipe.minutes,
                            GermanFormat.grouped((recipe.totals[Nutrient.kcal] ?? 0)),
                            (recipe.totals[Nutrient.protein] ?? 0).round(),
                          ],
                        ),
                        style: secondary,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        [for (final item in recipe.ingredients) '${GermanFormat.number(item.grams)} g ${item.label}']
                            .join(', '),
                      ),
                    ],
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.add_circle),
                  title: Text(tr('Übernehmen und prüfen'), style: TextStyle(fontWeight: FontWeight.bold)),
                  onTap: () => Navigator.of(context).pop(recipe),
                ),
              ],
            ),
          if (controller.nowNotes.isNotEmpty)
            FormSection(
              footer: tr('Ernährungsweise und Allergene prüft die App selbst; Mengen sind auf dein Ziel skaliert.'),
              children: [
                for (final note in controller.nowNotes)
                  ListTile(dense: true, leading: const Icon(Icons.verified_user_outlined), title: Text(note)),
              ],
            ),
        ],
      ),
    );
  }
}

/// Eigene Rezepte mit Portionen und Vorrat (Meal-Prep): einmal kochen, mehrere Tage eintragen.
class OwnRecipesScreen extends ConsumerWidget {
  const OwnRecipesScreen({super.key, required this.log});

  final void Function(OwnRecipe recipe, double? grams) log;

  /// Mahlzeit der letzten 60 Tage wählen (je Titel die neueste) und als eigenes Rezept sichern.
  Future<void> _fromMeal(BuildContext context, WidgetRef ref) async {
    final today = CalendarDay.today();
    final meals = await ref.read(mealRepositoryProvider).range(from: today.adding(-60), to: today);
    final seen = <String>{};
    final entries = [
      for (final entry in MealRepository.entries(meals)..sort((a, b) => b.date.compareTo(a.date)))
        if (entry.items.isNotEmpty && seen.add(FoodSearch.normalized(entry.title))) entry,
    ];
    if (!context.mounted) return;
    final chosen = await showModalBottomSheet<MealEntry>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        child: entries.isEmpty
            ? Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  tr('Noch keine Mahlzeiten eingetragen. Erst eine Mahlzeit erfassen, dann daraus ein Rezept.'),
                ),
              )
            : ListView(
                shrinkWrap: true,
                children: [
                  for (final entry in entries.take(40))
                    ListTile(
                      title: Text(entry.title),
                      subtitle: Text(mealSummary(entry.items)),
                      onTap: () => Navigator.of(sheet).pop(entry),
                    ),
                ],
              ),
      ),
    );
    if (chosen == null) return;
    final settings = ref.read(coachSettingsProvider);
    settings.ownRecipes = [...settings.ownRecipes, OwnRecipe.fromMeal(chosen.title, chosen.items)];
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(coachSettingsProvider);
    final recipes = settings.ownRecipes;
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Eigene Rezepte')),
        actions: [
          IconButton(
            tooltip: tr('Aus einer Mahlzeit anlegen'),
            icon: const Icon(Icons.add),
            onPressed: () => unawaited(_fromMeal(context, ref)),
          ),
        ],
      ),
      body: recipes.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.restaurant, size: 48),
                    const SizedBox(height: 12),
                    Text(tr('Noch keine eigenen Rezepte'), style: TextStyle(fontWeight: FontWeight.bold)),
                    Text(
                      tr(
                        'Eine eingetragene Mahlzeit wird zum Rezept – mit Portionen und gekochtem Gewicht für Meal-Prep.',
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    // Leerer Zustand mit Knopf (UI-Regeln); vorher nur der Hinweis aufs Gedrückthalten im Tagebuch.
                    FilledButton.icon(
                      icon: const Icon(Icons.add),
                      label: Text(tr('Aus einer Mahlzeit anlegen')),
                      onPressed: () => unawaited(_fromMeal(context, ref)),
                    ),
                  ],
                ),
              ),
            )
          : ListView(
              children: [
                for (final recipe in recipes)
                  Dismissible(
                    key: ValueKey(recipe.id),
                    direction: DismissDirection.endToStart,
                    background: Container(
                      color: AppColors.of(context).alert,
                      alignment: Alignment.centerRight,
                      padding: const EdgeInsets.only(right: 16),
                      child: const Icon(Icons.delete, color: AppPalette.onColor),
                    ),
                    onDismissed: (_) {
                      final before = [...settings.ownRecipes];
                      settings.ownRecipes = [
                        for (final other in before)
                          if (other.id != recipe.id) other,
                      ];
                      ScaffoldMessenger.of(context)
                        ..clearSnackBars()
                        ..showSnackBar(
                          SnackBar(
                            content: Text(tr('„{0}“ gelöscht', [recipe.name])),
                            persist: false,
                            action: SnackBarAction(
                              label: tr('Rückgängig'),
                              onPressed: () => settings.ownRecipes = before,
                            ),
                          ),
                        );
                    },
                    child: ListTile(
                      title: Text(recipe.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: Text(
                        tr(
                          '{0} Portionen à {1} g · '
                          '{2} kcal'
                          '{3}',
                          [
                            recipe.portions,
                            GermanFormat.number(recipe.item().grams.roundToDouble()),
                            GermanFormat.grouped((recipe.item().amounts[Nutrient.kcal] ?? 0)),
                            recipe.remainingPortions == null
                                ? ''
                                : tr(' · noch {0}', [PortionGuess.format(recipe.remainingPortions!)]),
                          ],
                        ),
                        style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
                      ),
                      trailing: IconButton(
                        tooltip: tr('Bearbeiten'),
                        icon: const Icon(Icons.edit_outlined),
                        onPressed: () async {
                          final updated = await Navigator.of(context).push<OwnRecipe>(
                            MaterialPageRoute(fullscreenDialog: true, builder: (_) => OwnRecipeEditor(recipe: recipe)),
                          );
                          if (updated == null) return;
                          settings.ownRecipes = [
                            for (final other in settings.ownRecipes) other.id == updated.id ? updated : other,
                          ];
                        },
                      ),
                      onTap: () async {
                        final grams = await showModalBottomSheet<double>(
                          context: context,
                          showDragHandle: true,
                          isScrollControlled: true,
                          builder: (_) => LogOwnRecipeSheet(recipe: recipe),
                        );
                        if (grams != null) log(recipe, grams);
                      },
                    ),
                  ),
              ],
            ),
    );
  }
}

/// Portionen, gekochtes Gewicht und „Neu gekocht“ (Vorrat auffüllen). Gibt die geänderte Kopie zurück.
class OwnRecipeEditor extends StatefulWidget {
  const OwnRecipeEditor({super.key, required this.recipe});

  final OwnRecipe recipe;

  @override
  State<OwnRecipeEditor> createState() => _OwnRecipeEditorState();
}

class _OwnRecipeEditorState extends State<OwnRecipeEditor> {
  late final OwnRecipe _recipe = OwnRecipe.fromJson(widget.recipe.toJson())!;
  late final _name = TextEditingController(text: _recipe.name);
  late final _cooked = TextEditingController(
    text: _recipe.cookedGrams == null ? '' : _recipe.cookedGrams!.round().toString(),
  );

  @override
  void dispose() {
    _name.dispose();
    _cooked.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final recipe = _recipe;
    final raw = GermanFormat.number(
      recipe.ingredients.fold<double>(0, (sum, item) => sum + item.grams).roundToDouble(),
    );
    final canSave = _name.text.trim().isNotEmpty && recipe.ingredients.isNotEmpty;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Rezept')),
        leading: BarTextButton(tr('Abbrechen'), onPressed: () => Navigator.of(context).pop()),
        leadingWidth: 100,
        actions: [
          TextButton(
            onPressed: canSave
                ? () => Navigator.of(context).pop(
                    recipe
                      ..name = _name.text.trim()
                      ..cookedGrams = parseNumber(_cooked.text),
                  )
                : null,
            child: Text(tr('Sichern')),
          ),
        ],
      ),
      body: ListView(
        children: [
          FormSection(
            footer: tr(
              'Ohne gekochtes Gewicht zählt die Summe der Zutaten ({0} g). Gewogen ist genauer: Beim Kochen '
              'verdunstet Wasser.',
              [raw],
            ),
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: TextField(
                  controller: _name,
                  decoration: InputDecoration(labelText: tr('Name')),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              ListTile(
                title: Text(tr('{0} Portionen', [recipe.portions])),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: tr('Weniger Portionen'),
                      icon: const Icon(Icons.remove),
                      onPressed: recipe.portions > 1 ? () => setState(() => recipe.portions -= 1) : null,
                    ),
                    IconButton(
                      tooltip: tr('Mehr Portionen'),
                      icon: const Icon(Icons.add),
                      onPressed: recipe.portions < 20 ? () => setState(() => recipe.portions += 1) : null,
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: TextField(
                  controller: _cooked,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: InputDecoration(
                    labelText: tr('Gekocht gewogen'),
                    hintText: tr('optional'),
                    suffixText: 'g',
                  ),
                ),
              ),
            ],
          ),
          FormSection(
            children: [
              ListTile(
                leading: const Icon(Icons.soup_kitchen_outlined),
                title: Text(tr('Neu gekocht – {0} Portionen im Vorrat', [recipe.portions])),
                onTap: () => setState(() => recipe.remainingPortions = recipe.portions.toDouble()),
              ),
              if (recipe.remainingPortions case final remaining?) ...[
                LabeledRow(label: tr('Vorrat'), value: tr('{0} Portionen', [PortionGuess.format(remaining)])),
                ListTile(
                  title: Text(tr('Vorrat leeren'), style: TextStyle(color: AppColors.of(context).alert)),
                  onTap: () => setState(() => recipe.remainingPortions = null),
                ),
              ],
            ],
          ),
          FormSection(
            header: tr('Zutaten (ganzer Topf)'),
            children: [
              for (final item in recipe.ingredients)
                Dismissible(
                  key: ValueKey(item.id),
                  direction: DismissDirection.endToStart,
                  background: Container(color: AppColors.of(context).alert),
                  onDismissed: (_) => setState(() => recipe.ingredients.removeWhere((other) => other.id == item.id)),
                  child: LabeledRow(label: item.label, value: item.amountLabel),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Eine Portion oder eine gewogene Menge vom Topf eintragen; gibt die Gramm zurück.
class LogOwnRecipeSheet extends StatefulWidget {
  const LogOwnRecipeSheet({super.key, required this.recipe});

  final OwnRecipe recipe;

  @override
  State<LogOwnRecipeSheet> createState() => _LogOwnRecipeSheetState();
}

class _LogOwnRecipeSheetState extends State<LogOwnRecipeSheet> {
  final _grams = TextEditingController();

  @override
  void dispose() {
    _grams.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final portion = widget.recipe.item();
    final grams = parseNumber(_grams.text) ?? 0;
    final theme = Theme.of(context);
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.recipe.name, style: theme.textTheme.titleMedium, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            Text(
              tr('PORTIONEN À {0} G', [GermanFormat.number(portion.grams.roundToDouble())]),
              style: theme.textTheme.labelMedium,
            ),
            const SizedBox(height: 6),
            Row(
              spacing: 8,
              children: [
                for (final count in PortionGuess.quickCounts)
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(portion.grams * count),
                      child: Text(PortionGuess.format(count)),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Text(tr('ODER GEWOGEN'), style: theme.textTheme.labelMedium),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _grams,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: InputDecoration(hintText: tr('Gramm vom Topf'), suffixText: 'g'),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                TextButton(
                  onPressed: grams > 0 ? () => Navigator.of(context).pop(grams) : null,
                  child: Text(tr('Eintragen')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Woche: Energie je Tag gegen das Ziel, Protein im Schnitt, Trainingstage, Gewichtstrend – und die KI-Auswertung.
class NutritionWeekScreen extends StatelessWidget {
  const NutritionWeekScreen({
    super.key,
    required this.summary,
    required this.today,
    required this.weights,
    required this.goal,
    required this.review,
  });

  final NutritionWeekSummary summary;
  final CalendarDay today;
  final List<WeightEntry> weights;
  final NutritionGoal goal;
  final Widget review;

  /// Ampel aus den Schutzgrenzen: zu schnell abnehmen ist nicht nachhaltig.
  static String? paceNote(NutritionGoal goal, double percent) {
    if (goal == NutritionGoal.lose && percent < -GoalRules.maxLossPercentPerWeek) {
      return tr('Du nimmst schneller ab als 1 % pro Woche – etwas mehr essen, damit es nachhaltig bleibt.');
    }
    if (goal == NutritionGoal.lose && percent > 0) {
      return tr('Das Gewicht steigt trotz Ziel Abnehmen – Einträge und Portionen prüfen.');
    }
    if (goal == NutritionGoal.gain && percent > GoalRules.maxGainPercentPerWeek) {
      return tr('Du nimmst schneller zu als geplant – Überschuss etwas verringern.');
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final trend = WeightTrend.trend(weights, today: CalendarDay.today());
    final maxY = [
      for (final day in summary.days) ...[day.kilocalories, ?day.targetKilocalories],
    ].fold<double>(500, math.max);
    return Scaffold(
      appBar: AppBar(title: Text(tr('Woche'))),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          FormSection(
            // Woche des gewählten Tages, nicht immer die laufende.
            header: switch (summary.days.firstOrNull?.day) {
              final monday? when monday.adding(6) < today => FeedWeek(monday: monday, entries: const []).title,
              _ => tr('Diese Woche'),
            },
            footer: tr('Nur Tage mit Einträgen zählen für den Schnitt. Orange = Trainingstag, Raute = Tagesziel.'),
            children: [
              Semantics(
                label: tr('Kalorien je Tag, Raute = Ziel, orange = Trainingstag'),
                excludeSemantics: true,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 16, 16, 8),
                  child: SizedBox(
                    height: 180,
                    child: BarChart(
                      BarChartData(
                        maxY: maxY * 1.1,
                        barGroups: [
                          for (final (index, day) in summary.days.indexed)
                            BarChartGroupData(
                              x: index,
                              barRods: [
                                BarChartRodData(
                                  toY: day.kilocalories,
                                  width: 18,
                                  color: day.trained ? AppColors.of(context).caution : theme.colorScheme.primary,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                              ],
                            ),
                        ],
                        titlesData: FlTitlesData(
                          topTitles: const AxisTitles(),
                          rightTitles: const AxisTitles(),
                          leftTitles: valueAxis(reservedSize: 40),
                          bottomTitles: AxisTitles(
                            sideTitles: SideTitles(
                              showTitles: true,
                              getTitlesWidget: (value, meta) => SideTitleWidget(
                                meta: meta,
                                child: AxisLabel(Weekday.of(summary.days[value.toInt()].day).short),
                              ),
                            ),
                          ),
                        ),
                        borderData: FlBorderData(show: false),
                      ),
                    ),
                  ),
                ),
              ),
              // Ziele als Rauten über den Balken (fl_chart kennt keine Punkte im Balkendiagramm).
              Padding(
                padding: const EdgeInsets.fromLTRB(56, 0, 16, 8),
                child: Row(
                  children: [
                    for (final day in summary.days)
                      Expanded(
                        child: Text(
                          day.targetKilocalories == null ? '' : '◆ ${GermanFormat.grouped(day.targetKilocalories!)}',
                          textAlign: TextAlign.center,
                          style: AppText.caption(context).copyWith(color: theme.colorScheme.onSurfaceVariant),
                        ),
                      ),
                  ],
                ),
              ),
              if (summary.averageKilocalories case final average?)
                LabeledRow(
                  label: tr('Schnitt'),
                  value: tr(
                    '{0} kcal'
                    '{1}',
                    [
                      GermanFormat.grouped(average),
                      summary.averageTargetKilocalories == null
                          ? ''
                          : tr(' · Ziel {0}', [GermanFormat.grouped(summary.averageTargetKilocalories!)]),
                    ],
                  ),
                ),
              if (summary.averageProtein case final protein?)
                LabeledRow(label: tr('Protein im Schnitt'), value: '${protein.toInt()} g'),
            ],
          ),
          if (trend != null)
            FormSection(
              header: tr('Gewicht'),
              children: [
                LabeledRow(
                  label: tr('Trend'),
                  value: tr('{0} % pro Woche', [GermanFormat.decimal(trend.weeklyPercent)]),
                ),
                if (paceNote(goal, trend.weeklyPercent) case final note?)
                  ListTile(
                    dense: true,
                    leading: Icon(Icons.warning_amber, color: AppColors.of(context).caution),
                    title: Text(note, style: TextStyle(color: AppColors.of(context).caution)),
                  ),
              ],
            ),
          review,
        ],
      ),
    );
  }
}
