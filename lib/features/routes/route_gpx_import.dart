import 'dart:typed_data';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../services/providers.dart';
import '../../services/routing/route_height_refresh.dart';
import '../../services/routing/routing_providers.dart';
import '../../services/trainer/indoor_route_store.dart';
import '../../ui/components.dart';
import '../endurance/endurance_controller.dart';
import '../indoor/indoor_route_import.dart';
import '../indoor/indoor_routes_screen.dart';
import 'route_detail_screen.dart';
import 'route_parts.dart';

/// „GPX-Datei laden“ unter Routen: Datei wählen, Sportart wählen, speichern und öffnen. Fehlen Höhen, kommen sie aus
/// dem Geländemodell; ohne Netz wird die Route ohne Höhen gespeichert.
class RouteGpxImportTile extends ConsumerStatefulWidget {
  const RouteGpxImportTile({super.key, this.pickFile = pickRouteFile});

  final Future<PickedRouteFile?> Function() pickFile;

  @override
  ConsumerState<RouteGpxImportTile> createState() => _RouteGpxImportTileState();
}

class _RouteGpxImportTileState extends ConsumerState<RouteGpxImportTile> {
  bool _busy = false;
  String? _error;
  bool _heightsMissing = false;

  Future<void> _import() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final file = await widget.pickFile();
      if (file == null || !mounted) return;
      final track = await _parse(file.bytes);
      if (!mounted) return;
      final discipline = await _askDiscipline();
      if (discipline == null || !mounted) return;
      final route = await _build(track, discipline, track.name ?? IndoorRouteStore.titleFromFileName(file.name));
      await ref.read(routeStoreProvider).save(route);
      if (!mounted) return;
      if (!route.stats.hasElevation) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              _heightsMissing
                  ? tr('Gespeichert, aber ohne Höhenmeter: Die Datei enthält keine Höhen.')
                  : tr('Gespeichert, aber ohne Höhenmeter: Der Höhendienst war nicht erreichbar.'),
            ),
          ),
        );
      }
      setState(() => _busy = false);
      await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => RouteDetailScreen(routeID: route.id)));
    } on Object catch (error) {
      if (mounted) setState(() => _error = routeImportError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // Eigene Funktionen: Der Isolate bekommt nur die Daten, nicht den Zustand des Widgets.
  static Future<GpxTrack> _parse(Uint8List bytes) =>
      L10n.isolate(() => GpxReader.parse(IndoorRouteStore.gpxText(bytes)));

  static Future<List<GeoPoint>> _storable(List<GeoPoint> points) => L10n.isolate(() => PlannedRoute.storable(points));

  Future<PlannedRoute> _build(GpxTrack track, RouteDiscipline discipline, String name) async {
    var points = track.points;
    if (RouteTerrain.needsTerrain(points)) {
      final released = await ref.read(confirmedMapServicesProvider)();
      _heightsMissing = released != null && !released.height;
      try {
        if (!_heightsMissing) {
          points = await RouteHeightRefresh.refine(points, ref.read(routingBackendProvider).elevations);
        }
      } on Object {
        // Ohne Höhen weiter: Distanz und Verlauf stimmen trotzdem.
      }
    }
    final stored = await _storable(points);
    return PlannedRoute(
      id: const Uuid().v4(),
      username: ref.read(routeStoreProvider).username,
      name: name,
      request: RouteRequest(
        discipline: discipline,
        shape: RouteShape.drawn,
        start: stored.first,
        distanceMeters: Geo.length(points),
      ),
      variant: RouteVariant.balanced,
      points: stored,
      engine: '',
      createdAt: DateTime.now(),
      runThresholdPace: EnduranceController.thresholdsFor(
        ref.read(enduranceControllerProvider).plan,
        ref.read(coachSettingsProvider),
      ).runThresholdPace,
      heightsRefined: true,
    );
  }

  Future<RouteDiscipline?> _askDiscipline() => showModalBottomSheet<RouteDiscipline>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(tr('Wofür ist die Route?'), style: Theme.of(context).textTheme.titleLarge),
            ),
            for (final discipline in RouteDiscipline.values)
              ListTile(
                key: ValueKey('routen:gpx-${discipline.rawValue}'),
                leading: SportIcon(symbol: discipline.symbol, color: variantColor(RouteVariant.balanced), size: 32),
                title: Text(discipline.label),
                onTap: () => Navigator.of(context).pop(discipline),
              ),
          ],
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => ListTile(
    key: const ValueKey('routen:gpx'),
    leading: const Icon(Icons.file_open_outlined),
    title: Text(tr('GPX-Datei laden')),
    subtitle: Text(
      _error ??
          AppTerms.pick(
            tr('Strecke von Komoot, Strava oder einem Veranstalter übernehmen'),
            tr('Strecke aus einer anderen App oder von einem Veranstalter übernehmen'),
          ),
    ),
    trailing: _busy ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2)) : null,
    enabled: !_busy,
    onTap: _import,
  );
}
