import 'dart:math' as math;

import 'gym_shape.dart';
import 'vec3.dart';

/// Ein Arm der Figur. [bend] zeigt zur Beugeseite des Ellbogens (Bizeps), [thumb] zur Daumenseite entlang des Griffs.
final class RigArm {
  const RigArm({
    required this.shoulder,
    required this.elbow,
    required this.wrist,
    required this.grip,
    required this.bend,
    required this.thumb,
    required this.flat,
  });

  final V3 shoulder;
  final V3 elbow;
  final V3 wrist;

  /// Mitte der Handfläche.
  final V3 grip;
  final V3 bend;
  final V3 thumb;

  /// Offene, aufgelegte Hand statt Faust.
  final bool flat;
}

/// Ein Bein der Figur. [front] zeigt zur Knievorderseite, [toe] vom Knöchel zu den Zehen.
final class RigLeg {
  const RigLeg({required this.hip, required this.knee, required this.ankle, required this.front, required this.toe});

  final V3 hip;
  final V3 knee;
  final V3 ankle;
  final V3 front;
  final V3 toe;
}

/// Gliederfigur (etwa 1,75 m) in einer Haltung samt Geräten in den Händen. Rumpf aus Neigung und Krümmung, Arme und
/// Beine entweder über das Ziel der Hand bzw. des Knöchels (inverse Kinematik) oder über Richtungen.
///
/// Seiten: `s = 1` rechts, `s = -1` links.
final class Rig {
  Rig({
    required this.pelvis,
    double lean = 0,
    double yaw = 0,
    double roll = 0,
    this.flex = 0,
    this.side = 0,
    this.twist = 0,
    double head = 0,
    double headTurn = 0,
    this.shrug = 0,
    this.reach = 0,
    Basis? basis,
  }) : base = (basis ?? Basis.upright.turn(yaw)).pitch(lean).roll(roll) {
    var at = pelvis;
    _spine.add(at);
    for (var index = 0; index < _segments; index++) {
      at += basisAt((index + 0.5) / _segments).u * (spine / _segments);
      _spine.add(at);
    }
    chest = basisAt(1);
    top = at;
    final face = chest.pitch(head).turn(headTurn);
    skull = face;
    this.head = top + (chest.u + face.u) * 0.055 + face.u * 0.12 + face.f * 0.015;
  }

  static const spine = 0.46;
  static const upperArm = 0.29;
  static const forearm = 0.25;
  static const hand = 0.08;
  static const thigh = 0.43;
  static const shin = 0.43;
  static const ankleHeight = 0.08;
  static const hipHalf = 0.09;
  static const shoulderHalf = 0.18;
  static const arm = upperArm + forearm + hand;
  static const leg = thigh + shin;
  static const _segments = 6;

  /// Mitte zwischen den Hüftgelenken.
  final V3 pelvis;

  /// Beugung der Wirbelsäule nach vorn, zur rechten Seite und Drehung nach rechts, vom Becken bis zur Schulter (Grad).
  final double flex;
  final double side;
  final double twist;

  /// Schultern angehoben bzw. nach vorn geschoben (Meter).
  final double shrug;
  final double reach;

  final Basis base;
  late final Basis chest;
  late final Basis skull;

  /// Höhe der Schultern auf der Wirbelsäule.
  late final V3 top;
  late final V3 head;
  final _spine = <V3>[];
  final _arms = <int, RigArm>{};
  final _legs = <int, RigLeg>{};

  /// Geräte, die sich mitbewegen.
  final List<GymShape> gear = [];

  /// Größter Abstand, um den ein Ziel außerhalb der Reichweite lag (Meter) – in den Tests nahe null.
  double strain = 0;

  RigArm armAt(int s) => _arms[s]!;
  RigLeg legAt(int s) => _legs[s]!;
  bool get complete => _arms.length == 2 && _legs.length == 2;

  Basis basisAt(double t) => base.pitch(flex * t).roll(side * t).turn(twist * t);

  /// Punkt auf der Wirbelsäule: 0 Becken, 1 Schulterhöhe; darüber hinaus gerade verlängert.
  V3 spineAt(double t) {
    if (t <= 0) return pelvis + base.u * (spine * t);
    if (t >= 1) return top + chest.u * (spine * (t - 1));
    final position = t * _segments;
    final index = position.floor();
    return _spine[index].to(_spine[index + 1], position - index);
  }

  V3 hip(int s) => pelvis + base.r * (hipHalf * s);

  /// Schultergelenk ohne Mitbewegung durch den Arm.
  V3 shoulder(int s) => top + chest.r * (shoulderHalf * s) + chest.u * (shrug - 0.02) + chest.f * reach;

  /// Beim Heben und Vorstrecken des Arms geht das Schulterblatt mit.
  V3 _raised(int s, V3 direction) =>
      shoulder(s) +
      chest.u * (0.05 * math.max(0, direction.dot(chest.u))) +
      chest.f * (0.03 * math.max(0, direction.dot(chest.f)));

  static V3 _middle(V3 root, V3 target, double a, double b, V3 pole) {
    final way = target - root;
    final direction = way.unit;
    final d = way.length.clamp((a - b).abs() + 1e-6, a + b - 1e-6);
    final along = (a * a + d * d - b * b) / (2 * d);
    final off = math.sqrt(math.max(0, a * a - along * along));
    return root + direction * along + pole.across(direction, V3.up) * off;
  }

  /// Hand zum Punkt [grip]; der Ellbogen weicht in Richtung [pole] aus. [handDirection]: abgeknicktes Handgelenk.
  /// [free]: Die Hand greift nichts, das Ziel gibt nur die Richtung vor und darf außer Reichweite liegen.
  void arm3(int s, V3 grip, {required V3 pole, V3? thumb, V3? handDirection, bool flat = false, bool free = false}) {
    final root = _raised(s, (grip - shoulder(s)).unit);
    final target = handDirection == null ? grip : grip - handDirection.unit * hand;
    final lower = handDirection == null ? forearm + hand : forearm;
    final distance = (target - root).length;
    if (!free) strain = math.max(strain, distance - upperArm - lower);
    final elbow = _middle(root, target, upperArm, lower, pole);
    final fore = (target - elbow).unit;
    final wrist = elbow + fore * forearm;
    _arms[s] = RigArm(
      shoulder: root,
      elbow: elbow,
      wrist: wrist,
      grip: wrist + (handDirection?.unit ?? fore) * hand,
      bend: -pole.across((elbow - root).unit, V3.up),
      thumb: (thumb ?? chest.r * -s.toDouble()).unit,
      flat: flat,
    );
  }

  /// Arm über Richtungen: Oberarm entlang [upper], im Ellbogen um [flexion] Grad zur Seite [toward] gebeugt.
  /// [wrist]: Handgelenk um so viele Grad weiter in dieselbe Richtung.
  void armBent(int s, V3 upper, V3 toward, double flexion, {V3? thumb, double wrist = 0}) {
    final u = upper.unit;
    final w = toward.across(u, V3.up);
    final fore = u * cosDeg(flexion) + w * sinDeg(flexion);
    final palm = u * cosDeg(flexion + wrist) + w * sinDeg(flexion + wrist);
    final root = _raised(s, u);
    final elbow = root + u * upperArm;
    final end = elbow + fore * forearm;
    _arms[s] = RigArm(
      shoulder: root,
      elbow: elbow,
      wrist: end,
      grip: end + palm * hand,
      bend: w,
      thumb: (thumb ?? chest.r * -s.toDouble()).unit,
      flat: false,
    );
  }

  /// Griff drehen, ohne die Haltung des Arms zu ändern.
  void turnThumb(int s, V3 thumb) {
    final arm = _arms[s]!;
    _arms[s] = RigArm(
      shoulder: arm.shoulder,
      elbow: arm.elbow,
      wrist: arm.wrist,
      grip: arm.grip,
      bend: arm.bend,
      thumb: thumb.unit,
      flat: arm.flat,
    );
  }

  /// Knöchel zum Punkt [ankle]; das Knie weicht in Richtung [pole] aus.
  void leg3(int s, V3 ankle, {V3? pole, V3? toe}) {
    final root = hip(s);
    strain = math.max(strain, (ankle - root).length - leg);
    final knee = _middle(root, ankle, thigh, shin, pole ?? base.f);
    final end = knee + (ankle - knee).unit * shin;
    _legs[s] = RigLeg(
      hip: root,
      knee: knee,
      ankle: end,
      front: (pole ?? base.f).across((knee - root).unit, base.f),
      toe: (toe ?? V3.forward).unit,
    );
  }

  /// Bein über Richtungen: Oberschenkel entlang [upper], im Knie um [flexion] Grad nach hinten gebeugt.
  void legBent(int s, V3 upper, double flexion, {V3? front, V3? toe}) {
    final u = upper.unit;
    final w = (front ?? base.f).across(u, base.f);
    final lower = u * cosDeg(flexion) - w * sinDeg(flexion);
    final knee = hip(s) + u * thigh;
    _legs[s] = RigLeg(
      hip: hip(s),
      knee: knee,
      ankle: knee + lower * shin,
      front: w,
      // Fuß im rechten Winkel zum Unterschenkel, leicht gestreckt.
      toe: (toe ?? ((w * cosDeg(flexion) + u * sinDeg(flexion)) + lower * 0.25)).unit,
    );
  }

  /// Fuß am Boden (Höhe [y]): Knöchel bei [x]/[z], solange die Sohle flach steht; [heel] hebt die Ferse um den
  /// Fußballen (Grad), [out] dreht die Zehen nach außen.
  void plant(int s, double x, double z, {double y = 0, double heel = 0, double out = 8, V3? pole}) {
    final foot = footAt(s, x, z, y: y, heel: heel, out: out);
    leg3(s, foot.ankle, pole: pole ?? V3(cosDeg(out), 0, s * sinDeg(out)), toe: foot.toe);
  }

  static ({V3 ankle, V3 toe}) footAt(int s, double x, double z, {double y = 0, double heel = 0, double out = 8}) {
    final ahead = V3(cosDeg(out), 0, s * sinDeg(out));
    final ball = V3(x, y, z * s) + ahead * _ball;
    final c = cosDeg(heel);
    final n = sinDeg(heel);
    final ankle = ball + ahead * (-_ball * c + ankleHeight * n) + V3.up * (ankleHeight * c + _ball * n);
    return (ankle: ankle, toe: ahead * c - V3.up * n);
  }

  static const _ball = 0.13;

  void arms(void Function(int s) build) {
    build(-1);
    build(1);
  }

  void legs(void Function(int s) build) {
    build(-1);
    build(1);
  }

  /// Gelenke und Endpunkte für Bildausschnitt und Prüfungen.
  Iterable<V3> get joints sync* {
    yield pelvis;
    yield top;
    yield head;
    for (final arm in _arms.values) {
      yield arm.shoulder;
      yield arm.elbow;
      yield arm.wrist;
      yield arm.grip;
    }
    for (final leg in _legs.values) {
      yield leg.hip;
      yield leg.knee;
      yield leg.ankle;
      yield leg.ankle + leg.toe * 0.16;
    }
  }
}
