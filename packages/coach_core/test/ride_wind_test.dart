import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

void main() {
  const setup = RideSetup();

  group('RideWind', () {
    test('Gegenwind in Fahrerhöhe: von vorn voll, von der Seite nichts, von hinten negativ', () {
      // 36 km/h in 10 m Höhe = 10 m/s, in Fahrerhöhe die Hälfte.
      const wind = RideWind(speedKmh: 36, fromDegrees: 270);
      expect(wind.headwind(270), closeTo(5, 1e-9));
      expect(wind.headwind(90), closeTo(-5, 1e-9));
      expect(wind.headwind(0), closeTo(0, 1e-9));
      expect(wind.headwind(225), closeTo(5 * 0.7071, 1e-3));
      expect(RideWind.calm.headwind(123), 0);
    });

    test('Sturm wird begrenzt', () {
      const storm = RideWind(speedKmh: 200, fromDegrees: 0);
      expect(storm.headwind(0), closeTo(RideWind.maxKmh / 3.6 * RideWind.exposure, 1e-9));
    });

    test('Himmelsrichtungen', () {
      expect(RideWind.compassOf(0), 'N');
      expect(RideWind.compassOf(44), 'NO');
      expect(RideWind.compassOf(260), 'W');
      expect(RideWind.compassOf(320), 'NW');
      expect(RideWind.compassOf(340), 'N');
      expect(RideWind.compassOf(359), 'N');
      expect(RideWind.compassOf(-90), 'W');
      expect(RideWind.compassNameOf(225), 'Südwest');
      expect(const RideWind(speedKmh: 19.6, fromDegrees: 270).summary, '20 km/h aus West');
      expect(RideWind.calm.summary, 'Windstill');
    });
  });

  group('Wind aus Vorhersage und Einstellung', () {
    WeatherHour hour(int h, double speed, double from) =>
        WeatherHour(time: DateTime(2026, 12, 13, h), temperature: 5, windSpeed: speed, windFrom: from);

    test('nimmt die nächste Stunde, höchstens 90 Minuten entfernt', () {
      final hours = [hour(13, 10, 180), hour(14, 22, 250), hour(15, 30, 270)];
      expect(
        RideWind.fromForecast(hours, DateTime(2026, 12, 13, 14, 20)),
        const RideWind(speedKmh: 22, fromDegrees: 250),
      );
      expect(RideWind.fromForecast(hours, DateTime(2026, 12, 13, 18)), isNull);
      expect(RideWind.fromForecast(const [], DateTime(2026, 12, 13)), isNull);
    });

    test('Einstellung als JSON, unbekannte Werte fallen auf Standard', () {
      const setting = WindSetting(mode: WindMode.manual, manual: RideWind(speedKmh: 35, fromDegrees: 45));
      expect(WindSetting.fromJson(setting.toJson()), setting);
      expect(WindSetting.fromJson(null), const WindSetting());
      expect(WindSetting.fromJson({'mode': 'sturm', 'kmh': 500, 'from': -90}).mode, WindMode.off);
      expect(WindSetting.fromJson({'mode': 'weather', 'kmh': 500, 'from': -90}).manual.speedKmh, RideWind.maxKmh);
      expect(WindSetting.fromJson({'mode': 'weather', 'kmh': 500, 'from': -90}).manual.fromDegrees, 270);
    });
  });

  group('GradeFeel', () {
    test('verstärkt nur Anstiege, bergab bleibt', () {
      expect(GradeFeel.apply(4, 150), 6);
      expect(GradeFeel.apply(4, 50), 2);
      expect(GradeFeel.apply(4, 100), 4);
      expect(GradeFeel.apply(-4, 150), -4);
      expect(GradeFeel.apply(0, 150), 0);
      expect(GradeFeel.apply(4, 400), 6);
    });
  });

  group('Fahrphysik mit Wind', () {
    test('Gegenwind kostet Leistung, Rückenwind spart', () {
      final calm = CyclingPhysics.power(9, 0, setup);
      final headwind = CyclingPhysics.power(9, 0, setup, headwind: 4);
      final tailwind = CyclingPhysics.power(9, 0, setup, headwind: -4);
      expect(headwind, greaterThan(calm * 1.6));
      expect(tailwind, lessThan(calm * 0.7));
      // Rückenwind schneller als das Tempo: der Wind schiebt (Luftkraft nach vorn).
      expect(
        CyclingPhysics.resistance(3, 0, setup, headwind: -6),
        lessThan(CyclingPhysics.resistance(3, 0, setup) - setup.cw * 9),
      );
    });

    test('bei gleicher Leistung langsamer gegen den Wind', () {
      final calm = CyclingPhysics.steadySpeed(200, 0, setup);
      final windy = CyclingPhysics.steadySpeed(200, 0, setup, headwind: 5);
      expect(windy, lessThan(calm - 2));
      var speed = 0.0;
      for (var i = 0; i < 120; i++) {
        speed = CyclingPhysics.advance(speed: speed, watts: 200, grade: 0, seconds: 1, setup: setup, headwind: 5);
      }
      expect(speed, closeTo(windy, 0.1));
    });

    test('Befehle tragen den Gegenwind (auf 0,5 m/s gerundet)', () {
      expect(
        VirtualShifting.command(
          mode: ShiftingMode.trainer,
          gear: 12,
          gradePercent: 1,
          cadence: 90,
          setup: setup,
          headwind: 3.3,
        ),
        const SetTrainerGear(ratio: 2.40, gradePercent: 1, windSpeed: 3.5),
      );
      expect(
        VirtualShifting.command(
          mode: ShiftingMode.grade,
          gear: 12,
          gradePercent: 2,
          cadence: 90,
          setup: setup,
          headwind: -1.1,
        ),
        const SetSimulation(2, windSpeed: -1),
      );
      final calm = VirtualShifting.command(
        mode: ShiftingMode.simulated,
        gear: 14,
        gradePercent: 0,
        cadence: 90,
        setup: setup,
      );
      final windy = VirtualShifting.command(
        mode: ShiftingMode.simulated,
        gear: 14,
        gradePercent: 0,
        cadence: 90,
        setup: setup,
        headwind: 4,
      );
      expect((windy as SetTargetPower).watts, greaterThan((calm as SetTargetPower).watts + 60));
    });

    test('FTMS bekommt den Wind im Befehl', () {
      final bytes = Ftms.simulation(gradePercent: 2, windSpeed: 3.5);
      expect(bytes.sublist(0, 3), [0x11, 3500 & 0xff, 3500 >> 8]);
    });
  });

  group('Fahrtrichtung auf der Strecke', () {
    test('nach Norden 0°, nach Osten 90°', () {
      final north = IndoorRoute.fromPoints([
        for (var i = 0; i < 5; i++) GeoPoint(50 + i * 0.001, 8.5, elevation: 0),
      ], title: 'Nord');
      expect(north.at(100).heading, closeTo(0, 0.5));
      final east = IndoorRoute.fromPoints([
        for (var i = 0; i < 5; i++) GeoPoint(50, 8.5 + i * 0.001, elevation: 0),
      ], title: 'Ost');
      expect(east.at(100).heading, closeTo(90, 0.5));
    });
  });
}
