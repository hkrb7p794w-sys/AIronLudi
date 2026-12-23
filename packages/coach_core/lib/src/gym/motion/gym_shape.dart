import 'vec3.dart';

/// Werkstoff eines Geräteteils; die Farbe legt die Oberfläche fest.
enum GymMaterial { steel, iron, pad, frame, cable, band, ball, wood }

/// Einfacher Körper, aus denen Geräte und Gewichte zusammengesetzt sind.
sealed class GymShape {
  const GymShape(this.material, {this.framed = true});

  final GymMaterial material;

  /// Zählt für den Bildausschnitt mit (hohe Kabeltürme nicht, sonst wird die Figur klein).
  final bool framed;

  Iterable<V3> get extent;
}

/// Runder Stab oder Scheibe von [a] nach [b].
final class Rod extends GymShape {
  const Rod(super.material, this.a, this.b, this.radius, {super.framed, this.sides = 8});

  final V3 a;
  final V3 b;
  final double radius;
  final int sides;

  @override
  Iterable<V3> get extent => [a, b];
}

/// Quader um [center] mit den halben Kanten [i], [j], [k].
final class Slab extends GymShape {
  const Slab(super.material, this.center, this.i, this.j, this.k, {super.framed});

  /// Achsparallel, volle Maße.
  Slab.box(GymMaterial material, V3 center, double x, double y, double z, {bool framed = true})
    : this(material, center, V3(x / 2, 0, 0), V3(0, y / 2, 0), V3(0, 0, z / 2), framed: framed);

  final V3 center;
  final V3 i;
  final V3 j;
  final V3 k;

  @override
  Iterable<V3> get extent => [center + i + j, center - i - j, center + i - j, center - i + j];
}

/// Kugel.
final class Globe extends GymShape {
  const Globe(super.material, this.center, this.radius, {super.framed});

  final V3 center;
  final double radius;

  @override
  Iterable<V3> get extent => [center + V3.up * radius, center - V3.up * radius, center + V3.forward * radius];
}
