// Einstellungen aus der Garmin-Connect-App (Connect IQ App Settings), mit Grenzen gegen Tippfehler.
// Schlüssel und Standardwerte stehen in resources/properties/properties.xml.

import Toybox.Application;
import Toybox.Lang;

class PowerSettings {
    // Sportart: Automatisch aus dem Aktivitätsprofil, Rad oder Lauf.
    static const SPORT_AUTO = 0;
    static const SPORT_CYCLING = 1;
    static const SPORT_RUNNING = 2;

    // Anzeige: aktuelle Watt, Durchschnitt oder beides.
    static const DISPLAY_CURRENT = 0;
    static const DISPLAY_AVERAGE = 1;
    static const DISPLAY_COMBINED = 2;

    // Rollwiderstand je Untergrund (Liste in den Einstellungen, gleiche Reihenfolge).
    static const SURFACE_CRR = [0.004, 0.005, 0.008, 0.012, 0.020];
    // CdA je Fahrposition (m²): Zeitfahren, Unterlenker, Oberlenker, aufrecht, MTB.
    static const POSITION_CDA = [0.24, 0.30, 0.36, 0.50, 0.45];
    // Wind: Vorhersage über den Worker, fester Gegenwind aus der Einstellung oder aus.
    static const WIND_FORECAST = 0;
    static const WIND_FIXED = 1;
    static const WIND_OFF = 2;
    // Wind in Fahrerhöhe ≈ Anteil des Winds in 10 m Höhe (Grenzschicht): offen, gemischt, geschützt.
    static const WIND_EXPOSURE = [0.65, 0.5, 0.35];

    // Kalibrierung: CdA beim Rollenlassen lernen, aus, gelernte Werte löschen.
    static const CALIBRATION_AUTO = 0;
    static const CALIBRATION_OFF = 1;
    static const CALIBRATION_RESET = 2;

    // CdA eines Läufers (m²).
    static const RUN_CDA = 0.24;

    var sport as Number = SPORT_AUTO;
    var display as Number = DISPLAY_COMBINED;
    var window as Number = 3;
    var riderMass as Float = 75.0;
    var bikeMass as Float = 9.0;
    var gearMass as Float = 1.5;
    var crr as Float = 0.005;
    var cda as Float = 0.36;
    // Eigener CdA eingetragen: hat Vorrang vor dem gelernten.
    var cdaCustom as Boolean = false;
    var temperature as Float = 15.0;
    // Fester Gegenwind in m/s (Einstellung in km/h).
    var wind as Float = 0.0;
    var windMode as Number = WIND_FORECAST;
    var windExposure as Float = 0.5;
    var calibration as Number = CALIBRATION_AUTO;
    // Worker für die Windvorhersage (null: keine Vorhersage).
    var workerUrl as String? = null;
    var ecor as Float = 1.04;
    var showNegative as Boolean = false;
    var preferMeasured as Boolean = true;
    // Anteil der Herzfrequenz-Korrektur (0,0 bis 0,5).
    var hrWeight as Float = 0.0;
    var ftp as Float = 200.0;
    var thresholdHr as Float = 165.0;
    var restHr as Float = 55.0;

    function initialize() {
        load();
    }

    function load() as Void {
        sport = readNumber("sport", SPORT_AUTO, 0, 2);
        display = readNumber("display", DISPLAY_COMBINED, 0, 2);
        window = readNumber("window", 3, 1, 30);
        riderMass = readFloat("riderMass", 75.0, 20.0, 200.0);
        bikeMass = readFloat("bikeMass", 9.0, 0.0, 40.0);
        gearMass = readFloat("gearMass", 1.5, 0.0, 30.0);
        var surface = readNumber("surface", 1, 0, SURFACE_CRR.size() - 1);
        crr = SURFACE_CRR[surface] as Float;
        var customCrr = readFloat("customCrr", 0.0, 0.0, 0.05);
        if (customCrr > 0) {
            crr = customCrr;
        }
        var position = readNumber("position", 2, 0, POSITION_CDA.size() - 1);
        cda = POSITION_CDA[position] as Float;
        var customCda = readFloat("customCda", 0.0, 0.0, 1.0);
        cdaCustom = customCda > 0;
        if (cdaCustom) {
            cda = customCda;
        }
        temperature = readFloat("temperature", 15.0, -20.0, 45.0);
        wind = readFloat("headwind", 0.0, -50.0, 50.0) / 3.6;
        windMode = readNumber("windMode", WIND_FORECAST, 0, 2);
        windExposure = WIND_EXPOSURE[readNumber("windExposure", 1, 0, WIND_EXPOSURE.size() - 1)] as Float;
        calibration = readNumber("calibration", CALIBRATION_AUTO, 0, 2);
        workerUrl = readWorkerUrl();
        ecor = readFloat("ecor", 1.04, 0.7, 1.4);
        showNegative = readBoolean("showNegative", false);
        preferMeasured = readBoolean("preferMeasured", true);
        hrWeight = readNumber("hrWeight", 0, 0, 50) / 100.0;
        ftp = readNumber("ftp", 200, 50, 600).toFloat();
        thresholdHr = readNumber("thresholdHr", 165, 80, 230).toFloat();
        restHr = readNumber("restHr", 55, 30, 120).toFloat();
    }

    // Abweichende Worker-Adresse aus den Einstellungen, sonst die beim Build eingesetzte; null ohne gültige.
    private function readWorkerUrl() as String? {
        var setting = value("workerUrl");
        if (isUrl(setting)) {
            return setting as String;
        }
        return isUrl(WORKER_URL) ? WORKER_URL : null;
    }

    private function isUrl(text as Object?) as Boolean {
        if (!(text instanceof String)) {
            return false;
        }
        return text.length() >= 8 && text.find("__") == null && text.find("http") == 0;
    }

    function systemMass(running as Boolean) as Float {
        return running ? riderMass : riderMass + bikeMass + gearMass;
    }

    private function value(key as String) as Application.Properties.ValueType? {
        try {
            return Application.Properties.getValue(key);
        } catch (e) {
            return null;
        }
    }

    private function readNumber(key as String, fallback as Number, low as Number, high as Number) as Number {
        var raw = value(key);
        var result = fallback;
        if (raw instanceof Number) {
            result = raw;
        } else if (raw instanceof Float || raw instanceof Double) {
            result = raw.toNumber();
        }
        if (result < low) {
            return low;
        }
        if (result > high) {
            return high;
        }
        return result;
    }

    private function readFloat(key as String, fallback as Float, low as Float, high as Float) as Float {
        var raw = value(key);
        var result = fallback;
        if (raw instanceof Float || raw instanceof Number || raw instanceof Double) {
            result = raw.toFloat();
        }
        return PowerModel.clamp(result, low, high);
    }

    private function readBoolean(key as String, fallback as Boolean) as Boolean {
        var raw = value(key);
        return raw instanceof Boolean ? raw : fallback;
    }
}
