import 'dart:math' as math;

import 'mobility.dart';

/// Blickrichtung auf die Figur. `side`: von der Seite, Blick nach rechts, Boden bei y = 0. `front`: von vorne,
/// „nah“ ist die rechte Bildseite. `top`: von oben auf eine liegende Figur, ohne Boden.
enum DrillView { side, front, top }

/// Ein Punkt in Körpermaßen (stehende Figur etwa 1,65 hoch), y nach oben.
typedef DrillPoint = ({double x, double y});

/// Arm oder Bein in einem Schlüsselbild: Endpunkt (Hand bzw. Knöchel) und wahlweise das Mittelgelenk (Ellbogen bzw.
/// Knie). Ohne Mittelgelenk wird es mit inverser Kinematik bei fester Gliedlänge berechnet – so bleiben Füße und
/// Hände beim Bewegen dort, wo sie aufliegen. Mit Mittelgelenk sind die Längen frei (Verkürzung in die Tiefe).
final class DrillLimb {
  const DrillLimb(this.x, this.y, {this.midX, this.midY});

  final double x;
  final double y;
  final double? midX;
  final double? midY;

  bool get explicit => midX != null;
}

/// Eine Haltung. Winkel in Grad, absolut: 0 zeigt nach unten, 90 nach vorne (rechts), 180 nach oben, −90 nach
/// hinten.
final class DrillPose {
  const DrillPose({
    required this.px,
    required this.py,
    required this.torso,
    this.head,
    this.curve = 0,
    this.spineScale = 1,
    required this.handNear,
    required this.handFar,
    required this.footNear,
    required this.footFar,
    this.toeNear = 90,
    this.toeFar = 90,
  });

  /// Becken.
  final double px;
  final double py;

  /// Richtung Becken → Schultern.
  final double torso;

  /// Richtung Hals → Kopf; ohne Angabe wie der Rumpf.
  final double? head;

  /// Rundung der Wirbelsäule: positiv zur Rückenseite (Katzenbuckel), negativ zur Bauchseite (durchhängen).
  final double curve;

  /// Verkürzung des Rumpfs (aufrechter Oberkörper von oben gesehen).
  final double spineScale;

  final DrillLimb handNear;
  final DrillLimb handFar;
  final DrillLimb footNear;
  final DrillLimb footFar;

  /// Richtung Knöchel → Zehen.
  final double toeNear;
  final double toeFar;
}

final class DrillFrame {
  const DrillFrame(this.pose, {this.hold = 0});

  final DrillPose pose;

  /// Sekunden, die die Haltung stehen bleibt.
  final double hold;
}

/// Hilfsmittel im Bild, in Körpermaßen.
enum DrillPropKind {
  /// Wand oder Sofa als Fläche ([x0]–[x1], bis [y1]).
  wall,

  /// Bank oder Kasten.
  box,

  /// Türrahmen oder Stange, hinter der Figur.
  post,

  /// Wand hinter der Figur (Blick von vorne).
  backdrop,

  /// Matte unter einer liegenden Figur (Blick von oben).
  mat,
}

final class DrillProp {
  const DrillProp(this.kind, {required this.x0, required this.x1, this.y0 = 0, required this.y1});

  final DrillPropKind kind;
  final double x0;
  final double x1;
  final double y0;
  final double y1;
}

enum DrillBone {
  torso,
  head,
  upperArmNear,
  forearmNear,
  upperArmFar,
  forearmFar,
  thighNear,
  shinNear,
  footNear,
  thighFar,
  shinFar,
  footFar;

  bool get near => switch (this) {
    upperArmFar || forearmFar || thighFar || shinFar || footFar => false,
    _ => true,
  };
}

/// Ein gezeichnetes Glied.
final class DrillSegment {
  const DrillSegment(this.bone, this.from, this.to);

  final DrillBone bone;
  final DrillPoint from;
  final DrillPoint to;
}

/// Berechnete Figur zu einem Zeitpunkt.
final class DrillSkeleton {
  const DrillSkeleton({
    required this.segments,
    required this.pelvis,
    required this.chest,
    required this.neck,
    required this.head,
  });

  /// Gliedmaßen (ohne Rumpf und Kopf), in Zeichenreihenfolge: hinten zuerst.
  final List<DrillSegment> segments;
  final DrillPoint pelvis;

  /// Kontrollpunkt der Wirbelsäule (Bézier zwischen Becken und Hals).
  final DrillPoint chest;
  final DrillPoint neck;

  /// Kopfmitte; Radius [DrillMotion.headRadius].
  final DrillPoint head;

  /// Endpunkt eines Glieds (Hand, Knöchel, Zehen).
  DrillPoint end(DrillBone bone) => segments.firstWhere((segment) => segment.bone == bone).to;

  Iterable<DrillPoint> get points sync* {
    yield pelvis;
    yield neck;
    for (final segment in segments) {
      yield segment.from;
      yield segment.to;
    }
  }
}

/// Bewegungsablauf einer Mobility-Übung als Strichfigur: Schlüsselbilder, die im Kreis durchlaufen werden (vom
/// letzten zurück zum ersten). Reine Geometrie, gezeichnet wird in `lib/ui/drill_figure.dart`.
final class DrillMotion {
  const DrillMotion({
    this.view = DrillView.side,
    required this.frames,
    this.move = 1.2,
    this.props = const [],
    this.focus = const {},
    this.kneeBend = 1,
    this.elbowBendNear = -1,
    this.elbowBendFar = -1,
    this.kneeBendFar,
    this.trail,
    this.caption,
    bool? wide,
  }) : wide = wide ?? view == DrillView.front;

  final DrillView view;
  final List<DrillFrame> frames;

  /// Sekunden je Übergang.
  final double move;
  final List<DrillProp> props;

  /// Glieder, in denen die Übung wirkt (farbig hervorgehoben).
  final Set<DrillBone> focus;

  /// Beugerichtung der Knie bzw. Ellbogen für die inverse Kinematik: 1 gegen, −1 im Uhrzeigersinn.
  final int kneeBend;
  final int? kneeBendFar;
  final int elbowBendNear;
  final int elbowBendFar;

  /// Hinweis zur Blickrichtung, wenn nicht von der Seite.
  final String? caption;

  /// Glied, dessen Endpunkt (Hand bzw. Knöchel) als Bahn gestrichelt gezeigt wird.
  final DrillBone? trail;

  /// Hüften und Schultern nebeneinander (Blick von vorne oder von oben auf eine sitzende Figur); sonst
  /// hintereinander.
  final bool wide;

  // Körpermaße.
  static const spine = 0.5;
  static const neckLength = 0.04;
  static const headOffset = 0.13;
  static const headRadius = 0.1;
  static const upperArm = 0.29;
  static const forearm = 0.33;
  static const thigh = 0.44;
  static const shin = 0.43;
  static const hipHalf = 0.09;
  static const shoulderHalf = 0.17;

  double get cycle => frames.fold(0.0, (sum, frame) => sum + frame.hold + move);

  /// Schlüsselbild, das am längsten gehalten wird (Standbild ohne Animation).
  DrillPose get keyPose => frames.reduce((a, b) => b.hold > a.hold ? b : a).pose;

  /// Figur zum Zeitpunkt [seconds] (wiederholt sich nach [cycle]).
  DrillSkeleton sample(double seconds) {
    var t = seconds % cycle;
    for (final (index, frame) in frames.indexed) {
      if (t < frame.hold) return pose(frame.pose);
      t -= frame.hold;
      if (t < move) {
        final next = frames[(index + 1) % frames.length].pose;
        return pose(_blend(frame.pose, next, _ease(t / move)));
      }
      t -= move;
    }
    return pose(frames.first.pose);
  }

  static double _ease(double u) => u * u * (3 - 2 * u);

  static double _lerp(double a, double b, double u) => a + (b - a) * u;

  static double? _lerpOpt(double? a, double? b, double u) => a == null || b == null ? null : _lerp(a, b, u);

  /// Füße heben beim Umsetzen kurz ab, statt über den Boden zu rutschen.
  DrillLimb _limb(DrillLimb a, DrillLimb b, double u, {bool foot = false}) {
    var y = _lerp(a.y, b.y, u);
    if (foot && view == DrillView.side && (b.x - a.x).abs() > 0.12 && a.y < 0.15 && b.y < 0.15) {
      y += 0.09 * math.sin(math.pi * u);
    }
    return DrillLimb(_lerp(a.x, b.x, u), y, midX: _lerpOpt(a.midX, b.midX, u), midY: _lerpOpt(a.midY, b.midY, u));
  }

  DrillPose _blend(DrillPose a, DrillPose b, double u) => DrillPose(
    px: _lerp(a.px, b.px, u),
    py: _lerp(a.py, b.py, u),
    torso: _lerp(a.torso, b.torso, u),
    head: _lerp(a.head ?? a.torso, b.head ?? b.torso, u),
    curve: _lerp(a.curve, b.curve, u),
    spineScale: _lerp(a.spineScale, b.spineScale, u),
    handNear: _limb(a.handNear, b.handNear, u),
    handFar: _limb(a.handFar, b.handFar, u),
    footNear: _limb(a.footNear, b.footNear, u, foot: true),
    footFar: _limb(a.footFar, b.footFar, u, foot: true),
    toeNear: _lerp(a.toeNear, b.toeNear, u),
    toeFar: _lerp(a.toeFar, b.toeFar, u),
  );

  static DrillPoint direction(double degrees) {
    final radians = degrees * math.pi / 180;
    return (x: math.sin(radians), y: -math.cos(radians));
  }

  static DrillPoint _add(DrillPoint p, DrillPoint d, [double length = 1]) =>
      (x: p.x + d.x * length, y: p.y + d.y * length);

  static double distance(DrillPoint a, DrillPoint b) => math.sqrt(math.pow(a.x - b.x, 2) + math.pow(a.y - b.y, 2));

  /// Mittelgelenk zweier Glieder [a] und [b] von [root] zu [target]; ist das Ziel zu weit, wird gestreckt.
  static DrillPoint solve(DrillPoint root, DrillPoint target, double a, double b, int bend) {
    final dx = target.x - root.x;
    final dy = target.y - root.y;
    final d = math.sqrt(dx * dx + dy * dy).clamp((a - b).abs() + 1e-6, a + b - 1e-6);
    final base = math.atan2(dy, dx);
    final cosine = ((a * a + d * d - b * b) / (2 * a * d)).clamp(-1.0, 1.0);
    final angle = base + bend * math.acos(cosine);
    return (x: root.x + a * math.cos(angle), y: root.y + a * math.sin(angle));
  }

  /// Figur für eine feste Haltung.
  DrillSkeleton pose(DrillPose pose) {
    final pelvis = (x: pose.px, y: pose.py);
    final up = direction(pose.torso);
    final length = pose.spineScale;
    final neck = _add(pelvis, up, (spine + neckLength) * length);
    final shoulder = _add(pelvis, up, spine * length);
    final side = direction(pose.torso - 90);
    final front = wide;
    final hipNear = front ? _add(pelvis, side, hipHalf) : pelvis;
    final hipFar = front ? _add(pelvis, side, -hipHalf) : pelvis;
    final shoulderNear = front ? _add(shoulder, side, shoulderHalf) : shoulder;
    final shoulderFar = front ? _add(shoulder, side, -shoulderHalf) : shoulder;
    final head = _add(neck, direction(pose.head ?? pose.torso), headOffset * length);
    // Kontrollpunkt der Wirbelsäule: Mitte, senkrecht zum Rumpf verschoben.
    final normal = direction(pose.torso - 90);
    final chest = _add(_add(pelvis, up, spine * length / 2), normal, -pose.curve * 0.3);

    DrillPoint end(DrillLimb limb) => (x: limb.x, y: limb.y);
    DrillPoint mid(DrillLimb limb, DrillPoint root, double a, double b, int bend) =>
        limb.explicit ? (x: limb.midX!, y: limb.midY!) : solve(root, end(limb), a, b, bend);

    final kneeNear = mid(pose.footNear, hipNear, thigh, shin, kneeBend);
    final kneeFar = mid(pose.footFar, hipFar, thigh, shin, kneeBendFar ?? kneeBend);
    final elbowNear = mid(pose.handNear, shoulderNear, upperArm, forearm, elbowBendNear);
    final elbowFar = mid(pose.handFar, shoulderFar, upperArm, forearm, elbowBendFar);
    final footLength = view == DrillView.front ? 0.07 : 0.15;
    final heelLength = view == DrillView.front ? 0.0 : 0.04;
    DrillSegment foot(DrillBone bone, DrillLimb ankle, double angle) {
      final d = direction(angle);
      return DrillSegment(bone, _add(end(ankle), d, -heelLength), _add(end(ankle), d, footLength));
    }

    return DrillSkeleton(
      pelvis: pelvis,
      chest: chest,
      neck: neck,
      head: head,
      segments: [
        DrillSegment(DrillBone.thighFar, hipFar, kneeFar),
        DrillSegment(DrillBone.shinFar, kneeFar, end(pose.footFar)),
        foot(DrillBone.footFar, pose.footFar, pose.toeFar),
        DrillSegment(DrillBone.upperArmFar, shoulderFar, elbowFar),
        DrillSegment(DrillBone.forearmFar, elbowFar, end(pose.handFar)),
        DrillSegment(DrillBone.thighNear, hipNear, kneeNear),
        DrillSegment(DrillBone.shinNear, kneeNear, end(pose.footNear)),
        foot(DrillBone.footNear, pose.footNear, pose.toeNear),
        DrillSegment(DrillBone.upperArmNear, shoulderNear, elbowNear),
        DrillSegment(DrillBone.forearmNear, elbowNear, end(pose.handNear)),
      ],
    );
  }
}

/// Bewegungsabläufe zu allen Übungen aus `MobilityLibrary` (eigene Darstellung).
abstract final class DrillMotions {
  static DrillMotion? of(MobilityDrill drill) => all[drill.id];

  static const _stand = DrillLimb(0, 0.035);

  // dart format off
  static const all = <String, DrillMotion>{
    // Ausfallschritt vor der Wand, vorderes Knie schiebt zur Wand, Ferse bleibt unten.
    'knee_to_wall_rocks': DrillMotion(
      move: 1.0,
      props: [DrillProp(DrillPropKind.wall, x0: 0.5, x1: 0.64, y1: 1.9)],
      focus: {DrillBone.shinNear, DrillBone.footNear},
      frames: [
        DrillFrame(hold: 0.3, DrillPose(px: -0.12, py: 0.82, torso: 172, handNear: DrillLimb(0.49, 1.15), handFar: DrillLimb(0.49, 1.12), footNear: DrillLimb(0.2, 0.035), footFar: DrillLimb(-0.58, 0.1), toeFar: 65)),
        DrillFrame(hold: 0.5, DrillPose(px: 0.04, py: 0.7, torso: 176, handNear: DrillLimb(0.49, 1.1), handFar: DrillLimb(0.49, 1.07), footNear: DrillLimb(0.2, 0.035), footFar: DrillLimb(-0.58, 0.1), toeFar: 65)),
      ],
    ),
    // Hände an der Wand, hinteres Bein gestreckt, Ferse am Boden.
    'calf_wall_stretch': DrillMotion(
      move: 1.4,
      props: [DrillProp(DrillPropKind.wall, x0: 0.48, x1: 0.62, y1: 1.9)],
      focus: {DrillBone.shinNear},
      frames: [
        DrillFrame(hold: 0.6, DrillPose(px: 0, py: 0.89, torso: 176, handNear: DrillLimb(0.47, 1.3), handFar: DrillLimb(0.47, 1.27), footNear: _stand, footFar: DrillLimb(0.1, 0.035))),
        DrillFrame(hold: 2.5, DrillPose(px: -0.06, py: 0.74, torso: 155, handNear: DrillLimb(0.47, 1.2), handFar: DrillLimb(0.47, 1.17), footNear: DrillLimb(-0.56, 0.035), footFar: DrillLimb(0.12, 0.035))),
      ],
    ),
    // Auf einem Bein, der freie Fuß kreist.
    'ankle_circles': DrillMotion(
      move: 0.45,
      props: [DrillProp(DrillPropKind.wall, x0: 0.42, x1: 0.56, y1: 1.9)],
      focus: {DrillBone.footNear},
      frames: [
        DrillFrame(DrillPose(px: 0, py: 0.89, torso: 180, handNear: DrillLimb(0.41, 1.05), handFar: DrillLimb(0.05, 0.8), footNear: DrillLimb(0.2, 0.27), footFar: _stand, toeNear: 90)),
        DrillFrame(DrillPose(px: 0, py: 0.89, torso: 180, handNear: DrillLimb(0.41, 1.05), handFar: DrillLimb(0.05, 0.8), footNear: DrillLimb(0.22, 0.29), footFar: _stand, toeNear: 135)),
        DrillFrame(DrillPose(px: 0, py: 0.89, torso: 180, handNear: DrillLimb(0.41, 1.05), handFar: DrillLimb(0.05, 0.8), footNear: DrillLimb(0.2, 0.31), footFar: _stand, toeNear: 90)),
        DrillFrame(DrillPose(px: 0, py: 0.89, torso: 180, handNear: DrillLimb(0.41, 1.05), handFar: DrillLimb(0.05, 0.8), footNear: DrillLimb(0.18, 0.29), footFar: _stand, toeNear: 40)),
      ],
    ),
    // Tiefer Ausfallschritt, Hände innen am vorderen Fuß, ein Arm dreht zur Decke.
    'world_greatest': DrillMotion(
      move: 1.1,
      trail: DrillBone.forearmNear,
      focus: {DrillBone.thighFar, DrillBone.upperArmNear},
      frames: [
        DrillFrame(hold: 0.4, DrillPose(px: 0, py: 0.42, torso: 116, head: 105, handNear: DrillLimb(0.4, 0.03), handFar: DrillLimb(0.36, 0.03), footNear: DrillLimb(0.45, 0.035), footFar: DrillLimb(-0.72, 0.1), toeFar: 60)),
        DrillFrame(hold: 0.9, DrillPose(px: 0, py: 0.4, torso: 126, head: 160, handNear: DrillLimb(0.45, 1.24), handFar: DrillLimb(0.38, 0.08), footNear: DrillLimb(0.45, 0.035), footFar: DrillLimb(-0.72, 0.1), toeFar: 60)),
      ],
    ),
    // Halbknien, Becken schiebt nach vorne, Oberkörper aufrecht, Hände an der Hüfte.
    'half_kneeling_hip_flexor': DrillMotion(
      move: 1.5,
      focus: {DrillBone.thighNear},
      frames: [
        DrillFrame(hold: 0.6, DrillPose(px: 0, py: 0.49, torso: 179, handNear: DrillLimb(0.05, 0.58), handFar: DrillLimb(0.05, 0.58), footNear: DrillLimb(-0.43, 0.06), footFar: DrillLimb(0.45, 0.035), toeNear: -90)),
        DrillFrame(hold: 2.5, DrillPose(px: 0.12, py: 0.46, torso: 184, handNear: DrillLimb(0.16, 0.55), handFar: DrillLimb(0.16, 0.55), footNear: DrillLimb(-0.43, 0.06), footFar: DrillLimb(0.45, 0.035), toeNear: -90)),
      ],
    ),
    // Knie an der Wand, Schienbein an der Wand hoch, Oberkörper richtet sich auf.
    'couch_stretch': DrillMotion(
      move: 1.6,
      props: [DrillProp(DrillPropKind.wall, x0: -0.66, x1: -0.52, y1: 1.9)],
      focus: {DrillBone.thighNear},
      frames: [
        DrillFrame(hold: 0.6, DrillPose(px: -0.12, py: 0.45, torso: 140, head: 120, handNear: DrillLimb(0.32, 0.4), handFar: DrillLimb(0.3, 0.4), footNear: DrillLimb(-0.47, 0.47), footFar: DrillLimb(0.38, 0.035), toeNear: 180)),
        DrillFrame(hold: 2.5, DrillPose(px: -0.16, py: 0.46, torso: 178, handNear: DrillLimb(0.15, 0.5), handFar: DrillLimb(0.13, 0.5), footNear: DrillLimb(-0.47, 0.47), footFar: DrillLimb(0.38, 0.035), toeNear: 180)),
      ],
    ),
    // Stehend an der Wand, das gestreckte Bein schwingt vor und zurück.
    'leg_swings': DrillMotion(
      move: 0.4,
      props: [DrillProp(DrillPropKind.post, x0: -0.03, x1: 0.09, y1: 1.9)],
      focus: {DrillBone.thighNear},
      trail: DrillBone.shinNear,
      frames: [
        DrillFrame(DrillPose(px: 0, py: 0.9, torso: 184, handNear: DrillLimb(-0.2, 0.82), handFar: DrillLimb(0.07, 1.0), footNear: DrillLimb(0.745, 0.47, midX: 0.38, midY: 0.68), footFar: _stand, toeNear: 150)),
        DrillFrame(DrillPose(px: 0, py: 0.9, torso: 180, handNear: DrillLimb(0.02, 0.78), handFar: DrillLimb(0.07, 1.0), footNear: DrillLimb(0.3, 0.11, midX: 0.15, midY: 0.48), footFar: _stand, toeNear: 110)),
        DrillFrame(DrillPose(px: 0, py: 0.9, torso: 178, handNear: DrillLimb(0.2, 0.82), handFar: DrillLimb(0.07, 1.0), footNear: DrillLimb(-0.49, 0.2, midX: -0.25, midY: 0.54), footFar: _stand, toeNear: 50)),
        DrillFrame(DrillPose(px: 0, py: 0.9, torso: 180, handNear: DrillLimb(0.02, 0.78), handFar: DrillLimb(0.07, 1.0), footNear: DrillLimb(0.3, 0.11, midX: 0.15, midY: 0.48), footFar: _stand, toeNear: 110)),
      ],
    ),
    // Ferse vor, Zehen hoch, Hüfte nach hinten, Hände streichen zum Boden.
    'hamstring_sweeps': DrillMotion(
      move: 0.9,
      focus: {DrillBone.thighNear},
      frames: [
        DrillFrame(hold: 0.3, DrillPose(px: 0, py: 0.9, torso: 180, handNear: DrillLimb(0.04, 0.8), handFar: DrillLimb(0.02, 0.8), footNear: _stand, footFar: DrillLimb(0.02, 0.035))),
        DrillFrame(DrillPose(px: -0.12, py: 0.78, torso: 140, head: 135, handNear: DrillLimb(0.3, 0.6), handFar: DrillLimb(0.28, 0.6), footNear: DrillLimb(0.4, 0.06), footFar: DrillLimb(-0.05, 0.035), toeNear: 150)),
        DrillFrame(hold: 0.4, DrillPose(px: -0.16, py: 0.74, torso: 105, head: 100, handNear: DrillLimb(0.42, 0.27), handFar: DrillLimb(0.4, 0.27), footNear: DrillLimb(0.4, 0.06), footFar: DrillLimb(-0.05, 0.035), toeNear: 150)),
      ],
    ),
    // Sitzend, ein Bein gestreckt, das andere seitlich angewinkelt, aus der Hüfte nach vorne neigen.
    'seated_hamstring': DrillMotion(
      move: 1.6,
      focus: {DrillBone.thighNear},
      frames: [
        DrillFrame(hold: 0.6, DrillPose(px: 0, py: 0.1, torso: 178, handNear: DrillLimb(0.32, 0.12), handFar: DrillLimb(0.3, 0.12), footNear: DrillLimb(0.86, 0.06), footFar: DrillLimb(0.22, 0.07, midX: 0.4, midY: 0.06), toeNear: 165, toeFar: 120)),
        DrillFrame(hold: 2.5, DrillPose(px: 0, py: 0.1, torso: 122, head: 112, handNear: DrillLimb(0.72, 0.1), handFar: DrillLimb(0.68, 0.12), footNear: DrillLimb(0.86, 0.06), footFar: DrillLimb(0.22, 0.07, midX: 0.4, midY: 0.06), toeNear: 165, toeFar: 120)),
      ],
    ),
    // Von oben: sitzend in 90/90 (ein Bein vorne, eines seitlich), die Knie kippen zur anderen Seite.
    'ninety_ninety': DrillMotion(
      view: DrillView.top,
      caption: 'Ansicht von oben',
      wide: true,
      move: 0.8,
      props: [DrillProp(DrillPropKind.mat, x0: -0.8, x1: 0.8, y0: -0.6, y1: 0.68)],
      focus: {DrillBone.thighNear, DrillBone.thighFar},
      frames: [
        DrillFrame(hold: 0.8, DrillPose(px: 0, py: 0, torso: 180, spineScale: 0.15, handNear: DrillLimb(-0.1, 0.16, midX: 0.2, midY: 0.12), handFar: DrillLimb(0.1, 0.16, midX: -0.2, midY: 0.12), footNear: DrillLimb(-0.3, 0.46, midX: 0.12, midY: 0.44), footFar: DrillLimb(-0.53, -0.43, midX: -0.53, midY: 0.0), toeNear: 180, toeFar: 180)),
        DrillFrame(DrillPose(px: 0, py: 0, torso: 180, spineScale: 0.15, handNear: DrillLimb(-0.1, 0.16, midX: 0.2, midY: 0.12), handFar: DrillLimb(0.1, 0.16, midX: -0.2, midY: 0.12), footNear: DrillLimb(0.1, 0.45, midX: 0.32, midY: 0.26), footFar: DrillLimb(-0.1, 0.45, midX: -0.32, midY: 0.26), toeNear: 180, toeFar: 180)),
        DrillFrame(hold: 0.8, DrillPose(px: 0, py: 0, torso: 180, spineScale: 0.15, handNear: DrillLimb(-0.1, 0.16, midX: 0.2, midY: 0.12), handFar: DrillLimb(0.1, 0.16, midX: -0.2, midY: 0.12), footNear: DrillLimb(0.53, -0.43, midX: 0.53, midY: 0.0), footFar: DrillLimb(0.3, 0.46, midX: -0.12, midY: 0.44), toeNear: 180, toeFar: 180)),
        DrillFrame(DrillPose(px: 0, py: 0, torso: 180, spineScale: 0.15, handNear: DrillLimb(-0.1, 0.16, midX: 0.2, midY: 0.12), handFar: DrillLimb(0.1, 0.16, midX: -0.2, midY: 0.12), footNear: DrillLimb(0.1, 0.45, midX: 0.32, midY: 0.26), footFar: DrillLimb(-0.1, 0.45, midX: -0.32, midY: 0.26), toeNear: 180, toeFar: 180)),
      ],
    ),
    // Rückenlage, Knöchel auf das andere Knie, das untere Bein zur Brust ziehen.
    'pigeon': DrillMotion(
      move: 1.6,
      focus: {DrillBone.thighNear},
      frames: [
        DrillFrame(hold: 0.6, DrillPose(px: 0, py: 0.1, torso: -90, head: -95, handNear: DrillLimb(0.05, 0.06, midX: -0.22, midY: 0.07), handFar: DrillLimb(0.03, 0.06, midX: -0.24, midY: 0.07), footNear: DrillLimb(0.3, 0.5, midX: 0.2, midY: 0.3), footFar: DrillLimb(0.57, 0.08, midX: 0.28, midY: 0.44), toeNear: 120, toeFar: 90)),
        DrillFrame(hold: 2.5, DrillPose(px: 0, py: 0.1, torso: -90, head: -95, handNear: DrillLimb(0.04, 0.44, midX: -0.24, midY: 0.32), handFar: DrillLimb(0.02, 0.44, midX: -0.26, midY: 0.32), footNear: DrillLimb(0.1, 0.6, midX: 0.27, midY: 0.36), footFar: DrillLimb(0.47, 0.62, midX: 0.06, midY: 0.53), toeNear: 150, toeFar: 100)),
      ],
    ),
    // Aus dem Stand tief in die Hocke, Ellbogen drücken die Knie nach außen.
    'deep_squat_hold': DrillMotion(
      move: 1.6,
      focus: {DrillBone.thighNear, DrillBone.shinNear},
      frames: [
        DrillFrame(hold: 0.6, DrillPose(px: 0, py: 0.89, torso: 180, handNear: DrillLimb(0.05, 0.8), handFar: DrillLimb(0.03, 0.8), footNear: _stand, footFar: DrillLimb(0.03, 0.035))),
        DrillFrame(hold: 2.5, DrillPose(px: -0.12, py: 0.3, torso: 158, head: 172, handNear: DrillLimb(0.2, 0.62), handFar: DrillLimb(0.2, 0.62), footNear: _stand, footFar: DrillLimb(0.03, 0.035))),
      ],
    ),
    // Vierfüßler: Rücken rund (Katze), dann durchhängen (Kuh).
    'cat_cow': DrillMotion(
      move: 1.3,
      focus: {DrillBone.torso},
      frames: [
        DrillFrame(hold: 0.4, DrillPose(px: -0.25, py: 0.49, torso: 106, head: 40, curve: 0.35, handNear: DrillLimb(0.22, 0.03), handFar: DrillLimb(0.2, 0.03), footNear: DrillLimb(-0.67, 0.06), footFar: DrillLimb(-0.67, 0.06), toeNear: -90, toeFar: -90)),
        DrillFrame(hold: 0.4, DrillPose(px: -0.25, py: 0.49, torso: 110, head: 140, curve: -0.3, handNear: DrillLimb(0.22, 0.03), handFar: DrillLimb(0.2, 0.03), footNear: DrillLimb(-0.67, 0.06), footFar: DrillLimb(-0.67, 0.06), toeNear: -90, toeFar: -90)),
      ],
    ),
    // Vierfüßler: ein Arm fädelt unter dem Körper durch, dann dreht er zur Decke.
    'thread_needle': DrillMotion(
      move: 1.2,
      trail: DrillBone.forearmNear,
      focus: {DrillBone.torso, DrillBone.upperArmNear},
      frames: [
        DrillFrame(hold: 0.5, DrillPose(px: -0.25, py: 0.49, torso: 97, head: 50, handNear: DrillLimb(-0.08, 0.05), handFar: DrillLimb(0.2, 0.03), footNear: DrillLimb(-0.67, 0.06), footFar: DrillLimb(-0.67, 0.06), toeNear: -90, toeFar: -90)),
        DrillFrame(hold: 0.7, DrillPose(px: -0.25, py: 0.49, torso: 112, head: 165, handNear: DrillLimb(0.24, 1.22), handFar: DrillLimb(0.2, 0.03), footNear: DrillLimb(-0.67, 0.06), footFar: DrillLimb(-0.67, 0.06), toeNear: -90, toeFar: -90)),
      ],
    ),
    // Vom Kopfende gesehen: Seitlage, Schultern übereinander, der obere Arm öffnet im Bogen zur anderen Seite.
    'open_book': DrillMotion(
      view: DrillView.front,
      caption: 'Ansicht vom Kopfende',
      move: 0.45,
      focus: {DrillBone.upperArmNear},
      trail: DrillBone.forearmNear,
      frames: [
        DrillFrame(hold: 0.8, DrillPose(px: 0, py: 0.27, torso: -90, spineScale: 0.1, head: -90, handNear: DrillLimb(0.55, 0.15, midX: 0.25, midY: 0.3), handFar: DrillLimb(0.57, 0.07, midX: 0.26, midY: 0.08), footNear: DrillLimb(-0.07, 0.27, midX: -0.07, midY: 0.27), footFar: DrillLimb(-0.07, 0.27, midX: -0.07, midY: 0.27), toeNear: -90, toeFar: -90)),
        DrillFrame(DrillPose(px: 0, py: 0.27, torso: -90, spineScale: 0.1, head: -90, handNear: DrillLimb(0.4, 0.86, midX: 0.17, midY: 0.65), handFar: DrillLimb(0.57, 0.07, midX: 0.26, midY: 0.08), footNear: DrillLimb(-0.07, 0.27, midX: -0.07, midY: 0.27), footFar: DrillLimb(-0.07, 0.27, midX: -0.07, midY: 0.27), toeNear: -90, toeFar: -90)),
        DrillFrame(DrillPose(px: 0, py: 0.27, torso: -90, spineScale: 0.1, head: -90, handNear: DrillLimb(-0.05, 1.06, midX: -0.05, midY: 0.75), handFar: DrillLimb(0.57, 0.07, midX: 0.26, midY: 0.08), footNear: DrillLimb(-0.07, 0.27, midX: -0.07, midY: 0.27), footFar: DrillLimb(-0.07, 0.27, midX: -0.07, midY: 0.27), toeNear: -90, toeFar: -90)),
        DrillFrame(DrillPose(px: 0, py: 0.27, torso: -90, spineScale: 0.1, head: -90, handNear: DrillLimb(-0.5, 0.86, midX: -0.27, midY: 0.65), handFar: DrillLimb(0.57, 0.07, midX: 0.26, midY: 0.08), footNear: DrillLimb(-0.07, 0.27, midX: -0.07, midY: 0.27), footFar: DrillLimb(-0.07, 0.27, midX: -0.07, midY: 0.27), toeNear: -90, toeFar: -90)),
        DrillFrame(hold: 1.2, DrillPose(px: 0, py: 0.27, torso: -90, spineScale: 0.1, head: -90, handNear: DrillLimb(-0.6, 0.15, midX: -0.32, midY: 0.3), handFar: DrillLimb(0.57, 0.07, midX: 0.26, midY: 0.08), footNear: DrillLimb(-0.07, 0.27, midX: -0.07, midY: 0.27), footFar: DrillLimb(-0.07, 0.27, midX: -0.07, midY: 0.27), toeNear: -90, toeFar: -90)),
        DrillFrame(DrillPose(px: 0, py: 0.27, torso: -90, spineScale: 0.1, head: -90, handNear: DrillLimb(-0.5, 0.86, midX: -0.27, midY: 0.65), handFar: DrillLimb(0.57, 0.07, midX: 0.26, midY: 0.08), footNear: DrillLimb(-0.07, 0.27, midX: -0.07, midY: 0.27), footFar: DrillLimb(-0.07, 0.27, midX: -0.07, midY: 0.27), toeNear: -90, toeFar: -90)),
        DrillFrame(DrillPose(px: 0, py: 0.27, torso: -90, spineScale: 0.1, head: -90, handNear: DrillLimb(-0.05, 1.06, midX: -0.05, midY: 0.75), handFar: DrillLimb(0.57, 0.07, midX: 0.26, midY: 0.08), footNear: DrillLimb(-0.07, 0.27, midX: -0.07, midY: 0.27), footFar: DrillLimb(-0.07, 0.27, midX: -0.07, midY: 0.27), toeNear: -90, toeFar: -90)),
        DrillFrame(DrillPose(px: 0, py: 0.27, torso: -90, spineScale: 0.1, head: -90, handNear: DrillLimb(0.4, 0.86, midX: 0.17, midY: 0.65), handFar: DrillLimb(0.57, 0.07, midX: 0.26, midY: 0.08), footNear: DrillLimb(-0.07, 0.27, midX: -0.07, midY: 0.27), footFar: DrillLimb(-0.07, 0.27, midX: -0.07, midY: 0.27), toeNear: -90, toeFar: -90)),
      ],
    ),
    // Unterarm am Türrahmen, Schritt nach vorne, bis vorne an der Brust Zug entsteht.
    'doorway_pec': DrillMotion(
      move: 1.5,
      props: [DrillProp(DrillPropKind.post, x0: 0.0, x1: 0.1, y1: 2.0)],
      focus: {DrillBone.upperArmNear},
      frames: [
        DrillFrame(hold: 0.6, DrillPose(px: -0.08, py: 0.9, torso: 180, handNear: DrillLimb(0.05, 1.7, midX: 0.05, midY: 1.38), handFar: DrillLimb(-0.04, 0.5, midX: -0.1, midY: 1.12), footNear: DrillLimb(-0.06, 0.035), footFar: DrillLimb(-0.1, 0.035))),
        DrillFrame(hold: 2.5, DrillPose(px: 0.24, py: 0.86, torso: 173, handNear: DrillLimb(0.05, 1.7, midX: 0.05, midY: 1.38), handFar: DrillLimb(0.32, 0.47, midX: 0.25, midY: 1.08), footNear: DrillLimb(0.42, 0.035), footFar: DrillLimb(-0.08, 0.035))),
      ],
    ),
    // Von vorne: Rücken an der Wand, Arme aus der W- in die Y-Haltung schieben.
    'wall_slides': DrillMotion(
      view: DrillView.front,
      caption: 'Ansicht von vorne, Rücken an der Wand',
      move: 1.2,
      props: [DrillProp(DrillPropKind.backdrop, x0: -0.75, x1: 0.75, y1: 2.05)],
      focus: {DrillBone.upperArmNear, DrillBone.upperArmFar},
      frames: [
        DrillFrame(hold: 0.4, DrillPose(px: 0, py: 0.9, torso: 180, handNear: DrillLimb(0.42, 1.63, midX: 0.41, midY: 1.31), handFar: DrillLimb(-0.42, 1.63, midX: -0.41, midY: 1.31), footNear: DrillLimb(0.16, 0.035), footFar: DrillLimb(-0.16, 0.035), toeNear: 90, toeFar: -90)),
        DrillFrame(hold: 0.4, DrillPose(px: 0, py: 0.9, torso: 180, handNear: DrillLimb(0.43, 1.97, midX: 0.33, midY: 1.67), handFar: DrillLimb(-0.43, 1.97, midX: -0.33, midY: 1.67), footNear: DrillLimb(0.16, 0.035), footFar: DrillLimb(-0.16, 0.035), toeNear: 90, toeFar: -90)),
      ],
    ),
    // Kniend vor der Bank, Ellbogen darauf, Gesäß zu den Fersen, Brust sinkt.
    'lat_stretch_bench': DrillMotion(
      move: 1.6,
      props: [DrillProp(DrillPropKind.box, x0: 0.36, x1: 1.0, y1: 0.44)],
      focus: {DrillBone.upperArmNear, DrillBone.torso},
      frames: [
        DrillFrame(hold: 0.6, DrillPose(px: -0.05, py: 0.48, torso: 122, head: 115, handNear: DrillLimb(0.36, 0.78, midX: 0.47, midY: 0.48), handFar: DrillLimb(0.34, 0.78, midX: 0.45, midY: 0.48), footNear: DrillLimb(-0.45, 0.06), footFar: DrillLimb(-0.45, 0.06), toeNear: -90, toeFar: -90)),
        DrillFrame(hold: 2.5, DrillPose(px: -0.33, py: 0.32, torso: 92, head: 92, curve: -0.1, handNear: DrillLimb(0.3, 0.66, midX: 0.47, midY: 0.48), handFar: DrillLimb(0.28, 0.66, midX: 0.45, midY: 0.48), footNear: DrillLimb(-0.45, 0.06), footFar: DrillLimb(-0.45, 0.06), toeNear: -90, toeFar: -90)),
      ],
    ),
    // Aus dem Vierfüßler das Gesäß auf die Fersen, Arme lang nach vorne, Stirn am Boden.
    'child_pose': DrillMotion(
      move: 1.8,
      focus: {DrillBone.torso},
      frames: [
        DrillFrame(hold: 0.6, DrillPose(px: -0.25, py: 0.49, torso: 108, head: 100, handNear: DrillLimb(0.22, 0.03), handFar: DrillLimb(0.2, 0.03), footNear: DrillLimb(-0.67, 0.06), footFar: DrillLimb(-0.67, 0.06), toeNear: -90, toeFar: -90)),
        DrillFrame(hold: 2.5, DrillPose(px: -0.6, py: 0.27, torso: 73, head: 80, curve: 0.15, handNear: DrillLimb(0.48, 0.04), handFar: DrillLimb(0.46, 0.04), footNear: DrillLimb(-0.67, 0.06), footFar: DrillLimb(-0.67, 0.06), toeNear: -90, toeFar: -90)),
      ],
    ),
    // Hände an der Hüfte, Knie leicht gebeugt, Hüfte nach hinten schieben.
    'hip_hinge_good_morning': DrillMotion(
      move: 1.1,
      focus: {DrillBone.thighNear},
      frames: [
        DrillFrame(hold: 0.3, DrillPose(px: 0, py: 0.89, torso: 180, handNear: DrillLimb(0.05, 0.95), handFar: DrillLimb(0.03, 0.95), footNear: DrillLimb(0.04, 0.035), footFar: DrillLimb(0.06, 0.035))),
        DrillFrame(hold: 0.4, DrillPose(px: -0.2, py: 0.8, torso: 103, head: 98, handNear: DrillLimb(-0.13, 0.88), handFar: DrillLimb(-0.15, 0.88), footNear: DrillLimb(0.04, 0.035), footFar: DrillLimb(0.06, 0.035))),
      ],
    ),
  };
  // dart format on
}
