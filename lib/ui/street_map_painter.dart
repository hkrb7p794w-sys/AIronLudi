import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:coach_core/coach_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

/// Farben der Straßenkarte: heller Grund, Straßen in Blaugrau, Wald grün, Wasser blau, Fuß- und Waldwege kräftig genug
/// zum Planen. Bewusst immer hell, wie eine gedruckte Karte: Im dunklen Design wären feine Wege kaum zu erkennen.
abstract final class StreetMapColors {
  static const ground = Color(0xFFF5F3F2);
  static const park = Color(0xFFD6F2DC);
  static const wood = Color(0xFFBCE6C7);
  static const field = Color(0xFFEFF3E4);
  static const sand = Color(0xFFF6EBC9);
  static const water = Color(0xFF8FD8EC);
  static const waterText = Color(0xFF1F6F8B);
  static const industry = Color(0xFFECEAEC);
  static const building = Color(0xFFE5E2E2);
  static const minorRoad = Color(0xFFCAD4DC);
  static const mainRoad = Color(0xFFB2C0CC);
  static const motorway = Color(0xFF8DA3B8);
  static const path = Color(0xFF4F8A68);
  static const rail = Color(0xFFC9C6C6);
  static const roadText = Color(0xFF46525E);
  static const placeText = Color(0xFF23282E);
  static const parkText = Color(0xFF2B7048);
  static const halo = Color(0xE6FFFFFF);
}

/// Zeichnet Ausschnitte einer Vektorkachel (OpenMapTiles-Schema) in die Größe einer Kartenkachel.
abstract final class StreetMapPainter {
  /// Kantenlänge einer Kartenkachel in Bildpunkten der Karte.
  static const tileSize = 512.0;

  /// Ebenen, die [paint] braucht.
  static const layers = {
    'landcover',
    'landuse',
    'park',
    'water',
    'waterway',
    'building',
    'transportation',
    'transportation_name',
    'water_name',
    'place',
    'poi',
  };

  static const _streets = {'service', 'minor', 'tertiary', 'secondary', 'primary', 'trunk', 'motorway'};

  /// Zeichnet [tile] so, dass die ganze Quellkachel [scale] Kartenkacheln breit ist und der Ausschnitt in Spalte
  /// [column], Zeile [row] zu sehen ist. [zoom]: Stufe der Karte (bestimmt Strichstärken und Beschriftung).
  static void paint(
    Canvas canvas,
    VectorTile tile, {
    required double zoom,
    int scale = 1,
    int column = 0,
    int row = 0,
    List<StreetLabel>? labels,
  }) {
    final size = tileSize * scale;
    final window = Rect.fromLTWH(column * tileSize, row * tileSize, tileSize, tileSize);
    canvas
      ..save()
      ..clipRect(const Rect.fromLTWH(0, 0, tileSize, tileSize))
      ..translate(-window.left, -window.top)
      ..drawRect(window, Paint()..color = StreetMapColors.ground);
    final visible = window.inflate(24);

    Path? path(VectorFeature feature, {bool close = false}) {
      final result = Path()..fillType = PathFillType.evenOdd;
      var used = false;
      for (final part in feature.parts) {
        if (part.length < 4 || !_bounds(part, size).overlaps(visible)) continue;
        used = true;
        result.moveTo(part[0] * size, part[1] * size);
        for (var index = 2; index < part.length; index += 2) {
          result.lineTo(part[index] * size, part[index + 1] * size);
        }
        if (close) result.close();
      }
      return used ? result : null;
    }

    void fill(String layer, Color? Function(VectorFeature feature) color) {
      for (final feature in tile[layer]) {
        if (feature.shape != VectorShape.polygon) continue;
        final value = color(feature);
        if (value == null) continue;
        if (path(feature, close: true) case final area?) canvas.drawPath(area, Paint()..color = value);
      }
    }

    fill(
      'landuse',
      (feature) => switch (feature.text('class')) {
        'industrial' || 'commercial' || 'retail' || 'railway' || 'quarry' => StreetMapColors.industry,
        'cemetery' || 'pitch' || 'playground' || 'stadium' || 'zoo' || 'garages' => StreetMapColors.park,
        _ => null,
      },
    );
    fill(
      'landcover',
      (feature) => switch (feature.text('class')) {
        'farmland' => StreetMapColors.field,
        'grass' || 'wetland' => StreetMapColors.park,
        'sand' => StreetMapColors.sand,
        _ => null,
      },
    );
    fill('park', (_) => zoom >= 12 ? StreetMapColors.park.withValues(alpha: 0.35) : null);
    fill('landcover', (feature) => feature.text('class') == 'wood' ? StreetMapColors.wood : null);
    fill('water', (feature) => feature.text('brunnel') == 'tunnel' ? null : StreetMapColors.water);

    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    for (final feature in tile['waterway']) {
      if (feature.shape != VectorShape.line || feature.text('brunnel') == 'tunnel') continue;
      final wide = feature.text('class') == 'river' || feature.text('class') == 'canal';
      if (!wide && zoom < 14) continue;
      if (path(feature) case final stream?) {
        canvas.drawPath(
          stream,
          line
            ..color = StreetMapColors.water
            ..strokeWidth = _width(zoom, wide ? 3.5 : 1.6),
        );
      }
    }
    if (zoom >= 15) fill('building', (_) => StreetMapColors.building);

    // Wege und Straßen, kleine zuerst; Brücken nach allem anderen, damit sie oben liegen.
    final roads = [
      for (final feature in tile['transportation'])
        if (feature.shape == VectorShape.line) feature,
    ];
    for (final bridge in const [false, true]) {
      void draw(bool Function(String kind) match, Color color, double width, {bool dashed = false, double alpha = 1}) {
        for (final feature in roads) {
          if ((feature.text('brunnel') == 'bridge') != bridge || !match(feature.text('class') ?? '')) continue;
          final tunnel = feature.text('brunnel') == 'tunnel';
          if (path(feature) case final road?) {
            canvas.drawPath(
              dashed ? _dashed(road, width * 2.6, width * 1.9) : road,
              line
                ..color = color.withValues(alpha: tunnel ? alpha * 0.35 : alpha)
                ..strokeWidth = width,
            );
          }
        }
      }

      if (zoom >= 13) draw((kind) => kind == 'rail' || kind == 'transit', StreetMapColors.rail, _width(zoom, 1.4));
      if (zoom >= 15) draw((kind) => kind == 'service', StreetMapColors.minorRoad, _width(zoom, 2.2));
      if (zoom >= 13) {
        // Heller Saum, damit Wege auch im Wald und neben Straßen auffallen.
        final width = math.max(1.1, _width(zoom, 1.5));
        if (zoom >= 14) {
          draw((kind) => kind == 'path' || kind == 'track', StreetMapColors.halo, width + 1.8, alpha: 0.75);
        }
        draw((kind) => kind == 'track', StreetMapColors.path, width, alpha: 0.85);
        draw((kind) => kind == 'path', StreetMapColors.path, width, dashed: zoom >= 14, alpha: 0.85);
      }
      if (zoom >= 12) draw((kind) => kind == 'minor', StreetMapColors.minorRoad, _width(zoom, 4));
      draw((kind) => kind == 'tertiary', StreetMapColors.minorRoad, _width(zoom, 5));
      draw((kind) => kind == 'secondary', StreetMapColors.mainRoad, _width(zoom, 6));
      draw((kind) => kind == 'primary' || kind == 'trunk', StreetMapColors.mainRoad, _width(zoom, 7));
      draw((kind) => kind == 'motorway', StreetMapColors.motorway, _width(zoom, 7.5));
    }
    for (final label in labels ?? place(tile, zoom: zoom, scale: scale)) {
      if (label.bounds.overlaps(window)) label.paint(canvas);
    }
    canvas.restore();
  }

  /// Strichstärke bei [zoom], wenn sie bei Stufe 15 [base] beträgt.
  static double _width(double zoom, double base) =>
      math.max(0.6, base * math.pow(zoom < 15 ? 1.45 : 1.55, zoom - 15).toDouble());

  static Rect _bounds(Float32List part, double size) {
    var left = double.infinity,
        top = double.infinity,
        right = double.negativeInfinity,
        bottom = double.negativeInfinity;
    for (var index = 0; index < part.length; index += 2) {
      left = math.min(left, part[index]);
      right = math.max(right, part[index]);
      top = math.min(top, part[index + 1]);
      bottom = math.max(bottom, part[index + 1]);
    }
    // Nie leer: senkrechte und waagerechte Linien hätten sonst keine Fläche.
    return Rect.fromLTRB(left * size - 1, top * size - 1, right * size + 1, bottom * size + 1);
  }

  static Path _dashed(Path source, double dash, double gap) {
    final result = Path();
    for (final metric in source.computeMetrics()) {
      for (var at = 0.0; at < metric.length; at += dash + gap) {
        result.addPath(metric.extractPath(at, math.min(at + dash, metric.length)), Offset.zero);
      }
    }
    return result;
  }

  /// Beschriftung der ganzen Quellkachel bei [zoom]: Orte, Gewässer, Straßen, Parks und Bahnhöfe, Wichtiges zuerst und
  /// ohne Überlappung. Nichts ragt über die Quellkachel hinaus – so passt jede Schrift auch an Kachelgrenzen zusammen.
  static List<StreetLabel> place(VectorTile tile, {required double zoom, int scale = 1}) {
    final size = tileSize * scale;
    final placed = _Placement(Rect.fromLTWH(0, 0, size, size));

    void points(String layer, ({Color color, double size, bool bold})? Function(VectorFeature feature) style) {
      final sorted = [
        for (final feature in tile[layer])
          if (feature.shape == VectorShape.point && _name(feature) != null) feature,
      ]..sort((a, b) => _rank(a).compareTo(_rank(b)));
      for (final feature in sorted) {
        if (style(feature) case final look?) {
          placed.addPoint(
            StreetLabel(_name(feature)!, color: look.color, size: look.size, bold: look.bold, maxWidth: 120),
            Offset(feature.parts.first[0] * size, feature.parts.first[1] * size),
          );
        }
      }
    }

    void lines(String layer, Color color, double textSize, bool Function(VectorFeature feature) match) {
      for (final feature in tile[layer]) {
        final name = _name(feature);
        if (feature.shape != VectorShape.line || name == null || !match(feature)) continue;
        final label = StreetLabel(name, color: color, size: textSize);
        for (final part in feature.parts) {
          placed.addAlong(label, part, size);
        }
      }
    }

    points('place', (feature) {
      const color = StreetMapColors.placeText;
      return switch (feature.text('class')) {
        'city' => zoom < 15 ? (color: color, size: 17.0, bold: true) : null,
        'town' => zoom >= 9 && zoom < 16 ? (color: color, size: 15.0, bold: true) : null,
        'village' || 'suburb' => zoom >= 12 && zoom < 17 ? (color: color, size: 13.0, bold: true) : null,
        'hamlet' || 'quarter' || 'neighbourhood' => zoom >= 14 ? (color: color, size: 12.0, bold: false) : null,
        _ => null,
      };
    });
    if (zoom >= 12) {
      lines('water_name', StreetMapColors.waterText, 13, (_) => true);
      points('water_name', (_) => (color: StreetMapColors.waterText, size: 12, bold: false));
      lines(
        'waterway',
        StreetMapColors.waterText,
        12.5,
        (feature) => zoom >= 14 || feature.text('class') == 'river' || feature.text('class') == 'canal',
      );
    }
    if (zoom >= 14) {
      points(
        'poi',
        (feature) => feature.text('class') == 'railway' && feature.text('subclass') == 'station'
            ? (color: StreetMapColors.roadText, size: 12.5, bold: true)
            : null,
      );
    }
    const main = {'secondary', 'primary', 'trunk', 'motorway', 'tertiary'};
    if (zoom >= 14) {
      lines('transportation_name', StreetMapColors.roadText, 13, (feature) => main.contains(feature.text('class')));
    }
    if (zoom >= 14) {
      points(
        'poi',
        (feature) => feature.text('class') == 'park' ? (color: StreetMapColors.parkText, size: 12, bold: false) : null,
      );
    }
    if (zoom >= 15) {
      lines(
        'transportation_name',
        StreetMapColors.roadText,
        12.5,
        (feature) => _streets.contains(feature.text('class')) && !main.contains(feature.text('class')),
      );
    }
    if (zoom >= 16) {
      lines(
        'transportation_name',
        StreetMapColors.parkText,
        12,
        (feature) => feature.text('class') == 'path' || feature.text('class') == 'track',
      );
    }
    return placed.labels;
  }

  static String? _name(VectorFeature feature) {
    final name = feature.text('name:de') ?? feature.text('name');
    return name == null || name.trim().isEmpty ? null : name;
  }

  static num _rank(VectorFeature feature) =>
      feature.properties['rank'] is num ? feature.properties['rank']! as num : 99;
}

/// Schriftzug mit hellem Rand, waagerecht oder entlang einer Straße gedreht.
final class StreetLabel {
  StreetLabel(this.text, {required Color color, required double size, bool bold = false, double maxWidth = 600})
    : _fill = _paragraph(text, size, bold, maxWidth, color: color),
      _halo = _paragraph(text, size, bold, maxWidth);

  StreetLabel._(this.text, this._fill, this._halo, this._center, this._angle, this.bounds);

  /// Nur für Bilder in Tests; sonst die Schrift des Systems.
  @visibleForTesting
  static String? fontFamily;

  final String text;
  final ui.Paragraph _fill;
  final ui.Paragraph _halo;
  Offset _center = Offset.zero;
  double _angle = 0;

  /// Belegte Fläche in Bildpunkten der Quellkachel.
  Rect bounds = Rect.zero;

  double get width => _fill.longestLine;
  double get height => _fill.height;

  StreetLabel at(Offset center, {double angle = 0}) {
    final w = width / 2 + 2, h = height / 2 + 1;
    final c = math.cos(angle).abs(), s = math.sin(angle).abs();
    return StreetLabel._(
      text,
      _fill,
      _halo,
      center,
      angle,
      Rect.fromCenter(center: center, width: 2 * (w * c + h * s), height: 2 * (w * s + h * c)),
    );
  }

  /// Kleine Rechtecke entlang der Schrift: genauer als [bounds] bei schräger Schrift.
  Iterable<Rect> get boxes sync* {
    final count = math.max(1, (width / height).ceil());
    for (var index = 0; index < count; index++) {
      final along = ((index + 0.5) / count - 0.5) * width;
      final middle = _center + Offset(math.cos(_angle), math.sin(_angle)) * along;
      if (_angle == 0) {
        yield Rect.fromCenter(center: middle, width: width / count + 4, height: height);
      } else {
        yield Rect.fromCenter(center: middle, width: height, height: height);
      }
    }
  }

  void paint(Canvas canvas) {
    canvas
      ..save()
      ..translate(_center.dx, _center.dy)
      ..rotate(_angle);
    final corner = Offset(-_fill.width / 2, -height / 2);
    canvas
      ..drawParagraph(_halo, corner)
      ..drawParagraph(_fill, corner)
      ..restore();
  }

  static ui.Paragraph _paragraph(String text, double size, bool bold, double maxWidth, {Color? color}) {
    final weight = bold ? FontWeight.w600 : FontWeight.w500;
    final builder =
        ui.ParagraphBuilder(
            ui.ParagraphStyle(textAlign: TextAlign.center, textDirection: TextDirection.ltr, maxLines: 3),
          )
          ..pushStyle(
            color != null
                ? ui.TextStyle(color: color, fontSize: size, fontWeight: weight, height: 1.15, fontFamily: fontFamily)
                : ui.TextStyle(
                    fontSize: size,
                    fontWeight: weight,
                    height: 1.15,
                    fontFamily: fontFamily,
                    foreground: Paint()
                      ..style = PaintingStyle.stroke
                      ..strokeWidth = 3
                      ..strokeJoin = StrokeJoin.round
                      ..color = StreetMapColors.halo,
                  ),
          )
          ..addText(text);
    return builder.build()..layout(ui.ParagraphConstraints(width: maxWidth));
  }
}

/// Vergibt Plätze für Schrift ohne Überlappung (Raster von 64 Bildpunkten).
final class _Placement {
  _Placement(this.area);

  final Rect area;
  final List<StreetLabel> labels = [];
  final Map<(int, int), List<Rect>> _taken = {};

  /// Gleicher Name erst wieder nach so vielen Bildpunkten.
  static const _repeat = 420.0;
  final Map<String, List<Offset>> _names = {};

  bool _add(StreetLabel label, Offset center) {
    if (label.bounds.left < area.left ||
        label.bounds.top < area.top ||
        label.bounds.right > area.right ||
        label.bounds.bottom > area.bottom) {
      return false;
    }
    if ((_names[label.text] ?? const <Offset>[]).any((other) => (other - center).distance < _repeat)) return false;
    final boxes = label.boxes.toList();
    Iterable<(int, int)> cells(Rect box) sync* {
      for (var x = box.left ~/ 64; x <= box.right ~/ 64; x++) {
        for (var y = box.top ~/ 64; y <= box.bottom ~/ 64; y++) {
          yield (x, y);
        }
      }
    }

    for (final box in boxes) {
      for (final cell in cells(box)) {
        if ((_taken[cell] ?? const <Rect>[]).any(box.overlaps)) return false;
      }
    }
    for (final box in boxes) {
      for (final cell in cells(box)) {
        (_taken[cell] ??= []).add(box);
      }
    }
    (_names[label.text] ??= []).add(center);
    labels.add(label);
    return true;
  }

  void addPoint(StreetLabel label, Offset center) => _add(label.at(center), center);

  /// Schrift an gerade Stücke der Linie [part] legen.
  void addAlong(StreetLabel label, Float32List part, double size) {
    final path = Path()..moveTo(part[0] * size, part[1] * size);
    for (var index = 2; index < part.length; index += 2) {
      path.lineTo(part[index] * size, part[index + 1] * size);
    }
    for (final metric in path.computeMetrics()) {
      final width = label.width;
      if (metric.length < width * 1.05) continue;
      // Von der Mitte aus nach beiden Seiten suchen, höchstens 24 Stellen.
      final free = metric.length - width;
      final step = math.max(16.0, free / 24);
      for (var offset = 0.0; offset <= free / 2; offset += step) {
        for (final start in offset == 0 ? [free / 2] : [free / 2 - offset, free / 2 + offset]) {
          final a = metric.getTangentForOffset(start)?.position;
          final b = metric.getTangentForOffset(start + width)?.position;
          final middle = metric.getTangentForOffset(start + width / 2)?.position;
          if (a == null || b == null || middle == null) continue;
          final chord = b - a;
          // Krumme Stücke auslassen: Die Schrift läge neben der Straße.
          if (chord.distance < width * 0.97) continue;
          final center = Offset.lerp(Offset.lerp(a, b, 0.5), middle, 0.5)!;
          var angle = math.atan2(chord.dy, chord.dx);
          if (angle > math.pi / 2) angle -= math.pi;
          if (angle < -math.pi / 2) angle += math.pi;
          _add(label.at(center, angle: angle), center);
        }
      }
    }
  }
}
