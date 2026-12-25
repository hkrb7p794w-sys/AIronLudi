import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/trainer/indoor_route_store.dart';
import '../../ui/components.dart';
import '../../ui/liquid.dart';
import '../../ui/tokens.dart';
import 'indoor_providers.dart';
import 'indoor_route_views.dart';

/// AIronQuads › Weiterfahren: angefangene Strecken mit Stelle, Rest und geschätzter Zeit. Tippen öffnet die Vorschau mit
/// passendem Startpunkt. Ohne angefangene Strecke nichts.
class ResumeRoutesSection extends ConsumerWidget {
  const ResumeRoutesSection({super.key, required this.onResume});

  final void Function(SavedIndoorRoute saved, RouteProgress progress) onResume;

  /// So viele zeigt die Startseite.
  static const shown = 3;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final progress = ref.watch(routeProgressProvider);
    if (progress.isEmpty) return const SizedBox.shrink();
    final saved = {
      for (final route in ref.watch(indoorRoutesProvider).value ?? const <SavedIndoorRoute>[]) route.id: route,
    };
    final open = [
      for (final entry in progress)
        if (saved[entry.id] case final route?) (route: route, progress: entry),
    ];
    if (open.isEmpty) return const SizedBox.shrink();
    final time = ref.watch(routeTimeProvider);
    return FormSection(
      header: tr('Weiterfahren'),
      children: [
        for (final (:route, progress: entry) in open.take(shown))
          ListTile(
            key: ValueKey('quads:weiter:${route.id}'),
            leading: const Icon(Icons.history),
            title: Text(route.title),
            subtitle: Text(
              tr(
                'Weiter ab km {0} · noch {1} · '
                '{2}',
                [
                  GermanFormat.decimal(entry.at / 1000),
                  routeKilometers(entry.remaining),
                  time(entry.remaining, entry.gain),
                ],
              ),
            ),
            trailing: IconButton(
              key: ValueKey('quads:weiter-entfernen:${route.id}'),
              tooltip: tr('{0} nicht mehr anbieten', [route.title]),
              icon: const Icon(Icons.close),
              onPressed: () => ref.read(routeProgressProvider.notifier).remove(route.id),
            ),
            onTap: () => onResume(route, entry),
          ),
      ],
    );
  }
}

/// Zeile „FTP für diese Fahrt“: Workouts, Zone 2 und Rennplan rechnen einmal mit einer anderen FTP.
class RideFtpTile extends ConsumerWidget {
  const RideFtpTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chosen = ref.watch(rideFtpProvider);
    final profile = ref.watch(profileFtpProvider);
    return ListTile(
      key: const ValueKey('quads:fahrt-ftp'),
      leading: const Icon(Icons.speed),
      title: Text(tr('FTP für diese Fahrt')),
      subtitle: Text(switch ((chosen, profile)) {
        (final watts?, _) => tr('{0} W – nur für die nächste Fahrt', [watts]),
        (_, final watts?) => tr('{0} W wie im Profil', [watts]),
        _ => tr('Nicht bekannt'),
      }),
      trailing: const DisclosureChevron(),
      onTap: () => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) => const _RideFtpSheet(),
      ),
    );
  }
}

class _RideFtpSheet extends ConsumerWidget {
  const _RideFtpSheet();

  static const _step = 5;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(profileFtpProvider);
    final chosen = ref.watch(rideFtpProvider);
    final ftp = chosen ?? profile ?? 200;
    final notifier = ref.read(rideFtpProvider.notifier);
    // Zurück beim Wert aus dem Profil gilt wieder das Profil.
    void set(int watts) => notifier.set(watts == profile ? null : watts);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(LiquidSpacing.l, 0, LiquidSpacing.l, LiquidSpacing.l),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(tr('FTP für diese Fahrt'), style: AppText.title(context)),
            const SizedBox(height: LiquidSpacing.xs),
            Text(
              tr(
                'Heute müde oder besonders fit? Einheiten, Zone 2 und Rennplan rechnen einmal mit diesem Wert. Dein Profil '
                'bleibt, wie es ist.',
              ),
              style: AppText.footnote(context).copyWith(color: AppColors.muted(context)),
            ),
            const SizedBox(height: LiquidSpacing.m),
            Row(
              children: [
                IconButton.filledTonal(
                  key: const ValueKey('quads:fahrt-ftp-weniger'),
                  tooltip: tr('{0} W weniger', [_step]),
                  icon: const Icon(Icons.remove),
                  onPressed: ftp > RideFtp.min ? () => set(ftp - _step) : null,
                ),
                Expanded(
                  child: Text(
                    '$ftp W',
                    key: const ValueKey('quads:fahrt-ftp-wert'),
                    textAlign: TextAlign.center,
                    style: LiquidText.kpi(context, size: 34),
                  ),
                ),
                IconButton.filledTonal(
                  key: const ValueKey('quads:fahrt-ftp-mehr'),
                  tooltip: tr('{0} W mehr', [_step]),
                  icon: const Icon(Icons.add),
                  onPressed: ftp < RideFtp.max ? () => set(ftp + _step) : null,
                ),
              ],
            ),
            const SizedBox(height: LiquidSpacing.m),
            if (chosen != null)
              TextButton(
                key: const ValueKey('quads:fahrt-ftp-profil'),
                onPressed: () => notifier.set(null),
                child: Text(profile == null ? tr('Zurücksetzen') : tr('Wie im Profil ({0} W)', [profile])),
              ),
            FilledButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr('Fertig'))),
          ],
        ),
      ),
    );
  }
}
