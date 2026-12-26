import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/settings/settings_store.dart';
import '../../data/storage.dart';
import '../../ui/components.dart';
import '../../ui/liquid.dart';
import '../../ui/tokens.dart';
import 'indoor_providers.dart';
import 'indoor_ride_controller.dart';

/// Gewählte feste Watt: Leistung, Watt je Schaltvorgang und das Ziel (offen, Zeit, Kilometer oder Strecke).
typedef PowerHoldChoice = ({int watts, int step, PowerHoldLimit limit, int minutes, double kilometers});

/// Woran sich eine Fahrt mit festen Watt orientiert.
enum PowerHoldLimit { open, time, distance, route }

const _minuteChoices = [20, 30, 45, 60, 90, 120];
const _kilometerChoices = [10, 20, 30, 40, 60, 90];

/// Blatt zum Starten einer Fahrt mit festen Watt (Wunsch vom 21.12.2026): Intensität oder Watt wählen, Watt je
/// Schaltvorgang, dann offen, nach Zeit, Kilometern oder auf einer Strecke.
Future<PowerHoldChoice?> showPowerHoldSheet(BuildContext context, {required int? ftp, int? watts, int? step}) =>
    showModalBottomSheet<PowerHoldChoice>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => PowerHoldSheet(ftp: ftp, watts: watts, step: step),
    );

class PowerHoldSheet extends StatefulWidget {
  const PowerHoldSheet({super.key, required this.ftp, this.watts, this.step});

  final int? ftp;

  /// Zuletzt gefahrene Watt; ohne Wahl Grundlage aus der FTP.
  final int? watts;
  final int? step;

  @override
  State<PowerHoldSheet> createState() => _PowerHoldSheetState();
}

class _PowerHoldSheetState extends State<PowerHoldSheet> {
  late int _watts = PowerHold.clamp(widget.watts ?? PowerHold.wattsFor(widget.ftp ?? 200, 0.65));
  late int _step = PowerHold.step(widget.step);
  PowerHoldLimit _limit = PowerHoldLimit.open;
  int _minutes = 60;
  int _kilometers = 30;

  void _set(int watts) => setState(() => _watts = PowerHold.clamp(watts));

  @override
  Widget build(BuildContext context) {
    final muted = AppText.footnote(context).copyWith(color: AppColors.muted(context));
    final ftp = widget.ftp;
    final percent = PowerHold.percentOfFtp(_watts, ftp);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(LiquidSpacing.l, 0, LiquidSpacing.l, LiquidSpacing.l),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(tr('Feste Watt'), style: AppText.title(context)),
            const SizedBox(height: LiquidSpacing.s),
            Text(
              tr(
                'Der Trainer hält die Leistung, egal wie schnell du trittst. Hoch- und Runterschalten am Click oder '
                'mit den Knöpfen hebt bzw. senkt sie.',
              ),
              style: muted,
            ),
            const SizedBox(height: LiquidSpacing.l),
            Row(
              children: [
                IconButton.filledTonal(
                  key: const ValueKey('quads:watt-minus'),
                  tooltip: tr('5 W weniger'),
                  onPressed: _watts > PowerHold.minWatts ? () => _set(_watts - 5) : null,
                  icon: const Icon(Icons.remove),
                ),
                Expanded(
                  child: Semantics(
                    liveRegion: true,
                    child: Column(
                      children: [
                        Text('$_watts W', key: const ValueKey('quads:watt-wert'), style: LiquidText.kpi(context)),
                        Text(percent == null ? tr('ohne FTP') : '$percent % FTP', style: muted),
                      ],
                    ),
                  ),
                ),
                IconButton.filledTonal(
                  key: const ValueKey('quads:watt-plus'),
                  tooltip: tr('5 W mehr'),
                  onPressed: _watts < PowerHold.maxWatts ? () => _set(_watts + 5) : null,
                  icon: const Icon(Icons.add),
                ),
              ],
            ),
            if (ftp != null) ...[
              const SizedBox(height: LiquidSpacing.m),
              Wrap(
                spacing: LiquidSpacing.s,
                runSpacing: LiquidSpacing.s,
                children: [
                  for (final level in PowerHold.levels)
                    ChoiceChip(
                      key: ValueKey('quads:watt-${level.label}'),
                      label: Text('${level.label} · ${PowerHold.wattsFor(ftp, level.fraction)} W'),
                      selected: _watts == PowerHold.wattsFor(ftp, level.fraction),
                      onSelected: (_) => _set(PowerHold.wattsFor(ftp, level.fraction)),
                    ),
                ],
              ),
            ],
            const SizedBox(height: LiquidSpacing.l),
            Text(tr('Je Schaltvorgang'), style: AppText.headline(context)),
            const SizedBox(height: LiquidSpacing.s),
            SegmentedButton<int>(
              key: const ValueKey('quads:watt-schritt'),
              showSelectedIcon: false,
              segments: [
                for (final step in PowerHold.steps) ButtonSegment(value: step, label: SegmentLabel('$step W')),
              ],
              selected: {_step},
              onSelectionChanged: (value) => setState(() => _step = value.single),
            ),
            const SizedBox(height: LiquidSpacing.l),
            Text(tr('Wie lange?'), style: AppText.headline(context)),
            const SizedBox(height: LiquidSpacing.s),
            SegmentedButton<PowerHoldLimit>(
              key: const ValueKey('quads:watt-ziel'),
              showSelectedIcon: false,
              segments: [
                ButtonSegment(value: PowerHoldLimit.open, label: SegmentLabel(tr('Offen'))),
                ButtonSegment(value: PowerHoldLimit.time, label: SegmentLabel(tr('Zeit'))),
                ButtonSegment(value: PowerHoldLimit.distance, label: SegmentLabel(Units.distanceUnit)),
                ButtonSegment(value: PowerHoldLimit.route, label: SegmentLabel(tr('Strecke'))),
              ],
              selected: {_limit},
              onSelectionChanged: (value) => setState(() => _limit = value.single),
            ),
            const SizedBox(height: LiquidSpacing.m),
            switch (_limit) {
              PowerHoldLimit.open => Text(tr('Du fährst, bis du die Fahrt beendest.'), style: muted),
              PowerHoldLimit.time => _chips(
                prefix: 'min',
                values: _minuteChoices,
                selected: _minutes,
                label: (value) => tr('{0} min', [value]),
                onChanged: (value) => setState(() => _minutes = value),
              ),
              PowerHoldLimit.distance => _chips(
                prefix: 'km',
                values: _kilometerChoices,
                selected: _kilometers,
                label: (value) => '$value ${Units.distanceUnit}',
                onChanged: (value) => setState(() => _kilometers = value),
              ),
              PowerHoldLimit.route => Text(
                tr('Du wählst gleich eine Strecke; das Tempo ergibt sich aus Watt und Steigung.'),
                style: muted,
              ),
            },
            const SizedBox(height: LiquidSpacing.l),
            FilledButton(
              key: const ValueKey('quads:watt-start'),
              onPressed: () => Navigator.of(context).pop<PowerHoldChoice>((
                watts: _watts,
                step: _step,
                limit: _limit,
                minutes: _minutes,
                kilometers: Units.toKilometers(_kilometers.toDouble()),
              )),
              child: Text(_limit == PowerHoldLimit.route ? tr('Strecke wählen') : tr('Losfahren')),
            ),
          ],
        ),
      ),
    );
  }

  Widget _chips({
    required String prefix,
    required List<int> values,
    required int selected,
    required String Function(int value) label,
    required ValueChanged<int> onChanged,
  }) => Wrap(
    spacing: LiquidSpacing.s,
    runSpacing: LiquidSpacing.s,
    children: [
      for (final value in values)
        ChoiceChip(
          key: ValueKey('quads:watt-$prefix-$value'),
          label: Text(label(value)),
          selected: value == selected,
          onSelected: (_) => onChanged(value),
        ),
    ],
  );
}

/// Kurztext für die Startzeile mit den zuletzt gefahrenen Watt.
String powerHoldCaption(WidgetRef ref) {
  final watts = ref.watch(settingsStoreProvider).intValue(SettingsKeys.trainerHoldWatts);
  return watts == null
      ? tr('Leistung halten wie im ERG – Schalten hebt oder senkt die Watt')
      : tr('Zuletzt {0} W · Schalten hebt oder senkt die Watt', [watts]);
}

/// Feste Watt wählen und starten (Wunsch vom 21.12.2026): offen, nach Zeit oder Kilometern gleich los, auf einer
/// Strecke erst die Strecke wählen. Leistung und Schritt bleiben für das nächste Mal gespeichert.
Future<void> startPowerHold(
  BuildContext context,
  WidgetRef ref, {
  required Future<void> Function(TrainerWorkout workout, int step) onRoute,
}) async {
  final store = ref.read(settingsStoreProvider);
  final choice = await showPowerHoldSheet(
    context,
    ftp: ref.read(indoorFtpProvider),
    watts: store.intValue(SettingsKeys.trainerHoldWatts),
    step: store.intValue(SettingsKeys.trainerHoldStep),
  );
  if (choice == null || !context.mounted) return;
  unawaited(store.setInt(SettingsKeys.trainerHoldWatts, choice.watts));
  unawaited(store.setInt(SettingsKeys.trainerHoldStep, choice.step));
  final ride = ref.read(indoorRideProvider);
  switch (choice.limit) {
    case PowerHoldLimit.open:
      ride.start(
        kind: RideKind.power,
        workout: PowerHold.workout(watts: choice.watts),
        ergStep: choice.step,
      );
    case PowerHoldLimit.time:
      ride.start(
        kind: RideKind.power,
        workout: PowerHold.workout(watts: choice.watts, minutes: choice.minutes),
        ergStep: choice.step,
      );
    case PowerHoldLimit.distance:
      ride.start(
        kind: RideKind.power,
        workout: PowerHold.workout(watts: choice.watts),
        limit: (meters: choice.kilometers * 1000, seconds: null),
        ergStep: choice.step,
      );
    case PowerHoldLimit.route:
      await onRoute(PowerHold.workout(watts: choice.watts), choice.step);
  }
}
