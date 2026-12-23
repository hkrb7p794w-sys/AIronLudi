import 'dart:math' as math;

double lerp(double a, double b, double u) => a + (b - a) * u;

double sinDeg(double degrees) => math.sin(degrees * math.pi / 180);

double cosDeg(double degrees) => math.cos(degrees * math.pi / 180);

/// Punkt oder Richtung im Raum der 3D-Figur, in Metern: x nach vorn (Blickrichtung der stehenden Figur), y nach
/// oben, z zur rechten Körperseite.
final class V3 {
  const V3(this.x, this.y, this.z);

  static const zero = V3(0, 0, 0);
  static const forward = V3(1, 0, 0);
  static const up = V3(0, 1, 0);
  static const right = V3(0, 0, 1);

  final double x;
  final double y;
  final double z;

  V3 operator +(V3 other) => V3(x + other.x, y + other.y, z + other.z);
  V3 operator -(V3 other) => V3(x - other.x, y - other.y, z - other.z);
  V3 operator *(double factor) => V3(x * factor, y * factor, z * factor);
  V3 operator -() => V3(-x, -y, -z);

  double dot(V3 other) => x * other.x + y * other.y + z * other.z;

  V3 cross(V3 other) => V3(y * other.z - z * other.y, z * other.x - x * other.z, x * other.y - y * other.x);

  double get length => math.sqrt(x * x + y * y + z * z);

  V3 get unit {
    final value = length;
    return value < 1e-9 ? V3.zero : this * (1 / value);
  }

  V3 to(V3 other, double u) => V3(lerp(x, other.x, u), lerp(y, other.y, u), lerp(z, other.z, u));

  /// Anteil senkrecht zur Richtung [axis] (Einheitsvektor), auf Länge 1; [fallback], falls keiner bleibt.
  V3 across(V3 axis, V3 fallback) {
    final rest = this - axis * dot(axis);
    if (rest.length > 1e-4) return rest.unit;
    final other = fallback - axis * fallback.dot(axis);
    if (other.length > 1e-4) return other.unit;
    return (axis.y.abs() < 0.9 ? V3.up.cross(axis) : V3.forward.cross(axis)).unit;
  }

  @override
  String toString() => '(${x.toStringAsFixed(3)}, ${y.toStringAsFixed(3)}, ${z.toStringAsFixed(3)})';
}

/// Richtung zwischen [a] und [b] auf dem kürzesten Bogen.
V3 arc(V3 a, V3 b, double u) {
  final from = a.unit;
  final to = b.unit;
  final angle = math.acos(from.dot(to).clamp(-1.0, 1.0));
  if (angle < 1e-4) return from;
  final s = math.sin(angle);
  return (from * (math.sin((1 - u) * angle) / s) + to * (math.sin(u * angle) / s)).unit;
}

/// Ausrichtung eines Körperteils: [f] nach vorn (Bauchseite), [u] zum Kopf, [r] zur rechten Seite.
final class Basis {
  const Basis(this.f, this.u, this.r);

  factory Basis.of({required V3 f, required V3 u}) => Basis(f.unit, u.unit, f.cross(u).unit);

  static const upright = Basis(V3.forward, V3.up, V3.right);

  final V3 f;
  final V3 u;
  final V3 r;

  /// Nach vorn neigen (Grad).
  Basis pitch(double degrees) {
    final c = cosDeg(degrees);
    final s = sinDeg(degrees);
    return Basis(f * c - u * s, u * c + f * s, r);
  }

  /// Zur rechten Seite neigen.
  Basis roll(double degrees) {
    final c = cosDeg(degrees);
    final s = sinDeg(degrees);
    return Basis(f, u * c + r * s, r * c - u * s);
  }

  /// Nach rechts drehen.
  Basis turn(double degrees) {
    final c = cosDeg(degrees);
    final s = sinDeg(degrees);
    return Basis(f * c + r * s, u, r * c - f * s);
  }

  V3 at(double forward, double upward, double sideward) => f * forward + u * upward + r * sideward;
}
