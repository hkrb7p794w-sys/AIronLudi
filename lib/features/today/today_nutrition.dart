import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/deep_links.dart';
import '../../app/router.dart';
import '../../data/repositories/meal_repository.dart';
import '../../data/storage.dart';
import '../../services/providers.dart';
import '../../ui/components.dart';
import '../../ui/liquid.dart';
import '../../ui/tokens.dart';
import '../nutrition/nutrition_controller.dart';

final todayNutritionClockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

class TodayNutritionSection extends ConsumerStatefulWidget {
  const TodayNutritionSection({
    super.key,
    required this.activities,
    required this.hasGarminData,
    required this.recovery,
  });

  final List<GarminActivity> activities;
  final bool hasGarminData;
  final RecoveryLevel? recovery;

  @override
  ConsumerState<TodayNutritionSection> createState() => _TodayNutritionSectionState();
}

class _TodayNutritionSectionState extends ConsumerState<TodayNutritionSection> {
  List<StoredMeal> _meals = const [];
  StreamSubscription<void>? _changes;
  Timer? _unlockTimer;
  bool _locked = false;
  late final AppLifecycleListener _lifecycle;

  DateTime _now() => ref.read(todayNutritionClockProvider)();

  CalendarDay _today() => CalendarDay.fromDate(_now());

  MealCategory _category() => NutritionController.category(_now());

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    _changes = ref.read(mealDataChangesProvider).listen((_) => unawaited(_load()));
    _lifecycle = AppLifecycleListener(onResume: () => unawaited(_load()));
  }

  @override
  void dispose() {
    unawaited(_changes?.cancel());
    _unlockTimer?.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final today = _today();
    final meals = await ref.read(mealRepositoryProvider).range(from: today.adding(-60), to: today);
    if (mounted) setState(() => _meals = meals);
  }

  /// Wie die Schnellaktion „Mahlzeit erfassen“: Reiter Ernährung, dort öffnet sich das Erfassen.
  void _logMeal() {
    ref.read(pendingRouteProvider.notifier).open(const PendingRoute(AppRoute.logMeal));
    ref.read(routerProvider).go(tabPath(AppRoute.logMeal.tab));
  }

  Future<void> _logAgain(MealSuggestion suggestion) async {
    if (_locked) return;
    _locked = true;
    try {
      if (suggestion.category == _category()) {
        await _log(suggestion);
      } else {
        await _load();
      }
    } finally {
      if (mounted) _unlockTimer = Timer(kDoubleTapTimeout, () => _locked = false);
    }
  }

  Future<void> _log(MealSuggestion suggestion) async {
    final messenger = ScaffoldMessenger.of(context);
    final meals = ref.read(mealRepositoryProvider);
    final nutrition = NutritionController(
      meals: meals,
      settings: ref.read(coachSettingsProvider),
      ai: ref.read(aiClientProvider),
      openFoodFacts: ref.read(openFoodFactsProvider),
      clock: ref.read(todayNutritionClockProvider),
    );
    final errorLog = ref.read(errorLogProvider);
    final today = _today();
    final known = {for (final meal in _meals) meal.id};
    final confirmation = tr('{0} eingetragen', [_shortName(suggestion.title)]);
    try {
      await nutrition.log(
        title: suggestion.title,
        category: suggestion.category,
        items: suggestion.items,
        label: confirmation,
      );
      if (mounted) await _load();
      final logged = nutrition.lastLogged;
      if (logged != null) _offerUndo(messenger, logged.label, nutrition.undoLastLog);
    } on Object catch (error, stack) {
      errorLog.record(error, stack, context: 'Mahlzeit eintragen');
      final saved = <StoredMeal>[];
      try {
        saved.addAll([
          for (final meal in await meals.day(today))
            if (!known.contains(meal.id) && meal.title == suggestion.title) meal,
        ]);
      } on Object catch (error, stack) {
        errorLog.record(error, stack, context: 'Mahlzeit prüfen');
      }
      if (saved.isEmpty) {
        _show(messenger, SnackBar(content: Text(tr('Nicht gespeichert. Bitte noch einmal versuchen.'))));
      } else {
        if (mounted) await _load();
        _offerUndo(messenger, confirmation, () async {
          for (final meal in saved) {
            await meals.delete(meal.id);
          }
        });
      }
    }
  }

  static String _shortName(String title) =>
      title.characters.length <= 30 ? title : tr('{0}…', [title.characters.take(29).toString().trimRight()]);

  void _offerUndo(ScaffoldMessengerState messenger, String label, Future<void> Function() undo) => _show(
    messenger,
    SnackBar(
      content: Text(label),
      duration: const Duration(seconds: 5),
      persist: false,
      action: SnackBarAction(label: tr('Rückgängig'), onPressed: () => unawaited(undo())),
    ),
  );

  void _show(ScaffoldMessengerState messenger, SnackBar snackBar) {
    if (!messenger.mounted) return;
    messenger
      ..removeCurrentSnackBar()
      ..showSnackBar(snackBar);
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(coachSettingsProvider);
    final today = _today();
    final targets = DayTargets.forDay(
      today,
      activities: widget.activities,
      settings: settings,
      profile: ref.read(appModelProvider).sync.profile,
      hasGarminData: widget.hasGarminData,
      recovery: widget.recovery,
    );
    final todaysMeals = [
      for (final meal in _meals)
        if (meal.day == today) meal,
    ];
    final intake = FoodAggregation.of([for (final meal in todaysMeals) ...meal.items]);
    final suggestions = MealSuggestions.quick(
      MealRepository.entries(_meals.where((meal) => !FuelDiary.isPlaceholder(hint: meal.hint, items: meal.items))),
      category: _category(),
      today: today,
    );
    final kcal = NutritionBudget.line(Nutrient.kcal, targets: targets.values, totals: intake.totals, intake: intake);
    final protein = NutritionBudget.line(
      Nutrient.protein,
      targets: targets.values,
      totals: intake.totals,
      intake: intake,
    );
    final theme = Theme.of(context);
    final eaten = todaysMeals.where((meal) => !meal.isWater).length;
    return FormSection(
      header: [tr('Ernährung heute'), ?DayTargets.dayLabel(targets, settings: settings)].join(' · '),
      children: [
        if (kcal != null)
          ListTile(
            title: Text(
              kcal.remaining >= 0
                  ? tr('{0} kcal übrig', [GermanFormat.grouped(kcal.remaining)])
                  : tr('{0} kcal drüber', [GermanFormat.grouped(-kcal.remaining)]),
              style: theme.textTheme.titleMedium,
            ),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 6,
              children: [
                const SizedBox(height: 2),
                LiquidProgressBar(
                  value: kcal.progress,
                  semanticsLabel: tr('Kalorien: {0}', [
                    kcal.progress >= 1 ? tr('erreicht') : GermanFormat.percent((kcal.progress * 100).round()),
                  ]),
                ),
                Text(
                  [
                    if (protein != null) tr('Protein {0}', [NutritionBudget.remainingText(protein)]),
                    eaten == 0
                        ? tr('noch nichts erfasst')
                        : '$eaten ${inSentence(eaten == 1 ? tr('Mahlzeit') : tr('Mahlzeiten'))}',
                  ].join(' · '),
                ),
              ],
            ),
          ),
        if (suggestions.isNotEmpty)
          _Suggestions(suggestions: suggestions, onAdd: (suggestion) => unawaited(_logAgain(suggestion))),
        ListTile(
          leading: const Icon(Icons.add_circle_outline),
          title: Text(tr('Mahlzeit erfassen')),
          textColor: theme.colorScheme.primary,
          iconColor: theme.colorScheme.primary,
          onTap: _logMeal,
        ),
      ],
    );
  }
}

class _Suggestions extends StatelessWidget {
  const _Suggestions({required this.suggestions, required this.onAdd});

  final List<MealSuggestion> suggestions;
  final ValueChanged<MealSuggestion> onAdd;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
        child: Semantics(
          container: true,
          child: Text(
            tr('Noch einmal eintragen'),
            style: AppText.footnote(context).copyWith(color: AppColors.muted(context)),
          ),
        ),
      ),
      for (final (index, suggestion) in suggestions.indexed) ...[
        if (index > 0) FormSection.rowDivider(),
        _SuggestionRow(suggestion: suggestion, onAdd: () => onAdd(suggestion)),
      ],
    ],
  );
}

class _SuggestionRow extends StatelessWidget {
  const _SuggestionRow({required this.suggestion, required this.onAdd});

  final MealSuggestion suggestion;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final energy = tr('{0} kcal', [GermanFormat.grouped(suggestion.kilocalories)]);
    return Semantics(
      container: true,
      button: true,
      label: tr('{0} eintragen', [suggestion.title]),
      value: energy,
      excludeSemantics: true,
      onTap: onAdd,
      child: ListTile(
        title: Text(suggestion.title, maxLines: 2, overflow: TextOverflow.ellipsis),
        subtitle: Text(energy),
        trailing: Icon(Icons.add_circle, size: 32, color: Theme.of(context).colorScheme.primary),
        onTap: onAdd,
      ),
    );
  }
}
