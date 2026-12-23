import 'dart:math' as math;

import 'figure_rig.dart';
import 'gym_shape.dart';
import 'vec3.dart';

/// Womit die Figur arbeitet.
enum Tool { none, barbell, ez, hex, dumbbell, kettlebell, plate, smith, cable, rope, machine, band }

extension ToolKind on Tool {
  /// Beide Hände an einer gemeinsamen Stange.
  bool get joined => switch (this) {
    Tool.barbell || Tool.ez || Tool.smith => true,
    _ => false,
  };

  bool get pulled => this == Tool.cable || this == Tool.rope || this == Tool.band;
}

/// Gewichte in den Händen, passend zur aktuellen Haltung.
extension HandGear on Rig {
  V3 get _across {
    final way = armAt(1).grip - armAt(-1).grip;
    return way.length < 0.02 ? chest.r : way.unit;
  }

  V3 get handsCenter => armAt(-1).grip.to(armAt(1).grip, 0.5);

  void bar({double half = 0.92, double plate = 0.2, V3? center, V3? axis}) {
    final c = center ?? handsCenter;
    final a = axis ?? _across;
    gear.add(Rod(GymMaterial.steel, c - a * half, c + a * half, 0.014));
    if (plate <= 0) return;
    for (final s in const [-1, 1]) {
      final inner = c + a * (s * (half - 0.2));
      gear
        ..add(Rod(GymMaterial.iron, inner, inner + a * (s * 0.05), plate, sides: 20))
        ..add(Rod(GymMaterial.iron, inner + a * (s * 0.055), inner + a * (s * 0.09), plate * 0.75, sides: 20))
        ..add(Rod(GymMaterial.steel, inner + a * (s * 0.09), inner + a * (s * 0.115), 0.03));
    }
  }

  /// SZ-Stange: kurz und geknickt.
  void ezBar({V3? center, V3? axis, V3? kink}) {
    final c = center ?? handsCenter;
    final a = axis ?? _across;
    final k = (kink ?? V3.up).across(a, V3.up) * 0.03;
    V3 p(double at, double off) => c + a * at + k * off;
    final points = [
      p(-0.6, 0),
      p(-0.24, 0),
      p(-0.15, 1),
      p(-0.06, -0.6),
      p(0.06, -0.6),
      p(0.15, 1),
      p(0.24, 0),
      p(0.6, 0),
    ];
    for (var index = 0; index + 1 < points.length; index++) {
      gear.add(Rod(GymMaterial.steel, points[index], points[index + 1], 0.013));
    }
    for (final s in const [-1.0, 1.0]) {
      gear
        ..add(Rod(GymMaterial.iron, c + a * (s * 0.42), c + a * (s * 0.47), 0.14, sides: 18))
        ..add(Rod(GymMaterial.steel, c + a * (s * 0.47), c + a * (s * 0.5), 0.028));
    }
  }

  void dumbbellAt(V3 center, V3 axis) {
    final a = axis.unit;
    gear.add(Rod(GymMaterial.steel, center - a * 0.08, center + a * 0.08, 0.015));
    for (final s in const [-1.0, 1.0]) {
      gear.add(Rod(GymMaterial.iron, center + a * (s * 0.065), center + a * (s * 0.155), 0.058, sides: 12));
    }
  }

  void dumbbell(int s) => dumbbellAt(armAt(s).grip, armAt(s).thumb);

  /// Kettlebell am Griff [grip]; [down] zeigt vom Griff zur Kugel.
  void kettlebellAt(V3 grip, V3 axis, V3 down) {
    final a = axis.unit * 0.055;
    final d = down.unit;
    gear
      ..add(Rod(GymMaterial.iron, grip - a, grip + a, 0.016))
      ..add(Rod(GymMaterial.iron, grip - a, grip - a * 1.2 + d * 0.09, 0.016))
      ..add(Rod(GymMaterial.iron, grip + a, grip + a * 1.2 + d * 0.09, 0.016))
      ..add(Globe(GymMaterial.iron, grip + d * 0.15, 0.095));
  }

  void kettlebell(int s, [V3 down = const V3(0, -1, 0)]) =>
      kettlebellAt(armAt(s).grip, down.cross(armAt(s).thumb).cross(down), down);

  /// Hantelscheibe um [center] mit der Achse [axis].
  void plateAt(V3 center, V3 axis, {double radius = 0.18}) =>
      gear.add(Rod(GymMaterial.iron, center - axis.unit * 0.02, center + axis.unit * 0.02, radius, sides: 20));

  void handle(int s) {
    final arm = armAt(s);
    gear.add(Rod(GymMaterial.steel, arm.grip - arm.thumb * 0.065, arm.grip + arm.thumb * 0.065, 0.016));
  }

  /// Zug von der Umlenkrolle [from] zum Punkt [to].
  void pull(V3 from, V3 to, {GymMaterial material = GymMaterial.cable}) =>
      gear.add(Rod(material, from, to, material == GymMaterial.band ? 0.012 : 0.007, sides: 5, framed: false));

  /// Gewichte für beide oder eine Hand; [from] ist der Ursprung von Kabel, Band oder Hebelarm.
  void load(Tool tool, {List<int> hands = const [-1, 1], V3 Function(int s)? from, double plate = 0.2, V3? hang}) {
    switch (tool) {
      case Tool.none || Tool.plate || Tool.hex:
        return;
      case Tool.barbell || Tool.smith:
        bar(plate: plate, half: tool == Tool.smith ? 1.0 : 0.92);
      case Tool.ez:
        ezBar();
      case Tool.dumbbell:
        hands.forEach(dumbbell);
      case Tool.kettlebell:
        for (final s in hands) {
          kettlebell(s, hang ?? const V3(0, -1, 0));
        }
      case Tool.cable || Tool.rope || Tool.band:
        final material = tool == Tool.band ? GymMaterial.band : GymMaterial.cable;
        for (final s in hands) {
          if (tool == Tool.cable) handle(s);
          if (tool == Tool.rope) {
            final arm = armAt(s);
            gear.add(Rod(GymMaterial.cable, arm.grip - arm.thumb * 0.07, arm.grip + arm.thumb * 0.06, 0.018));
          }
          if (from != null) pull(from(s), armAt(s).grip, material: material);
        }
      case Tool.machine:
        for (final s in hands) {
          handle(s);
          if (from != null) _lever(from(s), armAt(s).grip + armAt(s).thumb * 0.07);
        }
    }
  }

  /// Hebelarm als Führung fester Länge mit ausfahrender Stange: So bleibt die Bewegung der Hand frei, ohne dass sich
  /// ein Rohr sichtbar dehnt.
  void _lever(V3 pivot, V3 end) {
    final way = end - pivot;
    final sleeve = math.min(0.3, way.length * 0.8);
    gear
      ..add(Rod(GymMaterial.frame, pivot, pivot + way.unit * sleeve, 0.027))
      ..add(Rod(GymMaterial.steel, pivot + way.unit * (sleeve - 0.02), end, 0.016));
  }

  /// Zugstange am Kabel: eine Stange über beide Hände, ein Seil zur Rolle.
  void cableBar(V3 from, {double half = 0.3, V3? center}) {
    final c = center ?? handsCenter;
    gear.add(Rod(GymMaterial.steel, c - _across * half, c + _across * half, 0.014));
    pull(from, c);
  }

  /// Seil am Kabel für beide Hände.
  void ropeFrom(V3 from) {
    final knot = handsCenter + (from - handsCenter).unit * 0.12;
    pull(from, knot);
    for (final s in const [-1, 1]) {
      final grip = armAt(s).grip;
      gear.add(Rod(GymMaterial.cable, knot, grip + (grip - knot).unit * 0.07, 0.015));
    }
  }

  /// Langhantel, deren Ende am Boden bei [pivot] steckt (Landmine).
  void landmine(V3 pivot, V3 end, {double plate = 0.16}) {
    final a = (end - pivot).unit;
    gear
      ..add(Rod(GymMaterial.steel, pivot, end + a * 0.1, 0.018))
      ..add(Rod(GymMaterial.iron, end - a * 0.3, end - a * 0.25, plate, sides: 18));
  }

  /// Fußschlaufe am Kabel.
  void ankleCable(int s, V3 from) {
    final ankle = legAt(s).ankle;
    final up = (legAt(s).knee - ankle).unit;
    gear.add(Rod(GymMaterial.pad, ankle + up * 0.02, ankle + up * 0.08, 0.052, sides: 12));
    pull(from, ankle + up * 0.05);
  }
}

/// Feste Geräte.
abstract final class Gym {
  /// Polster entlang [along] (Länge) mit der Oberseite in Richtung [top].
  static Slab pad(V3 center, V3 along, V3 top, {double length = 0.8, double width = 0.28, double thick = 0.07}) {
    final a = along.unit;
    final n = top.across(a, V3.up);
    return Slab(GymMaterial.pad, center, a * (length / 2), n * (thick / 2), a.cross(n) * (width / 2));
  }

  static List<GymShape> _feet(double x0, double x1, double height, double z) => [
    for (final x in [x0, x1]) ...[
      Rod(GymMaterial.frame, V3(x, 0.02, z), V3(x, height, z), 0.022),
      Rod(GymMaterial.frame, V3(x, 0.02, z - 0.2), V3(x, 0.02, z + 0.2), 0.022),
    ],
    Rod(GymMaterial.frame, V3(x0, height - 0.03, z), V3(x1, height - 0.03, z), 0.022),
  ];

  /// Flachbank längs; Oberkante bei [height].
  static List<GymShape> bench({double x0 = -0.92, double x1 = 0.2, double height = 0.45, double z = 0}) => [
    pad(V3((x0 + x1) / 2, height - 0.035, z), V3.forward, V3.up, length: x1 - x0),
    ..._feet(x0 + 0.12, x1 - 0.12, height - 0.05, z),
  ];

  /// Bank quer zur Figur (für Dips, Hüftstoß, Bulgarische Kniebeuge).
  static List<GymShape> crossBench(double x, {double height = 0.45, double depth = 0.3, double half = 0.5}) => [
    Slab.box(GymMaterial.pad, V3(x, height - 0.035, 0), depth, 0.07, half * 2),
    for (final s in const [-1, 1]) ...[
      Rod(GymMaterial.frame, V3(x, 0.02, s * (half - 0.12)), V3(x, height - 0.06, s * (half - 0.12)), 0.022),
      Rod(GymMaterial.frame, V3(x - 0.16, 0.02, s * (half - 0.12)), V3(x + 0.16, 0.02, s * (half - 0.12)), 0.022),
    ],
  ];

  /// Sitz mit Lehne im Winkel [incline] (0 flach, 90 aufrecht); die Figur sitzt mit dem Becken bei x = 0.
  static List<GymShape> seat(double incline, {double height = 0.45, bool back = true, double length = 0.8}) {
    final along = V3(-cosDeg(incline), sinDeg(incline), 0);
    final front = V3(sinDeg(incline), cosDeg(incline), 0);
    return [
      pad(V3(0.12, height - 0.035, 0), V3.forward, V3.up, length: 0.42),
      if (back) pad(V3(0, height + 0.11, 0) + along * (length / 2) - front * 0.155, along, front, length: length),
      ..._feet(-0.1, 0.24, height - 0.05, 0),
      if (back && incline < 80)
        Rod(
          GymMaterial.frame,
          V3(0, height + 0.11, 0) + along * (length * 0.7) - front * 0.19,
          V3(-cosDeg(incline) * length * 0.7 - 0.1, 0.02, 0),
          0.022,
        ),
    ];
  }

  /// Kabelturm mit der Rolle bei [pulley]; die Säule steht dahinter in Richtung [away].
  static List<GymShape> tower(V3 pulley, V3 away) {
    final a = V3(away.x, 0, away.z).unit;
    final foot = V3(pulley.x, 0, pulley.z) + a * 0.09;
    return [
      Rod(GymMaterial.frame, foot, foot + V3.up * 2.15, 0.035, framed: false),
      Rod(GymMaterial.steel, foot + a * 0.12, foot + a * 0.12 + V3.up * 2.1, 0.012, framed: false),
      Slab(
        GymMaterial.iron,
        foot + a * 0.12 + V3.up * 0.4,
        a * 0.05,
        const V3(0, 0.32, 0),
        a.cross(V3.up) * 0.11,
        framed: false,
      ),
      Globe(GymMaterial.steel, pulley, 0.035, framed: false),
    ];
  }

  /// Gewichtsblock einer Maschine bei [x]/[z].
  static List<GymShape> stack(double x, [double z = 0]) => [
    Slab.box(GymMaterial.iron, V3(x, 0.45, z), 0.16, 0.8, 0.3, framed: false),
    for (final s in const [-1, 1])
      Rod(GymMaterial.frame, V3(x, 0, z + s * 0.19), V3(x, 1.55, z + s * 0.19), 0.025, framed: false),
    Rod(GymMaterial.frame, V3(x, 1.55, z - 0.19), V3(x, 1.55, z + 0.19), 0.025, framed: false),
  ];

  /// Führungsschienen der Multipresse; die Stange läuft bei [x].
  static List<GymShape> rails(double x) => [
    for (final s in const [-1, 1]) ...[
      Rod(GymMaterial.frame, V3(x, 0, s * 0.68), V3(x, 2.15, s * 0.68), 0.022, framed: false),
      Rod(GymMaterial.frame, V3(x - 0.35, 0.02, s * 0.68), V3(x + 0.35, 0.02, s * 0.68), 0.025, framed: false),
    ],
  ];

  /// Klimmzugstange in der Höhe [height].
  static List<GymShape> pullupBar(double height, {double x = 0}) => [
    Rod(GymMaterial.steel, V3(x, height, -0.75), V3(x, height, 0.75), 0.017),
    for (final s in const [-1, 1]) ...[
      Rod(GymMaterial.frame, V3(x, 0, s * 0.75), V3(x, height + 0.03, s * 0.75), 0.025),
      Rod(GymMaterial.frame, V3(x - 0.3, 0.02, s * 0.75), V3(x + 0.3, 0.02, s * 0.75), 0.025),
    ],
  ];

  static GymShape box(double x, double height, {double depth = 0.4, double width = 0.6, double z = 0}) =>
      Slab.box(GymMaterial.wood, V3(x, height / 2, z), depth, height, width);

  static GymShape mat(double x0, double x1, {double width = 0.62}) =>
      Slab.box(GymMaterial.pad, V3((x0 + x1) / 2, 0.006, 0), x1 - x0, 0.012, width);

  /// Querrolle eines Geräts bei [center].
  static Rod roller(V3 center, {double half = 0.2, double radius = 0.05, V3 axis = V3.right}) =>
      Rod(GymMaterial.pad, center - axis * half, center + axis * half, radius, sides: 14);

  static V3 circle(V3 center, double radius, double degrees) =>
      center + V3(cosDeg(degrees), sinDeg(degrees), 0) * radius;

  static double angle(V3 from, V3 to) => math.atan2(to.y - from.y, to.x - from.x) * 180 / math.pi;
}

/// Hex-Stange: Rahmen um den Körper, Griffe seitlich.
extension HexBar on Rig {
  void hexBar() {
    final c = handsCenter;
    V3 p(double x, double z) => c + V3(x, 0, z);
    final z = (armAt(1).grip.z - armAt(-1).grip.z) / 2;
    final ring = [p(0.32, -0.16), p(0.32, 0.16), p(0, z + 0.14), p(-0.32, 0.16), p(-0.32, -0.16), p(0, -z - 0.14)];
    for (var index = 0; index < ring.length; index++) {
      gear.add(Rod(GymMaterial.steel, ring[index], ring[(index + 1) % ring.length], 0.016));
    }
    for (final s in const [-1.0, 1.0]) {
      gear
        ..add(Rod(GymMaterial.steel, p(-0.16, s * z), p(0.16, s * z), 0.015))
        ..add(Rod(GymMaterial.steel, p(0, s * (z + 0.14)), p(0, s * (z + 0.42)), 0.02))
        ..add(Rod(GymMaterial.iron, p(0, s * (z + 0.24)), p(0, s * (z + 0.31)), 0.2, sides: 20));
    }
  }
}
