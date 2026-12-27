import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/heart_rate/heart_rate_monitor.dart';
import '../../services/providers.dart';
import '../../ui/liquid.dart';
import '../../ui/symbols.dart';
import '../../ui/tokens.dart';
import 'gym_providers.dart';

/// Live-Puls in der Live-Einheit (Verbesserung 15): erscheint nur, wenn der Puls in den Gym-
/// Einstellungen eingeschaltet und ein Pulssender gekoppelt ist. Solange die Leiste
/// sichtbar ist, hält sie die Verbindung offen; danach trennt der Monitor (Akku).
class LivePulseBar extends ConsumerStatefulWidget {
  const LivePulseBar({super.key});

  @override
  ConsumerState<LivePulseBar> createState() => _LivePulseBarState();
}

class _LivePulseBarState extends ConsumerState<LivePulseBar> {
  late final HeartRateMonitor _monitor = ref.read(heartRateMonitorProvider);

  @override
  void initState() {
    super.initState();
    _monitor.acquire();
  }

  @override
  void dispose() {
    _monitor.release();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final monitor = ref.watch(heartRateMonitorProvider);
    if (monitor.paired == null) return const SizedBox.shrink();
    final bpm = monitor.beatsPerMinute;
    final max = ref.watch(maxHeartRateProvider).value?.value;
    final zone = bpm == null ? null : LiveHeartRateZone.zone(bpm, max);
    // Pause nach Puls (Verbesserung 22): Schwelle zeigen, solange die Pause läuft.
    final resting = ref.watch(gymControllerProvider.select((gym) => gym.restEndsAt != null));
    final restSettings = ref.watch(
      coachSettingsProvider.select((settings) => (settings.gym.restByHeartRate, settings.gym.restReadyHeartRate)),
    );
    final readyBelow = resting && restSettings.$1
        ? HeartRateRestWatch.thresholdFor(own: restSettings.$2, maxHeartRate: max)
        : null;
    final muted = AppText.callout(context).copyWith(color: AppColors.muted(context));
    final (String status, bool canReconnect) = switch (monitor.state) {
      HeartRateLinkState.disconnected => (tr('Puls nicht verbunden'), true),
      _ when bpm != null => ('', false),
      _ when monitor.problem == HeartRateProblem.notBroadcasting => (
        monitor.isGarminWatch ? tr('Uhr sendet noch keinen Puls') : tr('Pulssender sendet keinen Puls'),
        false,
      ),
      HeartRateLinkState.connected when !monitor.measuresWithoutPulse => (tr('Puls: wartet auf Messung'), false),
      HeartRateLinkState.connected when monitor.isGarminWatch => (tr('Puls: Uhr misst noch'), false),
      HeartRateLinkState.connected => (tr('Puls: Gurt anlegen'), false),
      HeartRateLinkState.connecting => (tr('Puls verbindet …'), false),
      // Sender länger weg (z. B. Uhr sendet noch nicht): die App sucht weiter, bis er wieder da ist.
      HeartRateLinkState.reconnecting when monitor.problem == HeartRateProblem.unreachable => (
        tr('Puls nicht erreichbar – sucht weiter …'),
        false,
      ),
      HeartRateLinkState.reconnecting => (tr('Puls: verbindet erneut …'), false),
    };
    final label = bpm == null
        ? status
        : tr('Puls {0} Schläge pro Minute{1}{2}', [
            bpm,
            zone == null
                ? ''
                : zone == 0
                ? tr(', unter Zone 1')
                : tr(', Zone {0}', [zone]),
            readyBelow == null ? '' : tr(', Pause endet unter {0}', [readyBelow]),
          ]);
    return Semantics(
      label: label,
      button: canReconnect,
      excludeSemantics: true,
      child: Material(
        color: Theme.of(context).colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(LiquidRadii.inner),
        child: InkWell(
          borderRadius: BorderRadius.circular(LiquidRadii.inner),
          onTap: canReconnect ? monitor.connectPaired : null,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(
                children: [
                  Icon(AppSymbols.of('heart.fill'), size: 20, color: AppPalette.red),
                  const SizedBox(width: 8),
                  if (bpm == null)
                    Expanded(child: Text(status, style: muted))
                  else ...[
                    Text('$bpm', style: LiquidText.kpi(context, size: 24)),
                    const SizedBox(width: 4),
                    Text('bpm', style: muted),
                    // Bei großer Schrift bricht die Schwelle um, statt abgeschnitten zu werden.
                    if (readyBelow != null)
                      Expanded(child: Text(tr(' · bereit unter {0}', [readyBelow]), style: muted))
                    else
                      const Spacer(),
                    if (zone != null)
                      Text(zone == 0 ? tr('unter Zone 1') : tr('Zone {0}', [zone]), style: AppText.headline(context)),
                  ],
                  if (canReconnect) ...[
                    const SizedBox(width: 8),
                    Text(
                      tr('Verbinden'),
                      style: AppText.callout(context).copyWith(color: Theme.of(context).colorScheme.primary),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
