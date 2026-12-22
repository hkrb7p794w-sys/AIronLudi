import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/routing/routing_providers.dart';
import '../../ui/components.dart';
import '../../ui/liquid.dart';
import '../../ui/tokens.dart';

/// Untergrund und Schwierigkeit einer Route: Schwierigkeitsgrad aus Kondition und Technik, darunter je ein farbiges
/// Band für Belag und Wegart mit Anteilen. Die Schwierigkeit steht sofort (aus Länge und Höhen), die Wegdaten kommen
/// aus OpenStreetMap nach.
class RouteSurfaceCard extends ConsumerWidget {
  const RouteSurfaceCard({super.key, required this.route});

  final PlannedRoute route;

  static Color surfaceColor(SurfaceKind kind) => switch (kind) {
    SurfaceKind.asphalt => AppPalette.indigo,
    SurfaceKind.cobbles => AppPalette.purple,
    SurfaceKind.gravel => AppPalette.amber,
    SurfaceKind.natural => AppPalette.brown,
    SurfaceKind.unknown => AppPalette.grey,
  };

  static Color wayColor(WayType way) => switch (way) {
    WayType.cycleway => AppPalette.blue,
    WayType.street => AppPalette.teal,
    WayType.mainRoad => AppPalette.deepOrange,
    WayType.track => AppPalette.green,
    WayType.footway => AppPalette.pink,
    WayType.steps => AppPalette.red,
    WayType.other => AppPalette.grey,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final surface = ref.watch(routeSurfaceProvider(route));
    final difficulty = RouteDifficulty.of(discipline: route.discipline, points: route.points, surface: surface.value);
    return LiquidCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: LiquidSpacing.m,
        children: [
          Row(
            spacing: 8,
            children: [
              Icon(Icons.terrain_outlined, color: scheme.primary),
              Expanded(child: Text('Untergrund & Schwierigkeit', style: Theme.of(context).textTheme.titleMedium)),
            ],
          ),
          Semantics(
            label: 'Schwierigkeit ${difficulty.level.label}. ${difficulty.reasons.join('. ')}',
            excludeSemantics: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 6,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    AppChip(text: difficulty.level.label, color: scheme.primary),
                    AppChip(text: 'Kondition: ${difficulty.fitness.label}', color: scheme.secondary),
                    AppChip(text: 'Technik: ${difficulty.technique.label}', color: scheme.tertiary),
                  ],
                ),
                for (final reason in difficulty.reasons) Text(reason, style: AppText.callout(context)),
              ],
            ),
          ),
          switch (surface) {
            AsyncData(:final value) when value.isEmpty => Text(
              'Für diese Route liegen keine Wegdaten vor.',
              style: LiquidText.label(context),
            ),
            AsyncData(:final value) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: LiquidSpacing.m,
              children: [
                _ShareBlock(
                  title: 'Belag',
                  shares: [
                    for (final share in value.surfaces) (share.kind.label, share.meters, surfaceColor(share.kind)),
                  ],
                  bands: [
                    for (final segment in value.segments)
                      (segment.lengthMeters / value.totalMeters, surfaceColor(segment.surface)),
                  ],
                ),
                _ShareBlock(
                  title: 'Wegart',
                  shares: [for (final share in value.ways) (share.kind.label, share.meters, wayColor(share.kind))],
                  bands: [
                    for (final segment in value.segments)
                      (segment.lengthMeters / value.totalMeters, wayColor(segment.way)),
                  ],
                ),
              ],
            ),
            AsyncError() => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 6,
              children: [
                Text(
                  'Belag und Wegart sind gerade nicht abrufbar. Die Schwierigkeit oben gilt ohne Wegdaten.',
                  style: LiquidText.label(context),
                ),
                TextButton.icon(
                  onPressed: () => ref.invalidate(routeSurfaceProvider(route)),
                  icon: const Icon(Icons.refresh),
                  label: const Text('Erneut versuchen'),
                ),
              ],
            ),
            _ => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 6,
              children: [
                const LinearProgressIndicator(),
                Text('Belag und Wegart werden geladen …', style: LiquidText.label(context)),
              ],
            ),
          },
          Text('Wegdaten: OpenStreetMap', style: AppText.caption(context).copyWith(color: AppColors.muted(context))),
        ],
      ),
    );
  }
}

/// Überschrift, Band in Streckenreihenfolge und Liste der Anteile (Farbe, Name, km, Prozent).
class _ShareBlock extends StatelessWidget {
  const _ShareBlock({required this.title, required this.shares, required this.bands});

  final String title;
  final List<(String label, double meters, Color color)> shares;
  final List<(double fraction, Color color)> bands;

  @override
  Widget build(BuildContext context) {
    final total = shares.fold(0.0, (sum, share) => sum + share.$2);
    String percent(double meters) => total <= 0 ? '' : '${(meters / total * 100).round()} %';
    String km(double meters) => '${(meters / 1000).toStringAsFixed(1).replaceAll('.', ',')} km';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 6,
      children: [
        Text(title.toUpperCase(), style: LiquidText.sectionHeader(context)),
        Semantics(
          label: '$title: ${[for (final share in shares) '${share.$1} ${percent(share.$2)}'].join(', ')}',
          excludeSemantics: true,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(LiquidRadii.pill),
            child: SizedBox(
              height: 12,
              child: Row(
                children: [
                  for (final (fraction, color) in bands)
                    if (fraction > 0)
                      Expanded(
                        // Mindestens 1 von 1000 Teilen, damit sehr kurze Stücke nicht verschwinden.
                        flex: (fraction * 1000).round().clamp(1, 1000),
                        child: ColoredBox(color: color),
                      ),
                ],
              ),
            ),
          ),
        ),
        for (final (label, meters, color) in shares)
          Row(
            spacing: 8,
            children: [
              Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3)),
              ),
              Expanded(child: Text(label, style: AppText.callout(context))),
              Text(km(meters), style: AppText.callout(context).copyWith(color: AppColors.muted(context))),
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 44),
                child: Text(percent(meters), textAlign: TextAlign.end, style: AppText.callout(context)),
              ),
            ],
          ),
      ],
    );
  }
}
