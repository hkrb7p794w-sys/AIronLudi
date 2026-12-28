import 'dart:math' as math;

import 'package:coach_core/coach_core.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../ui/chart_axes.dart';
import '../../ui/liquid.dart';
import '../../ui/tokens.dart';
import '../routes/route_parts.dart';
import 'indoor_map_3d.dart';
import 'indoor_map_fullscreen.dart';
import 'indoor_record_views.dart';
import 'indoor_ride_controller.dart';

/// Andere Person im Squad auf Karte und Profil: Anfangsbuchstabe, Farbe, gefahrene Meter.
typedef RouteFriend = ({String name, String initial, double meters, Color color});

/// Kilometer mit einer Nachkommastelle („12,3 km“).
String routeKilometers(double meters) => Units.text('${GermanFormat.decimal(meters / 1000)} km');

/// Kurzbeschreibung einer Strecke: Länge, Höhenmeter, Runde.
/// Mit [time] auch die geschätzte Fahrzeit ([routeTimeProvider]).
String routeFacts({required double length, required double gain, required bool isLoop, String? time}) =>
    [routeKilometers(length), Units.text('${gain.round()} hm'), ?time, if (isLoop) tr('Runde')].join(' · ');

/// Karte der Strecke (OpenStreetMap bzw. Kacheln des Workers). Ohne [distance] zeigt sie die ganze Strecke nach Norden
/// ausgerichtet. Mit [distance] (Meter seit dem Start) ist sie eine Navigationsansicht wie in Karten-Apps
/// (Entscheidung vom 13.12.2026): Fahrtrichtung oben, der Fahrer als Pfeil im unteren Drittel, und jede neue Stelle
/// gleitet sie in einer Sekunde an – so lange wie der Takt der Fahrt.
class IndoorRouteMap extends StatefulWidget {
  const IndoorRouteMap({
    super.key,
    required this.route,
    this.distance,
    this.ghost,
    this.friends = const [],
    this.height = 220,
    this.radius = LiquidRadii.card,
    this.attribution = true,
    this.covered = EdgeInsets.zero,
  });

  final IndoorRoute route;
  final double? distance;
  final bool attribution;
  final EdgeInsets covered;

  /// Freunde im Squad.
  final List<RouteFriend> friends;

  /// Wo der Ghost (Bestzeit) gerade ist (Meter ab Start); `null` ohne.
  final double? ghost;
  final double height;

  /// Eckenradius (im Vollbild ohne Rundung).
  final double radius;

  /// Zoomstufe beim Fahren (etwa 500 m Straße im Bild).
  static const rideZoom = 16.0;

  static const riderBelowCenter = 0.22;

  @override
  State<IndoorRouteMap> createState() => _IndoorRouteMapState();
}

typedef _LinePoint = ({LatLng point, double distance});

class _IndoorRouteMapState extends State<IndoorRouteMap> with SingleTickerProviderStateMixin {
  final _controller = MapController();
  late List<_LinePoint> _line = _thinned(widget.route);
  late final AnimationController _motion = AnimationController(vsync: this, duration: const Duration(milliseconds: 950))
    ..addListener(_animate);
  RideCameraPosition? _from;
  RideCameraPosition? _shown;
  RideCameraPosition? _target;
  bool _mapReady = false;

  static List<_LinePoint> _thinned(IndoorRoute route) {
    final points = route.points;
    const max = 1500;
    final step = points.length <= max ? 1.0 : (points.length - 1) / (max - 1);
    final count = points.length <= max ? points.length : max;
    return [
      for (var index = 0; index < count; index++)
        if (points[(index * step).round()] case final point)
          (point: LatLng(point.latitude, point.longitude), distance: point.distance),
    ];
  }

  @override
  void initState() {
    super.initState();
    if (widget.distance case final distance?) _shown = _target = RideCamera.at(widget.route, distance);
  }

  @override
  void didUpdateWidget(IndoorRouteMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.route, widget.route)) _line = _thinned(widget.route);
    if (widget.covered != oldWidget.covered || widget.height != oldWidget.height) _place();
    final distance = widget.distance;
    if (distance == null || distance == oldWidget.distance) return;
    final target = RideCamera.at(widget.route, distance);
    if (_shown == null) {
      _shown = _target = target;
      _place();
      return;
    }
    _from = _shown;
    _target = target;
    _motion.forward(from: 0);
  }

  @override
  void dispose() {
    _motion.dispose();
    _controller.dispose();
    super.dispose();
  }

  double get _riderOffset {
    final free = widget.height - widget.covered.vertical;
    return widget.covered.top + free * (0.5 + IndoorRouteMap.riderBelowCenter) - widget.height / 2;
  }

  void _animate() {
    final from = _from;
    final to = _target;
    if (from == null || to == null) return;
    final t = _motion.value;
    double mix(double a, double b) => a + (b - a) * t;
    setState(() {
      _shown = (
        latitude: mix(from.latitude, to.latitude),
        longitude: mix(from.longitude, to.longitude),
        bearing: RideCamera.turn(from.bearing, to.bearing, t),
        lapDistance: to.lapDistance,
      );
    });
    _place();
  }

  /// Karte in Fahrtrichtung drehen und so verschieben, dass der Fahrer unter der Mitte steht.
  void _place() {
    final shown = _shown;
    if (shown == null || !_mapReady) return;
    try {
      _controller
        ..rotate(-shown.bearing)
        ..move(LatLng(shown.latitude, shown.longitude), _controller.camera.zoom, offset: Offset(0, _riderOffset));
    } on Object {
      // Karte noch nicht bereit; beim nächsten Wert erneut.
    }
  }

  @override
  Widget build(BuildContext context) {
    final shown = _shown;
    final here = shown == null ? null : LatLng(shown.latitude, shown.longitude);
    final ghost = switch (widget.ghost) {
      final meters? => widget.route.at(meters),
      null => null,
    };
    final lap = _target?.lapDistance;
    final done = lap == null
        ? const <LatLng>[]
        : [
            for (final point in _line)
              if (point.distance <= lap) point.point,
            ?here,
          ];
    final ahead = lap == null
        ? [for (final point in _line) point.point]
        : [
            ?here,
            for (final point in _line)
              if (point.distance > lap) point.point,
          ];
    return Semantics(
      container: true,
      label: here == null ? tr('Karte der Strecke') : tr('Karte der Strecke in Fahrtrichtung'),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(widget.radius),
        child: SizedBox(
          height: widget.height,
          child: FlutterMap(
            mapController: _controller,
            options: here == null
                ? MapOptions(
                    initialCameraFit: CameraFit.bounds(
                      bounds: LatLngBounds.fromPoints([for (final point in _line) point.point]),
                      padding: const EdgeInsets.all(24),
                    ),
                    interactionOptions: const InteractionOptions(
                      flags: InteractiveFlag.pinchZoom | InteractiveFlag.drag | InteractiveFlag.doubleTapZoom,
                    ),
                  )
                : MapOptions(
                    initialCenter: here,
                    initialZoom: IndoorRouteMap.rideZoom,
                    initialRotation: -(shown?.bearing ?? 0),
                    interactionOptions: const InteractionOptions(flags: InteractiveFlag.pinchZoom),
                    onMapReady: () {
                      _mapReady = true;
                      _place();
                    },
                  ),
            children: [
              const BaseTiles(),
              PolylineLayer(
                polylines: [
                  if (done.length >= 2)
                    Polyline(points: done, color: AppPalette.mapBlue.withValues(alpha: 0.4), strokeWidth: 6),
                  if (ahead.length >= 2)
                    Polyline(
                      points: ahead,
                      color: AppPalette.mapBlue,
                      strokeWidth: here == null ? 4 : 6,
                      borderColor: AppPalette.onColor,
                      borderStrokeWidth: here == null ? 0 : 2,
                    ),
                ],
              ),
              MarkerLayer(
                rotate: true,
                markers: [
                  Marker(
                    point: _line.first.point,
                    child: const Icon(Icons.flag, color: AppPalette.mapGreen),
                  ),
                  if (ghost != null)
                    Marker(
                      point: LatLng(ghost.latitude, ghost.longitude),
                      width: 22,
                      height: 22,
                      child: const Icon(Icons.circle, size: 18, color: AppPalette.mapGrey),
                    ),
                  for (final friend in widget.friends)
                    if (widget.route.at(friend.meters) case final at)
                      Marker(
                        point: LatLng(at.latitude, at.longitude),
                        width: 26,
                        height: 26,
                        child: _FriendDot(friend: friend),
                      ),
                  if (here != null) Marker(point: here, width: 34, height: 34, child: const _RiderArrow()),
                ],
              ),
              if (widget.attribution) osmAttribution(),
            ],
          ),
        ),
      ),
    );
  }
}

/// Fahrer als Pfeil in Fahrtrichtung (die Karte ist so gedreht, dass sie oben liegt).
class _RiderArrow extends StatelessWidget {
  const _RiderArrow();

  @override
  Widget build(BuildContext context) {
    return const DecoratedBox(
      decoration: BoxDecoration(
        color: AppPalette.onColor,
        shape: BoxShape.circle,
        boxShadow: [BoxShadow(color: AppPalette.mapShadowStrong, blurRadius: 4)],
      ),
      child: Center(child: Icon(Icons.navigation, color: AppPalette.mapOrange, size: 24)),
    );
  }
}

/// Freund im Squad auf der Karte: Anfangsbuchstabe im Kreis in seiner Farbe.
class _FriendDot extends StatelessWidget {
  const _FriendDot({required this.friend});

  final RouteFriend friend;

  @override
  Widget build(BuildContext context) => Semantics(
    label: friend.name,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: friend.color,
        shape: BoxShape.circle,
        border: Border.all(color: AppPalette.onColor, width: 2),
      ),
      child: Center(
        child: Text(
          friend.initial,
          style: AppText.caption(context).copyWith(color: AppPalette.onColor, fontWeight: FontWeight.w700),
        ),
      ),
    ),
  );
}

/// Höhenprofil der Strecke; mit [position] eine Linie an der aktuellen Stelle.
class IndoorElevationProfile extends StatelessWidget {
  const IndoorElevationProfile({
    super.key,
    required this.route,
    this.position,
    this.ghost,
    this.friends = const [],
    this.height = 120,
  });

  final IndoorRoute route;
  final RoutePosition? position;

  /// Freunde im Squad.
  final List<RouteFriend> friends;

  /// Position des Ghosts (Bestzeit); `null` ohne.
  final RoutePosition? ghost;
  final double height;

  @override
  Widget build(BuildContext context) {
    if (!route.hasElevation) {
      return SizedBox(
        height: 48,
        child: Center(
          child: Text(tr('Die Datei hat keine Höhen – die Strecke ist flach.'), style: AppText.footnote(context)),
        ),
      );
    }
    final samples = route.profile();
    final low = samples.map((sample) => Units.number(sample.elevation, 'm')).reduce(math.min);
    final high = samples.map((sample) => Units.number(sample.elevation, 'm')).reduce(math.max);
    final padding = math.max(10.0, (high - low) * 0.15);
    final scale = ChartScale.nice(low - padding, high + padding, ticks: 3);
    final maxX = math.max(0.1, route.length / Units.splitMeters);
    final xInterval = ChartScale.axisInterval(maxX, ticks: 4);
    final here = position?.lapDistance;
    const color = AppPalette.mapBlue;
    return Semantics(
      container: true,
      label: [
        tr('Höhenprofil: von {0} bis {1}, {2} Anstieg', [
          '${GermanFormat.grouped(low)} ${Units.unit('m')}',
          '${GermanFormat.grouped(high)} ${Units.unit('m')}',
          Units.elevation(route.elevationGain),
        ]),
        if (here != null) tr('du bist bei {0}', [routeKilometers(here)]),
        if (ghost case final ghost?) tr('Ghost bei {0}', [routeKilometers(ghost.lapDistance)]),
        for (final friend in friends)
          tr('{0} bei {1}', [friend.name, routeKilometers(route.at(friend.meters).lapDistance)]),
      ].join(', '),
      excludeSemantics: true,
      child: SizedBox(
        height: height,
        child: LineChart(
          LineChartData(
            minX: 0,
            maxX: maxX,
            minY: scale.min,
            maxY: scale.max,
            clipData: const FlClipData.all(),
            lineTouchData: const LineTouchData(enabled: false),
            gridData: FlGridData(
              drawVerticalLine: false,
              horizontalInterval: scale.interval,
              getDrawingHorizontalLine: (_) => FlLine(color: LiquidTheme.of(context).track, strokeWidth: 1),
            ),
            extraLinesData: ExtraLinesData(
              verticalLines: [
                if (ghost case final ghost?)
                  VerticalLine(
                    x: ghost.lapDistance / Units.splitMeters,
                    color: AppPalette.mapGrey,
                    strokeWidth: 2,
                    dashArray: const [4, 3],
                  ),
                for (final friend in friends)
                  VerticalLine(
                    x: route.at(friend.meters).lapDistance / Units.splitMeters,
                    color: friend.color,
                    strokeWidth: 2,
                  ),
                if (here != null)
                  VerticalLine(x: here / Units.splitMeters, color: AppPalette.mapOrange, strokeWidth: 2),
              ],
            ),
            lineBarsData: [
              LineChartBarData(
                spots: [
                  for (final sample in samples)
                    FlSpot(sample.distance / Units.splitMeters, Units.number(sample.elevation, 'm')),
                ],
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
              leftTitles: valueAxis(reservedSize: 38, interval: scale.interval),
              bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: AxisLabel.reservedSize(context),
                  interval: xInterval,
                  getTitlesWidget: (value, meta) => AxisTick(
                    meta: meta,
                    value: value,
                    label: (value) =>
                        value == 0 ? '0' : '${axisNumber(value, interval: xInterval)} ${Units.distanceUnit}',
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
  if (kmh < 2) return tr('Seitenwind');
  return Units.text('${headwind > 0 ? tr('Gegenwind') : tr('Rückenwind')} $kmh km/h');
}

/// Während der Fahrt auf einer Strecke: Navigationskarte, Steigung, Rest, Wind und Höhenprofil.
/// Was der Trainer gerade bekommt, z. B. „Trainer: 312 W (berechnet)“; `null` vor dem ersten Befehl.
String? resistanceLabel(TrainerCommand? command) => switch (command) {
  null => null,
  SetTargetPower(:final watts) => tr('Trainer: {0} W (berechnet)', [watts]),
  SetSimulation(:final gradePercent) => tr('Trainer: {0} %', [GermanFormat.decimal(gradePercent)]),
  SetTrainerGear(:final ratio, :final gradePercent) => tr('Trainer: Übersetzung {0} bei {1} %', [
    GermanFormat.decimal(ratio),
    GermanFormat.decimal(gradePercent),
  ]),
};

/// Anstieg, in dem der Fahrer ist, oder der nächste: Länge, mittlere Steigung, Höhenmeter.
String climbLabel(ClimbAhead ahead, IndoorRoute route, RoutePosition position) {
  final climb = ahead.climb;
  final average = GermanFormat.average(GermanFormat.percent(GermanFormat.decimal(climb.averageGrade)));
  if (ahead.inside) {
    final left = math.max(0, route.at(climb.end).elevation - position.elevation).round();
    return tr('Anstieg: noch {0} · {1} · {2} hm bis oben', [routeKilometers(ahead.ahead), average, left]);
  }
  return tr(
    'Nächster Anstieg in {0}: {1} · {2} · '
    '{3} hm',
    [routeKilometers(ahead.ahead), routeKilometers(climb.length), average, climb.gain.round()],
  );
}

/// Was bis zur Wunschdauer bzw. -distanz fehlt, z. B. „Ziel in 12:30 min“; nach dem Ziel mit „Am Ziel weiterfahren“
/// „Ziel erreicht · weiter“; `null` ohne Grenze.
String? goalLabel(IndoorRideController ride) => switch ((ride.remainingSeconds, ride.remainingMeters)) {
  _ when ride.pastGoal => tr('Ziel erreicht · weiter'),
  (final seconds?, _) => tr('Ziel in {0} min', [GermanFormat.minutesSeconds(seconds)]),
  (_, final meters?) => tr('Ziel in {0}', [routeKilometers(meters)]),
  _ => null,
};

class IndoorRouteRideCard extends StatelessWidget {
  const IndoorRouteRideCard({
    super.key,
    required this.ride,
    required this.route,
    this.friends = const [],
    this.mapHeight = 300,
  });

  final IndoorRideController ride;
  final IndoorRoute route;

  /// Freunde im Squad (Karte und Profil).
  final List<RouteFriend> friends;
  final double mapHeight;

  @override
  Widget build(BuildContext context) {
    final position = route.at(ride.distanceMeters);
    final grade = ride.gradePercent;
    final rest = route.isLoop
        ? tr('Runde {0} · {1} von {2}', [
            position.lap,
            routeKilometers(position.lapDistance),
            routeKilometers(route.length),
          ])
        : tr('Noch {0}', [routeKilometers(math.max(0, route.length - position.lapDistance))]);
    final felt = GradeFeel.apply(grade, ride.gradeFeel);
    // Die Zwift-Schaltung im Trainer rechnet selbst: über seiner Grenze wird es dort nicht schwerer.
    final atLimit =
        ride.shifting == ShiftingMode.trainer &&
        ride.devices.hasVirtualGears &&
        ride.maxGrade != null &&
        felt > ride.maxGrade!;
    final conditions = [
      ?goalLabel(ride),
      rest,
      ?windLabel(ride.wind, ride.headwind),
      if (ride.gradeFeel != GradeFeel.standard) tr('Steigungsgefühl {0} %', [ride.gradeFeel]),
    ].join(' · ');
    final resistance = [
      ?resistanceLabel(ride.lastCommand),
      if (atLimit) tr('am Limit des Trainers ({0} %)', [ride.maxGrade]),
    ].join(' · ');
    final climb = ride.climbAhead;
    final ghost = ride.ghost?.metersAt(ride.elapsed);
    return Padding(
      padding: const EdgeInsets.only(bottom: LiquidSpacing.m),
      child: LiquidCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(
              children: [
                IndoorRideMap(
                  route: route,
                  distance: ride.distanceMeters,
                  ghost: ghost,
                  friends: friends,
                  cadence: ride.pedaling ? ride.devices.cadence : null,
                  height: mapHeight,
                ),
                Positioned(
                  top: LiquidSpacing.s,
                  right: LiquidSpacing.s,
                  child: Column(
                    children: [
                      IconButton.filledTonal(
                        key: const ValueKey('quads:karte-vollbild'),
                        tooltip: tr('Karte im Vollbild'),
                        icon: const Icon(Icons.fullscreen),
                        onPressed: () =>
                            Navigator.of(context)
                                .push(MaterialPageRoute<void>(builder: (_) => const IndoorMapFullscreen())),
                      ),
                      const Map3dToggle(),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: LiquidSpacing.s),
            Semantics(
              container: true,
              label: tr('Steigung {0} Prozent. {1}', [GermanFormat.decimal(grade), conditions]),
              excludeSemantics: true,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: LiquidMetric(
                      value: '${grade > 0 ? '+' : ''}${GermanFormat.decimal(grade)}',
                      unit: '%',
                      label: tr('Steigung'),
                    ),
                  ),
                  Expanded(
                    child: LiquidMetric(value: '${position.gain.round()}', unit: 'hm', label: tr('Bergauf')),
                  ),
                ],
              ),
            ),
            const SizedBox(height: LiquidSpacing.xs),
            Text(conditions, style: AppText.footnote(context).copyWith(color: AppColors.muted(context))),
            if (resistance.isNotEmpty)
              Text(
                resistance,
                key: const ValueKey('quads:widerstand'),
                style: AppText.footnote(context).copyWith(color: AppColors.muted(context)),
              ),
            if (climb != null) ...[
              const SizedBox(height: LiquidSpacing.s),
              Row(
                children: [
                  Icon(Icons.terrain, size: 20, color: AppColors.muted(context)),
                  const SizedBox(width: LiquidSpacing.s),
                  Expanded(
                    child: Text(
                      climbLabel(climb, route, position),
                      key: const ValueKey('quads:anstieg'),
                      style: AppText.callout(context),
                    ),
                  ),
                ],
              ),
            ],
            GhostRow(ride: ride),
            const SizedBox(height: LiquidSpacing.s),
            IndoorElevationProfile(
              route: route,
              position: position,
              ghost: ghost == null ? null : route.at(ghost),
              friends: friends,
              height: 100,
            ),
          ],
        ),
      ),
    );
  }
}
