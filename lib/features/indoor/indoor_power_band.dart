import 'dart:math' as math;

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';

import '../../ui/liquid.dart';
import '../../ui/tokens.dart';
import 'indoor_ride_controller.dart';

/// Farbe je Leistungszone 1–7 (Kategorie, keine Bewertung).
Color powerZoneColor(int zone) => switch (zone) {
  1 => AppPalette.grey,
  2 => AppPalette.blue,
  3 => AppPalette.green,
  4 => AppPalette.amber,
  5 => AppPalette.deepOrange,
  6 => AppPalette.red,
  _ => AppPalette.purple,
};

/// Leistungsband (Wunsch vom 23.12.2026): Leistung der letzten fünf Minuten als Balken in Zonenfarben, die Zielleistung
/// als Linie, dazu die Zone von jetzt.
class PowerBandCard extends StatelessWidget {
  const PowerBandCard({super.key, required this.ride, this.height = 64});

  final IndoorRideController ride;
  final double height;

  @override
  Widget build(BuildContext context) {
    final ftp = ride.ftp ?? 200;
    final bars = PowerBand.of(ride.samples);
    final current = ride.recentPower(seconds: 3);
    final zone = current == null ? null : PowerZones.zone(current, ftp);
    final zoneText = zone == null ? tr('Noch keine Leistung') : tr('Zone {0} · {1}', [zone, PowerZones.name(zone)]);
    final target = ride.targetWatts;
    return Semantics(
      container: true,
      label: [
        tr('Leistung der letzten {0} Minuten', [PowerBand.seconds ~/ 60]),
        tr('jetzt {0}', [zoneText]),
        if (target != null) tr('Ziel {0} Watt', [target]),
      ].join(', '),
      excludeSemantics: true,
      child: LiquidCard(
        key: const ValueKey('quads:leistungsband'),
        padding: const EdgeInsets.all(LiquidSpacing.m),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Wrap(
              spacing: LiquidSpacing.s,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Icon(Icons.circle, size: 14, color: zone == null ? AppColors.muted(context) : powerZoneColor(zone)),
                Text(zoneText, style: AppText.callout(context)),
                Text(
                  tr('letzte {0} min', [PowerBand.seconds ~/ 60]),
                  style: AppText.footnote(context).copyWith(color: AppColors.muted(context)),
                ),
              ],
            ),
            const SizedBox(height: LiquidSpacing.s),
            SizedBox(
              height: height,
              width: double.infinity,
              child: CustomPaint(
                painter: _BandPainter(
                  bars: bars,
                  ftp: ftp,
                  target: target,
                  line: Theme.of(context).colorScheme.onSurface,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BandPainter extends CustomPainter {
  const _BandPainter({required this.bars, required this.ftp, required this.target, required this.line});

  final List<int?> bars;
  final int ftp;
  final int? target;
  final Color line;

  @override
  void paint(Canvas canvas, Size size) {
    // Mindestens bis 120 % FTP, damit lockeres Fahren nicht wie ein Sprint aussieht.
    final top = math.max(ftp * 1.2, [target ?? 0, ...bars.nonNulls].reduce(math.max) * 1.05);
    final slot = size.width / PowerBand.bars;
    // Der neueste Balken steht immer rechts.
    final offset = size.width - bars.length * slot;
    for (final (index, watts) in bars.indexed) {
      if (watts == null || watts <= 0) continue;
      final height = math.max(2.0, watts / top * size.height);
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTWH(offset + index * slot, size.height - height, math.max(1, slot - 1), height),
          topLeft: const Radius.circular(2),
          topRight: const Radius.circular(2),
        ),
        Paint()..color = powerZoneColor(PowerZones.zone(watts, ftp)),
      );
    }
    if (target case final target?) {
      final y = size.height - target / top * size.height;
      canvas.drawLine(
        Offset(0, y),
        Offset(size.width, y),
        Paint()
          ..color = line
          ..strokeWidth = 1.5,
      );
    }
  }

  @override
  bool shouldRepaint(_BandPainter old) =>
      old.bars != bars || old.ftp != ftp || old.target != target || old.line != line;
}
