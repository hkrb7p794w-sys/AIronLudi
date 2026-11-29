// AIronLudi-Watt: virtueller Wattmesser als Datenfeld für Edge 540, Edge Explore 2 und Forerunner 265.
// Rechnet die Leistung aus Geschwindigkeit, Steigung, Masse, Roll- und Luftwiderstand (Rad) bzw. aus Pace und
// Steigung (Lauf) – ohne Hardware-Powermeter. Formeln: README.md.

import Toybox.Application;
import Toybox.Lang;
import Toybox.WatchUi;

class PowerApp extends Application.AppBase {
    private var _field as PowerField?;

    public function initialize() {
        AppBase.initialize();
    }

    public function getInitialView() as [WatchUi.Views] or [WatchUi.Views, WatchUi.InputDelegates] {
        var field = new PowerField();
        _field = field;
        return [field];
    }

    // Geänderte Einstellungen aus der Garmin-Connect-App gelten sofort.
    public function onSettingsChanged() as Void {
        var field = _field;
        if (field != null) {
            field.reloadSettings();
        }
        WatchUi.requestUpdate();
    }
}
