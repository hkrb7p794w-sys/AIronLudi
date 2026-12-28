import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/storage.dart';
import '../../services/routing/routing_providers.dart';
import '../../ui/components.dart';
import '../../ui/liquid.dart';
import '../../ui/tokens.dart';
import '../indoor/indoor_routes_screen.dart';
import 'address_field.dart';
import 'exploration_screen.dart';
import 'route_detail_screen.dart';
import 'route_draw_screen.dart';
import 'route_gpx_import.dart';
import 'route_parts.dart';
import 'route_planner_controller.dart';
import 'route_planner_screen.dart';

/// Routen: neue Route planen, offene Routen, Archiv der abgeschlossenen und – optional – Gebiete & Erkundung.
class RoutesScreen extends ConsumerStatefulWidget {
  const RoutesScreen({super.key, this.pickFile = pickRouteFile});

  /// Dateiauswahl für „GPX-Datei laden“ (in Tests ersetzt).
  final Future<PickedRouteFile?> Function() pickFile;

  @override
  ConsumerState<RoutesScreen> createState() => _RoutesScreenState();
}

class _RoutesScreenState extends ConsumerState<RoutesScreen> {
  @override
  void initState() {
    super.initState();
    // Gelaufene bzw. gefahrene Routen ins Archiv übernehmen (Aktivität am geplanten Tag).
    unawaited(_completeFromActivities());
  }

  Future<void> _completeFromActivities() async {
    try {
      final activities = await ref.read(activityRepositoryProvider).all();
      if (!mounted) return;
      final count = await ref.read(routeStoreProvider).completeFromActivities(activities);
      if (count > 0 && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              count == 1
                  ? tr('Eine Route ist erledigt – im Archiv.')
                  : tr('{0} Routen sind erledigt – im Archiv.', [count]),
            ),
          ),
        );
      }
    } on Object {
      // Ohne Aktivitäten bleibt alles offen.
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = ref.watch(routeStoreProvider);
    final routes = store.openRoutes;
    final archive = store.archive;
    final exploration = store.exploration;
    final enabled = store.settings.explorationEnabled;
    final maps = ref.watch(mapServicesProvider);
    final templates = maps.route ? store.templates : const <RouteTemplate>[];
    void open(Widget screen) => unawaited(Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen)));
    return Scaffold(
      appBar: AppBar(title: Text(tr('Routen'))),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(LiquidSpacing.page, 8, LiquidSpacing.page, 0),
            child: LiquidCard(
              onTap: () => open(maps.route ? const RoutePlannerScreen() : const RouteDrawScreen()),
              semanticLabel: maps.route ? tr('Neue Route planen') : tr('Route zeichnen'),
              child: Row(
                spacing: 14,
                children: [
                  const SportIcon(
                    symbol: 'point.topleft.down.to.point.bottomright.curvepath',
                    color: AppPalette.teal,
                    size: 44,
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          maps.route ? tr('Neue Route planen') : tr('Route zeichnen'),
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        Text(
                          maps.route
                              ? tr(
                                  'Laufen, Rennrad, Gravel oder Spazieren – Rundweg, Runden, hin & zurück oder zum Ziel',
                                )
                              : tr('Punkte antippen oder mit dem Finger über die Karte fahren'),
                          style: LiquidText.label(context),
                        ),
                      ],
                    ),
                  ),
                  const DisclosureChevron(),
                ],
              ),
            ),
          ),
          FormSection(children: [RouteGpxImportTile(pickFile: widget.pickFile)]),
          if (store.hasForeignRoutes)
            FormSection(
              footer: tr(
                'Die gespeicherten Routen in diesem Speicher gehören einem anderen Benutzer und werden hier nicht '
                'angezeigt.',
              ),
              children: [],
            ),
          if (routes.isNotEmpty || (archive.isEmpty && templates.isEmpty && store.favorites.isEmpty))
            FormSection(
              header: tr('Geplant und gespeichert'),
              footer: routes.isNotEmpty
                  ? null
                  : maps.route
                  ? tr(
                      'Gespeicherte Routen erscheinen hier. Im Planer merkst du dir mit dem Stern Orte wie Zuhause und mit dem '
                      'Lesezeichen ganze Vorlagen.',
                    )
                  : tr('Gespeicherte Routen erscheinen hier. Lade eine GPX-Datei oder zeichne eine Route.'),
              children: [
                for (final route in routes)
                  ListTile(
                    leading: SportIcon(symbol: route.discipline.symbol, color: variantColor(route.variant), size: 32),
                    title: Text(route.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text(
                      [
                        RouteFormat.distance(route.stats.distanceMeters),
                        if (route.stats.hasElevation) '↑ ${RouteFormat.elevation(route.stats.ascentMeters)}',
                        ?plannedLabel(route),
                      ].join(' · '),
                    ),
                    trailing: const DisclosureChevron(),
                    onTap: () => open(RouteDetailScreen(routeID: route.id)),
                  ),
              ],
            ),
          if (maps.height) const _HeightRefreshSection(),
          if (archive.isNotEmpty)
            FormSection(
              header: tr('Archiv'),
              children: [
                for (final route in archive.take(5)) ArchivedRouteTile(route: route),
                if (archive.length > 5)
                  ListTile(
                    leading: const Icon(Icons.inventory_2_outlined),
                    title: Text(tr('Alle {0} anzeigen', [archive.length])),
                    trailing: const DisclosureChevron(),
                    onTap: () => open(const RouteArchiveScreen()),
                  ),
              ],
            ),
          if (templates.isNotEmpty)
            FormSection(
              header: tr('Vorlagen'),
              footer: tr('Antippen plant die Vorlage sofort.'),
              children: [
                for (final template in templates)
                  ListTile(
                    leading: SportIcon(symbol: template.discipline.symbol, color: AppPalette.teal, size: 32),
                    title: Text(template.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text(
                      [template.summary, ?template.startLabel].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: PopupMenuButton<String>(
                      tooltip: tr('Vorlage bearbeiten'),
                      onSelected: (_) => unawaited(store.deleteTemplate(template.id)),
                      itemBuilder: (_) => [PopupMenuItem(value: 'delete', child: Text(tr('Löschen')))],
                    ),
                    onTap: () {
                      final planner = ref.read(routePlannerControllerProvider)..applyTemplate(template);
                      open(const RoutePlannerScreen());
                      unawaited(planner.plan());
                    },
                  ),
              ],
            ),
          if (store.favorites.isNotEmpty)
            FormSection(
              header: tr('Favorisierte Orte'),
              footer: maps.route ? tr('Favoriten erscheinen beim Antippen der Adresszeile für Start und Ziel.') : null,
              children: [
                for (final favorite in store.favorites)
                  ListTile(
                    leading: const Icon(Icons.star_rounded, color: AppPalette.amber),
                    title: Text(favorite.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text(
                      favorite.address ??
                          '${favorite.point.latitude.toStringAsFixed(5)}, ${favorite.point.longitude.toStringAsFixed(5)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: PopupMenuButton<String>(
                      tooltip: tr('Favorit bearbeiten'),
                      onSelected: (action) async {
                        if (action == 'delete') {
                          await store.deleteFavorite(favorite.id);
                          return;
                        }
                        final name = await askFavoriteName(context, initial: favorite.name);
                        if (name != null) await store.renameFavorite(favorite.id, name);
                      },
                      itemBuilder: (_) => [
                        PopupMenuItem(value: 'rename', child: Text(tr('Umbenennen'))),
                        PopupMenuItem(value: 'delete', child: Text(tr('Löschen'))),
                      ],
                    ),
                  ),
              ],
            ),
          FormSection(
            header: tr('Gebiete & Erkundung'),
            footer: tr(
              'Optional: Geschlossene Runden erobern die umschlossene Fläche, alle Strecken füllen deine '
              'Erkundungskarte. Die Daten bleiben bei deinem Benutzer.',
            ),
            children: [
              SwitchListTile.adaptive(
                secondary: const Icon(Icons.flag_circle_outlined),
                title: Text(tr('Gebiete anzeigen')),
                value: enabled,
                onChanged: (value) =>
                    unawaited(store.updateSettings((settings) => settings.explorationEnabled = value)),
              ),
              if (enabled)
                ListTile(
                  leading: const Icon(Icons.map_outlined),
                  title: Text(tr('Meine Karte')),
                  subtitle: Text(
                    tr(
                      '{0} Kacheln · {1} Gebiete · '
                      '{2} km²',
                      [
                        exploration.tileCount,
                        exploration.territories.length,
                        GermanFormat.decimal(exploration.capturedSquareKilometers),
                      ],
                    ),
                  ),
                  trailing: const DisclosureChevron(),
                  onTap: () => open(const ExplorationScreen()),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Unter „Heute“: Routen, die für heute in eine Einheit übernommen wurden.
class PlannedRoutesTodaySection extends ConsumerWidget {
  const PlannedRoutesTodaySection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final routes = ref.watch(routeStoreProvider).plannedOn(CalendarDay.today());
    if (routes.isEmpty) return const SizedBox.shrink();
    return FormSection(
      header: tr('Route für heute'),
      children: [
        for (final route in routes)
          ListTile(
            leading: SportIcon(symbol: route.discipline.symbol, color: variantColor(route.variant), size: 32),
            title: Text(route.slotTitle ?? route.name, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(
              [
                RouteFormat.distance(route.stats.distanceMeters),
                if (route.stats.hasElevation) '↑ ${RouteFormat.elevation(route.stats.ascentMeters)}',
                tr('ca. {0}', [RouteFormat.duration(route.duration)]),
              ].join(' · '),
            ),
            trailing: const DisclosureChevron(),
            onTap: () => unawaited(
              Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => RouteDetailScreen(routeID: route.id))),
            ),
          ),
      ],
    );
  }
}

/// Eintrag im Archiv: Name, Distanz, wann abgeschlossen.
class ArchivedRouteTile extends StatelessWidget {
  const ArchivedRouteTile({super.key, required this.route});

  final PlannedRoute route;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: Stack(
      clipBehavior: Clip.none,
      children: [
        SportIcon(symbol: route.discipline.symbol, color: variantColor(route.variant), size: 32),
        Positioned(right: -4, bottom: -4, child: Icon(Icons.check_circle, size: 16, color: AppColors.of(context).good)),
      ],
    ),
    title: Text(route.name, maxLines: 1, overflow: TextOverflow.ellipsis),
    subtitle: Text(
      [
        RouteFormat.distance(route.stats.distanceMeters),
        tr('erledigt am {0}', [GermanFormat.date(CalendarDay.fromDate(route.completedAt!.toLocal()))]),
      ].join(' · '),
    ),
    trailing: const DisclosureChevron(),
    onTap: () => unawaited(
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => RouteDetailScreen(routeID: route.id))),
    ),
  );
}

/// Alle abgeschlossenen Routen.
class RouteArchiveScreen extends ConsumerWidget {
  const RouteArchiveScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final archive = ref.watch(routeStoreProvider).archive;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Archiv'))),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          FormSection(
            footer: tr('{0} abgeschlossene Routen', [archive.length]),
            children: [for (final route in archive) ArchivedRouteTile(route: route)],
          ),
        ],
      ),
    );
  }
}

/// Höhenmeter der bis zum 22.12.2026 gespeicherten Routen neu berechnen; verschwindet, wenn nichts mehr zu tun ist.
class _HeightRefreshSection extends ConsumerWidget {
  const _HeightRefreshSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(routeStoreProvider);
    final refresh = ref.watch(routeHeightRefreshProvider);
    final count = refresh.pending.length;
    if (count == 0 && !refresh.isRunning && refresh.message == null) return const SizedBox.shrink();
    return FormSection(
      footer: tr(
        'Bei früher gespeicherten Routen fehlen oft Hügel auf geraden Straßen. Die App fragt die Höhen neu ab; der '
        'Verlauf der Route bleibt gleich. An die Uhr oder zu Garmin gesendete Routen danach neu senden.',
      ),
      children: [
        ListTile(
          key: const ValueKey('routen:hoehen'),
          leading: const Icon(Icons.terrain),
          title: Text(tr('Höhenmeter neu berechnen')),
          subtitle: Text(
            refresh.isRunning
                ? tr('{0} von {1} fertig', [refresh.done, refresh.total])
                : refresh.message ?? (count == 1 ? tr('Für 1 Route') : tr('Für {0} Routen', [count])),
          ),
          trailing: refresh.isRunning
              ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
              : null,
          enabled: !refresh.isRunning && count > 0,
          onTap: () => unawaited(refresh.run()),
        ),
      ],
    );
  }
}
