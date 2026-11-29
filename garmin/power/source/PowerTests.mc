// Tests für Physik und Filter (nur im Testbuild: monkeyc --unit-test, Ausführen im Simulator mit monkeydo … -t).
// Erwartete Werte von Hand nachgerechnet (README.md, „Prüfwerte“).

import Toybox.Lang;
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
        var result = new PowerEngine(settings);
        result.setRunning(false);
        return result;
    }

    (:test)
    function engineSteadyFlat(logger as Test.Logger) as Boolean {
        var e = engine();
        for (var i = 0; i < 30; i++) {
            e.step(1.0, 30.0 / 3.6, 100.0, 101325.0, null, null, null, true);
        }
        logger.debug("konstant: " + e.current + " Ø " + e.average);
        // Ø liegt darüber: Das Anfahren auf 30 km/h kostet Bewegungsenergie (½·m·v² ≈ 3 kJ in 30 s ≈ +100 W).
        return near(e.current, 166.7, 1.0) && e.average > 200 && e.average < 300;
    }

    (:test)
    function engineStopIsZero(logger as Test.Logger) as Boolean {
        var e = engine();
        for (var i = 0; i < 10; i++) {
            e.step(1.0, 8.0, 100.0, 101325.0, null, null, null, true);
        }
        for (var i = 0; i < 5; i++) {
            e.step(1.0, 0.0, 100.0, 101325.0, null, null, null, true);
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
            e.step(1.0, 10.0, altitude, null, null, null, null, true);
        }
        logger.debug("Steigung: " + e.grade);
        return near(e.grade, -0.06, 0.005) && e.raw == 0.0;
    }

    (:test)
    function engineGpsSpikeDamped(logger as Test.Logger) as Boolean {
        // Einzelner GPS-Sprung 8 → 14 → 8 m/s: geglättete Anzeige bleibt weit unter der Rohspitze.
        var e = engine();
        for (var i = 0; i < 20; i++) {
            e.step(1.0, 8.0, 100.0, 101325.0, null, null, null, true);
        }
        e.step(1.0, 14.0, 100.0, 101325.0, null, null, null, true);
        var spike = PowerModel.cyclingPower(14.0, 0.0, 0.0, 85.5, 0.005, 0.36, 1.225, 0.0);
        logger.debug("Sprung: " + e.current + " statt " + spike);
        return e.current < spike * 0.65;
    }

    (:test)
    function engineCoastingWithCadenceSensor(logger as Test.Logger) as Boolean {
        var e = engine();
        for (var i = 0; i < 10; i++) {
            e.step(1.0, 9.0, 100.0, 101325.0, 85, null, null, true);
        }
        var pedaling = e.raw;
        e.step(1.0, 9.0, 100.0, 101325.0, 0, null, null, true);
        return pedaling > 100 && e.raw == 0.0;
    }

    (:test)
    function engineMeasuredPowerWins(logger as Test.Logger) as Boolean {
        var e = engine();
        e.step(1.0, 9.0, 100.0, 101325.0, null, null, 321, true);
        return e.measured && e.raw == 321.0;
    }

    (:test)
    function engineRunning(logger as Test.Logger) as Boolean {
        var e = engine();
        e.setRunning(true);
        for (var i = 0; i < 30; i++) {
            e.step(1.0, 10.0 / 3.0, 100.0, 101325.0, 170, null, null, true);
        }
        // Läufer ohne Rad: 75 kg statt 85,5 kg → 75/70 · 248 W ≈ 265 W.
        logger.debug("Lauf: " + e.current);
        return near(e.current, 265.5, 2.0);
    }
}
