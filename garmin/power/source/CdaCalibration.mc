// Selbstkalibrierung des Luftwiderstands (CdA) beim Rollenlassen: Wer nicht tritt, bringt 0 W auf. Dann muss die
// verlorene Bewegungs- und Lageenergie genau Roll- und Luftwiderstand gedeckt haben (Energiebilanz je Abschnitt):
//
//   ½·(m + m_i)·(v₁² − v₂²) − m·g·(h₂ − h₁) − C_rr·m·g·s = C_dA · Σ ½·ρ·v_Luft·|v_Luft|·v·Δt
//
// Die Bilanz über den ganzen Abschnitt braucht keine Ableitung der Geschwindigkeit (die gefilterte Beschleunigung
// hinkt nach, verstärkt GPS-Rauschen und verschob den CdA in der Nachrechnung um rund 6 %, die Bilanz um rund 2 %). Gelernt wird der Median der letzten 15 plausiblen Abschnitte, ab 8
// Abschnitten (auch über mehrere Einheiten, gespeichert auf dem Gerät). Bremsen verfälscht einzelne Abschnitte nach
// oben – der Median und die Grenzen fangen das ab.

import Toybox.Application;
import Toybox.Lang;
import Toybox.Math;

class CdaCalibration {
    private const STORAGE_KEY = "cda";
    private const SEGMENTS = 15;
    private const MIN_SEGMENTS = 8;
    // Mindestens 6 s am Stück und genug Luftwiderstandsarbeit, sonst überwiegt das Rauschen.
    private const MIN_SECONDS = 6.0;
    private const MIN_AERO_WORK = 400.0;
    private const LOW = 0.15;
    private const HIGH = 0.9;

    var learned as Float? = null;
    var count as Number = 0;

    private var _persist as Boolean;
    private var _values as Array<Float>;
    private var _index as Number = 0;

    private var _active as Boolean = false;
    private var _startSpeed as Float = 0.0;
    private var _startAltitude as Float = 0.0;
    private var _lastSpeed as Float = 0.0;
    private var _lastAltitude as Float = 0.0;
    private var _seconds as Float = 0.0;
    private var _distance as Float = 0.0;
    // Σ ½·ρ·v_Luft·|v_Luft|·v·Δt (Arbeit je m² CdA).
    private var _aeroWork as Float = 0.0;
    private var _mass as Float = 0.0;
    private var _crr as Float = 0.0;

    function initialize(persist as Boolean) {
        _persist = persist;
        _values = new Array<Float>[SEGMENTS];
        for (var i = 0; i < SEGMENTS; i++) {
            _values[i] = 0.0;
        }
        if (persist) {
            load();
        }
    }

    // Eine Sekunde Rollen: Geschwindigkeit und Höhe (geglättet), Luftdichte, Luftgeschwindigkeit.
    function add(dt as Float, speed as Float, altitude as Float, density as Float, airSpeed as Float, mass as Float, crr as Float) as Void {
        if (!_active) {
            _active = true;
            _startSpeed = speed;
            _startAltitude = altitude;
            _seconds = 0.0;
            _distance = 0.0;
            _aeroWork = 0.0;
            _mass = mass;
            _crr = crr;
        } else {
            _seconds += dt;
            _distance += speed * dt;
            _aeroWork += 0.5 * density * airSpeed * (airSpeed < 0 ? -airSpeed : airSpeed) * speed * dt;
        }
        _lastSpeed = speed;
        _lastAltitude = altitude;
    }

    // Abschnitt zu Ende (wieder getreten, gebremst bis unter 20 km/h, Daten fehlen): auswerten.
    function finish() as Void {
        if (!_active) {
            return;
        }
        _active = false;
        if (_seconds < MIN_SECONDS || _aeroWork < MIN_AERO_WORK) {
            return;
        }
        var estimate = segmentCda(_startSpeed, _lastSpeed, _startAltitude, _lastAltitude, _distance, _aeroWork, _mass, _crr);
        if (estimate >= LOW && estimate <= HIGH) {
            push(estimate);
        }
    }

    // Energiebilanz eines Abschnitts (öffentlich für die Tests).
    static function segmentCda(v1 as Float, v2 as Float, h1 as Float, h2 as Float, distance as Float, aeroWork as Float,
                               mass as Float, crr as Float) as Float {
        if (aeroWork <= 0) {
            return 0.0;
        }
        var kinetic = 0.5 * (mass + PowerModel.WHEEL_INERTIA_MASS) * (v1 * v1 - v2 * v2);
        var potential = mass * PowerModel.GRAVITY * (h2 - h1);
        var rolling = crr * mass * PowerModel.GRAVITY * distance;
        return ((kinetic - potential - rolling) / aeroWork).toFloat();
    }

    function reset() as Void {
        _active = false;
        _index = 0;
        count = 0;
        learned = null;
        if (_persist) {
            try {
                Application.Storage.deleteValue(STORAGE_KEY);
            } catch (e) {
                // nichts zu löschen
            }
            publish();
        }
    }

    private function push(value as Float) as Void {
        _values[_index] = value;
        _index = (_index + 1) % SEGMENTS;
        if (count < SEGMENTS) {
            count++;
        }
        learned = count >= MIN_SEGMENTS ? median() : null;
        if (_persist) {
            save();
        }
    }

    private function median() as Float {
        // Kleine Kopie, nur am Ende eines Abschnitts (nicht je Sekunde).
        var sorted = new Array<Float>[count];
        for (var i = 0; i < count; i++) {
            var item = _values[i];
            var j = i;
            while (j > 0 && sorted[j - 1] > item) {
                sorted[j] = sorted[j - 1];
                j--;
            }
            sorted[j] = item;
        }
        if (count % 2 == 1) {
            return sorted[count / 2];
        }
        return (sorted[count / 2 - 1] + sorted[count / 2]) / 2.0;
    }

    private function load() as Void {
        var stored = null;
        try {
            stored = Application.Storage.getValue(STORAGE_KEY);
        } catch (e) {
            stored = null;
        }
        if (!(stored instanceof Array)) {
            return;
        }
        for (var i = 0; i < stored.size() && i < SEGMENTS; i++) {
            var item = stored[i];
            if (item instanceof Float || item instanceof Number) {
                _values[count] = item.toFloat();
                count++;
            }
        }
        _index = count % SEGMENTS;
        learned = count >= MIN_SEGMENTS ? median() : null;
    }

    private function save() as Void {
        // In zeitlicher Reihenfolge (älteste zuerst), damit nach dem Laden die älteste zuerst ersetzt wird.
        var stored = new Array<Float>[count];
        var first = count < SEGMENTS ? 0 : _index;
        for (var i = 0; i < count; i++) {
            stored[i] = _values[(first + i) % SEGMENTS];
        }
        try {
            Application.Storage.setValue(STORAGE_KEY, stored as Array<Application.Storage.ValueType>);
        } catch (e) {
            // Speicher voll: weiter mit dem Wert im Speicher.
        }
        publish();
    }

    // Gelernten Wert in den Einstellungen zeigen (Garmin-Connect-App, nach dem nächsten Abgleich).
    private function publish() as Void {
        try {
            var shown = learned;
            Application.Properties.setValue("learnedCda", shown != null ? (Math.round(shown * 1000.0) / 1000.0).toFloat() : 0.0);
            Application.Properties.setValue("learnedSegments", count);
        } catch (e) {
            // Einstellungen nicht schreibbar (z. B. im Test).
        }
    }
}
