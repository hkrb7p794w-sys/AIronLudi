import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/storage.dart';
import '../../services/providers.dart';
import '../../ui/components.dart';
import '../../ui/state_views.dart';
import '../../ui/tokens.dart';
import '../nutrition/meal_editor.dart';
import '../nutrition/nutrition_controller.dart';
import '../subscription/plus_views.dart';
import 'offer_controller.dart';
import 'recipe_controller.dart';

int _rounded(double? value) => (value ?? 0).round();

/// Ein Rezept mit Zutaten und Schritten; „Als Mahlzeit eintragen …“ öffnet den Entwurf (Port von `RecipeDetailView`).
/// Aus dem Wochenplan geöffnet ([controller]) zusätzlich „Anderes Gericht vorschlagen“ und der Haken „Eingetragen“.
class RecipeDetailScreen extends ConsumerStatefulWidget {
  const RecipeDetailScreen({super.key, required this.recipe, this.controller, this.offers, this.favorites = const []});

  final Recipe recipe;

  /// Wochenplan, aus dem das Rezept stammt; ohne ihn (Kühlschrank, „Was jetzt?“) kein Tauschen.
  final RecipeController? controller;

  /// Angebote der Woche: Vorschläge zum Tauschen dürfen sie nutzen.
  final OfferController? offers;
  final List<String> favorites;

  @override
  ConsumerState<RecipeDetailScreen> createState() => _RecipeDetailScreenState();
}

class _RecipeDetailScreenState extends ConsumerState<RecipeDetailScreen> {
  /// Erst beim Eintragen angelegt (nicht in `dispose`, dort ist `ref` nicht mehr nutzbar).
  NutritionController? _nutritionController;

  NutritionController get _nutrition => _nutritionController ??= NutritionController(
    meals: ref.read(mealRepositoryProvider),
    settings: ref.read(coachSettingsProvider),
    ai: ref.read(aiClientProvider),
    openFoodFacts: ref.read(openFoodFactsProvider),
  );
  late bool _logged = widget.controller?.logged.contains(widget.recipe.id) ?? false;

  bool _swapping = false;
  String? _swapError;
  List<Recipe> _suggestions = const [];

  @override
  void dispose() {
    _nutritionController?.dispose();
    super.dispose();
  }

  /// Steht das Rezept (noch) im Plan? Nur dann lässt es sich tauschen.
  bool get _inPlan =>
      widget.controller?.plan?.days.any((day) => day.recipes.any((recipe) => recipe.id == widget.recipe.id)) ?? false;

  Future<void> _log() async {
    final recipe = widget.recipe;
    final draft = MealDraft(
      title: recipe.title,
      category: NutritionController.category(DateTime.now()),
      hint: tr('Aus Rezeptidee (Nährwerte KI-geschätzt)'),
      items: recipe.ingredients,
    );
    _nutrition.present(draft);
    final foods = await ref.read(mealRepositoryProvider).foods();
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => MealEditorScreen(draft: draft, controller: _nutrition, foods: foods),
      ),
    );
    if (_nutrition.lastSaved != null && mounted) {
      widget.controller?.markLogged(recipe.id);
      setState(() => _logged = true);
    }
  }

  Future<void> _loadSuggestions() async {
    final controller = widget.controller;
    if (controller == null || _swapping) return;
    if (!await requirePlusAI(context, ref, RecipeSwap.task) || !mounted) return;
    setState(() {
      _swapping = true;
      _swapError = null;
    });
    final settings = ref.read(coachSettingsProvider);
    final offers =
        widget.offers?.forRecipes(
          from: controller.start,
          to: controller.start.adding(controller.length - 1),
          diet: settings.nutrition.diet,
          allergens: settings.recipes.allergens,
        ) ??
        const <StoreOffer>[];
    final result = await controller.swapSuggestions(
      widget.recipe,
      ai: ref.read(aiClientProvider),
      settings: settings,
      favorites: widget.favorites,
      offers: offers,
    );
    if (!mounted) return;
    setState(() {
      _swapping = false;
      _suggestions = result.recipes;
      _swapError = result.error;
    });
  }

  Future<void> _take(Recipe suggestion) async {
    final controller = widget.controller;
    if (controller == null) return;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    if (!await controller.replace(widget.recipe.id, suggestion)) return;
    messenger.showSnackBar(SnackBar(content: Text(tr('„{0}“ steht jetzt im Plan.', [suggestion.title]))));
    navigator.pop();
  }

  String _summary(Recipe recipe) {
    final totals = recipe.totals;
    final ingredients = [for (final item in recipe.ingredients.take(4)) item.name].join(', ');
    return tr(
      '{0} min · {1} kcal · '
      '{2} g Protein\n{3}',
      [
        recipe.minutes,
        GermanFormat.grouped(totals[Nutrient.kcal] ?? 0),
        _rounded(totals[Nutrient.protein]),
        ingredients,
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final recipe = widget.recipe;
    final totals = recipe.totals;
    final primary = Theme.of(context).colorScheme.primary;
    final servings = ref.watch(coachSettingsProvider).recipes.servings;
    return Scaffold(
      appBar: AppBar(title: Text(recipe.title)),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          FormSection(
            children: [
              LabeledRow(label: tr('Mahlzeit'), value: recipe.meal.label),
              LabeledRow(label: tr('Zubereitung'), value: tr('{0} min', [recipe.minutes])),
              LabeledRow(
                label: tr('Energie'),
                value: tr('{0} kcal', [GermanFormat.grouped(totals[Nutrient.kcal] ?? 0)]),
              ),
              LabeledRow(
                label: tr('Protein · KH · Fett'),
                value: [
                  for (final nutrient in const [Nutrient.protein, Nutrient.carbs, Nutrient.fat])
                    '${_rounded(totals[nutrient])} g',
                ].join(' · '),
              ),
              if (totals[Nutrient.fiber] case final fiber?)
                LabeledRow(label: tr('Ballaststoffe'), value: '${fiber.round()} g'),
            ],
          ),
          FormSection(
            header: tr('Zutaten (1 Person)'),
            footer: servings > 1
                ? tr(
                    'Zum Kochen für {0} Personen alle Mengen mal {1} nehmen – die Einkaufsliste rechnet das '
                    'schon.',
                    [servings, servings],
                  )
                : null,
            children: [
              for (final item in recipe.ingredients) LabeledRow(label: item.name, value: RecipeAmounts.label(item)),
            ],
          ),
          if (recipe.steps.isNotEmpty)
            FormSection(
              header: tr('Zubereitung'),
              children: [
                for (final (index, step) in recipe.steps.indexed)
                  ListTile(
                    leading: CircleAvatar(radius: 10, child: Text('${index + 1}', style: AppText.caption(context))),
                    title: Text(tr(step)),
                  ),
              ],
            ),
          FormSection(
            footer: tr('Öffnet den Entwurf: Menge (½, 2 Portionen), Zutaten und Zeitpunkt anpassen, dann speichern.'),
            children: [
              // Erst prüfen: Portion, Zutaten tauschen, Zeitpunkt – nichts landet ungefragt im Tagebuch.
              ListTile(
                leading: Icon(_logged ? Icons.check : Icons.add),
                title: Text(_logged ? tr('Eingetragen') : tr('Als Mahlzeit eintragen …')),
                textColor: primary,
                onTap: _log,
              ),
            ],
          ),
          if (_inPlan)
            FormSection(
              header: tr('Passt nicht?'),
              footer: tr(
                'Drei andere Gerichte für dieselbe Mahlzeit mit gleicher Energie, nichts, was schon im Plan steht – '
                'bevorzugt mit Zutaten, die du diese Woche ohnehin kaufst.',
              ),
              children: [
                ListTile(
                  enabled: !_swapping,
                  leading: const Icon(Icons.swap_horiz),
                  title: Text(_suggestions.isEmpty ? tr('Anderes Gericht vorschlagen') : tr('Andere Vorschläge')),
                  textColor: primary,
                  trailing: _swapping
                      ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
                      : null,
                  onTap: _loadSuggestions,
                ),
                if (_swapError case final error?)
                  ErrorNotice(
                    title: tr('Keine anderen Gerichte'),
                    message: error,
                    busy: _swapping,
                    onRetry: _loadSuggestions,
                  ),
                for (final suggestion in _suggestions)
                  ListTile(
                    title: Text(suggestion.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text(_summary(suggestion)),
                    isThreeLine: true,
                    trailing: Text(tr('Nehmen'), style: TextStyle(color: primary)),
                    onTap: () => _take(suggestion),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}
