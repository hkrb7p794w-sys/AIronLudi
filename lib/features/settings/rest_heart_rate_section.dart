import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/providers.dart';
import '../../ui/components.dart';

/// Gym-Einstellung „Pause nach Puls“ (Verbesserung 22): Satzpause endet, sobald der Puls gesunken ist.
class RestHeartRateSection extends ConsumerWidget {
  const RestHeartRateSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(coachSettingsProvider);
    final gym = settings.gym;
    final paired = ref.watch(heartRateMonitorProvider.select((monitor) => monitor.paired != null));
    final max = ref.watch(liveMaxHeartRateProvider).value?.value;
    final automatic = HeartRateRestWatch.thresholdFor(maxHeartRate: max);
    void change(void Function(GymSettings gym) edit) {
      edit(gym);
      settings.gym = gym;
    }

    final own = gym.restReadyHeartRate;
    final minimum = HeartRateRestWatch.minimumRest.inSeconds;
    return FormSection(
      header: 'Pause nach Puls',
      footer:
          'Mit Pulssender endet die Satzpause, sobald dein Puls einige Sekunden unter der Schwelle liegt – frühestens '
          'nach $minimum Sekunden, spätestens nach der eingestellten Zeit. Ohne Puls gilt nur die Zeit. Automatisch: '
          '${HeartRateRestWatch.automaticPercent} % deiner maximalen Herzfrequenz'
          '${max == null ? ' (unbekannt, daher ${HeartRateRestWatch.fallbackThreshold} bpm)' : ''}.'
          '${paired ? '' : ' Dafür unter „Pulssender“ einen Brustgurt oder eine Uhr koppeln.'}',
      children: [
        SwitchListTile.adaptive(
          title: const Text('Pause endet, wenn der Puls gesunken ist'),
          value: gym.restByHeartRate,
          onChanged: (value) => change((gym) => gym.restByHeartRate = value),
        ),
        if (gym.restByHeartRate)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: DropdownButtonFormField<int>(
              key: ValueKey('rest-heart-rate-${own ?? 0}-$automatic'),
              initialValue: own ?? 0,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Bereit unter'),
              items: [
                DropdownMenuItem(value: 0, child: Text('Automatisch ($automatic bpm)')),
                for (final bpm in {...HeartRateRestWatch.options, ?own}.toList()..sort())
                  DropdownMenuItem(value: bpm, child: Text('$bpm bpm')),
              ],
              onChanged: (value) =>
                  change((gym) => gym.restReadyHeartRate = value == null || value == 0 ? null : value),
            ),
          ),
      ],
    );
  }
}
