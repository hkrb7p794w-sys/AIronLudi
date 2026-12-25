import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';

import '../../ui/tokens.dart';
import '../routes/my_location.dart';
import '../routes/route_parts.dart';

/// Karte der Aufzeichnung: gegangener Weg (je Abschnitt zwischen Pausen eine Linie), Route und eigener Standort.
class RecordMap extends StatelessWidget {
  const RecordMap({
    super.key,
    required this.controller,
    this.track = const [],
    this.route,
    this.position,
    this.fitTrack = false,
  });

  final MapController controller;
  final List<List<GeoPoint>> track;
  final PlannedRoute? route;
  final GeoPoint? position;

  /// Auf den ganzen Weg ausrichten (Zusammenfassung).
  final bool fitTrack;

  @override
  Widget build(BuildContext context) {
    final route = this.route;
    final whole = fitTrack
        ? Geo.thin([for (final part in track) ...part], 200)
        : [if (route != null && position == null) ...Geo.thin(route.points, 200)];
    final center = position ?? route?.points.firstOrNull ?? track.expand((part) => part).lastOrNull;
    return Semantics(
      label: tr('Karte der Aufzeichnung'),
      child: FlutterMap(
        mapController: controller,
        options: MapOptions(
          initialCenter: center == null ? PlannerMap.fallbackCenter : latLng(center),
          initialZoom: center == null ? 5.5 : 16,
          initialCameraFit: whole.length > 1
              ? CameraFit.coordinates(
                  coordinates: [for (final point in whole) latLng(point)],
                  padding: const EdgeInsets.all(32),
                  maxZoom: 17,
                )
              : null,
          interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
        ),
        children: [
          const BaseTiles(),
          if (route != null) ...[
            PolylineLayer(
              polylines: [
                Polyline(
                  points: [for (final point in route.points) latLng(point)],
                  color: variantColor(route.variant).withValues(alpha: 0.7),
                  strokeWidth: 6,
                ),
              ],
            ),
            DirectionArrows(points: route.points, color: variantColor(route.variant)),
          ],
          PolylineLayer(
            polylines: [
              for (final part in track)
                if (part.length > 1)
                  Polyline(
                    points: [for (final point in part) latLng(point)],
                    color: AppPalette.deepOrange,
                    strokeWidth: 5,
                    borderColor: AppPalette.onColor.withValues(alpha: 0.85),
                    borderStrokeWidth: 1.5,
                  ),
            ],
          ),
          MyLocationLayer(point: position),
          osmAttribution(),
        ],
      ),
    );
  }
}
