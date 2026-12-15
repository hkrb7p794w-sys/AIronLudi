import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

/// Strecke nach Norden mit [count] Punkten alle ≈ 111 m, Höhe steigt um 1,5 m je Punkt.
IndoorRoute _route(int count, {String title = 'Hügel'}) => IndoorRoute.fromPoints([
  for (var i = 0; i < count; i++) GeoPoint(49.0 + i * 0.001, 11.0, elevation: 300 + i * 1.5),
], title: title);

void main() {
  group('SquadCode', () {
    test('normalisiert und prüft wie der Worker', () {
      expect(SquadCode.normalize(' abc-234 '), 'ABC234');
      expect(SquadCode.isValid('ABC234'), isTrue);
      expect(SquadCode.isValid('ABC10I'), isFalse, reason: '0, 1 und I gibt es nicht');
      expect(SquadCode.isValid('ABC23'), isFalse);
      expect(SquadCode.display('ABC234'), 'ABC 234');
    });
  });

  group('SquadLink', () {
    test('liest coach:// und ironludi://, baut die Seite zum Teilen', () {
      final link = SquadLink.fromUri(
        Uri.parse('coach://squad?worker=https%3A%2F%2Fcoach-ai.example.workers.dev%2F&code=abc234'),
      )!;
      expect(link.workerURL, 'https://coach-ai.example.workers.dev');
      expect(link.code, 'ABC234');
      expect(link.matches('https://coach-ai.example.workers.dev'), isTrue);
      expect(link.matches('https://anderer.example.dev'), isFalse);
      expect(SquadLink.fromUri(Uri.parse('ironludi://squad?worker=https://x.example.dev&code=ABC234')), isNotNull);
      expect(SquadLink.fromUri(Uri.parse('coach://squad?worker=http://x.example.dev&code=ABC234')), isNull);
      expect(SquadLink.fromUri(Uri.parse('coach://squad?worker=https://x.example.dev&code=ABC')), isNull);
      expect(SquadLink.fromUri(Uri.parse('coach://join?worker=https://x.example.dev&code=ABC234')), isNull);
      expect(
        SquadLink.shareURL(workerURL: 'https://coach-ai.example.workers.dev', code: 'ABC234').toString(),
        'https://coach-ai.example.workers.dev/q/ABC234',
      );
    });
  });

  group('SquadRoute', () {
    test('kodiert Punkte und Höhen; wer entpackt, fährt dieselben Meter', () {
      final route = _route(40);
      final encoded = SquadRoute.encode(route);
      final decoded = SquadRoute.decode(polyline: encoded.polyline, elevations: encoded.elevations, title: 'Hügel')!;
      expect(decoded.points, hasLength(route.points.length));
      expect(decoded.length, closeTo(route.length, 2));
      expect(decoded.elevationGain, closeTo(route.elevationGain, 0.5));
      expect(decoded.hasElevation, isTrue);
      // Ein zweites Mal ändert nichts mehr: Alle fahren die Fassung aus dem Squad.
      final again = SquadRoute.roundTrip(decoded)!;
      expect(again.length, decoded.length);
      expect(again.hash, decoded.hash);
    });

    test('lange Strecken werden auf höchstens 4000 Punkte gekürzt, ohne Höhen bleibt es ohne', () {
      final long = IndoorRoute.fromPoints([
        for (var i = 0; i < 9000; i++) GeoPoint(49.0 + i * 0.0002, 11.0 + (i.isEven ? 0.00003 : 0)),
      ], title: 'Lang');
      final encoded = SquadRoute.encode(long);
      expect(encoded.elevations, isEmpty);
      final decoded = SquadRoute.decode(polyline: encoded.polyline, elevations: '', title: 'Lang')!;
      expect(decoded.points.length, lessThanOrEqualTo(SquadRoute.maxPoints));
      expect(decoded.hasElevation, isFalse);
      expect(decoded.length, closeTo(long.length, long.length * 0.01));
      expect(encoded.polyline.length, lessThan(60000));
    });

    test('kaputte Daten ergeben null', () {
      expect(SquadRoute.decode(polyline: '', elevations: '', title: 'x'), isNull);
      final encoded = SquadRoute.encode(_route(10));
      expect(SquadRoute.decode(polyline: encoded.polyline, elevations: '_ibE', title: 'x'), isNull);
    });
  });

  group('Squad', () {
    test('Anfrage zum Erstellen und Antwort des Workers', () {
      final route = _route(30, title: 'Roth');
      final request = Squad.createRequest(route: route, limit: (meters: 2000.4, seconds: null), invite: ['ben']);
      final body = request['route']! as Map;
      expect(request['title'], 'Roth');
      expect(body['limit'], {'meters': 2000});
      expect(body['loop'], isFalse);
      expect(request['invite'], ['ben']);

      final squad = Squad.fromJson({
        'code': 'ABC234',
        'title': 'Roth',
        'host': {'username': 'anna', 'displayName': 'Anna'},
        'isHost': false,
        'status': 'joined',
        'startsIn': -14,
        'expiresIn': 3600,
        'length': route.length,
        'loop': false,
        'limit': {'seconds': 3600},
        'members': [
          {'username': 'anna', 'displayName': 'Anna', 'status': 'joined', 'host': true},
          {
            'username': 'ben',
            'displayName': 'Ben',
            'status': 'joined',
            'state': {'meters': 512.3, 'watts': 232, 'speed': 33.3, 'wkg': 3.1, 'elapsed': 14, 'finished': false},
            'age': 20,
          },
          {'username': 'cara', 'displayName': 'Cara', 'status': 'invited'},
        ],
        'route': {'polyline': body['polyline'], 'elevations': body['elevations']},
      })!;
      expect(squad.limit, (meters: null, seconds: 3600));
      expect(squad.joined.map((member) => member.username), ['anna', 'ben']);
      expect(squad.members[0].isHost, isTrue);
      expect(squad.members[1].state?.wattsPerKilogram, 3.1);
      expect(squad.members[1].isStale, isTrue);
      expect(squad.members[2].status, SquadStatus.invited);
      expect(squad.decodeRoute()?.length, closeTo(route.length, 2));
      expect(squad.copyWith(startsIn: () => null).startsIn, isNull);
      expect(Squad.fromJson({'code': 'ABC234'}), isNull);
    });

    test('Squad mit Workout: ohne Strecke, Workout im Detail, Titel in der Liste', () {
      const workout = SquadWorkout(
        title: 'Sweet Spot',
        segments: [SquadSegment(seconds: 600, start: 900, end: 900, kind: WorkoutStepKind.interval)],
      );
      final request = Squad.createRequest(workout: workout, invite: const []);
      expect(request['title'], 'Sweet Spot');
      expect(request.containsKey('route'), isFalse);
      expect(request['workout'], workout.toJson());

      final squad = Squad.fromJson({
        'code': 'ABC234',
        'title': 'Sweet Spot',
        'isHost': true,
        'status': 'joined',
        'length': 0,
        'hasRoute': false,
        'workoutTitle': 'Sweet Spot',
        'members': <Object>[],
        'workout': workout.toJson(),
      })!;
      expect(squad.hasRoute, isFalse);
      expect(squad.decodeRoute(), isNull);
      expect(squad.workout?.toTrainer(ftp: 300).segments.single.startWatts, 270);
      expect(squad.copyWith(startsIn: () => 5).workout, isNotNull);
      // Ältere Worker kennen `hasRoute` nicht: dann mit Strecke.
      final old = Squad.fromJson({
        'code': 'ABC234',
        'title': 'Roth',
        'status': 'joined',
        'length': 1000,
        'members': <Object>[],
      })!;
      expect(old.hasRoute, isTrue);
      expect(old.workout, isNull);
    });

    test('Stand als JSON: W/kg nur, wenn geteilt', () {
      const state = SquadRiderState(meters: 1234.56, watts: 250, speedKmh: 34.27, elapsed: 120);
      expect(state.toJson(), {'meters': 1234.6, 'watts': 250, 'speed': 34.3, 'elapsed': 120, 'finished': false});
      const shared = SquadRiderState(meters: 1, watts: 250, speedKmh: 30, elapsed: 1, wattsPerKilogram: 3.456);
      expect(shared.toJson()['wkg'], 3.5);
      expect(SquadRiderState.fromJson(shared.toJson())?.wattsPerKilogram, 3.5);
      const aiming = SquadRiderState(meters: 1, watts: 231, speedKmh: 30, elapsed: 1, target: 240);
      expect(aiming.toJson()['target'], 240);
      expect(SquadRiderState.fromJson(aiming.toJson())?.target, 240);
      expect(SquadRiderState.fromJson({...aiming.toJson(), 'target': 'viel'}), isNull);
    });
  });

  group('SquadEvent', () {
    test('Anfrage und Antwort: feste Startzeit, offen für alle mit Konto', () {
      final request = Squad.createRequest(
        workout: SquadWorkout.fromJson({
          'title': 'Sweet Spot',
          'segments': [
            {'s': 600, 'a': 900, 'k': 'interval'},
          ],
        }),
        invite: const [],
        startsIn: 7200,
        isPublic: true,
      );
      expect(request['startsIn'], 7200);
      expect(request['public'], true);
      // Ohne Startzeit gibt es kein offenes Event; ohne Wunsch bleibt es bei Code und Einladung.
      expect(Squad.createRequest(invite: const [], isPublic: true).containsKey('public'), isFalse);
      expect(Squad.createRequest(invite: const [], startsIn: 600).containsKey('public'), isFalse);

      final event = Squad.fromJson({
        'code': 'ABC234',
        'title': 'Sonntagsrunde',
        'length': 42000,
        'status': 'none',
        'members': const <Object?>[],
        'startsIn': 7200,
        'public': true,
        'planned': true,
      })!;
      expect(event.isPublic, isTrue);
      expect(event.isPlanned, isTrue);
      expect(event.copyWith(startsIn: () => 60).isPublic, isTrue);
      final squad = Squad.fromJson({
        'code': 'ABC234',
        'title': 'Squad',
        'length': 0,
        'status': 'joined',
        'members': const <Object?>[],
      })!;
      expect(squad.isPublic, isFalse);
      expect(squad.isPlanned, isFalse);
    });

    test('Startzeit und Wartezeit auf Deutsch', () {
      final now = DateTime(2026, 12, 15, 16, 5);
      expect(SquadEvent.startLabel(DateTime(2026, 12, 15, 18, 30), now: now), 'Heute, 18:30');
      expect(SquadEvent.startLabel(DateTime(2026, 12, 16, 9, 0), now: now), 'Morgen, 9:00');
      expect(SquadEvent.startLabel(DateTime(2026, 12, 19, 9, 5), now: now), 'Sa., 19.12., 9:05');
      expect(SquadEvent.startLabel(DateTime(2027, 1, 3, 7, 0), now: now), 'So., 3.1., 7:00');

      expect(SquadEvent.waitLabel(3 * 3600, now: now), 'Start heute um 19:05');
      expect(SquadEvent.waitLabel(4 * 24 * 3600, now: now), 'Start Sa., 19.12. um 16:05');
      expect(SquadEvent.waitLabel(3600, now: now), 'Start heute um 17:05');
      expect(SquadEvent.waitLabel(3599, now: now), 'Start in 59:59');
      expect(SquadEvent.waitLabel(754, now: now), 'Start in 12:34');
      expect(SquadEvent.waitLabel(42, now: now), 'Start in 42 s');
      expect(SquadEvent.waitLabel(0, now: now), isNull);
    });

    test('Erinnerung zehn Minuten vorher, Grenzen der Startzeit', () {
      final now = DateTime(2026, 12, 15, 16);
      expect(SquadEvent.reminderAt(DateTime(2026, 12, 15, 17), now: now), DateTime(2026, 12, 15, 16, 50));
      expect(SquadEvent.reminderAt(DateTime(2026, 12, 15, 16, 8), now: now), isNull);
      expect(SquadEvent.isValidStart(now.add(const Duration(minutes: 5)), now: now), isTrue);
      expect(SquadEvent.isValidStart(now.add(const Duration(minutes: 4)), now: now), isFalse);
      expect(SquadEvent.isValidStart(now.add(const Duration(days: 14)), now: now), isTrue);
      expect(SquadEvent.isValidStart(now.add(const Duration(days: 14, minutes: 1)), now: now), isFalse);
    });
  });

  group('SquadGap', () {
    test('Abstand in Metern und Sekunden, Reihenfolge', () {
      const ben = SquadRiderState(meters: 1000, watts: 200, speedKmh: 36, elapsed: 100);
      // Du bist 100 m vorn: Ben braucht bei 36 km/h 10 s.
      expect(SquadGap.between(myMeters: 1100, mySpeedKmh: 30, other: ben), (meters: 100.0, seconds: 10));
      // Du bist 100 m hinten: bei deinen 30 km/h 12 s.
      expect(SquadGap.between(myMeters: 900, mySpeedKmh: 30, other: ben), (meters: -100.0, seconds: -12));
      // Im Stand keine Zeit.
      expect(SquadGap.between(myMeters: 900, mySpeedKmh: 0, other: ben).seconds, isNull);

      const done = SquadRiderState(meters: 2000, watts: 0, speedKmh: 0, elapsed: 300, finished: true);
      const faster = SquadRiderState(meters: 2000, watts: 0, speedKmh: 0, elapsed: 280, finished: true);
      final ranked = SquadGap.ranked<SquadRiderState?>([ben, null, done, faster], (state) => state);
      expect(ranked, [faster, done, ben, null]);
      expect(SquadGap.meters(85.4), '85 m');
      expect(SquadGap.meters(-1250), '1,3 km');
      expect(SquadGap.meters(2000), '2 km');
      expect(SquadGap.clock(-75), '1:15');
    });
  });
}
