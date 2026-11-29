import 'dart:math' as math;

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';

import 'tokens.dart';

/// Animierte Strichfigur zu einer Mobility-Übung ([DrillMotion]). Läuft in Schleife; bei „Bewegung reduzieren“ steht
/// sie in der Haltung, die am längsten gehalten wird. Hervorgehoben ist, wo die Übung wirkt.
class DrillFigure extends StatefulWidget {
  const DrillFigure({super.key, required this.motion, required this.label, this.height = 180});

  final DrillMotion motion;

  /// Beschreibung für Bildschirmleser.
  final String label;
  final double height;

  @override
  State<DrillFigure> createState() => _DrillFigureState();
}

class _DrillFigureState extends State<DrillFigure> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: (widget.motion.cycle * 1000).round()),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      label: widget.label,
      image: true,
      child: ExcludeSemantics(
        child: SizedBox(
          height: widget.height,
          width: double.infinity,
          child: RepaintBoundary(
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, _) => CustomPaint(
                painter: DrillPainter(
                  motion: widget.motion,
                  skeleton: still
                      ? widget.motion.pose(widget.motion.keyPose)
                      : widget.motion.sample(_controller.value * widget.motion.cycle),
                  body: scheme.onSurface,
                  focus: AppPalette.teal,
                  prop: scheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Zeichnet eine [DrillSkeleton] samt Boden und Hilfsmitteln, maßstabsgleich über den ganzen Ablauf.
class DrillPainter extends CustomPainter {
  DrillPainter({
    required this.motion,
    required this.skeleton,
    required this.body,
    required this.focus,
    required this.prop,
  });

  final DrillMotion motion;
  final DrillSkeleton skeleton;
  final Color body;
  final Color focus;
  final Color prop;

  static final _bounds = Expando<Rect>();
  static final _trails = Expando<List<DrillPoint>>();

  /// Bahn von Hand bzw. Fuß über den ganzen Ablauf ([DrillMotion.trail]).
  static List<DrillPoint> trail(DrillMotion motion) => _trails[motion] ??= [
    if (motion.trail case final bone?)
      for (var step = 0; step <= (motion.cycle * 30).ceil(); step++) motion.sample(step / 30).end(bone),
  ];

  /// Ausschnitt über alle Zeitpunkte, damit die Figur beim Bewegen nicht springt.
  static Rect bounds(DrillMotion motion) => _bounds[motion] ??= () {
    var left = double.infinity, right = -double.infinity, bottom = 0.0, top = -double.infinity;
    final steps = (motion.cycle * 20).ceil();
    for (var step = 0; step <= steps; step++) {
      final skeleton = motion.sample(step / 20);
      final r = DrillMotion.headRadius;
      for (final point in [...skeleton.points, (x: skeleton.head.x - r, y: skeleton.head.y - r)]) {
        left = math.min(left, point.x);
        right = math.max(right, point.x);
        bottom = math.min(bottom, point.y);
        top = math.max(top, point.y);
      }
      left = math.min(left, skeleton.head.x - r);
      right = math.max(right, skeleton.head.x + r);
      top = math.max(top, skeleton.head.y + r);
    }
    for (final item in motion.props) {
      if (item.kind == DrillPropKind.backdrop || item.kind == DrillPropKind.mat) continue;
      left = math.min(left, item.x0);
      right = math.max(right, item.x1);
    }
    if (motion.view == DrillView.top) bottom = math.min(bottom, -0.6);
    // Rect in Weltkoordinaten: top = kleinstes y, bottom = größtes y.
    return Rect.fromLTRB(left - 0.12, bottom - 0.04, right + 0.12, math.max(top, 0.6) + 0.08);
  }();

  @override
  void paint(Canvas canvas, Size size) {
    final box = bounds(motion);
    final scale = math.min(size.width / box.width, size.height / box.height);
    final dx = (size.width - box.width * scale) / 2 - box.left * scale;
    final dy = (size.height - box.height * scale) / 2 + box.bottom * scale;
    Offset at(DrillPoint p) => Offset(dx + p.x * scale, dy - p.y * scale);
    final unit = scale;

    final propFill = Paint()..color = prop.withValues(alpha: 0.16);
    final propEdge = Paint()
      ..color = prop.withValues(alpha: 0.45)
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1, unit * 0.012);
    for (final item in motion.props) {
      final rect = Rect.fromPoints(at((x: item.x0, y: item.y0)), at((x: item.x1, y: item.y1)));
      switch (item.kind) {
        case DrillPropKind.backdrop:
          canvas.drawRect(rect, Paint()..color = prop.withValues(alpha: 0.08));
        case DrillPropKind.mat:
          final rounded = RRect.fromRectAndRadius(rect, Radius.circular(unit * 0.06));
          canvas.drawRRect(rounded, Paint()..color = prop.withValues(alpha: 0.1));
          canvas.drawRRect(rounded, propEdge);
        case DrillPropKind.wall || DrillPropKind.box || DrillPropKind.post:
          final rounded = RRect.fromRectAndRadius(rect, Radius.circular(unit * 0.02));
          canvas.drawRRect(rounded, propFill);
          canvas.drawRRect(rounded, propEdge);
      }
    }
    if (motion.view != DrillView.top) {
      final floor = at((x: 0, y: 0)).dy;
      canvas.drawLine(
        Offset(0, floor),
        Offset(size.width, floor),
        Paint()
          ..color = prop.withValues(alpha: 0.5)
          ..strokeWidth = math.max(1, unit * 0.014)
          ..strokeCap = StrokeCap.round,
      );
    }

    final path = trail(motion);
    if (path.isNotEmpty) {
      final dot = Paint()..color = focus.withValues(alpha: 0.35);
      var last = at(path.first);
      canvas.drawCircle(last, unit * 0.012, dot);
      for (final point in path.skip(1)) {
        final next = at(point);
        if ((next - last).distance >= unit * 0.05) {
          canvas.drawCircle(next, unit * 0.012, dot);
          last = next;
        }
      }
    }

    final limb = unit * 0.055;
    Paint stroke(Color color, double width) => Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    // Hinten liegende Glieder heller; wo die Übung wirkt, farbig.
    Color tone(DrillBone bone) {
      final base = motion.focus.contains(bone) ? focus : body;
      return bone.near || motion.wide ? base : Color.lerp(base, prop, 0.55)!.withValues(alpha: 0.7);
    }

    void segment(DrillSegment segment) {
      final width = segment.bone == DrillBone.footNear || segment.bone == DrillBone.footFar ? limb * 0.8 : limb;
      canvas.drawLine(at(segment.from), at(segment.to), stroke(tone(segment.bone), width));
    }

    final far = [
      for (final s in skeleton.segments)
        if (!s.bone.near) s,
    ];
    final near = [
      for (final s in skeleton.segments)
        if (s.bone.near) s,
    ];
    far.forEach(segment);

    // Rumpf als Bogen (Rundung der Wirbelsäule), Kopf als Kreis.
    final spine = Path()
      ..moveTo(at(skeleton.pelvis).dx, at(skeleton.pelvis).dy)
      ..quadraticBezierTo(at(skeleton.chest).dx, at(skeleton.chest).dy, at(skeleton.neck).dx, at(skeleton.neck).dy);
    canvas.drawPath(spine, stroke(tone(DrillBone.torso), limb * 1.6));
    if (motion.wide) {
      // Schulter- und Hüftlinie, wenn beide Seiten nebeneinander zu sehen sind.
      DrillPoint from(DrillBone bone) => skeleton.segments.firstWhere((s) => s.bone == bone).from;
      final width = stroke(tone(DrillBone.torso), limb * 1.2);
      canvas.drawLine(at(from(DrillBone.upperArmFar)), at(from(DrillBone.upperArmNear)), width);
      canvas.drawLine(at(from(DrillBone.thighFar)), at(from(DrillBone.thighNear)), width);
    }
    canvas.drawCircle(at(skeleton.head), DrillMotion.headRadius * unit, Paint()..color = tone(DrillBone.head));

    near.forEach(segment);
    // Gelenkpunkte der vorderen Glieder, damit Knie und Ellbogen lesbar bleiben.
    final joint = Paint()..color = body;
    for (final s in near) {
      if (s.bone == DrillBone.shinNear || s.bone == DrillBone.forearmNear) {
        canvas.drawCircle(at(s.from), limb * 0.55, Paint()..color = tone(s.bone));
      }
    }
    canvas.drawCircle(at(skeleton.pelvis), limb * 0.8, joint..color = tone(DrillBone.torso));
  }

  @override
  bool shouldRepaint(DrillPainter old) =>
      old.skeleton != skeleton || old.body != body || old.focus != focus || old.prop != prop || old.motion != motion;
}
