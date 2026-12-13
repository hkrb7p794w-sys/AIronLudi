/// Anstiege einer Strecke: wo sie beginnen, wie lang und steil sie sind – für „Nächster Anstieg“ während der Fahrt.
library;

import 'indoor_route.dart';

/// Ein Anstieg zwischen [start] und [end] (Meter ab Start der Runde) mit [gain] Höhenmetern.
final class RouteClimb {
  const RouteClimb({required this.start, required this.end, required this.gain});

  final double start;
  final double end;
  final double gain;

  double get length => end - start;

  /// Mittlere Steigung in Prozent.
  double get averageGrade => length > 0 ? gain / length * 100 : 0;

  @override
  bool operator ==(Object other) =>
      other is RouteClimb && other.start == start && other.end == end && other.gain == gain;

  @override
  int get hashCode => Object.hash(start, end, gain);

  @override
  String toString() => 'RouteClimb(${start.round()}–${end.round()} m, ${gain.round()} hm)';
}

/// Was vor dem Fahrer liegt: der Anstieg, in dem er gerade ist ([inside], [ahead] = verbleibende Meter), oder der
/// nächste ([ahead] = Meter bis zum Fuß).
typedef ClimbAhead = ({RouteClimb climb, bool inside, double ahead});

abstract final class RouteClimbs {
  /// Ein Anstieg hat mindestens so viele Höhenmeter …
  static const minGain = 20.0;

  /// … ist mindestens so lang …
  static const minLength = 300.0;

  /// … und im Mittel mindestens so steil (Prozent).
  static const minGrade = 2.5;

  /// So weit darf es zwischendurch bergab gehen, ohne dass der Anstieg endet (Meter).
  static const maxDip = 10.0;

  /// Flaches am Fuß und oben (Abschnitte unter dieser Steigung in Prozent) zählt nicht zum Anstieg.
  static const flatGrade = 1.0;

  /// Nach so vielen Metern Flachem endet ein Anstieg (ein Plateau trennt zwei Anstiege).
  static const maxFlat = 200.0;

  /// Anstiege der Strecke in Fahrtrichtung (aus den geglätteten Höhen).
  static List<RouteClimb> find(IndoorRoute route) {
    final points = route.points;
    final climbs = <RouteClimb>[];
    if (points.length < 2) return climbs;
    var start = 0;
    var top = 0;
    void close() {
      if (top <= start) return;
      // Flachen Anlauf und flaches Ende abschneiden.
      bool flat(int index) {
        final span = points[index + 1].distance - points[index].distance;
        return span <= 0 || (points[index + 1].elevation - points[index].elevation) / span * 100 < flatGrade;
      }

      var from = start;
      while (from < top && flat(from)) {
        from += 1;
      }
      var to = top;
      while (to > from && flat(to - 1)) {
        to -= 1;
      }
      final climb = RouteClimb(
        start: points[from].distance,
        end: points[to].distance,
        gain: points[to].elevation - points[from].elevation,
      );
      if (climb.gain >= minGain && climb.length >= minLength && climb.averageGrade >= minGrade) climbs.add(climb);
    }

    var flatRun = 0.0;
    for (var i = 1; i < points.length; i++) {
      final elevation = points[i].elevation;
      final span = points[i].distance - points[i - 1].distance;
      final rising = span > 0 && (elevation - points[i - 1].elevation) / span * 100 >= flatGrade;
      flatRun = rising ? 0 : flatRun + span;
      if (top > start && flatRun > maxFlat) {
        close();
        start = i;
        top = i;
        flatRun = 0;
      } else if (elevation >= points[top].elevation) {
        top = i;
      } else if (points[top].elevation - elevation > maxDip) {
        close();
        start = i;
        top = i;
      } else if (elevation < points[start].elevation) {
        // Neuer Tiefpunkt vor dem eigentlichen Anstieg: dort beginnt er.
        start = i;
        top = i;
      }
    }
    close();
    return climbs;
  }

  /// Anstieg, in dem der Fahrer nach [lapDistance] Metern der Runde ist, sonst der nächste – bei Rundkursen auch in der
  /// nächsten Runde (Länge [lapLength]); `null`, wenn keiner mehr kommt.
  static ClimbAhead? ahead(List<RouteClimb> climbs, double lapDistance, {bool isLoop = false, double lapLength = 0}) {
    for (final climb in climbs) {
      if (lapDistance < climb.start) return (climb: climb, inside: false, ahead: climb.start - lapDistance);
      if (lapDistance < climb.end) return (climb: climb, inside: true, ahead: climb.end - lapDistance);
    }
    if (isLoop && climbs.isNotEmpty && lapLength > 0) {
      final first = climbs.first;
      return (climb: first, inside: false, ahead: lapLength - lapDistance + first.start);
    }
    return null;
  }
}
