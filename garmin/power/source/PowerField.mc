// Datenfeld „Watt“: große Zahl (geglättete Leistung), darüber die Beschriftung, darunter je nach Platz Durchschnitt,
// Steigung und Arbeit. Passt Schrift und Inhalt an die Feldgröße an (rund 416×416 bis geteiltes Edge-Feld).
// Schreibt die Leistung zusätzlich als eigenes Feld in die FIT-Datei (Diagramm in Garmin Connect). Holt die
// Windvorhersage (WindForecast) und lernt den CdA beim Rollenlassen (CdaCalibration).

import Toybox.Activity;
import Toybox.Application;
import Toybox.FitContributor;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.System;
import Toybox.WatchUi;

class PowerField extends WatchUi.DataField {
    private const FIELD_RECORD = 0;
    private const FIELD_SESSION = 1;

    // Schriften für die Hauptzahl, von groß nach klein.
    private const NUMBER_FONTS = [
        Graphics.FONT_NUMBER_THAI_HOT,
        Graphics.FONT_NUMBER_HOT,
        Graphics.FONT_NUMBER_MEDIUM,
        Graphics.FONT_NUMBER_MILD,
        Graphics.FONT_LARGE,
        Graphics.FONT_MEDIUM,
        Graphics.FONT_SMALL
    ];

    private var _settings as PowerSettings;
    private var _engine as PowerEngine;
    private var _forecast as WindForecast;
    private var _calibration as CdaCalibration;
    // Gegenwind aus der Vorhersage verfügbar (für die Anzeige).
    private var _windKnown as Boolean = false;
    private var _recordField as FitContributor.Field?;
    private var _sessionField as FitContributor.Field?;
    private var _lastTimer as Number? = null;
    private var _sportKnown as Boolean = false;

    private var _labelWatt as String;
    private var _labelAverage as String;
    private var _labelSensor as String;

    public function initialize() {
        DataField.initialize();
        _settings = new PowerSettings();
        _calibration = new CdaCalibration(true);
        _engine = new PowerEngine(_settings, _calibration);
        _forecast = new WindForecast(true);
        applyCalibrationSetting();
        _labelWatt = WatchUi.loadResource(Rez.Strings.LabelWatt) as String;
        _labelAverage = WatchUi.loadResource(Rez.Strings.LabelAverage) as String;
        _labelSensor = WatchUi.loadResource(Rez.Strings.LabelSensor) as String;
        _recordField = createField("virtual_power", FIELD_RECORD, FitContributor.DATA_TYPE_SINT16,
            {:mesgType => FitContributor.MESG_TYPE_RECORD, :units => "W"});
        _sessionField = createField("avg_virtual_power", FIELD_SESSION, FitContributor.DATA_TYPE_UINT16,
            {:mesgType => FitContributor.MESG_TYPE_SESSION, :units => "W"});
    }

    public function reloadSettings() as Void {
        _settings.load();
        _sportKnown = false;
        applyCalibrationSetting();
    }

    // „Gelerntes zurücksetzen“: Werte löschen und die Einstellung wieder auf „Automatisch“ stellen.
    private function applyCalibrationSetting() as Void {
        if (_settings.calibration != PowerSettings.CALIBRATION_RESET) {
            return;
        }
        _calibration.reset();
        try {
            Application.Properties.setValue("calibration", PowerSettings.CALIBRATION_AUTO);
        } catch (e) {
            // nicht schreibbar: bleibt beim nächsten Laden „zurücksetzen“, löscht dann erneut (harmlos)
        }
        _settings.calibration = PowerSettings.CALIBRATION_AUTO;
    }

    public function onTimerStart() as Void {
        _sportKnown = false;
    }

    public function onTimerReset() as Void {
        _engine.reset();
        _sportKnown = false;
    }

    public function compute(info as Activity.Info) as Void {
        if (!_sportKnown) {
            _engine.setRunning(isRunning());
            _sportKnown = true;
        }
        var now = System.getTimer();
        var dt = 1.0;
        if (_lastTimer != null) {
            dt = (now - (_lastTimer as Number)) / 1000.0;
        }
        _lastTimer = now;
        var timerOn = info.timerState != null && info.timerState == Activity.TIMER_STATE_ON;
        _engine.step(dt, info.currentSpeed, info.altitude, info.ambientPressure, info.currentCadence,
            info.currentHeartRate, info.currentPower, headwind(info), timerOn);

        var recordField = _recordField;
        if (recordField != null) {
            recordField.setData(PowerModel.clamp(_engine.raw, -32000.0, 32000.0).toNumber());
        }
        var sessionField = _sessionField;
        if (sessionField != null) {
            sessionField.setData(_engine.average.toNumber());
        }
    }

    // Gegenwind in Fahrerhöhe (m/s): aus der Vorhersage und der Fahrtrichtung, sonst der feste Wert oder 0.
    private function headwind(info as Activity.Info) as Float {
        var settings = _settings;
        _windKnown = false;
        if (settings.windMode == PowerSettings.WIND_FIXED) {
            return settings.wind;
        }
        if (settings.windMode != PowerSettings.WIND_FORECAST) {
            return 0.0;
        }
        _forecast.tick(info.currentLocation, settings.workerUrl);
        var heading = info.track;
        if (heading == null) {
            heading = info.currentHeading;
        }
        var speed = info.currentSpeed;
        // Im Stand ist die Fahrtrichtung unsicher; dort zählt der Wind ohnehin nicht.
        if (speed == null || speed < 1.0) {
            return 0.0;
        }
        var wind = _forecast.headwind(heading);
        if (wind == null) {
            return 0.0;
        }
        _windKnown = true;
        return wind * settings.windExposure;
    }

    // Lauf oder Rad: Einstellung, sonst Sportart des Aktivitätsprofils (Edge ohne Laufprofil → Rad).
    private function isRunning() as Boolean {
        var sport = _settings.sport;
        if (sport != PowerSettings.SPORT_AUTO) {
            return sport == PowerSettings.SPORT_RUNNING;
        }
        if (Activity has :getProfileInfo) {
            var profile = Activity.getProfileInfo();
            if (profile != null) {
                return profile.sport == Activity.SPORT_RUNNING;
            }
        }
        return false;
    }

    public function onUpdate(dc as Graphics.Dc) as Void {
        var width = dc.getWidth();
        var height = dc.getHeight();
        var background = getBackgroundColor();
        var dark = background == Graphics.COLOR_BLACK;
        var foreground = dark ? Graphics.COLOR_WHITE : Graphics.COLOR_BLACK;
        var secondary = dark ? Graphics.COLOR_LT_GRAY : Graphics.COLOR_DK_GRAY;
        dc.setColor(foreground, background);
        dc.clear();

        // Runde Uhr: an den Rändern angeschnittene Felder schmaler nutzen.
        var usable = width;
        var flags = getObscurityFlags();
        if ((flags & (OBSCURE_LEFT | OBSCURE_RIGHT)) != 0) {
            usable = width * 3 / 4;
        }
        var center = Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER;
        var settings = _settings;
        var engine = _engine;

        var mainValue = settings.display == PowerSettings.DISPLAY_AVERAGE ? engine.average : engine.current;
        var mainText = engine.hasSignal ? mainValue.toNumber().toString() : "---";
        var label = labelText();

        // Zweite Zeile nur in der Kombi-Anzeige und wenn das Feld hoch genug ist.
        var labelFont = Graphics.FONT_XTINY;
        var labelHeight = dc.getFontHeight(labelFont);
        var subText = null as String?;
        var detailText = null as String?;
        if (settings.display == PowerSettings.DISPLAY_COMBINED && height >= 3 * labelHeight + 30) {
            subText = _labelAverage + " " + engine.average.toNumber() + " W";
            if (height >= 160) {
                detailText = gradeText(engine.grade) + " · " + detailRight();
            }
        }
        var subFont = height >= 160 ? Graphics.FONT_SMALL : Graphics.FONT_TINY;
        var reserved = labelHeight;
        if (subText != null) {
            reserved += dc.getFontHeight(subFont);
        }
        if (detailText != null) {
            reserved += labelHeight;
        }
        // Sehr flaches Feld: Beschriftung neben der Zahl weglassen, nur die Zahl.
        var showLabel = height - reserved >= labelHeight * 2;
        if (!showLabel) {
            reserved -= labelHeight;
        }
        var font = numberFont(dc, mainText, usable * 9 / 10, height - reserved);
        var mainHeight = dc.getFontHeight(font);
        var blockHeight = reserved + mainHeight;
        var y = (height - blockHeight) / 2;

        if (showLabel) {
            dc.setColor(secondary, Graphics.COLOR_TRANSPARENT);
            dc.drawText(width / 2, y + labelHeight / 2, labelFont, label, center);
            y += labelHeight;
        }
        dc.setColor(foreground, Graphics.COLOR_TRANSPARENT);
        dc.drawText(width / 2, y + mainHeight / 2, font, mainText, center);
        y += mainHeight;
        if (subText != null) {
            var subHeight = dc.getFontHeight(subFont);
            dc.drawText(width / 2, y + subHeight / 2, subFont, subText, center);
            y += subHeight;
        }
        if (detailText != null) {
            dc.setColor(secondary, Graphics.COLOR_TRANSPARENT);
            dc.drawText(width / 2, y + labelHeight / 2, labelFont, detailText, center);
        }
    }

    // Rechts unten: mit Windvorhersage der Gegenwind (km/h, Rückenwind negativ), sonst die Arbeit.
    private function detailRight() as String {
        if (_settings.windMode == PowerSettings.WIND_FORECAST) {
            if (!_windKnown) {
                return "Wind --";
            }
            var kmh = Math.round(_engine.wind * 3.6).toNumber();
            return "Wind " + (kmh > 0 ? "+" : "") + kmh;
        }
        return (_engine.energy / 1000.0).toNumber() + " kJ";
    }

    private function labelText() as String {
        if (_settings.display == PowerSettings.DISPLAY_AVERAGE) {
            return _labelAverage + " " + _labelWatt;
        }
        if (_engine.measured) {
            return _labelWatt + " · " + _labelSensor;
        }
        return _labelWatt + " · " + _settings.window + "s";
    }

    // Größte Schrift, in die der Text in Breite und Höhe passt.
    private function numberFont(dc as Graphics.Dc, text as String, maxWidth as Number, maxHeight as Number) as Graphics.FontType {
        for (var i = 0; i < NUMBER_FONTS.size(); i++) {
            var font = NUMBER_FONTS[i] as Graphics.FontType;
            if (dc.getFontHeight(font) <= maxHeight && dc.getTextWidthInPixels(text, font) <= maxWidth) {
                return font;
            }
        }
        return Graphics.FONT_XTINY;
    }

    // Steigung mit Vorzeichen und Komma, z. B. „+4,2 %“.
    private function gradeText(grade as Float) as String {
        var percent = grade * 100.0;
        var text = percent.abs().format("%.1f");
        var index = text.find(".");
        if (index != null) {
            text = text.substring(0, index) + "," + text.substring(index + 1, text.length());
        }
        return (percent < -0.05 ? "-" : "+") + text + " %";
    }
}
