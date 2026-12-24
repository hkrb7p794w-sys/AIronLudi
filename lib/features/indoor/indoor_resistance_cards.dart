import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';

import '../../services/trainer/trainer_devices.dart';
import '../../ui/components.dart';
import '../../ui/liquid.dart';
import '../../ui/tokens.dart';
import 'indoor_ride_controller.dart';
import 'indoor_step_buttons.dart';

/// Während der Fahrt zwischen ERG und Simulation wechseln (Wunsch vom 23.12.2026); nur, wo es geht.
class ErgSwitch extends StatelessWidget {
  const ErgSwitch({super.key, required this.ride});

  final IndoorRideController ride;

  @override
  Widget build(BuildContext context) {
    if (!ride.canSwitchErg) return const SizedBox.shrink();
    return LiquidCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SegmentedButton<bool>(
            key: const ValueKey('quads:modus'),
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: true, label: Text('ERG')),
              ButtonSegment(value: false, label: Text('Simulation')),
            ],
            selected: {ride.isErg},
            onSelectionChanged: (selection) => ride.setErg(selection.first),
          ),
          const SizedBox(height: LiquidSpacing.xs),
          Text(
            ride.isErg
                ? 'Der Trainer hält die Watt, egal wie schnell du trittst.'
                : ride.hasErgTarget
                ? 'Gang und Steigung bestimmen den Widerstand, die Ziel-Watt triffst du selbst.'
                : 'Gang und Steigung bestimmen den Widerstand. ERG hält die Watt, die du gerade fährst.',
            style: AppText.footnote(context).copyWith(color: AppColors.muted(context)),
          ),
        ],
      ),
    );
  }
}

/// ERG: Ziel verschieben (auch mit dem Click).
class ErgCard extends StatelessWidget {
  const ErgCard({super.key, required this.ride});

  final IndoorRideController ride;

  @override
  Widget build(BuildContext context) {
    final offset = ride.ergOffset;
    return LiquidCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Ziel ${ride.targetWatts ?? '–'} W', style: AppText.headline(context)),
          Text(switch (ride.kind) {
            RideKind.power => [
              if (PowerHold.percentOfFtp(ride.targetWatts ?? 0, ride.ftp) case final percent?) '$percent % FTP',
              'Hoch- und Runterschalten ändert die Watt um ${ride.ergStepWatts} W.',
            ].join(' · '),
            _ when offset == 0 => 'Der Trainer hält die Leistung.',
            _ => 'Angepasst um ${offset > 0 ? '+' : ''}$offset W.',
          }, style: AppText.footnote(context).copyWith(color: AppColors.muted(context))),
          const SizedBox(height: LiquidSpacing.m),
          IndoorStepButtons(
            downLabel: '−${ride.ergStepWatts} W',
            upLabel: '+${ride.ergStepWatts} W',
            onDown: () => ride.shift(-1),
            onUp: () => ride.shift(1),
            center: null,
          ),
        ],
      ),
    );
  }
}

/// Freie Fahrt: Gang und Steigung.
class GearCard extends StatelessWidget {
  const GearCard({super.key, required this.ride, required this.devices});

  final IndoorRideController ride;
  final TrainerDevices devices;

  Future<void> _chooseShifting(BuildContext context) async {
    // Im Record, damit „Automatisch“ (null) vom Schließen ohne Wahl zu unterscheiden ist.
    final chosen = await showDialog<({ShiftingMode? mode})>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Schaltung'),
        children: [
          for (final mode in [null, ...ShiftingMode.values])
            SimpleDialogOption(
              key: ValueKey('quads:schaltung:${mode?.name ?? 'auto'}'),
              onPressed: () => Navigator.of(context).pop((mode: mode)),
              child: ListTile(
                title: Text(mode?.label ?? 'Automatisch'),
                subtitle: Text(switch (mode) {
                  null =>
                    'Im Trainer, wenn er die ${AppTerms.pick('Zwift-Schaltung', 'virtuelle Schaltung')} hat und die Steigung schafft, sonst berechnet.',
                  ShiftingMode.trainer => AppTerms.pick(
                    'Der Trainer schaltet selbst (Zwift-Schaltung, z. B. D100 mit Zwift Cog).',
                    'Der Trainer schaltet selbst.',
                  ),
                  ShiftingMode.simulated => 'Die App rechnet aus Gang und Trittfrequenz die Watt.',
                  ShiftingMode.grade => 'Jeder Gang macht die Steigung um 0,5 % steiler oder flacher.',
                }),
                trailing: ride.chosenShifting == mode ? const Icon(Icons.check) : null,
              ),
            ),
        ],
      ),
    );
    if (chosen != null) ride.setShifting(chosen.mode);
  }

  Future<void> _chooseHardness(BuildContext context) async {
    final chosen = await showDialog<int>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Schwerste Gänge'),
        children: [
          for (final percent in GearHardness.choices)
            SimpleDialogOption(
              key: ValueKey('quads:gaenge:$percent'),
              onPressed: () => Navigator.of(context).pop(percent),
              child: ListTile(
                title: Text(GearHardness.label(percent)),
                subtitle: Text(
                  'Gang 24: Übersetzung ${GermanFormat.decimal(VirtualGears.ratio(VirtualGears.count, hardness: percent))}',
                ),
                trailing: ride.gearHardness == percent ? const Icon(Icons.check) : null,
              ),
            ),
        ],
      ),
    );
    if (chosen != null) ride.setGearHardness(chosen);
  }

  @override
  Widget build(BuildContext context) {
    final ratio = VirtualGears.ratio(ride.gear, hardness: ride.gearHardness);
    return LiquidCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IndoorStepButtons(
            downLabel: 'Leichter',
            upLabel: 'Schwerer',
            onDown: () => ride.shift(-1),
            onUp: () => ride.shift(1),
            center: Semantics(
              container: true,
              label: 'Gang ${ride.gear} von ${VirtualGears.count}',
              excludeSemantics: true,
              child: Column(
                children: [
                  Text('${ride.gear}', style: LiquidText.kpi(context, size: 44)),
                  Text('Gang · ${GermanFormat.decimal(ratio)}', style: LiquidText.label(context)),
                ],
              ),
            ),
          ),
          if (ride.route == null) ...[
            const SizedBox(height: LiquidSpacing.m),
            Text(
              'Steigung ${ride.gradePercent > 0 ? '+' : ''}${GermanFormat.decimal(ride.gradePercent)} %',
              style: AppText.headline(context),
            ),
            Slider(
              key: const ValueKey('quads:steigung'),
              min: -5,
              max: 15,
              divisions: 40,
              value: ride.gradePercent,
              label: '${GermanFormat.decimal(ride.gradePercent)} %',
              semanticFormatterCallback: (value) => 'Steigung ${GermanFormat.decimal(value)} Prozent',
              onChanged: ride.setGrade,
            ),
          ],
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Schaltung'),
            subtitle: Text(switch (ride.chosenShifting) {
              _ when ride.shiftingUnavailable => 'Im Trainer – die Schaltung antwortet nicht, die App rechnet',
              final chosen? => chosen.label,
              null => '${ride.shifting.label} (automatisch)',
            }),
            trailing: const DisclosureChevron(),
            onTap: () => _chooseShifting(context),
          ),
          ListTile(
            key: const ValueKey('quads:gaenge'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Schwerste Gänge'),
            subtitle: Text(
              ride.gearHardness == GearHardness.standard
                  ? '${AppTerms.pick('Wie Zwift', 'Standard')} – zu leicht? Hier schwerer machen'
                  : '${GearHardness.label(ride.gearHardness)} – die oberen Gänge sind schwerer',
            ),
            trailing: const DisclosureChevron(),
            onTap: () => _chooseHardness(context),
          ),
        ],
      ),
    );
  }
}
