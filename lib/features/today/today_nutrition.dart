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
import '../nutrition/nutrition_controller.dart';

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

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    _changes = ref.read(mealDataChangesProvider).listen((_) => unawaited(_load()));
  }

  @override
  void dispose() {
    unawaited(_changes?.cancel());
    _unlockTimer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final today = CalendarDay.today();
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
    final messenger = ScaffoldMessenger.of(context);
    final nutrition = NutritionController(
      meals: ref.read(mealRepositoryProvider),
      settings: ref.read(coachSettingsProvider),
      ai: ref.read(aiClientProvider),
      openFoodFacts: ref.read(openFoodFactsProvider),
    );
    final errorLog = ref.read(errorLogProvider);
    try {
      await nutrition.log(title: suggestion.title, category: suggestion.category, items: suggestion.items);
      if (mounted) await _load();
      _offerUndo(messenger, nutrition);
    } on Object catch (error, stack) {
      errorLog.record(error, stack, context: 'Mahlzeit eintragen');
      _show(messenger, const SnackBar(content: Text('Nicht gespeichert. Bitte noch einmal versuchen.')));
    } finally {
      if (mounted) _unlockTimer = Timer(kDoubleTapTimeout, () => _locked = false);
    }
  }

  void _offerUndo(ScaffoldMessengerState messenger, NutritionController nutrition) {
    final logged = nutrition.lastLogged;
    if (logged == null) return;
    _show(
      messenger,
      SnackBar(
        content: Text(logged.label),
        duration: const Duration(seconds: 5),
        persist: false,
        action: SnackBarAction(label: 'Rückgängig', onPressed: () => unawaited(nutrition.undoLastLog())),
      ),
    );
  }

  void _show(ScaffoldMessengerState messenger, SnackBar snackBar) {
    if (!messenger.mounted) return;
    messenger
      ..removeCurrentSnackBar()
      ..showSnackBar(snackBar);
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(coachSettingsProvider);
    final today = CalendarDay.today();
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
      MealRepository.entries(_meals),
      category: NutritionController.category(DateTime.now()),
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
      header: 'Ernährung heute · ${targets.dayType.label}',
      children: [
        if (kcal != null)
          ListTile(
            title: Text(
              kcal.remaining >= 0
                  ? '${GermanFormat.grouped(kcal.remaining)} kcal übrig'
                  : '${GermanFormat.grouped(-kcal.remaining)} kcal drüber',
              style: theme.textTheme.titleMedium,
            ),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 6,
              children: [
                const SizedBox(height: 2),
                LiquidProgressBar(
                  value: kcal.progress,
                  semanticsLabel: 'Kalorien: ${kcal.progress >= 1 ? 'erreicht' : '${(kcal.progress * 100).round()} %'}',
                ),
                Text(
                  [
                    if (protein != null) 'Protein ${NutritionBudget.remainingText(protein)}',
                    eaten == 0 ? 'noch nichts erfasst' : '$eaten ${eaten == 1 ? 'Mahlzeit' : 'Mahlzeiten'}',
                  ].join(' · '),
                ),
              ],
            ),
          ),
        for (final suggestion in suggestions)
          _SuggestionRow(suggestion: suggestion, onAdd: () => unawaited(_logAgain(suggestion))),
        ListTile(
          leading: const Icon(Icons.add_circle_outline),
          title: const Text('Mahlzeit erfassen'),
          textColor: theme.colorScheme.primary,
          iconColor: theme.colorScheme.primary,
          onTap: _logMeal,
        ),
      ],
    );
  }
}

class _SuggestionRow extends StatelessWidget {
  const _SuggestionRow({required this.suggestion, required this.onAdd});

  final MealSuggestion suggestion;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final energy = '${GermanFormat.grouped(suggestion.kilocalories)} kcal';
    return Semantics(
      button: true,
      label: '${suggestion.title} eintragen',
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
