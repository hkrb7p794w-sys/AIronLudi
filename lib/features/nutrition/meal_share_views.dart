import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../data/repositories/meal_repository.dart';
import '../../data/storage.dart';
import '../../services/ai/ai_client.dart';
import '../../services/nutrition/meal_share_service.dart';
import '../../services/providers.dart';
import '../../ui/components.dart';
import '../../ui/error_text.dart';
import '../../ui/share_origin.dart';
import '../../ui/state_views.dart';
import '../../ui/tokens.dart';
import '../social/social_views.dart';
import 'nutrition_controller.dart';

String _errorText(Object error) => userErrorText(error, tr('Das hat nicht geklappt. Bitte versuche es noch einmal.'));

/// Teilen einer Mahlzeit: legt den Code an und bietet die Nachricht zum Weitergeben an (Port von `ShareMealSheet`).
class ShareMealScreen extends ConsumerStatefulWidget {
  const ShareMealScreen({super.key, required this.title, required this.items});

  final String title;
  final List<MealItem> items;

  @override
  ConsumerState<ShareMealScreen> createState() => _ShareMealScreenState();
}

class _ShareMealScreenState extends ConsumerState<ShareMealScreen> {
  late final SharedMeal _meal = SharedMeal(title: widget.title, items: widget.items);
  MealShareCreated? _created;
  String? _error;
  bool _revoked = false;
  String? _revokeError;

  MealShareService get _service => ref.read(mealShareServiceProvider);

  @override
  void initState() {
    super.initState();
    unawaited(_create());
  }

  Future<void> _create() async {
    try {
      final created = await _service.share(_meal);
      if (mounted) setState(() => _created = created);
    } on Object catch (error) {
      if (mounted) setState(() => _error = _errorText(error));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final created = _created;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Mahlzeit teilen')),
        automaticallyImplyLeading: false,
        actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: CompactText(tr('Fertig')))],
      ),
      body: ListView(
        children: [
          FormSection(
            footer: tr(
              'Geteilt werden nur Titel, Mengen und Nährwerte – kein Name, kein Datum, keine Gesundheitsdaten. '
              'Abrufen kann nur, wer AIronLudi über denselben Zugang nutzt.',
            ),
            children: [
              ListTile(
                title: Text(widget.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text(
                  tr('{0} Positionen · {1} kcal', [_meal.items.length, GermanFormat.grouped(_meal.kilocalories)]),
                ),
              ),
            ],
          ),
          if (ref.watch(socialServiceProvider).isAvailable)
            FormSection(
              children: [
                ListTile(
                  leading: const Icon(Icons.people_outline),
                  title: Text(tr('Im Feed mit Freunden teilen')),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      fullscreenDialog: true,
                      builder: (_) => ShareWithFriendsScreen(content: ShareMeal(_meal)),
                    ),
                  ),
                ),
              ],
            ),
          if (created != null && !_revoked)
            FormSection(
              footer: tr('Gültig 7 Tage. Zurückziehen löscht die Mahlzeit sofort beim Worker.'),
              children: [
                ListTile(
                  leading: const Icon(Icons.ios_share),
                  title: Text(tr('Nachricht teilen')),
                  onTap: () => SharePlus.instance.share(
                    ShareParams(
                      sharePositionOrigin: shareOrigin(),
                      text: MealShare.message(
                        title: widget.title,
                        kilocalories: _meal.kilocalories,
                        link: _service.link(created.code),
                        code: created.code,
                      ),
                    ),
                  ),
                ),
                ListTile(
                  title: Text(tr('Code')),
                  trailing: SelectableText(created.code),
                  onLongPress: () => Clipboard.setData(ClipboardData(text: created.code)),
                ),
                ListTile(
                  leading: Icon(Icons.cancel_outlined, color: AppColors.of(context).alert),
                  title: Text(tr('Freigabe zurückziehen'), style: TextStyle(color: AppColors.of(context).alert)),
                  subtitle: _revokeError == null ? null : Text(tr('Nicht zurückgezogen: {0}', [_revokeError])),
                  onTap: () async {
                    // Anders als in Swift: Ein Fehler wird gezeigt, die Mahlzeit ist dann noch abrufbar.
                    try {
                      await _service.revoke(created.code);
                      if (mounted) setState(() => _revoked = true);
                    } on Object catch (error) {
                      if (mounted) setState(() => _revokeError = _errorText(error));
                    }
                  },
                ),
              ],
            )
          else if (_revoked)
            FormSection(
              children: [
                ListTile(
                  title: Text(
                    tr('Freigabe zurückgezogen.'),
                    style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ),
              ],
            )
          else if (_error case final error?)
            FormSection(
              children: [
                ErrorNotice(
                  title: tr('Nicht geteilt'),
                  message: error,
                  onRetry: () {
                    setState(() => _error = null);
                    unawaited(_create());
                  },
                ),
              ],
            )
          else
            FormSection(
              children: [
                ListTile(
                  leading: SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                  title: Text(tr('Freigabe wird erstellt …')),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

/// Empfangene Mahlzeit: Vorschau und Übernahme als neuer Eintrag (nie überschreibend) oder als Favorit.
class ReceivedMealScreen extends ConsumerStatefulWidget {
  const ReceivedMealScreen({super.key, this.code, this.preloaded});

  final String? code;

  /// Aus dem Feed: Mahlzeit liegt schon vor, kein Code nötig.
  final SharedMeal? preloaded;

  @override
  ConsumerState<ReceivedMealScreen> createState() => _ReceivedMealScreenState();
}

class _ReceivedMealScreenState extends ConsumerState<ReceivedMealScreen> {
  final _input = TextEditingController();
  SharedMeal? _meal;
  String? _error;
  MealCategory _category = NutritionController.category(DateTime.now());
  String? _done;

  @override
  void initState() {
    super.initState();
    _input.addListener(() => setState(() {}));
    _meal = widget.preloaded;
    if (_meal == null && widget.code != null) unawaited(_load(widget.code!));
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _load(String text) async {
    final code = MealShare.code(text);
    if (code == null) return;
    try {
      final meal = await ref.read(mealShareServiceProvider).fetch(code);
      if (mounted) {
        setState(() {
          _meal = meal;
          _error = null;
        });
      }
    } on AIHttpError catch (error) {
      if (mounted) setState(() => _error = error.status == 404 ? tr('Code unbekannt oder abgelaufen.') : error.message);
    } on Object catch (error) {
      if (mounted) setState(() => _error = _errorText(error));
    }
  }

  /// Immer ein neuer Eintrag – vorhandene Mahlzeiten bleiben unberührt.
  Future<void> _addToDiary(SharedMeal meal) async {
    await ref
        .read(mealRepositoryProvider)
        .save(
          StoredMeal(
            day: CalendarDay.today(),
            createdAt: DateTime.now(),
            category: _category,
            title: meal.title,
            hint: tr('Geteilt'),
            items: meal.mealItems,
          ),
        );
    if (mounted) setState(() => _done = tr('Eingetragen unter {0}.', [_category.label]));
  }

  void _addFavorite(SharedMeal meal) {
    final settings = ref.read(coachSettingsProvider);
    settings.favoriteMeals = [
      ...settings.favoriteMeals,
      FavoriteMeal(title: meal.title, items: meal.mealItems, category: _category),
    ];
    setState(() => _done = tr('Als Favorit gespeichert.'));
  }

  @override
  Widget build(BuildContext context) {
    final meal = _meal;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Geteilte Mahlzeit')),
        automaticallyImplyLeading: false,
        actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: CompactText(tr('Fertig')))],
      ),
      body: ListView(
        children: [
          if (meal == null)
            FormSection(
              footer: tr('Code oder Link aus der Nachricht einfügen.'),
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: TextField(
                    controller: _input,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: InputDecoration(hintText: tr('Code, z. B. k7m2q9xa4b')),
                  ),
                ),
                ListTile(
                  title: Text(tr('Öffnen')),
                  enabled: MealShare.code(_input.text) != null,
                  onTap: () => _load(_input.text),
                ),
                if (_error case final error?)
                  ListTile(
                    leading: Icon(Icons.warning_amber, color: AppColors.of(context).caution),
                    title: Text(error, style: TextStyle(color: AppColors.of(context).caution)),
                  ),
              ],
            ),
          if (meal != null) ...[
            FormSection(
              header: tr('{0} · {1} kcal', [meal.title, GermanFormat.grouped(meal.kilocalories)]),
              footer: tr(
                'Mengen und Nährwerte so, wie sie geteilt wurden – nach dem Übernehmen kannst du alles anpassen.',
              ),
              children: [
                for (final item in meal.mealItems)
                  LabeledRow(
                    label: tr(item.name),
                    value: tr(
                      '{0} {1} · '
                      '{2} kcal',
                      [
                        GermanFormat.number(item.grams.roundToDouble()),
                        item.isDrink ? 'ml' : 'g',
                        GermanFormat.grouped((item.amounts[Nutrient.kcal] ?? 0)),
                      ],
                    ),
                  ),
              ],
            ),
            FormSection(
              children: [
                StackingTile(
                  title: Text(tr('Mahlzeit')),
                  trailing: DropdownButton<MealCategory>(
                    value: _category,
                    underline: const SizedBox.shrink(),
                    items: [
                      for (final category in MealCategory.values)
                        DropdownMenuItem(value: category, child: Text(category.label)),
                    ],
                    onChanged: (category) => setState(() => _category = category ?? _category),
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.add_circle),
                  title: Text(tr('In mein Tagebuch (heute)')),
                  enabled: _done == null,
                  onTap: () => _addToDiary(meal),
                ),
                ListTile(
                  leading: const Icon(Icons.star_border),
                  title: Text(tr('Als Favorit merken')),
                  enabled: _done == null,
                  onTap: () => _addFavorite(meal),
                ),
                if (_done case final done?)
                  ListTile(
                    leading: Icon(Icons.check_circle_outline, color: AppColors.of(context).good),
                    title: Text(done, style: TextStyle(color: AppColors.of(context).good)),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
