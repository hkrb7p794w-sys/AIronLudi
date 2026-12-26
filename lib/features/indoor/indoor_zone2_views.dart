import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/providers.dart';
import '../../ui/components.dart';
import '../../ui/liquid.dart';
import '../../ui/tokens.dart';
import 'indoor_providers.dart';
import 'indoor_ride_controller.dart';

/// Woran sich eine Zone-2-Fahrt orientiert: eine Zeit, eine Distanz oder eine Strecke.
enum Zone2Limit { time, distance, route }

/// Gewähltes Ziel einer Zone-2-Fahrt. [minutes] gilt bei [Zone2Limit.time], [kilometers] bei [Zone2Limit.distance].
typedef Zone2Choice = ({Zone2Limit limit, int minutes, double kilometers});

const _minuteChoices = [30, 45, 60, 75, 90, 120];
const _kilometerChoices = [15, 20, 30, 40, 60, 80];

/// Kurztext zum Zone-2-Ziel: Watt und, wenn bekannt, der Pulsbereich.
String zone2Caption({required int ftp, int? maxHeartRate}) {
  final watts = Zone2.targetWatts(ftp);
  final range = Zone2.heartRateRange(maxHeartRate);
  final pulse = range == null ? '' : tr(' · Puls {0}–{1} bpm', [range.low, range.high]);
  return tr('locker bei ca. {0} W{1}', [watts, pulse]);
}

/// Blatt zum Starten einer Zone-2-Fahrt: Ziel wählen (Zeit, Kilometer, Strecke) und Dauer bzw. Distanz.
Future<Zone2Choice?> showZone2Sheet(BuildContext context, {required int ftp, int? maxHeartRate}) =>
    showModalBottomSheet<Zone2Choice>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _Zone2Sheet(ftp: ftp, maxHeartRate: maxHeartRate),
    );

class _Zone2Sheet extends StatefulWidget {
  const _Zone2Sheet({required this.ftp, this.maxHeartRate});

  final int ftp;
  final int? maxHeartRate;

  @override
  State<_Zone2Sheet> createState() => _Zone2SheetState();
}

class _Zone2SheetState extends State<_Zone2Sheet> {
  Zone2Limit _limit = Zone2Limit.time;
  int _minutes = 60;
  int _kilometers = 40;

  @override
  Widget build(BuildContext context) {
    final muted = AppText.footnote(context).copyWith(color: AppColors.muted(context));
    final (low, high) = Zone2.powerBand(widget.ftp);
    final range = Zone2.heartRateRange(widget.maxHeartRate);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(LiquidSpacing.l, 0, LiquidSpacing.l, LiquidSpacing.l),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(tr('Zone 2'), style: AppText.title(context)),
            const SizedBox(height: LiquidSpacing.s),
            Text(
              tr(
                'Der Trainer hält locker {0} W (Zone 2: {1}–{2} W).'
                '{3}',
                [
                  Zone2.targetWatts(widget.ftp),
                  low,
                  high,
                  range == null
                      ? tr(' Mit Pulssender folgen die Watt dem Puls in Zone 2.')
                      : tr(' Puls Zone 2: {0}–{1} bpm – die Watt folgen dem Puls.', [range.low, range.high]),
                ],
              ),
              style: muted,
            ),
            const SizedBox(height: LiquidSpacing.l),
            SegmentedButton<Zone2Limit>(
              key: const ValueKey('quads:zone2-ziel'),
              showSelectedIcon: false,
              segments: [
                ButtonSegment(value: Zone2Limit.time, label: SegmentLabel(tr('Zeit'))),
                ButtonSegment(
                  value: Zone2Limit.distance,
                  label: SegmentLabel(Units.isImperial ? tr('Meilen') : tr('Kilometer')),
                ),
                ButtonSegment(value: Zone2Limit.route, label: SegmentLabel(tr('Strecke'))),
              ],
              selected: {_limit},
              onSelectionChanged: (value) => setState(() => _limit = value.single),
            ),
            const SizedBox(height: LiquidSpacing.l),
            switch (_limit) {
              Zone2Limit.time => _chips(
                context,
                prefix: 'min',
                values: _minuteChoices,
                selected: _minutes,
                label: (value) => tr('{0} min', [value]),
                onChanged: (value) => setState(() => _minutes = value),
              ),
              Zone2Limit.distance => _chips(
                context,
                prefix: 'km',
                values: _kilometerChoices,
                selected: _kilometers,
                label: (value) => '$value ${Units.distanceUnit}',
                onChanged: (value) => setState(() => _kilometers = value),
              ),
              Zone2Limit.route => Text(
                tr('Du wählst gleich eine Strecke und fährst sie locker in Zone 2.'),
                style: muted,
              ),
            },
            const SizedBox(height: LiquidSpacing.l),
            FilledButton(
              key: const ValueKey('quads:zone2-start'),
              onPressed: () => Navigator.of(context).pop<Zone2Choice>((
                limit: _limit,
                minutes: _minutes,
                kilometers: Units.toKilometers(_kilometers.toDouble()),
              )),
              child: Text(_limit == Zone2Limit.route ? tr('Strecke wählen') : tr('Losfahren')),
            ),
          ],
        ),
      ),
    );
  }

  Widget _chips(
    BuildContext context, {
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
          key: ValueKey('quads:zone2-$prefix-$value'),
          label: Text(label(value)),
          selected: value == selected,
          onSelected: (_) => onChanged(value),
        ),
    ],
  );
}

/// Zone-2-Fahrt wählen und starten: nach Zeit oder Kilometern gleich los, auf einer Strecke erst die Strecke wählen.
Future<void> startZone2(
  BuildContext context,
  WidgetRef ref, {
  required Future<void> Function(TrainerWorkout workout) onRoute,
}) async {
  final ftp = ref.read(indoorFtpProvider) ?? 200;
  final maxHeartRate = ref.read(maxHeartRateProvider).value?.value;
  final choice = await showZone2Sheet(context, ftp: ftp, maxHeartRate: maxHeartRate);
  if (choice == null || !context.mounted) return;
  final ride = ref.read(indoorRideProvider);
  switch (choice.limit) {
    case Zone2Limit.time:
      ride.start(
        kind: RideKind.zone2,
        workout: Zone2.workout(ftp: ftp, minutes: choice.minutes, maxHeartRate: maxHeartRate),
      );
    case Zone2Limit.distance:
      ride.start(
        kind: RideKind.zone2,
        workout: Zone2.workout(ftp: ftp, maxHeartRate: maxHeartRate),
        limit: (meters: choice.kilometers * 1000, seconds: null),
      );
    case Zone2Limit.route:
      await onRoute(Zone2.workout(ftp: ftp, maxHeartRate: maxHeartRate));
  }
}
