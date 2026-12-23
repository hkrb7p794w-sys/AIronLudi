import 'dart:math' as math;

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/providers.dart';
import '../../ui/liquid.dart';
import 'indoor_map_3d.dart';
import 'indoor_power_band.dart';
import 'indoor_providers.dart';
import 'indoor_ride_controller.dart';
import 'indoor_summary_view.dart';
import 'squad_views.dart';

/// Navigationskarte der Fahrt im Vollbild (Wunsch vom 16.12.2026): die Karte über den ganzen Bildschirm, unten die
/// wichtigsten Werte. Geschaltet wird weiter mit dem Controller; endet die Fahrt, geht es zurück zur Auswertung.
class IndoorMapFullscreen extends ConsumerStatefulWidget {
  const IndoorMapFullscreen({super.key});

  @override
  ConsumerState<IndoorMapFullscreen> createState() => _IndoorMapFullscreenState();
}

class _IndoorMapFullscreenState extends ConsumerState<IndoorMapFullscreen> {
  var _closing = false;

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
        ? ('${position.lap}', 'Runde')
        : (GermanFormat.decimal(math.max(0, route.length - position.lapDistance) / 1000), 'Noch');
    return Scaffold(
      body: LayoutBuilder(
        builder: (context, constraints) => Stack(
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
            ),
            const Positioned(
              top: 0,
              right: 0,
              child: SafeArea(
                child: Padding(padding: EdgeInsets.all(LiquidSpacing.m), child: Map3dToggle()),
              ),
            ),
            // Oben links schließen; unten die Werte, so hoch wie nötig (die Spalte füllt sonst die ganze Höhe).
            Positioned(
              top: 0,
              left: 0,
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(LiquidSpacing.m),
                  child: IconButton.filledTonal(
                    key: const ValueKey('quads:karte-schliessen'),
                    tooltip: 'Vollbild beenden',
                    icon: const Icon(Icons.fullscreen_exit),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.all(LiquidSpacing.m),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    spacing: LiquidSpacing.s,
                    children: [
                      if (ref.watch(map3dProvider).shown) const Map3dAttribution(),
                      PowerBandCard(ride: ride, height: 40),
                      RideMetricGrid(
                        metrics: [
                          (value: devices.power?.toString() ?? '–', unit: 'W', label: 'Leistung'),
                          (value: rideClock(ride.elapsed), unit: null, label: 'Zeit'),
                          (
                            value: '${grade > 0 ? '+' : ''}${GermanFormat.decimal(grade)}',
                            unit: '%',
                            label: 'Steigung',
                          ),
                          (value: restValue, unit: route.isLoop ? null : 'km', label: restLabel),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
