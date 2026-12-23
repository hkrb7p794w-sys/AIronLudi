import 'dart:math' as math;

import 'exercise_motion.dart';
import 'figure_rig.dart';
import 'gym_gear.dart';
import 'gym_shape.dart';
import 'motions_core.dart';
import 'motions_legs.dart';
import 'motions_push.dart';
import 'stances.dart';
import 'vec3.dart';

/// Abläufe der Ergänzung vom 23.12.2026: Widerstandsband, Schlingentrainer, Klimmzugstange, Gewichtheben und
/// Kondition. Wo es geht, aus den vorhandenen Bewegungen zusammengesetzt.
abstract final class MoreMotions {
  static const _bar = 2.24;

  /// Ausschnitt einer Bewegung (Teilbewegung, Pause) mit zusätzlichen Geräten.
  static ExerciseMotion part(
    ExerciseMotion motion, {
    double from = 0,
    double to = 1,
    List<GymShape> props = const [],
    MotionTempo? tempo,
    double? view,
  }) => ExerciseMotion(
    (u) => motion.pose(lerp(from, to, u)),
    props: [...motion.props, ...props],
    view: view ?? motion.view,
    tempo: tempo ?? motion.tempo,
  );

  /// Kreuzheben ab Kniehöhe; die Stange liegt auf Blöcken.
  static ExerciseMotion rackPull() {
    final base = LegMotions.deadlift();
    final bar = base.pose(0.45).armAt(1).grip;
    return part(
      base,
      from: 0.45,
      props: [
        for (final s in const [-1.0, 1.0])
          Slab.box(GymMaterial.wood, V3(bar.x, (bar.y - 0.2) / 2, s * 0.72), 0.4, bar.y - 0.2, 0.24),
      ],
    );
  }

  /// Unten eine Pause.
  static const pause = MotionTempo([(0, 0, 0.35), (0, 1, 1.7), (1, 1, 2), (1, 0, 1.1)]);

  // Klimmzugstange.

  static Rig _hang(double top, {double lean = 0, double shrug = 0, double flex = 0, double x = 0}) {
    final at = V3(x, top, 0);
    return Rig(pelvis: at - V3(sinDeg(lean), cosDeg(lean), 0) * Rig.spine, lean: lean, shrug: shrug, flex: flex);
  }

  static void _onBar(Rig rig, {double grip = 0.24}) =>
      rig.arms((s) => rig.arm3(s, V3(0, _bar - 0.01, s * grip), pole: V3(0.05, -1, s * 0.5)));

  /// Klimmzug mit Unterstützung: Knie auf dem Polster des Geräts oder in der Bandschlaufe.
  static ExerciseMotion assistedPullup({bool band = false}) => ExerciseMotion(
    (u) {
      final rig = _hang(_bar - lerp(0.63, 0.24, u), lean: lerp(0, -12, u), shrug: lerp(0.03, -0.02, u), x: -0.08 * u);
      _onBar(rig, grip: 0.3);
      rig.legs((s) => rig.legBent(s, V3(band && s > 0 ? 0.35 : 0.06, -1, s * 0.02), band && s < 0 ? 40 : 88));
      final knee = rig.legAt(1).knee.to(rig.legAt(-1).knee, 0.5);
      if (band) {
        final loop = rig.legAt(1).knee - rig.legAt(1).front * 0.02 + const V3(0.02, -0.06, 0);
        for (final s in const [-0.05, 0.05]) {
          rig.pull(V3(0.02, _bar, 0.1 + s), loop + V3(0, 0, s), material: GymMaterial.band);
        }
        rig.gear.add(Rod(GymMaterial.band, loop - V3.right * 0.06, loop + V3.right * 0.06, 0.014));
      } else {
        rig.gear
          ..add(Slab.box(GymMaterial.pad, knee + const V3(-0.12, -0.09, 0), 0.42, 0.06, 0.42))
          ..add(Rod(GymMaterial.frame, knee + const V3(0.09, -0.12, 0), V3(0.62, knee.y - 0.12, 0), 0.03));
      }
      return rig;
    },
    view: 125,
    props: [...Gym.pullupBar(_bar), if (!band) ...Gym.stack(0.75)],
  );

  /// Vom Hang in den Stütz über der Stange.
  static ExerciseMotion muscleUp() => ExerciseMotion(
    (u) {
      final lean = keyed(u, const [(0, 0), (0.45, -8), (0.65, 46), (1, 8)]);
      final top = keyed(u, const [(0, -0.63), (0.45, -0.18), (0.65, 0.16), (1, 0.54)]);
      final x = keyed(u, const [(0, -0.02), (0.45, -0.24), (0.65, 0.02), (1, 0.06)]);
      final rig = _hang(_bar + top, lean: lean, x: x);
      final over = keyed(u, const [(0.42, 0), (0.62, 1)]);
      return rig
        ..arms(
          (s) =>
              rig.arm3(s, V3(0, _bar + 0.01, s * 0.28), pole: arc(V3(-0.3, -1, s * 0.6), V3(-1, 0.45, s * 0.35), over)),
        )
        ..legs((s) => rig.legBent(s, V3(lerp(0.12, 0.2, over), -1, s * 0.02), 24));
    },
    view: 60,
    tempo: const MotionTempo([(0, 0, 0.4), (0, 1, 1.9), (1, 1, 0.4), (1, 0, 2.2)]),
    props: Gym.pullupBar(_bar),
  );

  /// Nur die Schulterblätter ziehen den gestreckt hängenden Körper hoch.
  static ExerciseMotion scapularPull() => ExerciseMotion(
    (u) {
      final rig = _hang(_bar - lerp(0.66, 0.585, u), lean: lerp(0, -6, u), shrug: lerp(0.06, -0.015, u));
      _onBar(rig);
      return rig..legs((s) => rig.legBent(s, V3(0.04, -1, s * 0.02), 20));
    },
    view: 160,
    props: Gym.pullupBar(_bar),
  );

  static ExerciseMotion deadHang() => ExerciseMotion(
    (u) {
      final rig = _hang(_bar - 0.635, shrug: 0.03, lean: lerp(-1, 1, u));
      _onBar(rig);
      return rig..legs((s) => rig.legBent(s, V3(0.03, -1, s * 0.02), 10));
    },
    view: 35,
    tempo: MotionTempo.hold,
    props: Gym.pullupBar(_bar),
  );

  /// Beine im Hang: [knees] angewinkelt, sonst gestreckt mit den Zehen bis zur Stange.
  static ExerciseMotion hangingLegs({bool knees = false}) => ExerciseMotion(
    (u) {
      final lean = lerp(0, knees ? -18 : -52, u);
      final rig = _hang(
        _bar - lerp(0.61, knees ? 0.61 : 0.55, u),
        lean: lean,
        flex: lerp(0, knees ? 16 : 22, u),
        x: lerp(0, knees ? -0.06 : -0.24, u),
      );
      _onBar(rig);
      final degrees = lerp(3, knees ? 102 : 142, u);
      return rig..legs(
        (s) => rig.legBent(
          s,
          V3(sinDeg(degrees), -cosDeg(degrees), s * 0.02),
          knees ? lerp(6, 112, u) : 7,
          front: V3(cosDeg(degrees), sinDeg(degrees), 0),
        ),
      );
    },
    view: 64,
    props: Gym.pullupBar(_bar),
  );

  // Stütz am Barren.

  static const _rail = 1.15;

  static List<GymShape> _bars({double height = _rail, double half = 0.27}) => [
    for (final s in const [-1.0, 1.0]) ...[
      Rod(GymMaterial.steel, V3(-0.4, height - 0.02, s * half), V3(0.4, height - 0.02, s * half), 0.02),
      for (final x in const [-0.36, 0.36])
        Rod(GymMaterial.frame, V3(x, 0, s * half), V3(x, height - 0.02, s * half), 0.022),
    ],
  ];

  /// Knieheben im Stütz, Rücken am Polster.
  static ExerciseMotion captainsChair() => ExerciseMotion(
    (u) {
      final rig = Rig(pelvis: const V3(0, 1.02, 0), flex: lerp(0, 12, u));
      final degrees = lerp(4, 98, u);
      return rig
        ..arms((s) => rig.armBent(s, V3(0.08, -1, s * 0.25), V3.forward, 88, thumb: V3.up))
        ..legs(
          (s) => rig.legBent(
            s,
            V3(sinDeg(degrees), -cosDeg(degrees), s * 0.02),
            lerp(5, 105, u),
            front: V3(cosDeg(degrees), sinDeg(degrees), 0),
          ),
        );
    },
    view: 52,
    props: [
      Slab.box(GymMaterial.pad, const V3(-0.17, 1.3, 0), 0.06, 0.6, 0.3),
      for (final s in const [-1.0, 1.0]) ...[
        Slab.box(GymMaterial.pad, V3(0.14, 1.1, s * 0.27), 0.36, 0.05, 0.1),
        Rod(GymMaterial.steel, V3(0.33, 1.1, s * 0.27), V3(0.33, 1.24, s * 0.27), 0.016),
        Rod(GymMaterial.frame, V3(-0.24, 1.07, s * 0.27), V3(0.3, 1.07, s * 0.27), 0.025),
        Rod(GymMaterial.frame, V3(-0.24, 0, s * 0.27), V3(-0.24, 1.6, s * 0.27), 0.03),
      ],
      const Rod(GymMaterial.frame, V3(-0.24, 1.3, -0.27), V3(-0.24, 1.3, 0.27), 0.025),
    ],
  );

  /// L-Sitz auf niedrigen Barren.
  static ExerciseMotion lSit() => ExerciseMotion(
    (u) {
      final rig = Rig(pelvis: V3(0, 0.42 + 0.01 * u, 0), lean: 4, shrug: -0.02);
      return rig
        ..arms((s) => rig.arm3(s, V3(0.1, 0.33, s * 0.25), pole: V3(-1, 0, s * 0.2), thumb: V3.forward))
        ..legs((s) => rig.legBent(s, V3(1, 0.02 + 0.02 * u, s * 0.03), 4, toe: const V3(1, 0.45, 0)));
    },
    view: 66,
    tempo: MotionTempo.hold,
    props: _bars(height: 0.34, half: 0.25),
  );

  // Rudern und Ziehen mit Band und Schlinge.

  /// Schräg in den Schlingen: [push] drückt mit dem Gesicht nach unten, sonst Rudern.
  static ExerciseMotion straps({bool push = false}) {
    const anchor = V3(0, 2.3, 0);
    return ExerciseMotion(
      (u) {
        if (push) {
          final rig = Stance.prone(shoulders: lerp(0.95, 0.56, u));
          final x = Stance.prone(shoulders: 0.95).top.x + 0.05;
          rig.arms((s) => rig.arm3(s, V3(x, 0.4, s * 0.27), pole: V3(-1, 0.35, s * 0.8)));
          return _straps(rig, V3(x, 2.3, 0));
        }
        // Körper als gerade Linie über den Fersen.
        const heel = V3(0.72, 0.07, 0);
        final angle = lerp(38, 58, u);
        final rig = Rig(pelvis: heel + V3(-cosDeg(angle), sinDeg(angle), 0) * (Rig.leg - 0.004), lean: angle - 90);
        rig.legs((s) => rig.leg3(s, heel + V3(0, 0, s * 0.09), pole: V3.up, toe: const V3(0.35, 1, 0)));
        final hands = V3(-0.02, 1.32, 0);
        rig.arms((s) => rig.arm3(s, hands + V3(0, 0, s * 0.17), pole: V3(0, -1, s * 0.3), thumb: const V3(-0.5, 1, 0)));
        return _straps(rig, anchor);
      },
      view: 62,
      tempo: push ? MotionTempo.lower : MotionTempo.lift,
      props: Gym.pullupBar(2.3, x: push ? Stance.prone(shoulders: 0.95).top.x + 0.05 : 0),
    );
  }

  static Rig _straps(Rig rig, V3 anchor) {
    for (final s in const [-1, 1]) {
      rig
        ..handle(s)
        ..pull(anchor + V3(0, 0, s * 0.06), rig.armAt(s).grip, material: GymMaterial.band);
    }
    return rig;
  }

  /// Langsitz, Band um die Füße: Zug zum Bauch.
  static ExerciseMotion bandRow() => ExerciseMotion(
    (u) {
      final rig = Rig(pelvis: const V3(0, 0.11, 0), lean: lerp(8, -4, u), reach: lerp(0.02, -0.01, u));
      rig
        ..legs((s) => rig.leg3(s, V3(0.83, 0.1, s * 0.09), pole: V3.up, toe: const V3(0.15, 1, 0)))
        ..arms(
          (s) => rig.arm3(
            s,
            V3(lerp(0.6, 0.17, u), lerp(0.36, 0.3, u), s * lerp(0.1, 0.17, u)),
            pole: V3(-0.6, -0.6, s * 0.3),
            thumb: V3.up,
          ),
        )
        ..load(Tool.band, from: (s) => V3(0.9, 0.2, s * 0.09));
      return rig;
    },
    view: 62,
    props: [Gym.mat(-0.35, 1.05)],
  );

  /// Kniend, Band oben befestigt: Zug zur Brust.
  static ExerciseMotion bandPulldown() {
    const anchor = V3(0.35, 2.2, 0);
    return ExerciseMotion(
      (u) {
        final rig = Stance.kneel(lean: lerp(8, -4, u), width: 0.13);
        rig
          ..arms(
            (s) => rig.arm3(
              s,
              rig.top + V3(lerp(0.2, 0.17, u), lerp(0.53, 0.0, u), s * lerp(0.18, 0.3, u)),
              pole: V3(0.05, -1, s * 0.6),
              thumb: V3(-0.6, 0, -s * 0.8),
            ),
          )
          ..load(Tool.band, from: (s) => anchor + V3(0, 0, s * 0.03));
        return rig;
      },
      view: 130,
      props: [Gym.mat(-0.6, 0.35), ...Gym.pullupBar(2.2, x: 0.35)],
    );
  }

  /// Band vor der Brust auseinanderziehen.
  static ExerciseMotion pullApart() => ExerciseMotion((u) {
    final rig = Stance.stand(width: 0.14);
    rig.arms(
      (s) => rig.arm3(
        s,
        rig.shoulder(s) + arc(V3(1, -0.03, -s * 0.12), V3(0.06, 0, s.toDouble()), u) * 0.57,
        pole: arc(V3(0, -1, s * 0.4), const V3(-1, -0.6, 0), u),
        thumb: V3.up,
      ),
    );
    return rig..pull(rig.armAt(-1).grip, rig.armAt(1).grip, material: GymMaterial.band);
  }, view: 28);

  /// Drücken nach vorn oder oben gegen das Band.
  static ExerciseMotion bandPress({bool overhead = false}) => ExerciseMotion(
    (u) {
      final rig = overhead ? Stance.stand(width: 0.13) : Stance.split(lean: 6);
      rig.arms((s) {
        final low = overhead ? V3(0.08, 0.06, s * 0.26) : V3(0.12, -0.13, s * 0.27);
        final high = overhead ? V3(0.03, 0.59, s * 0.2) : V3(0.56, -0.08, s * 0.15);
        rig.arm3(
          s,
          rig.top + low.to(high, u),
          pole: overhead ? V3(0.25, -1, s * 0.5) : V3(-0.7, -0.6, s * 0.9),
          thumb: V3(0, 0, -s.toDouble()),
        );
      });
      return rig..load(Tool.band, from: (s) => overhead ? V3(0.02, 0.03, s * 0.13) : V3(-1.1, 1.3, s * 0.12));
    },
    view: 42,
    props: [if (!overhead) const Rod(GymMaterial.frame, V3(-1.12, 0, 0), V3(-1.12, 1.9, 0), 0.04, framed: false)],
  );

  /// Unterarm gegen das Band nach außen oder innen drehen.
  static ExerciseMotion bandRotation({required bool inward}) => ExerciseMotion(
    (u) {
      final rig = Stance.stand(lean: 0, width: 0.14);
      final angle = inward ? lerp(48, -62, u) : lerp(-62, 48, u);
      rig.armBent(1, const V3(0.04, -1, 0.06), V3(cosDeg(angle), 0, sinDeg(angle)), 90, thumb: V3.up);
      Stance.onHip(rig, -1);
      return rig..load(Tool.band, hands: const [1], from: (_) => V3(0.25, 1.12, inward ? 1.1 : -1.1));
    },
    view: 22,
    props: [
      Rod(
        GymMaterial.frame,
        V3(0.25, 0, inward ? 1.12 : -1.12),
        V3(0.25, 1.9, inward ? 1.12 : -1.12),
        0.04,
        framed: false,
      ),
    ],
  );

  /// Außenrotation seitlich liegend mit Kurzhantel.
  static ExerciseMotion lyingRotation() => ExerciseMotion(
    (u) {
      final rig = Rig(
        pelvis: const V3(0, 0.165, 0),
        basis: Basis.of(f: V3.right, u: V3.forward),
        side: 6,
      );
      final angle = lerp(-24, 62, u);
      rig
        ..legBent(-1, const V3(-1, -0.03, 0.4), 60)
        ..legBent(1, const V3(-1, 0.02, 0.4), 60)
        ..armBent(-1, const V3(1, 0.03, 0.15), const V3(-0.5, 0.8, 0.4), 128, thumb: V3.up)
        ..armBent(1, const V3(-1, 0.06, 0), V3(0, sinDeg(angle), cosDeg(angle)), 90, thumb: V3.forward);
      return rig..load(Tool.dumbbell, hands: const [1]);
    },
    view: 10,
    props: [Slab.box(GymMaterial.pad, const V3(0, 0.006, 0.1), 2.0, 0.012, 0.8)],
  );

  /// Hochziehen, Unterarme nach oben drehen, drücken.
  static ExerciseMotion cubanPress() => ExerciseMotion(
    (phase) {
      double k(List<(double, double)> keys) => keyed(phase, keys);
      final rig = Stance.stand(lean: 3, width: 0.14);
      final lift = k(const [(0, 0), (0.3, 1)]);
      final turn = k(const [(0.3, 0), (0.6, 1)]);
      final press = k(const [(0.6, 0), (1, 1)]);
      rig.arms((s) {
        final elbow = lerp(5, 90, lift) + 72 * press;
        final upper = V3(0.06, -cosDeg(elbow), s * sinDeg(elbow));
        final way = arc(V3(0.05, -1, 0), V3.up, turn);
        rig.armBent(
          s,
          upper,
          press > 0 ? V3(0, 1, -s * 0.6 * press) : (lift < 1 ? V3(0.4, -1, -s * 0.3) : way),
          press > 0 ? lerp(90, 14, press) : lerp(6, 90, lift),
          thumb: V3(0, 0, -s.toDouble()),
        );
      });
      return rig..load(Tool.dumbbell);
    },
    view: 24,
    tempo: const MotionTempo([(0, 0, 0.3), (0, 1, 2.6), (1, 1, 0.3), (1, 0, 2.6)]),
  );

  // Schultern und Brust.

  /// Schulterdrücken mit Schwung aus den Knien.
  static ExerciseMotion pushPress({Tool tool = Tool.barbell}) => ExerciseMotion(
    (phase) {
      final dip = keyed(phase, const [(0, 0), (0.25, 1), (0.42, 0), (1, 0)]);
      final up = keyed(phase, const [(0.36, 0), (0.72, 1), (1, 1)]);
      final rig = Stance.stand(
        lean: 3 * dip,
        shin: lerp(2, 22, dip),
        thigh: lerp(3, 26, dip),
        width: 0.15,
        heel: keyed(phase, const [(0.3, 0), (0.44, 16), (0.62, 0)]),
        head: -8 * math.sin(math.pi * up),
      );
      rig.arms(
        (s) => rig.arm3(
          s,
          rig.top + V3(lerp(0.13, 0.02, up * up), lerp(0.0, 0.6, up), s * 0.28),
          pole: V3(0.25, -1, s * 0.3),
        ),
      );
      return rig..load(tool);
    },
    view: 38,
    tempo: const MotionTempo([(0, 0, 0.35), (0, 1, 1.5), (1, 1, 0.4), (1, 0, 2)]),
  );

  /// Drücken im Langsitz ohne Lehne.
  static ExerciseMotion zPress({Tool tool = Tool.barbell}) => ExerciseMotion(
    (u) {
      final rig = Rig(pelvis: const V3(0, 0.11, 0), head: -8 * math.sin(math.pi * u));
      rig
        ..legs((s) => rig.leg3(s, V3(0.77, 0.09, s * 0.36), pole: V3.up, toe: V3(0.2, 1, s * 0.15)))
        ..arms(
          (s) => rig.arm3(
            s,
            rig.top + V3(lerp(0.13, 0.02, u * u), lerp(0.0, 0.6, u), s * 0.28),
            pole: V3(0.25, -1, s * 0.3),
          ),
        );
      return rig..load(tool);
    },
    view: 38,
    props: [Slab.box(GymMaterial.pad, const V3(0.35, 0.006, 0), 1.4, 0.012, 1.1)],
  );

  /// Seitheben sitzend am Gerät, Polster an den Oberarmen.
  static ExerciseMotion lateralMachine() => ExerciseMotion(
    (u) {
      final rig = Stance.bench(90);
      final degrees = lerp(14, 92, u);
      rig.arms((s) {
        rig.armBent(s, V3(0.06, -cosDeg(degrees), s * sinDeg(degrees)), V3.forward, 88, thumb: V3.up);
        final arm = rig.armAt(s);
        final along = (arm.elbow - arm.shoulder).unit;
        final outside = V3(0, sinDeg(degrees), s * cosDeg(degrees));
        final pad = arm.shoulder.to(arm.elbow, 0.75) + outside * 0.09;
        rig.gear
          ..add(Gym.roller(pad, half: 0.09, radius: 0.045, axis: along))
          ..add(Rod(GymMaterial.frame, pad, V3(-0.24, rig.top.y - 0.02, s * 0.2), 0.022));
      });
      return rig;
    },
    view: 20,
    props: [...Gym.seat(90), ...Gym.stack(-0.62)],
  );

  /// Y-Heben bäuchlings auf der Schrägbank.
  static ExerciseMotion yRaise() => ExerciseMotion(
    (u) {
      final rig = Stance.chestDown(38, head: -8);
      final c = rig.chest;
      rig.arms(
        (s) => rig.arm3(
          s,
          rig.shoulder(s) + arc(V3(0.12, -1, s * 0.05), c.u + c.f * -0.02 + c.r * (s * 0.55), u) * 0.57,
          pole: arc(V3(-0.4, 0, s.toDouble()), V3(0, -0.3, s.toDouble()), u),
          thumb: arc(V3.forward, V3.up, u),
        ),
      );
      return rig..load(Tool.dumbbell);
    },
    view: 40,
    props: Stance.chestPad(38),
  );

  /// Liegestütz mit hoher Hüfte.
  static ExerciseMotion pikePushup() => ExerciseMotion(
    (u) {
      // Becken als Spitze zwischen Füßen (x = 0) und Händen.
      final lean = lerp(140, 146, u);
      final pelvis = V3(lerp(0.46, 0.55, u), lerp(0.86, 0.77, u), 0);
      final rig = Rig(pelvis: pelvis, lean: lean, head: lerp(6, -4, u));
      final hands = V3(lerp(0.0, 0.0, u) + 1.05, 0.03, 0);
      rig
        ..legs((s) => rig.leg3(s, V3(0.02, 0.13, s * 0.1), pole: const V3(1, 0.4, 0), toe: const V3(0.5, -0.8, 0)))
        ..arms(
          (s) => rig.arm3(
            s,
            hands + V3(0, 0, s * 0.24),
            pole: V3(-0.8, 0.5, s * 0.8),
            handDirection: const V3(1, -0.05, 0),
            flat: true,
          ),
        );
      return rig;
    },
    view: 70,
    tempo: MotionTempo.lower,
    props: [Gym.mat(-0.15, 1.35)],
  );

  /// Kopfüber an der Wand.
  static ExerciseMotion handstandPushup() => ExerciseMotion(
    (u) {
      final height = lerp(0.6, 0.29, u);
      final rig = Rig(pelvis: V3(-0.03, height + Rig.spine, 0), lean: 177, head: lerp(-14, 2, u));
      rig
        ..legs((s) => rig.legBent(s, V3(-0.12, 1, s * 0.02), 3))
        ..arms(
          (s) => rig.arm3(
            s,
            V3(0.1, 0.03, s * 0.25),
            pole: V3(0.7, 0.3, s * 0.8),
            handDirection: const V3(1, -0.05, 0),
            flat: true,
          ),
        );
      return rig;
    },
    view: 55,
    tempo: MotionTempo.lower,
    props: [Slab.box(GymMaterial.wood, const V3(-0.36, 1.05, 0), 0.05, 2.1, 1.2)],
  );

  /// Liegestütz auf den Knien.
  static ExerciseMotion kneePushup() {
    Rig body(double shoulders) {
      const knee = V3(0, 0.055, 0);
      const long = Rig.thigh + Rig.spine;
      final angle = math.asin(((shoulders - 0.055) / long).clamp(-1.0, 1.0)) * 180 / math.pi;
      final rig = Rig(pelvis: knee + V3(cosDeg(angle), sinDeg(angle), 0) * Rig.thigh, lean: 90 - angle, head: -8);
      return rig
        ..legs((s) => rig.leg3(s, V3(-0.36, 0.27, s * 0.09), pole: const V3(0.6, -1, 0), toe: const V3(-1, 0.4, 0)));
    }

    final x = body(0.58).top.x + 0.06;
    return ExerciseMotion(
      (u) {
        final rig = body(lerp(0.58, 0.2, u));
        return rig..arms(
          (s) => rig.arm3(
            s,
            V3(x, 0.03, s * 0.29),
            pole: V3(-1, 0.35, s * 0.9),
            handDirection: const V3(1, -0.05, 0),
            flat: true,
          ),
        );
      },
      view: 62,
      tempo: MotionTempo.lower,
      props: [Gym.mat(-0.5, 1.3)],
    );
  }

  /// Archer-Liegestütz (abwechselnd zur Seite) oder explosiv mit Abheben der Hände.
  static ExerciseMotion pushupSpecial({bool archer = false}) => ExerciseMotion(
    (phase) {
      final wave = math.sin(2 * math.pi * phase);
      final down = archer
          ? math.pow(wave.abs(), 0.8).toDouble()
          : keyed(phase, const [(0, 0), (0.4, 1), (0.6, 0), (0.7, -0.35), (0.82, 0), (1, 0)]);
      final flat = Stance.prone(shoulders: lerp(archer ? 0.5 : 0.58, 0.2, down), width: archer ? 0.16 : 0.1);
      final side = archer ? wave * 0.16 : 0.0;
      final rig = Rig(pelvis: flat.pelvis + V3(0, 0, side * 0.7), lean: _tilt(flat), head: -8);
      rig.legs(
        (s) => rig.leg3(s, V3(0, 0.12, s * (archer ? 0.16 : 0.1)), pole: const V3(0, -1, 0), toe: const V3(0.3, -1, 0)),
      );
      final x = Stance.prone(shoulders: 0.58).top.x + 0.08;
      final air = math.max(0.0, -down) * 0.42;
      rig.arms(
        (s) => rig.arm3(
          s,
          V3(x, 0.03 + air, s * (archer ? 0.46 : 0.28)),
          pole: V3(-1, 0.35, s * 0.9),
          handDirection: V3(1, -0.05 - air * 2, 0),
          flat: true,
        ),
      );
      return rig;
    },
    view: archer ? 35 : 62,
    tempo: archer ? MotionTempo.loop(5, key: 0.25) : MotionTempo.loop(2.6, key: 0.4),
  );

  static double _tilt(Rig rig) => math.atan2(rig.base.u.x, rig.base.u.y) * 180 / math.pi;

  /// Bankdrücken vom Boden: Die Oberarme setzen unten auf.
  static ExerciseMotion floorPress({Tool tool = Tool.barbell}) => ExerciseMotion(
    (u) {
      final rig = Stance.supine();
      final wide = tool.joined ? 0.29 : 0.24;
      rig.arms(
        (s) => rig.arm3(
          s,
          V3(
            rig.top.x + lerp(0.02, 0.1, u),
            rig.top.y + lerp(0.57, 0.3, u),
            s * lerp(tool.joined ? wide : 0.17, wide + 0.02, u),
          ),
          pole: V3(0.5, -1, s * 0.9),
          thumb: V3(0, 0, -s.toDouble()),
        ),
      );
      return rig..load(tool);
    },
    view: 58,
    tempo: MotionTempo.lower,
    props: [Gym.mat(-0.95, 0.75)],
  );

  /// Scheibe zwischen den Handflächen pressen und strecken.
  static ExerciseMotion svendPress() => ExerciseMotion((u) {
    final rig = Stance.stand(width: 0.14);
    final at = rig.top + V3(lerp(0.2, 0.55, u), lerp(-0.14, -0.05, u), 0);
    return rig
      ..arms((s) => rig.arm3(s, at + V3(0, 0, s * 0.035), pole: V3(-0.2, -0.5, s.toDouble()), thumb: V3.up, flat: true))
      ..plateAt(at + const V3(0.05, 0, 0), V3.right, radius: 0.11);
  }, view: 48);

  /// Dips mit stark vorgebeugtem Oberkörper.
  static ExerciseMotion chestDips() => ExerciseMotion(
    (u) {
      final lean = lerp(20.0, 44.0, u);
      final shoulder = V3(lerp(0.06, 0.2, u), _rail + lerp(0.55, 0.25, u), 0);
      final rig = Rig(pelvis: shoulder - V3(sinDeg(lean), cosDeg(lean), 0) * Rig.spine, lean: lean, head: -6);
      return rig
        ..arms((s) => rig.arm3(s, V3(0.03, _rail, s * 0.29), pole: V3(-1, 0.3, s * 0.8), thumb: V3.forward))
        ..legs((s) => rig.legBent(s, V3(-0.05, -1, s * 0.02), 80));
    },
    view: 58,
    tempo: MotionTempo.lower,
    props: _bars(half: 0.29),
  );

  // Arme.

  /// Drag Curl: Die Stange gleitet am Körper hoch, die Ellbogen wandern nach hinten.
  static ExerciseMotion dragCurl() => ExerciseMotion((u) {
    final rig = Stance.stand(lean: 3, shin: 4, thigh: 5, width: 0.13);
    rig.arms(
      (s) => rig.arm3(
        s,
        V3(rig.top.x + lerp(0.14, 0.17, u), rig.top.y + lerp(-0.57, -0.19, u), s * 0.2),
        pole: V3(-1, -0.2, s * 0.15),
        thumb: V3(0, 0, s.toDouble()),
      ),
    );
    return rig..load(Tool.barbell, plate: 0.15);
  }, view: 58);

  /// Hammercurl vor dem Körper zur Gegenschulter, abwechselnd.
  static ExerciseMotion crossCurl() => ExerciseMotion(
    (phase) {
      final rig = Stance.stand(lean: 2, shin: 4, thigh: 5, width: 0.13);
      final wave = math.sin(2 * math.pi * phase);
      rig.arms((s) {
        final u = math.max(0.0, wave * s);
        rig.armBent(
          s,
          V3(0.06, -1, s * 0.06),
          V3(1, 0, -s * 0.75 * u),
          lerp(8, 128, u),
          thumb: arc(V3.forward, V3.up, u),
        );
      });
      return rig..load(Tool.dumbbell);
    },
    view: 28,
    tempo: MotionTempo.loop(4.4),
  );

  /// Curl gegen das Band unter den Füßen.
  static ExerciseMotion bandCurl() => ExerciseMotion((u) {
    final rig = Stance.stand(lean: 2, shin: 4, thigh: 5, width: 0.13);
    return rig
      ..arms((s) => rig.armBent(s, V3(0.06, -1, s * 0.06), V3.forward, lerp(8, 134, u), thumb: V3(0, 0, s.toDouble())))
      ..load(Tool.band, from: (s) => V3(0.05, 0.03, s * 0.13));
  }, view: 42);

  /// Trizeps mit Band: [overhead] über Kopf, sonst nach unten.
  static ExerciseMotion bandTriceps({bool overhead = false}) => ExerciseMotion(
    (u) {
      final rig = Stance.stand(lean: overhead ? 2 : 12, shin: 4, thigh: 6, width: 0.13);
      rig.arms(
        (s) => overhead
            ? rig.armBent(s, V3(0.12, 1, s * 0.05), const V3(-1, -0.1, 0), lerp(118, 8, u), thumb: V3(-1, 0, 0))
            : rig.armBent(
                s,
                V3(0.02, -1, s * 0.04),
                V3(1, 0, -s * 0.12),
                lerp(108, 6, u),
                thumb: V3(0, 0, -s.toDouble()),
              ),
      );
      return rig..load(Tool.band, from: (s) => overhead ? V3(-0.06, 0.03, s * 0.06) : V3(0.55, 2.18, s * 0.03));
    },
    view: overhead ? 105 : 62,
    props: [if (!overhead) ...Gym.pullupBar(2.2, x: 0.55)],
  );

  /// Trizeps auf der Flachbank: [tate] Hanteln zur Brust klappen, sonst JM-Press mit der Langhantel.
  static ExerciseMotion benchTriceps({bool tate = false}) => ExerciseMotion(
    (u) {
      final rig = Stance.bench(0);
      if (tate) {
        rig.arms(
          (s) => rig.armBent(
            s,
            V3(0.06, 1, s * lerp(0.1, 0.62, u)),
            V3(0.1, 0, -s.toDouble()),
            lerp(6, 112, u),
            thumb: arc(V3(0, 0, -s.toDouble()), const V3(1, 0, 0), 0.9),
          ),
        );
        return rig..load(Tool.dumbbell);
      }
      rig.arms((s) => rig.armBent(s, V3(lerp(0.05, 0.62, u), 1, s * 0.06), const V3(-1, 0, 0), lerp(6, 118, u)));
      return rig..load(Tool.barbell);
    },
    view: tate ? 32 : 66,
    tempo: MotionTempo.lower,
    props: Gym.bench(),
  );

  /// Scheiben im Spitzgriff halten.
  static ExerciseMotion platePinch() => ExerciseMotion(
    (u) {
      final rig = Stance.stand(width: 0.13, shrug: 0.004 * u);
      rig.arms((s) {
        rig.arm3(s, rig.shoulder(s) + V3(0.02, -0.6, s * 0.1), pole: V3(-1, 0, s * 0.3), thumb: V3.forward);
        rig.plateAt(rig.armAt(s).grip + const V3(0, -0.17, 0), V3.right);
      });
      return rig;
    },
    view: 38,
    tempo: MotionTempo.hold,
  );

  /// Gewicht an der Schnur mit gestreckten Armen aufrollen.
  static ExerciseMotion wristRoller() => ExerciseMotion(
    (u) {
      final rig = Stance.stand(width: 0.14);
      final at = rig.top + const V3(0.52, -0.1, 0);
      final turn = math.sin(6 * math.pi * u);
      rig.arms(
        (s) => rig.arm3(
          s,
          at + V3(0, 0.022 * turn * s, s * 0.1),
          pole: V3(-0.1, -1, s * 0.4),
          thumb: V3(0, 0.25 * turn, -s.toDouble()),
        ),
      );
      final weight = V3(at.x, lerp(0.35, at.y - 0.25, u), 0);
      rig
        ..gear.add(Rod(GymMaterial.steel, at - V3.right * 0.2, at + V3.right * 0.2, 0.018))
        ..pull(at, weight)
        ..plateAt(weight, V3.up, radius: 0.11);
      return rig;
    },
    view: 55,
    tempo: const MotionTempo([(0, 1, 3.4), (1, 0, 3.4)]),
  );

  // Beine.

  /// Ausfallschritt nach hinten; [cross]: hinter das Standbein (Knicks).
  static ExerciseMotion reverseLunge({Carry how = Carry.none, Tool tool = Tool.dumbbell, bool cross = false}) =>
      ExerciseMotion(
        (u) {
          final step = math.min(1.0, u * 1.35);
          final sink = math.max(0.0, (u - 0.25) / 0.75);
          final rig = Rig(
            pelvis: V3(lerp(-0.01, cross ? -0.2 : -0.38, step), lerp(0.93, cross ? 0.56 : 0.5, sink), 0),
            lean: lerp(2, 14, u),
          );
          rig
            ..plant(1, 0, 0.11)
            ..plant(
              -1,
              (cross ? -0.6 : -0.9) * step,
              lerp(0.12, cross ? -0.34 : 0.12, step),
              y: 0.12 * math.sin(math.pi * step),
              heel: 52 * step,
            );
          how == Carry.none ? rig.arms((s) => Stance.onHip(rig, s)) : LegMotions.carry(rig, how, tool: tool);
          return rig;
        },
        view: cross ? 30 : 62,
        tempo: MotionTempo.lower,
      );

  /// Beine bleiben in der Schrittstellung stehen.
  static ExerciseMotion splitSquat({Carry how = Carry.none, Tool tool = Tool.dumbbell}) => ExerciseMotion(
    (u) {
      final rig = Rig(pelvis: V3(0, lerp(0.8, 0.47, u), 0), lean: lerp(3, 8, u));
      rig
        ..plant(1, 0.42, 0.11)
        ..plant(-1, -0.45, 0.11, heel: 48);
      how == Carry.none ? rig.arms((s) => Stance.onHip(rig, s)) : LegMotions.carry(rig, how, tool: tool);
      return rig;
    },
    view: 62,
    tempo: MotionTempo.lower,
  );

  /// Gehende Ausfallschritte: Der Boden läuft unter der Figur durch.
  static ExerciseMotion walkingLunge({Carry how = Carry.none, Tool tool = Tool.dumbbell}) => ExerciseMotion(
    (u) {
      // Zwei Schritte je Umlauf; tief, wenn die Füße am weitesten auseinander stehen.
      final deep = math.pow(math.cos(2 * math.pi * u).abs(), 1.4).toDouble();
      final rig = Rig(pelvis: V3(0, lerp(0.9, 0.5, deep), 0), lean: lerp(4, 9, deep));
      rig.legs((s) {
        final t = (u + (s > 0 ? 0 : 0.5)) % 1;
        final stance = t < 0.5;
        final x = stance ? lerp(0.42, -0.45, t * 2) : lerp(-0.45, 0.42, keyed(t, const [(0.5, 0), (1, 1)]));
        final heel = stance ? keyed(t, const [(0.28, 0), (0.5, 50)]) : keyed(t, const [(0.5, 50), (0.85, 0)]);
        rig.plant(s, x, 0.1, y: stance ? 0 : 0.16 * math.sin(math.pi * (t - 0.5) * 2), heel: heel, out: 4);
      });
      how == Carry.none ? rig.arms((s) => Stance.onHip(rig, s)) : LegMotions.carry(rig, how, tool: tool);
      return rig;
    },
    view: 60,
    tempo: MotionTempo.loop(3.6, key: 0),
  );

  static ExerciseMotion stepUp({Tool tool = Tool.dumbbell}) {
    final base = LegMotions.stepUp();
    return ExerciseMotion(
      (u) {
        final rig = base.pose(u);
        LegMotions.carry(rig, Carry.sides, tool: tool);
        return rig;
      },
      view: base.view,
      tempo: base.tempo,
      props: base.props,
    );
  }

  /// Strecksprung aus der Kniebeuge; [box]: auf den Kasten.
  static ExerciseMotion jump({bool box = false}) => ExerciseMotion(
    (phase) {
      double k(List<(double, double)> keys) => keyed(phase, keys);
      const height = 0.5;
      final bend = box
          ? k(const [(0, 0), (0.2, 1), (0.32, 0), (0.46, 0.85), (0.62, 0), (0.7, 0), (0.86, 0.5), (1, 0)])
          : k(const [(0, 0), (0.32, 1), (0.5, 0), (0.7, 0), (0.84, 0.45), (1, 0)]);
      final y = box
          ? k(const [(0.3, 0), (0.42, 0.62), (0.47, height), (0.7, height), (0.76, height), (0.86, 0)])
          : k(const [(0.48, 0), (0.6, 0.26), (0.72, 0)]);
      final x = box ? k(const [(0.28, 0), (0.45, 0.62), (0.68, 0.62), (0.82, 0)]) : 0.0;
      final heel = box
          ? k(const [(0.24, 0), (0.33, 34), (0.45, 0), (1, 0)])
          : k(const [(0.36, 0), (0.52, 38), (0.7, 14), (0.76, 0)]);
      final swing = box
          ? k(const [(0, 0.2), (0.2, -1), (0.36, 1), (0.6, 0), (1, 0.2)])
          : k(const [(0, 0.2), (0.32, -1), (0.54, 1), (0.8, 0), (1, 0.2)]);
      final rig = Stance.stand(
        lean: 3 + 36 * bend,
        shin: 2 + 24 * bend,
        thigh: 3 + 66 * bend,
        width: 0.14,
        x: x,
        y: math.max(0, y),
        heel: heel,
        head: -12 * bend,
      );
      rig.arms(
        (s) => rig.armBent(
          s,
          arc(V3(-0.75, -1, s * 0.2), V3(1, 0.35, s * 0.15), (swing + 1) / 2),
          V3.forward,
          36,
          thumb: V3.up,
        ),
      );
      return rig;
    },
    view: 64,
    tempo: MotionTempo.loop(box ? 4.4 : 2.8, key: box ? 0.2 : 0.32),
    props: [if (box) Gym.box(0.68, 0.5, depth: 0.55, width: 0.7)],
  );

  /// Breiter Stand, abwechselnd tief über ein Bein.
  static ExerciseMotion cossack() => ExerciseMotion(
    (phase) {
      final wave = math.sin(2 * math.pi * phase);
      final sink = math.pow(wave.abs(), 0.9).toDouble();
      final rig = Rig(
        pelvis: V3(lerp(-0.01, -0.16, sink), lerp(0.8, 0.44, sink), wave * 0.36),
        lean: lerp(3, 30, sink),
        head: -10 * sink,
      );
      rig.legs((s) {
        final straight = math.max(0.0, -wave * s);
        rig.leg3(
          s,
          Rig.footAt(s, 0, 0.52, out: 18, heel: 0).ankle + V3(0, 0.02 * straight, 0),
          pole: V3(1, 0.1, s * 0.6),
          toe: arc(V3(1, 0, s * 0.35), V3(0.4, 1, s * 0.3), straight * 0.8),
        );
      });
      LegMotions.carry(rig, Carry.none);
      return rig;
    },
    view: 18,
    tempo: MotionTempo.loop(5.2),
  );

  /// Rumänisches Kreuzheben auf einem Bein, das andere als Gegengewicht.
  static ExerciseMotion singleLegHinge({Tool tool = Tool.dumbbell}) => ExerciseMotion(
    (u) {
      final lean = lerp(2.0, 78.0, u);
      final shin = lerp(2.0, 6.0, u);
      final thigh = lerp(3.0, 24.0, u);
      final rig = Rig(
        pelvis: V3(
          Rig.shin * sinDeg(shin) - Rig.thigh * sinDeg(thigh),
          0.08 + Rig.shin * cosDeg(shin) + Rig.thigh * cosDeg(thigh),
          0,
        ),
        lean: lean,
        head: -14 * u,
      );
      final back = lerp(-4, 80, u);
      rig
        ..plant(1, 0, 0.06, out: 4)
        ..legBent(-1, V3(-sinDeg(back), -cosDeg(back), 0), lerp(12, 6, u))
        ..arms((s) => rig.arm3(s, rig.shoulder(s) + V3(0.03, -0.585, s * 0.03), pole: V3(-1, 0, s * 0.4), thumb: null))
        ..load(tool);
      return rig;
    },
    view: 64,
    tempo: MotionTempo.lower,
  );

  /// Hüftstoß bzw. Beckenheben auf einem Bein.
  static ExerciseMotion singleLegBridge({bool bench = false}) {
    final base = bench ? LegMotions.hipThrust(tool: Tool.none) : LegMotions.bridge();
    return ExerciseMotion(
      (u) {
        final rig = base.pose(u);
        final thigh = (rig.legAt(1).knee - rig.legAt(1).hip).unit;
        rig.legBent(-1, thigh + V3(0, 0.12, 0), bench ? 70 : 4, front: V3.up);
        return rig;
      },
      view: base.view,
      tempo: base.tempo,
      props: base.props,
    );
  }

  /// Hüftstrecken mit dem Seil zwischen den Beinen.
  static ExerciseMotion pullThrough() {
    const pulley = V3(-1.15, 0.3, 0);
    return ExerciseMotion(
      (u) {
        final d = 1 - u;
        final rig = Stance.stand(
          lean: lerp(-2, 68, d),
          shin: lerp(1, 8, d),
          thigh: lerp(1, 40, d),
          width: 0.26,
          out: 14,
          head: -18 * d,
        );
        final at = V3(0.13, 0.86, 0).to(V3(-0.2, 0.5, 0), d);
        final hands = rig.top + (at - rig.top).unit * math.min(0.58, (at - rig.top).length);
        rig.arms((s) => rig.arm3(s, hands + V3(0, 0, s * 0.05), pole: V3(0.3, 0, s.toDouble()), thumb: V3.up));
        final knot = V3(hands.x - 0.12, hands.y - 0.1, 0);
        rig.pull(pulley, knot);
        for (final s in const [-1, 1]) {
          rig.gear.add(Rod(GymMaterial.cable, knot, rig.armAt(s).grip, 0.015));
        }
        return rig;
      },
      view: 68,
      props: Gym.tower(pulley, const V3(-1, 0, 0)),
    );
  }

  /// Am GHD-Gerät: Oberkörper aus der Waagerechten über die Beinbeuger aufrichten.
  static ExerciseMotion gluteHam() => ExerciseMotion(
    (u) {
      const knee = V3(0, 0.95, 0);
      final tilt = lerp(86, 12, u);
      final rig = Rig(pelvis: knee + V3(sinDeg(tilt), cosDeg(tilt), 0) * Rig.thigh, lean: tilt, head: -6);
      return rig
        ..legs((s) => rig.leg3(s, V3(-Rig.shin, 0.95, s * 0.1), pole: const V3(0.8, -1, 0), toe: const V3(0, -1, 0)))
        ..arms(
          (s) => rig.arm3(
            s,
            rig.top + rig.chest.at(0.17, -0.08, -s * 0.12),
            pole: rig.chest.at(0.4, -1, s * 0.4),
            flat: true,
            thumb: rig.chest.u,
          ),
        );
    },
    view: 72,
    props: [
      Gym.roller(const V3(0.07, 0.83, 0), half: 0.24, radius: 0.1),
      Gym.roller(const V3(-0.4, 1.07, 0), half: 0.2, radius: 0.045),
      Gym.roller(const V3(-0.34, 0.84, 0), half: 0.2, radius: 0.045),
      Slab.box(GymMaterial.frame, const V3(-0.56, 0.92, 0), 0.02, 0.34, 0.42),
      const Rod(GymMaterial.frame, V3(-0.55, 0.78, 0), V3(0.07, 0.78, 0), 0.03),
      const Rod(GymMaterial.frame, V3(0.07, 0.78, 0), V3(0.2, 0.02, 0), 0.03),
      const Rod(GymMaterial.frame, V3(-0.5, 0.78, 0), V3(-0.6, 0.02, 0), 0.03),
      const Rod(GymMaterial.frame, V3(-0.7, 0.03, 0), V3(0.4, 0.03, 0), 0.03),
    ],
  );

  /// Bäuchlings auf dem Polster die Beine nach hinten oben schwingen.
  static ExerciseMotion reverseHyper() => ExerciseMotion(
    (u) {
      final rig = Rig(pelvis: const V3(0, 1.02, 0), lean: 90, head: -10);
      final degrees = lerp(-18, 86, u);
      return rig
        ..legs((s) => rig.legBent(s, V3(-sinDeg(degrees), -cosDeg(degrees), s * 0.03), 5))
        ..arms((s) => rig.arm3(s, V3(rig.top.x + 0.06, 0.78, s * 0.22), pole: V3(-0.6, 0, s.toDouble()), thumb: V3.up));
    },
    view: 72,
    props: [
      Slab.box(GymMaterial.pad, const V3(0.4, 0.86, 0), 0.82, 0.08, 0.42),
      for (final x in const [0.12, 0.72])
        for (final s in const [-1.0, 1.0]) Rod(GymMaterial.frame, V3(x, 0, s * 0.18), V3(x, 0.83, s * 0.18), 0.028),
    ],
  );

  /// Fußspitzen anheben, Rücken an der Wand.
  static ExerciseMotion tibialis() => ExerciseMotion(
    (u) {
      final rig = Rig(pelvis: const V3(-0.32, 0.9, 0), lean: -3);
      final lift = lerp(0, 32, u);
      rig
        ..legs((s) => rig.leg3(s, V3(0, 0.08, s * 0.1), pole: V3.forward, toe: V3(cosDeg(lift), sinDeg(lift), s * 0.1)))
        ..arms((s) => Stance.rest(rig, s));
      return rig;
    },
    view: 62,
    props: [Slab.box(GymMaterial.wood, const V3(-0.52, 1.05, 0), 0.05, 2.1, 1.1)],
  );

  /// Muschel: seitlich liegend das obere Knie öffnen, Band über den Knien.
  static ExerciseMotion clamshell() => ExerciseMotion(
    (u) {
      final rig = Rig(
        pelvis: const V3(0, 0.165, 0),
        basis: Basis.of(f: V3.right, u: V3.forward),
        side: 6,
      );
      final open = lerp(2, 52, u);
      const hip = 48.0;
      rig
        ..legBent(-1, const V3(-0.7, -0.05, 0.75), 92, front: const V3(0.75, 0, 0.7))
        ..legBent(
          1,
          V3(-cosDeg(hip), sinDeg(hip) * sinDeg(open), sinDeg(hip) * cosDeg(open)),
          92,
          front: V3(0.75, 0.55 * sinDeg(open), 0.7 * cosDeg(open)),
        )
        ..armBent(-1, const V3(1, 0.03, 0.15), const V3(-0.5, 0.8, 0.4), 128, thumb: V3.up)
        ..arm3(
          1,
          const V3(0.28, 0.04, 0.38),
          pole: const V3(0, 1, 0.4),
          flat: true,
          handDirection: const V3(0.7, 0, 0.5),
        );
      _kneeBand(rig);
      return rig;
    },
    view: 18,
    props: [Slab.box(GymMaterial.pad, const V3(0, 0.006, 0.15), 2.0, 0.012, 0.9)],
  );

  static void _kneeBand(Rig rig, {bool ankles = false}) {
    V3 at(int s) {
      final leg = rig.legAt(s);
      return ankles ? leg.ankle.to(leg.knee, 0.12) : leg.knee.to(leg.hip, 0.16);
    }

    final way = (at(1) - at(-1)).unit;
    for (final side in const [-1.0, 1.0]) {
      final off = V3.forward.across(way, V3.up) * (0.055 * side);
      rig.gear.add(Rod(GymMaterial.band, at(-1) - way * 0.06 + off, at(1) + way * 0.06 + off, 0.013));
    }
  }

  /// Seitgang in leichter Hocke gegen das Band.
  static ExerciseMotion bandWalk() => ExerciseMotion(
    (u) {
      final wide = keyed(u, const [(0, 0), (0.4, 1), (0.5, 1), (0.9, 0), (1, 0)]);
      final lead = keyed(u, const [(0, 0), (0.2, 1), (0.4, 0), (1, 0)]);
      final follow = keyed(u, const [(0.5, 0), (0.7, 1), (0.9, 0), (1, 0)]);
      final shift = keyed(u, const [(0, 0), (0.4, 0.5), (0.5, 0.5), (0.9, 0), (1, 0)]);
      final rig = Rig(pelvis: V3(-0.14, 0.76, (shift - 0.25) * 0.08), lean: 28, head: -12);
      rig
        ..plant(1, 0, lerp(0.14, 0.3, wide), y: 0.05 * lead, out: 4)
        ..plant(-1, 0, lerp(0.14, 0.3, wide), y: 0.05 * follow, out: 4);
      LegMotions.carry(rig, Carry.none);
      _kneeBand(rig);
      return rig;
    },
    view: 14,
    tempo: MotionTempo.loop(2.4, key: 0.45),
  );

  /// Kniebeuge gegen das Band unter den Füßen, Enden an den Schultern.
  static ExerciseMotion bandSquat() {
    final base = LegMotions.squat(how: Carry.shoulders, tool: Tool.none);
    return ExerciseMotion(
      (u) => base.pose(u)..load(Tool.band, from: (s) => V3(0.04, 0.03, s * 0.17)),
      view: base.view,
      tempo: base.tempo,
    );
  }

  /// Seitstütz, oberes Bein auf der Bank, unteres zieht nach.
  static ExerciseMotion copenhagen() => ExerciseMotion(
    (u) {
      final along = V3(cosDeg(4), sinDeg(4), 0);
      final rig = Rig(
        pelvis: V3(0.84, 0.475 + 0.006 * u, 0),
        basis: Basis.of(f: V3.right, u: along),
      );
      rig
        ..leg3(1, const V3(0.0, 0.52, 0), pole: V3.right, toe: const V3(-0.2, 0, 1))
        ..leg3(-1, V3(0.02, lerp(0.2, 0.36, u), 0.02), pole: V3.right, toe: const V3(-0.2, 0, 1))
        ..armBent(-1, const V3(0.02, -1, 0), V3.right, 90, thumb: V3.up);
      Stance.onHip(rig, 1);
      return rig;
    },
    view: 14,
    tempo: MotionTempo.hold,
    props: [
      Slab.box(GymMaterial.pad, const V3(-0.02, 0.43, 0), 0.4, 0.07, 0.6),
      for (final s in const [-1.0, 1.0])
        Rod(GymMaterial.frame, V3(-0.02, 0, s * 0.22), V3(-0.02, 0.4, s * 0.22), 0.022),
      Gym.mat(0.55, 1.75),
    ],
  );

  /// Rückenlage, Fersen heranziehen: auf dem Ball oder gleitend am Boden.
  static ExerciseMotion legCurlFloor({bool ball = false}) => ExerciseMotion(
    (u) {
      final feet = ball ? 0.6 : 0.09;
      final lean = lerp(ball ? -106 : -95, ball ? -126 : -116, u);
      const shoulder = V3(-0.46, 0.125, 0);
      final rig = Rig(pelvis: shoulder - V3(sinDeg(lean), cosDeg(lean), 0) * Rig.spine, lean: lean, head: -90 - lean);
      final x = lerp(ball ? 0.72 : 0.83, ball ? 0.4 : 0.42, u);
      rig
        ..legs((s) => rig.leg3(s, V3(x, feet, s * 0.09), pole: V3(0.2, 1, 0), toe: const V3(0.35, 1, 0)))
        ..arms(
          (s) => rig.arm3(
            s,
            V3(0.1, 0.035, s * 0.3),
            pole: V3(0, -0.2, s.toDouble()),
            flat: true,
            handDirection: V3.forward,
          ),
        );
      if (ball) {
        rig.gear.add(Globe(GymMaterial.ball, V3(x + 0.04, 0.27, 0), 0.27));
      } else {
        for (final s in const [-1.0, 1.0]) {
          rig.gear.add(Rod(GymMaterial.pad, V3(x, 0.004, s * 0.09), V3(x, 0.022, s * 0.09), 0.09, sides: 16));
        }
      }
      return rig;
    },
    view: 68,
    props: [Gym.mat(-0.95, 0.2)],
  );

  /// Knie im Stand gegen das Kabel anheben.
  static ExerciseMotion hipFlexor() {
    const pulley = V3(-0.95, 0.12, 0.1);
    return ExerciseMotion(
      (u) {
        final rig = Rig(pelvis: const V3(0, 0.93, 0), lean: 2);
        final degrees = lerp(-16, 92, u);
        rig
          ..plant(-1, 0.02, 0.09)
          ..legBent(
            1,
            V3(sinDeg(degrees), -cosDeg(degrees), 0.02),
            lerp(12, 88, u),
            front: V3(cosDeg(degrees), sinDeg(degrees), 0),
          )
          ..arm3(-1, const V3(0.36, 1.12, -0.3), pole: const V3(0, -1, -0.4));
        Stance.onHip(rig, 1);
        return rig..ankleCable(1, pulley);
      },
      view: 66,
      props: [
        const Rod(GymMaterial.frame, V3(0.38, 0, -0.32), V3(0.38, 1.4, -0.32), 0.03),
        ...Gym.tower(pulley, const V3(-1, 0, 0)),
      ],
    );
  }

  /// Kniebeuge mit der Stange über dem Kopf.
  static ExerciseMotion overheadSquat() => ExerciseMotion(
    (u) {
      final lean = lerp(2, 26, u);
      final rig = Stance.stand(
        lean: lean,
        shin: lerp(2, 32, u),
        thigh: lerp(3, 94, u),
        width: 0.18,
        out: 18,
        head: -lean * 0.4,
      );
      rig.arms(
        (s) => rig.arm3(s, V3(rig.top.x - 0.05, rig.top.y + 0.48, s * 0.48), pole: V3(-0.3, -0.6, s.toDouble())),
      );
      return rig..load(Tool.barbell);
    },
    view: 48,
    tempo: MotionTempo.lower,
  );

  /// Safety-Bar: Stange auf dem Nacken, Hände an den Griffen vor der Brust.
  static ExerciseMotion safetyBarSquat() {
    final base = LegMotions.squat(how: Carry.none, tool: Tool.none);
    return ExerciseMotion(
      (u) {
        final rig = base.pose(u);
        final c = rig.chest;
        final back = Stance.backBar(rig) + c.u * 0.03;
        rig
          ..arms((s) => rig.arm3(s, rig.top + c.at(0.24, -0.06, s * 0.13), pole: c.at(0, -1, s * 0.3), thumb: c.u))
          ..bar(center: back, axis: c.r);
        for (final s in const [-1, 1]) {
          final over = rig.top + c.at(0.02, 0.1, s * 0.13);
          rig.gear
            ..add(Rod(GymMaterial.pad, back + c.r * (0.13 * s), over, 0.03))
            ..add(Rod(GymMaterial.steel, over, rig.armAt(s).grip, 0.016));
        }
        return rig;
      },
      view: base.view,
      tempo: base.tempo,
    );
  }

  /// Kreuzheben auf einer Erhöhung.
  static ExerciseMotion deficitDeadlift() {
    const y = 0.09;
    return ExerciseMotion(
      (u) {
        final d = 1 - u;
        final rig = Stance.stand(
          lean: lerp(2, 66, d),
          shin: lerp(2, 20, d),
          thigh: lerp(3, 80, d),
          width: 0.12,
          y: y,
          head: -18 * d,
        );
        final grip = math.max(rig.top.y - 0.575, 0.21);
        rig.arms((s) => rig.arm3(s, V3(0.14, grip, s * 0.24), pole: V3(-1, 0, s * 0.4)));
        return rig..load(Tool.barbell);
      },
      view: 58,
      props: [Slab.box(GymMaterial.wood, const V3(0.05, y / 2, 0), 0.5, y, 0.6)],
    );
  }

  /// Frontkniebeuge und Schulterdrücken in einem Zug.
  static ExerciseMotion thruster({Tool tool = Tool.barbell, bool ball = false}) => ExerciseMotion(
    (phase) {
      final d = keyed(phase, const [(0, 0), (0.36, 1), (0.66, 0), (1, 0)]);
      final up = keyed(phase, const [(0, 0), (0.56, 0), (0.76, 1), (0.84, 1), (1, 0)]);
      final lean = lerp(2, 26, d);
      final rig = Stance.stand(
        lean: lean,
        shin: lerp(2, 33, d),
        thigh: lerp(3, 92, d),
        width: 0.17,
        out: 14,
        head: -lean * 0.4 - (ball ? 14 * up : 0),
      );
      final c = rig.chest;
      rig.arms((s) {
        final rack = ball
            ? c.at(0.24, -0.12, s * 0.11)
            : (tool.joined ? c.at(0.13, 0.03, s * 0.25) : c.at(0.1, 0.07, s * 0.2));
        final high = V3(ball ? 0.2 : 0.02, ball ? 0.52 : 0.6, s * (ball ? 0.11 : (tool.joined ? 0.27 : 0.2)));
        rig.arm3(s, rig.top + rack.to(high, up), pole: c.at(1, -0.6, s * 0.25), thumb: ball ? c.u : null, flat: ball);
      });
      if (ball) {
        rig.gear.add(
          Globe(GymMaterial.ball, rig.handsCenter + V3(0.05, 0.02 + 0.55 * math.max(0.0, up - 0.75), 0), 0.13),
        );
      } else {
        rig.load(tool);
      }
      return rig;
    },
    view: ball ? 62 : 48,
    tempo: MotionTempo.loop(3.8, key: 0.36),
    props: [if (ball) Slab.box(GymMaterial.wood, const V3(0.72, 1.4, 0), 0.05, 2.8, 1, framed: false)],
  );

  /// Umsetzen auf die Schultern; [press]: danach über Kopf drücken bzw. ausstoßen.
  static ExerciseMotion clean({Tool tool = Tool.barbell, bool press = false}) {
    final one = tool == Tool.kettlebell;
    return ExerciseMotion(
      (phase) {
        // Mit Drücken steht hinter dem Umsetzen noch der Stoß; die Phase wird dafür gestreckt.
        final p = press ? keyed(phase, const [(0, 0), (0.48, 0.62), (0.8, 0.72), (1, 1)]) : phase;
        double k(List<(double, double)> keys) => keyed(p, keys);
        final push = press ? keyed(phase, const [(0.5, 0), (0.64, 1), (0.74, 1), (0.84, 0)]) : 0.0;
        final dip = press ? keyed(phase, const [(0.46, 0), (0.52, 1), (0.58, 0)]) : 0.0;
        final lean = k(const [(0, 62), (0.2, 44), (0.32, -4), (0.44, 12), (0.6, 2), (0.72, 2), (1, 62)]);
        final shin = k(const [(0, 20), (0.2, 6), (0.32, 4), (0.44, 22), (0.6, 2), (0.72, 2), (1, 20)]) + 14 * dip;
        final thigh = k(const [(0, 72), (0.2, 40), (0.32, 2), (0.44, 42), (0.6, 3), (0.72, 3), (1, 72)]) + 18 * dip;
        final rig = Stance.stand(
          lean: lean,
          shin: shin,
          thigh: thigh,
          width: one ? 0.2 : 0.15,
          out: 14,
          head: -lean * 0.3,
          heel: k(const [(0, 0), (0.22, 0), (0.32, 24), (0.42, 0), (1, 0)]),
        );
        final c = rig.chest;
        final rack = k(const [(0, 0), (0.28, 0.12), (0.44, 1), (0.74, 1), (0.94, 0), (1, 0)]);
        for (final s in const [-1, 1]) {
          if (one && s < 0) {
            rig.armBent(s, V3(-0.1, -1, s * 0.45), V3.forward, 25, thumb: V3.forward);
            continue;
          }
          final z = one ? 0.1 : 0.24;
          final hang = V3(0.14, math.max(rig.top.y - 0.565, tool == Tool.dumbbell ? 0.1 : 0.22), s * z);
          final middle = V3(rig.top.x + 0.2, rig.top.y - 0.2, s * z);
          final high = rig.top + (one ? c.at(0.13, -0.05, s * 0.13) : c.at(0.13, 0.03, s * 0.24));
          final at = rack < 0.5 ? hang.to(middle, rack * 2) : middle.to(high, rack * 2 - 1);
          final top = rig.top + V3(0.02, 0.59, s * (one ? 0.18 : 0.26));
          rig.arm3(
            s,
            at.to(top, push),
            pole: arc(
              V3(-0.5, lerp(0.2, 0.8, math.min(1, rack * 2)), s.toDouble()),
              c.at(one ? 0.4 : 1, -0.6, s * 0.3),
              rack,
            ),
          );
        }
        if (one) {
          final hang = arc(const V3(0.05, -1, 0), const V3(-0.25, -0.75, 0.6), rack);
          return rig..kettlebellAt(rig.armAt(1).grip, V3.right, arc(hang, const V3(-0.8, -0.6, 0.2), push));
        }
        return rig..load(tool);
      },
      view: 48,
      tempo: MotionTempo.loop(press ? 6 : 4.4, key: press ? 0.7 : 0.62),
    );
  }

  /// Turkish Get-up: Liegen, auf Ellbogen und Hand, Halbknien, Stand – und zurück. Die rechte Hand hält oben.
  static ExerciseMotion getUp() {
    // Phase, Becken x/y, Neigung, Seitneigung, rechter Fuß x, linker Knöchel x/y/z, linke Hand x/y/z.
    const keys = <(double, List<double>)>[
      (0.0, [0, 0.12, -90, 0, 0.42, 0.82, 0.08, -0.2, -0.3, 0.035, -0.62]),
      (0.25, [0, 0.12, -38, -14, 0.42, 0.82, 0.08, -0.2, -0.36, 0.035, -0.5]),
      (0.48, [0.02, 0.42, -46, -16, 0.42, 0.5, 0.09, -0.26, -0.5, 0.035, -0.46]),
      (0.66, [0.06, 0.5, 0, 0, 0.42, -0.4, 0.07, -0.12, 0.0, 0.55, -0.42]),
      (0.85, [0.1, 0.62, 10, 0, 0.42, -0.34, 0.12, -0.12, 0.1, 0.62, -0.42]),
      (1.0, [0.41, 0.93, 0, 0, 0.42, 0.4, 0.08, -0.12, 0.45, 0.86, -0.36]),
    ];
    return ExerciseMotion(
      (u) {
        double k(int index) => keyed(u, [for (final (at, values) in keys) (at, values[index])]);
        final rig = Rig(pelvis: V3(k(0), k(1), 0), lean: k(2), side: k(3), head: 8 * (1 - u));
        final kneeling = keyed(u, const [(0.48, 0), (0.62, 1), (0.88, 1), (1, 0)]);
        rig
          ..plant(1, k(4), 0.14, pole: V3(0.5, 1, 0.12).to(const V3(1, 0.1, 0.1), u))
          ..leg3(
            -1,
            V3(k(5), k(6), k(7)),
            pole: arc(const V3(0.5, 1, -0.3), const V3(0.9, -0.7, -0.05), kneeling),
            toe: arc(
              const V3(0.6, 0.8, -0.1),
              u > 0.7 ? const V3(0.9, -0.2, 0) : const V3(0.5, -0.8, 0),
              keyed(u, const [(0.45, 0), (0.62, 1)]),
            ),
          )
          ..arm3(1, rig.shoulder(1) + const V3(0, 0.6, 0.0), pole: const V3(-0.3, 0, 1), thumb: const V3(0, 0, -1))
          ..arm3(
            -1,
            V3(k(8), k(9), k(10)),
            pole: const V3(-0.8, 0.1, -0.6),
            flat: true,
            free: true,
            handDirection: u < 0.55 ? const V3(-0.5, -0.05, -0.6) : null,
          );
        return rig..kettlebellAt(rig.armAt(1).grip, V3.right, const V3(-0.7, -0.7, 0.3));
      },
      view: 40,
      tempo: const MotionTempo([(0, 0, 0.6), (0, 1, 6.5), (1, 1, 0.6), (1, 0, 6)], key: 0.66),
      props: [Gym.mat(-0.95, 0.95, width: 1.1)],
    );
  }

  /// Schlitten: [pull] rückwärts ziehen, sonst schieben.
  static ExerciseMotion sled({bool pull = false}) => ExerciseMotion(
    (u) {
      final bob = math.cos(4 * math.pi * u) * 0.01;
      final rig = Rig(pelvis: V3(0, (pull ? 0.72 : 0.78) - bob, 0), lean: pull ? -14 : 50, head: pull ? 0 : -22);
      rig.legs((s) {
        final phase = (u + (s > 0 ? 0 : 0.5)) % 1;
        final t = pull ? 1 - phase : phase;
        final stance = t < 0.6;
        final swing = stance ? 0.0 : (t - 0.6) / 0.4;
        final near = pull ? 0.5 : 0.08;
        final far = pull ? 0.12 : -0.42;
        final x = stance ? lerp(near, far, t / 0.6) : lerp(far, near, swing);
        final heel = pull ? 8.0 : (stance ? 14.0 + 30.0 * math.max(0.0, (t - 0.3) / 0.3) : lerp(44, 14, swing));
        rig.plant(s, x, 0.1, y: stance ? 0 : 0.08 * math.sin(math.pi * swing), heel: heel, out: 4);
      });
      final hands = pull ? V3(rig.top.x + 0.54, 1.0, 0) : const V3(0.74, 0.82, 0);
      rig.arms(
        (s) => rig.arm3(
          s,
          hands + V3(0, 0, s * (pull ? 0.1 : 0.24)),
          pole: pull ? V3(0, -1, s * 0.4) : V3(-0.2, -1, s * 0.7),
          thumb: V3.up,
        ),
      );
      if (pull) {
        rig
          ..load(Tool.band, from: (s) => V3(1.45, 0.2, s * 0.14))
          ..gear.addAll([
            for (final s in const [-1, 1])
              Rod(GymMaterial.steel, rig.armAt(s).grip - V3.up * 0.06, rig.armAt(s).grip + V3.up * 0.06, 0.016),
          ]);
      }
      return rig;
    },
    view: 66,
    tempo: MotionTempo.loop(1.3, key: 0.1),
    props: () {
      final x = pull ? 1.75 : 1.0;
      return [
        for (final s in const [-1.0, 1.0]) ...[
          Rod(GymMaterial.frame, V3(x - 0.36, 0.04, s * 0.26), V3(x + 0.36, 0.04, s * 0.26), 0.03),
          if (!pull) Rod(GymMaterial.frame, V3(x - 0.25, 0.04, s * 0.24), V3(x - 0.25, 0.98, s * 0.24), 0.024),
        ],
        Slab.box(GymMaterial.frame, V3(x, 0.09, 0), 0.6, 0.04, 0.56),
        for (final y in const [0.14, 0.19, 0.24])
          Rod(GymMaterial.iron, V3(x + 0.08, y - 0.02, 0), V3(x + 0.08, y + 0.02, 0), 0.2, sides: 20),
        Rod(GymMaterial.steel, V3(x + 0.08, 0.1, 0), V3(x + 0.08, 0.5, 0), 0.022),
      ];
    }(),
  );

  // Rumpf.

  /// Gestrecktes Schiffchen halten.
  static ExerciseMotion hollow() => ExerciseMotion(
    (u) {
      final rig = Rig(pelvis: const V3(0, 0.12, 0), lean: -90, flex: 26 + 2 * u, head: 10);
      return rig
        ..legs((s) => rig.legBent(s, V3(1, 0.2 + 0.02 * u, s * 0.03), 3, front: V3.up, toe: const V3(1, 0.4, 0)))
        ..arms((s) => rig.armBent(s, rig.chest.at(0.16, 1, s * 0.12), rig.chest.f, 5, thumb: rig.chest.f));
    },
    view: 70,
    tempo: MotionTempo.hold,
    props: [Gym.mat(-1.05, 0.95)],
  );

  /// Vierfüßlerstand, Arm und Gegenbein strecken, abwechselnd.
  static ExerciseMotion birdDog() => ExerciseMotion(
    (u) {
      final rig = Stance.allFours();
      double out(int s) => math.pow(math.max(0, math.sin(2 * math.pi * u) * s), 0.8).toDouble();
      for (final s in const [-1, 1]) {
        final arm = out(s);
        final leg = out(-s);
        final floor = V3(rig.top.x + 0.05, 0.035, s * 0.19);
        final ahead = rig.shoulder(s) + V3(0.6, 0.05, s * 0.02);
        rig
          ..arm3(
            s,
            floor.to(ahead, arm) + V3(0, 0, s * 0.06 * math.sin(math.pi * arm)),
            pole: V3(-1, 0, s * 0.3).to(V3(0, -1, s * 0.5), arm),
            flat: true,
            free: arm > 0,
            handDirection: const V3(1, -0.05, 0),
          )
          ..legBent(s, V3(-sinDeg(lerp(0, 92, leg)), -cosDeg(lerp(0, 92, leg)), s * 0.03), lerp(88, 4, leg));
      }
      return rig;
    },
    view: 66,
    tempo: MotionTempo.loop(5),
    props: [Gym.mat(-0.6, 0.8)],
  );

  /// Becken einrollen; [incline] entfällt, weil dafür das Beinheben auf der Schrägbank steht.
  static ExerciseMotion reverseCrunch() => ExerciseMotion(
    (u) {
      final lean = lerp(-90, -128, u);
      const shoulder = V3(-0.46, 0.125, 0);
      final flex = lerp(0, 34, u);
      final rig = Rig(
        pelvis: shoulder - V3(sinDeg(lean + flex * 0.5), cosDeg(lean + flex * 0.5), 0) * Rig.spine,
        lean: lean,
        flex: flex,
      );
      final degrees = lerp(78, 128, u);
      return rig
        ..legs(
          (s) => rig.legBent(
            s,
            V3(cosDeg(degrees), sinDeg(degrees), s * 0.03),
            lerp(88, 100, u),
            front: V3(-sinDeg(degrees), cosDeg(degrees), 0),
          ),
        )
        ..arms(
          (s) => rig.arm3(
            s,
            V3(0.1, 0.035, s * 0.3),
            pole: V3(0, 0.1, s.toDouble()),
            flat: true,
            free: true,
            handDirection: V3.forward,
          ),
        );
    },
    view: 70,
    props: [Gym.mat(-0.95, 0.7)],
  );

  /// Klappmesser: Arme und Beine treffen sich oben.
  static ExerciseMotion vUp() => ExerciseMotion(
    (u) {
      final rig = Rig(pelvis: const V3(0, 0.12, 0), lean: lerp(-90, -42, u), flex: lerp(0, 24, u), head: lerp(0, 8, u));
      final lift = lerp(4, 58, u);
      return rig
        ..legs(
          (s) => rig.legBent(s, V3(cosDeg(lift), sinDeg(lift), s * 0.03), 4, front: V3(-sinDeg(lift), cosDeg(lift), 0)),
        )
        ..arms((s) => rig.armBent(s, arc(V3(-1, 0.12, s * 0.12), V3(1, 0.62, s * 0.02), u), V3.up, 5, thumb: V3.up));
    },
    view: 70,
    props: [Gym.mat(-1.1, 1.0)],
  );

  /// Dragon Flag: der gestreckte Körper senkt sich um die Schultern.
  static ExerciseMotion dragonFlag() => ExerciseMotion(
    (u) {
      const shoulder = V3(-0.42, 0.62, 0);
      final angle = lerp(68, 14, u);
      final along = V3(cosDeg(angle), sinDeg(angle), 0);
      final lean = -90 - angle;
      final rig = Rig(pelvis: shoulder + along * Rig.spine, lean: lean, head: angle * 0.85);
      return rig
        ..legs((s) => rig.legBent(s, along + V3(0, 0, s * 0.02), 2))
        ..arms((s) => rig.arm3(s, V3(-0.8, 0.44, s * 0.16), pole: V3(0.1, 1, s * 0.8), thumb: V3.up));
    },
    view: 72,
    tempo: const MotionTempo([(0, 0, 0.4), (0, 1, 2.6), (1, 1, 0.2), (1, 0, 1.5)]),
    props: Gym.bench(x0: -0.9, x1: 0.35),
  );

  /// Holzhacker am Kabel: diagonal vor dem Körper; [up] von tief nach hoch.
  static ExerciseMotion woodchop({bool up = false}) {
    final pulley = V3(0.3, up ? 0.15 : 2.05, 1.2);
    return ExerciseMotion(
      (u) {
        final start = V3(0.35, up ? 0.5 : 1.78, 0.42);
        final end = V3(0.4, up ? 1.72 : 0.62, -0.42);
        final low = up ? 1 - u : u;
        final rig = Stance.stand(
          lean: lerp(4, 26, low),
          shin: lerp(4, 16, low),
          thigh: lerp(5, 26, low),
          width: 0.25,
          twist: lerp(34, -34, u),
        );
        final middle = rig.top + rig.chest.f * 0.56;
        final way = u < 0.5
            ? start.to(middle, keyed(u, const [(0, 0), (0.5, 1)]))
            : middle.to(end, keyed(u, const [(0.5, 0), (1, 1)]));
        final reach = way - rig.top;
        final at = rig.top + reach.unit * math.min(0.53, reach.length);
        rig.arms((s) => rig.arm3(s, at + rig.chest.r * (0.03 * s), pole: V3(-0.2, -0.6, s.toDouble()), thumb: V3.up));
        rig
          ..gear.add(Rod(GymMaterial.steel, at - V3.up * 0.07, at + V3.up * 0.07, 0.016))
          ..pull(pulley, at);
        return rig;
      },
      view: 22,
      props: Gym.tower(pulley, V3.right),
    );
  }

  /// Seitstütz mit Senken und Heben der Hüfte.
  static ExerciseMotion sidePlankLift() => ExerciseMotion(
    (u) {
      final base = CoreMotions.sidePlank().pose(0);
      final drop = lerp(0.17, 0, u);
      final along = (base.top - base.pelvis).unit;
      // Schulter bleibt über dem Ellbogen, das Becken sinkt dazwischen ab.
      final pelvis = base.pelvis - V3(0, drop, 0);
      final spine = (base.top - pelvis).unit;
      final rig = Rig(
        pelvis: pelvis,
        basis: Basis.of(f: V3.right, u: along.to(spine, 1)),
      );
      rig
        ..legs((s) => rig.leg3(s, V3(0.02, 0.12 + s * 0.05, 0), pole: V3.right, toe: const V3(-0.1, -0.1, 1)))
        ..armBent(-1, const V3(0.02, -1, 0), V3.right, 90, thumb: V3.up);
      Stance.onHip(rig, 1);
      return rig;
    },
    view: 14,
    props: [Slab.box(GymMaterial.pad, const V3(0.8, 0.006, 0.1), 1.9, 0.012, 0.8)],
  );

  /// Hoher Stütz, abwechselnd die Gegenschulter antippen.
  static ExerciseMotion shoulderTap() => ExerciseMotion(
    (u) {
      final rig = Stance.prone(shoulders: 0.585, width: 0.2);
      final wave = math.sin(2 * math.pi * u);
      rig.arms((s) {
        final up = math.pow(math.max(0, wave * s), 0.7).toDouble();
        final floor = V3(rig.top.x + 0.06, 0.035, s * 0.2);
        final tap = rig.shoulder(-s) + const V3(0.05, -0.1, 0);
        rig.arm3(
          s,
          floor.to(tap, up) + V3(0.12 * math.sin(math.pi * up), 0, 0),
          pole: V3(-1, 0.1, s * 0.6).to(V3(0.3, -1, s * 0.9), up),
          handDirection: arc(const V3(1, -0.05, 0), V3(0.1, 0.6, -s * 0.8), up),
          flat: true,
          free: up > 0,
        );
      });
      return rig;
    },
    view: 52,
    tempo: MotionTempo.loop(2.8),
    props: [Gym.mat(-0.15, 1.75)],
  );

  /// Einseitig tragen: [overhead] über dem Kopf, sonst wie einen Koffer.
  static ExerciseMotion oneSideCarry({bool overhead = false, Tool tool = Tool.dumbbell}) {
    final base = LegMotions.carryWalk(tool: Tool.none);
    return ExerciseMotion(
      (u) {
        final rig = base.pose(u);
        if (overhead) {
          rig.arm3(
            1,
            rig.shoulder(1) + const V3(0.0, 0.6, 0.02),
            pole: const V3(0.2, 0, 1),
            thumb: const V3(0.3, 0, -1),
          );
        }
        Stance.rest(rig, -1);
        tool == Tool.kettlebell && overhead
            ? rig.kettlebellAt(rig.armAt(1).grip, V3.right, const V3(-0.75, -0.6, 0.25))
            : rig.load(tool, hands: const [1]);
        return rig;
      },
      view: 38,
      tempo: base.tempo,
    );
  }

  /// Bärengang auf Händen und Füßen.
  static ExerciseMotion bearCrawl() => ExerciseMotion(
    (u) {
      final rig = Rig(pelvis: const V3(0, 0.6, 0), lean: 92, head: -10, twist: 3 * math.sin(2 * math.pi * u));
      double way(double t) => t < 0.6 ? lerp(0.1, -0.1, t / 0.6) : lerp(-0.1, 0.1, (t - 0.6) / 0.4);
      double lift(double t) => t < 0.6 ? 0 : 0.06 * math.sin(math.pi * (t - 0.6) / 0.4);
      for (final s in const [-1, 1]) {
        // Rechte Hand mit linkem Fuß.
        final hand = (u + (s > 0 ? 0 : 0.5)) % 1;
        final foot = (u + (s > 0 ? 0.5 : 0)) % 1;
        rig
          ..arm3(
            s,
            V3(rig.top.x + 0.04 + way(hand), 0.035 + lift(hand), s * 0.2),
            pole: V3(-1, 0.1, s * 0.4),
            flat: true,
            handDirection: const V3(1, -0.05, 0),
          )
          ..leg3(
            s,
            V3(-0.32 + way(foot), 0.13 + lift(foot), s * 0.12),
            pole: V3(1, -0.6, s * 0.1),
            toe: const V3(0.5, -0.85, 0),
          );
      }
      return rig;
    },
    view: 62,
    tempo: MotionTempo.loop(1.5, key: 0.05),
  );

  // Kondition.

  static ExerciseMotion jumpRope() => ExerciseMotion(
    (u) {
      final air = 0.07 * math.pow(math.sin(math.pi * u), 2).toDouble();
      final rig = Stance.stand(shin: 6, thigh: 9, width: 0.08, y: air, heel: 14);
      rig.arms(
        (s) => rig.arm3(
          s,
          V3(rig.pelvis.x + 0.14, rig.pelvis.y + 0.06, s * 0.36),
          pole: V3(-1, -0.4, s * 0.2),
          thumb: V3(0.2, 0, s.toDouble()),
        ),
      );
      // Das Seil läuft als Bogen um den Körper; bei halber Phase liegt es unter den Füßen.
      final angle = 360 * u;
      final radial = V3(sinDeg(angle), cosDeg(angle), 0);
      final left = rig.armAt(-1).grip;
      final right = rig.armAt(1).grip;
      V3 point(double t) {
        final out = math.sin(math.pi * t);
        final wide = 1 + 0.35 * math.sin(math.pi * t);
        final base = left.to(right, t);
        return V3(base.x, base.y, base.z * wide) + radial * (0.97 * math.pow(out, 0.6).toDouble());
      }

      for (var index = 0; index < 14; index++) {
        rig.gear.add(Rod(GymMaterial.cable, point(index / 14), point((index + 1) / 14), 0.008, sides: 5));
      }
      return rig;
    },
    view: 35,
    tempo: MotionTempo.loop(0.75, key: 0.5),
  );

  static ExerciseMotion battleRopes() => ExerciseMotion(
    (u) {
      final rig = Stance.stand(lean: 24, shin: 18, thigh: 38, width: 0.22, out: 14, head: -12);
      final wave = math.sin(2 * math.pi * u);
      const anchor = V3(2.3, 0.05, 0);
      rig.arms((s) {
        rig.arm3(
          s,
          V3(rig.top.x + 0.36, rig.top.y - 0.33 + 0.17 * wave * s, s * 0.19),
          pole: V3(-0.7, -0.7, s * 0.4),
          thumb: V3(-1, 0.1, 0),
        );
        final hand = rig.armAt(s).grip;
        V3 point(double t) {
          final base = hand.to(anchor + V3(0, 0, s * 0.08), t);
          final swing = 0.17 * s * math.sin(2 * math.pi * (u - t * 1.4)) * (1 - t);
          return V3(
            base.x,
            math.max(0.03, base.y - 0.45 * math.sin(math.pi * t) * hand.y + swing - 0.17 * s * wave * (1 - t)),
            base.z,
          );
        }

        for (var index = 0; index < 12; index++) {
          rig.gear.add(Rod(GymMaterial.cable, point(index / 12), point((index + 1) / 12), 0.02, sides: 6));
        }
      });
      return rig;
    },
    view: 58,
    tempo: MotionTempo.loop(0.7),
  );

  /// Drücken mit eng gehaltenen, aneinandergepressten Hanteln.
  static ExerciseMotion hexPress() => ExerciseMotion(
    (u) {
      final rig = Stance.bench(0);
      rig.arms(
        (s) => rig.arm3(
          s,
          rig.top + V3(lerp(0.02, 0.1, u), lerp(0.55, 0.16, u), s * 0.06),
          pole: V3(0.6, -0.8, s * 0.7),
          thumb: const V3(-1, 0, 0),
        ),
      );
      return rig..load(Tool.dumbbell);
    },
    view: 50,
    tempo: MotionTempo.lower,
    props: PushMotions.press().props,
  );
}
