import 'dart:math' as math;

import 'figure_rig.dart';
import 'gym_shape.dart';
import 'vec3.dart';

/// Grundstellungen, aus denen sich die Übungen zusammensetzen.
abstract final class Stance {
  /// Stand mit flachen Füßen: Schienbein um [shin]° nach vorn, Oberschenkel um [thigh]° nach hinten geneigt; das
  /// Becken ergibt sich daraus. [width]: Abstand der Füße von der Mitte, [y]: Höhe der Standfläche.
  static Rig stand({
    double lean = 3,
    double shin = 2,
    double thigh = 3,
    double width = 0.12,
    double out = 10,
    double flex = 0,
    double side = 0,
    double twist = 0,
    double head = 0,
    double shrug = 0,
    double reach = 0,
    double x = 0,
    double y = 0,
    double heel = 0,
    double shift = 0,
  }) {
    final offset = width - Rig.hipHalf;
    final squeeze = math.sqrt(math.max(0.2, 1 - math.pow(offset / Rig.leg, 2)));
    final foot = Rig.footAt(1, x, width, y: y, heel: heel, out: out).ankle;
    final pelvis = V3(
      foot.x + (Rig.shin * sinDeg(shin) - Rig.thigh * sinDeg(thigh)) * squeeze,
      foot.y + (Rig.shin * cosDeg(shin) + Rig.thigh * cosDeg(thigh)) * squeeze,
      shift,
    );
    final rig = Rig(
      pelvis: pelvis,
      lean: lean,
      flex: flex,
      side: side,
      twist: twist,
      head: head,
      shrug: shrug,
      reach: reach,
    );
    return rig..legs((s) => rig.plant(s, x, width, y: y, heel: heel, out: out));
  }

  /// Schrittstellung, linkes Bein vorn.
  static Rig split({double lean = 8, double twist = 0, double flex = 0, double head = 0, double y = 0.9}) {
    final rig = Rig(pelvis: V3(0, y, 0), lean: lean, twist: twist, flex: flex, head: head);
    return rig
      ..plant(-1, 0.24, 0.1)
      ..plant(1, -0.3, 0.1, heel: 22);
  }

  /// Auf der Bank: [incline] 0 flach liegend, 90 aufrecht sitzend, negativ mit dem Kopf nach unten.
  static Rig bench(
    double incline, {
    double shrug = 0,
    double reach = 0,
    double flex = 0,
    double twist = 0,
    double side = 0,
    double head = 0,
    double lean = 0,
    double seat = 0.45,
    double knees = 0.17,
  }) {
    final rig = Rig(
      pelvis: V3(0, seat + 0.11, 0),
      lean: incline - 90 + lean,
      shrug: shrug,
      reach: reach,
      flex: flex,
      twist: twist,
      side: side,
      head: head + (incline > 0 && incline < 80 ? 8 : 0),
    );
    if (incline < 0) {
      // Negativbank: Unterschenkel über der Rolle.
      return rig..legs((s) => rig.leg3(s, V3(0.62, seat - 0.12, s * 0.12), pole: const V3(0.6, 1, 0)));
    }
    return rig..legs((s) => rig.plant(s, 0.44, knees, pole: V3(1, 1, s * 0.25)));
  }

  /// Rückenlage am Boden mit aufgestellten Beinen.
  static Rig supine({
    double flex = 0,
    double lean = 0,
    double twist = 0,
    double head = 0,
    double y = 0.12,
    double feet = 0.46,
  }) {
    final rig = Rig(pelvis: V3(0, y, 0), lean: lean - 90, flex: flex, twist: twist, head: head);
    return rig..legs((s) => rig.plant(s, feet, 0.12, pole: V3(0.4, 1, s * 0.1)));
  }

  /// Gestreckter Körper über Händen und Zehen (Liegestütz, Unterarmstütz): Schultern auf der Höhe [shoulders],
  /// Knöchel auf [feet]. Kopf nach vorn (+x).
  static Rig prone({
    required double shoulders,
    double feet = 0.12,
    double reach = 0,
    double twist = 0,
    double flex = 0,
    double head = -8,
    double width = 0.1,
    bool instep = false,
  }) {
    final angle = math.asin(((shoulders - feet) / (Rig.leg + Rig.spine)).clamp(-1.0, 1.0)) * 180 / math.pi;
    final pelvis = V3(cosDeg(angle), sinDeg(angle), 0) * (Rig.leg - 0.004) + V3(0, feet, 0);
    final rig = Rig(pelvis: pelvis, lean: 90 - angle, reach: reach, twist: twist, flex: flex, head: head);
    return rig..legs(
      (s) => rig.leg3(
        s,
        V3(0, feet, s * width),
        pole: const V3(0, -1, 0),
        toe: instep ? const V3(-1, -0.25, 0) : const V3(0.3, -1, 0),
      ),
    );
  }

  /// Vierfüßlerstand ohne Arme und Beine: Becken über den Knien.
  static Rig allFours({double flex = 0, double lean = 88, double x = 0}) =>
      Rig(pelvis: V3(x, 0.49, 0), lean: lean, flex: flex, head: -8);

  /// Kniend auf beiden Knien; [x] ist die Lage der Knie.
  static Rig kneel({
    double lean = 0,
    double thigh = 0,
    double flex = 0,
    double twist = 0,
    double side = 0,
    double head = 0,
    double width = 0.12,
    double x = 0,
  }) {
    final rig = Rig(
      pelvis: V3(x - Rig.thigh * sinDeg(thigh), 0.055 + Rig.thigh * cosDeg(thigh), 0),
      lean: lean,
      flex: flex,
      twist: twist,
      side: side,
      head: head,
    );
    return rig..legs((s) => kneelLeg(rig, s, x: x, width: width));
  }

  static void kneelLeg(Rig rig, int s, {double x = 0, double width = 0.12, double y = 0}) =>
      rig.leg3(s, V3(x - Rig.shin, y + 0.06, s * width), pole: V3(0.8, -1, s * 0.05), toe: const V3(-0.6, -0.8, 0));

  /// Bäuchlings auf einer Bank, die um [incline]° ansteigt; die Zehen stehen dahinter am Boden.
  static Rig chestDown(double incline, {double head = 0, double shrug = 0, double reach = 0}) {
    final height = incline == 0 ? 0.98 : 0.62 + 0.25 * sinDeg(incline);
    final rig = Rig(pelvis: V3(0, height, 0), lean: 90 - incline, head: head, shrug: shrug, reach: reach);
    if (incline == 0) {
      return rig..legs((s) => rig.legBent(s, V3(-1, 0, s * 0.03), 4, toe: const V3(-1, -0.35, 0)));
    }
    final drop = height - 0.14;
    final back = math.sqrt(math.max(0, math.pow(Rig.leg - 0.03, 2) - drop * drop));
    return rig..legs((s) => rig.leg3(s, V3(-back, 0.14, s * 0.14), toe: const V3(0.8, -0.6, 0)));
  }

  static List<GymShape> chestPad(double incline) {
    final height = incline == 0 ? 0.98 : 0.62 + 0.25 * sinDeg(incline);
    final along = V3(cosDeg(incline), sinDeg(incline), 0);
    final out = V3(sinDeg(incline), -cosDeg(incline), 0);
    final center = V3(0, height, 0) + out * 0.155;
    final length = incline == 0 ? 1.4 : 0.62;
    final middle = center + along * (incline == 0 ? -0.12 : 0.17);
    return [
      Slab(GymMaterial.pad, middle, along * (length / 2), out * 0.035, V3(0, 0, incline == 0 ? 0.13 : 0.12)),
      Rod(GymMaterial.frame, middle + out * 0.03, V3(middle.x + 0.12, 0.02, 0), 0.025),
      Rod(GymMaterial.frame, V3(middle.x + 0.12, 0.02, -0.25), V3(middle.x + 0.12, 0.02, 0.25), 0.022),
      if (incline == 0) ...[
        Rod(GymMaterial.frame, V3(-0.65, height - 0.19, 0), const V3(-0.65, 0.02, 0), 0.025),
        const Rod(GymMaterial.frame, V3(-0.65, 0.02, -0.25), V3(-0.65, 0.02, 0.25), 0.022),
      ],
    ];
  }

  /// Arm locker neben dem Körper.
  static void rest(Rig rig, int s) =>
      rig.armBent(s, rig.chest.at(0.08, -1, s * 0.16), rig.chest.f, 14, thumb: rig.chest.f);

  /// Hand in der Hüfte.
  static void onHip(Rig rig, int s) => rig.arm3(
    s,
    rig.pelvis + rig.base.at(0.02, 0.06, s * 0.17),
    pole: rig.chest.at(-0.5, 0, s.toDouble()),
    flat: true,
    thumb: -rig.chest.f,
  );

  /// Hände an der Langhantel auf dem oberen Rücken.
  static V3 backBar(Rig rig) => rig.spineAt(1.02) - rig.chest.f * 0.125;

  static void holdBackBar(Rig rig, {double width = 0.36}) =>
      rig.arms((s) => rig.arm3(s, backBar(rig) + rig.chest.r * (width * s), pole: rig.chest.at(-0.45, -1, s * 0.1)));

  /// Hände an den Schläfen.
  static void temples(Rig rig, {double open = 0.8}) => rig.arms(
    (s) => rig.arm3(
      s,
      rig.head + rig.skull.at(-0.02, 0, s * 0.12),
      pole: rig.chest.at(1 - open, 0.1, s * (0.4 + open)),
      flat: true,
    ),
  );
}
