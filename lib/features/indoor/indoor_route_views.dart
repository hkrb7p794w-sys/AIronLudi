import 'dart:math' as math;

import 'package:coach_core/coach_core.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../ui/liquid.dart';
import '../../ui/tokens.dart';
import '../routes/route_parts.dart';
import 'indoor_ride_controller.dart';

/// Kilometer mit einer Nachkommastelle („12,3 km“).
String routeKilometers(double meters) => '${GermanFormat.decimal(meters / 1000)} km';

/// Kurzbeschreibung einer Strecke: Länge, Höhenmeter, Runde.
String routeFacts({required double length, required double gain, required bool isLoop}) =>
    [routeKilometers(length), '${gain.round()} hm', if (isLoop) 'Runde'].join(' · ');

/// Karte der Strecke (OpenStreetMap bzw. Kacheln des Workers). Mit [position] folgt sie der Fahrt.
class IndoorRouteMap extends StatefulWidget {
  const IndoorRouteMap({super.key, required this.route, this.position, this.height = 220});

  final IndoorRoute route;
  final RoutePosition? position;
  final double height;

  @override
  State<IndoorRouteMap> createState() => _IndoorRouteMapState();
}

class _IndoorRouteMapState extends State<IndoorRouteMap> {
  final _controller = MapController();
  late List<LatLng> _line = _thinned(widget.route);

  static List<LatLng> _thinned(IndoorRoute route) => [
    for (final point in Geo.thin([for (final point in route.points) point.geo], 1500))
      LatLng(point.latitude, point.longitude),
  ];

  @override
  void didUpdateWidget(IndoorRouteMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.route, widget.route)) _line = _thinned(widget.route);
    final position = widget.position;
    if (position != null && position != oldWidget.position) {
      try {
        _controller.move(LatLng(position.latitude, position.longitude), _controller.camera.zoom);
      } on Object {
        // Karte noch nicht bereit; beim nächsten Wert erneut.
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final position = widget.position;
    final here = position == null ? null : LatLng(position.latitude, position.longitude);
    return Semantics(
      container: true,
      label: 'Karte der Strecke',
      child: ClipRRect(
        borderRadius: BorderRadius.circular(LiquidRadii.card),
        child: SizedBox(
          height: widget.height,
          child: FlutterMap(
            mapController: _controller,
            options: here == null
                ? MapOptions(
                    initialCameraFit: CameraFit.bounds(
                      bounds: LatLngBounds.fromPoints(_line),
                      padding: const EdgeInsets.all(24),
                    ),
                    interactionOptions: const InteractionOptions(
                      flags: InteractiveFlag.pinchZoom | InteractiveFlag.drag | InteractiveFlag.doubleTapZoom,
                    ),
                  )
                : MapOptions(
                    initialCenter: here,
                    initialZoom: 15,
                    interactionOptions: const InteractionOptions(flags: InteractiveFlag.pinchZoom),
                  ),
            children: [
              const BaseTiles(),
              PolylineLayer(
                polylines: [Polyline(points: _line, color: AppPalette.mapBlue, strokeWidth: 4)],
              ),
              MarkerLayer(
                markers: [
                  Marker(
                    point: _line.first,
                    child: const Icon(Icons.flag, color: AppPalette.mapGreen),
                  ),
                  if (here != null)
                    Marker(
                      point: here,
                      width: 22,
                      height: 22,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: AppPalette.mapOrange,
                          shape: BoxShape.circle,
                          border: Border.all(color: AppPalette.onColor, width: 3),
                          boxShadow: const [BoxShadow(color: AppPalette.mapShadowStrong, blurRadius: 4)],
                        ),
                      ),
                    ),
                ],
              ),
              osmAttribution(),
            ],
          ),
        ),
      ),
    );
  }
}

/// Höhenprofil der Strecke; mit [position] eine Linie an der aktuellen Stelle.
class IndoorElevationProfile extends StatelessWidget {
  const IndoorElevationProfile({super.key, required this.route, this.position, this.height = 120});

  final IndoorRoute route;
  final RoutePosition? position;
  final double height;

  @override
  Widget build(BuildContext context) {
    final secondary = AppColors.muted(context);
    if (!route.hasElevation) {
      return SizedBox(
        height: 48,
        child: Center(
          child: Text('Die Datei hat keine Höhen – die Strecke ist flach.', style: AppText.footnote(context)),
        ),
      );
    }
    final samples = route.profile();
    final low = samples.map((sample) => sample.elevation).reduce(math.min);
    final high = samples.map((sample) => sample.elevation).reduce(math.max);
    final padding = math.max(10.0, (high - low) * 0.15);
    final maxX = math.max(0.1, route.length / 1000);
    final here = position?.lapDistance;
    const color = AppPalette.mapBlue;
    return Semantics(
      container: true,
      label: [
        'Höhenprofil: von ${low.round()} bis ${high.round()} Meter, ${route.elevationGain.round()} Höhenmeter',
        if (here != null) 'du bist bei ${routeKilometers(here)}',
      ].join(', '),
      excludeSemantics: true,
      child: SizedBox(
        height: height,
        child: LineChart(
          LineChartData(
            minX: 0,
            maxX: maxX,
            minY: (low - padding).floorToDouble(),
            maxY: (high + padding).ceilToDouble(),
            clipData: const FlClipData.all(),
            lineTouchData: const LineTouchData(enabled: false),
            gridData: FlGridData(
              drawVerticalLine: false,
              horizontalInterval: math.max(5, ((high - low + 2 * padding) / 3).roundToDouble()),
              getDrawingHorizontalLine: (_) => FlLine(color: LiquidTheme.of(context).track, strokeWidth: 1),
            ),
            extraLinesData: ExtraLinesData(
              verticalLines: [
                if (here != null) VerticalLine(x: here / 1000, color: AppPalette.mapOrange, strokeWidth: 2),
              ],
            ),
            lineBarsData: [
              LineChartBarData(
                spots: [for (final sample in samples) FlSpot(sample.distance / 1000, sample.elevation)],
                color: color,
                barWidth: 2,
                dotData: const FlDotData(show: false),
                belowBarData: BarAreaData(
                  show: true,
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [color.withValues(alpha: 0.35), color.withValues(alpha: 0.02)],
                  ),
                ),
              ),
            ],
            titlesData: FlTitlesData(
              topTitles: const AxisTitles(),
              rightTitles: const AxisTitles(),
              leftTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 38,
                  getTitlesWidget: (value, meta) => SideTitleWidget(
                    meta: meta,
                    child: Text('${value.round()}', style: AppText.caption(context).copyWith(color: secondary)),
                  ),
                ),
              ),
              bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 22,
                  interval: math.max(0.5, (maxX / 4).ceilToDouble()),
                  getTitlesWidget: (value, meta) => SideTitleWidget(
                    meta: meta,
                    child: Text('${value.round()} km', style: AppText.caption(context).copyWith(color: secondary)),
                  ),
                ),
              ),
            ),
            borderData: FlBorderData(show: false),
          ),
        ),
      ),
    );
  }
}

/// Wind an der aktuellen Stelle („Gegenwind 12 km/h“); `null` ohne Wind.
String? windLabel(RideWind wind, double headwind) {
  if (wind.isCalm) return null;
  final kmh = (headwind.abs() * 3.6).round();
  if (kmh < 2) return 'Seitenwind';
  return '${headwind > 0 ? 'Gegenwind' : 'Rückenwind'} $kmh km/h';
}

/// Während der Fahrt auf einer Strecke: Steigung, Rest, Wind, Höhenprofil und Karte.
class IndoorRouteRideCard extends StatelessWidget {
  const IndoorRouteRideCard({super.key, required this.ride, required this.route});

  final IndoorRideController ride;
  final IndoorRoute route;

  @override
  Widget build(BuildContext context) {
    final position = route.at(ride.distanceMeters);
    final grade = ride.gradePercent;
    final rest = route.isLoop
        ? 'Runde ${position.lap} · ${routeKilometers(position.lapDistance)} von ${routeKilometers(route.length)}'
        : 'Noch ${routeKilometers(math.max(0, route.length - position.lapDistance))}';
    final conditions = [
      rest,
      ?windLabel(ride.wind, ride.headwind),
      if (ride.gradeFeel != GradeFeel.standard) 'Steigungsgefühl ${ride.gradeFeel} %',
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.only(bottom: LiquidSpacing.m),
      child: LiquidCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              container: true,
              label: 'Steigung ${GermanFormat.decimal(grade)} Prozent. $conditions',
              excludeSemantics: true,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: LiquidMetric(
                      value: '${grade > 0 ? '+' : ''}${GermanFormat.decimal(grade)}',
                      unit: '%',
                      label: 'Steigung',
                    ),
                  ),
                  Expanded(
                    child: LiquidMetric(value: '${position.gain.round()}', unit: 'hm', label: 'Bergauf'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: LiquidSpacing.xs),
            Text(conditions, style: AppText.footnote(context).copyWith(color: AppColors.muted(context))),
            const SizedBox(height: LiquidSpacing.s),
            IndoorElevationProfile(route: route, position: position, height: 100),
            const SizedBox(height: LiquidSpacing.s),
            IndoorRouteMap(route: route, position: position, height: 180),
          ],
        ),
      ),
    );
  }
}
