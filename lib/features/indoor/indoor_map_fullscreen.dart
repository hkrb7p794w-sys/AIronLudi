import 'dart:math' as math;

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/providers.dart';
import '../../ui/covered_insets.dart';
import '../../ui/liquid.dart';
import '../../ui/wide_layout.dart';
import '../routes/route_parts.dart';
import 'indoor_map_3d.dart';
import 'indoor_power_band.dart';
import 'indoor_providers.dart';
import 'indoor_ride_controller.dart';
import 'indoor_route_views.dart';
import 'indoor_summary_view.dart';
import 'squad_jump.dart';
import 'squad_views.dart';

/// Navigationskarte der Fahrt im Vollbild (Wunsch vom 16.12.2026): die Karte über den ganzen Bildschirm, unten die
/// wichtigsten Werte, im Querformat auf dem Tablet links alle. Geschaltet wird weiter mit dem Controller; endet die
/// Fahrt, geht es zurück zur Auswertung.
class IndoorMapFullscreen extends ConsumerStatefulWidget {
  const IndoorMapFullscreen({super.key});

  @override
  ConsumerState<IndoorMapFullscreen> createState() => _IndoorMapFullscreenState();
}

class _IndoorMapFullscreenState extends ConsumerState<IndoorMapFullscreen> {
  /// Breite der Werte links im Querformat.
  static const _panelWidth = 320.0;

  final _map = GlobalKey();
  final _tools = GlobalKey();
  final _values = GlobalKey();
  var _covered = EdgeInsets.zero;
  var _closing = false;

  void _measure() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted) return;
    final covered = coveredInsets(_map, above: _tools, below: _values);
    if (covered != _covered) setState(() => _covered = covered);
  });

  void _close() {
    if (_closing) return;
    _closing = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).pop();
    });
  }

  @override
  Widget build(BuildContext context) {
    final ride = ref.watch(indoorRideProvider);
    final route = ride.route;
    final riding = ride.phase == RidePhase.riding || ride.phase == RidePhase.paused;
    if (route == null || !riding) {
      _close();
      return const Scaffold(body: SizedBox.shrink());
    }
    final devices = ref.watch(trainerDevicesProvider);
    final friends = squadFriends(ref.watch(squadProvider));
    final ghost = ride.ghost?.metersAt(ride.elapsed);
    final position = route.at(ride.distanceMeters);
    final grade = ride.gradePercent;
    final (restValue, restLabel) = route.isLoop
        ? ('${position.lap}', tr('Runde'))
        : (GermanFormat.decimal(math.max(0, route.length - position.lapDistance) / 1000), tr('Noch'));
    final power = (value: devices.power?.toString() ?? '–', unit: 'W', label: tr('Leistung'));
    final time = (value: rideClock(ride.elapsed), unit: null, label: tr('Zeit'));
    final slope = (value: '${grade > 0 ? '+' : ''}${GermanFormat.decimal(grade)}', unit: '%', label: tr('Steigung'));
    final rest = (value: restValue, unit: route.isLoop ? null : 'km', label: restLabel);
    final close = IconButton.filledTonal(
      key: const ValueKey('quads:karte-schliessen'),
      tooltip: tr('Vollbild beenden'),
      icon: const Icon(Icons.fullscreen_exit),
      onPressed: () => Navigator.of(context).pop(),
    );
    final attribution = [ref.watch(map3dProvider).shown ? const Map3dAttribution() : osmAttribution()];

    const tools = Column(children: [Map3dToggle(), SquadJumpButton()]);

    Widget portrait() => Positioned.fill(
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(LiquidSpacing.m),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            spacing: LiquidSpacing.s,
            children: [
              Row(
                key: _tools,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [close, tools],
              ),
              Expanded(
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: SingleChildScrollView(
                    key: _values,
                    reverse: true,
                    child: MediaQuery.withClampedTextScaling(
                      maxScaleFactor: 1.3,
                      child: Column(
                        spacing: LiquidSpacing.s,
                        children: [
                          PowerBandCard(ride: ride, height: 40),
                          RideMetricGrid(metrics: [power, time, slope, rest], fitted: true),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              ...attribution,
            ],
          ),
        ),
      ),
    );

    /// Querformat auf dem Tablet: links alle Werte, unten Leistung und Höhenprofil, die Mitte bleibt frei.
    List<Widget> landscape() {
      final heartRate = ref.watch(heartRateMonitorProvider).beatsPerMinute ?? devices.heartRate;
      final target = ride.targetWatts;
      return [
        Positioned(
          top: 0,
          left: 0,
          bottom: 0,
          width: _panelWidth,
          child: SafeArea(
            right: false,
            child: SingleChildScrollView(
              key: const ValueKey('quads:vollbild-quer'),
              padding: const EdgeInsets.all(LiquidSpacing.m),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: LiquidSpacing.s,
                children: [
                  close,
                  RideMetricGrid(
                    metrics: [
                      target == null ? power : (value: power.value, unit: 'W', label: tr('Ziel {0} W', [target])),
                      time,
                      (
                        value: devices.cadence?.round().toString() ?? '–',
                        unit: tr('U/min'),
                        label: tr('Trittfrequenz'),
                      ),
                      (value: heartRate?.toString() ?? '–', unit: 'bpm', label: tr('Puls')),
                      (value: GermanFormat.decimal(ride.speedKmh), unit: 'km/h', label: tr('Tempo')),
                      slope,
                      (value: GermanFormat.decimal(ride.riddenMeters / 1000), unit: 'km', label: tr('Strecke')),
                      rest,
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        Positioned(
          left: _panelWidth,
          right: 0,
          bottom: 0,
          child: SafeArea(
            top: false,
            left: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(0, 0, LiquidSpacing.m, LiquidSpacing.m),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                spacing: LiquidSpacing.s,
                children: [
                  ...attribution,
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    spacing: LiquidSpacing.s,
                    children: [
                      Expanded(child: PowerBandCard(ride: ride, height: 56)),
                      Expanded(
                        child: LiquidCard(
                          padding: const EdgeInsets.all(LiquidSpacing.m),
                          child: IndoorElevationProfile(
                            route: route,
                            position: position,
                            ghost: ghost == null ? null : route.at(ghost),
                            friends: friends,
                            height: 88,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ];
    }

    return WideContent(
      child: Scaffold(
        body: LayoutBuilder(
          builder: (context, constraints) {
            _measure();
            return Stack(
              key: _map,
              children: [
                IndoorRideMap(
                  route: route,
                  distance: ride.distanceMeters,
                  ghost: ghost,
                  friends: friends,
                  cadence: ride.pedaling ? devices.cadence : null,
                  height: constraints.maxHeight,
                  radius: 0,
                  attribution: false,
                  covered: _covered,
                ),
                if (WideContent.fits(constraints)) ...[
                  const Positioned(
                    top: 0,
                    right: 0,
                    child: SafeArea(
                      child: Padding(padding: EdgeInsets.all(LiquidSpacing.m), child: tools),
                    ),
                  ),
                  ...landscape(),
                ] else
                  portrait(),
              ],
            );
          },
        ),
      ),
    );
  }
}
