// Windvorhersage für den Gegenwind: stündlicher Wind (10 m Höhe) für ein 3×3-Raster um den Startort, geladen über
// den eigenen Worker (GET /v1/weather/wind, Daten von Open-Meteo). Wird vor der Einheit geladen, solange das Handy
// verbunden ist, und gespeichert – unterwegs geht es ohne Handy. Mit Handy wird alle 15 Minuten nachgeladen.

import Toybox.Application;
import Toybox.Communications;
import Toybox.Lang;
import Toybox.Math;
import Toybox.PersistedContent;
import Toybox.Position;
import Toybox.System;
import Toybox.Time;

// Antwort von makeWebRequest (JSON wird zum Dictionary).
typedef WindResponse as Null or ByteArray or Dictionary or String or PersistedContent.Iterator;

class WindForecast {
    private const STORAGE_KEY = "wind";
    private const REFRESH_MS = 900000;
    private const RETRY_MS = 120000;
    private const POSITION_MS = 30000;
    // Nach der letzten Vorhersagestunde gilt der Wind noch eine halbe Stunde.
    private const GRACE_SECONDS = 1800;
    // Weiter als ≈ 110 km vom nächsten Rasterpunkt: Vorhersage gilt nicht (anderer Ort).
    private const MAX_DISTANCE_DEG = 1.0;

    var loaded as Boolean = false;

    private var _t0 as Number = 0;
    private var _step as Number = 3600;
    private var _hours as Number = 0;
    private var _lat as Array = [];
    private var _lon as Array = [];
    private var _east as Array = [];
    private var _north as Array = [];

    private var _latDeg as Float? = null;
    private var _lonDeg as Float? = null;
    private var _point as Number = -1;
    private var _positionTimer as Number? = null;
    private var _epoch as Number = 0;
    private var _epochTimer as Number = 0;

    private var _busy as Boolean = false;
    private var _nextFetch as Number? = null;
    private var _persist as Boolean;

    // persist: gespeicherte Vorhersage laden und neue speichern (Tests: false).
    function initialize(persist as Boolean) {
        _persist = persist;
        if (persist) {
            try {
                apply(Application.Storage.getValue(STORAGE_KEY));
            } catch (e) {
                loaded = false;
            }
        }
    }

    // Paket des Workers übernehmen; false, wenn es nicht passt.
    function apply(data as Object?) as Boolean {
        if (!(data instanceof Dictionary)) {
            return false;
        }
        var t0 = data["t0"];
        var step = data["step"];
        var hours = data["hours"];
        var lat = data["lat"];
        var lon = data["lon"];
        var east = data["east"];
        var north = data["north"];
        if (!(t0 instanceof Number) || !(step instanceof Number) || !(hours instanceof Number) || step <= 0 || hours < 2) {
            return false;
        }
        if (!(lat instanceof Array) || !(lon instanceof Array) || !(east instanceof Array) || !(north instanceof Array)) {
            return false;
        }
        if (lat.size() == 0 || lon.size() != lat.size() || east.size() != lat.size() * hours || north.size() != east.size()) {
            return false;
        }
        _t0 = t0;
        _step = step;
        _hours = hours;
        _lat = lat;
        _lon = lon;
        _east = east;
        _north = north;
        loaded = true;
        _point = nearestPoint();
        return true;
    }

    // Jede Sekunde aus compute(): Ort und Uhrzeit alle 30 s, Abruf, wenn fällig und das Handy verbunden ist.
    function tick(location as Position.Location?, workerUrl as String?) as Void {
        var now = System.getTimer();
        if (location != null && (_positionTimer == null || now - (_positionTimer as Number) >= POSITION_MS)) {
            var degrees = location.toDegrees();
            setPosition(degrees[0].toFloat(), degrees[1].toFloat(), Time.now().value());
            _positionTimer = now;
        }
        if (_busy || !_persist || workerUrl == null || _latDeg == null) {
            return;
        }
        if (_nextFetch != null && now - (_nextFetch as Number) < 0) {
            return;
        }
        if (!System.getDeviceSettings().phoneConnected) {
            _nextFetch = now + RETRY_MS;
            return;
        }
        _busy = true;
        Communications.makeWebRequest(
            workerUrl + "/v1/weather/wind",
            {"lat" => rounded(_latDeg as Float), "lon" => rounded(_lonDeg as Float)},
            {
                :method => Communications.HTTP_REQUEST_METHOD_GET,
                :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON
            },
            method(:onWind)
        );
    }

    function onWind(responseCode as Number, data as WindResponse) as Void {
        _busy = false;
        var now = System.getTimer();
        if (responseCode == 200 && apply(data)) {
            try {
                Application.Storage.setValue(STORAGE_KEY, data as Dictionary<Application.Storage.KeyType, Application.Storage.ValueType>);
            } catch (e) {
                // Speicher voll: Vorhersage gilt trotzdem für diese Einheit.
            }
            _nextFetch = now + REFRESH_MS;
        } else {
            _nextFetch = now + RETRY_MS;
        }
    }

    // Ort (Grad) und Uhrzeit (Unix-Sekunden); öffentlich für die Tests.
    function setPosition(lat as Float, lon as Float, epoch as Number) as Void {
        _latDeg = lat;
        _lonDeg = lon;
        _epoch = epoch;
        _epochTimer = System.getTimer();
        _point = nearestPoint();
    }

    // Gegenwind (m/s in 10 m Höhe, Rückenwind negativ) für die Fahrtrichtung heading (Radiant, 0 = Norden);
    // null ohne passende Vorhersage.
    function headwind(heading as Float?) as Float? {
        if (heading == null) {
            return null;
        }
        return headwindAt(_epoch + (System.getTimer() - _epochTimer) / 1000, heading);
    }

    function headwindAt(epoch as Number, heading as Float) as Float? {
        if (!loaded || _point < 0) {
            return null;
        }
        var last = _hours - 1;
        var position = (epoch - _t0).toFloat() / _step;
        if (position < 0) {
            position = 0.0;
        } else if (position > last) {
            if (epoch - (_t0 + last * _step) > GRACE_SECONDS) {
                return null;
            }
            position = last.toFloat();
        }
        var hour = position.toNumber();
        var next = hour < last ? hour + 1 : hour;
        var share = position - hour;
        var base = _point * _hours;
        var east = value(_east, base + hour) * (1.0 - share) + value(_east, base + next) * share;
        var north = value(_north, base + hour) * (1.0 - share) + value(_north, base + next) * share;
        // Gegenwind = −(Wind · Fahrtrichtung); Werte kommen in 0,1 m/s.
        return (-(east * Math.sin(heading) + north * Math.cos(heading)) / 10.0).toFloat();
    }

    private function value(values as Array, index as Number) as Float {
        var item = values[index];
        return item instanceof Number || item instanceof Float || item instanceof Double ? item.toFloat() : 0.0;
    }

    private function nearestPoint() as Number {
        var lat = _latDeg;
        var lon = _lonDeg;
        if (!loaded || lat == null || lon == null) {
            return -1;
        }
        var scale = Math.cos(lat * Math.PI / 180.0);
        var best = -1;
        var bestDistance = MAX_DISTANCE_DEG * MAX_DISTANCE_DEG;
        for (var i = 0; i < _lat.size(); i++) {
            var dLat = value(_lat, i) - lat;
            var dLon = value(_lon, i) - lon;
            if (dLon > 180) {
                dLon -= 360;
            } else if (dLon < -180) {
                dLon += 360;
            }
            dLon *= scale;
            var distance = dLat * dLat + dLon * dLon;
            if (distance <= bestDistance) {
                bestDistance = distance;
                best = i;
            }
        }
        return best;
    }

    // Auf 0,1° gerundet (≈ 10 km) – genauer braucht es der Wind nicht, und genauer verlässt der Ort die Uhr nicht.
    private function rounded(degrees as Float) as String {
        return (Math.round(degrees * 10.0) / 10.0).format("%.1f");
    }
}
