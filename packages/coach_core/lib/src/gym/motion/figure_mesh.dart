import 'dart:math' as math;

import '../muscle_load.dart';
import 'figure_rig.dart';
import 'gym_shape.dart';
import 'vec3.dart';

/// Oberfläche eines Punkts; die Farben legt die App fest.
enum FigureSurface { body, shorts, hair, shoe, steel, iron, pad, frame, cable, band, ball, wood }

/// Dreiecksnetz: Punkte (x, y, z hintereinander), je Punkt Oberfläche und Beanspruchung (0–1), Dreiecke mit der
/// Außenseite gegen den Uhrzeigersinn.
final class SurfaceMesh {
  final List<double> points = [];
  final List<double> effort = [];
  final List<FigureSurface> kinds = [];
  final List<int> triangles = [];

  int get length => kinds.length;

  int add(V3 point, FigureSurface kind, [double value = 0]) {
    points
      ..add(point.x)
      ..add(point.y)
      ..add(point.z);
    kinds.add(kind);
    effort.add(value);
    return kinds.length - 1;
  }

  void face(int a, int b, int c) => triangles
    ..add(a)
    ..add(b)
    ..add(c);

  /// Geschlossener Schlauch aus Ringen gleicher Punktzahl, an den Enden zugewölbt.
  void _loft(List<List<int>> rings, int start, int end) {
    final sides = rings.first.length;
    for (var ring = 0; ring + 1 < rings.length; ring++) {
      final lower = rings[ring];
      final upper = rings[ring + 1];
      for (var side = 0; side < sides; side++) {
        final next = (side + 1) % sides;
        face(lower[side], lower[next], upper[side]);
        face(lower[next], upper[next], upper[side]);
      }
    }
    for (var side = 0; side < sides; side++) {
      final next = (side + 1) % sides;
      face(start, rings.first[next], rings.first[side]);
      face(end, rings.last[side], rings.last[next]);
    }
  }

  void addShape(GymShape shape) {
    final kind = switch (shape.material) {
      GymMaterial.steel => FigureSurface.steel,
      GymMaterial.iron => FigureSurface.iron,
      GymMaterial.pad => FigureSurface.pad,
      GymMaterial.frame => FigureSurface.frame,
      GymMaterial.cable => FigureSurface.cable,
      GymMaterial.band => FigureSurface.band,
      GymMaterial.ball => FigureSurface.ball,
      GymMaterial.wood => FigureSurface.wood,
    };
    switch (shape) {
      case Rod():
        _rod(shape, kind);
      case Slab():
        _slab(shape, kind);
      case Globe():
        _ellipsoid(
          shape.center,
          V3.forward * shape.radius,
          V3.up * shape.radius,
          V3.right * shape.radius,
          (_) => (kind, 0),
          rows: shape.radius > 0.15 ? 14 : 8,
          sides: shape.radius > 0.15 ? 24 : 12,
        );
    }
  }

  void _rod(Rod rod, FigureSurface kind) {
    final way = rod.b - rod.a;
    if (way.length < 1e-6) return;
    final d = way.unit;
    final a = V3.up.across(d, V3.forward);
    final b = d.cross(a);
    V3 rim(int side) {
      final degrees = 360 * side / rod.sides;
      return (a * cosDeg(degrees) + b * sinDeg(degrees)) * rod.radius;
    }

    // Lange Stäbe teilen, damit die Tiefe je Abschnitt stimmt.
    final parts = (way.length / 0.12).ceil().clamp(1, 24);
    final rings = [
      for (var part = 0; part <= parts; part++)
        [for (var side = 0; side < rod.sides; side++) add(rod.a + way * (part / parts) + rim(side), kind)],
    ];
    for (var part = 0; part < parts; part++) {
      for (var side = 0; side < rod.sides; side++) {
        final next = (side + 1) % rod.sides;
        face(rings[part][side], rings[part][next], rings[part + 1][side]);
        face(rings[part][next], rings[part + 1][next], rings[part + 1][side]);
      }
    }
    // Stirnflächen mit eigenen Punkten, damit die Kante scharf bleibt.
    for (final (center, flip) in [(rod.a, true), (rod.b, false)]) {
      final middle = add(center, kind);
      final edge = [for (var side = 0; side < rod.sides; side++) add(center + rim(side), kind)];
      for (var side = 0; side < rod.sides; side++) {
        final next = (side + 1) % rod.sides;
        flip ? face(middle, edge[next], edge[side]) : face(middle, edge[side], edge[next]);
      }
    }
  }

  void _slab(Slab slab, FigureSurface kind) {
    for (final (n, a, b) in [(slab.i, slab.j, slab.k), (slab.j, slab.k, slab.i), (slab.k, slab.i, slab.j)]) {
      for (final sign in const [-1.0, 1.0]) {
        // Richtung so wählen, dass die Außenseite nach außen zeigt.
        final outward = n * sign;
        final u = a.cross(b).dot(outward) > 0 ? a : b;
        final v = identical(u, a) ? b : a;
        final across = (u.length * 2 / 0.1).ceil().clamp(1, 16);
        final along = (v.length * 2 / 0.1).ceil().clamp(1, 16);
        final grid = [
          for (var i = 0; i <= across; i++)
            [
              for (var j = 0; j <= along; j++)
                add(slab.center + outward + u * (2 * i / across - 1) + v * (2 * j / along - 1), kind),
            ],
        ];
        for (var i = 0; i < across; i++) {
          for (var j = 0; j < along; j++) {
            face(grid[i][j], grid[i + 1][j], grid[i + 1][j + 1]);
            face(grid[i][j], grid[i + 1][j + 1], grid[i][j + 1]);
          }
        }
      }
    }
  }

  /// Ellipsoid mit den Halbachsen [a], [d], [b]; [surface] bekommt die Richtung im Einheitskreis (a, d, b).
  void _ellipsoid(
    V3 center,
    V3 a,
    V3 d,
    V3 b,
    (FigureSurface, double) Function(V3 direction) surface, {
    int rows = 8,
    int sides = 12,
  }) {
    // Rechtssystem a × b' = d sicherstellen.
    final side = a.cross(b).dot(d) > 0 ? b : -b;
    final mirror = identical(side, b) ? 1.0 : -1.0;
    int point(double degrees, double around) {
      final local = V3(cosDeg(degrees) * cosDeg(around), sinDeg(degrees), cosDeg(degrees) * sinDeg(around) * mirror);
      final (kind, value) = surface(local);
      return add(center + a * local.x + d * local.y + side * (local.z * mirror), kind, value);
    }

    _loft(
      [
        for (var row = 1; row < rows; row++)
          [for (var i = 0; i < sides; i++) point(-90 + 180 * row / rows, 360 * i / sides)],
      ],
      point(-90, 0),
      point(90, 0),
    );
  }
}

/// Ring eines Körperteils: Lage entlang der Achse und Halbmesser nach vorn, hinten und zur Seite.
typedef _Ring = (double, double, double, double);

/// Baut die Oberfläche der Figur aus der Haltung: Rumpf und Glieder mit angedeuteter Muskulatur, eingefärbt nach
/// Beanspruchung.
final class FigureMesh {
  FigureMesh(this.involvement);

  /// Beanspruchung je Muskel (0–1), siehe `MuscleMap.involvement`.
  final Map<Muscle, double> involvement;

  double _of(Muscle muscle) => involvement[muscle] ?? 0;

  SurfaceMesh build(Rig rig) {
    final mesh = SurfaceMesh();
    _torso(mesh, rig);
    _head(mesh, rig);
    for (final s in const [-1, 1]) {
      _leg(mesh, rig, s);
      _arm(mesh, rig, s);
    }
    // Was den Boden berührt, gibt nach: Zehen knicken ab, Polster und Muskeln drücken sich flach.
    for (var y = 1; y < mesh.points.length; y += 3) {
      if (mesh.points[y] < 0.004) mesh.points[y] = 0.004;
    }
    rig.gear.forEach(mesh.addShape);
    return mesh;
  }

  /// Weicher Übergang: 0 außerhalb, 1 innerhalb von [from]–[to].
  static double _band(double value, double from, double to, [double soft = 0.08]) {
    double step(double x) {
      final u = x.clamp(0.0, 1.0);
      return u * u * (3 - 2 * u);
    }

    return step((value - from) / soft + 0.5) * step((to - value) / soft + 0.5);
  }

  /// Körperteil entlang [from]–[to] mit der Vorderseite [front]; [effort] nach Lage (0–1), Vorn- und Seitenanteil.
  void _part(
    SurfaceMesh mesh,
    V3 from,
    V3 to,
    V3 front,
    List<_Ring> rings,
    double Function(double t, double ahead, double aside) effort, {
    FigureSurface Function(double t)? kind,
    int sides = 14,
  }) {
    final way = to - from;
    final d = way.unit;
    final a = front.across(d, V3.up);
    final b = d.cross(a);
    int put(V3 at, double t, double c, double n) => mesh.add(at, kind?.call(t) ?? FigureSurface.body, effort(t, c, n));
    mesh._loft(
      [
        for (final (t, ahead, back, aside) in rings)
          [
            for (var side = 0; side < sides; side++)
              () {
                final degrees = 360 * side / sides;
                final c = cosDeg(degrees);
                final n = sinDeg(degrees);
                return put(from + way * t + a * (c * (c > 0 ? ahead : back)) + b * (n * aside), t, c, n);
              }(),
          ],
      ],
      put(from + way * rings.first.$1 - d * 0.015, rings.first.$1, 0, 0),
      put(from + way * rings.last.$1 + d * 0.015, rings.last.$1, 0, 0),
    );
  }

  static const _torsoRings = <_Ring>[
    (-0.24, 0.05, 0.06, 0.055),
    (-0.18, 0.082, 0.095, 0.125),
    (-0.08, 0.096, 0.118, 0.155),
    (0.04, 0.095, 0.112, 0.158),
    (0.16, 0.09, 0.092, 0.144),
    (0.28, 0.086, 0.082, 0.13),
    (0.4, 0.088, 0.084, 0.132),
    (0.52, 0.097, 0.094, 0.146),
    (0.63, 0.11, 0.104, 0.162),
    (0.74, 0.119, 0.111, 0.176),
    (0.84, 0.116, 0.112, 0.18),
    (0.93, 0.098, 0.106, 0.172),
    (1.01, 0.074, 0.092, 0.142),
    (1.08, 0.058, 0.076, 0.094),
    (1.14, 0.05, 0.06, 0.062),
  ];

  void _torso(SurfaceMesh mesh, Rig rig) {
    const sides = 24;
    double soften(double value) => value.sign * math.pow(value.abs(), 0.85);
    int put(double t, double degrees, double ahead, double back, double aside, V3 center, Basis basis) {
      final c = cosDeg(degrees);
      final n = sinDeg(degrees);
      // Leichte Mulde zwischen den Brustmuskeln und entlang der Wirbelsäule.
      final groove = 1 - 0.06 * math.exp(-math.pow(n * 5, 2)) * _band(t, 0.1, 0.95, 0.2);
      final at = center + basis.f * (soften(c) * (c > 0 ? ahead : back) * groove) - basis.r * (soften(n) * aside);
      return mesh.add(at, t < 0.07 ? FigureSurface.shorts : FigureSurface.body, _torsoEffort(t, c, n));
    }

    mesh._loft(
      [
        for (final (t, ahead, back, aside) in _torsoRings)
          () {
            final center = rig.spineAt(t);
            final basis = rig.basisAt(t.clamp(0.0, 1.0));
            return [
              for (var side = 0; side < sides; side++) put(t, 360 * side / sides, ahead, back, aside, center, basis),
            ];
          }(),
      ],
      put(-0.26, 0, 0, 0, 0, rig.spineAt(-0.26), rig.base),
      put(1.16, 0, 0, 0, 0, rig.spineAt(1.16), rig.chest),
    );
  }

  double _torsoEffort(double t, double ahead, double aside) {
    final angle = math.atan2(aside.abs(), ahead) * 180 / math.pi;
    double zone(Muscle muscle, double height, double around) => _of(muscle) * height * around;
    return [
      zone(Muscle.chest, _band(t, 0.6, 0.98, 0.1), _band(angle, -30, 68, 22)),
      zone(Muscle.abs, _band(t, 0.02, 0.6, 0.1), _band(angle, -30, 38, 18)),
      zone(Muscle.obliques, _band(t, 0.04, 0.55, 0.1), _band(angle, 40, 118, 20)),
      zone(Muscle.lats, _band(t, 0.36, 0.86, 0.14), _band(angle, 84, 166, 18)),
      zone(Muscle.lowerBack, _band(t, 0.0, 0.42, 0.12), _band(angle, 138, 220, 20)),
      zone(Muscle.traps, _band(t, 0.7, 1.3, 0.16), _band(angle, 132, 220, 26)),
      zone(Muscle.traps, _band(t, 0.98, 1.3, 0.08), _band(angle, 55, 220, 26)),
      zone(Muscle.glutes, _band(t, -0.3, 0.02, 0.12), _band(angle, 100, 220, 24)),
    ].reduce(math.max);
  }

  void _head(SurfaceMesh mesh, Rig rig) {
    final k = rig.skull;
    _part(mesh, rig.spineAt(1.04), rig.head - k.u * 0.04, rig.chest.f, const [
      (0, 0.05, 0.062, 0.062),
      (0.35, 0.047, 0.054, 0.052),
      (0.7, 0.046, 0.05, 0.05),
      (1, 0.045, 0.05, 0.05),
    ], (t, ahead, aside) => _of(Muscle.traps) * _band(t, -1, 0.45, 0.3) * _band(ahead, -2, 0.3, 0.6));
    const rows = <(double, double, double, double, double)>[
      (-0.122, 0.04, 0.026, 0.028, 0.026),
      (-0.104, 0.032, 0.046, 0.044, 0.042),
      (-0.07, 0.016, 0.068, 0.066, 0.058),
      (-0.03, 0.004, 0.084, 0.084, 0.07),
      (0.01, 0, 0.09, 0.092, 0.075),
      (0.05, -0.004, 0.09, 0.094, 0.076),
      (0.084, -0.008, 0.076, 0.082, 0.066),
      (0.108, -0.01, 0.05, 0.058, 0.045),
    ];
    int put(double up, double shift, double c, double n, double ahead, double back, double aside) {
      final hair = up > 0.062 || (c < 0.25 && up > -0.045 && (c < -0.25 || up > 0.015));
      return mesh.add(
        rig.head + k.u * up + k.f * (shift + c * (c > 0 ? ahead : back)) - k.r * (n * aside),
        hair ? FigureSurface.hair : FigureSurface.body,
      );
    }

    mesh._loft(
      [
        for (final (up, shift, ahead, back, aside) in rows)
          [
            for (var side = 0; side < 18; side++)
              put(up, shift, cosDeg(20.0 * side), sinDeg(20.0 * side), ahead, back, aside),
          ],
      ],
      put(-0.128, 0.04, 0, 0, 0, 0, 0),
      put(0.12, -0.01, 0, 0, 0, 0, 0),
    );
    (FigureSurface, double) skin(V3 _) => (FigureSurface.body, 0);
    mesh._ellipsoid(rig.head + k.at(0.092, -0.018, 0), k.f * 0.018, k.u * 0.022, k.r * 0.012, skin, rows: 5, sides: 8);
    for (final s in const [-1.0, 1.0]) {
      mesh._ellipsoid(
        rig.head + k.at(-0.004, -0.012, s * 0.074),
        k.f * 0.016,
        k.u * 0.026,
        k.r * 0.01,
        skin,
        rows: 5,
        sides: 8,
      );
    }
  }

  void _arm(SurfaceMesh mesh, Rig rig, int s) {
    final arm = rig.armAt(s);
    final chest = rig.chest;
    final upper = (arm.elbow - arm.shoulder).unit;
    final fore = (arm.wrist - arm.elbow).unit;
    final outer = chest.r * s.toDouble();
    // Schulter: vorderer, seitlicher und hinterer Anteil bleiben am Rumpf ausgerichtet.
    double delts(V3 way) {
      final ahead = way.dot(chest.f);
      return [
        _of(Muscle.frontDelts) * _band(ahead, 0.25, 2, 0.5),
        _of(Muscle.sideDelts) * _band(ahead, -0.45, 0.45, 0.4),
        _of(Muscle.rearDelts) * _band(ahead, -2, -0.25, 0.5),
      ].reduce(math.max);
    }

    final a = outer.across(upper, chest.f);
    final b = upper.cross(a);
    mesh._ellipsoid(
      arm.shoulder + upper * 0.018,
      a * 0.066,
      upper * 0.084,
      b * 0.066,
      (at) => (FigureSurface.body, delts((a * at.x + upper * at.y + b * at.z).unit)),
      rows: 9,
      sides: 14,
    );
    _part(
      mesh,
      arm.shoulder,
      arm.elbow,
      arm.bend,
      const [
        (0.08, 0.05, 0.052, 0.05),
        (0.25, 0.052, 0.054, 0.048),
        (0.45, 0.053, 0.052, 0.044),
        (0.65, 0.047, 0.047, 0.04),
        (0.85, 0.038, 0.04, 0.037),
        (1, 0.035, 0.036, 0.036),
      ],
      (t, ahead, aside) => [
        _of(Muscle.biceps) * _band(t, 0.22, 0.95, 0.16) * _band(ahead, 0.2, 2, 0.45),
        _of(Muscle.triceps) * _band(t, 0.18, 0.92, 0.16) * _band(ahead, -2, -0.15, 0.45),
        t < 0.4
            ? delts((arm.bend.across(upper, V3.up) * ahead + upper.cross(arm.bend.across(upper, V3.up)) * aside).unit) *
                  _band(t, -1, 0.26, 0.2)
            : 0.0,
      ].reduce(math.max),
    );
    (FigureSurface, double) skin(V3 _) => (FigureSurface.body, 0);
    mesh._ellipsoid(
      arm.elbow,
      arm.bend.across(upper, V3.up) * 0.037,
      upper * 0.037,
      upper.cross(arm.bend.across(upper, V3.up)) * 0.037,
      skin,
      rows: 7,
    );
    final forearms = _of(Muscle.forearms);
    _part(mesh, arm.elbow, arm.wrist, arm.bend, const [
      (0, 0.036, 0.035, 0.036),
      (0.2, 0.042, 0.04, 0.044),
      (0.4, 0.039, 0.038, 0.042),
      (0.65, 0.031, 0.031, 0.034),
      (0.88, 0.024, 0.024, 0.029),
      (1, 0.023, 0.023, 0.028),
    ], (t, ahead, aside) => forearms * _band(t, 0.02, 0.8, 0.2));
    // Hand: Faust um den Griff oder offen aufgelegt.
    final palm = (arm.grip - arm.wrist).unit;
    final thumb = arm.thumb.across(palm, fore);
    final back = palm.cross(thumb);
    if (arm.flat) {
      mesh
        .._ellipsoid(arm.grip - palm * 0.005, thumb * 0.043, palm * 0.092, back * 0.02, skin, rows: 7)
        .._ellipsoid(
          arm.grip + thumb * 0.045 - palm * 0.02,
          thumb * 0.028,
          palm * 0.034,
          back * 0.014,
          skin,
          rows: 5,
          sides: 8,
        );
    } else {
      mesh
        .._ellipsoid(arm.grip - palm * 0.008, thumb * 0.046, palm * 0.052, back * 0.036, skin, rows: 7)
        .._ellipsoid(
          arm.grip + thumb * 0.042 + palm * 0.012,
          thumb * 0.018,
          palm * 0.034,
          back * 0.026,
          skin,
          rows: 5,
          sides: 8,
        );
    }
  }

  void _leg(SurfaceMesh mesh, Rig rig, int s) {
    final leg = rig.legAt(s);
    final upper = (leg.knee - leg.hip).unit;
    final front = leg.front.across(upper, rig.base.f);
    final side = upper.cross(front);
    final inner = side.dot(rig.base.r) * -s > 0 ? 1.0 : -1.0;
    final glutes = _of(Muscle.glutes);
    // Gesäß hinter dem Hüftgelenk, wandert beim Beugen mit dem Oberschenkel.
    final seat = (rig.base.u * 0.1 - rig.base.f - front).unit;
    mesh._ellipsoid(
      leg.hip + rig.base.f * -0.036 - front * 0.012 - rig.base.u * 0.012,
      rig.base.f * 0.09,
      rig.base.u * 0.1,
      rig.base.r * 0.082,
      (at) => (FigureSurface.shorts, glutes * _band((rig.base.f * at.x + rig.base.u * at.y).dot(seat), 0.0, 2, 0.6)),
      rows: 9,
      sides: 14,
    );
    _part(
      mesh,
      leg.hip,
      leg.knee,
      front,
      const [
        (0, 0.08, 0.088, 0.078),
        (0.14, 0.088, 0.092, 0.085),
        (0.3, 0.09, 0.086, 0.083),
        (0.46, 0.086, 0.078, 0.076),
        (0.62, 0.077, 0.069, 0.067),
        (0.78, 0.063, 0.058, 0.057),
        (0.9, 0.054, 0.05, 0.052),
        (1, 0.05, 0.046, 0.05),
      ],
      (t, ahead, aside) => [
        _of(Muscle.quads) * _band(t, 0.1, 0.95, 0.14) * _band(ahead, 0.05, 2, 0.5),
        _of(Muscle.hamstrings) * _band(t, 0.12, 0.95, 0.14) * _band(ahead, -2, -0.2, 0.5),
        _of(Muscle.adductors) * _band(t, -0.1, 0.62, 0.2) * _band(aside * inner, 0.35, 2, 0.45),
        glutes * _band(t, -1, 0.16, 0.16) * _band(ahead, -2, -0.1, 0.5),
      ].reduce(math.max),
      kind: (t) => t < 0.4 ? FigureSurface.shorts : FigureSurface.body,
      sides: 16,
    );
    final lower = (leg.ankle - leg.knee).unit;
    // Schienbeinkante: dreht beim Beugen mit dem Unterschenkel.
    final edge = (upper + leg.front * 0.3).across(lower, leg.front);
    (FigureSurface, double) skin(V3 _) => (FigureSurface.body, 0);
    mesh._ellipsoid(leg.knee + (front + edge) * 0.003, edge * 0.053, lower * 0.055, lower.cross(edge) * 0.05, skin);
    _part(mesh, leg.knee, leg.ankle, edge, const [
      (0, 0.047, 0.046, 0.048),
      (0.14, 0.046, 0.058, 0.051),
      (0.28, 0.045, 0.067, 0.055),
      (0.44, 0.042, 0.06, 0.05),
      (0.62, 0.037, 0.044, 0.041),
      (0.8, 0.031, 0.035, 0.033),
      (0.94, 0.03, 0.034, 0.031),
      (1, 0.031, 0.036, 0.032),
    ], (t, ahead, aside) => _of(Muscle.calves) * _band(t, 0.04, 0.68, 0.14) * _band(ahead, -2, 0.1, 0.5));
    _foot(mesh, leg, lower);
  }

  void _foot(SurfaceMesh mesh, RigLeg leg, V3 lower) {
    final toe = leg.toe;
    final up = (-lower).across(toe, leg.front);
    final right = toe.cross(up);
    // Lage entlang der Sohle, Höhe über und Breite um den Knöchel; die Sohle liegt 8 cm darunter.
    const rows = <(double, double, double)>[
      (-0.066, 0.018, 0.022),
      (-0.052, 0.062, 0.034),
      (-0.02, 0.092, 0.038),
      (0.03, 0.088, 0.039),
      (0.08, 0.062, 0.043),
      (0.13, 0.042, 0.047),
      (0.165, 0.032, 0.04),
      (0.185, 0.02, 0.024),
    ];
    int put(V3 at) => mesh.add(at, FigureSurface.shoe);
    mesh._loft(
      [
        for (final (along, height, half) in rows)
          [
            for (var side = 0; side < 12; side++)
              () {
                final c = cosDeg(30.0 * side);
                final n = sinDeg(30.0 * side);
                final lift = c > 0 ? 0.02 + (height - 0.02) * c : 0.02 * (1 + math.max(-1.0, c * 2.4));
                return put(leg.ankle + toe * along + up * (lift - 0.08) + right * (n * half));
              }(),
          ],
      ],
      put(leg.ankle - toe * 0.068 - up * 0.07),
      put(leg.ankle + toe * 0.188 - up * 0.07),
    );
  }

  /// Feste Geräte als eigenes Netz (einmal je Übung).
  static SurfaceMesh props(Iterable<GymShape> shapes) {
    final mesh = SurfaceMesh();
    shapes.forEach(mesh.addShape);
    return mesh;
  }
}
