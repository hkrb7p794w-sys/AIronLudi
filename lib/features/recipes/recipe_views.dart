import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/user_providers.dart';
import '../../data/repositories/meal_repository.dart';
import '../../data/storage.dart';
import '../../services/providers.dart';
import '../../ui/components.dart';
import '../../ui/state_views.dart';
import '../../ui/tokens.dart';
import '../activities/activity_parts.dart';
import '../nutrition/meal_editor.dart';
import '../nutrition/nutrition_controller.dart';
import '../today/now_views.dart';
import 'cook_plan_views.dart';
import 'offer_controller.dart';
import 'offer_views.dart';
import 'pantry_views.dart';
import 'recipe_controller.dart';
import 'shopping_list_views.dart';

export 'shopping_list_views.dart';

int _rounded(double? value) => (value ?? 0).round();

/// Rezeptideen für einen frei gewählten Zeitraum, passend zu Zielen und Ernährungsweise; dazu die Einkaufsliste (Port
/// von `RecipesView`).
class RecipesScreen extends ConsumerStatefulWidget {
  const RecipesScreen({super.key});

  @override
  ConsumerState<RecipesScreen> createState() => _RecipesScreenState();
}

class _RecipesScreenState extends ConsumerState<RecipesScreen> {
  late final RecipeController _controller = RecipeController(
    store: ref.read(settingsStoreProvider),
    folder: ref.read(userDirectoryProvider),
  )..addListener(_changed);
  late final OfferController _offers = OfferController(
    store: ref.read(settingsStoreProvider),
    folder: ref.read(userDirectoryProvider),
  )..addListener(_changed);
  List<StoredMeal> _meals = const [];
  List<StoredFood> _foods = const [];

  @override
  void initState() {
    super.initState();
    unawaited(_controller.load());
    unawaited(_loadOffers());
    unawaited(_reload());
  }

  /// Gespeicherte Angebote laden und, wenn ein Angebotswechsel war, die der Lieblingsmärkte suchen (beim Öffnen nur
  /// bei KI-Stufe „Vollständig“; sonst beim Erstellen der Rezepte).
  Future<void> _loadOffers() async {
    await _offers.load();
    if (mounted) await _offers.refreshAuto(ref.read(aiClientProvider));
  }

  @override
  void dispose() {
    _controller
      ..removeListener(_changed)
      ..dispose();
    _offers
      ..removeListener(_changed)
      ..dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _reload() async {
    final repository = ref.read(mealRepositoryProvider);
    final results = await (repository.all(), repository.foods()).wait;
    if (!mounted) return;
    _meals = results.$1;
    _foods = results.$2;
    _update();
  }

  void _update() => _controller.update(
    settings: ref.read(coachSettingsProvider),
    garminProfile: ref.read(garminSyncServiceProvider).profile,
    meals: _meals,
  );

  /// Letzte Anfrage („Fehlende Tage“ oder alles), damit „Erneut versuchen“ dieselbe wiederholt.
  bool _lastMissingOnly = false;

  Future<void> _generate({bool missingOnly = false}) {
    final settings = ref.read(coachSettingsProvider);
    final ai = ref.read(aiClientProvider);
    return _controller.generate(
      ai: ai,
      settings: settings,
      favorites: [for (final food in _foods.take(15)) food.name],
      missingOnly: _lastMissingOnly = missingOnly,
      // Angebote der Lieblingsmärkte vorher suchen, falls noch nicht geschehen (angetippt: auch bei „Nur auf Anfrage“).
      loadOffers: () async {
        if (_offers.use) await _offers.refreshAuto(ai, trigger: AITrigger.user);
        return _offers.forRecipes(
          from: _controller.start,
          to: _controller.start.adding(_controller.length - 1),
          diet: settings.nutrition.diet,
          allergens: settings.recipes.allergens,
        );
      },
    );
  }

  Future<void> _pickStart() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _controller.start.referenceDate,
      firstDate: now,
      lastDate: now.add(const Duration(days: 60)),
      locale: const Locale('de', 'DE'),
    );
    if (picked == null) return;
    _controller.setPeriod(start: CalendarDay.fromDate(picked), days: _controller.length);
    _update();
  }

  void _setLength(int days) {
    _controller.setPeriod(start: _controller.start, days: days);
    _update();
  }

  @override
  Widget build(BuildContext context) {
    // Ziele hängen an Profil, Plan und Ernährungszielen.
    ref.listen(coachSettingsProvider, (_, _) => _update());
    final controller = _controller;
    final plan = controller.plan;
    final first = controller.targets.firstOrNull;
    final last = controller.targets.lastOrNull;
    final secondary = Theme.of(context).colorScheme.onSurfaceVariant;
    return Scaffold(
      appBar: AppBar(title: const Text('Rezeptideen')),
      body: Stack(
        children: [
          ListView(
            padding: const EdgeInsets.only(bottom: 32),
            children: [
              FormSection(
                footer:
                    'Aus dem Kühlschrank: Foto machen, die KI schlägt passende Gerichte vor und fragt nach, wenn nur '
                    'Kleinigkeiten wie Butter oder Milch fehlen.',
                children: [
                  ListTile(
                    leading: const Icon(Icons.kitchen_outlined),
                    title: const Text('Was koche ich daraus? (Foto)'),
                    trailing: const DisclosureChevron(),
                    onTap: () =>
                        Navigator.of(context)
                            .push(MaterialPageRoute<void>(builder: (_) => const PantryRecipesScreen())),
                  ),
                ],
              ),
              FormSection(
                footer: 'Für dich, eine verbundene Person oder euch beide; auch zum Vorkochen für mehrere Tage.',
                children: [
                  ListTile(
                    leading: const Icon(Icons.people_outline),
                    title: const Text('Kochen planen: für wen, wie viel'),
                    trailing: const DisclosureChevron(),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => CookPlanScreen(
                          recipes: controller,
                          favorites: [for (final food in _foods.take(10)) food.name],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              OfferSummarySection(
                controller: _offers,
                onOpen: () async {
                  await Navigator.of(context)
                      .push(MaterialPageRoute<void>(builder: (_) => OfferScreen(controller: _offers)));
                  // Neu eingetragene Märkte gleich suchen (nach der KI-Stufe, wie beim Öffnen).
                  if (mounted) unawaited(_offers.refreshAuto(ref.read(aiClientProvider)));
                },
              ),
              FormSection(
                children: [
                  ListTile(title: const Text('Ab'), trailing: Text(formatDay(controller.start)), onTap: _pickStart),
                  ListTile(
                    title: Text('${controller.length} ${controller.length == 1 ? 'Tag' : 'Tage'}'),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'Weniger',
                          icon: const Icon(Icons.remove),
                          onPressed: controller.length > 1 ? () => _setLength(controller.length - 1) : null,
                        ),
                        IconButton(
                          tooltip: 'Mehr',
                          icon: const Icon(Icons.add),
                          onPressed: controller.length < RecipePlanner.maxPeriodDays
                              ? () => _setLength(controller.length + 1)
                              : null,
                        ),
                      ],
                    ),
                  ),
                  if (first != null && last != null)
                    ListTile(
                      title: Text(
                        first.day == last.day
                            ? formatDay(first.day)
                            : '${shortDate(first.day)} – ${shortDate(last.day)}',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        'Ziel je Tag: ${GermanFormat.grouped(first.kcal)} kcal, ${first.protein.toInt()} g Protein, '
                        '${first.carbs.toInt()} g KH – der Durchschnitt deiner Woche, an jedem Tag gleich. Die KI '
                        'schlägt Gerichte vor; die App prüft Ernährungsweise und Allergene und passt die Mengen an.',
                      ),
                    ),
                  ListTile(
                    enabled: !controller.isWorking,
                    leading: const Icon(Icons.auto_awesome),
                    title: Text(plan == null ? 'Rezeptideen erstellen' : 'Neu erstellen'),
                    textColor: Theme.of(context).colorScheme.primary,
                    onTap: _generate,
                  ),
                  if (plan != null && controller.missing.isNotEmpty)
                    ListTile(
                      enabled: !controller.isWorking,
                      leading: const Icon(Icons.add_circle_outline),
                      title: Text('Fehlende Tage erstellen (${controller.missing.length})'),
                      onTap: () => _generate(missingOnly: true),
                    ),
                  ListTile(
                    leading: const Icon(Icons.tune),
                    title: const Text('Wünsche und Allergene'),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => const RecipePreferencesScreen()),
                    ),
                  ),
                  if (controller.errorMessage case final error?)
                    ErrorNotice(
                      title: 'Rezeptideen nicht erstellt',
                      message: error,
                      busy: controller.isWorking,
                      onRetry: () => unawaited(_generate(missingOnly: _lastMissingOnly)),
                    ),
                ],
              ),
              if (controller.gaps.isNotEmpty)
                FormSection(
                  header: 'Wird gezielt ausgeglichen',
                  footer: 'Aus deinen erfassten Mahlzeiten der letzten 14 Tage (unter 80 % des Ziels).',
                  children: [for (final gap in controller.gaps) ListTile(dense: true, title: Text(gap))],
                ),
              if (plan != null) ...[
                if (plan.notes.isNotEmpty)
                  FormSection(
                    header: 'Prüfung',
                    children: [
                      for (final note in plan.notes)
                        ListTile(dense: true, leading: const Icon(Icons.verified_user_outlined), title: Text(note)),
                    ],
                  ),
                for (final target in controller.targets) _RecipeDaySection(target: target, day: plan.day(target.day)),
                FormSection(
                  footer:
                      'Quelle: ${plan.source}. Nährwerte der Zutaten sind KI-Schätzungen wie bei der Mahlzeiten-Analyse.',
                  children: [
                    ListTile(
                      leading: const Icon(Icons.shopping_cart_outlined),
                      title: const Text('Einkaufsliste für den Zeitraum'),
                      trailing: const DisclosureChevron(),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => ShoppingListScreen(controller: controller, offers: _offers),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              if (plan == null && !controller.isWorking)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    'Noch keine Rezeptideen für diesen Zeitraum.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: secondary),
                  ),
                ),
            ],
          ),
          if (controller.isWorking)
            Center(
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 12,
                    children: [
                      const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                      // Große Schrift: umbrechen statt über den Rand laufen.
                      Flexible(
                        child: Text('Rezepte werden erstellt …', style: TextStyle(color: secondary)),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _RecipeDaySection extends StatelessWidget {
  const _RecipeDaySection({required this.target, required this.day});

  final RecipeDayTarget target;
  final RecipeDay? day;

  @override
  Widget build(BuildContext context) {
    final day = this.day;
    final secondary = Theme.of(context).colorScheme.onSurfaceVariant;
    return FormSection(
      header: formatDay(target.day),
      children: [
        if (day == null)
          ListTile(
            title: Text(
              'Für diesen Tag gibt es noch keine Rezepte – oben „Fehlende Tage erstellen“.',
              style: AppText.footnote(context).copyWith(color: secondary),
            ),
          )
        else ...[
          for (final recipe in day.recipes)
            ListTile(
              title: Text(recipe.title, style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text(
                '${recipe.meal.label} · ${recipe.minutes} min · ${GermanFormat.grouped(recipe.totals[Nutrient.kcal] ?? 0)} kcal · '
                '${_rounded(recipe.totals[Nutrient.protein])} g Protein',
              ),
              trailing: const DisclosureChevron(),
              onTap: () =>
                  Navigator.of(context)
                      .push(MaterialPageRoute<void>(builder: (_) => RecipeDetailScreen(recipe: recipe))),
            ),
          ListTile(
            dense: true,
            title: Text(
              'Summe: ${GermanFormat.grouped(day.totals[Nutrient.kcal] ?? 0)} kcal, ${_rounded(day.totals[Nutrient.protein])} g Protein'
              '${day.scale == 1 ? '' : ' · Mengen ×${GermanFormat.number(day.scale)}'}',
              style: TextStyle(color: secondary),
            ),
          ),
        ],
      ],
    );
  }
}

/// Ein Rezept mit Zutaten und Schritten; „Als Mahlzeit eintragen …“ öffnet den Entwurf (Port von `RecipeDetailView`).
class RecipeDetailScreen extends ConsumerStatefulWidget {
  const RecipeDetailScreen({super.key, required this.recipe});

  final Recipe recipe;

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
  bool _logged = false;

  @override
  void dispose() {
    _nutritionController?.dispose();
    super.dispose();
  }

  Future<void> _log() async {
    final recipe = widget.recipe;
    final draft = MealDraft(
      title: recipe.title,
      category: NutritionController.category(DateTime.now()),
      hint: 'Aus Rezeptidee (Nährwerte KI-geschätzt)',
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
    if (_nutrition.lastSaved != null && mounted) setState(() => _logged = true);
  }

  @override
  Widget build(BuildContext context) {
    final recipe = widget.recipe;
    final totals = recipe.totals;
    return Scaffold(
      appBar: AppBar(title: Text(recipe.title)),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          FormSection(
            children: [
              LabeledRow(label: 'Mahlzeit', value: recipe.meal.label),
              LabeledRow(label: 'Zubereitung', value: '${recipe.minutes} min'),
              LabeledRow(label: 'Energie', value: '${GermanFormat.grouped(totals[Nutrient.kcal] ?? 0)} kcal'),
              LabeledRow(
                label: 'Protein · KH · Fett',
                value: [
                  for (final nutrient in const [Nutrient.protein, Nutrient.carbs, Nutrient.fat])
                    '${_rounded(totals[nutrient])} g',
                ].join(' · '),
              ),
              if (totals[Nutrient.fiber] case final fiber?)
                LabeledRow(label: 'Ballaststoffe', value: '${fiber.round()} g'),
            ],
          ),
          FormSection(
            header: 'Zutaten (1 Person)',
            children: [
              for (final item in recipe.ingredients)
                LabeledRow(label: item.name, value: '${GermanFormat.number(item.grams)} g'),
            ],
          ),
          if (recipe.steps.isNotEmpty)
            FormSection(
              header: 'Zubereitung',
              children: [
                for (final (index, step) in recipe.steps.indexed)
                  ListTile(
                    leading: CircleAvatar(radius: 10, child: Text('${index + 1}', style: AppText.caption(context))),
                    title: Text(step),
                  ),
              ],
            ),
          FormSection(
            footer: 'Öffnet den Entwurf: Menge (½, 2 Portionen), Zutaten und Zeitpunkt anpassen, dann speichern.',
            children: [
              // Erst prüfen: Portion, Zutaten tauschen, Zeitpunkt – nichts landet ungefragt im Tagebuch.
              ListTile(
                leading: Icon(_logged ? Icons.check : Icons.add),
                title: Text(_logged ? 'Eingetragen' : 'Als Mahlzeit eintragen …'),
                textColor: Theme.of(context).colorScheme.primary,
                onTap: _log,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Wünsche und Allergene für die Rezeptideen (Port von `RecipePreferencesView`).
class RecipePreferencesScreen extends ConsumerStatefulWidget {
  const RecipePreferencesScreen({super.key});

  @override
  ConsumerState<RecipePreferencesScreen> createState() => _RecipePreferencesScreenState();
}

class _RecipePreferencesScreenState extends ConsumerState<RecipePreferencesScreen> {
  // In initState anlegen, nicht lazy: sonst legt erst dispose den Controller an (ref nach dem Abbau).
  late final TextEditingController _dislikes;

  @override
  void initState() {
    super.initState();
    _dislikes = TextEditingController(text: ref.read(coachSettingsProvider).recipes.dislikes);
  }

  @override
  void dispose() {
    _dislikes.dispose();
    super.dispose();
  }

  void _change(void Function(RecipePreferences recipes) change) {
    final settings = ref.read(coachSettingsProvider);
    final recipes = settings.recipes;
    change(recipes);
    settings.recipes = recipes;
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(coachSettingsProvider);
    final recipes = settings.recipes;
    Widget stepper(String text, {required VoidCallback? less, required VoidCallback? more}) => ListTile(
      title: Text(text),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(tooltip: 'Weniger', icon: const Icon(Icons.remove), onPressed: less),
          IconButton(tooltip: 'Mehr', icon: const Icon(Icons.add), onPressed: more),
        ],
      ),
    );
    return Scaffold(
      appBar: AppBar(
        title: const Text('Rezept-Wünsche'),
        automaticallyImplyLeading: false,
        actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Fertig'))],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          FormSection(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: DropdownButtonFormField<Diet>(
                  initialValue: settings.nutrition.diet,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Ernährungsweise'),
                  items: [for (final diet in Diet.values) DropdownMenuItem(value: diet, child: Text(diet.label))],
                  onChanged: (diet) {
                    if (diet == null) return;
                    final nutrition = settings.nutrition..diet = diet;
                    settings.nutrition = nutrition;
                  },
                ),
              ),
            ],
          ),
          FormSection(
            header: 'Allergene und Unverträglichkeiten',
            children: [
              for (final allergen in Allergen.values)
                SwitchListTile.adaptive(
                  title: Text(allergen.label),
                  value: recipes.allergens.contains(allergen),
                  onChanged: (on) => _change((recipes) {
                    final allergens = {...recipes.allergens};
                    on ? allergens.add(allergen) : allergens.remove(allergen);
                    recipes.allergens = allergens;
                  }),
                ),
            ],
          ),
          FormSection(
            header: 'Wünsche',
            footer:
                'Allergene prüft die App bei jeder Zutat noch einmal selbst und verwirft unpassende Rezepte. Bei einer '
                'ernsten Allergie trotzdem jede Zutat selbst kontrollieren.',
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: TextField(
                  controller: _dislikes,
                  minLines: 1,
                  maxLines: 3,
                  decoration: const InputDecoration(labelText: 'Mag ich nicht, z. B. Pilze, Koriander'),
                  onChanged: (text) => _change((recipes) => recipes.dislikes = text),
                ),
              ),
              stepper(
                'Höchstens ${recipes.maxMinutes} min Zubereitung',
                less: recipes.maxMinutes > 10 ? () => _change((recipes) => recipes.maxMinutes -= 5) : null,
                more: recipes.maxMinutes < 90 ? () => _change((recipes) => recipes.maxMinutes += 5) : null,
              ),
              SwitchListTile.adaptive(
                title: const Text('Snack pro Tag'),
                value: recipes.snacks,
                onChanged: (on) => _change((recipes) => recipes.snacks = on),
              ),
              SwitchListTile.adaptive(
                title: const Text('Abends für den nächsten Mittag mitkochen'),
                value: recipes.mealPrep,
                onChanged: (on) => _change((recipes) => recipes.mealPrep = on),
              ),
              stepper(
                'Einkauf für ${recipes.servings} ${recipes.servings == 1 ? 'Person' : 'Personen'}',
                less: recipes.servings > 1 ? () => _change((recipes) => recipes.servings -= 1) : null,
                more: recipes.servings < 6 ? () => _change((recipes) => recipes.servings += 1) : null,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
