import 'dart:async';
import 'dart:math' as math;

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/edition.dart';
import '../../data/storage.dart';
import '../../services/routing/exploration_import.dart';
import '../../services/routing/routing_providers.dart';
import '../../ui/components.dart';
import '../../ui/liquid.dart';
import '../../ui/tokens.dart';
import 'my_location.dart';
import 'route_parts.dart';

/// Persönliche Karte: Heatmap der besuchten Kacheln, eroberte Kacheln und Gebiete aus geschlossenen Runden.
class ExplorationScreen extends ConsumerStatefulWidget {
  const ExplorationScreen({super.key});

  @override
  ConsumerState<ExplorationScreen> createState() => _ExplorationScreenState();
}

class _ExplorationScreenState extends ConsumerState<ExplorationScreen> {
  final _map = MapController();
  bool _importing = false;
  bool _fitted = false;
  GeoPoint? _myLocation;

  /// Höchstzahl gezeichneter Kacheln (Leistung auf älteren Geräten).
  static const maxDrawnTiles = 6000;

  @override
  void initState() {
    super.initState();
    // Beim Öffnen neue, schon geladene Aktivitäten still übernehmen.
    unawaited(_import(silent: true));
  }

  /// Fortschritt beim Laden fehlender Dateien („3 von 12“), sonst `null`.
  String? _progress;

  /// [download]: fehlende Dateien der letzten Wochen von Garmin laden; sonst nur schon geladene übernehmen.
  Future<void> _import({bool silent = false, bool download = false}) async {
    if (_importing) return;
    setState(() => _importing = true);
    try {
      final activities = await ref.read(activityRepositoryProvider).all();
      final importer = ref.read(explorationImportProvider);
      final result = download
          ? await importer.importRecent(
              activities,
              today: CalendarDay.today(),
              onProgress: (done, total) {
                if (mounted) setState(() => _progress = tr('{0} von {1}', [done, total]));
              },
              isCancelled: () => !mounted,
            )
          : await importer.importCached(activities);
      if (!mounted || silent && result.tracks == 0) return;
      final gained = result.tracks == 0
          ? tr('Keine neuen Strecken.')
          : tr(
              '{0} Strecken übernommen: {1} neue Kacheln'
              '{2}.',
              [
                result.tracks,
                result.newTiles,
                result.territories > 0 ? tr(', {0} neue Gebiete', [result.territories]) : '',
              ],
            );
      final rest = result.remaining > 0 ? tr(' {0} fehlen noch – später noch einmal laden.', [result.remaining]) : '';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$gained$rest')));
    } finally {
      if (mounted) {
        setState(() {
          _importing = false;
          _progress = null;
        });
      }
    }
  }

  Future<void> _reset() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Karte zurücksetzen?')),
        content: Text(tr('Alle Kacheln und Gebiete dieses Benutzers werden gelöscht. Aktivitäten bleiben erhalten.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(tr('Abbrechen'))),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(tr('Zurücksetzen'))),
        ],
      ),
    );
    if (confirmed == true) await ref.read(routeStoreProvider).resetExploration();
  }

  @override
  Widget build(BuildContext context) {
    final store = ref.watch(routeStoreProvider);
    final state = store.exploration;
    final visits = state.visits.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final drawn = visits.take(maxDrawnTiles).toList();
    final maxCount = drawn.isEmpty ? 1 : drawn.first.value;
    final heat = Theme.of(context).colorScheme.primary;
    const captured = AppPalette.mapGreen;
    final points = [
      for (final territory in state.territories) ...territory.polygon,
      if (state.territories.isEmpty)
        for (final entry in drawn.take(400)) ExplorationTile.fromKey(entry.key).center,
    ];
    if (!_fitted && points.isNotEmpty) {
      _fitted = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => PlannerMap.fit(_map, points));
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Meine Karte')),
        actions: [
          IconButton(
            tooltip: tr('Aktivitäten der letzten {0} Wochen laden', [ExplorationImport.recentWeeks]),
            onPressed: _importing ? null : () => unawaited(_import(download: true)),
            icon: _importing
                ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.5))
                : const Icon(Icons.sync),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(LiquidSpacing.page, 8, LiquidSpacing.page, 32),
        children: [
          if (store.hasForeignExploration)
            Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: LiquidCard(
                tint: AppColors.of(context).caution,
                child: Text(tr('Die Karte in diesem Speicher gehört einem anderen Benutzer und wird nicht angezeigt.')),
              ),
            ),
          SizedBox(
            height: 380,
            child: ClipRRect(
              borderRadius: LiquidRadii.cardAll,
              child: Semantics(
                label: tr('Karte der erkundeten Kacheln und eroberten Gebiete'),
                child: FlutterMap(
                  mapController: _map,
                  options: MapOptions(
                    initialCenter: points.isEmpty ? PlannerMap.fallbackCenter : latLng(points.first),
                    initialZoom: points.isEmpty ? 5.5 : 12,
                    interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
                  ),
                  children: [
                    const BaseTiles(),
                    PolygonLayer(
                      polygons: [
                        for (final entry in drawn)
                          Polygon(
                            points: [for (final corner in ExplorationTile.fromKey(entry.key).corners) latLng(corner)],
                            color: (state.captured.contains(entry.key) ? captured : heat).withValues(
                              alpha: 0.18 + 0.42 * math.min(1, entry.value / math.max(1, math.min(maxCount, 8))),
                            ),
                          ),
                        for (final key in state.captured)
                          if (!state.visits.containsKey(key))
                            Polygon(
                              points: [for (final corner in ExplorationTile.fromKey(key).corners) latLng(corner)],
                              color: captured.withValues(alpha: 0.28),
                            ),
                        for (final territory in state.territories)
                          Polygon(
                            points: [for (final point in territory.polygon) latLng(point)],
                            color: Colors.transparent,
                            borderColor: captured,
                            borderStrokeWidth: 2,
                          ),
                      ],
                    ),
                    MyLocationLayer(point: _myLocation),
                    Positioned(
                      left: 8,
                      right: 8,
                      bottom: 8,
                      child: MapControls(
                        street: false,
                        buttons: [LocateMeButton(map: _map, onLocated: (point) => setState(() => _myLocation = point))],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: LiquidSpacing.l),
          LiquidCard(
            child: Wrap(
              spacing: LiquidSpacing.xl,
              runSpacing: LiquidSpacing.m,
              children: [
                LiquidMetric(value: '${state.tileCount}', label: tr('Kacheln erkundet')),
                LiquidMetric(
                  value: GermanFormat.decimal(state.capturedSquareKilometers),
                  unit: 'km²',
                  label: tr('erobert'),
                ),
                LiquidMetric(value: '${state.territories.length}', label: tr('Gebiete')),
                LiquidMetric(value: '${state.largestCluster}', label: tr('größter Cluster')),
              ],
            ),
          ),
          if (state.territories.isNotEmpty)
            FormSection(
              header: tr('Gebiete'),
              children: [
                for (final territory in state.territories.reversed.take(30))
                  ListTile(
                    leading: const Icon(Icons.flag_circle, color: captured),
                    title: Text(territory.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text(
                      tr('{0} · {1} km²', [
                        GermanFormat.date(territory.day),
                        GermanFormat.decimal(territory.areaSquareMeters / 1e6),
                      ]),
                    ),
                    onTap: () => PlannerMap.fit(_map, territory.polygon),
                  ),
              ],
            ),
          if (ref.watch(editionProvider).hasGarminAccess)
            FormSection(
              footer: tr(
                'Neue Aktivitäten kommen nach jedem Abruf von selbst dazu. Ältere der letzten '
                '{0} Wochen lädt die App auf Wunsch von Garmin – höchstens '
                '{1} je Durchgang, mit Pausen.',
                [ExplorationImport.recentWeeks, ExplorationImport.maxDownloads],
              ),
              children: [
                ListTile(
                  leading: _importing
                      ? const SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 2.5))
                      : const Icon(Icons.cloud_download_outlined),
                  title: Text(tr('Letzte {0} Wochen laden', [ExplorationImport.recentWeeks])),
                  subtitle: _progress == null ? null : Text(tr('Strecke {0} …', [_progress])),
                  enabled: !_importing,
                  onTap: () => unawaited(_import(download: true)),
                ),
              ],
            ),
          FormSection(
            footer: tr(
              'Eine Kachel entspricht einer OSM-Kachel der Zoomstufe {0} (etwa 190 × 190 m). Eine '
              'Runde gilt als geschlossen, wenn Start und Ziel höchstens {1} m '
              'auseinander liegen und sie mindestens 2 ha umschließt. Gezählt werden Läufe, Radfahrten, Wanderungen '
              'und Spaziergänge mit GPS.',
              [ExplorationTile.zoom, ExplorationRules.closeDistance.round()],
            ),
            children: [
              ListTile(
                leading: const Icon(Icons.delete_outline),
                title: Text(tr('Karte zurücksetzen')),
                onTap: () => unawaited(_reset()),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
