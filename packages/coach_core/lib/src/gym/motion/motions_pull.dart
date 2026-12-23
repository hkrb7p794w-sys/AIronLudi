import 'exercise_motion.dart';
import 'figure_rig.dart';
import 'gym_gear.dart';
import 'gym_shape.dart';
import 'motions_push.dart';
import 'stances.dart';
import 'vec3.dart';

/// Ziehen, Rudern, hintere Schulter, Bizeps und Unterarme.
abstract final class PullMotions {
  /// Klimmzug; [under]: Untergriff, [neutral]: parallele Griffe.
  static ExerciseMotion pullup({double grip = 0.34, bool under = false, bool neutral = false}) {
    const height = 2.24;
    return ExerciseMotion(
      (u) {
        final lean = lerp(0.0, -14.0, u);
        final top = V3(lerp(-0.01, -0.1, u), height - lerp(0.63, 0.24, u), 0);
        final rig = Rig(
          pelvis: top - V3(sinDeg(lean), cosDeg(lean), 0) * Rig.spine,
          lean: lean,
          shrug: lerp(0.03, -0.02, u),
          head: lerp(-6, -4, u),
        );
        return rig
          ..arms(
            (s) => rig.arm3(
              s,
              V3(0, height - 0.01, s * grip),
              pole: under || grip < 0.2 ? V3(0.5, -1, s * 0.2) : V3(0.05, -1, s * 0.5),
              thumb: neutral ? const V3(-1, 0, 0) : V3(0, 0, under ? s.toDouble() : -s.toDouble()),
            ),
          )
          ..legs((s) => rig.legBent(s, V3(0.1, -1, s * 0.02), 55));
      },
      view: 145,
      props: [
        ...Gym.pullupBar(height),
        if (neutral)
          for (final s in const [-1.0, 1.0])
            Rod(GymMaterial.steel, V3(-0.12, height - 0.01, s * grip), V3(0.12, height - 0.01, s * grip), 0.017),
      ],
    );
  }

  /// Latziehen sitzend. [tool]: Kabel oder Maschine; [neck]: zum Nacken.
  static ExerciseMotion pulldown({
    double grip = 0.4,
    bool under = false,
    bool neck = false,
    bool one = false,
    bool machine = false,
  }) {
    final pulley = V3(neck ? 0.1 : 0.22, 2.12, one ? 0.2 : 0);
    return ExerciseMotion(
      (u) {
        final rig = Stance.bench(
          90,
          lean: neck ? 10 : lerp(-4, -14, u),
          shrug: lerp(0.03, -0.015, u),
          head: neck ? 14 : 0,
        );
        for (final s in const [-1, 1]) {
          if (one && s < 0) {
            rig.arm3(s, rig.legAt(s).knee + const V3(-0.1, 0.09, 0), pole: V3(-0.5, -0.4, s.toDouble()), flat: true);
            continue;
          }
          final z = one ? lerp(0.2, 0.26, u) : grip;
          rig.arm3(
            s,
            V3(
              lerp(neck ? 0.02 : 0.12, neck ? -0.09 : 0.19, u) + (neck ? rig.top.x - 0.02 : 0),
              rig.top.y + lerp(0.55, neck ? 0.08 : -0.04, u),
              s * z,
            ),
            pole: V3(neck ? 0 : 0.15, -1, s * (grip > 0.3 && !one ? 0.7 : 0.15)),
            thumb: one || grip < 0.13 ? V3(-1, 0, 0) : V3(0, 0, under ? s.toDouble() : -s.toDouble()),
          );
        }
        if (one) return rig..load(Tool.cable, hands: const [1], from: (_) => pulley);
        if (machine) {
          return rig..load(Tool.machine, from: (s) => V3(0.85, 1.75, s * grip));
        }
        return rig..cableBar(pulley, half: grip > 0.3 ? 0.55 : grip + 0.08);
      },
      view: 140,
      props: [
        ...Gym.seat(90, back: false),
        Gym.roller(const V3(0.3, 0.68, 0), radius: 0.055),
        const Rod(GymMaterial.frame, V3(0.52, 0.02, 0), V3(0.52, 0.68, 0), 0.025),
        const Rod(GymMaterial.frame, V3(0.3, 0.68, 0), V3(0.52, 0.68, 0), 0.02),
        if (machine) ...[
          ...Gym.stack(0.95),
          const Rod(GymMaterial.frame, V3(0.85, 1.75, -0.45), V3(0.85, 1.75, 0.45), 0.025, framed: false),
        ] else ...[
          const Rod(GymMaterial.frame, V3(0.75, 0, 0), V3(0.75, 2.2, 0), 0.035, framed: false),
          Rod(GymMaterial.frame, const V3(0.75, 2.2, 0), pulley + V3.up * 0.06, 0.03, framed: false),
          Globe(GymMaterial.steel, pulley, 0.035, framed: false),
        ],
      ],
    );
  }

  /// Überzug am Kabel stehend mit gestreckten Armen.
  static ExerciseMotion straightArm({bool one = false}) {
    final pulley = V3(1.0, 2.08, one ? 0.18 : 0);
    return ExerciseMotion(
      (u) {
        final rig = Stance.stand(lean: lerp(30, 18, u), shin: 8, thigh: 16, width: 0.13);
        for (final s in const [-1, 1]) {
          if (one && s < 0) {
            Stance.onHip(rig, s);
            continue;
          }
          rig.arm3(
            s,
            rig.shoulder(s) + arc(const V3(1, 0.42, 0), const V3(0.18, -1, 0), u) * 0.575,
            pole: V3(-0.2, -0.6, s.toDouble()),
          );
        }
        return one
            ? (rig..load(Tool.cable, hands: const [1], from: (_) => pulley))
            : (rig..cableBar(pulley, half: 0.28));
      },
      view: 72,
      props: Gym.tower(pulley, V3.forward),
    );
  }

  static ExerciseMotion pulloverMachine() => ExerciseMotion(
    (u) {
      final rig = Stance.bench(90);
      rig.arms(
        (s) => rig.armBent(
          s,
          arc(const V3(0.15, 1, 0), const V3(0.35, -1, 0), u),
          arc(const V3(-1, 0.15, 0), const V3(1, 0.35, 0), u),
          lerp(40, 75, u),
        ),
      );
      final a = rig.armAt(-1);
      final b = rig.armAt(1);
      const out = V3(0, 0, 0.09);
      rig.gear
        ..add(Rod(GymMaterial.pad, a.elbow - out, b.elbow + out, 0.045, sides: 12))
        ..add(Rod(GymMaterial.steel, a.grip - out, b.grip + out, 0.015));
      for (final (arm, sign) in [(a, -1.0), (b, 1.0)]) {
        final pivot = V3(rig.top.x, rig.top.y, sign * 0.36);
        rig.gear
          ..add(Rod(GymMaterial.frame, pivot, V3(arm.elbow.x, arm.elbow.y, pivot.z), 0.022))
          ..add(Rod(GymMaterial.frame, V3(arm.elbow.x, arm.elbow.y, pivot.z), arm.elbow + out * sign, 0.02));
      }
      return rig;
    },
    view: 60,
    props: [...Gym.seat(90, length: 0.62), ...Gym.stack(-0.62)],
  );

  // Rudern.

  /// Vorgebeugtes Rudern im Stand.
  static ExerciseMotion bentRow({
    Tool tool = Tool.barbell,
    double grip = 0.27,
    bool under = false,
    bool neutral = false,
    double lean = 62,
    double thigh = 36,
    double reach = 0.585,
  }) => ExerciseMotion(
    (u) {
      final rig = Stance.stand(lean: lean, shin: 10, thigh: thigh, width: 0.14, head: -22);
      final bar = tool == Tool.smith ? 0.13 : lerp(0.17, 0.1, u);
      rig
        ..arms((s) {
          final low = V3(bar, rig.top.y - reach, s * grip);
          final belly = rig.spineAt(0.42) + rig.chest.f * 0.15;
          final high = V3(tool == Tool.smith ? 0.13 : belly.x, belly.y, s * (tool.joined ? grip : grip + 0.02));
          rig.arm3(
            s,
            low.to(high, u),
            pole: V3(-0.6, 1, s * (under || neutral ? 0.15 : 0.55)),
            thumb: neutral ? V3.forward : V3(0, 0, under ? s.toDouble() : -s.toDouble()),
          );
        })
        ..load(tool);
      return rig;
    },
    view: 68,
    props: [if (tool == Tool.smith) ...Gym.rails(0.13)],
  );

  /// Einarmiges Rudern mit Knie und Hand auf der Bank.
  static ExerciseMotion oneArmRow({Tool tool = Tool.dumbbell}) => ExerciseMotion(
    (u) {
      final rig = PushMotions.benchSupported(twist: lerp(-4, 5, u));
      final top = rig.shoulder(1);
      rig
        ..arm3(
          1,
          V3(lerp(top.x, top.x - 0.22, u), lerp(top.y - 0.6, top.y - 0.1, u), lerp(0.2, 0.24, u)),
          pole: const V3(-0.5, 1, 0.15),
          thumb: V3.forward,
        )
        ..load(tool, hands: const [1]);
      return rig;
    },
    view: 70,
    props: Gym.bench(x0: -0.55, x1: 0.68, z: -0.14),
  );

  /// Rudern sitzend am Kabel oder Gerät.
  static ExerciseMotion seatedRow({double grip = 0.07, bool one = false, bool machine = false}) {
    final pulley = V3(1.25, machine ? 0.95 : 0.62, one ? 0.14 : 0);
    return ExerciseMotion(
      (u) {
        final Rig rig;
        if (machine) {
          rig = Stance.bench(90, lean: 4, reach: lerp(0.04, -0.02, u));
        } else {
          rig = Rig(
            pelvis: const V3(0, 0.42, 0),
            lean: lerp(12, -4, u),
            reach: lerp(0.04, -0.02, u),
            twist: one ? lerp(-8, 8, u) : 0,
          );
          rig.legs((s) => rig.leg3(s, V3(0.76, 0.24, s * 0.12), pole: V3(0, 1, s * 0.2), toe: const V3(0.35, 1, 0)));
        }
        for (final s in const [-1, 1]) {
          if (one && s < 0) {
            rig.arm3(s, rig.legAt(s).knee + const V3(-0.14, 0.08, 0), pole: V3(-0.4, -0.4, s.toDouble()), flat: true);
            continue;
          }
          final far = V3(rig.top.x + 0.55, machine ? 0.95 : 0.74, s * grip);
          final near = machine
              ? V3(rig.top.x + 0.19, 0.9, s * (grip + 0.05))
              : V3(rig.top.x + 0.17, grip > 0.2 ? 0.76 : 0.66, s * (one ? 0.18 : grip));
          rig.arm3(
            s,
            far.to(near, u),
            pole: V3(-1, grip > 0.2 ? 0.1 : -0.5, s * (grip > 0.2 ? 0.8 : 0.25)),
            thumb: grip > 0.2 ? null : V3.up,
          );
        }
        if (machine) return rig..load(Tool.machine, from: (s) => V3(0.75, 1.5, s * (grip + 0.05)));
        if (one) return rig..load(Tool.cable, hands: const [1], from: (_) => pulley);
        if (grip > 0.2) return rig..cableBar(pulley, half: 0.5);
        final c = rig.handsCenter;
        rig
          ..arms(rig.handle)
          ..pull(pulley, c + V3.forward * 0.1);
        for (final s in const [-1, 1]) {
          rig.gear.add(Rod(GymMaterial.steel, rig.armAt(s).grip + V3.up * 0.06, c + V3.forward * 0.1, 0.01));
          rig.gear.add(Rod(GymMaterial.steel, rig.armAt(s).grip - V3.up * 0.06, c + V3.forward * 0.1, 0.01));
        }
        return rig;
      },
      view: 70,
      props: machine
          ? [
              ...Gym.seat(90, back: false),
              Slab.box(GymMaterial.pad, const V3(0.2, 0.9, 0), 0.07, 0.34, 0.22),
              const Rod(GymMaterial.frame, V3(0.24, 0.8, 0), V3(0.75, 0.1, 0), 0.025),
              const Rod(GymMaterial.frame, V3(0.75, 1.5, -0.4), V3(0.75, 1.5, 0.4), 0.03),
              ...Gym.stack(0.9),
            ]
          : [
              Gym.pad(const V3(0, 0.275, 0), V3.forward, V3.up, length: 0.6, width: 0.32),
              const Rod(GymMaterial.frame, V3(-0.2, 0.12, 0), V3(1.2, 0.12, 0), 0.03),
              const Rod(GymMaterial.frame, V3(-0.2, 0.02, -0.2), V3(-0.2, 0.02, 0.2), 0.022),
              const Rod(GymMaterial.frame, V3(-0.2, 0.02, 0), V3(-0.2, 0.25, 0), 0.025),
              Slab.box(GymMaterial.frame, const V3(0.87, 0.28, 0), 0.03, 0.3, 0.5),
              ...Gym.tower(pulley, V3.forward),
            ],
    );
  }

  /// Einarmiges Rudern am Kabel in Schrittstellung.
  static ExerciseMotion standingRow() {
    const pulley = V3(1.35, 1.15, 0.15);
    return ExerciseMotion(
      (u) {
        final rig = Stance.split(lean: 12, twist: lerp(-10, 8, u));
        rig.arm3(
          1,
          V3(0.68, 1.17, 0.12).to(V3(rig.top.x + 0.13, 1.12, 0.22), u),
          pole: const V3(-1, -0.4, 0.2),
          thumb: V3.up,
        );
        Stance.onHip(rig, -1);
        return rig..load(Tool.cable, hands: const [1], from: (_) => pulley);
      },
      view: 66,
      props: Gym.tower(pulley, V3.forward),
    );
  }

  /// Rudern mit einseitig fixierter Stange; [grip]: mit T-Griff breiter, [one]: neben der Stange.
  static ExerciseMotion landmineRow({bool one = false, double grip = 0.06}) {
    const pivot = V3(-1.25, 0.05, 0);
    return ExerciseMotion((u) {
      final z = one ? 0.24 : 0.0;
      final rig = Stance.stand(lean: 58, shin: 8, thigh: 36, width: 0.2, head: -20, twist: one ? lerp(-4, 5, u) : 0);
      final reach = rig.top.y - 0.59;
      final end = V3(lerp(0.2, 0.12, u), lerp(reach, reach + 0.38, u), z);
      for (final s in const [-1, 1]) {
        if (one && s < 0) {
          rig.arm3(s, rig.legAt(s).knee + const V3(0.05, 0.06, 0), pole: V3(0.2, -0.4, s.toDouble()), flat: true);
          continue;
        }
        rig.arm3(
          s,
          end + V3(0, 0, one ? 0 : s * grip),
          pole: V3(-0.7, 1, s * (grip > 0.1 ? 0.5 : 0.2)),
          thumb: V3.forward,
        );
      }
      if (grip > 0.1) {
        rig.gear.add(Rod(GymMaterial.steel, end + V3(0, 0, -grip - 0.07), end + V3(0, 0, grip + 0.07), 0.016));
      }
      final from = V3(pivot.x, pivot.y, z);
      final way = (end - from).unit;
      rig.gear
        ..add(Rod(GymMaterial.steel, from, end + way * 0.42, 0.018))
        ..add(Rod(GymMaterial.iron, end + way * 0.24, end + way * 0.32, 0.17, sides: 18));
      return rig;
    }, view: 66);
  }

  /// Bäuchlings auf der Bank: Rudern mit Langhantel, Kurzhanteln oder T-Stange.
  static ExerciseMotion proneRow({
    Tool tool = Tool.barbell,
    double incline = 35,
    bool under = false,
    bool neutral = false,
  }) => ExerciseMotion(
    (u) {
      final rig = Stance.chestDown(incline, head: -10, reach: lerp(0.03, -0.02, u));
      final grip = tool.joined ? 0.3 : 0.26;
      rig.arms((s) {
        final low = V3(rig.top.x + 0.02, rig.top.y - 0.6, s * grip);
        final high = rig.spineAt(0.62) + rig.chest.f * (tool.joined ? 0.235 : 0.13);
        rig.arm3(
          s,
          low.to(V3(high.x, high.y, s * grip), u),
          pole: V3(-0.5, 1, s * 0.5),
          thumb: neutral ? V3.forward : V3(0, 0, under ? s.toDouble() : -s.toDouble()),
        );
      });
      return rig..load(tool, plate: 0.15);
    },
    view: 66,
    props: Stance.chestPad(incline),
  );

  static ExerciseMotion proneTBar() => ExerciseMotion(
    (u) {
      final rig = Stance.chestDown(35, head: -10);
      final low = V3(rig.top.x + 0.06, rig.top.y - 0.58, 0);
      final end = low.to(V3(rig.top.x - 0.02, rig.top.y - 0.26, 0), u);
      rig.arms((s) => rig.arm3(s, end + V3(0, 0, s * 0.28), pole: V3(-0.4, 1, s * 0.6)));
      const pivot = V3(-0.7, 0.06, 0);
      final way = (end - pivot).unit;
      rig.gear
        ..add(Rod(GymMaterial.steel, end - V3.right * 0.36, end + V3.right * 0.36, 0.016))
        ..add(Rod(GymMaterial.steel, end + V3(0.02, 0, 0), end + way * 0.4, 0.018))
        ..add(Rod(GymMaterial.iron, end + way * 0.24, end + way * 0.32, 0.17, sides: 18));
      return rig;
    },
    view: 60,
    props: Stance.chestPad(35),
  );

  /// Rudern mit dem eigenen Körpergewicht unter der Stange.
  static ExerciseMotion invertedRow() {
    const height = 0.95;
    const heel = V3(1.18, 0.07, 0);
    Rig body(double shoulder) {
      final angle = Gym.angle(V3.zero, V3(1, (shoulder - 0.07) / (Rig.leg + Rig.spine), 0));
      final rig = Rig(pelvis: heel + V3(-cosDeg(angle), sinDeg(angle), 0) * (Rig.leg - 0.004), lean: angle - 90);
      return rig..legs((s) => rig.leg3(s, heel + V3(0, 0, s * 0.09), pole: V3.up, toe: const V3(0.25, 1, 0)));
    }

    final x = body(0.7).top.x + 0.06;
    return ExerciseMotion(
      (u) {
        final rig = body(lerp(0.36, 0.76, u));
        return rig..arms((s) => rig.arm3(s, V3(x, height, s * 0.3), pole: V3(0.4, -1, s * 0.7)));
      },
      view: 62,
      props: Gym.pullupBar(height, x: x),
    );
  }

  /// Rudern im Liegestütz; [ball]: linke Hand auf dem Gymnastikball.
  static ExerciseMotion renegade({Tool tool = Tool.dumbbell, bool ball = false}) => ExerciseMotion(
    (u) {
      final height = tool == Tool.kettlebell ? 0.24 : 0.07;
      final left = ball ? 0.6 : height;
      final rig = Stance.prone(shoulders: ball ? 0.98 : height + 0.57, width: 0.2, twist: ball ? 0 : lerp(0, 5, u));
      final x = rig.top.x + 0.03;
      rig.arm3(
        -1,
        V3(x, left + (ball ? 0.02 : 0), ball ? -0.05 : -0.2),
        pole: const V3(-1, 0.2, -0.7),
        flat: ball,
        handDirection: ball ? const V3(0.4, -1, 0) : null,
        thumb: V3.forward,
      );
      final low = V3(x, ball ? rig.top.y - 0.58 : height, 0.2);
      rig.arm3(1, low.to(V3(x - 0.28, rig.top.y - 0.14, 0.24), u), pole: const V3(-0.6, 1, 0.2), thumb: V3.forward);
      return rig..load(tool, hands: ball ? const [1] : const [-1, 1]);
    },
    view: 66,
    props: [if (ball) Globe(GymMaterial.ball, V3(Stance.prone(shoulders: 0.98).top.x + 0.03, 0.3, -0.05), 0.3)],
  );

  // Hintere Schulter, Nacken, Rotatoren.

  /// Reverse Flys vorgebeugt oder bäuchlings.
  static ExerciseMotion bentFly({Tool tool = Tool.dumbbell, bool lying = false}) {
    V3 pulley(int s) => V3(0.15, 0.12, -s * 1.05);
    return ExerciseMotion(
      (u) {
        final rig = lying
            ? Stance.chestDown(0, head: -8)
            : Stance.stand(lean: 68, shin: 10, thigh: 34, width: 0.13, head: -20);
        final c = rig.chest;
        rig
          ..arms(
            (s) => rig.arm3(
              s,
              rig.shoulder(s) +
                  arc(V3(0.05, -1, tool == Tool.cable ? -s * 0.3 : s * 0.02), c.r * s.toDouble() + V3.up * 0.1, u) *
                      0.56,
              pole: arc(V3(0, -0.2, s.toDouble()), V3.up, u),
              thumb: c.u,
            ),
          )
          ..load(tool, from: pulley);
        return rig;
      },
      view: 38,
      props: [
        if (lying) ...Stance.chestPad(0),
        if (tool == Tool.cable)
          for (final s in const [-1, 1]) ...Gym.tower(pulley(s), V3(0, 0, -s.toDouble())),
      ],
    );
  }

  /// Reverse Flys stehend, Kabel über Kreuz auf Schulterhöhe.
  static ExerciseMotion cableReverseFly() {
    V3 pulley(int s) => V3(0.55, 1.5, -s * 1.1);
    return ExerciseMotion(
      (u) {
        final rig = Stance.stand(lean: 3, width: 0.15);
        rig
          ..arms(
            (s) => rig.arm3(
              s,
              rig.shoulder(s) + arc(V3(1, 0.05, -s * 0.35), V3(-0.12, 0, s.toDouble()), u) * 0.56,
              pole: arc(V3(0, -0.5, s.toDouble()), V3(-1, -0.4, 0), u),
              thumb: V3.up,
            ),
          )
          ..load(Tool.cable, from: pulley);
        return rig;
      },
      view: 145,
      props: [
        for (final s in const [-1, 1]) ...Gym.tower(pulley(s), V3(0, 0, -s.toDouble())),
      ],
    );
  }

  static ExerciseMotion facePull() {
    const pulley = V3(1.35, 1.62, 0);
    return ExerciseMotion(
      (u) {
        final rig = Stance.split(lean: lerp(2, -2, u));
        rig
          ..arms(
            (s) => rig.arm3(
              s,
              V3(0.6, 1.5, s * 0.06).to(V3(rig.top.x + 0.12, 1.58, s * 0.3), u),
              pole: V3(-0.5, -0.12, s.toDouble()),
              thumb: V3(-0.2, 1, 0),
            ),
          )
          ..ropeFrom(pulley);
        return rig;
      },
      view: 58,
      props: Gym.tower(pulley, V3.forward),
    );
  }

  static ExerciseMotion uprightRow({Tool tool = Tool.barbell, double grip = 0.13, bool one = false}) => ExerciseMotion(
    (u) {
      final rig = Stance.stand(lean: 4, shin: 4, thigh: 5, width: 0.14);
      final wide = tool == Tool.dumbbell ? 0.17 : (tool == Tool.kettlebell ? 0.035 : grip);
      for (final s in const [-1, 1]) {
        if (one && s < 0) {
          Stance.onHip(rig, s);
          continue;
        }
        rig.arm3(
          s,
          V3(rig.top.x + lerp(0.17, 0.2, u), rig.top.y + lerp(-0.57, -0.08, u), s * wide),
          pole: V3(-0.1, lerp(0.1, 0.65, u), s.toDouble()),
        );
      }
      if (tool == Tool.kettlebell) return rig..kettlebellAt(rig.handsCenter, V3.right, const V3(0, -1, 0));
      if (tool == Tool.cable) return rig..cableBar(const V3(0.55, 0.1, 0), half: 0.25);
      return rig..load(tool, hands: one ? const [1] : const [-1, 1], plate: 0.16);
    },
    view: 32,
    props: [if (tool == Tool.cable) ...Gym.tower(const V3(0.55, 0.1, 0), V3.forward)],
  );

  static ExerciseMotion shrug({Tool tool = Tool.barbell}) => ExerciseMotion(
    (u) {
      final rig = Stance.stand(lean: 4, shin: 3, thigh: 4, width: 0.13, shrug: lerp(-0.015, 0.075, u));
      final front = tool.joined;
      rig.arms(
        (s) => rig.arm3(
          s,
          rig.shoulder(s) + V3(front ? 0.13 : 0.02, front ? -0.58 : -0.6, s * (front ? 0.08 : 0.07)),
          pole: V3(-1, 0, s * 0.4),
          thumb: front ? null : V3.forward,
        ),
      );
      if (tool == Tool.hex) return rig..hexBar();
      return rig..load(tool, from: (s) => V3(-0.55, 1.0, s * 0.3), plate: 0.22);
    },
    view: 35,
    props: [
      if (tool == Tool.smith) ...Gym.rails(Stance.stand(lean: 4, shin: 3, thigh: 4).top.x + 0.13),
      if (tool == Tool.machine) ...Gym.stack(-0.65),
    ],
  );

  /// Rotatoren: Unterarm dreht um den angelegten Ellbogen.
  static ExerciseMotion rotation({required bool inward}) {
    final pulley = V3(0.25, 1.12, inward ? 1.25 : -1.25);
    return ExerciseMotion(
      (u) {
        final rig = Stance.stand(lean: 0, width: 0.14);
        final angle = inward ? lerp(48, -62, u) : lerp(-62, 48, u);
        rig.armBent(1, const V3(0.04, -1, 0.06), V3(cosDeg(angle), 0, sinDeg(angle)), 90, thumb: V3.up);
        Stance.onHip(rig, -1);
        return rig..load(Tool.cable, hands: const [1], from: (_) => pulley);
      },
      view: 22,
      props: Gym.tower(pulley, V3(0, 0, inward ? 1 : -1)),
    );
  }

  // Bizeps und Unterarme.

  /// Curls. [turn]: Daumenrichtung über die Bewegung, siehe [CurlGrip].
  static ExerciseMotion curl({
    Tool tool = Tool.dumbbell,
    CurlGrip grip = CurlGrip.under,
    double width = 0.1,
    bool seated = false,
    double incline = 90,
    bool one = false,
    V3? from,
    V3 upper = const V3(0.06, -1, 0),
  }) {
    final hands = one ? const [1] : const [-1, 1];
    return ExerciseMotion(
      (u) {
        final Rig rig;
        if (seated || incline < 90) {
          rig = Stance.bench(incline);
        } else {
          rig = Stance.stand(lean: 2, shin: 4, thigh: 5, width: 0.13);
        }
        for (final s in const [-1, 1]) {
          if (!hands.contains(s)) {
            Stance.rest(rig, s);
            continue;
          }
          final z = tool.joined ? width : 0.1;
          rig.armBent(
            s,
            V3(upper.x, upper.y, s * (seated && incline == 90 ? 0.18 : 0.06)),
            V3(1, 0, s * (z - 0.1)),
            lerp(8, 136, u),
            thumb: V3.up,
          );
          _turnThumb(rig, s, grip, u);
        }
        if (tool == Tool.cable && !one && from != null) return rig..cableBar(from, half: 0.24);
        return rig..load(
          tool,
          hands: hands,
          from: from == null ? null : (s) => V3(from.x, from.y, one ? 0.24 : s * 0.2),
          plate: 0.15,
        );
      },
      view: incline < 80 ? 62 : 42,
      props: [
        if (seated || incline < 90) ...Gym.seat(incline, back: incline < 90),
        if (tool == Tool.cable && from != null) ...Gym.tower(V3(from.x, from.y, one ? 0.24 : 0), V3(from.x.sign, 0, 0)),
      ],
    );
  }

  /// Daumen je nach Griff: Untergriff außen, Obergriff innen, Hammer oben; mit Drehung während der Bewegung.
  static void _turnThumb(Rig rig, int s, CurlGrip grip, double u) {
    final arm = rig.armAt(s);
    final fore = (arm.wrist - arm.elbow).unit;
    final outside = V3(0, 0, s.toDouble()).across(fore, V3.right);
    final hammer = arm.bend.across(fore, V3.up);
    final thumb = switch (grip) {
      CurlGrip.under => outside,
      CurlGrip.over => -outside,
      CurlGrip.hammer => hammer,
      CurlGrip.twisting => arc(hammer, outside, u),
      CurlGrip.zottman => arc(outside, hammer, u),
    };
    rig.turnThumb(s, thumb);
  }

  /// Preacher-Curls: Oberarme auf dem schrägen Polster. [standing]: einarmig hinter der Schrägbank.
  static ExerciseMotion preacher({
    Tool tool = Tool.ez,
    CurlGrip grip = CurlGrip.under,
    bool one = false,
    bool standing = false,
  }) {
    const slope = V3(0.72, -0.69, 0);
    const face = V3(0.69, 0.72, 0);
    const pulley = V3(1.25, 0.15, 0);
    Rig body() =>
        standing ? Stance.stand(lean: 20, shin: 4, thigh: 12, width: 0.15, shift: -0.12) : Stance.bench(90, lean: 16);
    final shoulder = body().shoulder(1);
    final pad = V3(shoulder.x, shoulder.y, one ? shoulder.z : 0) + slope * 0.2 - face * 0.095;
    return ExerciseMotion(
      (u) {
        final rig = body();
        for (final s in const [-1, 1]) {
          if (one && s < 0) {
            standing
                ? Stance.onHip(rig, s)
                : rig.arm3(
                    s,
                    rig.legAt(s).knee + const V3(-0.1, 0.09, 0),
                    pole: V3(-0.5, -0.4, s.toDouble()),
                    flat: true,
                  );
            continue;
          }
          rig.armBent(s, V3(slope.x, slope.y, one ? 0 : s * -0.1), face, lerp(12, 122, u), thumb: V3.up);
          _turnThumb(rig, s, grip, u);
        }
        final hands = one ? const [1] : const [-1, 1];
        if (tool == Tool.cable) {
          return one ? (rig..load(tool, hands: hands, from: (_) => pulley)) : (rig..cableBar(pulley, half: 0.24));
        }
        if (tool == Tool.machine) {
          rig.load(Tool.none);
          for (final s in hands) {
            final arm = rig.armAt(s);
            rig
              ..handle(s)
              ..gear.add(
                Rod(
                  GymMaterial.frame,
                  V3(arm.elbow.x, arm.elbow.y, s * 0.33),
                  V3(arm.grip.x, arm.grip.y, s * 0.33),
                  0.022,
                ),
              )
              ..gear.add(Rod(GymMaterial.steel, V3(arm.grip.x, arm.grip.y, s * 0.33), arm.grip, 0.015));
          }
          return rig;
        }
        return rig..load(tool, hands: hands, plate: 0.15);
      },
      view: 62,
      props: [
        if (!standing) ...Gym.seat(90, back: false),
        Gym.pad(pad, slope, face, length: standing ? 0.7 : 0.36, width: one ? 0.24 : 0.5),
        Rod(GymMaterial.frame, pad - face * 0.03, V3(pad.x + 0.05, 0.02, pad.z), 0.025),
        Rod(GymMaterial.frame, V3(pad.x + 0.05, 0.02, pad.z - 0.25), V3(pad.x + 0.05, 0.02, pad.z + 0.25), 0.022),
        if (tool == Tool.cable) ...Gym.tower(pulley, V3.forward),
        if (tool == Tool.machine) ...Gym.stack(1.05),
      ],
    );
  }

  /// Spider-Curls: bäuchlings auf der Schrägbank, Oberarme hängen senkrecht.
  static ExerciseMotion spider({Tool tool = Tool.ez, CurlGrip grip = CurlGrip.under}) => ExerciseMotion(
    (u) {
      final rig = Stance.chestDown(48, head: -6);
      rig.arms((s) {
        rig.armBent(s, V3(0.06, -1, s * 0.05), V3(1, 0, tool.joined ? s * -0.08 : 0), lerp(6, 128, u), thumb: V3.up);
        _turnThumb(rig, s, grip, u);
      });
      return rig..load(tool, plate: 0.13);
    },
    view: 66,
    props: Stance.chestPad(48),
  );

  static ExerciseMotion concentration({Tool tool = Tool.dumbbell}) {
    const pulley = V3(1.1, 0.12, 0.1);
    return ExerciseMotion(
      (u) {
        final rig = Stance.bench(90, lean: 40, flex: 14, head: -10, knees: 0.36, side: 4);
        rig.arm3(-1, rig.legAt(-1).knee + const V3(-0.08, 0.09, 0.02), pole: const V3(-0.6, 0.2, -1), flat: true);
        rig.armBent(1, V3(0.02, -1, 0.0), const V3(1, 0, -0.35), lerp(10, 128, u), thumb: V3.up);
        _turnThumb(rig, 1, CurlGrip.under, u);
        return rig..load(tool, hands: const [1], from: (_) => pulley);
      },
      view: 28,
      props: [...Gym.seat(90, back: false), if (tool == Tool.cable) ...Gym.tower(pulley, V3.forward)],
    );
  }

  /// Curls am hohen Kabel mit waagerechten Oberarmen.
  static ExerciseMotion highCurl({bool one = false}) {
    V3 pulley(int s) => V3(0.05, 1.8, s * 1.25);
    final hands = one ? const [1] : const [-1, 1];
    return ExerciseMotion(
      (u) {
        final rig = Stance.stand(lean: 0, width: 0.15);
        if (one) Stance.onHip(rig, -1);
        for (final s in hands) {
          rig.armBent(s, V3(0.1, 0.05, s.toDouble()), const V3(0.1, 1, 0), lerp(6, 130, u), thumb: const V3(-1, 0, 0));
        }
        return rig..load(Tool.cable, hands: hands, from: pulley);
      },
      view: 18,
      props: [for (final s in hands) ...Gym.tower(pulley(s), V3(0, 0, s.toDouble()))],
    );
  }

  /// Curls am Kabel in Rückenlage.
  static ExerciseMotion lyingCurl() {
    const pulley = V3(1.05, 0.12, 0);
    return ExerciseMotion(
      (u) {
        final rig = Stance.supine();
        rig
          ..arms(
            (s) => rig.armBent(
              s,
              V3(1, -0.08, s * 0.2),
              V3(-0.1, 1, -s * 0.15),
              lerp(14, 130, u),
              thumb: V3(0, 0, s.toDouble()),
            ),
          )
          ..cableBar(pulley, half: 0.26);
        return rig;
      },
      view: 62,
      props: [Gym.mat(-0.95, 0.4), ...Gym.tower(pulley, V3.forward)],
    );
  }

  /// Bizepsmaschine mit Armauflage vor dem Körper.
  static ExerciseMotion curlMachine() => preacher(tool: Tool.machine);

  /// Handgelenk-Curls sitzend, Unterarme auf den Oberschenkeln; [over]: Handgelenkstrecken im Obergriff.
  static ExerciseMotion wristCurl({Tool tool = Tool.dumbbell, bool over = false}) {
    const pulley = V3(1.15, 0.12, 0);
    return ExerciseMotion(
      (u) {
        final rig = Stance.bench(90, lean: 34, flex: 12, head: -10, knees: 0.15);
        rig.arms((s) {
          final knee = rig.legAt(s).knee;
          final wrist = V3(knee.x + 0.07, knee.y + 0.085, s * 0.15);
          final angle = over ? lerp(-55, 40, u) : lerp(-50, 45, u);
          final palm = V3(cosDeg(angle), sinDeg(angle), 0);
          rig.arm3(
            s,
            wrist + palm * Rig.hand,
            pole: V3(-0.6, -1, s * 0.35),
            handDirection: palm,
            thumb: V3(0, 0, over ? -s.toDouble() : s.toDouble()),
          );
        });
        if (tool == Tool.cable) return rig..cableBar(pulley, half: 0.24);
        return rig..load(tool, plate: 0.12);
      },
      view: 60,
      props: [...Gym.seat(90, back: false), if (tool == Tool.cable) ...Gym.tower(pulley, V3.forward)],
    );
  }
}

/// Griff beim Curl.
enum CurlGrip { under, over, hammer, twisting, zottman }
