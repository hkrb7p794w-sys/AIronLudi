import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/routing/routing_providers.dart';
import '../../ui/components.dart';
import '../../ui/liquid.dart';
import '../../ui/tokens.dart';
import 'route_parts.dart';

/// Farben der Wegtypen und Untergründe (Bänder, Legende, Hervorhebung auf der Karte).
abstract final class SurfaceColors {
  static Color surface(SurfaceKind kind) => switch (kind) {
    SurfaceKind.asphalt => AppPalette.indigo,
    SurfaceKind.cobbles => AppPalette.purple,
    SurfaceKind.compacted => AppPalette.tealLight,
    SurfaceKind.gravel => AppPalette.amber,
    SurfaceKind.natural => AppPalette.brown,
    SurfaceKind.unknown => AppPalette.grey,
  };

  static Color way(WayType way) => switch (way) {
    WayType.cycleway => AppPalette.blue,
    WayType.minorRoad => AppPalette.teal,
    WayType.road => AppPalette.orange,
    WayType.mainRoad => AppPalette.deepOrange,
    WayType.track => AppPalette.green,
    WayType.footway => AppPalette.lightBlue,
    WayType.path => AppPalette.brown,
    WayType.alpinePath => AppPalette.red,
    WayType.steps => AppPalette.pink,
    WayType.ferry => AppPalette.cyan,
    WayType.other => AppPalette.grey,
  };

  /// Farbe einer Kategorie ([SurfaceKind] oder [WayType]).
  static Color of(Object kind) => switch (kind) {
    final SurfaceKind surface => SurfaceColors.surface(surface),
    final WayType way => SurfaceColors.way(way),
    _ => AppPalette.grey,
  };

  /// Gehört das Wegstück zur Kategorie?
  static bool Function(SurfaceSegment segment)? test(Object? kind) => switch (kind) {
    final SurfaceKind surface => (segment) => segment.surface == surface,
    final WayType way => (segment) => segment.way == way,
    _ => null,
  };
}

/// Untergrund & Schwierigkeit einer Route, aufgebaut wie in gängigen Outdoor-Planern (z. B. komoot): oben die
/// Schwierigkeit mit Kondition und Technik, darunter Wegtypen und Untergrund als farbige Bänder mit Anteilen.
/// Antippen einer Kategorie hebt ihre Stücke auf der Karte hervor ([SurfaceHighlightLayer]). Die Schwierigkeit steht
/// sofort (aus Länge und Höhen), die Wegdaten kommen aus OpenStreetMap nach.
class RouteSurfaceCard extends ConsumerWidget {
  const RouteSurfaceCard({super.key, required this.route});

  final PlannedRoute route;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasSurface = ref.watch(mapServicesProvider).surface;
    final surface = ref.watch(routeSurfaceProvider(route));
    final difficulty = RouteDifficulty.of(discipline: route.discipline, points: route.points, surface: surface.value);
    final highlight = ref.watch(surfaceHighlightProvider(route.id));
    void select(Object kind) =>
        ref.read(surfaceHighlightProvider(route.id).notifier).state = highlight == kind ? null : kind;
    return LiquidCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: LiquidSpacing.m,
        children: [
          _DifficultyBlock(difficulty: difficulty, hasSurface: hasSurface),
          if (hasSurface)
            switch (surface) {
              AsyncData(:final value) when value.isEmpty => Text(
                tr('Für diese Route liegen keine Wegdaten vor.'),
                style: LiquidText.label(context),
              ),
              AsyncData(:final value) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: LiquidSpacing.m,
                children: [
                  Text(
                    tr('Antippen zeigt die Stücke auf der Karte.'),
                    style: AppText.footnote(context).copyWith(color: AppColors.muted(context)),
                  ),
                  _ShareBlock(
                    title: tr('Wegtypen'),
                    shares: [for (final share in value.ways) (share.kind, share.kind.label, share.meters)],
                    bands: [
                      for (final segment in value.segments)
                        (segment.lengthMeters / value.totalMeters, SurfaceColors.way(segment.way)),
                    ],
                    selected: highlight,
                    onSelect: select,
                  ),
                  _ShareBlock(
                    title: tr('Untergrund'),
                    shares: [for (final share in value.surfaces) (share.kind, share.kind.label, share.meters)],
                    bands: [
                      for (final segment in value.segments)
                        (segment.lengthMeters / value.totalMeters, SurfaceColors.surface(segment.surface)),
                    ],
                    selected: highlight,
                    onSelect: select,
                  ),
                ],
              ),
              AsyncError() => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 6,
                children: [
                  Text(
                    tr(
                      'Wegtypen und Untergrund sind gerade nicht abrufbar. Die Schwierigkeit oben gilt ohne Wegdaten.',
                    ),
                    style: LiquidText.label(context),
                  ),
                  TextButton.icon(
                    onPressed: () => ref.invalidate(routeSurfaceProvider(route)),
                    icon: const Icon(Icons.refresh),
                    label: Text(tr('Erneut versuchen')),
                  ),
                ],
              ),
              _ => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 6,
                children: [
                  const LinearProgressIndicator(),
                  Text(tr('Wegtypen und Untergrund werden geladen …'), style: LiquidText.label(context)),
                ],
              ),
            },
          if (hasSurface)
            Text(
              tr('Wegdaten: OpenStreetMap'),
              style: AppText.caption(context).copyWith(color: AppColors.muted(context)),
            ),
        ],
      ),
    );
  }
}

/// Schwierigkeit groß, darunter Kondition und Technik mit Kurzbeschreibung und die Gründe.
class _DifficultyBlock extends StatelessWidget {
  const _DifficultyBlock({required this.difficulty, required this.hasSurface});

  final RouteDifficulty difficulty;
  final bool hasSurface;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget row(IconData icon, String title, DifficultyLevel level, String text) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 10,
      children: [
        Icon(icon, size: 20, color: scheme.onSurfaceVariant),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('$title: ${level.label}', style: AppText.callout(context).copyWith(fontWeight: FontWeight.w600)),
              Text(text, style: AppText.footnote(context).copyWith(color: AppColors.muted(context))),
            ],
          ),
        ),
      ],
    );
    return Semantics(
      label: !hasSurface
          ? tr('Schwierigkeit {0}. Kondition {1}: {2}. {3}', [
              difficulty.level.label,
              difficulty.fitness.label,
              difficulty.fitnessText,
              difficulty.reasons.join('. '),
            ])
          : tr(
              'Schwierigkeit {0}. Kondition {1}: {2}. '
              'Technik {3}: {4}. {5}',
              [
                difficulty.level.label,
                difficulty.fitness.label,
                difficulty.fitnessText,
                difficulty.technique.label,
                difficulty.techniqueText,
                difficulty.reasons.join('. '),
              ],
            ),
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 10,
        children: [
          Row(
            spacing: 8,
            children: [
              Icon(Icons.terrain_outlined, color: scheme.primary),
              Expanded(
                child: Text(
                  hasSurface ? tr('Untergrund & Schwierigkeit') : tr('Schwierigkeit'),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            ],
          ),
          Text(difficulty.level.label, style: AppText.title(context).copyWith(fontWeight: FontWeight.w700)),
          row(Icons.favorite_outline, tr('Kondition'), difficulty.fitness, difficulty.fitnessText),
          if (hasSurface)
            row(
              Icons.hiking,
              L10n.pick(german: 'Technik', english: 'Technique'),
              difficulty.technique,
              difficulty.techniqueText,
            ),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [for (final reason in difficulty.reasons) AppChip(text: reason, color: scheme.secondary)],
          ),
        ],
      ),
    );
  }
}

/// Überschrift, Band in Streckenreihenfolge und antippbare Liste der Anteile (Farbe, Name, km, Prozent).
class _ShareBlock extends StatelessWidget {
  const _ShareBlock({
    required this.title,
    required this.shares,
    required this.bands,
    required this.selected,
    required this.onSelect,
  });

  final String title;
  final List<(Object kind, String label, double meters)> shares;
  final List<(double fraction, Color color)> bands;
  final Object? selected;
  final void Function(Object kind) onSelect;

  @override
  Widget build(BuildContext context) {
    final total = shares.fold(0.0, (sum, share) => sum + share.$3);
    String percent(double meters) => total <= 0 ? '' : GermanFormat.percent((meters / total * 100).round());
    String km(double meters) => Units.text('${GermanFormat.mark((meters / 1000).toStringAsFixed(1))} km');
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 4,
      children: [
        Text(title.toUpperCase(), style: LiquidText.sectionHeader(context)),
        Semantics(
          label: '$title: ${[for (final share in shares) '${share.$2} ${percent(share.$3)}'].join(', ')}',
          excludeSemantics: true,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(LiquidRadii.pill),
            child: SizedBox(
              height: 12,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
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
        for (final (kind, label, meters) in shares)
          Semantics(
            button: true,
            selected: kind == selected,
            label: tr('{0} {1}, {2}. Auf der Karte zeigen', [label, km(meters), percent(meters)]),
            excludeSemantics: true,
            child: InkWell(
              borderRadius: BorderRadius.circular(LiquidRadii.inner),
              onTap: () => onSelect(kind),
              child: Container(
                constraints: const BoxConstraints(minHeight: 44),
                padding: const EdgeInsets.symmetric(horizontal: 6),
                decoration: BoxDecoration(
                  color: kind == selected ? SurfaceColors.of(kind).withValues(alpha: 0.14) : null,
                  borderRadius: BorderRadius.circular(LiquidRadii.inner),
                ),
                child: Row(
                  spacing: 8,
                  children: [
                    Container(
                      width: 12,
                      height: 12,
                      decoration: BoxDecoration(color: SurfaceColors.of(kind), borderRadius: BorderRadius.circular(3)),
                    ),
                    Expanded(
                      child: Text(
                        label,
                        style: AppText.callout(context).copyWith(fontWeight: kind == selected ? FontWeight.w600 : null),
                      ),
                    ),
                    Text(km(meters), style: AppText.callout(context).copyWith(color: AppColors.muted(context))),
                    ConstrainedBox(
                      constraints: const BoxConstraints(minWidth: 44),
                      child: Text(percent(meters), textAlign: TextAlign.end, style: AppText.callout(context)),
                    ),
                    Icon(
                      kind == selected ? Icons.visibility : Icons.visibility_outlined,
                      size: 18,
                      color: kind == selected ? scheme.primary : scheme.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Hebt auf der Karte die Stücke der in [RouteSurfaceCard] angetippten Kategorie hervor.
class SurfaceHighlightLayer extends ConsumerWidget {
  const SurfaceHighlightLayer({super.key, required this.route});

  final PlannedRoute route;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final kind = ref.watch(surfaceHighlightProvider(route.id));
    final test = SurfaceColors.test(kind);
    if (kind == null || test == null) return const SizedBox.shrink();
    final surface = ref.watch(routeSurfaceProvider(route)).value;
    if (surface == null || surface.isEmpty) return const SizedBox.shrink();
    return PolylineLayer(
      polylines: [
        for (final line in surface.lines(route.points, test))
          Polyline(
            points: [for (final point in line) latLng(point)],
            color: SurfaceColors.of(kind),
            strokeWidth: 7,
            borderColor: AppPalette.onColor,
            borderStrokeWidth: 2,
          ),
      ],
    );
  }
}
