import 'dart:math' as math;

import 'exercise_motion.dart';
import 'figure_rig.dart';
import 'gym_gear.dart';
import 'gym_shape.dart';
import 'motions_push.dart';
import 'stances.dart';
import 'vec3.dart';

/// Wo das Gewicht bei Kniebeugen und Ausfallschritten sitzt.
enum Carry { none, back, front, goblet, zercher, sides, shoulders, belt }

/// Beine und Gesäß.
abstract final class LegMotions {
  /// Last je nach Trageweise an die Figur hängen.
  static void carry(Rig rig, Carry how, {Tool tool = Tool.barbell, V3? from, double rail = 1.02}) {
    final c = rig.chest;
    switch (how) {
      case Carry.none:
        rig.arms((s) => rig.arm3(s, rig.top + V3(0.42, 0.0, s * 0.035), pole: V3(0.1, -1, s * 0.8), thumb: V3.up));
      case Carry.back:
        Stance.holdBackBar(rig);
        rig.bar(half: tool == Tool.smith ? 1.0 : 0.92, center: Stance.backBar(rig), axis: c.r);
      case Carry.front:
        final at = rig.top + c.f * 0.13 + c.u * 0.02;
        rig
          ..arms((s) => rig.arm3(s, at + c.r * (0.24 * s), pole: c.at(1, 0.1, s * 0.25)))
          ..bar(center: at, axis: c.r);
      case Carry.goblet:
        final at = rig.top + c.f * 0.23 - c.u * 0.12;
        rig.arms((s) => rig.arm3(s, at + c.r * (0.05 * s), pole: c.at(0.2, -1, s * 0.35), thumb: c.u));
        tool == Tool.kettlebell ? rig.kettlebellAt(at + c.u * 0.04, c.r, -c.u) : rig.dumbbellAt(at - c.u * 0.03, c.u);
      case Carry.zercher:
        rig.arms((s) => rig.armBent(s, c.at(0.55, -1, -s * 0.12), c.at(1, 0.6, 0), 112, thumb: c.u));
        final at = rig.armAt(-1).elbow.to(rig.armAt(1).elbow, 0.5) + (rig.armAt(1).bend) * 0.055;
        if (tool == Tool.cable) {
          rig.gear.add(Rod(GymMaterial.steel, at - c.r * 0.35, at + c.r * 0.35, 0.016));
          rig.pull(from!, at);
        } else {
          rig.bar(center: at, axis: c.r, half: tool == Tool.smith ? 1.0 : 0.92);
        }
      case Carry.sides:
        rig
          ..arms(
            (s) =>
                rig.arm3(s, rig.shoulder(s) + V3(0.03, -0.605, s * 0.09), pole: V3(-1, 0, s * 0.3), thumb: V3.forward),
          )
          ..load(tool);
      case Carry.shoulders:
        rig
          ..arms((s) => rig.arm3(s, rig.top + c.at(0.1, 0.07, s * 0.2), pole: c.at(1, -0.5, s * 0.2), thumb: -c.f))
          ..load(tool);
      case Carry.belt:
        rig.arms((s) => rig.arm3(s, V3(0.47, rail, s * 0.2), pole: V3(0, -1, s * 0.4)));
        final waist = rig.pelvis + rig.base.u * 0.05;
        for (final s in const [-1.0, 1.0]) {
          rig.gear
            ..add(
              Rod(
                GymMaterial.pad,
                waist + rig.base.at(0.12, 0, s * 0.1),
                waist + rig.base.at(-0.08, 0.02, s * 0.17),
                0.028,
              ),
            )
            ..add(
              Rod(
                GymMaterial.cable,
                waist + rig.base.at(0.12, 0, s * 0.1),
                V3(0.1, math.max(0.3, waist.y - 0.35), 0),
                0.012,
              ),
            );
        }
        rig.pull(V3(0.1, math.max(0.3, waist.y - 0.35), 0), from ?? const V3(0.1, 0, 0));
    }
  }

  /// Haltestange vor der Figur.
  static List<GymShape> _rail(double height) => [
    for (final s in const [-1.0, 1.0]) Rod(GymMaterial.frame, V3(0.5, 0, s * 0.4), V3(0.5, height, s * 0.4), 0.025),
    Rod(GymMaterial.steel, V3(0.5, height, -0.42), V3(0.5, height, 0.42), 0.018),
  ];

  /// Kniebeuge in allen Trageweisen.
  static ExerciseMotion squat({
    Carry how = Carry.back,
    Tool tool = Tool.barbell,
    double width = 0.17,
    double out = 14,
    bool toBench = false,
    double depth = 1,
    MotionTempo tempo = MotionTempo.lower,
    double view = 48,
  }) {
    final tall = how != Carry.back;
    const pulley = V3(0.85, 0.12, 0);
    final belt = how == Carry.belt;
    final smith = tool == Tool.smith;
    Rig pose(double u) {
      final d = u * depth;
      final lean = lerp(2, toBench ? 34 : (belt ? 16 : (tall ? 28 : 38)), d);
      final rig = Stance.stand(
        lean: lean,
        shin: lerp(2, toBench ? 16 : (belt ? 18 : (smith ? 22 : 33)), d),
        thigh: lerp(3, toBench ? 86 : (belt ? 80 : 92), d),
        width: width,
        out: out,
        head: -lean * 0.4,
        y: belt ? 0.25 : 0,
      );
      carry(rig, how, tool: tool, from: belt ? const V3(0.1, 0.02, 0) : pulley, rail: 1.2);
      return rig;
    }

    final railX = how == Carry.back ? Stance.backBar(pose(0.5)).x : pose(0.5).armAt(1).elbow.x + 0.04;
    return ExerciseMotion(
      pose,
      view: view,
      tempo: tempo,
      props: [
        if (toBench) ...Gym.crossBench(pose(1).pelvis.x - 0.02, height: pose(1).pelvis.y - 0.1, depth: 0.36),
        if (smith) ...Gym.rails(railX),
        if (tool == Tool.cable) ...Gym.tower(pulley, V3.forward),
        if (belt) ...[
          for (final s in const [-1.0, 1.0]) Slab.box(GymMaterial.frame, V3(0.06, 0.125, s * 0.3), 0.55, 0.25, 0.3),
          ..._rail(1.2),
        ],
      ],
    );
  }

  /// Hackenschmidt und Pendel: Rücken an der Lehne, Schlitten schräg.
  static ExerciseMotion hack({bool pendulum = false}) {
    const slope = V3(-0.5, 0.866, 0);
    const front = V3(0.866, 0.5, 0);
    const feet = V3(0.42, 0.2, 0);
    Rig pose(double u) {
      final tilt = pendulum ? lerp(-22, -38, u) : -30.0;
      final along = V3(sinDeg(tilt), cosDeg(tilt), 0);
      final hip = feet + slope * lerp(0.81, 0.36, u) - front * (pendulum ? lerp(0.12, 0.26, u) : 0.2);
      final rig = Rig(pelvis: hip, lean: tilt, head: 10);
      rig
        ..legs(
          (s) => rig.leg3(s, feet + V3(0, 0, s * 0.17), pole: V3(1, 0.4, s * 0.25), toe: front + V3(0, 0, s * 0.2)),
        )
        ..arms(
          (s) => rig.arm3(
            s,
            rig.top + rig.chest.at(0.12, 0.09, s * 0.22),
            pole: rig.chest.at(0.6, -1, s * 0.4),
            thumb: rig.chest.f,
          ),
        );
      final behind = hip + along * 0.3 - V3(along.y, -along.x, 0) * 0.16;
      rig.gear.add(Gym.pad(behind, along, V3(along.y, -along.x, 0), length: 0.85, width: 0.34));
      for (final s in const [-1, 1]) {
        rig.gear.add(
          Gym.roller(rig.top + rig.chest.at(0.0, 0.09, s * 0.17), half: 0.07, radius: 0.04, axis: rig.chest.f),
        );
      }
      if (pendulum) {
        rig.gear.add(
          Rod(
            GymMaterial.frame,
            behind - V3(along.y, -along.x, 0) * 0.05,
            const V3(-0.95, 1.95, 0),
            0.035,
            framed: false,
          ),
        );
      }
      return rig;
    }

    final low = feet - front * 0.45 - slope * 0.12;
    return ExerciseMotion(
      pose,
      view: 62,
      tempo: MotionTempo.lower,
      props: [
        Slab(GymMaterial.frame, feet - slope * 0.1 + front * 0.03, front * 0.22, slope * 0.02, const V3(0, 0, 0.32)),
        if (!pendulum)
          for (final s in const [-1.0, 1.0])
            Rod(GymMaterial.frame, low + V3(0, 0, s * 0.25), low + slope * 1.75 + V3(0, 0, s * 0.25), 0.025),
        if (pendulum) ...[
          for (final s in const [-1.0, 1.0]) ...[
            Rod(GymMaterial.frame, V3(-0.95, 0, s * 0.4), V3(-0.95, 1.95, s * 0.4), 0.03, framed: false),
          ],
          const Rod(GymMaterial.frame, V3(-0.95, 1.95, -0.4), V3(-0.95, 1.95, 0.4), 0.03, framed: false),
        ],
        const Rod(GymMaterial.frame, V3(-0.6, 0.02, 0), V3(0.6, 0.02, 0), 0.03),
      ],
    );
  }

  /// Hackenschmidt mit der Landmine auf dem oberen Rücken.
  static ExerciseMotion landmineHack() {
    const pivot = V3(-1.75, 0.05, 0);
    return ExerciseMotion(
      (u) {
        final lean = lerp(-14.0, -10.0, u);
        final rig = Rig(pelvis: V3(lerp(-0.2, -0.32, u), lerp(0.88, 0.44, u), 0), lean: lean, head: 6);
        rig.legs((s) => rig.plant(s, 0.12, 0.17, out: 14));
        final end = rig.top - rig.chest.f * 0.12;
        rig
          ..arms((s) => rig.arm3(s, end + V3(0.02, 0.05, s * 0.09), pole: V3(0.8, 0.5, s.toDouble())))
          ..landmine(pivot, end);
        return rig;
      },
      view: 66,
      tempo: MotionTempo.lower,
    );
  }

  static ExerciseMotion wallSit() => ExerciseMotion(
    (u) {
      final rig = Rig(pelvis: V3(0, 0.51 + 0.004 * u, 0), lean: 0);
      rig
        ..legs((s) => rig.plant(s, 0.43, 0.12))
        ..arms((s) => rig.armBent(s, V3(0.05, -1, s * 0.12), V3.forward, 15, thumb: V3.forward));
      return rig;
    },
    view: 58,
    tempo: MotionTempo.hold,
    props: [Slab.box(GymMaterial.wood, const V3(-0.17, 0.8, 0), 0.06, 1.6, 1.0)],
  );

  /// Beinpresse: [slope] 45 schräg, 8 waagerecht sitzend; [calf]: nur die Füße arbeiten.
  static ExerciseMotion legPress({double slope = 45, bool one = false, bool calf = false}) {
    final way = V3(cosDeg(slope), sinDeg(slope), 0);
    final plate = V3(-sinDeg(slope), cosDeg(slope), 0);
    final flat = slope < 30;
    final lean = flat ? -28.0 : -48.0;
    return ExerciseMotion(
      (u) {
        final rig = Rig(pelvis: V3(0, flat ? 0.55 : 0.36, 0), lean: lean, flex: 6, head: 14);
        final stretch = calf ? 0.8 : lerp(0.82, 0.47, u);
        final heel = calf ? lerp(-16, 30, u) : 0.0;
        final hipLine = rig.pelvis + plate * 0.05;
        final foot = hipLine + way * stretch;
        for (final s in const [-1, 1]) {
          if (one && s < 0) {
            rig.plant(s, flat ? 0.42 : 0.5, 0.2, pole: const V3(0.5, 1, 0));
            continue;
          }
          final toe = plate * cosDeg(heel) + way * sinDeg(heel);
          rig.leg3(s, foot + V3(0, 0, s * (one ? 0.1 : 0.14)), pole: V3(-0.4, 1, s * 0.25), toe: toe);
        }
        final ball = rig.legAt(1).ankle + rig.legAt(1).toe * 0.13;
        final at = calf ? ball.dot(way) - hipLine.dot(way) + 0.05 : stretch + 0.085;
        final center = hipLine + way * at + plate * (calf ? 0.22 : 0.04);
        rig
          ..arms(
            (s) =>
                rig.arm3(s, rig.pelvis + rig.base.at(0.02, 0.0, s * 0.27), pole: V3(-1, 0, s * 0.5), thumb: V3.forward),
          )
          ..gear.add(Slab(GymMaterial.frame, center, way * 0.015, plate * 0.22, const V3(0, 0, 0.3)));
        if (!flat) {
          for (final s in const [-1.0, 1.0]) {
            rig.gear.add(
              Rod(
                GymMaterial.iron,
                center + way * 0.08 + V3(0, 0, s * 0.34),
                center + way * 0.08 + V3(0, 0, s * 0.46),
                0.2,
                sides: 20,
              ),
            );
          }
          rig.gear.add(
            Rod(GymMaterial.steel, center + way * 0.08 - V3.right * 0.48, center + way * 0.08 + V3.right * 0.48, 0.02),
          );
        }
        return rig;
      },
      view: 66,
      tempo: calf ? MotionTempo.lift : MotionTempo.lower,
      props: () {
        final body = Rig(pelvis: V3(0, flat ? 0.55 : 0.36, 0), lean: lean);
        final b = body.base;
        final rail = body.pelvis + plate * -0.2;
        return [
          Gym.pad(body.pelvis + b.u * 0.3 - b.f * 0.155, b.u, b.f, length: 0.85, width: 0.36),
          Gym.pad(
            body.pelvis + V3(0.1, flat ? -0.14 : -0.13, 0),
            V3(1, flat ? 0.05 : 0.25, 0),
            V3.up,
            length: 0.36,
            width: 0.36,
          ),
          for (final s in const [-1.0, 1.0]) ...[
            Rod(
              GymMaterial.frame,
              rail + V3(0, 0, s * 0.25) + way * 0.25,
              rail + V3(0, 0, s * 0.25) + way * 1.25,
              0.022,
            ),
            Rod(GymMaterial.frame, V3(-0.4, 0.02, s * 0.25), V3(1.0, 0.02, s * 0.25), 0.022),
            Rod(
              GymMaterial.frame,
              rail + V3(0, 0, s * 0.25) + way * 1.25,
              V3((rail + way * 1.25).x, 0.02, s * 0.25),
              0.022,
            ),
          ],
          if (flat) ...Gym.stack(-0.75),
        ];
      }(),
    );
  }

  /// Sissy-Kniebeuge; [kneeling]: nur nach hinten neigen, [plate]: Scheibe vor der Brust.
  static ExerciseMotion sissy({bool kneeling = false, bool plate = false}) => ExerciseMotion(
    (u) {
      final Rig rig;
      if (kneeling) {
        final tilt = lerp(0, -42, u);
        rig = Stance.kneel(lean: tilt, thigh: -tilt, x: 0.1);
      } else {
        final heel = lerp(8, 42, u);
        final foot = Rig.footAt(1, 0, 0.1, heel: heel, out: 0).ankle;
        final shin = lerp(4, 58, u);
        final tilt = lerp(-2, -42, u);
        final knee = V3(foot.x + Rig.shin * sinDeg(shin), foot.y + Rig.shin * cosDeg(shin), 0);
        rig = Rig(pelvis: knee + V3(sinDeg(tilt), cosDeg(tilt), 0) * Rig.thigh, lean: tilt);
        rig.legs((s) => rig.plant(s, 0, 0.1, heel: heel, out: 0));
      }
      final c = rig.chest;
      if (plate) {
        final at = rig.top + c.at(0.2, -0.14, 0);
        rig
          ..arms((s) => rig.arm3(s, at + c.r * (0.17 * s), pole: c.at(0.1, -1, s * 0.6), thumb: c.u))
          ..plateAt(at, c.f);
      } else {
        rig.arms(
          (s) =>
              rig.arm3(s, rig.top + c.at(0.17, -0.08, -s * 0.12), pole: c.at(0.4, -1, s * 0.4), flat: true, thumb: c.u),
        );
      }
      return rig;
    },
    view: 72,
    tempo: MotionTempo.lower,
    props: [if (kneeling) Gym.mat(-0.5, 0.35)],
  );

  /// Ausfallschritt nach vorn und zurück in den Stand.
  static ExerciseMotion lunge({Carry how = Carry.none, Tool tool = Tool.dumbbell}) => ExerciseMotion(
    (u) {
      final step = math.min(1.0, u * 1.35);
      final sink = math.max(0.0, (u - 0.25) / 0.75);
      final rig = Rig(pelvis: V3(lerp(-0.01, 0.45, step), lerp(0.93, 0.5, sink), 0), lean: lerp(2, 8, u));
      rig
        ..plant(1, 0.9 * step, 0.12, y: 0.12 * math.sin(math.pi * step))
        ..plant(-1, 0, 0.12, heel: 52 * step);
      how == Carry.none ? rig.arms((s) => Stance.onHip(rig, s)) : carry(rig, how, tool: tool);
      return rig;
    },
    view: 62,
    tempo: MotionTempo.lower,
  );

  static ExerciseMotion sideLunge() => ExerciseMotion(
    (u) {
      final step = math.min(1.0, u * 1.3);
      final sink = math.max(0.0, (u - 0.2) / 0.8);
      final rig = Rig(
        pelvis: V3(lerp(-0.01, -0.2, sink), lerp(0.93, 0.56, sink), lerp(0, 0.56, step)),
        lean: lerp(2, 32, sink),
        head: -10 * sink,
      );
      rig
        ..plant(1, 0, 0.09 + 0.78 * step, y: 0.08 * math.sin(math.pi * step), out: 14)
        ..plant(-1, 0, 0.1, out: 4);
      carry(rig, Carry.none);
      return rig;
    },
    view: 25,
    tempo: MotionTempo.lower,
  );

  /// Bulgarische Kniebeuge, hinterer Fuß auf der Bank.
  static ExerciseMotion bulgarian({Carry how = Carry.sides, Tool tool = Tool.dumbbell}) => ExerciseMotion(
    (u) {
      final rig = Rig(pelvis: V3(lerp(0, -0.06, u), lerp(0.89, 0.53, u), 0), lean: lerp(8, 20, u), head: -5);
      rig
        ..plant(1, 0.08, 0.1)
        ..leg3(-1, const V3(-0.62, 0.52, -0.11), pole: const V3(0.5, -1, 0), toe: const V3(-1, -0.3, 0));
      if (how == Carry.none) {
        rig.arms((s) => Stance.onHip(rig, s));
      } else {
        carry(rig, how, tool: tool, from: const V3(0.1, 0.02, 0));
      }
      return rig;
    },
    view: 62,
    tempo: MotionTempo.lower,
    props: [
      ...Gym.crossBench(-0.72),
      if (how == Carry.belt) ...[..._rail(1.02)],
    ],
  );

  static ExerciseMotion stepUp() => ExerciseMotion(
    (u) {
      const height = 0.4;
      final up = math.max(0.0, (u - 0.1) / 0.9);
      final rig = Rig(
        pelvis: V3(lerp(-0.02, 0.4, up), lerp(0.9, 0.93 + height, up), 0),
        lean: 24 * math.sin(math.pi * math.min(1, 0.25 + up * 0.75)) + 2,
      );
      final lift = keyed(up, const [(0, 0), (0.45, 0.08), (1, 1)]);
      rig
        ..plant(1, 0.38, 0.1, y: height)
        ..plant(
          -1,
          0.38 * lift,
          0.1,
          y: height * lift + 0.22 * math.sin(math.pi * lift),
          heel: 34 * math.sin(math.pi * math.min(1, up * 1.6)).abs(),
        );
      rig.arms(
        (s) => rig.armBent(
          s,
          V3(s * 0.25 * math.sin(math.pi * up), -1, s * 0.12),
          V3.forward,
          30 + 40 * up * (1 - up) * 2,
          thumb: V3.forward,
        ),
      );
      return rig;
    },
    view: 62,
    props: [Gym.box(0.43, 0.4)],
  );

  static ExerciseMotion pistol({Tool tool = Tool.none}) => ExerciseMotion(
    (u) {
      final lean = lerp(2.0, 36.0, u);
      final shin = lerp(2.0, 36.0, u);
      final thigh = lerp(3.0, 100.0, u);
      final rig = Rig(
        pelvis: V3(
          Rig.shin * sinDeg(shin) - Rig.thigh * sinDeg(thigh),
          0.08 + Rig.shin * cosDeg(shin) + Rig.thigh * cosDeg(thigh),
          0,
        ),
        lean: lean,
        head: -10 * u,
      );
      rig
        ..plant(1, 0, 0.04, out: 4)
        ..legBent(
          -1,
          V3(sinDeg(lerp(24, 88, u)), -cosDeg(lerp(24, 88, u)), 0),
          lerp(16, 6, u),
          front: V3(0.3, 1, 0),
          toe: const V3(0.4, 1, 0),
        );
      tool == Tool.none ? carry(rig, Carry.none) : carry(rig, Carry.goblet, tool: tool);
      return rig;
    },
    view: 64,
    tempo: MotionTempo.lower,
  );

  /// Beinstrecken im Sitzen oder stehend am Kabel.
  static ExerciseMotion legExtension({bool one = false, bool cable = false}) {
    if (cable) {
      const pulley = V3(-0.9, 0.12, 0.1);
      return ExerciseMotion(
        (u) {
          final rig = Rig(pelvis: const V3(0, 0.93, 0));
          rig
            ..plant(-1, 0, 0.09)
            ..legBent(1, V3(sinDeg(42), -cosDeg(42), 0), lerp(95, 6, u))
            ..arms((s) => rig.arm3(s, V3(0.45, 1.1, s * 0.2), pole: V3(0, -1, s * 0.3)))
            ..ankleCable(1, pulley);
          return rig;
        },
        view: 72,
        props: [
          ...Gym.tower(pulley, const V3(-1, 0, 0)),
          const Rod(GymMaterial.steel, V3(0.46, 1.09, -0.4), V3(0.46, 1.09, 0.4), 0.018),
          for (final s in const [-1.0, 1.0])
            Rod(GymMaterial.frame, V3(0.46, 0, s * 0.4), V3(0.46, 1.09, s * 0.4), 0.025),
        ],
      );
    }
    return ExerciseMotion(
      (u) {
        final rig = Stance.bench(90, seat: 0.56, lean: -8);
        for (final s in const [-1, 1]) {
          final v = one && s < 0 ? 0.0 : u;
          rig.legBent(s, V3(1, 0, s * 0.06), lerp(98, 6, v), toe: null);
        }
        _seatHandles(rig);
        _shinLever(rig, front: true, one: one);
        return rig;
      },
      view: 62,
      props: [..._machineSeat(0.56), ...Gym.stack(-0.65)],
    );
  }

  static List<GymShape> _machineSeat(double height) => [
    Gym.pad(V3(0.13, height - 0.04, 0), V3.forward, V3.up, length: 0.46, width: 0.36),
    Gym.pad(V3(-0.2, height + 0.4, 0), const V3(-0.14, 1, 0), V3.forward, length: 0.62, width: 0.34),
    Rod(GymMaterial.frame, V3(0.1, height - 0.08, 0), const V3(0.1, 0.02, 0), 0.03),
    const Rod(GymMaterial.frame, V3(-0.5, 0.02, 0), V3(0.4, 0.02, 0), 0.03),
    const Rod(GymMaterial.frame, V3(0.4, 0.02, -0.25), V3(0.4, 0.02, 0.25), 0.025),
  ];

  static void _seatHandles(Rig rig) {
    rig.arms((s) {
      rig.arm3(s, rig.pelvis + V3(0.1, 0.0, s * 0.26), pole: V3(-1, 0, s * 0.4), thumb: V3.forward);
      rig.handle(s);
    });
  }

  /// Rolle am Schienbein (vorn) oder über der Ferse (hinten) mit Hebel zum Knie.
  static void _shinLever(Rig rig, {required bool front, bool one = false, double z = 0.3}) {
    final leg = rig.legAt(1);
    final along = (leg.ankle - leg.knee).unit;
    final face = leg.front.across(along, V3.up);
    final at = leg.ankle - along * (front ? 0.04 : 0.0) + face * (front ? 0.085 : -0.085);
    final near = one ? V3(at.x, at.y, leg.ankle.z) : V3(at.x, at.y, 0);
    rig.gear
      ..add(Gym.roller(near, half: one ? 0.09 : 0.21, radius: 0.045))
      ..add(Rod(GymMaterial.frame, V3(leg.knee.x, leg.knee.y, z), V3(at.x, at.y, z), 0.022))
      ..add(Rod(GymMaterial.frame, V3(at.x, at.y, z), near, 0.018));
  }

  /// Beinbeugen am Gerät: `seated`, `lying` oder `standing`.
  static ExerciseMotion legCurl(LegCurl kind, {bool one = false, bool cable = false}) {
    switch (kind) {
      case LegCurl.seated:
        return ExerciseMotion(
          (u) {
            final rig = Stance.bench(90, seat: 0.56, lean: -8);
            for (final s in const [-1, 1]) {
              rig.legBent(s, V3(1, 0, s * 0.06), one && s < 0 ? 95 : lerp(10, 106, u));
            }
            _seatHandles(rig);
            _shinLever(rig, front: false, one: one);
            return rig;
          },
          view: 62,
          props: [
            ..._machineSeat(0.56),
            Gym.roller(const V3(0.33, 0.8, 0)),
            const Rod(GymMaterial.frame, V3(0.33, 0.8, -0.24), V3(0.1, 0.45, -0.24), 0.02),
            ...Gym.stack(-0.65),
          ],
        );
      case LegCurl.lying:
        return ExerciseMotion(
          (u) {
            final rig = Rig(pelvis: const V3(0, 0.7, 0), lean: 90, head: -14);
            rig
              ..legs((s) => rig.legBent(s, V3(-1, -0.02, s * 0.04), one && s < 0 ? 6 : lerp(6, 112, u)))
              ..arms(
                (s) => rig.arm3(
                  s,
                  V3(rig.top.x + 0.12, 0.46, s * 0.24),
                  pole: V3(-0.3, 0, s.toDouble()),
                  thumb: V3.forward,
                ),
              );
            _shinLever(rig, front: false, one: one, z: 0.3);
            return rig;
          },
          view: 70,
          props: [
            Gym.pad(const V3(0.02, 0.545, 0), V3.forward, V3.up, length: 1.35, width: 0.32),
            const Rod(GymMaterial.frame, V3(-0.4, 0.5, 0), V3(-0.4, 0.02, 0), 0.03),
            const Rod(GymMaterial.frame, V3(0.45, 0.5, 0), V3(0.45, 0.02, 0), 0.03),
            const Rod(GymMaterial.frame, V3(-0.6, 0.02, 0), V3(0.8, 0.02, 0), 0.03),
            for (final s in const [-1.0, 1.0])
              Rod(GymMaterial.steel, V3(0.4, 0.46, s * 0.24), V3(0.66, 0.46, s * 0.24), 0.016),
            ...Gym.stack(1.0),
          ],
        );
      case LegCurl.standing:
        const pulley = V3(0.85, 0.12, 0.1);
        return ExerciseMotion(
          (u) {
            final rig = Rig(pelvis: const V3(0, 0.93, 0), lean: 14);
            rig
              ..plant(-1, 0, 0.09)
              ..legBent(1, const V3(0.02, -1, 0.02), lerp(8, 102, u))
              ..arms((s) => rig.arm3(s, V3(0.48, 1.1, s * 0.2), pole: V3(0, -1, s * 0.4)));
            cable ? rig.ankleCable(1, pulley) : _shinLever(rig, front: false, one: true, z: 0.26);
            return rig;
          },
          view: 74,
          props: [
            const Rod(GymMaterial.steel, V3(0.49, 1.09, -0.35), V3(0.49, 1.09, 0.35), 0.018),
            for (final s in const [-1.0, 1.0])
              Rod(GymMaterial.frame, V3(0.49, 0, s * 0.35), V3(0.49, 1.09, s * 0.35), 0.025),
            if (!cable) Slab.box(GymMaterial.pad, const V3(0.13, 0.66, 0), 0.06, 0.2, 0.4),
            if (!cable) const Rod(GymMaterial.frame, V3(0.16, 0.66, 0), V3(0.49, 0.66, 0), 0.022),
            if (!cable) const Rod(GymMaterial.frame, V3(0.49, 0.66, -0.35), V3(0.49, 0.66, 0.35), 0.022),
            if (cable) ...Gym.tower(pulley, V3.forward) else ...Gym.stack(0.85),
          ],
        );
    }
  }

  static ExerciseMotion nordic() => ExerciseMotion(
    (u) {
      final tilt = lerp(0, 62, u);
      final rig = Rig(
        pelvis: V3(Rig.thigh * sinDeg(tilt), 0.07 + Rig.thigh * cosDeg(tilt), 0),
        lean: tilt,
        head: -10 * u,
      );
      rig
        ..legs((s) => Stance.kneelLeg(rig, s, y: 0.02))
        ..arms(
          (s) => rig.arm3(
            s,
            rig.top + V3(0.3, -0.12 - 0.1 * u, s * 0.2),
            pole: V3(-0.6, -1, s * 0.6),
            flat: true,
            handDirection: V3(1, 0.6, 0),
          ),
        );
      return rig;
    },
    view: 72,
    tempo: MotionTempo.lower,
    props: [
      Gym.mat(-0.3, 0.3),
      Gym.roller(const V3(-0.4, 0.17, 0), half: 0.25),
      for (final s in const [-1.0, 1.0]) Rod(GymMaterial.frame, V3(-0.4, 0, s * 0.27), V3(-0.4, 0.17, s * 0.27), 0.022),
    ],
  );

  // Waden.

  /// Wadenheben im Stehen auf einer Kante.
  static ExerciseMotion calfRaise({Carry how = Carry.none, Tool tool = Tool.none, bool one = false}) {
    Rig pose(double u) {
      const y = 0.14;
      final heel = lerp(-18, 34, u);
      final foot = Rig.footAt(1, 0, 0.1, y: y, heel: heel, out: 4).ankle;
      final rig = Rig(pelvis: foot + V3(0, Rig.leg - 0.005, -foot.z), lean: 1);
      for (final s in const [-1, 1]) {
        one && s < 0 ? rig.legBent(s, const V3(0.1, -1, 0), 75) : rig.plant(s, 0, 0.1, y: y, heel: heel, out: 4);
      }
      if (tool == Tool.machine) {
        rig.arms((s) => rig.arm3(s, rig.top + V3(0.16, 0.03, s * 0.2), pole: V3(0.4, -1, s * 0.3), thumb: V3.up));
        for (final s in const [-1, 1]) {
          rig.gear
            ..add(Gym.roller(rig.top + V3(0, 0.08, s * 0.15), half: 0.1, radius: 0.045, axis: V3.forward))
            ..add(Rod(GymMaterial.frame, rig.top + V3(0.08, 0.09, s * 0.15), V3(0.75, 1.6, s * 0.15), 0.022));
        }
      } else if (one && how == Carry.sides) {
        rig.arm3(1, rig.shoulder(1) + const V3(0.03, -0.605, 0.09), pole: const V3(-1, 0, 0.3), thumb: V3.forward);
        _support(rig, -1);
        rig.dumbbell(1);
      } else if (how == Carry.none) {
        rig.arms((s) => _support(rig, s));
      } else {
        carry(rig, how, tool: tool);
      }
      return rig;
    }

    final hold = how == Carry.none && tool != Tool.machine || one && how == Carry.sides;
    return ExerciseMotion(
      pose,
      view: 68,
      props: [
        Gym.box(0.2, 0.14, depth: 0.3, width: 0.5),
        if (tool == Tool.machine) ...Gym.stack(0.85),
        if (tool == Tool.smith) ...Gym.rails(Stance.backBar(pose(0.5)).x),
        if (hold) ...[
          const Rod(GymMaterial.steel, V3(0.52, 1.2, -0.4), V3(0.52, 1.2, 0.4), 0.018),
          for (final s in const [-1.0, 1.0])
            Rod(GymMaterial.frame, V3(0.52, 0, s * 0.4), V3(0.52, 1.2, s * 0.4), 0.025),
        ],
      ],
    );
  }

  static void _support(Rig rig, int s) => rig.arm3(s, V3(0.51, 1.21, s * 0.18), pole: V3(0, -1, s * 0.4));

  static ExerciseMotion seatedCalf({Tool tool = Tool.machine}) => ExerciseMotion(
    (u) {
      final heel = lerp(-16, 32, u);
      final rig = Stance.bench(90);
      rig.legs((s) => rig.plant(s, 0.4, 0.12, y: 0.08, heel: heel, out: 2, pole: const V3(0.6, 1, 0)));
      final knee = rig.legAt(1).knee;
      final pad = V3(knee.x - 0.05, knee.y + 0.1, 0);
      switch (tool) {
        case Tool.dumbbell:
          rig.arms((s) {
            rig.arm3(s, V3(pad.x, pad.y + 0.05, s * 0.12), pole: V3(-0.6, -0.4, s.toDouble()), thumb: V3.forward);
            rig.dumbbell(s);
          });
        case Tool.barbell:
          rig.arms((s) => rig.arm3(s, pad + V3(0, 0, s * 0.27), pole: V3(-0.6, -0.4, s.toDouble())));
          rig.bar(plate: 0.16);
        case _:
          rig
            ..arms((s) => rig.arm3(s, pad + V3(0.08, 0.09, s * 0.12), pole: V3(-0.4, -0.6, s.toDouble()), thumb: V3.up))
            ..gear.add(Gym.roller(pad, half: 0.24, radius: 0.055))
            ..gear.add(Rod(GymMaterial.frame, V3(pad.x, pad.y, 0), V3(0.85, pad.y + 0.05, 0), 0.025))
            ..gear.add(
              Rod(GymMaterial.iron, V3(0.72, pad.y + 0.04, -0.2), V3(0.72, pad.y + 0.04, -0.08), 0.14, sides: 18),
            )
            ..gear.add(
              Rod(GymMaterial.iron, V3(0.72, pad.y + 0.04, 0.08), V3(0.72, pad.y + 0.04, 0.2), 0.14, sides: 18),
            );
      }
      return rig;
    },
    view: 66,
    props: [
      ...Gym.seat(90, back: false),
      Gym.box(0.6, 0.08, depth: 0.28, width: 0.5),
      if (tool == Tool.machine) const Rod(GymMaterial.frame, V3(0.85, 0, 0), V3(0.85, 0.7, 0), 0.03),
    ],
  );

  /// Wadenheben mit vorgebeugtem Oberkörper, Polster auf der Hüfte.
  static ExerciseMotion bentCalf() => ExerciseMotion(
    (u) {
      const y = 0.14;
      final heel = lerp(-18, 32, u);
      final foot = Rig.footAt(1, 0, 0.1, y: y, heel: heel, out: 2).ankle;
      final rig = Rig(pelvis: foot + V3(-0.05, Rig.leg - 0.01, -foot.z), lean: 80, head: -12);
      rig
        ..legs((s) => rig.plant(s, 0, 0.1, y: y, heel: heel, out: 2))
        ..arms((s) => rig.armBent(s, V3(0.12, -1, s * 0.05), V3.forward, 86, thumb: V3.up));
      final pad = rig.pelvis + const V3(0.02, 0.15, 0);
      rig.gear
        ..add(Gym.roller(pad, half: 0.17, radius: 0.055))
        ..add(Rod(GymMaterial.frame, pad, const V3(-0.75, 1.3, 0), 0.025));
      return rig;
    },
    view: 70,
    props: [
      Gym.box(0.2, 0.14, depth: 0.3, width: 0.5),
      Slab.box(GymMaterial.pad, const V3(0.6, 0.72, 0), 0.4, 0.07, 0.5),
      const Rod(GymMaterial.frame, V3(0.6, 0.7, 0), V3(0.6, 0.02, 0), 0.03),
      ...Gym.stack(-0.75),
    ],
  );

  // Ab- und Adduktoren.

  static ExerciseMotion hipMachine({required bool open}) => ExerciseMotion(
    (u) {
      final spread = open ? lerp(6, 36, u) : lerp(36, 5, u);
      final rig = Stance.bench(90, seat: 0.5, lean: -6);
      for (final s in const [-1, 1]) {
        final thigh = V3(cosDeg(spread), 0.0, s * sinDeg(spread));
        rig.legBent(s, thigh, 85, front: V3.up, toe: V3(cosDeg(spread), 0, s * sinDeg(spread)));
        final knee = rig.legAt(s).knee;
        final outward = V3(-sinDeg(spread), 0, s * cosDeg(spread)) * (open ? 0.1 : -0.1);
        final pad = knee + outward - thigh * 0.05;
        rig.gear
          ..add(Slab(GymMaterial.pad, pad, thigh * 0.11, const V3(0, 0.08, 0), outward.unit * 0.025))
          ..add(Rod(GymMaterial.frame, pad, V3(0.02, 0.36, s * 0.12), 0.022))
          ..add(
            Rod(
              GymMaterial.frame,
              rig.legAt(s).ankle + V3(0, -0.095, 0) - thigh * 0.04,
              rig.legAt(s).ankle + V3(0, -0.095, 0) + thigh * 0.18,
              0.02,
            ),
          );
      }
      _seatHandles(rig);
      return rig;
    },
    view: 28,
    props: [..._machineSeat(0.5), ...Gym.stack(-0.65)],
  );

  /// Bein im Stand zur Seite oder vor das Standbein führen (Kabel oder Gerät).
  static ExerciseMotion standingHip({required bool open, bool machine = false}) {
    final pulley = V3(0.02, 0.12, open ? -1.15 : 1.25);
    return ExerciseMotion(
      (u) {
        final degrees = open ? lerp(-3, 38, u) : lerp(30, -12, u);
        final rig = Rig(pelvis: const V3(0, 0.935, -0.02), side: 0);
        rig
          ..plant(-1, 0, 0.09, out: 2)
          ..legBent(1, V3(open ? 0.02 : 0.14, -cosDeg(degrees), sinDeg(degrees)), 4);
        rig.arm3(-1, const V3(0.42, 1.12, -0.16), pole: const V3(0, -1, -0.4));
        machine ? rig.arm3(1, const V3(0.42, 1.12, 0.16), pole: const V3(0, -1, 0.4)) : Stance.onHip(rig, 1);
        if (machine) {
          final leg = rig.legAt(1);
          final along = (leg.ankle - leg.knee).unit;
          final pad = leg.knee - along * 0.08 + V3(0, 0, 0.1);
          rig.gear
            ..add(Gym.roller(pad, half: 0.1, radius: 0.05, axis: V3.forward))
            ..add(Rod(GymMaterial.frame, pad - V3.forward * 0.1, const V3(-0.3, 0.93, 0.09), 0.025))
            ..add(const Rod(GymMaterial.frame, V3(-0.3, 0.93, 0.09), V3(-0.55, 0.93, 0.09), 0.03));
        } else {
          rig.ankleCable(1, pulley);
        }
        return rig;
      },
      view: 14,
      props: [
        const Rod(GymMaterial.steel, V3(0.43, 1.11, -0.3), V3(0.43, 1.11, 0.3), 0.018),
        for (final s in const [-1.0, 1.0]) Rod(GymMaterial.frame, V3(0.43, 0, s * 0.3), V3(0.43, 1.11, s * 0.3), 0.022),
        if (machine) ...Gym.stack(-0.65) else ...Gym.tower(pulley, V3(0, 0, pulley.z.sign)),
      ],
    );
  }

  /// Seitlich liegend das obere Bein heben.
  static ExerciseMotion lyingAbduction() => ExerciseMotion(
    (u) {
      final degrees = lerp(3, 42, u);
      final rig = Rig(
        pelvis: const V3(0, 0.165, 0),
        basis: Basis.of(f: V3.right, u: V3.forward),
        side: 6,
      );
      rig
        ..legBent(-1, const V3(-1, -0.05, 0.35), 45)
        ..legBent(1, V3(-cosDeg(degrees), sinDeg(degrees), -0.02), 3)
        ..armBent(-1, const V3(1, 0.03, 0.15), const V3(-0.5, 0.8, 0.4), 128, thumb: V3.up)
        ..arm3(
          1,
          const V3(0.28, 0.04, 0.38),
          pole: const V3(0, 1, 0.4),
          flat: true,
          handDirection: const V3(0.7, 0, 0.5),
        );
      return rig;
    },
    view: 78,
    props: [Slab.box(GymMaterial.pad, const V3(0, 0.006, 0.1), 2.0, 0.012, 0.8)],
  );

  // Hüftstoß und Hüftstrecken.

  /// Hüftstoß mit dem oberen Rücken auf der Bank (oder dem Ball).
  static ExerciseMotion hipThrust({Tool tool = Tool.barbell, bool ball = false}) => ExerciseMotion(
    (u) {
      final edge = V3(0, ball ? 0.56 : 0.52, 0);
      final lean = lerp(-58, -90, u);
      final rig = Rig(pelvis: edge - V3(sinDeg(lean), cosDeg(lean), 0) * 0.4, lean: lean, head: lerp(14, 24, u));
      rig.legs((s) => rig.plant(s, 0.84, 0.15, pole: V3(0.4, 1, s * 0.15)));
      final lap = rig.pelvis + rig.base.at(0.14, 0.0, 0);
      switch (tool) {
        case Tool.barbell || Tool.smith:
          rig
            ..arms((s) => rig.arm3(s, lap + V3(0, 0.0, s * 0.34), pole: V3(-0.5, 0.2, s.toDouble())))
            ..gear.add(Gym.roller(lap, half: 0.17, radius: 0.045))
            ..bar(center: lap, axis: V3.right, half: tool == Tool.smith ? 1.0 : 0.92);
        case Tool.machine:
          rig
            ..arms(
              (s) => rig.arm3(s, lap + V3(-0.05, 0.0, s * 0.3), pole: V3(-0.5, 0.2, s.toDouble()), thumb: V3.forward),
            )
            ..gear.add(Gym.roller(lap, half: 0.26, radius: 0.06));
          for (final s in const [-1.0, 1.0]) {
            rig.gear
              ..add(Rod(GymMaterial.frame, lap + V3(0, 0, s * 0.27), V3(1.05, 0.3, s * 0.36), 0.025))
              ..add(
                Rod(
                  GymMaterial.iron,
                  V3(lerp(lap.x, 1.05, 0.35), lerp(lap.y, 0.3, 0.35), s * 0.34),
                  V3(lerp(lap.x, 1.05, 0.35), lerp(lap.y, 0.3, 0.35), s * 0.42),
                  0.17,
                  sides: 18,
                ),
              );
          }
        case Tool.dumbbell:
          rig
            ..arms((s) => rig.arm3(s, lap + V3(0, 0.05, s * 0.14), pole: V3(-0.5, 0.2, s.toDouble()), thumb: V3.up))
            ..dumbbellAt(lap + V3.up * 0.02, V3.right);
        case _:
          rig.arms(
            (s) => rig.arm3(
              s,
              rig.top + rig.chest.at(0.17, -0.1, -s * 0.12),
              pole: rig.chest.at(0.3, -1, s * 0.6),
              flat: true,
              thumb: rig.chest.u,
            ),
          );
      }
      return rig;
    },
    view: 66,
    props: [
      if (ball) const Globe(GymMaterial.ball, V3(-0.12, 0.3, 0), 0.3) else ...Gym.crossBench(-0.14),
      if (tool == Tool.smith) ...Gym.rails(0.37),
      if (tool == Tool.machine)
        for (final s in const [-1.0, 1.0]) Rod(GymMaterial.frame, V3(1.05, 0, s * 0.36), V3(1.05, 0.3, s * 0.36), 0.03),
    ],
  );

  /// Beckenheben aus der Rückenlage; [raised]: Füße auf der Bank.
  static ExerciseMotion bridge({Tool tool = Tool.none, bool raised = false}) => ExerciseMotion(
    (u) {
      final lean = lerp(-90, raised ? -128 : -118, u);
      const shoulder = V3(-0.46, 0.125, 0);
      final rig = Rig(pelvis: shoulder - V3(sinDeg(lean), cosDeg(lean), 0) * Rig.spine, lean: lean, head: -90 - lean);
      final feet = raised ? 0.45 : 0.0;
      rig.legs((s) => rig.plant(s, raised ? 0.46 : 0.36, 0.13, y: feet, pole: V3(0.2, 1, s * 0.1)));
      final lap = rig.pelvis + rig.base.at(0.14, 0.02, 0);
      switch (tool) {
        case Tool.barbell:
          rig
            ..arms((s) => rig.arm3(s, lap + V3(0, 0, s * 0.33), pole: V3(-0.4, 0, s.toDouble())))
            ..gear.add(Gym.roller(lap, half: 0.17, radius: 0.045))
            ..bar(center: lap, axis: V3.right, plate: 0.2);
        case Tool.dumbbell:
          rig
            ..arms((s) => rig.arm3(s, lap + V3(0, 0.05, s * 0.14), pole: V3(-0.4, 0, s.toDouble()), thumb: V3.up))
            ..dumbbellAt(lap + V3.up * 0.02, V3.right);
        case _:
          rig.arms(
            (s) => rig.arm3(
              s,
              V3(0.12, 0.035, s * 0.3),
              pole: V3(0, -0.2, s.toDouble()),
              flat: true,
              handDirection: const V3(1, 0, 0),
            ),
          );
      }
      return rig;
    },
    view: 68,
    props: [Gym.mat(-0.95, raised ? 0.2 : 0.65), if (raised) ...Gym.crossBench(0.58)],
  );

  /// Hüftstrecken im Vierfüßlerstand; [bent]: Knie bleibt im rechten Winkel.
  static ExerciseMotion donkeyKick({bool bent = false}) => ExerciseMotion(
    (u) {
      final rig = Stance.allFours();
      Stance.kneelLeg(rig, -1, width: 0.09);
      final angle = lerp(bent ? 0 : 20, 94, u);
      rig
        ..legBent(1, V3(-sinDeg(angle), -cosDeg(angle), 0.03), bent ? 90 : lerp(70, 4, u))
        ..arms(
          (s) => rig.arm3(
            s,
            V3(rig.top.x + 0.05, 0.035, s * 0.19),
            pole: V3(-1, 0, s * 0.3),
            flat: true,
            handDirection: const V3(1, -0.05, 0),
          ),
        );
      return rig;
    },
    view: 72,
    props: [Gym.mat(-0.6, 0.8)],
  );

  /// Hüftstrecken an der Bank, am Kabel oder am Gerät.
  static ExerciseMotion hipExtension(HipExtension kind) {
    switch (kind) {
      case HipExtension.bench:
        return ExerciseMotion(
          (u) {
            final rig = PushMotions.benchSupported(legs: false);
            final degrees = lerp(8, 88, u);
            rig
              ..legBent(1, V3(-sinDeg(degrees), -cosDeg(degrees), 0.06), 5)
              ..arm3(
                1,
                V3(rig.top.x + 0.06, 0.48, -0.08),
                pole: const V3(-1, 0.2, 0.4),
                flat: true,
                handDirection: const V3(1, -0.05, 0),
              );
            return rig;
          },
          view: 74,
          props: Gym.bench(x0: -0.55, x1: 0.68, z: -0.14),
        );
      case HipExtension.cable:
        const pulley = V3(0.85, 0.12, 0.1);
        return ExerciseMotion(
          (u) {
            final degrees = lerp(-14, 34, u);
            final rig = Rig(pelvis: const V3(0, 0.93, 0), lean: 16);
            rig
              ..plant(-1, 0.02, 0.09)
              ..legBent(1, V3(-sinDeg(degrees), -cosDeg(degrees), 0.02), 5)
              ..arms((s) => rig.arm3(s, V3(0.5, 1.14, s * 0.18), pole: V3(0, -1, s * 0.4)))
              ..ankleCable(1, pulley);
            return rig;
          },
          view: 74,
          props: [
            const Rod(GymMaterial.steel, V3(0.51, 1.13, -0.35), V3(0.51, 1.13, 0.35), 0.018),
            for (final s in const [-1.0, 1.0])
              Rod(GymMaterial.frame, V3(0.51, 0, s * 0.35), V3(0.51, 1.13, s * 0.35), 0.022),
            ...Gym.tower(pulley, V3.forward),
          ],
        );
      case HipExtension.machine:
        return ExerciseMotion(
          (u) {
            final rig = Rig(pelvis: const V3(0, 0.93, 0), lean: 58, head: -14);
            final foot = V3(-0.02, 0.4, 0.1).to(const V3(-0.72, 0.48, 0.1), u);
            rig
              ..plant(-1, 0.04, 0.09)
              ..leg3(1, foot, pole: const V3(1, -0.5, 0.1), toe: arc(const V3(0.7, -0.7, 0), const V3(-0.1, -1, 0), u))
              ..arms(
                (s) => rig.arm3(
                  s,
                  V3(rig.top.x + 0.22, rig.top.y - 0.3, s * 0.2),
                  pole: V3(-0.2, -1, s * 0.4),
                  thumb: V3.up,
                ),
              );
            final leg = rig.legAt(1);
            final down = (leg.ankle - leg.knee).unit;
            final sole = leg.ankle + down * 0.1 + leg.toe * 0.05;
            rig.gear
              ..add(Slab(GymMaterial.frame, sole, leg.toe * 0.13, down * 0.012, const V3(0, 0, 0.1)))
              ..add(Rod(GymMaterial.frame, sole + const V3(0, 0, 0.1), const V3(0.05, 0.98, 0.3), 0.025));
            return rig;
          },
          view: 72,
          props: [
            Gym.pad(
              const V3(0.36, 1.0, 0),
              const V3(0.85, 0.53, 0),
              const V3(-0.53, 0.85, 0),
              length: 0.5,
              width: 0.32,
            ),
            const Rod(GymMaterial.frame, V3(0.38, 0.96, 0), V3(0.55, 0.02, 0), 0.03),
            for (final s in const [-1.0, 1.0])
              Rod(GymMaterial.steel, V3(0.4, 0.92, s * 0.2), V3(0.68, 0.9, s * 0.2), 0.016),
            ...Gym.stack(0.95),
          ],
        );
    }
  }

  /// Bäuchlings auf der Bank die gestreckten Beine wechselnd auf und ab.
  static ExerciseMotion reverseFlutter() => ExerciseMotion(
    (u) {
      final rig = Rig(pelvis: const V3(0, 0.6, 0), lean: 90, head: -12);
      final wave = math.sin(2 * math.pi * u) * 11;
      rig
        ..legs((s) => rig.legBent(s, V3(-cosDeg(4 + s * wave), sinDeg(4 + s * wave), s * 0.03), 4))
        ..arms(
          (s) => rig.arm3(s, V3(rig.top.x + 0.22, 0.42, s * 0.17), pole: V3(-0.2, 0, s.toDouble()), thumb: V3.forward),
        );
      return rig;
    },
    view: 72,
    tempo: MotionTempo.loop(1.1),
    props: Gym.bench(x0: -0.06, x1: 1.0),
  );

  // Heben.

  /// Kreuzheben in allen Varianten. [stiff]: Beine fast gestreckt, [sumo]: breiter Stand.
  static ExerciseMotion deadlift({
    Tool tool = Tool.barbell,
    bool sumo = false,
    bool stiff = false,
    bool romanian = false,
  }) {
    final wide = sumo ? 0.36 : 0.12;
    Rig pose(double u) {
      final d = 1 - u;
      final hinge = stiff || romanian;
      final rig = Stance.stand(
        lean: lerp(2, stiff ? 84 : (romanian ? 72 : (sumo ? 50 : 60)), d),
        shin: lerp(2, hinge ? 5 : (sumo ? 10 : 18), d),
        thigh: lerp(3, stiff ? 22 : (romanian ? 36 : (sumo ? 74 : 70)), d),
        width: wide,
        out: sumo ? 32 : 8,
        head: -18 * d,
      );
      final sides = tool == Tool.dumbbell || tool == Tool.kettlebell;
      final grip = sumo ? 0.11 : (sides ? 0.2 : 0.24);
      final x = switch (tool) {
        Tool.hex => 0.06,
        Tool.smith => 0.15,
        _ => lerp(0.13, hinge ? 0.16 : 0.13, d) + (tool == Tool.kettlebell ? 0.02 : 0),
      };
      final z = tool == Tool.hex ? 0.3 : grip;
      final reach = math.sqrt(math.max(0, 0.6 * 0.6 - math.pow(rig.top.x - x, 2) - math.pow(z - Rig.shoulderHalf, 2)));
      final low = tool.joined || tool == Tool.hex ? 0.21 : (tool == Tool.kettlebell ? 0.26 : 0.08);
      final y = math.max(rig.top.y - reach, low);
      rig.arms(
        (s) => rig.arm3(s, V3(x, y, s * z), pole: V3(-1, 0, s * 0.4), thumb: tool == Tool.hex ? V3.forward : null),
      );
      if (tool == Tool.hex) return rig..hexBar();
      return rig..load(tool);
    }

    return ExerciseMotion(
      pose,
      view: 58,
      tempo: romanian || stiff ? _hingeTempo : MotionTempo.lift,
      props: [if (tool == Tool.smith) ...Gym.rails(0.15)],
    );
  }

  /// Beginnt im Stand: erst senken, dann aufrichten.
  static const _hingeTempo = MotionTempo([(1, 1, 0.35), (1, 0, 1.7), (0, 0, 0.2), (0, 1, 1.1)], key: 0);

  static ExerciseMotion zercherDeadlift() => ExerciseMotion((u) {
    final d = 1 - u;
    final rig = Stance.stand(
      lean: lerp(2, 66, d),
      shin: lerp(2, 32, d),
      thigh: lerp(3, 98, d),
      width: 0.17,
      out: 16,
      flex: 12 * d,
      head: -14 * d,
    );
    carry(rig, Carry.zercher);
    return rig;
  }, view: 58);

  /// Good Mornings, stehend oder sitzend.
  static ExerciseMotion goodMorning({Tool tool = Tool.barbell, bool seated = false}) {
    Rig pose(double u) {
      final rig = seated
          ? Stance.bench(90, lean: lerp(0, 52, u), head: -14 * u, knees: 0.3)
          : Stance.stand(lean: lerp(2, 72, u), shin: lerp(2, 6, u), thigh: lerp(4, 36, u), width: 0.14, head: -20 * u);
      Stance.holdBackBar(rig);
      return rig..bar(center: Stance.backBar(rig), axis: V3.right, half: tool == Tool.smith ? 1.0 : 0.92);
    }

    return ExerciseMotion(
      pose,
      view: 64,
      tempo: MotionTempo.lower,
      props: [
        if (seated) ...Gym.seat(90, back: false),
        if (tool == Tool.smith) ...Gym.rails(Stance.backBar(pose(0.6)).x),
      ],
    );
  }

  /// Jefferson Curl: Wirbel für Wirbel abrollen, auf einer Erhöhung.
  static ExerciseMotion jefferson({Tool tool = Tool.none}) => ExerciseMotion(
    (u) {
      final rig = Stance.stand(
        lean: lerp(0, 64, u),
        flex: lerp(0, 76, u),
        thigh: lerp(2, 15, u),
        shin: 1,
        width: 0.09,
        y: 0.4,
        head: 34 * u,
      );
      rig.arms((s) {
        final z = tool == Tool.barbell ? 0.2 : 0.1;
        rig.arm3(s, V3(lerp(0.14, 0.2, u), rig.shoulder(s).y - 0.585, s * z), pole: V3(-0.4, 0, s.toDouble()));
      });
      return rig..load(tool, plate: 0.13);
    },
    view: 72,
    tempo: MotionTempo.lower,
    props: [Gym.box(0.06, 0.4, depth: 0.36, width: 0.5)],
  );

  /// Swing: aus der Hüfte bis auf Brusthöhe.
  static ExerciseMotion swing({Tool tool = Tool.kettlebell, bool one = false}) => ExerciseMotion(
    (u) {
      final d = 1 - u;
      final rig = Stance.stand(
        lean: lerp(-2, 64, d),
        shin: lerp(1, 14, d),
        thigh: lerp(1, 46, d),
        width: 0.24,
        out: 16,
        head: -20 * d,
      );
      final way = arc(const V3(-0.62, -0.8, 0), const V3(1, -0.04, 0), u);
      final at = rig.top + way * 0.575;
      for (final s in const [-1, 1]) {
        if (one && s < 0) {
          rig.armBent(s, V3(lerp(-0.1, -0.5, d), -1, s * 0.5), V3.forward, 20, thumb: V3.forward);
        } else {
          rig.arm3(s, at + V3(0, 0, one ? 0.04 : s * 0.04), pole: V3(0, -0.3, s.toDouble()));
        }
      }
      if (tool == Tool.kettlebell) {
        rig.kettlebellAt(one ? rig.armAt(1).grip : rig.handsCenter, V3.right, way);
      } else {
        rig.dumbbellAt(at + way * 0.05, way);
      }
      return rig;
    },
    view: 64,
    tempo: MotionTempo.quick,
  );

  /// Reißen: vom Boden in einem Zug über den Kopf.
  static ExerciseMotion snatch({Tool tool = Tool.barbell}) {
    final one = tool != Tool.barbell;
    return ExerciseMotion(
      (phase) {
        double k(List<(double, double)> keys) => keyed(phase, keys);
        // Boden, Knie, Streckung, Umsetzen in der Hocke, Aufstehen, Ablassen.
        final lean = k(const [(0, 62), (0.2, 44), (0.32, -4), (0.44, 20), (0.6, 2), (0.72, 2), (1, 62)]);
        final shin = k(const [(0, 20), (0.2, 6), (0.32, 4), (0.44, 26), (0.6, 2), (0.72, 2), (1, 20)]);
        final thigh = k(const [(0, 72), (0.2, 40), (0.32, 2), (0.44, 72), (0.6, 3), (0.72, 3), (1, 72)]);
        final heel = k(const [(0, 0), (0.22, 0), (0.32, 26), (0.42, 0), (1, 0)]);
        final rig = Stance.stand(
          lean: lean,
          shin: shin,
          thigh: thigh,
          width: one ? 0.2 : 0.16,
          out: 14,
          head: -lean * 0.3,
          heel: heel,
        );
        final overhead = k(const [(0, 0), (0.3, 0.06), (0.44, 1), (0.74, 1), (0.94, 0), (1, 0)]);
        final z = one ? 0.1 : 0.42;
        // Hängend, dicht am Körper hoch, dann gestreckt über Kopf.
        final hang = V3(0.14, math.max(rig.top.y - 0.56, tool == Tool.dumbbell ? 0.1 : 0.22), z);
        final middle = V3(rig.top.x + 0.26, rig.top.y + 0.02, z);
        final high = V3(rig.top.x - 0.02, rig.top.y + (one ? 0.58 : 0.54), one ? 0.2 : z);
        final at = overhead < 0.5 ? hang.to(middle, overhead * 2) : middle.to(high, overhead * 2 - 1);
        for (final s in const [-1, 1]) {
          if (one && s < 0) {
            rig.armBent(s, V3(-0.1, -1, s * 0.45), V3.forward, 25, thumb: V3.forward);
          } else {
            rig.arm3(s, V3(at.x, at.y, at.z * s), pole: V3(-0.3, lerp(0.6, -0.6, overhead), s.toDouble()));
          }
        }
        if (tool == Tool.kettlebell) {
          rig.kettlebellAt(
            rig.armAt(1).grip,
            V3.right,
            arc(const V3(0.05, -1, 0), const V3(-0.8, -0.6, 0.2), overhead),
          );
          return rig;
        }
        return rig..load(tool, hands: one ? const [1] : const [-1, 1]);
      },
      view: 48,
      tempo: MotionTempo.loop(4.6, key: 0.66),
    );
  }

  // Ganzkörper.

  /// Burpee; [half]: ohne Liegestütz und Sprung.
  static ExerciseMotion burpee({bool half = false}) => ExerciseMotion(
    (phase) {
      double k(List<(double, double)> keys) => keyed(phase, keys);
      // Stand, Hocke, Stütz, (Liegestütz), Hocke, Stand, (Sprung).
      final x = k(
        half
            ? const [(0, 0), (0.22, 0.02), (0.42, -0.33), (0.55, -0.33), (0.75, 0.02), (1, 0)]
            : const [(0, 0), (0.16, 0.02), (0.3, -0.33), (0.55, -0.33), (0.7, 0.02), (1, 0)],
      );
      final y = k(
        half
            ? const [(0, 0.93), (0.22, 0.42), (0.42, 0.42), (0.55, 0.42), (0.75, 0.42), (1, 0.93)]
            : const [
                (0, 0.93),
                (0.16, 0.42),
                (0.3, 0.42),
                (0.42, 0.18),
                (0.55, 0.42),
                (0.7, 0.42),
                (0.83, 0.94),
                (0.9, 1.14),
                (0.97, 0.93),
                (1, 0.93),
              ],
      );
      final lean = k(
        half
            ? const [(0, 2), (0.22, 66), (0.42, 69), (0.55, 69), (0.75, 66), (1, 2)]
            : const [(0, 2), (0.16, 66), (0.3, 69), (0.42, 81), (0.55, 69), (0.7, 66), (0.83, 2), (1, 2)],
      );
      final back = k(
        half
            ? const [(0, 0), (0.22, 0), (0.42, 1), (0.55, 1), (0.75, 0), (1, 0)]
            : const [(0, 0), (0.16, 0), (0.3, 1), (0.55, 1), (0.7, 0), (1, 0)],
      );
      final down = k(
        half
            ? const [(0, 0), (0.2, 1), (0.77, 1), (0.95, 0), (1, 0)]
            : const [(0, 0), (0.14, 1), (0.72, 1), (0.82, 0), (1, 0)],
      );
      final up = half ? 0.0 : k(const [(0.76, 0), (0.9, 1), (1, 0)]);
      final hop = half ? 0.0 : k(const [(0.83, 0), (0.9, 0.2), (0.97, 0), (1, 0)]);
      const hands = 0.42;
      final lying = back > 0.98;
      final rig = Rig(pelvis: V3(lying ? _plankHip(y).x : x, y, 0), lean: lean, head: -lean * 0.25);
      rig.legs((s) {
        final flat = Rig.footAt(s, 0, 0.11, heel: 24 * down * (1 - back) + 50 * hop * 4);
        final behind = V3(-1.13, 0.12, s * 0.11);
        rig.leg3(
          s,
          flat.ankle.to(behind, back) + V3(0, hop + 0.1 * math.sin(math.pi * back), 0),
          pole: arc(V3(1, 0, s * 0.35), const V3(0.3, -1, 0), back),
          toe: arc(flat.toe, const V3(0.3, -1, 0), back),
        );
      });
      rig.arms((s) {
        final rest = rig.shoulder(s) + V3(0.06, -0.58, s * 0.08);
        final floor = V3(hands, 0.035, s * 0.24);
        final high = rig.shoulder(s) + V3(0.06, 0.6, s * 0.04);
        rig.arm3(
          s,
          rest.to(floor, down).to(high, up),
          pole: arc(V3(-1, 0.2, s * 0.7), V3(0.2, 0, s.toDouble()), up),
          flat: true,
          free: down < 1,
          handDirection: arc(const V3(0.05, -1, 0), V3.forward, down),
        );
      });
      return rig;
    },
    view: 64,
    tempo: MotionTempo.loop(half ? 3.2 : 4.4, key: half ? 0.48 : 0.36),
  );

  static V3 _plankHip(double y) => V3(-1.13 + math.sqrt(math.max(0, 0.855 * 0.855 - (y - 0.12) * (y - 0.12))), y, 0);

  static ExerciseMotion jumpingJack() => ExerciseMotion(
    (u) {
      final air = math.sin(math.pi * u) * 0.07;
      final width = lerp(0.07, 0.36, u);
      final reach = Rig.leg - 0.02;
      final y = 0.08 + math.sqrt(reach * reach - math.pow(width - Rig.hipHalf, 2)) + air;
      final rig = Rig(pelvis: V3(0, y, 0));
      final degrees = lerp(8, 165, u);
      rig
        ..legs((s) => rig.plant(s, 0, width, y: air, heel: 20 * math.sin(math.pi * u), out: 12))
        ..arms(
          (s) => rig.armBent(s, V3(0.04, -cosDeg(degrees), s * sinDeg(degrees)), V3(0.3, 1, 0), 12, thumb: V3.forward),
        );
      return rig;
    },
    view: 8,
    tempo: const MotionTempo([(0, 1, 0.45), (1, 0, 0.45)]),
  );

  /// Tragen im Gehen.
  static ExerciseMotion carryWalk({Tool tool = Tool.dumbbell}) => ExerciseMotion(
    (u) {
      final bob = math.cos(4 * math.pi * u) * 0.012;
      final rig = Rig(pelvis: V3(0, 0.9 - bob, 0), lean: 3, twist: 4 * math.sin(2 * math.pi * u));
      rig.legs((s) {
        final t = (u + (s > 0 ? 0 : 0.5)) % 1;
        // Standphase bis 0,6: Fuß läuft unter dem Körper nach hinten; danach schwingt er nach vorn.
        final stance = t < 0.6;
        final swing = stance ? 0.0 : (t - 0.6) / 0.4;
        final x = stance ? lerp(0.26, -0.26, t / 0.6) : lerp(-0.26, 0.26, swing);
        final heel = stance ? math.max(0.0, (t - 0.42) / 0.18) * 32 : lerp(32, -8, swing);
        rig.plant(s, x, 0.08, y: stance ? 0 : 0.07 * math.sin(math.pi * swing), heel: heel, out: 5);
      });
      rig.arms(
        (s) => rig.arm3(
          s,
          V3(0.03, rig.shoulder(s).y - 0.6, s * (tool == Tool.hex ? 0.31 : 0.27)),
          pole: V3(-1, 0, s * 0.4),
          thumb: V3.forward,
        ),
      );
      return tool == Tool.hex ? (rig..hexBar()) : (rig..load(tool));
    },
    view: 48,
    tempo: MotionTempo.loop(1.5, key: 0.08),
  );
}

enum LegCurl { seated, lying, standing }

enum HipExtension { bench, cable, machine }
