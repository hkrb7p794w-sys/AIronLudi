import 'dart:math' as math;

import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

/// GPX mit Punkten nach Norden (je 0,001° ≈ 111,2 m).
String gpx(
  List<double?> elevations, {
  String? name,
  double startLat = 50,
  bool loop = false,
  String tag = 'trk',
  double step = 0.001,
}) {
  final buffer = StringBuffer('<?xml version="1.0"?>\n<gpx version="1.1" creator="test">');
  if (name != null) buffer.write('<metadata><name>$name</name></metadata>');
  final point = tag == 'trk' ? 'trkpt' : 'rtept';
  buffer.write(tag == 'trk' ? '<trk><name>Track</name><trkseg>' : '<rte><name>Route</name>');
  for (var i = 0; i < elevations.length; i++) {
    // Runde: hin und zurück auf einer Linie, Ende = Start.
    final index = loop && i > elevations.length ~/ 2 ? elevations.length - 1 - i : i;
    final lat = startLat + index * step;
    final ele = elevations[i];
    buffer.write(
      '<$point lat="$lat" lon="8.5">${ele == null ? '' : '<ele>$ele</ele>'}<time>2026-01-01T00:00:0${i % 10}Z</time></$point>',
    );
  }
  buffer.write(tag == 'trk' ? '</trkseg></trk></gpx>' : '</rte></gpx>');
  return buffer.toString();
}

List<double> rampElevations(int count, double gradient, {double start = 100, double spacing = 10}) => [
  for (var i = 0; i < count; i++) start + i * spacing * gradient,
];

List<double> distances(int count, {double spacing = 10}) => [for (var i = 0; i < count; i++) i * spacing];

double gainOf(List<double> elevations) {
  var gain = 0.0;
  for (var i = 1; i < elevations.length; i++) {
    gain += math.max(0, elevations[i] - elevations[i - 1]);
  }
  return gain;
}

void main() {
  group('GpxReader', () {
    test('liest Track, Name aus metadata und Höhen', () {
      final track = GpxReader.parse(gpx([100, 101, 102], name: 'Roth &amp; Umgebung'));
      expect(track.name, 'Roth & Umgebung');
      expect(track.points, hasLength(3));
      expect(track.points.first.latitude, 50);
      expect(track.points.first.longitude, 8.5);
      expect(track.points.last.elevation, 102);
      expect(track.hasElevation, isTrue);
    });

    test('ohne metadata gilt der Name des Tracks; Erweiterungen stören nicht', () {
      const text =
          '<gpx><trk><name><![CDATA[Runde <1>]]></name><desc>Flach</desc><trkseg>'
          '<trkpt lat="50" lon="8"><ele>5</ele><extensions><gpxtpx:hr>120</gpxtpx:hr></extensions></trkpt>'
          "<trkpt lat='50.001' lon='8'/>"
          '</trkseg></trk></gpx>';
      final track = GpxReader.parse(text);
      expect(track.name, 'Runde <1>');
      expect(track.description, 'Flach');
      expect(track.points, hasLength(2));
      expect(track.points.last.elevation, isNull);
    });

    test('mehrere Segmente werden aneinandergehängt, <trk passt nicht auf <trkseg', () {
      const text =
          '<gpx><trk><trkseg><trkpt lat="50" lon="8"></trkpt></trkseg>'
          '<trkseg><trkpt lat="50.001" lon="8"></trkpt><trkpt lat="50.002" lon="8"></trkpt></trkseg></trk></gpx>';
      expect(GpxReader.parse(text).points, hasLength(3));
    });

    test('liest Routen (rte), wenn es keinen Track gibt', () {
      final track = GpxReader.parse(gpx([10, 20, 30], tag: 'rte'));
      expect(track.points, hasLength(3));
      expect(track.name, 'Route');
    });

    test('überspringt Punkte ohne gültige Koordinaten', () {
      const text =
          '<gpx><trk><trkseg><trkpt lat="x" lon="8"/><trkpt lat="50" lon="8"/><trkpt lat="95" lon="8"/>'
          '<trkpt lat="50.001" lon="8"/></trkseg></trk></gpx>';
      expect(GpxReader.parse(text).points, hasLength(2));
    });

    test('keine GPX-Datei oder ohne Strecke: Fehler', () {
      expect(() => GpxReader.parse('<kml></kml>'), throwsA(isA<GpxFormatException>()));
      expect(() => GpxReader.parse('<gpx><wpt lat="50" lon="8"/></gpx>'), throwsA(isA<GpxFormatException>()));
      expect(
        () => GpxReader.parse('<gpx><trk><trkseg><trkpt lat="50" lon="8"/></trkseg></trk></gpx>'),
        throwsA(isA<GpxFormatException>()),
      );
    });
  });

  group('IndoorRoute', () {
    test('Abstände, Steigung und Höhenmeter', () {
      final route = IndoorRoute.fromGpx(gpx([100, 111.1195, 122.239, 111.1195]), fallbackTitle: 'Datei');
      expect(route.title, 'Track');
      expect(route.points, hasLength(4));
      expect(route.length, closeTo(333.59, 0.01));
      expect(route.points[0].slope, closeTo(10, 0.01));
      expect(route.points[2].slope, closeTo(-10, 0.01));
      // Letzter Punkt: wie der Abschnitt davor.
      expect(route.points[3].slope, closeTo(-10, 0.01));
      expect(route.elevationGain, closeTo(22.239, 1e-6));
      expect(route.isLoop, isFalse);
      expect(route.hasElevation, isTrue);
      expect(route.steepest, closeTo(10, 0.01));
    });

    test('Punkte unter 1 m Abstand fallen weg', () {
      final route = IndoorRoute.fromPoints(const [
        GeoPoint(50, 8, elevation: 1),
        GeoPoint(50.000001, 8, elevation: 1),
        GeoPoint(50.001, 8, elevation: 2),
      ], title: 'T');
      expect(route.points, hasLength(2));
    });

    test('fehlende Höhen übernehmen die vorige, ohne Höhen ist die Strecke flach', () {
      final mixed = IndoorRoute.fromGpx(gpx([null, 100, null, 104]), fallbackTitle: 'T');
      expect([for (final point in mixed.points) point.elevation], [100, 100, 100, 104]);
      final flat = IndoorRoute.fromGpx(gpx([null, null, null]), fallbackTitle: 'T');
      expect(flat.hasElevation, isFalse);
      expect(flat.elevationGain, 0);
      expect(flat.withSmoothing(3).smoothing, 0);
    });

    test('zu kurz: Fehler', () {
      expect(
        () => IndoorRoute.fromPoints(const [GeoPoint(50, 8), GeoPoint(50, 8)], title: 'T'),
        throwsA(isA<GpxFormatException>()),
      );
    });

    test('Runde: Start und Ziel ≤ 50 m, Höhe wird geschlossen', () {
      // Hin und zurück; am Ende 3 m höher als am Start (Messfehler).
      final elevations = <double?>[100, 101, 102, 103, 104, 103, 102, 101, 103];
      final route = IndoorRoute.fromGpx(gpx(elevations, loop: true), fallbackTitle: 'T');
      expect(route.isLoop, isTrue);
      expect(route.points.last.elevation, closeTo(route.points.first.elevation, 1e-9));
      expect(route.points.first.elevation, 100);
    });

    test('Position: Zwischenwerte, Ziel und Runden', () {
      final line = IndoorRoute.fromGpx(gpx([100, 110, 120]), fallbackTitle: 'T');
      final middle = line.at(line.length / 4);
      expect(middle.elevation, closeTo(105, 1e-6));
      expect(middle.latitude, closeTo(50.0005, 1e-9));
      expect(middle.finished, isFalse);
      final end = line.at(line.length + 100);
      expect(end.finished, isTrue);
      expect(end.lapDistance, line.length);
      expect(line.at(-5).lapDistance, 0);

      final loop = IndoorRoute.fromGpx(
        gpx([100, 101, 102, 103, 104, 103, 102, 101, 100], loop: true),
        fallbackTitle: 'T',
      );
      final second = loop.at(loop.length * 1.5);
      expect(second.lap, 2);
      expect(second.finished, isFalse);
      expect(second.lapDistance, closeTo(loop.length / 2, 1e-6));
      // Eine Runde plus der ganze Anstieg der ersten Hälfte der zweiten Runde.
      expect(second.gain, closeTo(loop.elevationGain * 2, 1e-6));
    });

    test('Steigung für AIronQuads auf ±25 % begrenzt', () {
      final steep = IndoorRoute.fromGpx(gpx([100, 140, 180]), fallbackTitle: 'T');
      expect(steep.at(5).slope, IndoorRoute.maxSlope);
      expect(steep.isLoop, isFalse);
      // Kurze Strecke mit nahen Enden ist keine Runde.
      expect(IndoorRoute.fromGpx(gpx([1, 2, 3], step: 0.0001), fallbackTitle: 'T').isLoop, isFalse);
    });

    test('Höhenprofil ausgedünnt, letzter Punkt dabei', () {
      final route = IndoorRoute.fromGpx(gpx(rampElevations(1001, 0.01)), fallbackTitle: 'T');
      final profile = route.profile(maxPoints: 100);
      expect(profile.length, lessThanOrEqualTo(101));
      expect(profile.first.distance, 0);
      expect(profile.last.distance, route.length);
    });

    test('Kennung hängt nur an den Koordinaten', () {
      final a = IndoorRoute.fromGpx(gpx([100, 101, 102], name: 'A'), fallbackTitle: 'T');
      final b = IndoorRoute.fromGpx(gpx([100, 105, 102], name: 'B'), fallbackTitle: 'T', smoothing: 3);
      final c = IndoorRoute.fromGpx(gpx([100, 101, 102], startLat: 51), fallbackTitle: 'T');
      expect(a.hash, b.hash);
      expect(a.hash, isNot(c.hash));
      expect(a.hash, hasLength(16));
    });

    test('Glättung ändert nur die Höhen und lässt sich umstellen', () {
      final noisy = [for (var i = 0; i < 100; i++) 100 + i * 0.3 + (i.isEven ? 2.0 : -2.0)];
      final raw = IndoorRoute.fromGpx(gpx(noisy, step: 0.0001), fallbackTitle: 'T');
      final smoothed = raw.withSmoothing(3);
      expect(smoothed.smoothing, 3);
      expect(smoothed.points, hasLength(raw.points.length));
      expect(smoothed.length, raw.length);
      expect(smoothed.elevationGain, lessThan(raw.elevationGain));
      expect(smoothed.withSmoothing(0).elevationGain, closeTo(raw.elevationGain, 1e-9));
    });
  });

  // Fälle aus Incyclist `smoothing.unit.test.ts` (Abstand 10 m).
  group('RouteSmoothing', () {
    test('Tabelle der Stufen', () {
      expect(RouteSmoothing.profile(1).windowLength, 30);
      expect(RouteSmoothing.profile(2).spikeThreshold, 4);
      expect(RouteSmoothing.profile(3).passes, 2);
      expect(RouteSmoothing.profile(4).windowLength, 250);
      expect(RouteSmoothing.profile(5).spikeThreshold, 2);
      expect(RouteSmoothing.profile(9).windowLength, 500);
      expect(RouteSmoothing.profile(0).windowLength, 0);
      expect(RouteSmoothing.profile(-3).spikeThreshold, double.infinity);
    });

    test('Stufe 0 ändert nichts', () {
      final elevations = <double>[100, 130, 101, 102, 103, 104, 130, 106];
      expect(RouteSmoothing.smooth(distances(8), elevations, RouteSmoothing.profile(0)), elevations);
    });

    test('gleichmäßige Steigung bleibt auf jeder Stufe unverändert', () {
      final up = rampElevations(60, 0.05);
      final smoothed = RouteSmoothing.smooth(distances(60), up, RouteSmoothing.profile(3));
      for (var i = 0; i < 60; i++) {
        expect(smoothed[i], closeTo(up[i], 1e-6));
      }
      final down = rampElevations(80, -0.03, start: 500);
      for (var level = 1; level <= RouteSmoothing.maxLevel; level++) {
        final result = RouteSmoothing.smooth(distances(80), down, RouteSmoothing.profile(level));
        for (var i = 0; i < 80; i++) {
          expect(result[i], closeTo(down[i], 1e-5));
        }
      }
    });

    test('entfernt einen einzelnen Ausreißer', () {
      final elevations = List<double>.filled(40, 100)..[20] = 130;
      final smoothed = RouteSmoothing.smooth(distances(40), elevations, RouteSmoothing.profile(1));
      for (final value in smoothed) {
        expect((value - 100).abs(), lessThan(1));
      }
    });

    test('ein Durchgang lässt beide Enden, zwei Durchgänge nur den Anfang', () {
      final elevations = <double>[100, 108, 96, 121, 104, 99, 130, 102, 111, 95, 118, 103];
      final single = RouteSmoothing.smooth(distances(12), elevations, RouteSmoothing.profile(2));
      expect(single.first, elevations.first);
      expect(single.last, elevations.last);
      final twice = RouteSmoothing.smooth(distances(12), elevations, RouteSmoothing.profile(5));
      expect(twice.first, elevations.first);
      expect(twice.last, isNot(elevations.last));
    });

    test('kurze und flache Eingaben', () {
      expect(RouteSmoothing.smooth(const [], const [], RouteSmoothing.profile(3)), isEmpty);
      expect(RouteSmoothing.smooth(const [0], const [100], RouteSmoothing.profile(3)), [100]);
      expect(RouteSmoothing.smooth(const [0, 10], const [100, 140], RouteSmoothing.profile(3)), [100, 140]);
      for (final value in RouteSmoothing.smooth(distances(20), List.filled(20, 75), RouteSmoothing.profile(5))) {
        expect(value, closeTo(75, 1e-9));
      }
    });

    test('ungültige Werte: unverändert', () {
      final elevations = <double>[100, 110, 105, double.nan, 108, 112, 104, 115];
      final result = RouteSmoothing.smooth(distances(8), elevations, RouteSmoothing.profile(3));
      expect(result[0], 100);
      expect(result[3].isNaN, isTrue);
    });

    test('gleicher Abstand zweier Punkte', () {
      final d = distances(8)..[3] = 20;
      final result = RouteSmoothing.smooth(d, [100, 120, 100, 130, 100, 110, 100, 105], RouteSmoothing.profile(2));
      expect(result.every((value) => value.isFinite), isTrue);
      expect(result, hasLength(8));
    });

    test('verringert die Höhenmeter einer unruhigen Strecke', () {
      final noisy = [for (var i = 0; i < 100; i++) 100 + i * 0.3 + (i.isEven ? 2.0 : -2.0)];
      final smoothed = gainOf(RouteSmoothing.smooth(distances(100), noisy, RouteSmoothing.profile(3)));
      expect(smoothed, lessThan(gainOf(noisy)));
      expect(smoothed, greaterThan(0));
    });

    test('zweiter Durchgang liest hinter der Kuppe weiter bergab', () {
      final tent = [for (var i = 0; i < 41; i++) 100.0 - (i - 20).abs()];
      const one = SmoothingProfile(windowLength: 120, passes: 1, spikeThreshold: 5);
      const two = SmoothingProfile(windowLength: 120, passes: 2, spikeThreshold: 5);
      final onePass = RouteSmoothing.smooth(distances(41), tent, one);
      final twoPasses = RouteSmoothing.smooth(distances(41), tent, two);
      expect(twoPasses[28], lessThan(onePass[28]));
    });

    test('Runde: der Rand sieht die Fortsetzung der Runde', () {
      final elevations = <double>[...List<double>.filled(50, 100), 102, 106, 112, 108, 104, 101, 100, 100, 100, 100];
      final loop = RouteSmoothing.smooth(distances(60), elevations, RouteSmoothing.profile(5), isLoop: true);
      final line = RouteSmoothing.smooth(distances(60), elevations, RouteSmoothing.profile(5));
      expect((loop[54] - line[54]).abs(), greaterThan(1e-3));
      expect(loop, hasLength(60));
    });
  });

  group('Anstiege', () {
    // Abschnitte je 10 m: flach, 1 km mit 6 %, flach, 500 m mit 2 % (zu flach), Abfahrt, 400 m mit 8 %.
    List<double> course() {
      final heights = <double>[100];
      void stretch(int steps, double grade) {
        for (var i = 0; i < steps; i++) {
          heights.add(heights.last + 10 * grade);
        }
      }

      stretch(50, 0);
      stretch(100, 0.06);
      stretch(30, 0);
      stretch(50, 0.02);
      stretch(80, -0.05);
      stretch(40, 0.08);
      stretch(20, 0);
      return heights;
    }

    IndoorRoute route(List<double> heights) => IndoorRoute.fromPoints([
      for (final (i, height) in heights.indexed) GeoPoint(50 + i * 10 / 111195, 8, elevation: height),
    ], title: 'Berg');

    test('findet Anstiege mit Länge, Höhenmetern und mittlerer Steigung', () {
      final climbs = RouteClimbs.find(route(course()));
      expect(climbs, hasLength(2));
      expect(climbs.first.start, closeTo(500, 15));
      expect(climbs.first.length, closeTo(1000, 30));
      expect(climbs.first.gain, closeTo(60, 1));
      expect(climbs.first.averageGrade, closeTo(6, 0.2));
      expect(climbs.last.gain, closeTo(32, 1));
      expect(climbs.last.averageGrade, closeTo(8, 0.3));
    });

    test('kleine Wellen und kurze Senken', () {
      // Zwei Hälften mit 5 % und 8 m Senke dazwischen: ein Anstieg.
      final heights = <double>[100];
      for (var i = 0; i < 40; i++) {
        heights.add(heights.last + 0.5);
      }
      for (var i = 0; i < 4; i++) {
        heights.add(heights.last - 2);
      }
      for (var i = 0; i < 40; i++) {
        heights.add(heights.last + 0.5);
      }
      expect(RouteClimbs.find(route(heights)), hasLength(1));
      expect(RouteClimbs.find(route(List.filled(60, 100))), isEmpty);
    });

    test('nächster Anstieg: davor, mittendrin, danach, auf Rundkursen in der nächsten Runde', () {
      final climbs = RouteClimbs.find(route(course()));
      final first = climbs.first;
      final before = RouteClimbs.ahead(climbs, 100)!;
      expect(before.inside, isFalse);
      expect(before.ahead, closeTo(first.start - 100, 0.01));
      final inside = RouteClimbs.ahead(climbs, first.start + 200)!;
      expect(inside.inside, isTrue);
      expect(inside.ahead, closeTo(first.length - 200, 0.01));
      expect(RouteClimbs.ahead(climbs, 3600), isNull);
      final loop = RouteClimbs.ahead(climbs, 3600, isLoop: true, lapLength: 3700)!;
      expect(loop.climb, first);
      expect(loop.ahead, closeTo(100 + first.start, 0.01));
      expect(RouteClimbs.ahead(const [], 0, isLoop: true, lapLength: 1000), isNull);
    });

    test('Teilstück: von km bis km, mit Titel; zu kurz oder außerhalb → null', () {
      final full = route(course());
      final part = full.part(450, 1600)!;
      expect(part.length, closeTo(1150, 25));
      expect(part.title, 'Berg (km 0,5–1,6)');
      expect(RouteClimbs.find(part), hasLength(1));
      expect(part.points.first.elevation, closeTo(full.at(450).elevation, 1));
      expect(full.part(100, 300), isNull);
      expect(full.part(full.length - 100, full.length + 500), isNull);
      expect(full.part(-50, 800)!.length, closeTo(800, 15));
    });
  });

  group('RaceCourses', () {
    test('jede Strecke hat eine Quelle, Ort und Region, Kennungen eindeutig', () {
      final ids = {for (final course in RaceCourses.all) course.id};
      expect(ids, hasLength(RaceCourses.all.length));
      for (final course in RaceCourses.all) {
        expect(course.id, matches(RegExp(r'^[a-z0-9-]+$')), reason: course.id);
        expect(course.source.scheme, 'https', reason: course.id);
        expect(course.place, isNotEmpty, reason: course.id);
        expect(RaceRegion.of(course.country), isNotNull, reason: '${course.id}: ${course.country}');
        expect(course.name, startsWith(course.series.label), reason: course.id);
      }
      expect(RaceCourses.featured.every((id) => RaceCourses.byId(id) != null), isTrue);
    });

    test('alle Ironman, Ironman 70.3 und Challenge mit Lang- und Mitteldistanz', () {
      int count(RaceFilter filter) => RaceCourses.all.where(filter.matches).length;
      expect(count(RaceFilter.ironman), greaterThanOrEqualTo(40));
      expect(count(RaceFilter.ironman703), greaterThanOrEqualTo(100));
      expect(count(RaceFilter.challenge), greaterThanOrEqualTo(30));
      expect(count(RaceFilter.all), RaceCourses.all.length);
      final challenge = RaceCourses.all.where(RaceFilter.challenge.matches);
      expect(challenge.where((course) => course.distance == RaceDistance.full).map((course) => course.place), {
        'Roth',
        'Almere',
        'Eilat',
        'Sir Bani Yas',
        'Taitung',
      });
      expect(RaceCourses.byId('challenge-walchsee-hundred')!.distanceClass, '100er-Distanz');
      expect(RaceCourses.byId('ironman-703-kraichgau')!.location, 'Bad Schönborn, Deutschland');
      expect(RaceCourses.byId('ironman-703-kraichgau')!.region, RaceRegion.europe);
      expect(RaceCourses.byId('ironman-kona')!.region, RaceRegion.northAmerica);
      expect(RaceCourses.byId('ironman-703-bahrain')!.region, RaceRegion.africaMiddleEast);
    });

    test('Radrennen (22.12.2026): Mallorca 312 und 21 Etappen der Tour de France 2027, alle mit direktem Download', () {
      final tour = RaceCourses.search('', filter: RaceFilter.tourDeFrance);
      expect([for (final course in tour) course.stage], [for (var stage = 1; stage <= 21; stage++) stage]);
      expect({for (final course in tour) course.download}, hasLength(21));
      expect(tour.first.download, endsWith('/2027/stage-1.gpx'));
      expect(tour[8].download, endsWith('/2027/stage-9-route.gpx'));
      expect(tour[8].title, 'Tour de France 2027, Etappe 9 (Villars-les-Dombes – Grand Colombier)');
      expect(tour[8].distanceClass, '162 km, Berge');
      final mallorca = RaceCourses.search('', filter: RaceFilter.granFondo).single;
      expect(mallorca.id, 'mallorca-312');
      expect(mallorca.title, 'Mallorca 312 (Radmarathon)');
      expect(Uri.parse(mallorca.download!).host, 'mallorca312.com');
      expect([for (final course in RaceCourses.search('portet')) course.stage], [18]);
      for (final course in [mallorca, ...tour]) {
        expect(Uri.parse(course.download!).scheme, 'https');
      }
      for (final course in RaceCourses.all) {
        expect(RaceCourses.groups, contains(course.group), reason: course.id);
      }
      expect(RaceCourses.byId('ironman-frankfurt')!.title, 'Ironman Frankfurt (Langdistanz)');
      expect(RaceCourses.byId('ironman-frankfurt')!.group, 'Europa');
    });

    test('Suche nach Name, Ort oder Land ohne Rücksicht auf Akzente', () {
      List<String> ids(String text, [RaceFilter filter = RaceFilter.all]) => [
        for (final course in RaceCourses.search(text, filter: filter)) course.id,
      ];
      expect(ids('jonkoping'), ['ironman-703-jonkoping']);
      expect(ids('Jönköping'), ['ironman-703-jonkoping']);
      expect(ids('nizza'), ['ironman-france', 'ironman-703-nice']);
      expect(ids('klagenfurt'), ['ironman-austria']);
      expect(ids('70.3 deutschland'), hasLength(4));
      expect(ids('deutschland', RaceFilter.ironman), ['ironman-frankfurt', 'ironman-hamburg']);
      expect(ids('almere'), ['challenge-almere', 'challenge-almere-middle']);
      expect(RaceCourses.byId('ironman-703-kraichgau')!.shortName, 'Kraichgau');
      expect(ids('gibt es nicht'), isEmpty);
      expect(RaceCourses.search(''), hasLength(RaceCourses.all.length));
      // Sortiert nach Name.
      final names = [for (final course in RaceCourses.search('', filter: RaceFilter.ironman703)) course.name];
      expect(names.first, 'Ironman 70.3 Agadir');
    });

    test('Challenge Roth lädt direkt, Almere nennt die Trainingsrunde, ohne Link sucht die App die Radstrecke', () {
      final roth = RaceCourses.byId('challenge-roth')!;
      expect(Uri.parse(roth.download!).host, 'www.challenge-roth.com');
      expect(roth.onRideWithGps, isFalse);
      final almere = RaceCourses.byId('challenge-almere')!;
      expect(almere.trainingLap, isNotNull);
      expect(almere.source.host, 'afstandmeten.nl');
      final japan = RaceCourses.byId('ironman-japan')!;
      expect(japan.page, isNull);
      expect(japan.source.host, 'www.google.com');
      expect(japan.source.queryParameters['q'], 'IRONMAN Japan South Hokkaido Bike Course GPX');
      expect(japan.onRideWithGps, isFalse);
      expect(RaceCourses.byId('ironman-frankfurt')!.query, 'IRONMAN Frankfurt Bike Course GPX');
      expect(RaceCourses.byId('ironman-703-kraichgau')!.query, 'IRONMAN 70.3 Kraichgau Bad Schönborn Bike Course GPX');
      expect(RaceCourses.byId('ironman-kona')!.query, 'IRONMAN World Championship Kona Bike Course GPX');
      expect(RaceCourses.byId('challenge-israman')!.query, 'Challenge Israman Eilat Bike Course GPX');
      expect(RaceCourses.webSearch('Rennen X Radstrecke').queryParameters['q'], 'Rennen X Radstrecke');
      expect(RaceCourses.byId('gibt-es-nicht'), isNull);
    });

    test('Strecken bei Ride with GPS: nur Rennen aus dem Katalog, Seite der Strecke, Veranstalter haben Vorrang', () {
      final ids = {for (final course in RaceCourses.all) course.id};
      expect(RaceCourseLinks.rideWithGps.keys.toSet().difference(ids), isEmpty);
      expect(RaceCourseLinks.rideWithGps.values.toSet(), hasLength(RaceCourseLinks.rideWithGps.length));
      expect(RaceCourseLinks.rideWithGps.values.every((route) => route > 0), isTrue);
      final linked = RaceCourses.all.where((course) => course.onRideWithGps).toList();
      expect(linked, hasLength(RaceCourseLinks.rideWithGps.length));
      expect(linked.length, greaterThanOrEqualTo(150));
      for (final course in linked) {
        expect(course.source.path, '/routes/${RaceCourseLinks.rideWithGps[course.id]}', reason: course.id);
        expect(course.download, isNull, reason: course.id);
      }
      // Deine Rennen: Kona, Frankfurt und Duisburg bei Ride with GPS, Roth und Almere beim Veranstalter.
      final featured = {for (final id in RaceCourses.featured) id: RaceCourses.byId(id)!};
      expect(featured['ironman-kona']!.page, 'https://ridewithgps.com/routes/57455069');
      expect(featured['ironman-frankfurt']!.onRideWithGps, isTrue);
      expect(featured['ironman-703-duisburg']!.onRideWithGps, isTrue);
      expect(featured['challenge-roth']!.source.host, 'www.challenge-roth.com');
      expect(featured['challenge-almere-middle']!.source.host, 'afstandmeten.nl');
      expect(RaceCourseLinks.page('ironman-703-kraichgau'), startsWith('https://ridewithgps.com/routes/'));
      expect(RaceCourseLinks.page('gibt-es-nicht'), isNull);
    });
  });
}
