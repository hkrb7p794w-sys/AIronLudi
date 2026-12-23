import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';

import 'tokens.dart';

/// Farben der 3D-Figur, passend zu hell und dunkel.
@immutable
final class FigureColors {
  const FigureColors({required this.dark, required this.effort});

  factory FigureColors.of(BuildContext context, {Color? effort}) =>
      FigureColors(dark: Theme.of(context).brightness == Brightness.dark, effort: effort ?? AppPalette.figureEffort);

  final bool dark;

  /// Farbe der arbeitenden Muskeln.
  final Color effort;

  Color of(FigureSurface kind) => switch (kind) {
    FigureSurface.body => dark ? AppPalette.figureBodyDark : AppPalette.figureBodyLight,
    FigureSurface.shorts => dark ? AppPalette.figureShortsDark : AppPalette.figureShortsLight,
    FigureSurface.hair || FigureSurface.shoe => dark ? AppPalette.figureHairDark : AppPalette.figureHairLight,
    FigureSurface.steel => AppPalette.figureSteel,
    FigureSurface.iron => dark ? AppPalette.figureIronDark : AppPalette.figureIronLight,
    FigureSurface.pad => dark ? AppPalette.figurePadDark : AppPalette.figurePadLight,
    FigureSurface.frame => dark ? AppPalette.figureFrameDark : AppPalette.figureFrameLight,
    FigureSurface.cable => dark ? AppPalette.figureCableDark : AppPalette.figureCableLight,
    FigureSurface.band => AppPalette.teal,
    FigureSurface.ball => AppPalette.figureBall,
    FigureSurface.wood => dark ? AppPalette.figureWoodDark : AppPalette.figureWoodLight,
  };

  @override
  bool operator ==(Object other) => other is FigureColors && other.dark == dark && other.effort == effort;

  @override
  int get hashCode => Object.hash(dark, effort);
}

/// Zeichnet eine [ExerciseMotion] als beleuchtete 3D-Figur auf die Leinwand: eigene Projektion, Dreiecke von hinten
/// nach vorn, weiches Licht je Eckpunkt. Ohne WebView und ohne Netz, deshalb auch als kleines Vorschaubild geeignet.
final class FigureRenderer {
  FigureRenderer(this.motion, Map<Muscle, double> involvement)
    : _figure = FigureMesh(involvement),
      _props = _Prepared(FigureMesh.props(motion.props));

  final ExerciseMotion motion;
  final FigureMesh _figure;
  final _Prepared _props;

  static const _tilt = 13 * math.pi / 180;
  static const _distance = 6.0;

  /// Punkte über den ganzen Ablauf: Damit bleibt der Ausschnitt beim Bewegen ruhig.
  late final List<V3> _extent = [
    for (var step = 0; step <= 10; step++)
      () {
        final rig = motion.pose(step / 10);
        return [
          ...rig.joints,
          rig.head + const V3(0, 0.13, 0),
          for (final shape in rig.gear)
            if (shape.framed) ...shape.extent,
        ];
      }(),
    [
      for (final shape in motion.props)
        if (shape.framed) ...shape.extent,
    ],
  ].expand((points) => points).toList();

  late final V3 _center = () {
    var low = _extent.first;
    var high = _extent.first;
    for (final p in _extent) {
      low = V3(math.min(low.x, p.x), math.min(low.y, p.y), math.min(low.z, p.z));
      high = V3(math.max(high.x, p.x), math.max(high.y, p.y), math.max(high.z, p.z));
    }
    return (low + high) * 0.5;
  }();

  /// Phase [phase] aus der Richtung [view] (Grad, 0 von vorn, 90 von rechts) in die Fläche [size] zeichnen; [shadow]
  /// entfällt in kleinen Vorschaubildern.
  void paint(
    Canvas canvas,
    Size size, {
    required double phase,
    required double view,
    required FigureColors colors,
    bool shadow = true,
  }) {
    if (size.isEmpty) return;
    final camera = _Camera(view * math.pi / 180, _tilt, _distance, _center);
    var left = double.infinity, right = -double.infinity, top = double.infinity, bottom = -double.infinity;
    for (final point in _extent) {
      final (x, y, _) = camera.project(point.x, point.y, point.z);
      left = math.min(left, x);
      right = math.max(right, x);
      top = math.min(top, y);
      bottom = math.max(bottom, y);
    }
    // Rand für Körperumfang und Scheiben.
    const margin = 0.1 / _distance;
    final scale = math.min(size.width / (right - left + margin * 2), size.height / (bottom - top + margin * 2));
    final offset = Offset(size.width / 2 - (left + right) / 2 * scale, size.height / 2 - (top + bottom) / 2 * scale);

    final moving = _Prepared(_figure.build(motion.pose(phase)));
    if (shadow) _shadow(canvas, camera, scale, offset, [_props, moving], colors);
    _surfaces(canvas, camera, scale, offset, [_props, moving], colors);
  }

  /// Weicher Schatten am Boden, Licht schräg von oben.
  void _shadow(
    Canvas canvas,
    _Camera camera,
    double scale,
    Offset offset,
    List<_Prepared> meshes,
    FigureColors colors,
  ) {
    final positions = <Float32List>[];
    final indices = <Uint16List>[];
    for (final mesh in meshes) {
      if (mesh.count == 0) continue;
      final flat = Float32List(mesh.count * 2);
      for (var i = 0; i < mesh.count; i++) {
        final y = math.max(0.0, mesh.points[i * 3 + 1]);
        final (x, v, _) = camera.project(mesh.points[i * 3] - y * 0.12, 0, mesh.points[i * 3 + 2] - y * 0.1);
        flat[i * 2] = x * scale + offset.dx;
        flat[i * 2 + 1] = v * scale + offset.dy;
      }
      positions.add(flat);
      indices.add(mesh.triangles);
    }
    canvas.saveLayer(
      null,
      Paint()
        ..color = AppPalette.figureShadow.withValues(alpha: colors.dark ? 0.45 : 0.2)
        ..imageFilter = ui.ImageFilter.blur(sigmaX: scale / _distance * 0.02, sigmaY: scale / _distance * 0.014),
    );
    final paint = Paint()..color = AppPalette.figureShadow;
    for (var i = 0; i < positions.length; i++) {
      final vertices = ui.Vertices.raw(VertexMode.triangles, positions[i], indices: indices[i]);
      canvas.drawVertices(vertices, BlendMode.src, paint);
      vertices.dispose();
    }
    canvas.restore();
  }

  void _surfaces(
    Canvas canvas,
    _Camera camera,
    double scale,
    Offset offset,
    List<_Prepared> meshes,
    FigureColors colors,
  ) {
    final count = meshes.fold(0, (sum, mesh) => sum + mesh.count);
    final positions = Float32List(count * 2);
    final depths = Float64List(count);
    final shades = Int32List(count);
    final palette = [for (final kind in FigureSurface.values) (color: colors.of(kind), gloss: _gloss(kind))];
    // Licht hängt an der Kamera: Die zugewandte Seite ist beim Drehen immer gut zu sehen.
    final light = camera.world(-0.45, 0.7, 0.62).unit;
    final fill = camera.world(0.8, 0.1, 0.4).unit;
    final eye = camera.world(0, 0, 1).unit;
    final half = (light + eye).unit;

    var start = 0;
    final faces = <(int, _Prepared)>[];
    for (final mesh in meshes) {
      for (var i = 0; i < mesh.count; i++) {
        final at = start + i;
        final (x, y, depth) = camera.project(mesh.points[i * 3], mesh.points[i * 3 + 1], mesh.points[i * 3 + 2]);
        positions[at * 2] = x * scale + offset.dx;
        positions[at * 2 + 1] = y * scale + offset.dy;
        depths[at] = depth;
        final n = V3(mesh.normals[i * 3], mesh.normals[i * 3 + 1], mesh.normals[i * 3 + 2]);
        final base = palette[mesh.kinds[i]];
        final effort = mesh.effort[i];
        final brightness = 0.42 + 0.56 * math.max(0, n.dot(light)) + 0.14 * math.max(0, n.dot(fill)) + 0.08 * n.y;
        final shine = base.gloss * math.pow(math.max(0, n.dot(half)), 22);
        shades[at] = _shade(base.color, colors.effort, effort, brightness, shine);
      }
      faces.add((start, mesh));
      start += mesh.count;
    }

    // Von hinten nach vorn sortieren: Fächer nach Tiefe statt Vergleichen, das reicht und ist schnell.
    final visible = <int>[];
    final keys = <double>[];
    for (final (first, mesh) in faces) {
      final t = mesh.triangles;
      // Geräte rücken minimal nach hinten, damit Auflageflächen nicht durch den Körper scheinen.
      final bias = identical(mesh, _props) ? 0.05 : 0.0;
      for (var i = 0; i < t.length; i += 3) {
        final a = first + t[i], b = first + t[i + 1], c = first + t[i + 2];
        final ax = positions[a * 2], ay = positions[a * 2 + 1];
        final area =
            (positions[b * 2] - ax) * (positions[c * 2 + 1] - ay) -
            (positions[c * 2] - ax) * (positions[b * 2 + 1] - ay);
        // Bildschirm-y zeigt nach unten: Vorderseiten laufen dort im Uhrzeigersinn.
        if (area >= 0) continue;
        visible
          ..add(a)
          ..add(b)
          ..add(c);
        keys.add((depths[a] + depths[b] + depths[c]) / 3 + bias);
      }
    }
    if (keys.isEmpty) return;
    final order = _backToFront(keys);
    final indices = Uint16List(order.length * 3);
    for (var i = 0; i < order.length; i++) {
      final from = order[i] * 3;
      indices[i * 3] = visible[from];
      indices[i * 3 + 1] = visible[from + 1];
      indices[i * 3 + 2] = visible[from + 2];
    }
    final vertices = ui.Vertices.raw(VertexMode.triangles, positions, colors: shades, indices: indices);
    canvas.drawVertices(vertices, BlendMode.dst, Paint());
    vertices.dispose();
  }

  static Int32List _backToFront(List<double> keys) {
    var near = keys.first, far = keys.first;
    for (final key in keys) {
      near = math.min(near, key);
      far = math.max(far, key);
    }
    const slots = 4096;
    final factor = (slots - 1) / math.max(1e-6, far - near);
    final starts = Int32List(slots + 1);
    int slot(double key) => slots - 1 - ((key - near) * factor).floor();
    for (final key in keys) {
      starts[slot(key) + 1]++;
    }
    for (var i = 0; i < slots; i++) {
      starts[i + 1] += starts[i];
    }
    final order = Int32List(keys.length);
    for (var i = 0; i < keys.length; i++) {
      order[starts[slot(keys[i])]++] = i;
    }
    return order;
  }

  static double _gloss(FigureSurface kind) => switch (kind) {
    FigureSurface.steel => 0.75,
    FigureSurface.iron || FigureSurface.ball => 0.3,
    FigureSurface.frame || FigureSurface.shoe => 0.2,
    FigureSurface.body => 0.1,
    _ => 0.05,
  };

  static int _shade(Color base, Color effort, double value, double brightness, num shine) {
    int channel(double from, double to) {
      final mixed = from + (to - from) * value;
      return ((mixed * brightness + shine).clamp(0.0, 1.0) * 255).round();
    }

    return 0xFF000000 | channel(base.r, effort.r) << 16 | channel(base.g, effort.g) << 8 | channel(base.b, effort.b);
  }
}

/// Kamera auf einer Kugel um die Figur.
final class _Camera {
  _Camera(double turn, double tilt, this.distance, this.center)
    : _ct = math.cos(turn),
      _st = math.sin(turn),
      _cp = math.cos(tilt),
      _sp = math.sin(tilt);

  final double _ct, _st, _cp, _sp;
  final double distance;
  final V3 center;

  /// Bildkoordinaten (vor dem Skalieren) und Abstand zur Kamera.
  (double, double, double) project(double px, double py, double pz) {
    final x = px - center.x, y = py - center.y, z = pz - center.z;
    // Bildrechts zur Blickrichtung aus dem Winkel: von vorn (0°) liegt die rechte Körperseite links im Bild.
    final right = x * _st - z * _ct;
    final toward = x * _ct + z * _st;
    final near = toward * _cp + y * _sp;
    final up = y * _cp - toward * _sp;
    final depth = distance - near;
    return (right / depth, -up / depth, depth);
  }

  /// Richtung aus Kamerakoordinaten (rechts, oben, zum Betrachter) in den Raum.
  V3 world(double right, double up, double near) {
    final toward = near * _cp - up * _sp;
    return V3(right * _st + toward * _ct, near * _sp + up * _cp, -right * _ct + toward * _st);
  }
}

/// Netz mit weichen Normalen als kompakte Felder.
final class _Prepared {
  _Prepared(SurfaceMesh mesh)
    : count = mesh.length,
      points = Float64List.fromList(mesh.points),
      effort = Float64List.fromList(mesh.effort),
      kinds = Uint8List.fromList([for (final kind in mesh.kinds) kind.index]),
      triangles = Uint16List.fromList(mesh.triangles),
      normals = Float64List(mesh.points.length) {
    final p = points, n = normals, t = triangles;
    for (var i = 0; i < t.length; i += 3) {
      final a = t[i] * 3, b = t[i + 1] * 3, c = t[i + 2] * 3;
      final ux = p[b] - p[a], uy = p[b + 1] - p[a + 1], uz = p[b + 2] - p[a + 2];
      final vx = p[c] - p[a], vy = p[c + 1] - p[a + 1], vz = p[c + 2] - p[a + 2];
      final nx = uy * vz - uz * vy, ny = uz * vx - ux * vz, nz = ux * vy - uy * vx;
      for (final k in [a, b, c]) {
        n[k] += nx;
        n[k + 1] += ny;
        n[k + 2] += nz;
      }
    }
    for (var i = 0; i < n.length; i += 3) {
      final length = math.sqrt(n[i] * n[i] + n[i + 1] * n[i + 1] + n[i + 2] * n[i + 2]);
      if (length < 1e-12) continue;
      n[i] /= length;
      n[i + 1] /= length;
      n[i + 2] /= length;
    }
  }

  final int count;
  final Float64List points;
  final Float64List normals;
  final Float64List effort;
  final Uint8List kinds;
  final Uint16List triangles;
}
