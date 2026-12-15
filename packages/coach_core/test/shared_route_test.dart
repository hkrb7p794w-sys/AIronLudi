import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

/// Strecke nach Norden mit [count] Punkten alle ≈ 111 m, Höhe steigt um 1,5 m je Punkt.
IndoorRoute _route(int count, {String title = 'Hügel'}) => IndoorRoute.fromPoints([
  for (var i = 0; i < count; i++) GeoPoint(49.0 + i * 0.001, 11.0, elevation: 300 + i * 1.5),
], title: title);

Map<String, Object?> _json(
  String id, {
  String? course,
  bool mine = false,
  String created = '2026-12-15T18:00:00.000Z',
}) => {
  'id': id,
  'title': 'Roth',
  'course': course,
  'length': 180000,
  'gain': 1300,
  'loop': true,
  'by': {'username': 'anna', 'displayName': 'Anna'},
  'mine': mine,
  'created': created,
};

void main() {
  group('SharedRoute', () {
    test('liest die Liste des Workers', () {
      final route = SharedRoute.fromJson(_json('0123456789abcdef', course: 'challenge-roth'))!;
      expect(route.id, '0123456789abcdef');
      expect(route.courseId, 'challenge-roth');
      expect(route.length, 180000);
      expect(route.elevationGain, 1300);
      expect(route.isLoop, isTrue);
      expect(route.byName, 'Anna');
      expect(route.mine, isFalse);
      expect(route.created, DateTime.utc(2026, 12, 15, 18));
      expect(route.decode(), isNull, reason: 'in der Liste ohne Punkte');

      final noName = SharedRoute.fromJson({
        ..._json('x'),
        'by': {'username': 'ben', 'displayName': ''},
      })!;
      expect(noName.byName, 'ben');
      expect(SharedRoute.fromJson({..._json('x'), 'by': null}), isNull);
      expect(SharedRoute.fromJson({..._json('x'), 'length': '180'}), isNull);
      expect(SharedRoute.fromJson('kaputt'), isNull);
    });

    test('Anfrage zum Teilen und zurück wie im Squad', () {
      final route = _route(40, title: 'Hausrunde');
      final request = SharedRoute.request(route, title: 'Hausrunde', elevationGain: 58.4, courseId: 'challenge-roth');
      expect(request['title'], 'Hausrunde');
      expect(request['course'], 'challenge-roth');
      expect(request['length'], route.length.round());
      expect(request['gain'], 58);
      expect(request['loop'], isFalse);
      expect(SharedRoute.request(route, title: 'x', elevationGain: 0).containsKey('course'), isFalse);

      final loaded = SharedRoute.fromJson({
        ..._json('0123456789abcdef'),
        'polyline': request['polyline'],
        'elevations': request['elevations'],
      })!;
      final decoded = loaded.decode()!;
      expect(decoded.title, 'Roth');
      expect(decoded.points, hasLength(40));
      expect(decoded.length, closeTo(route.length, 5));
      expect(decoded.points.last.elevation, closeTo(300 + 39 * 1.5, 0.1));

      // Ohne Höhen bleibt die Strecke flach.
      final flat = SharedRoute.fromJson({..._json('x'), 'polyline': request['polyline'], 'elevations': ''})!.decode()!;
      expect(flat.hasElevation, isFalse);
    });

    test('neueste Strecke je Rennen', () {
      final routes = [
        SharedRoute.fromJson(_json('neu', course: 'challenge-roth', created: '2026-12-15T18:00:00Z'))!,
        SharedRoute.fromJson(_json('frei', created: '2026-12-14T18:00:00Z'))!,
        SharedRoute.fromJson(_json('alt', course: 'challenge-roth', created: '2026-12-13T18:00:00Z'))!,
        SharedRoute.fromJson(_json('kona', course: 'ironman-world-championship', created: '2026-12-12T18:00:00Z'))!,
      ];
      final byCourse = SharedRoute.byCourse(routes);
      expect(byCourse.keys, unorderedEquals(['challenge-roth', 'ironman-world-championship']));
      expect(byCourse['challenge-roth']!.id, 'neu');
    });
  });
}
