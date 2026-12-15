import '../social/social.dart';
import 'indoor_route.dart';
import 'squad.dart';

/// Geteilte Strecke in AIronQuads, wie der Worker sie liefert (`worker/src/shared-routes.ts`): Wer eine GPX-Datei oder
/// die Radstrecke eines Rennens lädt, teilt sie mit allen, die ein AIronLudi-Konto haben (je Strecke abschaltbar).
/// In der Liste ohne Punkte; [polyline] und [elevations] nur beim Laden einer Strecke.
final class SharedRoute {
  const SharedRoute({
    required this.id,
    required this.title,
    required this.length,
    required this.elevationGain,
    required this.isLoop,
    required this.by,
    required this.mine,
    this.courseId,
    this.created,
    this.polyline,
    this.elevations,
  });

  /// Kennung auf dem Server: `IndoorRoute.hash` der Strecke, mit der sie zuerst geteilt wurde.
  final String id;
  final String title;

  /// Rennen aus `RaceCourses`, falls die Strecke eines ist.
  final String? courseId;

  /// Meter (eine Runde bei Rundkursen).
  final double length;
  final double elevationGain;
  final bool isLoop;

  /// Wer sie geteilt hat.
  final SocialPerson by;

  /// Von dir geteilt.
  final bool mine;
  final DateTime? created;
  final String? polyline;
  final String? elevations;

  /// Name, wie er in der App steht („von Anna“).
  String get byName => by.displayName.isNotEmpty ? by.displayName : by.username;

  static SharedRoute? fromJson(Object? json) {
    if (json is! Map) return null;
    final (id, title, length, by) = (json['id'], json['title'], json['length'], json['by']);
    if (id is! String || title is! String || length is! num || by is! Map) return null;
    final (username, displayName) = (by['username'], by['displayName']);
    if (username is! String) return null;
    final course = json['course'];
    return SharedRoute(
      id: id,
      title: title,
      courseId: course is String ? course : null,
      length: length.toDouble(),
      elevationGain: (json['gain'] as num?)?.toDouble() ?? 0,
      isLoop: json['loop'] == true,
      by: SocialPerson(username: username, displayName: displayName is String ? displayName : ''),
      mine: json['mine'] == true,
      created: DateTime.tryParse(json['created'] as String? ?? ''),
      polyline: json['polyline'] as String?,
      elevations: json['elevations'] as String?,
    );
  }

  /// Anfrage zum Teilen (`PUT /v1/routes/<id>`): Punkte wie im Squad gepackt (höchstens [SquadRoute.maxPoints]),
  /// Länge und Höhenmeter wie in der eigenen Liste ([elevationGain]: ungeglättet, 0 ohne Höhen).
  static Map<String, Object?> request(
    IndoorRoute route, {
    required String title,
    required double elevationGain,
    String? courseId,
  }) {
    final encoded = SquadRoute.encode(route);
    return {
      'title': title,
      'course': ?courseId,
      'polyline': encoded.polyline,
      'elevations': encoded.elevations,
      'length': route.length.round(),
      'gain': elevationGain.round(),
      'loop': route.isLoop,
    };
  }

  /// Strecke zum Speichern; `null` ohne Punkte (Eintrag aus der Liste) oder wenn sie kaputt ist.
  IndoorRoute? decode() {
    final (polyline, elevations) = (this.polyline, this.elevations);
    if (polyline == null) return null;
    return SquadRoute.decode(polyline: polyline, elevations: elevations ?? '', title: title);
  }

  /// Neueste geteilte Strecke je Rennen ([routes] neueste zuerst, wie sie der Worker liefert).
  static Map<String, SharedRoute> byCourse(Iterable<SharedRoute> routes) => {
    for (final route in routes.toList().reversed) ?route.courseId: route,
  };
}
