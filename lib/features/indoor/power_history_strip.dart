import 'dart:math' as math;

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';

import '../../ui/tokens.dart';
import 'indoor_ride_controller.dart';

/// Farbe je Leistungszone.
Color powerZoneColor(PowerZone zone) => switch (zone) {
  PowerZone.recovery => AppPalette.grey,
  PowerZone.endurance => AppPalette.blue,
  PowerZone.tempo => AppPalette.green,
  PowerZone.threshold => AppPalette.amber,
  PowerZone.vo2max => AppPalette.deepOrange,
  PowerZone.anaerobic => AppPalette.purple,
};

/// Leistung der letzten 10 Minuten als Balken in den Farben der Leistungszonen, am unteren Rand der Karte (Wunsch vom
/// 23.12.2026). Neue Balken kommen rechts dazu.
class PowerHistoryStrip extends StatelessWidget {
  const PowerHistoryStrip({super.key, required this.ride, this.height = 36});

  final IndoorRideController ride;
  final double height;

  @override
  Widget build(BuildContext context) {
    final ftp = ride.ftp ?? 200;
    final bars = PowerHistory.bars(ride.powerHistory, elapsed: ride.elapsed, ftp: ftp);
    final mostly = PowerHistory.mostly(bars);
    return Semantics(
      container: true,
      label: mostly == null
          ? 'Leistungsverlauf, noch keine Werte'
          : 'Leistungsverlauf der letzten 10 Minuten: meist Zone ${mostly.number}, ${mostly.label}',
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: CustomPaint(
          painter: _StripPainter(bars: bars, ftp: ftp, line: AppColors.muted(context)),
        ),
      ),
    );
  }
}

class _StripPainter extends CustomPainter {
  _StripPainter({required this.bars, required this.ftp, required this.line});

  final List<PowerBar> bars;
  final int ftp;
  final Color line;

  @override
  void paint(Canvas canvas, Size size) {
    // Platz bis 150 % der FTP; bei Sprints wächst die Skala mit.
    final top = bars.fold(ftp * 1.5, (peak, bar) => math.max(peak, bar.watts));
    const count = PowerHistory.seconds ~/ PowerHistory.barSeconds + 1;
    final width = size.width / count;
    for (final (index, bar) in bars.indexed) {
      final barHeight = math.max(2.0, bar.watts / top * size.height);
      final left = size.width - (bars.length - index) * width;
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTWH(left, size.height - barHeight, math.max(1, width - 1), barHeight),
          topLeft: const Radius.circular(1.5),
          topRight: const Radius.circular(1.5),
        ),
        Paint()..color = powerZoneColor(bar.zone),
      );
    }
    // Strich auf Höhe der FTP.
    final y = size.height - ftp / top * size.height;
    canvas.drawLine(
      Offset(0, y),
      Offset(size.width, y),
      Paint()
        ..color = line.withValues(alpha: 0.5)
        ..strokeWidth = 1,
    );
  }

  @override
  bool shouldRepaint(_StripPainter old) => old.bars != bars || old.ftp != ftp || old.line != line;
}
