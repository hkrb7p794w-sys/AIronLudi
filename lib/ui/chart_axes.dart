import 'dart:math' as math;

import 'package:coach_core/coach_core.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import 'dates.dart';
import 'liquid.dart';
import 'tokens.dart';

// Gemeinsame Achsen für alle fl_chart-Diagramme (Roast B-30): deutsches Zahlenformat, keine krummen Randwerte
// („467“ über „400“), kein Umbruch in der reservierten Breite und Schrift, die mit der Systemgröße wächst, ohne
// überzulaufen.

/// Wertachse (meist links). [format] überschreibt die Zahl (z. B. Uhrzeit, Tempo); sonst ganze Zahlen bzw. eine
/// Nachkommastelle mit Komma, je nach Rasterweite.
AxisTitles valueAxis({double reservedSize = 40, double? interval, String Function(double value)? format}) => AxisTitles(
  sideTitles: SideTitles(
    showTitles: true,
    reservedSize: reservedSize,
    interval: interval,
    getTitlesWidget: (value, meta) {
      if (isOffGridEdge(value, min: meta.min, max: meta.max, interval: meta.appliedInterval)) {
        return const SizedBox.shrink();
      }
      return SideTitleWidget(
        meta: meta,
        child: AxisLabel(format?.call(value) ?? axisNumber(value, interval: meta.appliedInterval)),
      );
    },
  ),
);

/// Rasterweite der Zeitachse über [days] Tage, auch für die senkrechten Linien.
double dayStep(double days) => math.max(1, days / 4);

/// Zeitachse mit Tagen seit 1970 als x-Wert, etwa vier Beschriftungen über [days] Tage. Ohne die Randwerte, die sonst auf der
/// nächsten Beschriftung liegen, und immer innerhalb des Diagramms.
AxisTitles dayAxis({required double days, double reservedSize = AxisLabel.minReservedSize}) => AxisTitles(
  sideTitles: SideTitles(
    showTitles: true,
    reservedSize: reservedSize,
    interval: dayStep(days),
    minIncluded: false,
    maxIncluded: false,
    getTitlesWidget: (value, meta) => SideTitleWidget(
      meta: meta,
      fitInside: SideTitleFitInsideData.fromTitleMeta(meta),
      child: AxisLabel(
        dateFormat('d.M.').format(DateTime.fromMillisecondsSinceEpoch((value * Duration.millisecondsPerDay).round())),
      ),
    ),
  ),
);

/// Randwert, der nicht auf dem Raster liegt (fl_chart beschriftet Minimum und Maximum immer) – weglassen.
bool isOffGridEdge(double value, {required double min, required double max, required double interval}) {
  if (value != min && value != max) return false;
  if (interval <= 0) return false;
  final steps = value / interval;
  return (steps - steps.roundToDouble()).abs() > 1e-6;
}

/// Randwert einer Zeitachse, der die Beschriftung daneben überdecken würde (näher als [minGap]
/// Rasterweiten; bei langen Beschriftungen wie „22. Dez.“ größer wählen).
bool isCrowdedEdge(
  double value, {
  required double min,
  required double max,
  required double interval,
  double minGap = 0.7,
}) {
  if (!isOffGridEdge(value, min: min, max: max, interval: interval)) return false;
  final below = (value / interval).floorToDouble() * interval;
  final neighbour = value == min ? below + interval : below;
  return neighbour >= min && neighbour <= max && (neighbour - value).abs() < interval * minGap;
}

/// Zahl für eine Achse: ganze Zahl ab Rasterweite 1, sonst mit Komma.
String axisNumber(double value, {required double interval}) =>
    interval >= 1 ? GermanFormat.decimal(value.roundToDouble()) : GermanFormat.number(value);

/// Beschriftung einer Achse: Rolle `caption`, eine Zeile, bei großer Schrift verkleinert statt umbrochen.
class AxisLabel extends StatelessWidget {
  const AxisLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => MediaQuery.withClampedTextScaling(
    maxScaleFactor: maxTextScale,
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        text,
        maxLines: 1,
        softWrap: false,
        style: AppText.caption(context).copyWith(color: AppColors.muted(context)),
      ),
    ),
  );

  static const maxTextScale = 1.3;

  static int stride(BuildContext context, {required int labels, required double width, required String sample}) {
    final painter = TextPainter(
      text: TextSpan(text: sample, style: AppText.caption(context)),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: maxTextScale),
    )..layout();
    final needed = painter.width * 1.5 + LiquidSpacing.page / 2;
    painter.dispose();
    final spacing = math.max(1, width) / math.max(1, labels);
    return math.max(1, (needed / spacing - 0.5).ceil());
  }

  static const minReservedSize = 24.0;

  static const _gap = 8.0;

  static double reservedSize(BuildContext context) {
    final painter = TextPainter(
      text: TextSpan(text: '0', style: AppText.caption(context)),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: maxTextScale),
    )..layout();
    final height = painter.height;
    painter.dispose();
    return math.max(minReservedSize, (height + _gap).ceilToDouble());
  }
}
