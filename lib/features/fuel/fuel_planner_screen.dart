import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/fuel/fuel_store.dart';
import '../../ui/components.dart';
import '../../ui/liquid.dart';
import '../../ui/tokens.dart';
import '../endurance/endurance_controller.dart';
import 'fuel_parts.dart';
import 'fuel_plan_screen.dart';
import 'fuel_products_screen.dart';
import 'fuel_profile_screen.dart';
import 'fuel_scenario_screen.dart';
import 'fuel_stock_screen.dart';

/// Neues Szenario mit Gewicht und Profil des Benutzers.
FuelScenario newFuelScenario(WidgetRef ref, {FuelSport sport = FuelSport.run, int minutes = 90}) {
  final body = ref.read(fuelBodyProvider);
  return FuelScenario.withProfile(
    ref.read(fuelStoreProvider).profile,
    sport: sport,
    minutes: minutes,
    weightKilograms: body.weight,
    age: body.age,
    day: CalendarDay.today(),
  );
}

/// Szenario einstellen, danach den Plan zeigen.
Future<void> openNewFuelPlan(BuildContext context, WidgetRef ref) async {
  final store = ref.read(fuelStoreProvider);
  final result = await Navigator.of(context).push<(FuelScenario, List<String>)>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => FuelScenarioScreen(scenario: newFuelScenario(ref), productIDs: store.profile.setup),
    ),
  );
  if (result == null || !context.mounted) return;
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => FuelPlanScreen(scenario: result.$1, productIDs: result.$2),
    ),
  );
}

/// Einstieg: neuer Plan, gespeicherte Pläne, eigene Produkte, Profil.
class FuelPlannerScreen extends ConsumerWidget {
  const FuelPlannerScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.watch(fuelStoreProvider);
    final profile = store.profile;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Verpflegung'))),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 120),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(LiquidSpacing.page, 8, LiquidSpacing.page, 4),
            child: LiquidCard(
              onTap: () => unawaited(openNewFuelPlan(context, ref)),
              semanticLabel: tr('Neuen Verpflegungsplan erstellen'),
              child: Row(
                spacing: 14,
                children: [
                  SportIcon(symbol: 'figure.mixed.cardio', color: Theme.of(context).colorScheme.primary, size: 44),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 2,
                      children: [
                        Text(tr('Neuer Plan'), style: Theme.of(context).textTheme.titleMedium),
                        Text(
                          tr('Vorher, unterwegs und danach – Kohlenhydrate, Flüssigkeit, Natrium und Koffein.'),
                          style: LiquidText.label(context),
                        ),
                      ],
                    ),
                  ),
                  const DisclosureChevron(),
                ],
              ),
            ),
          ),
          if (store.hasForeignData)
            FormSection(
              children: [
                ListTile(
                  leading: Icon(Icons.lock_outline),
                  title: Text(tr('Der gespeicherte Stand gehört einem anderen Benutzer und wird nicht verändert.')),
                ),
              ],
            ),
          FormSection(
            header: tr('Gespeicherte Pläne'),
            footer: store.plans.isEmpty
                ? tr(
                    'Öffne den Planer auch direkt aus einer Einheit des Ausdauerplans – Sportart, Dauer und Intensität '
                    'werden übernommen.',
                  )
                : null,
            children: [
              if (store.plans.isEmpty) ListTile(title: Text(tr('Noch keine Pläne'))),
              for (final saved in store.plans) _PlanTile(saved: saved),
            ],
          ),
          FormSection(
            header: tr('Einstellungen'),
            footer: tr('Gilt nur für dich; andere Benutzer auf diesem Gerät haben ihr eigenes Profil.'),
            children: [
              ListTile(
                leading: const Icon(Icons.science_outlined),
                title: Text(tr('Meine Produkte und Mischungen')),
                subtitle: Text(
                  tr('{0} eigene · {1} mitgeliefert', [store.ownProducts.length, FuelProducts.all.length]),
                ),
                trailing: const DisclosureChevron(),
                onTap: () => unawaited(
                  Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const FuelProductsScreen())),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.inventory_2_outlined),
                title: Text(tr('Vorrat')),
                subtitle: Text(fuelStockSummary(store, CalendarDay.today())),
                trailing: const DisclosureChevron(),
                onTap: () => unawaited(
                  Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const FuelStockScreen())),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.person_outline),
                title: Text(tr('Mein Profil')),
                subtitle: Text(
                  [
                    profile.gut.label,
                    profile.sweatRateLitersPerHour == null
                        ? tr('Schweiß geschätzt')
                        : '${GermanFormat.decimal(profile.sweatRateLitersPerHour!)} l/h',
                    tr('Salz {0}', [profile.saltiness.label.split(' ').first.toLowerCase()]),
                  ].join(' · '),
                ),
                trailing: const DisclosureChevron(),
                onTap: () => unawaited(
                  Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const FuelProfileScreen())),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PlanTile extends ConsumerWidget {
  const _PlanTile({required this.saved});

  final SavedFuelPlan saved;

  /// Gehört der Plan zu einer Einheit des Ausdauerplans, wird sie auf Änderungen geprüft.
  static FuelPlanLink? _link(WidgetRef ref, FuelScenario scenario) {
    final id = scenario.slotID;
    if (id == null) return null;
    final slot = ref.read(enduranceControllerProvider).plan?.slot(id);
    if (slot == null || slot.current.isRest) return null;
    return FuelPlanLink(
      label: tr('Einheit'),
      matches: (s) => s.matchesWorkout(slot.current, day: slot.day),
      update: (s) => s.updatedFromWorkout(slot.current, day: slot.day),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = saved.scenario;
    final carbs = FuelRules.carbsPerHour(s);
    return Dismissible(
      key: ValueKey(saved.id),
      direction: DismissDirection.endToStart,
      background: Container(
        color: AppColors.of(context).alert,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        child: const Icon(Icons.delete, color: AppPalette.onColor),
      ),
      onDismissed: (_) => unawaited(ref.read(fuelStoreProvider).deletePlan(saved.id)),
      child: ListTile(
        leading: SportIcon(symbol: s.sport.symbol, color: s.sport.color),
        title: Text(s.displayTitle, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(
          [
            if (s.day case final day?) GermanFormat.date(day),
            tr('{0} min', [s.minutes]),
            '$carbs g/h',
            if (saved.loggedAt != null) tr('im Tagebuch'),
          ].join(' · '),
        ),
        trailing: const DisclosureChevron(),
        onTap: () => unawaited(
          Navigator.of(context)
              .push(MaterialPageRoute<void>(builder: (_) => FuelPlanScreen.saved(saved, link: _link(ref, s)))),
        ),
      ),
    );
  }
}
