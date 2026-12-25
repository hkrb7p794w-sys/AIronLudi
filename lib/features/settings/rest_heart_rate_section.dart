import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/providers.dart';
import '../../ui/components.dart';
import 'heart_rate_sensor_screen.dart';

/// Gym-Einstellung „Puls in der Einheit“: einschalten, Sender verbinden und auf Wunsch die Satzpause nach Puls enden
/// lassen (Verbesserung 22).
class RestHeartRateSection extends ConsumerWidget {
  const RestHeartRateSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(coachSettingsProvider);
    final gym = settings.gym;
    final paired = ref.watch(heartRateMonitorProvider.select((monitor) => monitor.paired?.name));
    final max = ref.watch(maxHeartRateProvider).value?.value;
    final automatic = HeartRateRestWatch.thresholdFor(maxHeartRate: max);
    void change(void Function(GymSettings gym) edit) {
      edit(gym);
      settings.gym = gym;
    }

    final own = gym.restReadyHeartRate;
    final minimum = HeartRateRestWatch.minimumRest.inSeconds;
    return FormSection(
      header: tr('Puls in der Einheit'),
      footer: !gym.usesHeartRate
          ? tr(
              'Zeigt während der Einheit Puls und Zone eines Brustgurts oder einer Uhr und speichert sie mit. Aus: Die App '
              'verbindet nichts und zeigt keine Pulsleiste.',
            )
          : tr(
              'Eine Garmin-Uhr sendet den Puls erst, wenn du dort „Herzfrequenz übertragen“ startest. Pause nach Puls: Mit '
              'Pulssender endet die Satzpause, sobald dein Puls einige Sekunden unter der Schwelle liegt – frühestens '
              'nach {0} Sekunden, spätestens nach der eingestellten Zeit. Ohne Puls gilt nur die Zeit. Automatisch: '
              '{1} % deiner maximalen Herzfrequenz'
              '{2}.',
              [
                minimum,
                HeartRateRestWatch.automaticPercent,
                max == null ? tr(' (unbekannt, daher {0} bpm)', [HeartRateRestWatch.fallbackThreshold]) : '',
              ],
            ),
      children: [
        SwitchListTile.adaptive(
          title: Text(tr('Puls anzeigen und aufzeichnen')),
          value: gym.usesHeartRate,
          onChanged: (value) => change((gym) => gym.usesHeartRate = value),
        ),
        if (gym.usesHeartRate) ...[
          ListTile(
            leading: const Icon(Icons.monitor_heart_outlined),
            title: Text(paired == null ? tr('Pulssender verbinden') : tr('Pulssender')),
            subtitle: Text(paired ?? tr('Noch keiner gekoppelt')),
            trailing: const DisclosureChevron(),
            onTap: () =>
                Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const HeartRateSensorScreen())),
          ),
          SwitchListTile.adaptive(
            title: Text(tr('Pause endet, wenn der Puls gesunken ist')),
            value: gym.restByHeartRate,
            onChanged: (value) => change((gym) => gym.restByHeartRate = value),
          ),
        ],
        if (gym.usesHeartRate && gym.restByHeartRate)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: DropdownButtonFormField<int>(
              key: ValueKey('rest-heart-rate-${own ?? 0}-$automatic'),
              initialValue: own ?? 0,
              isExpanded: true,
              decoration: InputDecoration(labelText: tr('Bereit unter')),
              items: [
                DropdownMenuItem(value: 0, child: Text(tr('Automatisch ({0} bpm)', [automatic]))),
                for (final bpm in {...HeartRateRestWatch.options, ?own}.toList()..sort())
                  DropdownMenuItem(value: bpm, child: Text(tr('{0} bpm', [bpm]))),
              ],
              onChanged: (value) =>
                  change((gym) => gym.restReadyHeartRate = value == null || value == 0 ? null : value),
            ),
          ),
      ],
    );
  }
}
