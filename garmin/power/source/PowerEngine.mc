// Zustand des virtuellen Wattmessers: Filter für Geschwindigkeit, Beschleunigung und Steigung, Glättungsfenster,
// Durchschnitt und Arbeit. Alle Puffer werden einmal angelegt – step() legt nichts neu an (Speichergrenzen der
// Datenfelder, vor allem auf dem Edge Explore 2).

import Toybox.Lang;
import Toybox.Math;

class PowerEngine {
    // Länge des Glättungspuffers (größtes Fenster in Sekunden).
    private const WINDOW_MAX = 30;
    // Stützstellen für die Steigung (eine je Sekunde).
    private const GRADE_SAMPLES = 12;

    // Zeitkonstanten (Sekunden): Geschwindigkeit, Beschleunigung, Höhe, Steigung, Herzfrequenz-Anker.
    private const TAU_SPEED = 1.0;
    private const TAU_ACCEL = 2.0;
    private const TAU_ALTITUDE = 2.0;
    private const TAU_GRADE = 3.0;
    private const TAU_SLOW = 30.0;

    // Ergebnisse
    var current as Float = 0.0;
    var raw as Float = 0.0;
    var average as Float = 0.0;
    var energy as Float = 0.0;
    var grade as Float = 0.0;
    var measured as Boolean = false;
    var hasSignal as Boolean = false;

    private var _settings as PowerSettings;
    private var _running as Boolean = false;

    private var _speed as Float = 0.0;
    private var _accel as Float = 0.0;
    private var _distance as Float = 0.0;
    private var _altitude as Float? = null;
    private var _gradeDistance as Array<Float>;
    private var _gradeAltitude as Array<Float>;
    private var _gradeIndex as Number = 0;
    private var _gradeCount as Number = 0;

    private var _window as Array<Float>;
    private var _windowIndex as Number = 0;
    private var _windowCount as Number = 0;

    private var _seconds as Float = 0.0;
    private var _cadenceSeen as Boolean = false;
    private var _physicsSlow as Float = 0.0;
    private var _heartSlow as Float = 0.0;

    function initialize(settings as PowerSettings) {
        _settings = settings;
        _gradeDistance = new Array<Float>[GRADE_SAMPLES];
        _gradeAltitude = new Array<Float>[GRADE_SAMPLES];
        _window = new Array<Float>[WINDOW_MAX];
        reset();
    }

    function setRunning(running as Boolean) as Void {
        if (running != _running) {
            _running = running;
            resetFilters();
        }
    }

    function isRunning() as Boolean {
        return _running;
    }

    // Neue Einheit: Filter und Summen zurücksetzen.
    function reset() as Void {
        resetFilters();
        _seconds = 0.0;
        energy = 0.0;
        average = 0.0;
        _cadenceSeen = false;
    }

    // Lücke in den Daten (Pause, Neustart): nur die Filter, nicht die Summen.
    function resetFilters() as Void {
        _speed = 0.0;
        _accel = 0.0;
        _altitude = null;
        _gradeIndex = 0;
        _gradeCount = 0;
        grade = 0.0;
        for (var i = 0; i < WINDOW_MAX; i++) {
            _window[i] = 0.0;
        }
        _windowIndex = 0;
        _windowCount = 0;
        _physicsSlow = 0.0;
        _heartSlow = 0.0;
        raw = 0.0;
        current = 0.0;
    }

    // Ein Rechenschritt (etwa einmal je Sekunde). Fehlende Werte sind null.
    // dt: Sekunden seit dem letzten Schritt; timerOn: Aufzeichnung läuft (zählt für Durchschnitt und Arbeit).
    function step(dt as Float, speed as Float?, altitude as Float?, pressure as Float?, cadence as Number?,
                  heartRate as Number?, measuredPower as Number?, timerOn as Boolean) as Void {
        if (dt > 5.0) {
            // Längere Lücke: alte Filterwerte passen nicht mehr.
            resetFilters();
            dt = 1.0;
        } else if (dt < 0.1) {
            dt = 0.1;
        }
        var settings = _settings;
        var v = speed != null && speed > 0 ? speed : 0.0;
        hasSignal = speed != null || measuredPower != null;

        // Geschwindigkeit glätten, Beschleunigung aus der geglätteten Geschwindigkeit (gegen GPS-Sprünge).
        var previous = _speed;
        _speed += PowerModel.smoothing(dt, TAU_SPEED) * (v - _speed);
        var accelLimit = _running ? 2.0 : 1.5;
        var accel = PowerModel.clamp((_speed - previous) / dt, -accelLimit, accelLimit);
        _accel += PowerModel.smoothing(dt, TAU_ACCEL) * (accel - _accel);

        // Strecke selbst aufsummieren (unabhängig von Pause und Rundentaste), Steigung über mindestens minRun Meter.
        _distance += v * dt;
        updateGrade(dt, altitude);

        var stopSpeed = _running ? 0.5 : 0.8;
        var power = 0.0;
        measured = false;
        if (settings.preferMeasured && measuredPower != null) {
            power = measuredPower.toFloat();
            measured = true;
        } else if (v < stopSpeed) {
            // Stillstand: 0 W, Beschleunigung vergessen (sonst Spitze beim Anfahren aus altem Wert).
            _speed = v;
            _accel = 0.0;
        } else {
            var density = PowerModel.airDensity(
                pressure != null ? pressure : PowerModel.pressureAtAltitude(_altitude != null ? _altitude : 0.0),
                settings.temperature
            );
            var mass = settings.systemMass(_running);
            if (_running) {
                power = PowerModel.runningPower(_speed, _accel, grade, mass, settings.ecor, PowerSettings.RUN_CDA, density, settings.wind);
            } else {
                power = PowerModel.cyclingPower(_speed, _accel, grade, mass, settings.crr, settings.cda, density, settings.wind);
            }
            // Trittfrequenzsensor: Kurbel steht (Rollen lassen) → keine Tretleistung.
            if (!_running && cadence != null) {
                if (cadence > 0) {
                    _cadenceSeen = true;
                } else if (_cadenceSeen) {
                    power = 0.0;
                }
            }
            power = heartRateAnchor(dt, power, heartRate);
        }
        if (!settings.showNegative && power < 0) {
            power = 0.0;
        }
        raw = power;

        // Gleitender Mittelwert über das eingestellte Fenster.
        _window[_windowIndex] = power;
        _windowIndex = (_windowIndex + 1) % WINDOW_MAX;
        if (_windowCount < WINDOW_MAX) {
            _windowCount++;
        }
        var count = settings.window < _windowCount ? settings.window : _windowCount;
        var sum = 0.0;
        for (var i = 1; i <= count; i++) {
            sum += _window[(_windowIndex - i + WINDOW_MAX) % WINDOW_MAX];
        }
        current = count > 0 ? sum / count : 0.0;

        if (timerOn) {
            _seconds += dt;
            energy += (power > 0 ? power : 0.0) * dt;
            average = _seconds > 0 ? energy / _seconds : 0.0;
        }
    }

    // Steigung = Δh/Δs zwischen geglätteter Höhe jetzt und vor mindestens minRun Metern; danach geglättet.
    private function updateGrade(dt as Float, altitude as Float?) as Void {
        if (altitude == null) {
            grade += PowerModel.smoothing(dt, TAU_GRADE) * (0.0 - grade);
            return;
        }
        if (_altitude == null) {
            _altitude = altitude;
        } else {
            _altitude = (_altitude as Float) + PowerModel.smoothing(dt, TAU_ALTITUDE) * (altitude - (_altitude as Float));
        }
        _gradeDistance[_gradeIndex] = _distance;
        _gradeAltitude[_gradeIndex] = _altitude as Float;
        var newest = _gradeIndex;
        _gradeIndex = (_gradeIndex + 1) % GRADE_SAMPLES;
        if (_gradeCount < GRADE_SAMPLES) {
            _gradeCount++;
        }
        var minRun = _running ? 10.0 : 20.0;
        for (var back = 1; back < _gradeCount; back++) {
            var index = (newest - back + GRADE_SAMPLES) % GRADE_SAMPLES;
            var run = _distance - _gradeDistance[index];
            if (run >= minRun) {
                var measuredGrade = PowerModel.clamp((_gradeAltitude[newest] - _gradeAltitude[index]) / run, -0.3, 0.3);
                grade += PowerModel.smoothing(dt, TAU_GRADE) * (measuredGrade - grade);
                return;
            }
        }
        // Zu wenig Strecke (sehr langsam oder Stand): letzte Steigung behalten.
    }

    // Herzfrequenz als langsamer Anker: verschiebt die Physik-Leistung um einen Anteil der Differenz zwischen
    // Puls-Leistung und Physik-Leistung (beide über 30 s geglättet), höchstens ±30 %. Fängt z. B. Gegenwind ab,
    // den die Geschwindigkeit allein nicht zeigt.
    private function heartRateAnchor(dt as Float, power as Float, heartRate as Number?) as Float {
        var settings = _settings;
        var alpha = PowerModel.smoothing(dt, TAU_SLOW);
        _physicsSlow += alpha * (power - _physicsSlow);
        if (settings.hrWeight <= 0 || heartRate == null || heartRate <= 0) {
            return power;
        }
        var heartPower = PowerModel.heartRatePower(heartRate.toFloat(), settings.restHr, settings.thresholdHr, settings.ftp);
        _heartSlow += alpha * (heartPower - _heartSlow);
        var limit = 0.3 * (_physicsSlow > 50 ? _physicsSlow : 50.0);
        var correction = PowerModel.clamp(settings.hrWeight * (_heartSlow - _physicsSlow), -limit, limit);
        return power + correction;
    }
}
