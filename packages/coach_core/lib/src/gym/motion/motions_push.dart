import 'dart:math' as math;

import 'exercise_motion.dart';
import 'figure_rig.dart';
import 'gym_gear.dart';
import 'gym_shape.dart';
import 'stances.dart';
import 'vec3.dart';

/// Drücken, Fliegende, Überzüge, Schultern und Trizeps.
abstract final class PushMotions {
  /// Bankdrücken in allen Winkeln; [grip] ist der halbe Griffabstand.
  static ExerciseMotion press({
    double incline = 0,
    double grip = 0.3,
    Tool tool = Tool.barbell,
    bool neutral = false,
    double view = 58,
  }) {
    final upright = incline >= 80;
    final free = !tool.joined;
    Rig pose(double u) {
      final rig = Stance.bench(incline, reach: lerp(0.02, -0.01, u));
      final c = rig.chest;
      // Schräg und negativ geht es senkrecht nach oben, aufrecht am Gerät nach vorn.
      final way = upright ? c.f : V3.up;
      final slide = tool == Tool.smith ? 0.05 : lerp(0.0, 0.1, u);
      rig.arms((s) {
        final z = free ? lerp(math.min(grip, 0.17), grip + 0.06, u) : grip;
        final off = way * lerp(0.55, incline < 0 ? 0.13 : 0.15, u) - c.u * (upright ? 0.12 : slide);
        rig.arm3(
          s,
          rig.top + off + c.r * (z * s),
          pole: way * -0.8 + c.r * (s * (grip < 0.2 ? 0.25 : 0.75)) - c.u * (grip < 0.2 ? 0.8 : 0.4),
          thumb: neutral ? c.u : c.r * -s.toDouble(),
        );
      });
      switch (tool) {
        case Tool.cable:
          rig.load(tool, from: (s) => _pressPulley(incline, s));
        case Tool.machine:
          rig.load(
            tool,
            from: (s) => upright ? V3(rig.top.x + 0.1, 1.75, s * 0.42) : V3(rig.top.x - 0.75, rig.top.y + 0.1, s * 0.4),
          );
        case _:
          rig.load(tool);
      }
      return rig;
    }

    final top = Stance.bench(incline).top;
    return ExerciseMotion(
      pose,
      view: view,
      tempo: tool == Tool.machine || tool == Tool.cable ? _pushTempo : MotionTempo.lower,
      props: [
        ..._benchFor(incline),
        if (tool == Tool.smith) ...Gym.rails(top.x + 0.05 * cosDeg(incline)),
        if (tool == Tool.cable)
          for (final s in const [-1, 1])
            ...Gym.tower(_pressPulley(incline, s), upright ? const V3(-1, 0, 0) : V3(0, 0, s.toDouble())),
        if (tool == Tool.machine) ...[
          ...Gym.stack(upright ? -0.75 : top.x - 0.95),
          if (upright) Rod(GymMaterial.frame, V3(top.x + 0.1, 1.75, -0.42), V3(top.x + 0.1, 1.75, 0.42), 0.025),
          if (upright) Rod(GymMaterial.frame, const V3(-0.75, 1.55, 0), V3(top.x + 0.1, 1.75, 0), 0.025),
        ],
      ],
    );
  }

  /// Ausgangsstellung mit gestreckten Armen auch dort, wo zuerst gedrückt wird.
  static const _pushTempo = MotionTempo([(1, 1, 0.3), (1, 0, 1.1), (0, 0, 0.35), (0, 1, 1.7)], key: 0);

  static V3 _pressPulley(double incline, int s) =>
      incline >= 80 ? V3(-0.45, 1.05, s * 0.75) : V3(Stance.bench(incline).top.x + 0.05, 0.12, s * 1.0);

  static List<GymShape> _benchFor(double incline) {
    if (incline == 0) return Gym.bench();
    if (incline > 0) return Gym.seat(incline);
    final along = V3(-cosDeg(incline), sinDeg(incline), 0);
    final front = V3(sinDeg(incline), cosDeg(incline), 0);
    final center = const V3(0, 0.56, 0) + along * 0.38 - front * 0.155;
    return [
      Gym.pad(center, along, front, length: 1.1),
      const Rod(GymMaterial.frame, V3(0.1, 0.4, 0), V3(0.2, 0.02, 0), 0.025),
      const Rod(GymMaterial.frame, V3(0.2, 0.02, -0.25), V3(0.2, 0.02, 0.25), 0.022),
      Rod(GymMaterial.frame, center + along * 0.4, V3(center.x - 0.4, 0.02, 0), 0.025),
      const Rod(GymMaterial.frame, V3(0.1, 0.42, 0), V3(0.5, 0.42, 0), 0.025),
      Gym.roller(const V3(0.52, 0.4, 0), radius: 0.045),
    ];
  }

  /// Liegestütz: Hände [hands] und Füße [feet] erhöht, halber Handabstand [grip].
  static ExerciseMotion pushup({
    double grip = 0.29,
    double hands = 0,
    double feet = 0,
    bool ball = false,
    bool turning = false,
  }) {
    final ballHands = ball && hands > 0;
    Rig pose(double phase) {
      final u = turning ? keyed(phase, const [(0, 0), (0.25, 1), (0.45, 0), (1, 0)]) : phase;
      final turn = turning ? keyed(phase, const [(0.45, 0), (0.68, 1), (0.8, 1), (1, 0)]) : 0.0;
      final ankles = feet == 0 ? 0.12 : feet + (ball ? 0.05 : 0.1);
      final shoulders = hands + lerp(0.58, ball ? 0.24 : 0.19, u);
      if (turn > 0) return _turned(turn, shoulders, grip);
      final rig = Stance.prone(shoulders: shoulders, feet: ankles, instep: feet > 0 && ball);
      final x = Stance.prone(shoulders: hands + 0.58, feet: ankles).top.x + 0.03 + (hands > 0 ? 0.02 : 0);
      rig.arms(
        (s) => rig.arm3(
          s,
          V3(x + 0.05, hands + 0.03, s * grip),
          pole: V3(-1, 0.35, s * (grip < 0.2 ? 0.15 : 0.9)),
          handDirection: ballHands ? V3(0.3, -1, -s * 0.3) : const V3(1, -0.05, 0),
          flat: true,
        ),
      );
      return rig;
    }

    final x = Stance.prone(shoulders: hands + 0.58, feet: feet == 0 ? 0.12 : feet + 0.1).top.x + 0.06;
    return ExerciseMotion(
      pose,
      view: 62,
      tempo: turning ? MotionTempo.loop(4.6, key: 0.74) : MotionTempo.lower,
      props: [
        if (hands > 0 && ball)
          Globe(GymMaterial.ball, V3(x, hands - 0.3 + 0.02, 0), 0.3)
        else if (hands > 0)
          ...Gym.crossBench(x + 0.02, height: hands),
        if (feet > 0 && ball)
          Globe(GymMaterial.ball, V3(0.2, feet - 0.3, 0), 0.3)
        else if (feet > 0)
          ...Gym.crossBench(0, height: feet),
      ],
    );
  }

  /// Seitstütz aus dem Liegestütz: Der Körper dreht um den linken Arm auf.
  static Rig _turned(double turn, double shoulders, double grip) {
    final flat = Stance.prone(shoulders: shoulders);
    final rig = Rig(pelvis: flat.pelvis, basis: flat.base.turn(88 * turn), head: -8);
    final hand = V3(flat.top.x + 0.08, 0.03, lerp(-grip, 0, turn));
    rig
      ..arm3(-1, hand, pole: const V3(-1, 0.2, -0.6), handDirection: const V3(1, -0.05, 0), flat: true)
      ..arm3(
        1,
        V3(flat.top.x + 0.08, 0.03, grip).to(rig.shoulder(1) + const V3(0, 0.58, 0), turn) +
            V3(0, 0, 0.3 * math.sin(math.pi * turn)),
        pole: V3(-1, 0.3, 0.6 * (1 - turn)),
        handDirection: const V3(1, -0.05, 0).to(V3.up, turn),
        flat: true,
        free: true,
      );
    rig.legs(
      (s) => rig.leg3(
        s,
        V3(0, 0.12, s * 0.1).to(V3(s > 0 ? 0.08 : 0, s > 0 ? 0.13 : 0.09, 0), turn),
        toe: const V3(0.3, -1, 0).to(const V3(0.1, -0.1, 1), turn),
      ),
    );
    return rig;
  }

  /// Fliegende auf der Bank.
  static ExerciseMotion fly({double incline = 0, Tool tool = Tool.dumbbell}) {
    V3 pulley(int s) => V3(Stance.bench(incline).top.x, 0.12, s * 1.05);
    return ExerciseMotion(
      (u) {
        final rig = Stance.bench(incline);
        final c = rig.chest;
        rig
          ..arms(
            (s) => rig.arm3(
              s,
              rig.shoulder(s) + arc(V3.up + c.r * (s * -0.14), c.r * s.toDouble() - V3.up * 0.06, u) * 0.56,
              pole: arc(V3.up * -0.3 + c.r * s.toDouble(), V3.up * -1 + c.r * (s * 0.2), u),
              thumb: c.u,
            ),
          )
          ..load(tool, from: pulley);
        return rig;
      },
      view: 40,
      tempo: MotionTempo.lower,
      props: [
        ..._benchFor(incline),
        if (tool == Tool.cable)
          for (final s in const [-1, 1]) ...Gym.tower(pulley(s), V3(0, 0, s.toDouble())),
      ],
    );
  }

  /// Fliegende stehend am Kabel; [height] ist die Höhe der Rollen, [end] die Endhöhe der Hände relativ zur Schulter.
  static ExerciseMotion cableFly({required double height, required double end}) {
    V3 pulley(int s) => V3(-0.25, height, s * 1.15);
    return ExerciseMotion(
      (u) {
        final rig = Stance.split(lean: 12);
        rig
          ..arms((s) {
            final out = (pulley(s) - rig.shoulder(s)).unit;
            final open = V3(out.x * 0.4, out.y * 0.8, out.z);
            rig.arm3(
              s,
              rig.shoulder(s) + arc(open, V3(0.95, end, s * -0.3), u) * 0.56,
              pole: arc(const V3(-1, -0.4, 0), V3(-0.1, -0.5, s.toDouble()), u),
              thumb: V3.up,
            );
          })
          ..load(Tool.cable, from: pulley);
        return rig;
      },
      view: 32,
      props: [
        for (final s in const [-1, 1]) ...Gym.tower(pulley(s), V3(0, 0, s.toDouble())),
      ],
    );
  }

  /// Butterfly-Gerät; [reverse]: Reverse Butterfly mit der Brust am Polster.
  static ExerciseMotion pecDeck({bool reverse = false}) => ExerciseMotion(
    (u) {
      final rig = reverse ? Stance.bench(90, lean: 4) : Stance.bench(90);
      final close = reverse ? 1 - u : u;
      rig.arms((s) {
        rig.arm3(
          s,
          rig.shoulder(s) +
              arc(V3(reverse ? -0.1 : 0, 0, s.toDouble()), V3(1, 0, s * (reverse ? 0.05 : -0.22)), close) * 0.56,
          pole: V3(-0.6, -0.3, s * 0.5),
          thumb: V3.up,
        );
        final grip = rig.armAt(s).grip;
        final pivot = V3(rig.top.x, 1.78, s * 0.2);
        rig
          ..handle(s)
          ..gear.add(Rod(GymMaterial.frame, grip + V3.up * 0.06, V3(grip.x, 1.78, grip.z), 0.02))
          ..gear.add(Rod(GymMaterial.frame, V3(grip.x, 1.78, grip.z), pivot, 0.022));
      });
      return rig;
    },
    view: reverse ? 140 : 35,
    props: [
      ...Gym.seat(90, back: !reverse),
      if (reverse) Slab.box(GymMaterial.pad, const V3(0.16, 0.92, 0), 0.07, 0.42, 0.24),
      ...Gym.stack(reverse ? 0.75 : -0.6),
      Rod(GymMaterial.frame, V3(reverse ? 0.75 : -0.6, 1.55, 0), const V3(0, 1.78, 0), 0.025, framed: false),
      const Rod(GymMaterial.frame, V3(0, 1.78, -0.2), V3(0, 1.78, 0.2), 0.03, framed: false),
    ],
  );

  /// Überzüge liegend.
  static ExerciseMotion pullover({Tool tool = Tool.dumbbell, bool ball = false}) => ExerciseMotion(
    (u) {
      final Rig rig;
      if (ball) {
        rig = Rig(pelvis: const V3(0.2, 0.5, 0), lean: -88, head: 4);
        rig.legs((s) => rig.plant(s, 0.64, 0.16, pole: const V3(0.6, 1, 0)));
      } else {
        rig = Stance.bench(0);
      }
      final center = rig.top + arc(V3.up, const V3(-1, 0.02, 0), u) * 0.56;
      rig.arms(
        (s) => rig.arm3(
          s,
          center + V3(0, 0, s * (tool == Tool.barbell ? 0.2 : 0.045)),
          pole: V3(u, 1 - u, s * 0.9),
          thumb: tool == Tool.barbell ? null : arc(V3.up, const V3(-1, 0, 0), u),
        ),
      );
      if (tool == Tool.barbell) {
        rig.bar(plate: 0.16, half: 0.75);
      } else {
        final along = arc(V3.up, const V3(-1, 0, 0), u);
        rig.dumbbellAt(center + along * 0.06, along);
      }
      return rig;
    },
    view: 72,
    tempo: MotionTempo.lower,
    props: ball ? const [Globe(GymMaterial.ball, V3(-0.24, 0.3, 0), 0.3)] : Gym.bench(),
  );

  // Schultern.

  /// Überkopfdrücken. [base]: `stand`, `sit` oder `kneel`.
  static ExerciseMotion overhead({
    Tool tool = Tool.barbell,
    bool seated = false,
    bool one = false,
    bool neck = false,
    bool arnold = false,
  }) {
    final hands = one ? const [1] : const [-1, 1];
    final barX = neck ? -0.1 : 0.13;
    final x = seated ? 0.0 : 0.03;
    Rig pose(double u) {
      final head = neck ? 10.0 : (tool.joined ? -8 * math.sin(math.pi * u) : 0.0);
      final rig = seated ? Stance.bench(90, head: head) : Stance.stand(lean: 0, head: head, width: 0.15);
      final c = rig.chest;
      for (final s in const [-1, 1]) {
        if (!hands.contains(s)) {
          seated ? _onThigh(rig, s) : Stance.onHip(rig, s);
          continue;
        }
        if (arnold) {
          final open = math.min(1.0, u * 1.8);
          rig.arm3(
            s,
            rig.top + V3(lerp(0.24, 0.04, open), lerp(0.02, 0.58, u), s * lerp(0.13, lerp(0.42, 0.2, u), open)),
            pole: arc(V3(0.6, -1, s * 0.05), V3(0.2, -1, s * 0.9), open),
            thumb: arc(V3(0.1, 0, s.toDouble()), V3(0.1, 0, -s.toDouble()) + const V3(0.4, 0, 0), open),
          );
          continue;
        }
        final straight = tool == Tool.smith || tool == Tool.machine;
        final forward = straight ? barX : lerp(tool.joined ? barX : 0.06, neck ? -0.02 : 0.02, u * u);
        final wide = tool.joined || tool == Tool.machine ? (neck ? 0.36 : 0.28) : lerp(0.37, 0.19, u);
        final low = neck ? 0.05 : (tool.joined ? 0.0 : 0.1);
        rig.arm3(
          s,
          rig.top + V3(forward, lerp(low, straight ? 0.57 : 0.6, u), s * wide),
          pole: V3(neck ? -0.1 : 0.25, -1, s * (tool.joined && !neck ? 0.3 : 0.6)),
          thumb: c.r * -s.toDouble(),
        );
      }
      rig.load(tool, hands: hands, from: (s) => V3(-0.45, rig.top.y + 0.28, s * 0.4), hang: V3(0, -0.5, 0.9));
      return rig;
    }

    return ExerciseMotion(
      pose,
      view: neck ? 130 : 38,
      props: [
        if (seated) ...Gym.seat(90, length: 0.62),
        if (tool == Tool.smith) ...Gym.rails(x + barX - 0.03),
        if (tool == Tool.machine) ...Gym.stack(-0.62),
      ],
    );
  }

  static void _onThigh(Rig rig, int s) =>
      rig.arm3(s, rig.legAt(s).knee + const V3(-0.12, 0.09, 0), pole: V3(-0.5, -0.4, s.toDouble()), flat: true);

  /// Drücken mit der Landmine, das Stangenende vor der Schulter.
  static ExerciseMotion landminePress({bool one = false, bool kneeling = false}) {
    final pivot = V3(kneeling ? 1.98 : 1.76, 0.05, one ? 0.16 : 0);
    const length = 2.02;
    return ExerciseMotion(
      (u) {
        final lean = lerp(2.0, 10.0, u);
        final rig = kneeling ? Stance.kneel(lean: lean) : Stance.stand(lean: lean, width: 0.16);
        final degrees = kneeling ? lerp(27, 38.5, u) : lerp(40, 52, u);
        final end = V3(pivot.x - length * cosDeg(degrees), pivot.y + length * sinDeg(degrees), pivot.z);
        if (one) {
          rig.arm3(1, end, pole: const V3(0, -1, 0.25), thumb: V3.up);
          Stance.onHip(rig, -1);
        } else {
          rig.arms((s) => rig.arm3(s, end + V3(0, -0.01, s * 0.045), pole: V3(0, -1, s * 0.5), thumb: V3.up));
        }
        return rig..landmine(pivot, end);
      },
      view: 62,
      props: kneeling ? [Gym.mat(-0.55, 0.2)] : const [],
    );
  }

  /// Seit- und Frontheben. [to]: Endrichtung des rechten Arms (die linke Seite gespiegelt).
  static ExerciseMotion raise({
    required V3 to,
    Tool tool = Tool.dumbbell,
    bool seated = false,
    bool one = false,
    bool neutral = false,
    bool together = false,
    V3 Function(int s)? from,
    double view = 25,
  }) {
    final hands = one ? const [1] : const [-1, 1];
    final front = to.z.abs() < 0.5;
    return ExerciseMotion(
      (u) {
        final rig = seated ? Stance.bench(90) : Stance.stand(lean: 4, shin: 5, thigh: 6, width: 0.14);
        for (final s in const [-1, 1]) {
          if (!hands.contains(s)) {
            seated ? _onThigh(rig, s) : Stance.onHip(rig, s);
            continue;
          }
          final grip = tool.joined ? 0.03 : 0.0;
          final low = V3(front ? 0.28 : 0.12, -1, s * (front ? grip : 0.2));
          final direction = arc(low, V3(to.x, to.y, to.z * s), u);
          final inward = together ? V3(0, 0, -s * (Rig.shoulderHalf - 0.05)) : V3.zero;
          rig.arm3(
            s,
            rig.shoulder(s) + direction * (together ? 0.55 : 0.585) + inward,
            pole: front ? V3(0, -0.2, s.toDouble()) : V3(-1, -0.4, 0),
            thumb: neutral || together
                ? V3.up.across(direction, V3.forward)
                : (front ? null : V3.forward.across(direction, V3.up)),
          );
        }
        if (together) {
          final up = rig.armAt(1).thumb;
          rig.dumbbellAt(rig.handsCenter, up);
        } else if (tool == Tool.cable && !one && from != null) {
          rig.cableBar(from(1));
        } else {
          rig.load(tool, hands: hands, from: from, plate: 0.16);
        }
        return rig;
      },
      view: view,
      props: [
        if (seated) ...Gym.seat(90, back: false),
        if (tool == Tool.cable && from != null)
          ...Gym.tower(from(1), V3(from(1).x < -0.1 ? -1 : 0, 0, from(1).z.abs() < 0.5 ? 0 : from(1).z.sign)),
      ],
    );
  }

  /// Seitheben am Ende der Landmine-Stange.
  static ExerciseMotion landmineRaise() {
    const pivot = V3(0.1, 0.04, -1.55);
    return ExerciseMotion((u) {
      final rig = Stance.stand(lean: 4, width: 0.15);
      final direction = arc(const V3(0.35, -1, -0.35), const V3(0.3, 0.0, 1), u);
      rig.arm3(1, rig.shoulder(1) + direction * 0.575, pole: const V3(-1, -0.3, 0.2), thumb: V3.forward);
      Stance.onHip(rig, -1);
      return rig..landmine(pivot, rig.armAt(1).grip, plate: 0.13);
    }, view: 15);
  }

  // Trizeps.

  /// Armstrecken am hohen Kabel vor dem Körper.
  static ExerciseMotion pushdown({Tool tool = Tool.cable, bool under = false, bool one = false}) {
    const pulley = V3(0.62, 2.08, 0);
    return ExerciseMotion(
      (u) {
        final rig = Stance.stand(lean: 12, shin: 6, thigh: 8, width: 0.13);
        for (final s in const [-1, 1]) {
          if (one && s < 0) {
            Stance.onHip(rig, s);
            continue;
          }
          rig.armBent(
            s,
            V3(0.02, -1, s * 0.04),
            V3(1, 0, tool == Tool.rope ? s * lerp(-0.12, 0.25, u) : -s * 0.1),
            lerp(105, 6, u),
            thumb: tool == Tool.rope
                ? V3(1, 0.4, 0).across(V3(0.3, -1, 0).unit, V3.up)
                : V3(0, 0, under ? s.toDouble() : -s.toDouble()),
          );
        }
        if (one) return rig..load(tool, hands: const [1], from: (_) => const V3(0.62, 2.08, 0.18));
        tool == Tool.rope ? rig.ropeFrom(pulley) : rig.cableBar(pulley, half: 0.24);
        return rig;
      },
      view: 62,
      props: Gym.tower(one ? const V3(0.62, 2.08, 0.18) : pulley, V3.forward),
    );
  }

  /// Armstrecken über Kopf: stehend oder sitzend, mit Gewicht oder mit dem Rücken zum Kabel.
  static ExerciseMotion overheadExtension({
    Tool tool = Tool.dumbbell,
    bool seated = false,
    bool one = false,
    bool neutral = false,
    double? pulley,
  }) {
    final cable = pulley != null;
    // Am hohen Kabel zeigen die Oberarme nach vorn oben, sonst senkrecht nach oben.
    final high = cable && pulley > 1.2;
    final origin = V3(high ? -0.85 : -0.5, pulley ?? 0, one ? 0.18 : 0);
    final upper = high ? const V3(0.8, 0.62, 0) : const V3(0.12, 1, 0);
    return ExerciseMotion(
      (u) {
        final lean = high ? 22.0 : 0.0;
        final rig = seated
            ? Stance.bench(90, lean: high ? 14 : 0)
            : (cable ? Stance.split(lean: high ? lean : 6) : Stance.stand(lean: 0, width: 0.15));
        final single = tool == Tool.dumbbell && !one;
        for (final s in const [-1, 1]) {
          if (one && s < 0) {
            seated ? _onThigh(rig, s) : Stance.onHip(rig, s);
            continue;
          }
          final side = s * (single ? -0.16 : (one ? -0.05 : 0.02));
          final direction = V3(upper.x, upper.y, side);
          rig.armBent(
            s,
            direction,
            V3(-upper.y, upper.x, single ? -s * 0.12 : 0),
            lerp(118, 8, u),
            thumb: neutral || single ? V3(-0.3, 1, 0) : null,
          );
        }
        if (single) {
          final c = rig.handsCenter;
          final fore = (rig.armAt(1).wrist - rig.armAt(1).elbow)
              .to(rig.armAt(-1).wrist - rig.armAt(-1).elbow, 0.5)
              .unit;
          return rig..dumbbellAt(c + fore * 0.03, fore);
        }
        if (cable && !one) {
          neutral ? rig.ropeFrom(origin) : rig.cableBar(origin, half: 0.24);
          return rig;
        }
        return rig..load(tool, hands: one ? const [1] : const [-1, 1], from: (_) => origin, plate: 0.16);
      },
      view: 68,
      props: [
        if (seated) ...Gym.seat(90, back: !cable, length: 0.45),
        if (cable) ...Gym.tower(origin, const V3(-1, 0, 0)),
      ],
    );
  }

  /// Armstrecken liegend (Stirndrücken), flach oder schräg.
  static ExerciseMotion lyingExtension({Tool tool = Tool.ez, double incline = 0, bool neutral = false}) {
    final top = Stance.bench(incline).top;
    final pulley = V3(top.x - 0.85, 0.15, 0);
    return ExerciseMotion(
      (u) {
        final rig = Stance.bench(incline);
        final upper = arc(V3.up, const V3(-1, 0, 0), 0.12);
        rig.arms((s) => rig.armBent(s, upper, V3(-1, -0.12, 0), lerp(112, 6, u), thumb: neutral ? V3.up : null));
        if (tool == Tool.rope) return rig..ropeFrom(pulley);
        if (tool == Tool.cable) return rig..cableBar(pulley, half: 0.24);
        return rig..load(tool, plate: 0.15);
      },
      view: 70,
      props: [..._benchFor(incline), if (tool.pulled) ...Gym.tower(pulley, const V3(-1, 0, 0))],
    );
  }

  /// Kickbacks: [support] mit Knie und Hand auf der Bank, sonst frei vorgebeugt.
  static ExerciseMotion kickback({Tool tool = Tool.dumbbell, bool support = true, bool one = true}) {
    const pulley = V3(1.15, 0.45, 0.2);
    return ExerciseMotion(
      (u) {
        final rig = support ? benchSupported() : Stance.stand(lean: 68, shin: 8, thigh: 30, width: 0.13, head: -20);
        final back = -rig.chest.u;
        for (final s in const [-1, 1]) {
          if (one && s < 0) {
            if (!support) {
              rig.arm3(s, rig.legAt(s).knee + const V3(0.06, 0.05, 0), pole: V3(0.2, -0.4, s.toDouble()), flat: true);
            }
            continue;
          }
          rig.armBent(
            s,
            back + V3(0, 0.12, s * 0.05),
            V3(0.2, -1, 0),
            lerp(92, 5, u),
            thumb: V3(0.6, -0.6, 0).across(back, V3.up),
          );
        }
        return rig
          ..load(tool, hands: one ? const [1] : const [-1, 1], from: (s) => V3(pulley.x, pulley.y, pulley.z * s));
      },
      view: 75,
      props: [
        if (support) ...Gym.bench(x0: -0.55, x1: 0.68, z: -0.14),
        if (tool == Tool.cable) ...Gym.tower(one ? pulley : const V3(1.15, 0.45, 0), V3.forward),
      ],
    );
  }

  /// Linkes Knie und linke Hand auf der Flachbank, rechtes Bein am Boden (auch für Rudern und Hüftstrecken).
  static Rig benchSupported({double twist = 0, bool legs = true}) {
    final rig = Rig(pelvis: const V3(0, 0.92, 0), lean: 82, twist: twist, head: -14);
    rig
      ..leg3(-1, const V3(-0.4, 0.52, -0.13), pole: const V3(1, -0.4, 0), toe: const V3(-1, -0.15, 0))
      ..arm3(
        -1,
        V3(rig.top.x + 0.06, 0.48, -0.19),
        pole: const V3(-1, 0.2, -0.4),
        handDirection: const V3(1, -0.05, 0),
        flat: true,
      );
    if (legs) rig.plant(1, -0.12, 0.2);
    return rig;
  }

  /// Überkreuz-Armstrecken: Kabel über Kreuz, Arme schräg nach oben außen.
  static ExerciseMotion crossover() {
    V3 pulley(int s) => V3(-0.1, 0.12, -s * 1.1);
    return ExerciseMotion(
      (u) {
        final rig = Stance.stand(lean: 4, width: 0.15);
        rig
          ..arms(
            (s) => rig.armBent(
              s,
              V3(0.35, 0.62, s * 0.75),
              V3(-0.35, 0.4, -s.toDouble()),
              lerp(118, 6, u),
              thumb: V3(0, 1, s * 0.2),
            ),
          )
          ..load(Tool.cable, from: pulley);
        return rig;
      },
      view: 20,
      props: [
        for (final s in const [-1, 1]) ...Gym.tower(pulley(s), V3(0, 0, -s.toDouble())),
      ],
    );
  }

  /// Trizepsmaschine mit Armauflage.
  static ExerciseMotion tricepsMachine() => ExerciseMotion(
    (u) {
      final rig = Stance.bench(90, lean: 6);
      const upper = V3(0.86, -0.5, 0);
      rig.arms((s) {
        rig.armBent(s, V3(upper.x, upper.y, s * -0.05), const V3(0.5, 0.86, 0), lerp(118, 8, u), thumb: V3(0, 1, 0));
        rig
          ..handle(s)
          ..gear.add(
            Rod(
              GymMaterial.frame,
              rig.armAt(s).elbow + V3(0, 0, s * 0.09),
              rig.armAt(s).grip + V3(0, 0, s * 0.05),
              0.02,
            ),
          );
      });
      return rig;
    },
    view: 60,
    props: [
      ...Gym.seat(90, length: 0.62),
      Gym.pad(const V3(0.17, 0.78, 0), const V3(0.86, -0.5, 0), const V3(0.5, 0.86, 0), length: 0.3, width: 0.5),
      const Rod(GymMaterial.frame, V3(0.2, 0.74, 0), V3(0.5, 0.02, 0), 0.025),
      ...Gym.stack(-0.62),
    ],
  );

  /// Dips am Barren.
  static ExerciseMotion dips() => ExerciseMotion(
    (u) {
      final lean = lerp(8.0, 26.0, u);
      final shoulder = V3(lerp(0.0, 0.12, u), 1.15 + lerp(0.57, 0.27, u), 0);
      final rig = Rig(
        pelvis: shoulder - V3(sinDeg(lean), cosDeg(lean), 0) * Rig.spine,
        lean: lean,
        shrug: lerp(-0.01, 0.02, u),
      );
      rig
        ..arms((s) => rig.arm3(s, V3(0.03, 1.15, s * 0.27), pole: V3(-1, 0.3, s * 0.35), thumb: V3.forward))
        ..legs((s) => rig.legBent(s, V3(0.15, -1, s * 0.02), 70));
      return rig;
    },
    view: 55,
    tempo: MotionTempo.lower,
    props: [
      for (final s in const [-1.0, 1.0]) ...[
        Rod(GymMaterial.steel, V3(-0.4, 1.13, s * 0.27), V3(0.4, 1.13, s * 0.27), 0.02),
        for (final x in const [-0.36, 0.36]) Rod(GymMaterial.frame, V3(x, 0, s * 0.27), V3(x, 1.13, s * 0.27), 0.022),
      ],
    ],
  );

  static ExerciseMotion benchDips({bool ball = false}) => ExerciseMotion(
    (u) {
      final feet = ball ? 0.62 : 0.0;
      final rig = Rig(pelvis: V3(0.2, lerp(0.53, 0.3, u), 0), lean: lerp(0, 4, u), shrug: lerp(0, 0.03, u));
      rig
        ..arms(
          (s) => rig.arm3(
            s,
            V3(0.08, 0.49, s * 0.2),
            pole: V3(-1, 0.4, s * 0.15),
            handDirection: const V3(1, -0.35, 0),
            flat: true,
          ),
        )
        ..legs(
          (s) => rig.leg3(s, V3(0.98, ball ? feet + 0.05 : 0.09, s * 0.08), pole: V3.up, toe: const V3(0.35, 1, 0)),
        );
      return rig;
    },
    view: 62,
    tempo: MotionTempo.lower,
    props: [...Gym.crossBench(-0.1), if (ball) const Globe(GymMaterial.ball, V3(1.0, 0.3, 0), 0.3)],
  );

  static ExerciseMotion dipMachine() => ExerciseMotion(
    (u) {
      final rig = Stance.bench(90, lean: 8);
      rig
        ..arms(
          (s) => rig.arm3(s, V3(0.12, lerp(0.86, 0.5, u), s * 0.27), pole: V3(-1, 0.1, s * 0.3), thumb: V3.forward),
        )
        ..load(Tool.machine, from: (s) => V3(-0.6, 0.72, s * 0.27));
      return rig;
    },
    view: 58,
    props: [...Gym.seat(90, length: 0.62), ...Gym.stack(-0.68)],
  );
}
