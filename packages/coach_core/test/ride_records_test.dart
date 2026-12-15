import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

/// Strecke nach Norden je 0,001° (≈ 111,2 m): 8 Abschnitte flach, 9 mit 5 % bergauf, 8 flach (≈ 2,8 km).
IndoorRoute hill() {
  final points = <GeoPoint>[];
  var height = 100.0;
  for (var i = 0; i < 26; i++) {
    points.add(GeoPoint(50 + i * 0.001, 8.5, elevation: height));
    if (i >= 8 && i < 17) height += 5.56;
  }
  return IndoorRoute.fromPoints(points, title: 'Hügel');
}

/// Messwerte: je Sekunde [speeds] m/s (der letzte Wert gilt bis [seconds]), Leistung [watts].
List<RideSample> ride(int seconds, double Function(double meters) speed, {int watts = 200}) {
  final samples = <RideSample>[];
  var meters = 0.0;
  for (var second = 0; second < seconds; second++) {
    meters += speed(meters);
    samples.add(RideSample(power: watts, distance: meters));
  }
  return samples;
}

const _open = (meters: null, seconds: null);

void main() {
  group('Bestzeiten und Ghost (RideRecords)', () {
    test('Ergebnis: Fahrzeit, Strecke, Watt, Spur alle 100 m; Schlüssel je Strecke und Ziel', () {
      final route = hill();
      final result = RideRecords.result(
        route: route,
        limit: _open,
        samples: ride(100, (_) => 10),
        date: DateTime(2026, 12, 13),
        workout: 'Sweet Spot',
      );
      expect(result.seconds, 100);
      expect(result.meters, 1000);
      expect(result.speedKmh, 36);
      expect(result.averageWatts, 200);
      expect(result.track, [10, 20, 30, 40, 50, 60, 70, 80, 90, 100]);
      expect(result.byTime, isFalse);
      expect(result.title, 'Hügel');

      expect(result.key, RideRecords.keyOf(route, _open));
      expect(RideRecords.keyOf(route, (meters: 2000, seconds: null)), isNot(result.key));
      expect(RideRecords.keyOf(route, (meters: null, seconds: 1800)), isNot(result.key));
      expect(RideRecords.keyOf(route.withTitle('Anders'), _open), result.key, reason: 'nur die Punkte zählen');

      final json = RideResult.fromJson(result.toJson())!;
      expect(json.track, result.track);
      expect(json.workout, 'Sweet Spot');
      expect(json.averageWatts, 200);
      expect(RideResult.fromJson({'key': 'x'}), isNull);
    });

    test('Ghost: wo er nach Sekunden ist, wann er bei Metern war, Abstand vor oder zurück', () {
      final route = hill();
      // Erst 10 m/s, ab 500 m 5 m/s: 50 s + 100 s für 1 km.
      final ghost = RideRecords.result(
        route: route,
        limit: _open,
        samples: ride(150, (meters) => meters < 500 ? 10 : 5),
        date: DateTime(2026, 12, 1),
      );
      expect(ghost.seconds, 150);
      expect(ghost.metersAt(25), closeTo(250, 0.01));
      expect(ghost.metersAt(70), closeTo(600, 0.01));
      expect(ghost.metersAt(500), ghost.meters);
      expect(ghost.secondsAt(250), closeTo(25, 0.01));
      expect(ghost.secondsAt(600), closeTo(70, 0.01));
      expect(ghost.secondsAt(1200), isNull);

      // Nach 60 s bei 650 m: Der Ghost war dort nach 80 s → 20 s voraus.
      final gap = RideRecords.ghostGap(ghost, elapsed: 60, meters: 650)!;
      expect(gap.seconds, closeTo(20, 0.01));
      expect(gap.meters, isNull);
      expect(RideRecords.ghostGap(null, elapsed: 60, meters: 650), isNull);

      // Ziel nach Zeit: Abstand in Metern.
      final timed = RideRecords.result(
        route: route,
        limit: (meters: null, seconds: 150),
        samples: ride(150, (meters) => meters < 500 ? 10 : 5),
        date: DateTime(2026, 12, 1),
      );
      expect(timed.byTime, isTrue);
      final behind = RideRecords.ghostGap(timed, elapsed: 70, meters: 550)!;
      expect(behind.meters, closeTo(-50, 0.01));
      expect(behind.seconds, isNull);
    });

    test('Bestwerte: erste Fahrt, schneller, langsamer, mehr Watt, abgebrochen, nach Zeit weiter', () {
      final route = hill();
      RideResult result(int seconds, {int watts = 200, RideLimit limit = _open}) => RideRecords.result(
        route: route,
        limit: limit,
        samples: ride(seconds, (_) => 1000 / seconds, watts: watts),
        date: DateTime(2026, 12, 13),
      );

      var records = const RideRecords();
      var update = records.add(result(100));
      expect(update.news, ['Erste Fahrt auf dieser Strecke – ab jetzt fährt dein Ghost mit.']);
      records = update.records;

      update = records.add(result(90, watts: 230));
      expect(update.news, ['Neue Bestzeit: 1:30 (0:10 schneller)', 'Meiste Leistung: 230 W im Mittel (+30 W)']);
      records = update.records;
      expect(records.best.values.single.seconds, 90);
      expect(records.best.values.single.track, isNotEmpty);
      expect(records.strongest.values.single.track, isEmpty, reason: 'ohne Spur gespeichert');

      update = records.add(result(95));
      expect(update.news, isEmpty);
      expect(update.records.best.values.single.seconds, 90);

      update = records.add(result(60), completed: false);
      expect(update.news, isEmpty, reason: 'abgebrochen zählt nicht');

      // Nach Zeit: weiter ist besser.
      const hour = (meters: null, seconds: 100);
      RideResult timed(double metersPerSecond) => RideRecords.result(
        route: route,
        limit: hour,
        samples: ride(100, (_) => metersPerSecond),
        date: DateTime(2026, 12, 13),
      );
      records = records.add(timed(10)).records;
      update = records.add(timed(12));
      expect(update.news.first, 'Neuer Bestwert: 1,2 km (0,2 km weiter)');
      expect(update.records.best[RideRecords.keyOf(route, hour)]!.meters, 1200);

      final json = RideRecords.fromJson(update.records.toJson());
      expect(json.best.keys, update.records.best.keys);
      expect(json.strongest.keys, update.records.strongest.keys);
      expect(RideRecords.fromJson('kaputt').isEmpty, isTrue);
    });

    test('Anstiege: Zeit und Watt, schnellste Runde, gleicher Schlüssel in Teilstrecken', () {
      final route = hill();
      final climbs = RouteClimbs.find(route);
      expect(climbs, hasLength(1));
      final climb = climbs.single;
      // 10 m/s flach, 4 m/s am Anstieg.
      double speed(double meters) => meters >= climb.start && meters < climb.end ? 4 : 10;
      final samples = ride(600, speed);
      final results = RideRecords.climbResults(
        route: route,
        climbs: climbs,
        samples: samples,
        date: DateTime(2026, 12, 13),
      );
      expect(results, hasLength(1));
      expect(results.single.seconds, closeTo(climb.length / 4, 1.5));
      expect(results.single.averageWatts, 200);
      expect(results.single.label, matches(RegExp(r'^\d+(,\d)? km mit \d+(,\d)? %$')));

      // Weiterfahren nach dem Ziel: schon gewertete Anstiege (oben vor dem Ziel) zählen nicht noch einmal.
      expect(
        RideRecords.climbResults(
          route: route,
          climbs: climbs,
          samples: samples,
          date: DateTime(2026),
          after: climb.end,
        ),
        isEmpty,
      );
      expect(
        RideRecords.climbResults(
          route: route,
          climbs: climbs,
          samples: samples,
          date: DateTime(2026),
          after: climb.end - 1,
        ),
        hasLength(1),
      );

      // Nicht bis oben gefahren: kein Ergebnis.
      expect(
        RideRecords.climbResults(route: route, climbs: climbs, samples: ride(120, speed), date: DateTime(2026)),
        isEmpty,
      );

      // Gleicher Anstieg in einem Teilstück: gleicher Schlüssel.
      final part = route.part(400, route.length)!;
      final partClimb = RouteClimbs.find(part).single;
      expect(RideRecords.climbKey(part, partClimb), RideRecords.climbKey(route, climb));

      // Neuer Bestwert am Anstieg.
      final slow = results.single;
      var records = const RideRecords()
          .add(
            null,
            climbs: [
              ClimbRecord(
                key: slow.key,
                length: slow.length,
                grade: slow.grade,
                seconds: 400,
                date: DateTime(2026, 11, 1),
              ),
            ],
          )
          .records;
      final update = records.add(null, climbs: results);
      expect(update.news.single, startsWith('Anstieg ${results.single.label}: '));
      expect(update.news.single, endsWith('schneller)'));
      records = update.records;
      expect(RideRecords.fromJson(records.toJson()).climbs.values.single.seconds, results.single.seconds);
    });

    test('Uhrzeit: Minuten und Stunden', () {
      expect(RideRecords.clock(65), '1:05');
      expect(RideRecords.clock(3733), '1:02:13');
      expect(RideRecords.clock(-30), '0:30');
    });
  });
}
