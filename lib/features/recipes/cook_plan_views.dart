import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../app/user_providers.dart';
import '../../data/storage.dart';
import '../../services/ai/ai_client.dart';
import '../../services/nutrition/cook_share_service.dart';
import '../../services/providers.dart';
import '../../services/store/subscription_service.dart';
import '../../ui/components.dart';
import '../../ui/share_origin.dart';
import '../../ui/tokens.dart';
import '../nutrition/meal_editor.dart';
import '../nutrition/nutrition_controller.dart';
import '../subscription/plus_views.dart';
import 'cook_plan_controller.dart';
import 'recipe_controller.dart';

part 'cook_partners_screen.dart';

int _rounded(double? value) => (value ?? 0).round();

String _macros(NutrientValues values) => tr(
  '{0} kcal · {1} g Protein · '
  '{2} g KH · {3} g Fett',
  [
    GermanFormat.grouped(values[Nutrient.kcal] ?? 0),
    _rounded(values[Nutrient.protein]),
    _rounded(values[Nutrient.carbs]),
    _rounded(values[Nutrient.fat]),
  ],
);

String _amount(double grams) =>
    grams >= 1000 ? Units.text('${GermanFormat.number((grams / 100).round() / 10)} kg') : '${grams.toInt()} g';

/// Kurzfassung einer Freigabe: genau das, was die andere Person sieht.
String cookShareSummary(CookShare share) => [
  if (share.kcal case final kcal?)
    tr('{0} kcal, {1} g Protein am Tag', [GermanFormat.grouped(kcal), (share.protein ?? 0).toInt()])
  else
    tr('keine Kalorienziele'),
  ?share.diet?.label,
  if (share.allergens.isNotEmpty) ([for (final allergen in share.allergens) allergen.label]..sort()).join(', '),
  if (share.dislikes.isNotEmpty) tr('mag nicht: {0}', [share.dislikes]),
].join(' · ');

/// Mengenauswahl wie in der iPhone-App.
enum _Preset {
  one('1 Portion'),
  two('2 Portionen'),
  four('4 Portionen'),
  six('6 Portionen'),
  twoDays('2 Tage'),
  threeDays('3 Tage'),
  custom('Eigene Anzahl');

  const _Preset(this._label);

  final String _label;
  String get label => tr(_label);
}

/// Rezeptideen für eine oder zwei Personen, frisch oder zum Vorkochen (Port von `CookPlanView`).
class CookPlanScreen extends ConsumerStatefulWidget {
  const CookPlanScreen({super.key, required this.recipes, required this.favorites, this.controller});

  /// Liefert die eigenen Tagesziele (dieselben wie in den Rezeptideen).
  final RecipeController recipes;
  final List<String> favorites;

  /// Für Tests; sonst ein eigener.
  final CookPlanController? controller;

  @override
  ConsumerState<CookPlanScreen> createState() => _CookPlanScreenState();
}

class _CookPlanScreenState extends ConsumerState<CookPlanScreen> {
  late final CookPlanController _controller =
      (widget.controller ?? CookPlanController(folder: ref.read(userDirectoryProvider)))..addListener(_changed);
  CookAudience _audience = CookAudience.me;
  String? _partnerCode;
  MealCategory _meal = MealCategory.dinner;
  _Preset _preset = _Preset.two;
  bool _days = false;
  int _customCount = 3;

  @override
  void initState() {
    super.initState();
    unawaited(_controller.load());
  }

  @override
  void dispose() {
    _controller.removeListener(_changed);
    if (widget.controller == null) _controller.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  CookPartner? _partner(List<CookPartner> partners) =>
      partners.where((partner) => partner.code == _partnerCode).firstOrNull ?? partners.firstOrNull;

  CookAmount get _amount => switch (_preset) {
    _Preset.one => const CookPortions(1),
    _Preset.two => const CookPortions(2),
    _Preset.four => const CookPortions(4),
    _Preset.six => const CookPortions(6),
    _Preset.twoDays => const CookDays(2),
    _Preset.threeDays => const CookDays(3),
    _Preset.custom => _days ? CookDays(_customCount) : CookPortions(_customCount),
  };

  /// Der Plan in einem Satz, damit Portionen und Tage nicht verwechselt werden.
  String get _summary {
    final both = _audience == CookAudience.both;
    return switch (_amount) {
      CookPortions(:final count) =>
        both
            ? tr('{0} Teller, auf euch beide verteilt.', [count])
            : count == 1
            ? tr('Ein Teller.')
            : tr('{0} Teller für mehrere Mahlzeiten.', [count]),
      CookDays(:final count) => tr('Einmal kochen, {0} Tage essen: je Tag {1}.', [
        count,
        both ? tr('ein Teller pro Person') : tr('ein Teller'),
      ]),
    };
  }

  Future<void> _create(CookPartner? partner) async {
    if (!await requirePlusAI(context, ref, 'cook_plan') || !mounted) return;
    await _controller.createCookPlans(
      audience: _audience,
      partner: partner,
      meal: _meal,
      amount: _amount,
      targets: widget.recipes.targets,
      ai: ref.read(aiClientProvider),
      settings: ref.read(coachSettingsProvider),
      garminProfile: ref.read(garminSyncServiceProvider).profile,
      favorites: widget.favorites,
    );
  }

  void _push(WidgetBuilder builder) => unawaited(Navigator.of(context).push(MaterialPageRoute<void>(builder: builder)));

  @override
  Widget build(BuildContext context) {
    final partners = ref.watch(coachSettingsProvider).cookPartners;
    // Alle Verbindungen gelöst: wieder nur für mich.
    if (partners.isEmpty && _audience != CookAudience.me) _audience = CookAudience.me;
    final partner = _partner(partners);
    final controller = _controller;
    final secondary = Theme.of(context).colorScheme.onSurfaceVariant;
    final maxCount = _days ? CookAmount.maxDays : CookAmount.maxPortions;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Kochen planen'))),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          FormSection(
            header: tr('Für wen'),
            children: [
              _Dropdown<CookAudience>(
                label: tr('Für wen'),
                value: _audience,
                items: {
                  CookAudience.me: tr('Nur für mich'),
                  if (partner != null) ...{
                    CookAudience.partner: tr('Nur für {0}', [partner.share.name]),
                    CookAudience.both: tr('Für uns beide'),
                  },
                },
                onChanged: (value) => setState(() => _audience = value),
              ),
              if (partners.length > 1 && _audience != CookAudience.me && partner != null)
                _Dropdown<String>(
                  label: tr('Person'),
                  value: partner.code,
                  items: {for (final partner in partners) partner.code: partner.share.name},
                  onChanged: (value) => setState(() => _partnerCode = value),
                ),
              ListTile(
                title: Text(tr('Gemeinsam kochen: Personen und Freigaben')),
                trailing: const DisclosureChevron(),
                onTap: () => _push((_) => CookPartnersScreen(controller: controller, recipes: widget.recipes)),
              ),
            ],
          ),
          FormSection(
            header: tr('Was und wie viel'),
            children: [
              _Dropdown<MealCategory>(
                label: tr('Mahlzeit'),
                value: _meal,
                items: {
                  for (final meal in const [
                    MealCategory.breakfast,
                    MealCategory.lunch,
                    MealCategory.dinner,
                    MealCategory.snack,
                  ])
                    meal: meal.label,
                },
                onChanged: (value) => setState(() => _meal = value),
              ),
              _Dropdown<_Preset>(
                label: tr('Menge'),
                value: _preset,
                items: {for (final preset in _Preset.values) preset: preset.label},
                onChanged: (value) => setState(() => _preset = value),
              ),
              if (_preset == _Preset.custom) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: SegmentedButton<bool>(
                    showSelectedIcon: false,
                    segments: [
                      ButtonSegment(value: false, label: SegmentLabel(tr('Portionen'))),
                      ButtonSegment(value: true, label: SegmentLabel(tr('Tage'))),
                    ],
                    selected: {_days},
                    onSelectionChanged: (selection) => setState(() {
                      _days = selection.first;
                      _customCount = _customCount.clamp(1, _days ? CookAmount.maxDays : CookAmount.maxPortions);
                    }),
                  ),
                ),
                ListTile(
                  title: Text(tr('Anzahl: {0}', [_customCount])),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: tr('Weniger'),
                        icon: const Icon(Icons.remove),
                        onPressed: _customCount > 1 ? () => setState(() => _customCount--) : null,
                      ),
                      IconButton(
                        tooltip: tr('Mehr'),
                        icon: const Icon(Icons.add),
                        onPressed: _customCount < maxCount ? () => setState(() => _customCount++) : null,
                      ),
                    ],
                  ),
                ),
              ],
              ListTile(
                dense: true,
                title: Text(_summary, style: TextStyle(color: secondary)),
              ),
            ],
          ),
          FormSection(
            footer: tr(
              'Gericht und Nährwerte schlägt die KI vor; Tellergrößen, Mengen und Haltbarkeit rechnet und prüft die App.',
            ),
            children: [
              ListTile(
                enabled: !controller.isCooking,
                leading: const Icon(Icons.auto_awesome),
                title: Text(controller.isCooking ? tr('Rezepte werden erstellt …') : tr('Rezepte vorschlagen')),
                textColor: Theme.of(context).colorScheme.primary,
                trailing: ref.watch(appAccessProvider).canAsk('cook_plan') ? null : const PlusLock(),
                onTap: () => _create(partner),
              ),
              if (controller.cookError case final error?)
                ListTile(
                  leading: Icon(Icons.warning_amber, color: AppColors.of(context).alert),
                  title: Text(error, style: AppText.footnote(context).copyWith(color: AppColors.of(context).alert)),
                ),
            ],
          ),
          if (controller.cookNotes.isNotEmpty)
            FormSection(
              header: tr('Prüfung'),
              children: [
                for (final note in controller.cookNotes)
                  ListTile(dense: true, leading: const Icon(Icons.verified_user_outlined), title: Text(note)),
              ],
            ),
          if (controller.cookPlans.isNotEmpty)
            FormSection(
              header: tr('Vorschläge'),
              children: [
                for (final plan in controller.cookPlans)
                  Dismissible(
                    key: ValueKey(plan.id),
                    direction: DismissDirection.endToStart,
                    background: Container(
                      color: AppColors.of(context).alert,
                      alignment: Alignment.centerRight,
                      padding: const EdgeInsets.only(right: 20),
                      child: const Icon(Icons.delete, color: AppPalette.onColor),
                    ),
                    onDismissed: (_) => controller.delete(plan),
                    child: ListTile(
                      title: Text(plan.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: Text(
                        tr(
                          '{0} · {1} · '
                          '{2} min',
                          [plan.amount.label, plan.people.map((person) => person.name).join(tr(' und ')), plan.minutes],
                        ),
                      ),
                      trailing: const DisclosureChevron(),
                      onTap: () => _push((_) => CookPlanDetailScreen(controller: controller, planID: plan.id)),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

/// Auswahlfeld in voller Breite (wie `Picker` in einer Liste).
class _Dropdown<T> extends StatelessWidget {
  const _Dropdown({required this.label, required this.value, required this.items, required this.onChanged});

  final String label;
  final T value;
  final Map<T, String> items;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
    child: DropdownButtonFormField<T>(
      key: ValueKey('$label-$value-${items.length}'),
      initialValue: items.containsKey(value) ? value : items.keys.first,
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
      items: [
        for (final MapEntry(:key, :value) in items.entries)
          DropdownMenuItem(
            value: key,
            child: Text(value, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: (value) {
        if (value != null) onChanged(value);
      },
    ),
  );
}

/// Mengen je Person, Gesamtmengen und Nährwerte; Zutaten lassen sich ändern, alles rechnet sich daraus neu (Port von
/// `CookPlanDetailView`).
class CookPlanDetailScreen extends ConsumerStatefulWidget {
  const CookPlanDetailScreen({super.key, required this.controller, required this.planID});

  final CookPlanController controller;
  final String planID;

  @override
  ConsumerState<CookPlanDetailScreen> createState() => _CookPlanDetailScreenState();
}

class _CookPlanDetailScreenState extends ConsumerState<CookPlanDetailScreen> {
  /// Erst beim Eintragen angelegt (nicht in `dispose`, dort ist `ref` nicht mehr nutzbar).
  NutritionController? _nutritionController;

  NutritionController get _nutrition => _nutritionController ??= NutritionController(
    meals: ref.read(mealRepositoryProvider),
    settings: ref.read(coachSettingsProvider),
    ai: ref.read(aiClientProvider),
    openFoodFacts: ref.read(openFoodFactsProvider),
  );
  bool _editing = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_changed);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_changed);
    _nutritionController?.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _log(CookPlan plan, CookPortion mine) async {
    final draft = MealDraft(
      title: plan.title,
      category: plan.meal,
      hint: tr('Aus Rezeptidee (Nährwerte KI-geschätzt)'),
      items: mine.items,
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
  }

  void _change(CookPlan plan, void Function(CookPlan plan) edit) {
    edit(plan);
    widget.controller.update(plan);
  }

  @override
  Widget build(BuildContext context) {
    final plan = widget.controller.plan(widget.planID);
    return Scaffold(
      appBar: AppBar(
        title: Text(plan?.title ?? tr('Rezept')),
        actions: [
          if (plan != null)
            TextButton(
              onPressed: () => setState(() => _editing = !_editing),
              child: CompactText(_editing ? tr('Fertig') : tr('Bearbeiten')),
            ),
        ],
      ),
      body: plan == null ? Center(child: Text(tr('Rezept nicht mehr vorhanden'))) : _content(context, plan),
    );
  }

  Widget _content(BuildContext context, CookPlan plan) {
    final secondary = AppText.caption(context).copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
    final mine = plan.portions.where((portion) => portion.person.id == CookPerson.meID).firstOrNull;
    final storage = plan.storagePlan;
    return ListView(
      padding: const EdgeInsets.only(bottom: 32),
      children: [
        FormSection(
          header: tr('Wer isst wie viel'),
          children: [
            for (final portion in plan.portions)
              ListTile(
                title: Text(portion.person.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 3,
                  children: [
                    Text(
                      tr(
                        '{0} × {1} g roh · {2} % des '
                        'Gerichts je Teller',
                        [portion.plates, portion.grams.round(), portion.sharePercent.round()],
                      ),
                    ),
                    Text(tr('Je Teller: {0}', [_macros(portion.nutrients)]), style: secondary),
                    if (portion.target case final target?)
                      Text(
                        tr('Ziel: {0} kcal, {1} g Protein', [
                          GermanFormat.grouped(target.kcal),
                          (target.protein ?? 0).round(),
                        ]),
                        style: secondary,
                      ),
                    for (final note in portion.notes)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 4,
                        children: [
                          const Icon(Icons.info_outline, size: 14),
                          Expanded(child: Text(note, style: secondary)),
                        ],
                      ),
                  ],
                ),
              ),
          ],
        ),
        FormSection(
          header: tr('Ganzes Gericht'),
          children: [
            ListTile(title: Text(_macros(plan.wholeNutrients))),
            if (plan.compromise.isNotEmpty)
              ListTile(dense: true, leading: const Icon(Icons.balance), title: Text(plan.compromise)),
          ],
        ),
        FormSection(
          header: _editing ? tr('Zutaten einer Basisportion') : tr('Zutaten insgesamt (roh)'),
          footer: _editing ? tr('Portionen, Gesamtmengen und Nährwerte rechnen sich aus diesen Mengen neu.') : null,
          children: [
            if (_editing)
              for (final item in plan.base)
                Dismissible(
                  key: ValueKey(item.id),
                  direction: DismissDirection.endToStart,
                  background: Container(
                    color: AppColors.of(context).alert,
                    alignment: Alignment.centerRight,
                    padding: const EdgeInsets.only(right: 20),
                    child: const Icon(Icons.delete, color: AppPalette.onColor),
                  ),
                  onDismissed: (_) => _change(plan, (plan) => plan.remove(itemID: item.id)),
                  child: ListTile(
                    title: Text(item.label),
                    subtitle: Text('${item.grams.round()} g'),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: tr('Weniger'),
                          icon: const Icon(Icons.remove),
                          onPressed: item.grams > 5
                              ? () => _change(
                                  plan,
                                  (plan) => plan.setGrams((item.grams - 5).clamp(5, 1000), itemID: item.id),
                                )
                              : null,
                        ),
                        IconButton(
                          tooltip: tr('Mehr'),
                          icon: const Icon(Icons.add),
                          onPressed: item.grams < 1000
                              ? () => _change(
                                  plan,
                                  (plan) => plan.setGrams((item.grams + 5).clamp(5, 1000), itemID: item.id),
                                )
                              : null,
                        ),
                      ],
                    ),
                  ),
                )
            else
              for (final item in plan.totalIngredients) LabeledRow(label: item.name, value: _amount(item.grams)),
          ],
        ),
        if (plan.mealsPerPerson > 1)
          FormSection(
            header: tr('Lagerung'),
            footer: tr('Gekochtes höchstens {0} Tage im Kühlschrank (BfR), danach einfrieren.', [
              CookPlanner.maxFridgeDays,
            ]),
            children: [
              if (storage != null)
                for (var index = 0; index < storage.length; index++)
                  LabeledRow(label: tr('Tag {0}', [index + 1]), value: storage[index].label)
              else
                ListTile(
                  leading: Icon(Icons.warning_amber, color: AppColors.of(context).caution),
                  title: Text(
                    tr('Nach deiner Änderung reicht die Haltbarkeit nicht für alle Tage.'),
                    style: TextStyle(color: AppColors.of(context).caution),
                  ),
                ),
              if (plan.storageHint.isNotEmpty) ListTile(dense: true, title: Text(plan.storageHint)),
              if (plan.reheatHint.isNotEmpty)
                ListTile(dense: true, title: Text(tr('Aufwärmen: {0}', [plan.reheatHint]))),
            ],
          ),
        if (plan.steps.isNotEmpty)
          FormSection(
            header: tr('Zubereitung'),
            children: [
              for (var index = 0; index < plan.steps.length; index++)
                ListTile(dense: true, title: Text('${index + 1}. ${plan.steps[index]}')),
            ],
          ),
        if (mine != null)
          FormSection(
            children: [
              ListTile(
                leading: const Icon(Icons.add),
                title: Text(tr('Meine Portion eintragen …')),
                textColor: Theme.of(context).colorScheme.primary,
                onTap: () => _log(plan, mine),
              ),
            ],
          ),
        FormSection(
          footer: tr('Quelle: {0}. Nährwerte sind KI-Schätzungen. Bei Allergien zählt nur die Packung.', [plan.source]),
          children: const [],
        ),
      ],
    );
  }
}
