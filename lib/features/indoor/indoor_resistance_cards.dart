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
            segments: [
              ButtonSegment(value: true, label: SegmentLabel('ERG')),
              ButtonSegment(value: false, label: SegmentLabel(tr('Simulation'))),
            ],
            selected: {ride.isErg},
            onSelectionChanged: (selection) => ride.setErg(selection.first),
          ),
          const SizedBox(height: LiquidSpacing.xs),
          Text(
            ride.isErg
                ? tr('Der Trainer hält die Watt, egal wie schnell du trittst.')
                : ride.hasErgTarget
                ? tr('Gang und Steigung bestimmen den Widerstand, die Ziel-Watt triffst du selbst.')
                : tr('Gang und Steigung bestimmen den Widerstand. ERG hält die Watt, die du gerade fährst.'),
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
          Text(tr('Ziel {0} W', [ride.targetWatts ?? '–']), style: AppText.headline(context)),
          Text(switch (ride.kind) {
            RideKind.power => [
              if (PowerHold.percentOfFtp(ride.targetWatts ?? 0, ride.ftp) case final percent?) '$percent % FTP',
              tr('Hoch- und Runterschalten ändert die Watt um {0} W.', [ride.ergStepWatts]),
            ].join(' · '),
            _ when offset == 0 => tr('Der Trainer hält die Leistung.'),
            _ => tr('Angepasst um {0}{1} W.', [offset > 0 ? '+' : '', offset]),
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
        title: Text(tr('Schaltung')),
        children: [
          for (final mode in [null, ...ShiftingMode.values])
            SimpleDialogOption(
              key: ValueKey('quads:schaltung:${mode?.name ?? 'auto'}'),
              onPressed: () => Navigator.of(context).pop((mode: mode)),
              child: ListTile(
                title: Text(mode?.label ?? tr('Automatisch')),
                subtitle: Text(switch (mode) {
                  null => tr('Im Trainer, wenn er die {0} hat und die Steigung schafft, sonst berechnet.', [
                    AppTerms.pick(tr('Zwift-Schaltung'), tr('virtuelle Schaltung')),
                  ]),
                  ShiftingMode.trainer => AppTerms.pick(
                    tr('Der Trainer schaltet selbst (Zwift-Schaltung, z. B. D100 mit Zwift Cog).'),
                    tr('Der Trainer schaltet selbst.'),
                  ),
                  ShiftingMode.simulated => tr('Die App rechnet aus Gang und Trittfrequenz die Watt.'),
                  ShiftingMode.grade => tr('Jeder Gang macht die Steigung um 0,5 % steiler oder flacher.'),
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
        title: Text(tr('Schwerste Gänge')),
        children: [
          for (final percent in GearHardness.choices)
            SimpleDialogOption(
              key: ValueKey('quads:gaenge:$percent'),
              onPressed: () => Navigator.of(context).pop(percent),
              child: ListTile(
                title: Text(GearHardness.label(percent)),
                subtitle: Text(
                  tr('Gang 24: Übersetzung {0}', [
                    GermanFormat.decimal(VirtualGears.ratio(VirtualGears.count, hardness: percent)),
                  ]),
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
            downLabel: tr('Leichter'),
            upLabel: tr('Schwerer'),
            onDown: () => ride.shift(-1),
            onUp: () => ride.shift(1),
            center: Semantics(
              container: true,
              label: tr('Gang {0} von {1}', [ride.gear, VirtualGears.count]),
              excludeSemantics: true,
              child: Column(
                children: [
                  Text('${ride.gear}', style: LiquidText.kpi(context, size: 44)),
                  Text(tr('Gang · {0}', [GermanFormat.decimal(ratio)]), style: LiquidText.label(context)),
                ],
              ),
            ),
          ),
          if (ride.route == null) ...[
            const SizedBox(height: LiquidSpacing.m),
            Text(
              tr('Steigung {0}{1} %', [ride.gradePercent > 0 ? '+' : '', GermanFormat.decimal(ride.gradePercent)]),
              style: AppText.headline(context),
            ),
            Slider(
              key: const ValueKey('quads:steigung'),
              min: -5,
              max: 15,
              divisions: 40,
              value: ride.gradePercent,
              label: GermanFormat.percent(GermanFormat.decimal(ride.gradePercent)),
              semanticFormatterCallback: (value) => tr('Steigung {0} Prozent', [GermanFormat.decimal(value)]),
              onChanged: ride.setGrade,
            ),
          ],
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(tr('Schaltung')),
            subtitle: Text(switch (ride.chosenShifting) {
              _ when ride.shiftingUnavailable => tr('Im Trainer – die Schaltung antwortet nicht, die App rechnet'),
              final chosen? => chosen.label,
              null => tr('{0} (automatisch)', [ride.shifting.label]),
            }),
            trailing: const DisclosureChevron(),
            onTap: () => _chooseShifting(context),
          ),
          ListTile(
            key: const ValueKey('quads:gaenge'),
            contentPadding: EdgeInsets.zero,
            title: Text(tr('Schwerste Gänge')),
            subtitle: Text(
              ride.gearHardness == GearHardness.standard
                  ? tr('{0} – zu leicht? Hier schwerer machen', [AppTerms.pick(tr('Wie Zwift'), tr('Standard'))])
                  : tr('{0} – die oberen Gänge sind schwerer', [GearHardness.label(ride.gearHardness)]),
            ),
            trailing: const DisclosureChevron(),
            onTap: () => _chooseHardness(context),
          ),
        ],
      ),
    );
  }
}
