import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/edition.dart';
import '../../app/user_providers.dart';
import '../../data/repositories/meal_repository.dart';
import '../../data/storage.dart';
import '../../services/providers.dart';
import '../../services/store/subscription_service.dart';
import '../../ui/components.dart';
import '../../ui/dates.dart';
import '../../ui/state_views.dart';
import '../../ui/tokens.dart';
import '../activities/activity_parts.dart';
import '../subscription/plus_views.dart';
import '../today/now_views.dart';
import 'cook_plan_views.dart';
import 'offer_controller.dart';
import 'offer_views.dart';
import 'pantry_views.dart';
import 'recipe_controller.dart';
import 'recipe_detail_screen.dart';
import 'shopping_list_views.dart';

export 'recipe_detail_screen.dart';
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
  late final OfferController _offers;
  late final bool _hasOffers = ref.read(editionProvider).hasGroceryOffers;
  List<StoredMeal> _meals = const [];
  List<StoredFood> _foods = const [];

  @override
  void initState() {
    super.initState();
    _offers = OfferController(store: ref.read(settingsStoreProvider), folder: ref.read(userDirectoryProvider))
      ..addListener(_changed);
    unawaited(_controller.load());
    if (_hasOffers) unawaited(_loadOffers());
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

  Future<void> _generate({bool missingOnly = false}) async {
    if (!await requirePlusAI(context, ref, 'weekly_recipes') || !mounted) return;
    final settings = ref.read(coachSettingsProvider);
    final ai = ref.read(aiClientProvider);
    return _controller.generate(
      ai: ai,
      settings: settings,
      favorites: [for (final food in _foods.take(15)) food.name],
      missingOnly: _lastMissingOnly = missingOnly,
      // Angebote der Lieblingsmärkte vorher suchen, falls noch nicht geschehen (angetippt: auch bei „Nur auf Anfrage“).
      loadOffers: !_hasOffers
          ? null
          : () async {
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

  /// „Neu erstellen“ ersetzt den ganzen Plan: erst nachfragen, damit kein Tippen aus Versehen getauschte Gerichte,
  /// Haken und die abgehakte Einkaufsliste verwirft.
  Future<void> _regenerate() async {
    if (_controller.plan != null) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(tr('Plan neu erstellen?')),
          content: Text(
            tr(
              'Alle Gerichte werden ersetzt – diesmal andere. Getauschte Gerichte, Haken und die abgehakte Einkaufsliste '
              'gehen verloren.',
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(tr('Abbrechen'))),
            TextButton(onPressed: () => Navigator.of(context).pop(true), child: Text(tr('Neu erstellen'))),
          ],
        ),
      );
      if (!(ok ?? false) || !mounted) return;
    }
    await _generate();
  }

  Future<void> _pickStart() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _controller.start.referenceDate,
      firstDate: now,
      lastDate: now.add(const Duration(days: 60)),
      locale: pickerLocale,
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
      appBar: AppBar(title: Text(tr('Rezeptideen'))),
      body: Stack(
        children: [
          ListView(
            padding: const EdgeInsets.only(bottom: 32),
            children: [
              // „Was koche ich heute?“ ohne Scrollen: die Gerichte von heute zuerst (unten steht die ganze Woche).
              if (plan?.day(CalendarDay.today()) case final today? when today.recipes.isNotEmpty)
                _RecipeDaySection(
                  title: tr('Heute'),
                  target: controller.targets.firstWhereOrNull((target) => target.day == today.day),
                  day: today,
                  controller: controller,
                  offers: _offers,
                  favorites: [for (final food in _foods.take(15)) food.name],
                ),
              FormSection(
                footer: tr(
                  'Aus dem Kühlschrank: Foto machen, die KI schlägt passende Gerichte vor und fragt nach, wenn nur '
                  'Kleinigkeiten wie Butter oder Milch fehlen.',
                ),
                children: [
                  ListTile(
                    leading: const Icon(Icons.kitchen_outlined),
                    title: Text(tr('Was koche ich daraus? (Foto)')),
                    trailing: const DisclosureChevron(),
                    onTap: () =>
                        Navigator.of(context)
                            .push(MaterialPageRoute<void>(builder: (_) => const PantryRecipesScreen())),
                  ),
                ],
              ),
              FormSection(
                footer: tr('Für dich, eine verbundene Person oder euch beide; auch zum Vorkochen für mehrere Tage.'),
                children: [
                  ListTile(
                    leading: const Icon(Icons.people_outline),
                    title: Text(tr('Kochen planen: für wen, wie viel')),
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
              if (_hasOffers)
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
                  ListTile(title: Text(tr('Ab')), trailing: Text(formatDay(controller.start)), onTap: _pickStart),
                  ListTile(
                    title: Text(controller.length == 1 ? tr('1 Tag') : tr('{0} Tage', [controller.length])),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: tr('Weniger'),
                          icon: const Icon(Icons.remove),
                          onPressed: controller.length > 1 ? () => _setLength(controller.length - 1) : null,
                        ),
                        IconButton(
                          tooltip: tr('Mehr'),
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
                        tr(
                          'Ziel je Tag: {0} kcal, {1} g Protein, '
                          '{2} g KH – der Durchschnitt deiner Woche, an jedem Tag gleich. Die KI '
                          'schlägt Gerichte vor; die App prüft Ernährungsweise und Allergene und passt die Mengen an.',
                          [GermanFormat.grouped(first.kcal), first.protein.toInt(), first.carbs.toInt()],
                        ),
                      ),
                    ),
                  ListTile(
                    enabled: !controller.isWorking,
                    leading: const Icon(Icons.auto_awesome),
                    title: Text(plan == null ? tr('Rezeptideen erstellen') : tr('Neu erstellen')),
                    textColor: Theme.of(context).colorScheme.primary,
                    trailing: ref.watch(appAccessProvider).canAsk('weekly_recipes') ? null : const PlusLock(),
                    onTap: _regenerate,
                  ),
                  if (plan != null && controller.missing.isNotEmpty)
                    ListTile(
                      enabled: !controller.isWorking,
                      leading: const Icon(Icons.add_circle_outline),
                      title: Text(tr('Fehlende Tage erstellen ({0})', [controller.missing.length])),
                      onTap: () => _generate(missingOnly: true),
                    ),
                  ListTile(
                    leading: const Icon(Icons.tune),
                    title: Text(tr('Wünsche und Allergene')),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => const RecipePreferencesScreen()),
                    ),
                  ),
                  if (controller.errorMessage case final error?)
                    ErrorNotice(
                      title: tr('Rezeptideen nicht erstellt'),
                      message: error,
                      busy: controller.isWorking,
                      onRetry: () => unawaited(_generate(missingOnly: _lastMissingOnly)),
                    ),
                ],
              ),
              if (controller.gaps.isNotEmpty)
                FormSection(
                  header: tr('Wird gezielt ausgeglichen'),
                  footer: tr('Aus deinen erfassten Mahlzeiten der letzten 14 Tage (unter 80 % des Ziels).'),
                  children: [
                    for (final gap in controller.gaps) ListTile(dense: true, title: Text(RecipePlanner.gapText(gap))),
                  ],
                ),
              if (plan != null) ...[
                if (plan.notes.isNotEmpty)
                  FormSection(
                    header: tr('Prüfung'),
                    children: [
                      for (final note in plan.notes)
                        ListTile(dense: true, leading: const Icon(Icons.verified_user_outlined), title: Text(note)),
                    ],
                  ),
                for (final target in controller.targets)
                  _RecipeDaySection(
                    target: target,
                    day: plan.day(target.day),
                    controller: controller,
                    offers: _offers,
                    favorites: [for (final food in _foods.take(15)) food.name],
                  ),
                FormSection(
                  footer: tr(
                    'Quelle: {0}. Nährwerte der Zutaten sind KI-Schätzungen. Bei Allergien zählt nur die Packung.',
                    [plan.source],
                  ),
                  children: [
                    ListTile(
                      leading: const Icon(Icons.shopping_cart_outlined),
                      title: Text(tr('Einkaufsliste für den Zeitraum')),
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
                    tr('Noch keine Rezeptideen für diesen Zeitraum.'),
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
                        child: Text(
                          controller.progress ?? tr('Rezepte werden erstellt …'),
                          style: TextStyle(color: secondary),
                        ),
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
  const _RecipeDaySection({
    required this.target,
    required this.day,
    required this.controller,
    required this.offers,
    required this.favorites,
    this.title,
  });

  /// Überschrift statt des Datums („Heute“).
  final String? title;
  final RecipeDayTarget? target;
  final RecipeDay? day;
  final RecipeController controller;
  final OfferController offers;
  final List<String> favorites;

  @override
  Widget build(BuildContext context) {
    final day = this.day;
    final secondary = Theme.of(context).colorScheme.onSurfaceVariant;
    return FormSection(
      header: title ?? formatDay(day?.day ?? target!.day),
      children: [
        if (day == null)
          ListTile(
            title: Text(
              tr('Für diesen Tag gibt es noch keine Rezepte – oben „Fehlende Tage erstellen“.'),
              style: AppText.footnote(context).copyWith(color: secondary),
            ),
          )
        else ...[
          for (final recipe in day.recipes)
            ListTile(
              title: Text(recipe.title, style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text(
                tr(
                  '{0} · {1} min · {2} kcal · '
                  '{3} g Protein',
                  [
                    recipe.meal.label,
                    recipe.minutes,
                    GermanFormat.grouped(recipe.totals[Nutrient.kcal] ?? 0),
                    _rounded(recipe.totals[Nutrient.protein]),
                  ],
                ),
              ),
              trailing: controller.logged.contains(recipe.id)
                  ? Semantics(
                      label: tr('Eingetragen'),
                      child: Icon(Icons.check_circle, color: AppColors.of(context).good),
                    )
                  : const DisclosureChevron(),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) =>
                      RecipeDetailScreen(recipe: recipe, controller: controller, offers: offers, favorites: favorites),
                ),
              ),
            ),
          ListTile(
            dense: true,
            title: Text(
              tr(
                'Summe: {0} kcal, {1} g Protein'
                '{2}',
                [
                  GermanFormat.grouped(day.totals[Nutrient.kcal] ?? 0),
                  _rounded(day.totals[Nutrient.protein]),
                  day.scale == 1 ? '' : tr(' · Mengen ×{0}', [GermanFormat.number(day.scale)]),
                ],
              ),
              style: TextStyle(color: secondary),
            ),
          ),
        ],
      ],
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
          IconButton(tooltip: tr('Weniger'), icon: const Icon(Icons.remove), onPressed: less),
          IconButton(tooltip: tr('Mehr'), icon: const Icon(Icons.add), onPressed: more),
        ],
      ),
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Rezept-Wünsche')),
        automaticallyImplyLeading: false,
        actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: CompactText(tr('Fertig')))],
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
                  decoration: InputDecoration(labelText: tr('Ernährungsweise')),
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
            header: tr('Allergene und Unverträglichkeiten'),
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
            header: tr('Wünsche'),
            footer: tr(
              'Allergene prüft die App bei jeder Zutat noch einmal selbst und verwirft unpassende Rezepte. Bei einer '
              'ernsten Allergie trotzdem jede Zutat selbst kontrollieren.',
            ),
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: TextField(
                  controller: _dislikes,
                  minLines: 1,
                  maxLines: 3,
                  decoration: InputDecoration(labelText: tr('Mag ich nicht, z. B. Pilze, Koriander')),
                  onChanged: (text) => _change((recipes) => recipes.dislikes = text),
                ),
              ),
              stepper(
                tr('Höchstens {0} min Zubereitung', [recipes.maxMinutes]),
                less: recipes.maxMinutes > 10 ? () => _change((recipes) => recipes.maxMinutes -= 5) : null,
                more: recipes.maxMinutes < 90 ? () => _change((recipes) => recipes.maxMinutes += 5) : null,
              ),
              SwitchListTile.adaptive(
                title: Text(tr('Snack pro Tag')),
                value: recipes.snacks,
                onChanged: (on) => _change((recipes) => recipes.snacks = on),
              ),
              SwitchListTile.adaptive(
                title: Text(tr('Abends für den nächsten Mittag mitkochen')),
                value: recipes.mealPrep,
                onChanged: (on) => _change((recipes) => recipes.mealPrep = on),
              ),
              stepper(
                tr('Einkauf für {0}', [
                  recipes.servings == 1 ? tr('1 Person') : tr('{0} Personen', [recipes.servings]),
                ]),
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
