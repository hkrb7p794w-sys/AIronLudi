// Tests für Physik und Filter (nur im Testbuild: monkeyc --unit-test, Ausführen im Simulator mit monkeydo … -t).
// Erwartete Werte von Hand nachgerechnet (README.md, „Prüfwerte“).

import Toybox.Lang;
import Toybox.Math;
import Toybox.Test;

(:test)
module PowerTests {
    function near(actual as Float, expected as Float, tolerance as Float) as Boolean {
        var diff = actual - expected;
        return diff <= tolerance && diff >= -tolerance;
    }

    (:test)
    function airDensityAtSeaLevel(logger as Test.Logger) as Boolean {
        return near(PowerModel.airDensity(101325.0, 15.0), 1.225, 0.001)
            && near(PowerModel.pressureAtAltitude(1000.0), 89875.0, 5.0);
    }

    (:test)
    function cyclingFlat(logger as Test.Logger) as Boolean {
        // 30 km/h, 85,5 kg, Crr 0,005, CdA 0,36, ρ 1,225 → ≈ 167 W.
        var power = PowerModel.cyclingPower(30.0 / 3.6, 0.0, 0.0, 85.5, 0.005, 0.36, 1.225, 0.0);
        logger.debug("flach: " + power);
        return near(power, 166.7, 0.5);
    }

    (:test)
    function cyclingClimbAndWind(logger as Test.Logger) as Boolean {
        var climb = PowerModel.cyclingPower(4.0, 0.0, 0.06, 85.5, 0.005, 0.36, 1.225, 0.0);
        var headwind = PowerModel.cyclingPower(30.0 / 3.6, 0.0, 0.0, 85.5, 0.005, 0.36, 1.225, 20.0 / 3.6);
        var descent = PowerModel.cyclingPower(10.0, 0.0, -0.06, 85.5, 0.005, 0.36, 1.225, 0.0);
        return near(climb, 237.7, 0.5) && near(headwind, 399.4, 0.5) && descent < -200;
    }

    (:test)
    function runningFlatAndUphill(logger as Test.Logger) as Boolean {
        // 12 km/h, 70 kg, ECOR 1,04 → ≈ 248 W flach, ≈ 408 W bei 10 %.
        var flat = PowerModel.runningPower(10.0 / 3.0, 0.0, 0.0, 70.0, 1.04, 0.24, 1.225, 0.0);
        var uphill = PowerModel.runningPower(10.0 / 3.0, 0.0, 0.1, 70.0, 1.04, 0.24, 1.225, 0.0);
        return near(flat, 248.1, 0.5) && near(uphill, 407.7, 0.5);
    }

    (:test)
    function minettiCurve(logger as Test.Logger) as Boolean {
        // Bergab sinkt der Aufwand bis etwa −20 % auf die Hälfte, darüber hinaus wird er nie negativ.
        return near(PowerModel.gradeFactor(0.0), 1.0, 0.0001)
            && near(PowerModel.gradeFactor(-0.2), 0.5, 0.01)
            && PowerModel.gradeFactor(-0.6) > 1.0
            && near(PowerModel.gradeFactor(0.1), 1.658, 0.01);
    }

    (:test)
    function heartRatePowerLimits(logger as Test.Logger) as Boolean {
        return near(PowerModel.heartRatePower(165.0, 55.0, 165.0, 200.0), 200.0, 0.01)
            && near(PowerModel.heartRatePower(40.0, 55.0, 165.0, 200.0), 0.0, 0.01)
            && near(PowerModel.heartRatePower(250.0, 55.0, 165.0, 200.0), 300.0, 0.01)
            && near(PowerModel.heartRatePower(150.0, 55.0, 60.0, 200.0), 0.0, 0.01);
    }

    function engine() as PowerEngine {
        var settings = new PowerSettings();
        settings.riderMass = 75.0;
        settings.bikeMass = 9.0;
        settings.gearMass = 1.5;
        settings.crr = 0.005;
        settings.cda = 0.36;
        settings.temperature = 15.0;
        settings.wind = 0.0;
        settings.window = 3;
        settings.showNegative = false;
        settings.preferMeasured = true;
        settings.hrWeight = 0.0;
        settings.calibration = PowerSettings.CALIBRATION_OFF;
        settings.cdaCustom = false;
        var result = new PowerEngine(settings, null);
        result.setRunning(false);
        return result;
    }

    (:test)
    function engineSteadyFlat(logger as Test.Logger) as Boolean {
        var e = engine();
        for (var i = 0; i < 30; i++) {
            e.step(1.0, 30.0 / 3.6, 100.0, 101325.0, null, null, null, 0.0, true);
        }
        logger.debug("konstant: " + e.current + " Ø " + e.average);
        // Ø liegt darüber: Das Anfahren auf 30 km/h kostet Bewegungsenergie (½·m·v² ≈ 3 kJ in 30 s ≈ +100 W).
        return near(e.current, 166.7, 1.0) && e.average > 200 && e.average < 300;
    }

    (:test)
    function engineStopIsZero(logger as Test.Logger) as Boolean {
        var e = engine();
        for (var i = 0; i < 10; i++) {
            e.step(1.0, 8.0, 100.0, 101325.0, null, null, null, 0.0, true);
        }
        for (var i = 0; i < 5; i++) {
            e.step(1.0, 0.0, 100.0, 101325.0, null, null, null, 0.0, true);
        }
        return e.raw == 0.0 && e.current == 0.0;
    }

    (:test)
    function engineDescentClampedAndGrade(logger as Test.Logger) as Boolean {
        // 10 m/s bei −6 %: Höhe sinkt 0,6 m je Sekunde → Steigung ≈ −6 %, Leistung auf 0 begrenzt.
        var e = engine();
        var altitude = 500.0;
        for (var i = 0; i < 40; i++) {
            altitude -= 0.6;
            e.step(1.0, 10.0, altitude, null, null, null, null, 0.0, true);
        }
        logger.debug("Steigung: " + e.grade);
        return near(e.grade, -0.06, 0.005) && e.raw == 0.0;
    }

    (:test)
    function engineGpsSpikeDamped(logger as Test.Logger) as Boolean {
        // Einzelner GPS-Sprung 8 → 14 → 8 m/s: geglättete Anzeige bleibt weit unter der Rohspitze.
        var e = engine();
        for (var i = 0; i < 20; i++) {
            e.step(1.0, 8.0, 100.0, 101325.0, null, null, null, 0.0, true);
        }
        e.step(1.0, 14.0, 100.0, 101325.0, null, null, null, 0.0, true);
        var spike = PowerModel.cyclingPower(14.0, 0.0, 0.0, 85.5, 0.005, 0.36, 1.225, 0.0);
        logger.debug("Sprung: " + e.current + " statt " + spike);
        return e.current < spike * 0.65;
    }

    (:test)
    function engineCoastingWithCadenceSensor(logger as Test.Logger) as Boolean {
        var e = engine();
        for (var i = 0; i < 10; i++) {
            e.step(1.0, 9.0, 100.0, 101325.0, 85, null, null, 0.0, true);
        }
        var pedaling = e.raw;
        e.step(1.0, 9.0, 100.0, 101325.0, 0, null, null, 0.0, true);
        return pedaling > 100 && e.raw == 0.0;
    }

    (:test)
    function engineMeasuredPowerWins(logger as Test.Logger) as Boolean {
        var e = engine();
        e.step(1.0, 9.0, 100.0, 101325.0, null, null, 321, 0.0, true);
        return e.measured && e.raw == 321.0;
    }

    (:test)
    function engineRunning(logger as Test.Logger) as Boolean {
        var e = engine();
        e.setRunning(true);
        for (var i = 0; i < 30; i++) {
            e.step(1.0, 10.0 / 3.0, 100.0, 101325.0, 170, null, null, 0.0, true);
        }
        // Läufer ohne Rad: 75 kg statt 85,5 kg → 75/70 · 248 W ≈ 265 W.
        logger.debug("Lauf: " + e.current);
        return near(e.current, 265.5, 2.0);
    }

    function windPack(north0 as Number, north1 as Number) as Dictionary {
        return {
            "t0" => 1000000, "step" => 3600, "hours" => 2,
            "lat" => [50.0], "lon" => [8.0],
            "east" => [0, 0], "north" => [north0, north1]
        };
    }

    (:test)
    function windHeadwindFromDirection(logger as Test.Logger) as Boolean {
        // Wind aus Norden mit 5 m/s (strömt nach Süden: north = −50).
        var forecast = new WindForecast(false);
        if (!forecast.apply(windPack(-50, -50))) {
            return false;
        }
        forecast.setPosition(50.01, 8.01, 1000000);
        var north = forecast.headwindAt(1000000, 0.0);
        var south = forecast.headwindAt(1000000, Math.PI.toFloat());
        var east = forecast.headwindAt(1000000, (Math.PI / 2).toFloat());
        return north != null && near(north, 5.0, 0.01)
            && south != null && near(south, -5.0, 0.01)
            && east != null && near(east, 0.0, 0.01);
    }

    (:test)
    function windInterpolatesAndExpires(logger as Test.Logger) as Boolean {
        var forecast = new WindForecast(false);
        forecast.apply(windPack(-50, -100));
        forecast.setPosition(50.0, 8.0, 1000000);
        var half = forecast.headwindAt(1000000 + 1800, 0.0);
        // Nach der letzten Stunde noch 30 min gültig, danach nicht mehr.
        var grace = forecast.headwindAt(1000000 + 3600 + 1700, 0.0);
        var expired = forecast.headwindAt(1000000 + 3600 + 1900, 0.0);
        // Weit weg vom Raster: keine Vorhersage.
        var far = new WindForecast(false);
        far.apply(windPack(-50, -50));
        far.setPosition(53.0, 8.0, 1000000);
        return half != null && near(half, 7.5, 0.01) && grace != null && expired == null
            && far.headwindAt(1000000, 0.0) == null && !forecast.apply({"t0" => 1}) ;
    }

    (:test)
    function calibrationEnergyBalance(logger as Test.Logger) as Boolean {
        // Flach, ohne Rollwiderstand: ½·87·(10² − 8²) = 1566 J Bewegungsenergie gegen 5220 J je m² → CdA 0,30.
        var flat = CdaCalibration.segmentCda(10.0, 8.0, 100.0, 100.0, 0.0, 5220.0, 85.5, 0.0);
        // Bergab 5 m: zusätzliche Lageenergie 85,5·9,81·5 ≈ 4192 J.
        var downhill = CdaCalibration.segmentCda(10.0, 10.0, 105.0, 100.0, 0.0, 4192.3, 85.5, 0.0);
        return near(flat, 0.30, 0.001) && near(downhill, 1.0, 0.001);
    }

    // Fahrt mit acht Rollabschnitten (je 20 s treten bei 36 km/h, 15 s rollen) mit echtem CdA trueCda.
    function coastingRide(e as PowerEngine, trueCda as Float, grade as Float) as Void {
        var mass = 85.5;
        var altitude = 100.0;
        for (var rep = 0; rep < 8; rep++) {
            for (var i = 0; i < 20; i++) {
                altitude += 10.0 * grade;
                e.step(1.0, 10.0, altitude, 101325.0, 85, null, null, 0.0, true);
            }
            var v = 10.0;
            for (var i = 0; i < 15; i++) {
                for (var k = 0; k < 10; k++) {
                    var norm = Math.sqrt(1.0 + grade * grade);
                    var force = mass * PowerModel.GRAVITY * (0.005 + grade) / norm + 0.5 * 1.225 * trueCda * v * v;
                    v = (v - force / (mass + PowerModel.WHEEL_INERTIA_MASS) * 0.1).toFloat();
                    altitude = (altitude + v * grade * 0.1).toFloat();
                }
                e.step(1.0, v, altitude, 101325.0, 0, null, null, 0.0, true);
            }
        }
    }

    function calibratingEngine(calibration as CdaCalibration) as PowerEngine {
        var settings = new PowerSettings();
        settings.riderMass = 75.0;
        settings.bikeMass = 9.0;
        settings.gearMass = 1.5;
        settings.crr = 0.005;
        settings.cda = 0.36;
        settings.cdaCustom = false;
        settings.temperature = 15.0;
        settings.window = 3;
        settings.hrWeight = 0.0;
        settings.calibration = PowerSettings.CALIBRATION_AUTO;
        return new PowerEngine(settings, calibration);
    }

    (:test)
    function calibrationLearnsCdaWhileCoasting(logger as Test.Logger) as Boolean {
        var calibration = new CdaCalibration(false);
        var e = calibratingEngine(calibration);
        coastingRide(e, 0.30, 0.0);
        var learned = calibration.learned;
        logger.debug("gelernt: " + learned + " aus " + calibration.count);
        // Die Rechnung nutzt danach den gelernten Wert statt 0,36 aus der Liste.
        return learned != null && near(learned, 0.30, 0.02) && calibration.count == 8 && near(e.cda(), learned, 0.0001);
    }

    (:test)
    function calibrationDownhillAndReset(logger as Test.Logger) as Boolean {
        var calibration = new CdaCalibration(false);
        var e = calibratingEngine(calibration);
        coastingRide(e, 0.40, -0.04);
        var learned = calibration.learned;
        logger.debug("bergab gelernt: " + learned);
        var ok = learned != null && near(learned, 0.40, 0.03);
        calibration.reset();
        return ok && calibration.learned == null && calibration.count == 0 && near(e.cda(), 0.36, 0.0001);
    }

    (:test)
    function calibrationIgnoresBraking(logger as Test.Logger) as Boolean {
        // Kräftig bremsen beim Rollen (10 → 6 m/s in 6 s) ergibt einen unplausiblen CdA und zählt nicht.
        var calibration = new CdaCalibration(false);
        var e = calibratingEngine(calibration);
        for (var i = 0; i < 20; i++) {
            e.step(1.0, 10.0, 100.0, 101325.0, 85, null, null, 0.0, true);
        }
        var v = 10.0;
        for (var i = 0; i < 10; i++) {
            v -= 0.6;
            e.step(1.0, v, 100.0, 101325.0, 0, null, null, 0.0, true);
        }
        // Wieder treten beendet den Abschnitt (Auswertung).
        e.step(1.0, 6.0, 100.0, 101325.0, 80, null, null, 0.0, true);
        return calibration.count == 0;
    }

    (:test)
    function headwindRaisesPower(logger as Test.Logger) as Boolean {
        var e = engine();
        for (var i = 0; i < 30; i++) {
            e.step(1.0, 30.0 / 3.6, 100.0, 101325.0, null, null, null, 20.0 / 3.6, true);
        }
        return near(e.current, 399.4, 2.0);
    }
}
