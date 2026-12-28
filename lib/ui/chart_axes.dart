import 'dart:math' as math;

import 'package:coach_core/coach_core.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import 'components.dart';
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
    getTitlesWidget: (value, meta) => AxisTick(
      meta: meta,
      value: value,
      label: (value) =>
          dateFormat('d.M.').format(DateTime.fromMillisecondsSinceEpoch((value * Duration.millisecondsPerDay).round())),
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

  static double width(BuildContext context, String text) {
    final style = AppText.caption(context);
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: maxTextScale);
    final key = (text, DefaultTextStyle.of(context).style.merge(style), scaler, MediaQuery.boldTextOf(context));
    if (_widths[key] case final cached?) return cached;
    if (_widths.length >= _cachedWidths) _widths.clear();
    measurements++;
    return _widths[key] = textWidth(context, text, style, scaler: scaler);
  }

  static const _cachedWidths = 500;

  static final _widths = <(String, TextStyle, TextScaler, bool), double>{};

  @visibleForTesting
  static int measurements = 0;

  @visibleForTesting
  static void forgetWidths() {
    _widths.clear();
    measurements = 0;
  }

  static int stride(BuildContext context, {required int labels, required double width, required String sample}) {
    final needed = AxisLabel.width(context, sample) * 1.5 + LiquidSpacing.page / 2;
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

class AxisBarTick extends StatelessWidget {
  const AxisBarTick({super.key, required this.meta, required this.index, required this.count, required this.label});

  final TitleMeta meta;
  final int index;
  final int count;
  final String Function(int index) label;

  @override
  Widget build(BuildContext context) {
    if (index < 0 || index >= count) return const SizedBox.shrink();
    final widest = [for (var i = 0; i < count; i++) label(i)]
        .reduce((a, b) => AxisLabel.width(context, b) > AxisLabel.width(context, a) ? b : a);
    final stride = AxisLabel.stride(context, labels: count, width: meta.parentAxisSize, sample: widest);
    if ((count - 1 - index) % stride != 0) return const SizedBox.shrink();
    return SideTitleWidget(
      meta: meta,
      fitInside: SideTitleFitInsideData.fromTitleMeta(meta),
      child: AxisLabel(label(index)),
    );
  }
}

class AxisTick extends StatelessWidget {
  const AxisTick({super.key, required this.meta, required this.value, required this.label, this.edges = false});

  final TitleMeta meta;
  final double value;
  final String Function(double value) label;
  final bool edges;

  static const _gap = 6.0;

  static const _edgeDistance = 6.0;

  @override
  Widget build(BuildContext context) {
    if (!_fitting(context).any((tick) => (tick - value).abs() < 1e-6)) return const SizedBox.shrink();
    return SideTitleWidget(
      meta: meta,
      fitInside: SideTitleFitInsideData.fromTitleMeta(meta, distanceFromEdge: _edgeDistance),
      child: AxisLabel(label(value)),
    );
  }

  List<double> _gridTicks() {
    final interval = meta.appliedInterval;
    return [
      for (var step = (meta.min / interval - 1e-9).ceil(); step * interval <= meta.max + 1e-9; step++) step * interval,
    ]..removeWhere(_isExcluded);
  }

  bool _isExcluded(double tick) =>
      !meta.sideTitles.minIncluded && (tick - meta.min).abs() < 1e-6 ||
      !meta.sideTitles.maxIncluded && (tick - meta.max).abs() < 1e-6;

  List<double> _fitting(BuildContext context) {
    final grid = _gridTicks();
    var stride = 1;
    var shown = [...grid];
    while (!_apart(context, shown)) {
      if (shown.length > 2 && _isPushedInwards(context, shown.first) && _apart(context, shown.sublist(1))) {
        shown.removeAt(0);
        break;
      }
      stride++;
      shown = [for (var index = (grid.length - 1) % stride; index < grid.length; index += stride) grid[index]];
    }
    return edges ? _withEdges(context, shown, spacing: stride * meta.appliedInterval) : shown;
  }

  List<double> _withEdges(BuildContext context, List<double> ticks, {required double spacing}) {
    var shown = ticks;
    for (final edge in [meta.max, meta.min]) {
      final candidate = [...shown, edge]..sort();
      if (_isExcluded(edge) ||
          shown.any((tick) => (tick - edge).abs() < spacing * 0.7) ||
          isCrowdedEdge(edge, min: meta.min, max: meta.max, interval: meta.appliedInterval) ||
          !_apart(context, candidate)) {
        continue;
      }
      shown = candidate;
    }
    return shown;
  }

  double _center(double tick) {
    final range = meta.max - meta.min;
    return range > 0 ? (tick - meta.min) / range * meta.parentAxisSize : 0.0;
  }

  bool _isPushedInwards(BuildContext context, double tick) => _center(tick) < AxisLabel.width(context, label(tick)) / 2;

  bool _apart(BuildContext context, List<double> ascending) {
    final axis = meta.parentAxisSize;
    var right = double.infinity;
    for (final tick in ascending.reversed) {
      final width = AxisLabel.width(context, label(tick));
      final center = _center(tick);
      var left = center - width / 2;
      if (left < 0 && center < axis / 2) left = _edgeDistance;
      if (left + width > axis && center >= axis / 2) left = axis - _edgeDistance - width;
      if (left + width + _gap > right) return false;
      right = left;
    }
    return true;
  }
}
