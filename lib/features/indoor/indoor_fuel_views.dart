import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/repositories/meal_repository.dart';
import '../../data/storage.dart';
import '../../services/fuel/fuel_diary_writer.dart';
import '../../services/fuel/fuel_store.dart';
import '../../ui/components.dart';
import '../../ui/liquid.dart';
import '../../ui/tokens.dart';
import '../fuel/fuel_plan_screen.dart';
import 'indoor_providers.dart';
import 'indoor_ride_controller.dart';

/// Verpflegungsplan zur Fahrt (Fuel Planner): Dauer aus dem Rennplan, sonst aus Grenze, Workout oder Strecke;
/// Intensität aus dem Rennplan oder Workout (oder gewählt), Rad drinnen, Profil und Produkte des Benutzers. `null`
/// unter [RideFuel.minMinutes].
FuelPlan? rideFuelPlan(
  WidgetRef ref, {
  required IndoorRoute route,
  required RideLimit limit,
  TrainerWorkout? workout,
  PacingPlan? pacing,
  FuelIntensity? intensity,
  DateTime? now,
  bool workoutEnds = true,
}) {
  final ftp = ref.read(indoorFtpProvider) ?? 200;
  final minutes = pacing != null && !pacing.repeats
      ? (pacing.seconds / 60).ceil()
      : RideFuel.estimateMinutes(
          route: route,
          limit: limit,
          ftp: ftp,
          setup: ref.read(indoorSetupProvider),
          workout: workout,
          workoutEnds: workoutEnds,
        );
  if (minutes < RideFuel.minMinutes) return null;
  final store = ref.read(fuelStoreProvider);
  final body = ref.read(fuelBodyProvider);
  final start = now ?? DateTime.now();
  final scenario = RideFuel.scenario(
    title: route.title,
    minutes: minutes,
    intensity: intensity ?? (pacing != null ? RideFuel.pacingIntensity(pacing) : RideFuel.intensity(workout, ftp: ftp)),
    weightKilograms: body.weight,
    start: start,
    profile: store.profile,
    distanceMeters: limit.meters?.round() ?? (route.isLoop ? null : route.length.round()),
    age: body.age,
  );
  return FuelPlanner.plan(scenario, setup: store.setupWithStock(store.profile.setup, CalendarDay.fromDate(start)));
}

/// „1:30 h“ bzw. „45 min“.
String _duration(int minutes) =>
    minutes < 60 ? tr('{0} min', [minutes]) : '${minutes ~/ 60}:${(minutes % 60).toString().padLeft(2, '0')} h';

/// Vorschau einer Strecke: Verpflegung mit einem Schalter planen, Ziele je Stunde, Intensität, ganzer Plan.
class IndoorRouteFuelSection extends ConsumerWidget {
  const IndoorRouteFuelSection({
    super.key,
    required this.enabled,
    required this.plan,
    required this.onEnabled,
    required this.onIntensity,
  });

  final bool enabled;

  /// Plan zur Fahrt; `null`, wenn die Fahrt zu kurz ist.
  final FuelPlan? plan;
  final ValueChanged<bool> onEnabled;
  final ValueChanged<FuelIntensity> onIntensity;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plan = this.plan;
    final scenario = plan?.scenario;
    final count = plan?.intra.length ?? 0;
    return FormSection(
      header: tr('Verpflegung'),
      footer: enabled
          ? tr('Während der Fahrt erinnert AIronQuads an jede Einnahme. Abgehakt steht sie im Ernährungstagebuch.')
          : null,
      children: [
        SwitchListTile(
          key: const ValueKey('quads:verpflegung'),
          value: enabled,
          onChanged: onEnabled,
          title: Text(tr('Verpflegung planen')),
          subtitle: Text(switch ((plan, scenario)) {
            _ when !enabled => tr('Kohlenhydrate, Trinken und Natrium zur Fahrt, mit Erinnerungen'),
            (_?, final scenario?) =>
              '≈ ${_duration(scenario.minutes)} · ${count == 1 ? tr('1 Einnahme') : tr('{0} Einnahmen', [count])}'
                  '${count > 0 ? tr(' alle {0} min', [scenario.intervalMinutes]) : ''}',
            _ => tr('Erst ab {0} min Fahrt.', [RideFuel.minMinutes]),
          }),
        ),
        if (enabled && plan != null && scenario != null) ...[
          ListTile(
            title: Text(tr('Pro Stunde')),
            subtitle: Text(
              [
                tr('{0} g KH', [plan.targets.carbsPerHour]),
                '${plan.targets.fluidPerHour} ml',
                if (plan.targets.sodiumPerHour > 0) tr('{0} mg Natrium', [plan.targets.sodiumPerHour]),
              ].join(' · '),
              key: const ValueKey('quads:verpflegung-ziele'),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: LiquidSpacing.xs,
              children: [
                Text(tr('Intensität'), style: AppText.footnote(context).copyWith(color: AppColors.muted(context))),
                SegmentedButton<FuelIntensity>(
                  key: const ValueKey('quads:verpflegung-intensitaet'),
                  segments: [
                    for (final intensity in FuelIntensity.values)
                      ButtonSegment(value: intensity, label: SegmentLabel(intensity.label)),
                  ],
                  selected: {scenario.intensity},
                  showSelectedIcon: false,
                  onSelectionChanged: (selection) => onIntensity(selection.first),
                ),
              ],
            ),
          ),
          ListTile(
            key: const ValueKey('quads:verpflegung-plan'),
            leading: const Icon(Icons.restaurant),
            title: Text(tr('Plan ansehen')),
            subtitle: Text(tr('Vorher, unterwegs, danach und Packliste')),
            trailing: const DisclosureChevron(),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) =>
                    FuelPlanScreen(scenario: scenario, productIDs: ref.read(fuelStoreProvider).profile.setup),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Während der Fahrt: fällige Einnahme zum Abhaken (landet im Ernährungstagebuch) oder die nächste.
class FuelReminderCard extends ConsumerStatefulWidget {
  const FuelReminderCard({super.key, required this.ride, required this.plan});

  final IndoorRideController ride;
  final FuelPlan plan;

  @override
  ConsumerState<FuelReminderCard> createState() => _FuelReminderCardState();
}

class _FuelReminderCardState extends ConsumerState<FuelReminderCard> {
  int? _lastDue;
  StreamSubscription<int>? _requests;

  @override
  void initState() {
    super.initState();
    _notice();
    // Abhaken auch per Controller-Taste (Belegung „Verpflegung abhaken“).
    _requests = widget.ride.fuelRequests.listen((index) {
      if (mounted && widget.ride.fuelStates[index] != RideFuelState.taken) unawaited(_take(index));
    });
  }

  @override
  void dispose() {
    unawaited(_requests?.cancel());
    super.dispose();
  }

  @override
  void didUpdateWidget(FuelReminderCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    _notice();
  }

  /// Neue Einnahme fällig: kurz vibrieren (die Anzeige liest der Screenreader als Live-Bereich vor).
  void _notice() {
    final due = widget.ride.fuelDue;
    if (due != null && due != _lastDue) unawaited(HapticFeedback.mediumImpact());
    _lastDue = due;
  }

  Future<void> _take(int index) async {
    final ride = widget.ride;
    final step = widget.plan.intra[index];
    ride.markFuel(index, RideFuelState.taken);
    final meals = ref.read(mealRepositoryProvider);
    final messenger = ScaffoldMessenger.of(context);
    final StoredMeal? meal;
    try {
      meal = await logFuelIntake(
        meals,
        step,
        planID: ride.fuelPlanID ?? 'squads',
        title: ride.route?.title ?? AppTerms.indoor,
        at: DateTime.now(),
      );
    } on Object {
      messenger.showSnackBar(
        SnackBar(content: Text(tr('Nicht ins Ernährungstagebuch geschrieben. Trag es später von Hand ein.'))),
      );
      return;
    }
    if (meal == null) return;
    messenger.showSnackBar(
      SnackBar(
        content: Text(tr('Im Ernährungstagebuch: {0}', [step.content])),
        action: SnackBarAction(
          label: tr('Rückgängig'),
          onPressed: () {
            unawaited(meals.delete(meal!.id));
            ride.markFuel(index, RideFuelState.open);
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ride = widget.ride;
    final plan = widget.plan;
    final colors = AppColors.of(context);
    final states = ride.fuelStates;
    final taken = states.where((state) => state == RideFuelState.taken).length;
    final progress = tr('{0} von {1} eingenommen', [taken, plan.intra.length]);
    final due = ride.fuelDue;
    final next = ride.fuelNext;
    if (due == null && next == null && taken == 0) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: LiquidSpacing.m),
      child: LiquidCard(
        tint: due == null ? null : colors.info,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: LiquidSpacing.s,
          children: [
            Row(
              spacing: LiquidSpacing.s,
              children: [
                Icon(Icons.restaurant, color: due == null ? AppColors.muted(context) : colors.info),
                Expanded(
                  child: Text(
                    due == null ? tr('Verpflegung') : tr('Verpflegung · {0}', [plan.intra[due].timeLabel]),
                    style: AppText.footnote(context).copyWith(color: AppColors.muted(context)),
                  ),
                ),
                Text(progress, key: const ValueKey('quads:verpflegung-stand'), style: AppText.footnote(context)),
              ],
            ),
            if (due != null) ...[
              Semantics(
                liveRegion: true,
                child: Text(
                  RideFuel.reminder(plan.intra[due]),
                  key: const ValueKey('quads:verpflegung-jetzt'),
                  style: AppText.headline(context),
                ),
              ),
              Row(
                spacing: LiquidSpacing.s,
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      key: const ValueKey('quads:verpflegung-erledigt'),
                      style: FilledButton.styleFrom(backgroundColor: colors.goodFill),
                      onPressed: () => unawaited(_take(due)),
                      icon: const Icon(Icons.check),
                      label: Text(tr('Erledigt')),
                    ),
                  ),
                  Expanded(
                    child: OutlinedButton(
                      key: const ValueKey('quads:verpflegung-auslassen'),
                      onPressed: () => ride.markFuel(due, RideFuelState.skipped),
                      child: Text(tr('Auslassen')),
                    ),
                  ),
                ],
              ),
            ] else if (next != null)
              Text(
                tr('In {0} min: {1}', [
                  ((plan.intra[next].minute * 60 - ride.elapsed) / 60).ceil(),
                  plan.intra[next].content,
                ]),
                key: const ValueKey('quads:verpflegung-naechste'),
                style: AppText.callout(context),
              ),
          ],
        ),
      ),
    );
  }
}

/// Auswertung: „3 von 4 Einnahmen · 75 g KH · 600 ml“.
String rideFuelSummary(FuelPlan plan, List<RideFuelState> states) {
  final taken = RideFuel.taken(plan, states);
  final count = states.where((state) => state == RideFuelState.taken).length;
  return [
    tr('{0} von {1} Einnahmen', [count, plan.intra.length]),
    if (taken.carbs > 0) tr('{0} g KH', [taken.carbs.round()]),
    if (taken.fluid > 0) '${taken.fluid.round()} ml',
  ].join(' · ');
}
