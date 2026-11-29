// Physik des virtuellen Wattmessers: reine Funktionen ohne Zustand (Formeln und Standardwerte in README.md).
// Alle Größen in SI-Einheiten: Geschwindigkeit m/s, Beschleunigung m/s², Steigung als Anteil (0,05 = 5 %),
// Masse kg, Luftdichte kg/m³, Druck Pa, Temperatur °C, Leistung W.

import Toybox.Lang;
import Toybox.Math;

module PowerModel {
    const GRAVITY = 9.80665;
    // Spezifische Gaskonstante trockener Luft (J/(kg·K)).
    const GAS_CONSTANT = 287.058;
    const SEA_LEVEL_PRESSURE = 101325.0;
    // Zusätzliche „Trägheitsmasse“ der drehenden Laufräder (≈ I/r² zweier Laufräder).
    const WHEEL_INERTIA_MASS = 1.5;
    // Wirkungsgrad des Antriebs (Kette, Lager): gemessene Kurbelleistung liegt um diesen Faktor höher.
    const DRIVETRAIN_EFFICIENCY = 0.975;
    // Minetti et al. (2002): Energiekosten des Laufens auf flachem Boden (J/kg/m), Bezug für die Steigungskurve.
    const MINETTI_FLAT = 3.6;

    // Luftdruck aus der Höhe (internationale Standardatmosphäre), falls das Gerät keinen Druck liefert.
    function pressureAtAltitude(altitude as Float) as Float {
        var base = 1.0 - 2.25577e-5 * altitude;
        if (base < 0.5) {
            base = 0.5;
        }
        return (SEA_LEVEL_PRESSURE * Math.pow(base, 5.25588)).toFloat();
    }

    // Luftdichte ρ = p / (R·T).
    function airDensity(pressure as Float, temperature as Float) as Float {
        return pressure / (GAS_CONSTANT * (temperature + 273.15));
    }

    // Rad: P = v·(F_roll + F_grav + F_accel + F_aero) / η.
    // windSpeed: Gegenwind positiv (m/s), Luftgeschwindigkeit = v + windSpeed.
    function cyclingPower(speed as Float, accel as Float, grade as Float, mass as Float, crr as Float, cda as Float,
                          density as Float, windSpeed as Float) as Float {
        // Steigung → Winkel: cos θ = 1/√(1+s²), sin θ = s/√(1+s²) (ohne Winkelfunktionen).
        var norm = Math.sqrt(1.0 + grade * grade);
        var cos = 1.0 / norm;
        var sin = grade / norm;
        var roll = mass * GRAVITY * crr * cos;
        var grav = mass * GRAVITY * sin;
        var inertia = (mass + WHEEL_INERTIA_MASS) * accel;
        var air = speed + windSpeed;
        var aero = 0.5 * density * cda * air * air;
        if (air < 0) {
            aero = -aero;
        }
        return (speed * (roll + grav + inertia + aero) / DRIVETRAIN_EFFICIENCY).toFloat();
    }

    // Lauf: P = ECOR·m·v·C(i)/C(0) + ½·ρ·CdA·v³ + m·v·a.
    // ECOR (Energiekosten je kg und Meter, mechanisch) ≈ 1,04 J/kg/m auf flachem Boden; C(i) ist Minettis
    // Steigungskurve (gültig von −45 % bis +45 %), die bergab bis etwa −20 % sinkt und danach wieder steigt.
    function runningPower(speed as Float, accel as Float, grade as Float, mass as Float, ecor as Float, cda as Float,
                          density as Float, windSpeed as Float) as Float {
        var flat = ecor * mass * speed * gradeFactor(grade);
        var air = speed + windSpeed;
        var aero = 0.5 * density * cda * air * air * speed;
        if (air < 0) {
            aero = -aero;
        }
        return (flat + aero + mass * speed * accel).toFloat();
    }

    // Minetti-Polynom C(i) relativ zum flachen Boden.
    function gradeFactor(grade as Float) as Float {
        var i = clamp(grade, -0.45, 0.45);
        var cost = ((((155.4 * i - 30.4) * i - 43.3) * i + 46.3) * i + 19.5) * i + MINETTI_FLAT;
        return (cost / MINETTI_FLAT).toFloat();
    }

    // Leistung aus der Herzfrequenz (linear zwischen Ruhepuls und Schwelle → 0 bis FTP), begrenzt auf 0–150 % FTP.
    function heartRatePower(heartRate as Float, restHr as Float, thresholdHr as Float, ftp as Float) as Float {
        if (thresholdHr <= restHr + 10) {
            return 0.0;
        }
        var share = (heartRate - restHr) / (thresholdHr - restHr);
        return (ftp * clamp(share, 0.0, 1.5)).toFloat();
    }

    function clamp(value as Float, low as Float, high as Float) as Float {
        if (value < low) {
            return low;
        }
        if (value > high) {
            return high;
        }
        return value;
    }

    // Faktor für exponentielle Glättung mit Zeitkonstante tau bei Schritt dt (beide in Sekunden).
    function smoothing(dt as Float, tau as Float) as Float {
        if (tau <= 0) {
            return 1.0;
        }
        return dt / (tau + dt);
    }
}
