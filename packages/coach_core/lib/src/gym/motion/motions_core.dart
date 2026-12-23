import 'dart:math' as math;

import 'exercise_motion.dart';
import 'figure_rig.dart';
import 'gym_gear.dart';
import 'gym_shape.dart';
import 'stances.dart';
import 'vec3.dart';

/// Bauch, seitlicher Rumpf und Rückenstrecker.
abstract final class CoreMotions {
  static ExerciseMotion plank() => ExerciseMotion(
    (u) {
      final rig = Stance.prone(shoulders: 0.335 + 0.006 * u);
      return rig..arms((s) => rig.armBent(s, V3(0.02, -1, 0), V3(1, 0, -s * 0.15), 90, thumb: V3.up));
    },
    view: 66,
    tempo: MotionTempo.hold,
    props: [Gym.mat(-0.15, 1.75)],
  );

  static ExerciseMotion sidePlank() => ExerciseMotion(
    (u) {
      const angle = 18.5;
      final along = V3(cosDeg(angle), sinDeg(angle), 0);
      final rig = Rig(
        pelvis: const V3(0, 0.09, 0) + along * (Rig.leg - 0.01) + V3(0, 0.008 * u, 0),
        basis: Basis.of(f: V3.right, u: along),
      );
      rig
        ..legs((s) => rig.leg3(s, V3(0.02, 0.12 + s * 0.05, 0), pole: V3.right, toe: const V3(-0.1, -0.1, 1)))
        ..armBent(-1, const V3(0.02, -1, 0), V3.right, 90, thumb: V3.up);
      Stance.onHip(rig, 1);
      return rig;
    },
    view: 80,
    tempo: MotionTempo.hold,
    props: [Slab.box(GymMaterial.pad, const V3(0.8, 0.006, 0.1), 1.9, 0.012, 0.8)],
  );

  /// Dead Bug; [ball]: Ball zwischen Händen und Knien.
  static ExerciseMotion deadBug({bool ball = false}) => ExerciseMotion(
    (u) {
      final rig = Rig(pelvis: const V3(0, 0.12, 0), lean: -90, head: 6);
      double out(int s) => math.pow(math.max(0, math.sin(2 * math.pi * u) * s), 0.8).toDouble();
      for (final s in const [-1, 1]) {
        // Rechter Arm mit linkem Bein, danach umgekehrt.
        final arm = out(s);
        final leg = out(-s);
        final resting = ball ? V3(0.38, 0.92, 0) : V3.up;
        rig
          ..arm3(
            s,
            rig.shoulder(s) + arc(resting, const V3(-1, 0.12, 0), arm) * 0.58 + V3(0, 0, ball ? 0 : 0),
            pole: V3(0, -0.2, s.toDouble()),
            thumb: arc(const V3(-1, 0, 0), V3.up, arm),
            flat: true,
          )
          ..legBent(
            s,
            arc(V3.up, const V3(1, 0.12, 0), leg),
            lerp(90, 4, leg),
            front: arc(const V3(-1, 0, 0), V3.up, leg),
          );
      }
      if (ball) rig.gear.add(const Globe(GymMaterial.ball, V3(-0.12, 0.66, 0), 0.19));
      return rig;
    },
    view: 62,
    tempo: MotionTempo.loop(5),
    props: [Gym.mat(-0.95, 0.9)],
  );

  /// Crunch am Boden; [twisting] mit Drehung, [ball] auf dem Gymnastikball.
  static ExerciseMotion crunch({bool twisting = false, bool ball = false}) => ExerciseMotion(
    (u) {
      final Rig rig;
      if (ball) {
        rig = Rig(pelvis: const V3(0.2, 0.52, 0), lean: -78, flex: lerp(-34, 34, u), head: lerp(0, 8, u));
        rig.legs((s) => rig.plant(s, 0.62, 0.18, pole: const V3(0.6, 1, 0)));
      } else {
        rig = Stance.supine(
          flex: lerp(0, 52, u),
          lean: lerp(0, 5, u),
          twist: twisting ? lerp(0, -34, u) : 0,
          head: lerp(4, 6, u),
        );
      }
      Stance.temples(rig, open: 0.65);
      return rig;
    },
    view: 66,
    props: [if (ball) const Globe(GymMaterial.ball, V3(0.0, 0.3, 0), 0.3) else Gym.mat(-0.95, 0.75)],
  );

  static ExerciseMotion bicycle() => ExerciseMotion(
    (u) {
      final wave = math.sin(2 * math.pi * u);
      final rig = Rig(pelvis: const V3(0, 0.12, 0), lean: -88, flex: 44, twist: wave * 34, head: 4);
      Stance.temples(rig, open: 0.65);
      for (final s in const [-1, 1]) {
        // Rechter Ellbogen (Drehung nach links) zum linken Knie.
        final near = (1 + wave * s) / 2;
        final degrees = lerp(16, 112, near);
        rig.legBent(
          s,
          V3(cosDeg(degrees), sinDeg(degrees), 0),
          lerp(6, 108, near),
          front: V3(-sinDeg(degrees), cosDeg(degrees), 0),
        );
      }
      return rig;
    },
    view: 60,
    tempo: MotionTempo.loop(2.4),
    props: [Gym.mat(-0.95, 0.9)],
  );

  /// Crunch am Gerät im Sitzen.
  static ExerciseMotion crunchMachine() => ExerciseMotion(
    (u) {
      final rig = Stance.bench(90, lean: lerp(-6, 8, u), flex: lerp(0, 52, u), seat: 0.5);
      final c = rig.chest;
      rig.arms((s) => rig.arm3(s, rig.top + c.at(0.14, 0.13, s * 0.17), pole: c.at(1, -0.5, s * 0.3), thumb: -c.f));
      final a = rig.top + c.at(-0.13, 0.05, 0);
      rig.gear
        ..add(Slab(GymMaterial.pad, a, c.u * 0.09, c.f * 0.03, c.r * 0.2))
        ..add(Rod(GymMaterial.steel, rig.armAt(-1).grip - c.r * 0.1, rig.armAt(1).grip + c.r * 0.1, 0.016))
        ..add(Rod(GymMaterial.frame, a + c.r * 0.26, const V3(-0.12, 0.72, 0.26), 0.025))
        ..add(Rod(GymMaterial.frame, a - c.r * 0.26, const V3(-0.12, 0.72, -0.26), 0.025))
        ..add(Rod(GymMaterial.frame, a - c.r * 0.26, a + c.r * 0.26, 0.02));
      return rig;
    },
    view: 66,
    props: [
      ...Gym.seat(90, back: false, height: 0.5),
      Gym.roller(const V3(0.5, 0.24, 0), radius: 0.045),
      ...Gym.stack(-0.75),
    ],
  );

  /// Crunch am hohen Kabel, kniend vor dem Turm oder sitzend mit dem Rücken dazu.
  static ExerciseMotion cableCrunch({bool seated = false}) {
    final pulley = V3(seated ? -0.75 : 0.95, 2.08, 0);
    return ExerciseMotion(
      (u) {
        final rig = seated
            ? Stance.bench(90, lean: lerp(4, 24, u), flex: lerp(0, 58, u), head: 6)
            : Stance.kneel(lean: lerp(18, 42, u), thigh: 12, flex: lerp(0, 66, u), head: 8);
        final k = rig.skull;
        rig
          ..arms(
            (s) => rig.arm3(
              s,
              rig.head + k.at(seated ? -0.05 : 0.07, 0.06, s * 0.13),
              pole: rig.chest.at(1, -0.9, s * 0.4),
              thumb: k.u,
            ),
          )
          ..ropeFrom(pulley);
        return rig;
      },
      view: 66,
      props: [
        if (seated) ...Gym.seat(90, back: false) else Gym.mat(-0.6, 0.5),
        ...Gym.tower(pulley, V3(pulley.x.sign, 0, 0)),
      ],
    );
  }

  /// Sit-up; [decline] auf der Schrägbank.
  static ExerciseMotion situp({bool twisting = false, bool decline = false}) {
    const slope = 22.0;
    final along = V3(-cosDeg(slope), -sinDeg(slope), 0);
    final face = V3(-sinDeg(slope), cosDeg(slope), 0);
    return ExerciseMotion(
      (u) {
        final twist = twisting ? -38.0 * math.max(0.0, (u - 0.45) / 0.55) : 0.0;
        final Rig rig;
        if (decline) {
          rig = Rig(
            pelvis: const V3(0, 0.62, 0),
            lean: lerp(-90 - slope, -28, u),
            flex: lerp(4, 44, u),
            twist: twist,
            head: 4,
          );
          rig.legs((s) => rig.leg3(s, V3(0.5, 0.5, s * 0.12), pole: const V3(0.3, 1, 0), toe: const V3(0.9, -0.2, 0)));
        } else {
          rig = Rig(pelvis: const V3(0, 0.12, 0), lean: lerp(-90, -14, u), flex: lerp(4, 44, u), twist: twist, head: 4);
          rig.legs((s) => rig.plant(s, 0.44, 0.13, pole: V3(0.4, 1, s * 0.1)));
        }
        Stance.temples(rig, open: 0.55);
        return rig;
      },
      view: 66,
      props: decline
          ? [
              Gym.pad(const V3(0, 0.62, 0) - face * 0.155 + along * 0.38, along, face, length: 1.05),
              Rod(GymMaterial.frame, const V3(0.05, 0.45, 0), const V3(0.15, 0.02, 0), 0.028),
              Rod(GymMaterial.frame, V3(-0.75, 0.2, 0), const V3(-0.75, 0.02, 0), 0.028),
              const Rod(GymMaterial.frame, V3(-0.75, 0.02, 0), V3(0.5, 0.02, 0), 0.025),
              const Rod(GymMaterial.frame, V3(0.42, 0.02, 0), V3(0.42, 0.6, 0), 0.025),
              Gym.roller(const V3(0.42, 0.58, 0), radius: 0.045),
              Gym.roller(const V3(0.28, 0.72, 0), radius: 0.05),
              const Rod(GymMaterial.frame, V3(0.28, 0.72, 0), V3(0.42, 0.58, 0), 0.02),
            ]
          : [Gym.mat(-0.95, 0.75)],
    );
  }

  static ExerciseMotion hangingRaise() {
    const height = 2.24;
    return ExerciseMotion(
      (u) {
        final lean = lerp(0, -16, u);
        final top = V3(lerp(0, -0.06, u), height - 0.61, 0);
        final rig = Rig(
          pelvis: top - V3(sinDeg(lean), cosDeg(lean), 0) * Rig.spine,
          lean: lean,
          flex: lerp(0, 14, u),
          shrug: 0.02,
        );
        final degrees = lerp(4, 88, u);
        rig
          ..arms((s) => rig.arm3(s, V3(0, height - 0.01, s * 0.24), pole: V3(0, 0, s.toDouble())))
          ..legs((s) => rig.legBent(s, V3(sinDeg(degrees), -cosDeg(degrees), s * 0.02), 8));
        return rig;
      },
      view: 62,
      props: Gym.pullupBar(height),
    );
  }

  /// Beinheben liegend; [incline] auf der Schrägbank mit dem Kopf oben, [flutter] wechselnd kleine Schläge.
  static ExerciseMotion lyingRaise({bool incline = false, bool flutter = false}) {
    const slope = 26.0;
    final along = V3(-cosDeg(slope), sinDeg(slope), 0);
    final face = V3(sinDeg(slope), cosDeg(slope), 0);
    return ExerciseMotion(
      (u) {
        final lift = flutter ? 0.0 : u;
        final rig = incline
            ? Rig(pelvis: const V3(0, 0.62, 0), lean: slope - 90, head: 8)
            : Rig(pelvis: const V3(0, 0.12, 0), lean: -90, flex: flutter ? 22 : 0, head: flutter ? 14 : 4);
        rig.legs((s) {
          final wave = flutter ? 12 + s * math.sin(2 * math.pi * u) * 9 : lerp(incline ? -20 : 5, 88, lift);
          rig.legBent(s, V3(cosDeg(wave), sinDeg(wave), s * 0.02), 5, front: V3(-sinDeg(wave), cosDeg(wave), 0));
        });
        if (incline) {
          rig.arms(
            (s) => rig.arm3(
              s,
              rig.head + along * 0.08 + face * -0.05 + V3(0, 0, s * 0.17),
              pole: face + V3(0, 0, s * 0.7),
              thumb: along,
            ),
          );
        } else {
          rig.arms(
            (s) => rig.arm3(
              s,
              V3(0.1, 0.035, s * 0.24),
              pole: V3(0, 0.1, s.toDouble()),
              flat: true,
              handDirection: V3.forward,
            ),
          );
        }
        return rig;
      },
      view: 70,
      tempo: flutter ? MotionTempo.loop(1) : MotionTempo.lift,
      props: incline
          ? [
              Gym.pad(const V3(0, 0.62, 0) - face * 0.155 + along * 0.38, along, face, length: 1.0),
              const Rod(GymMaterial.frame, V3(-0.02, 0.45, 0), V3(0.05, 0.02, 0), 0.028),
              const Rod(GymMaterial.frame, V3(-0.7, 0.78, 0), V3(-0.8, 0.02, 0), 0.028),
              const Rod(GymMaterial.frame, V3(-0.8, 0.02, 0), V3(0.2, 0.02, 0), 0.025),
              Rod(GymMaterial.steel, const V3(-0.74, 0.93, -0.22), const V3(-0.74, 0.93, 0.22), 0.016),
            ]
          : [Gym.mat(-0.95, 0.95)],
    );
  }

  /// Pallof Press: Der Zug kommt von der rechten Seite. [kind]: stehend, kniend oder liegend.
  static ExerciseMotion pallof({bool kneeling = false, bool lying = false, Tool tool = Tool.cable}) {
    final height = lying ? 0.35 : (kneeling ? 0.8 : 1.24);
    final pulley = V3(lying ? -0.42 : 0.2, height, 1.3);
    return ExerciseMotion(
      (u) {
        final rig = lying
            ? Stance.supine()
            : (kneeling ? Stance.kneel(width: 0.15) : Stance.stand(shin: 8, thigh: 9, width: 0.2));
        final c = rig.chest;
        final center = rig.top + c.f * lerp(0.2, 0.56, u) - c.u * 0.12;
        rig.arms((s) => rig.arm3(s, center + c.r * (s * 0.03), pole: c.at(0, -0.5, s.toDouble()), thumb: c.u));
        rig
          ..gear.add(Rod(GymMaterial.steel, center - c.u * 0.07, center + c.u * 0.07, 0.016))
          ..pull(pulley, center, material: tool == Tool.band ? GymMaterial.band : GymMaterial.cable);
        return rig;
      },
      view: lying ? 62 : 28,
      props: [if (lying) Gym.mat(-0.95, 0.75) else if (kneeling) Gym.mat(-0.6, 0.3), ...Gym.tower(pulley, V3.right)],
    );
  }

  /// Rumpfdrehung am Kabel mit gestreckten Armen, stehend oder sitzend.
  static ExerciseMotion cableTwist({bool seated = false}) {
    final pulley = V3(0.35, seated ? 0.95 : 1.24, 1.3);
    return ExerciseMotion(
      (u) {
        final twist = lerp(42, -42, u);
        final rig = seated
            ? Stance.bench(90, twist: twist)
            : Stance.stand(shin: 8, thigh: 9, width: 0.22, twist: twist);
        final c = rig.chest;
        final center = rig.top + c.f * 0.56 - c.u * 0.1;
        rig
          ..arms((s) => rig.arm3(s, center + c.r * (s * 0.03), pole: c.at(0, -0.7, s.toDouble()), thumb: c.u))
          ..gear.add(Rod(GymMaterial.steel, center - c.u * 0.07, center + c.u * 0.07, 0.016))
          ..pull(pulley, center);
        return rig;
      },
      view: 24,
      props: [if (seated) ...Gym.seat(90, back: false), ...Gym.tower(pulley, V3.right)],
    );
  }

  static ExerciseMotion twistMachine() => ExerciseMotion(
    (u) {
      final rig = Stance.bench(90, twist: lerp(38, -38, u), seat: 0.5);
      final c = rig.chest;
      final center = rig.top + c.f * 0.26 - c.u * 0.16;
      rig.arms((s) => rig.arm3(s, center + c.r * (s * 0.2) + c.u * 0.06, pole: c.at(-0.2, -1, s * 0.8), thumb: c.u));
      rig.gear
        ..add(Slab(GymMaterial.pad, center - c.f * 0.09, c.u * 0.1, c.f * 0.03, c.r * 0.16))
        ..add(Rod(GymMaterial.frame, center - c.f * 0.05 - c.r * 0.22, center - c.f * 0.05 + c.r * 0.22, 0.02))
        ..add(Rod(GymMaterial.frame, center - c.f * 0.05, V3(center.x, 1.75, center.z), 0.022))
        ..add(Rod(GymMaterial.frame, V3(center.x, 1.75, center.z), const V3(0, 1.75, 0), 0.025));
      for (final s in const [-1, 1]) {
        rig
          ..handle(s)
          ..gear.add(
            Rod(GymMaterial.frame, rig.armAt(s).grip - c.u * 0.06, center - c.f * 0.05 + c.r * (s * 0.2), 0.015),
          );
      }
      return rig;
    },
    view: 28,
    tempo: _sway,
    props: [
      ...Gym.seat(90, back: false, height: 0.5),
      Gym.roller(const V3(0.42, 0.68, 0), radius: 0.045),
      ...Gym.stack(-0.7),
      const Rod(GymMaterial.frame, V3(-0.7, 1.55, 0), V3(0, 1.75, 0), 0.03, framed: false),
    ],
  );

  /// Gleichmäßig von einer Seite zur anderen.
  static const _sway = MotionTempo([(0, 1, 1.5), (1, 0, 1.5)]);

  /// Russische Drehungen im Schwebesitz.
  static ExerciseMotion russianTwist({Tool tool = Tool.none}) => ExerciseMotion(
    (u) {
      final rig = Rig(pelvis: const V3(0, 0.12, 0), lean: -42, flex: 10, twist: lerp(48, -48, u), head: 4);
      final c = rig.chest;
      final center = rig.top + c.f * 0.36 - c.u * 0.2;
      rig
        ..legs((s) => rig.leg3(s, V3(0.6, 0.2, s * 0.08), pole: V3(0.2, 1, s * 0.1), toe: const V3(0.6, 0.6, 0)))
        ..arms((s) => rig.arm3(s, center + c.r * (s * 0.045), pole: c.at(0, -1, s * 0.6), thumb: c.u));
      if (tool == Tool.dumbbell) rig.dumbbellAt(center, c.r);
      if (tool == Tool.kettlebell) rig.kettlebellAt(center + c.u * 0.03, c.r, -c.u);
      return rig;
    },
    view: 42,
    tempo: const MotionTempo([(0, 1, 1), (1, 0, 1)]),
    props: [Gym.mat(-0.75, 0.75)],
  );

  /// Drehung im Stand mit Langhantel auf dem Rücken.
  static ExerciseMotion barbellTwist() => ExerciseMotion(
    (u) {
      final rig = Stance.stand(shin: 8, thigh: 9, width: 0.2, twist: lerp(46, -46, u));
      Stance.holdBackBar(rig);
      return rig..bar(center: Stance.backBar(rig), axis: rig.chest.r, plate: 0.13, half: 0.85);
    },
    view: 30,
    tempo: _sway,
  );

  static ExerciseMotion landmineTwist() {
    const pivot = V3(1.75, 0.05, 0);
    return ExerciseMotion(
      (u) {
        final swing = lerp(1, -1, u);
        final rig = Stance.stand(lean: 6, shin: 8, thigh: 10, width: 0.24, twist: swing * 34);
        // Das Ende beschreibt einen Bogen: in der Mitte vor der Brust, seitlich auf Hüfthöhe.
        final end = V3(0.4 - 0.1 * swing.abs(), 1.47 - 0.42 * swing * swing, swing * 0.42);
        final c = rig.chest;
        rig
          ..arms((s) => rig.arm3(s, end + c.r * (s * 0.04), pole: c.at(0, -0.4, s.toDouble()), thumb: c.u))
          ..landmine(pivot, end, plate: 0.13);
        return rig;
      },
      view: 40,
      tempo: _sway,
    );
  }

  /// Seitbeugen; das Gewicht hängt rechts.
  static ExerciseMotion sideBend({Tool tool = Tool.dumbbell}) {
    const pulley = V3(0.05, 0.12, 0.95);
    return ExerciseMotion(
      (u) {
        final rig = Stance.stand(lean: 0, width: 0.15, side: lerp(30, -14, u));
        rig.arm3(1, rig.shoulder(1) + V3(0.02, -0.6, 0.06), pole: const V3(-1, 0, 0.3), thumb: V3.forward);
        Stance.onHip(rig, -1);
        return rig..load(tool, hands: const [1], from: (_) => pulley);
      },
      view: 12,
      props: [if (tool == Tool.cable) ...Gym.tower(pulley, V3.right)],
    );
  }

  static ExerciseMotion mountainClimber() => ExerciseMotion(
    (u) {
      final rig = Stance.prone(shoulders: 0.6);
      final wave = math.sin(2 * math.pi * u);
      for (final s in const [-1, 1]) {
        final near = math.max(0.0, wave * s);
        rig.leg3(
          s,
          V3(0, 0.12, s * 0.09).to(V3(0.68, 0.17, s * 0.09), near),
          pole: arc(const V3(0.3, -1, 0), const V3(1, -0.25, 0), near),
          toe: const V3(0.3, -1, 0),
        );
      }
      return rig..arms(
        (s) => rig.arm3(
          s,
          V3(rig.top.x + 0.08, 0.035, s * 0.2),
          pole: V3(-1, 0.2, s * 0.5),
          flat: true,
          handDirection: V3.forward,
        ),
      );
    },
    view: 68,
    tempo: MotionTempo.loop(1.2),
    props: [Gym.mat(-0.15, 1.6)],
  );

  /// Rollouts kniend mit Ab-Roller, Kurzhanteln oder Stange.
  static ExerciseMotion rollout({Tool tool = Tool.none}) {
    final radius = switch (tool) {
      Tool.none => 0.1,
      Tool.dumbbell => 0.075,
      Tool.ez => 0.14,
      _ => 0.2,
    };
    return ExerciseMotion(
      (u) {
        final thigh = lerp(4, -52, u);
        final lean = lerp(62, 77, u);
        final rig = Stance.kneel(lean: lean, thigh: thigh, flex: lerp(26, 0, u), head: -6);
        final hips = rig.top;
        final height = tool == Tool.dumbbell ? 0.09 : radius;
        final drop = rig.shoulder(1).y - height;
        final ahead = math.sqrt(math.max(0, 0.6 * 0.6 - drop * drop));
        final wheel = V3(hips.x + lerp(ahead * 0.35, ahead, u), height, 0);
        final grip = tool == Tool.none ? 0.11 : (tool == Tool.dumbbell ? 0.19 : 0.22);
        rig.arms(
          (s) => rig.arm3(
            s,
            wheel + V3(0, 0, s * grip),
            pole: V3(-0.6, 0.3, s.toDouble()),
            thumb: tool == Tool.dumbbell ? V3.forward : null,
          ),
        );
        switch (tool) {
          case Tool.none:
            rig.gear
              ..add(Rod(GymMaterial.steel, wheel - V3.right * 0.18, wheel + V3.right * 0.18, 0.016))
              ..add(Rod(GymMaterial.iron, wheel - V3.right * 0.035, wheel + V3.right * 0.035, radius, sides: 20));
          case Tool.dumbbell:
            for (final s in const [-1, 1]) {
              rig.dumbbellAt(rig.armAt(s).grip, V3.forward);
            }
          case Tool.ez:
            rig.ezBar();
          case _:
            rig.bar(plate: radius);
        }
        return rig;
      },
      view: 68,
      tempo: MotionTempo.lower,
      props: [Gym.mat(-0.6, 0.25)],
    );
  }

  /// Rückenstrecker auf der 45°-Bank; [zercher]: Stange in den Ellenbeugen.
  static ExerciseMotion backExtension({bool zercher = false}) {
    final legs = V3(-sinDeg(45), -cosDeg(45), 0);
    const hip = V3(0, 0.95, 0);
    return ExerciseMotion(
      (u) {
        final rig = Rig(pelvis: hip, lean: lerp(128, 45, u), flex: lerp(10, 0, u), head: -4);
        rig.legs(
          (s) => rig.leg3(
            s,
            hip + legs * (Rig.leg - 0.01) + V3(0, 0, s * 0.1),
            pole: const V3(0.7, -0.7, 0),
            toe: const V3(0.7, -0.7, 0),
          ),
        );
        final c = rig.chest;
        if (zercher) {
          rig.arms((s) => rig.armBent(s, c.at(0.65, -1, -s * 0.1), c.at(1, 0.7, 0), 115, thumb: c.u));
          final at = rig.armAt(-1).elbow.to(rig.armAt(1).elbow, 0.5) + rig.armAt(1).bend * 0.055;
          rig.bar(center: at, axis: V3.right, plate: 0.15);
        } else {
          rig.arms(
            (s) => rig.arm3(
              s,
              rig.top + c.at(0.16, -0.08, -s * 0.12),
              pole: c.at(0.4, -1, s * 0.5),
              flat: true,
              thumb: c.u,
            ),
          );
        }
        return rig;
      },
      view: 72,
      props: () {
        const face = V3(0.707, -0.707, 0);
        final pad = hip + legs * 0.14 + face * 0.15;
        final foot = hip + legs * 0.9;
        return [
          Slab(GymMaterial.pad, pad, legs * 0.16, face * 0.035, const V3(0, 0, 0.17)),
          Rod(GymMaterial.frame, pad + face * 0.03, V3(pad.x + 0.1, 0.02, 0), 0.03),
          Rod(GymMaterial.frame, V3(-0.9, 0.05, 0), V3(pad.x + 0.1, 0.05, 0), 0.03),
          Slab(GymMaterial.frame, foot + legs * 0.06, face * 0.16, legs * 0.012, const V3(0, 0, 0.2)),
          Gym.roller(foot - legs * 0.1 - face * 0.1, radius: 0.045),
          Rod(GymMaterial.frame, foot, V3(foot.x - 0.1, 0.05, 0), 0.025),
        ];
      }(),
    );
  }

  /// Rückenstrecker im Sitzen am Gerät.
  static ExerciseMotion backExtensionMachine() => ExerciseMotion(
    (u) {
      final rig = Stance.bench(90, lean: lerp(42, -16, u), flex: lerp(22, 0, u), seat: 0.5);
      final c = rig.chest;
      rig.arms(
        (s) => rig.arm3(s, rig.top + c.at(0.16, -0.1, -s * 0.12), pole: c.at(0.4, -1, s * 0.5), flat: true, thumb: c.u),
      );
      final pad = rig.top + c.at(-0.15, -0.06, 0);
      rig.gear
        ..add(Gym.roller(pad, half: 0.2, radius: 0.055))
        ..add(Rod(GymMaterial.frame, pad + V3.right * 0.24, const V3(-0.05, 0.58, 0.24), 0.025))
        ..add(Rod(GymMaterial.frame, pad - V3.right * 0.24, const V3(-0.05, 0.58, -0.24), 0.025));
      return rig;
    },
    view: 68,
    props: [
      ...Gym.seat(90, back: false, height: 0.5),
      Gym.box(0.58, 0.05, depth: 0.3, width: 0.5),
      ...Gym.stack(-0.85),
    ],
  );

  static ExerciseMotion ballExtension() => ExerciseMotion(
    (u) {
      final rig = Rig(pelvis: const V3(0, 0.66, 0), lean: lerp(112, 64, u), flex: lerp(26, 0, u), head: -4);
      rig.legs((s) => rig.leg3(s, V3(-0.66, 0.13, s * 0.2), pole: const V3(0.5, -1, 0), toe: const V3(0.4, -1, 0)));
      Stance.temples(rig, open: 0.8);
      return rig;
    },
    view: 72,
    props: const [Globe(GymMaterial.ball, V3(0.12, 0.29, 0), 0.29)],
  );

  static ExerciseMotion superman() => ExerciseMotion(
    (u) {
      final rig = Rig(pelvis: const V3(0, 0.12, 0), lean: 90, flex: lerp(0, -26, u), head: -6);
      final lift = lerp(0, 17, u);
      rig
        ..legs((s) => rig.legBent(s, V3(-cosDeg(lift), sinDeg(lift), s * 0.08), 3))
        ..arms((s) {
          final up = lerp(-6, 14, u);
          rig.armBent(s, V3(cosDeg(up), sinDeg(up), s * 0.18), V3.up, 5, thumb: V3.up);
        });
      return rig;
    },
    view: 70,
    tempo: const MotionTempo([(0, 0, 0.4), (0, 1, 1), (1, 1, 1.2), (1, 0, 1)]),
    props: [Gym.mat(-1.0, 1.2)],
  );
}
