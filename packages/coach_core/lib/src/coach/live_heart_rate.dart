import '../l10n/l10n.dart';

/// Live-Puls von einem Pulssender per Bluetooth: Brustgurt oder Uhr mit „Herzfrequenz übertragen“. Beide senden den
/// standardisierten Dienst „Heart Rate“ (Bluetooth SIG, Assigned Numbers 0x180D) mit der Kennlinie „Heart Rate
/// Measurement“ (0x2A37).
abstract final class HeartRateService {
  /// Dienst „Heart Rate“ (16-Bit-Kurzform, wie Bluetooth-Bibliotheken sie annehmen).
  static const service = '180d';

  /// Kennlinie „Heart Rate Measurement“ (nur Benachrichtigungen).
  static const measurement = '2a37';
}

/// Erkennt Garmin-Uhren in der Bluetooth-Suche, auch wenn ihre Meldung den Dienst „Heart Rate“ nicht nennt. So kann die
/// App sagen, was fehlt, statt die Uhr zu verschweigen.
abstract final class GarminWatch {
  /// Herstellerkennung von Garmin in Bluetooth-Meldungen (Bluetooth SIG, Company Identifiers 0x0087).
  static const companyId = 0x0087;

  /// Garmins eigener Dienst (Bluetooth SIG, Member Service UUIDs 0xFE1F). Das Cirqa meldet beim Übertragen laut
  /// Nutzerberichten nur ihn und nicht „Heart Rate“.
  static const memberService = 'fe1f';

  /// Dienste, über die Garmin-Uhren mit Garmin Connect sprechen; dazu findet das System schon verbundene Uhren.
  static const connectServices = ['6a4e2800-667b-11e3-949a-0800200c9a66', '6a4e2401-667b-11e3-949a-0800200c9a66'];

  static const _names = [
    'forerunner', 'fenix', 'epix', 'venu', 'vivo', 'instinct', 'enduro', 'marq', 'descent', 'tactix', 'quatix', //
    'approach s', 'lily', 'd2 ', 'swim 2', 'cirqa', 'garmin',
  ];

  static const _otherDevices = ['edge', 'index', 'varia', 'tacx', 'rally', 'inreach', 'etrex', 'gpsmap', 'montana'];

  /// Garmin-Gerät, das den Puls senden könnte: am Namen erkannt, oder es meldet Garmins Dienst und ist kein bekanntes
  /// anderes Gerät (Name fehlt oder ist selbst vergeben).
  static bool mayBeWatch(String? name, {required bool hasMemberService}) {
    if (isWatchName(name)) return true;
    final plain = (name ?? '').trim().toLowerCase();
    return hasMemberService && !_otherDevices.any(plain.startsWith);
  }

  /// Name einer Garmin-Uhr („Forerunner 265“, „fēnix 7“, „vívoactive 5“). Radcomputer und Waagen zählen nicht.
  static bool isWatchName(String? name) {
    if (name == null) return false;
    final plain = name.trim().toLowerCase().replaceAll('ē', 'e').replaceAll('é', 'e').replaceAll('í', 'i');
    // Die Bibliothek streicht Zeichen außerhalb von ASCII: aus „fēnix“ wird „fnix“, aus „vívoactive“ „vvoactive“.
    return _names.any(plain.startsWith) || plain.startsWith('fnix') || plain.startsWith('vvo');
  }
}

/// Eine Messung der Kennlinie „Heart Rate Measurement“.
final class HeartRateMeasurement {
  const HeartRateMeasurement({
    required this.beatsPerMinute,
    this.sensorContact,
    this.energyExpendedKilojoules,
    this.rrIntervalsMilliseconds = const [],
  });

  final int beatsPerMinute;

  /// Hautkontakt: `null` = der Sender meldet ihn nicht, `false` = kein Kontakt (Gurt nicht angelegt oder zu trocken).
  final bool? sensorContact;

  /// Seit dem letzten Zurücksetzen verbrauchte Energie in kJ, falls der Sender sie mitschickt.
  final int? energyExpendedKilojoules;

  /// Abstände zwischen zwei Schlägen in Millisekunden (Sender liefern 1/1024 s).
  final List<double> rrIntervalsMilliseconds;

  /// Unter 25 und über 250 bpm ist kein Puls, sondern ein Messfehler; viele Gurte senden 0, solange sie keinen Schlag
  /// erkennen.
  static const plausibleRange = (25, 250);

  /// Wert taugt zur Anzeige: plausibel und nicht ausdrücklich ohne Hautkontakt.
  bool get isUsable => _isPlausible && sensorContact != false;

  bool isUsableFrom(String? sensorName) => isUsable || (_isPlausible && GarminWatch.isWatchName(sensorName));

  bool get _isPlausible => beatsPerMinute >= plausibleRange.$1 && beatsPerMinute <= plausibleRange.$2;

  /// Liest die Bytes nach der GATT-Spezifikation. Flags im ersten Byte: Bit 0 = Puls als 16-Bit-Wert (sonst 8 Bit),
  /// Bit 2 = Hautkontakt wird gemeldet, Bit 1 = Kontakt besteht, Bit 3 = Energie folgt (16 Bit), Bit 4 = RR-Intervalle
  /// folgen (je 16 Bit). Alle Werte sind little-endian. `null`, wenn die Daten kürzer sind als die Flags ankündigen.
  static HeartRateMeasurement? parse(List<int> bytes) {
    if (bytes.length < 2) return null;
    final data = [for (final byte in bytes) byte & 0xFF];
    final flags = data[0];
    var index = 1;
    int? uint16() {
      if (index + 1 >= data.length) return null;
      final value = data[index] | data[index + 1] << 8;
      index += 2;
      return value;
    }

    final int beatsPerMinute;
    if (flags & 0x01 != 0) {
      final value = uint16();
      if (value == null) return null;
      beatsPerMinute = value;
    } else {
      beatsPerMinute = data[index];
      index += 1;
    }
    final contact = flags & 0x04 != 0 ? flags & 0x02 != 0 : null;
    int? energy;
    if (flags & 0x08 != 0) {
      energy = uint16();
      if (energy == null) return null;
    }
    final intervals = <double>[];
    if (flags & 0x10 != 0) {
      for (var value = uint16(); value != null; value = uint16()) {
        intervals.add(value * 1000 / 1024);
      }
    }
    return HeartRateMeasurement(
      beatsPerMinute: beatsPerMinute,
      sensorContact: contact,
      energyExpendedKilojoules: energy,
      rrIntervalsMilliseconds: intervals,
    );
  }
}

/// Zone des Live-Pulses nach Prozent der maximalen Herzfrequenz – wie die Standardzonen der Garmin-Uhren
/// (Zone 1 ab 50 %, dann je 10 Prozentpunkte). Die schwellenbasierten Coach-Zonen (`HeartRateZoneCalculator`) brauchen
/// die Aktivitäten der letzten Monate; für die Anzeige während einer Einheit genügt die einfache Einteilung.
abstract final class LiveHeartRateZone {
  /// Untergrenzen der Zonen 1–5 in Prozent der maximalen Herzfrequenz.
  static const floorsPercent = [50, 60, 70, 80, 90];

  /// Zone 1–5; 0 = unter Zone 1 (Ruhe, Satzpause im Sitzen); `null` ohne maximale Herzfrequenz.
  static int? zone(int beatsPerMinute, int? maxHeartRate) {
    if (maxHeartRate == null || maxHeartRate <= 0) return null;
    final percent = beatsPerMinute * 100 / maxHeartRate;
    var zone = 0;
    for (final floor in floorsPercent) {
      if (percent >= floor) zone += 1;
    }
    return zone;
  }

  /// Bereich der Zone [zone] (1–5) in bpm: von ihrer Untergrenze bis unter die nächste (Zone 5 bis zum Maximum).
  static ({int low, int high}) range(int zone, int maxHeartRate) {
    final index = zone.clamp(1, 5) - 1;
    final low = (maxHeartRate * floorsPercent[index] / 100).ceil();
    final high = index + 1 < floorsPercent.length
        ? (maxHeartRate * floorsPercent[index + 1] / 100).ceil() - 1
        : maxHeartRate;
    return (low: low, high: high);
  }
}

/// Gekoppelter Pulssender. Gerätestand, nicht in der Sicherung: Die Kennung vergibt das Betriebssystem je Telefon,
/// auf einem anderen Gerät passt sie nicht.
final class PairedHeartRateSensor {
  const PairedHeartRateSensor({required this.id, required this.name});

  final String id;
  final String name;

  /// Anzeigename, wenn der Sender keinen meldet.
  static String get unnamed => tr('Pulssender');

  Map<String, Object?> toJson() => {'id': id, 'name': name};

  static PairedHeartRateSensor? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final name = json['name'];
    if (id is! String || id.isEmpty) return null;
    return PairedHeartRateSensor(id: id, name: name is String && name.trim().isNotEmpty ? name : unnamed);
  }

  @override
  bool operator ==(Object other) => other is PairedHeartRateSensor && other.id == id && other.name == name;

  @override
  int get hashCode => Object.hash(id, name);
}

/// Pause nach Puls (Verbesserung 22): Die Satzpause endet, sobald der Puls lange genug unter einer Schwelle liegt –
/// frühestens nach [minimumRest]; die eingestellte Zeit bleibt die Obergrenze. Eine Instanz je Pause.
final class HeartRateRestWatch {
  HeartRateRestWatch({required this.threshold, required this.restStart});

  /// Puls in bpm, ab dem (einschließlich) die Pause als erholt gilt.
  final int threshold;

  /// Beginn der Pause.
  final DateTime restStart;

  /// Kürzeste Pause: Direkt nach dem Satz liegt der Puls oft noch niedrig, bevor er nachzieht.
  static const minimumRest = Duration(seconds: 30);

  /// So lange muss der Puls ununterbrochen unter der Schwelle liegen; ein einzelner Messwert genügt nicht.
  static const steadyFor = Duration(seconds: 3);

  /// Schwelle ohne eigenen Wert: 60 % der maximalen Herzfrequenz (Untergrenze von Zone 2), auf 5 bpm gerundet.
  static const automaticPercent = 60;

  /// Schwelle ohne eigenen Wert und ohne maximale Herzfrequenz.
  static const fallbackThreshold = 110;

  /// Wählbare eigene Schwellen.
  static const options = [90, 95, 100, 105, 110, 115, 120, 125, 130, 135, 140, 145, 150];

  /// Eigener Wert, sonst automatisch aus der maximalen Herzfrequenz.
  static int thresholdFor({int? own, int? maxHeartRate}) {
    if (own != null && own > 0) return own;
    if (maxHeartRate != null && maxHeartRate > 0) return (maxHeartRate * automaticPercent / 100 / 5).round() * 5;
    return fallbackThreshold;
  }

  DateTime? _belowSince;

  /// Neuer Puls während der Pause; `true`, sobald die Pause nach Puls enden darf.
  bool add(int beatsPerMinute, DateTime at) {
    if (beatsPerMinute > threshold) {
      _belowSince = null;
      return false;
    }
    final since = _belowSince ??= at;
    return at.difference(restStart) >= minimumRest && at.difference(since) >= steadyFor;
  }

  /// Kein gültiger Puls (Verbindung weg, kein Hautkontakt): erneut abwarten.
  void interrupt() => _belowSince = null;
}

/// Puls für den Sperrbildschirm (Verbesserung 21): Live-Aktivität und Mitteilung werden nicht bei jedem Schlag neu
/// gezeichnet (Akku; iOS drosselt häufige Aktualisierungen). Ein neuer Wert erscheint höchstens alle [interval] und nur
/// bei einer Änderung um mindestens [minimumChange] bpm oder einem Wechsel der Zone; fällt der Puls weg, sofort.
final class LockScreenPulse {
  static const interval = Duration(seconds: 5);
  static const minimumChange = 2;

  ({int bpm, int? zone})? _shown;
  DateTime? _shownAt;

  /// Was gerade angezeigt wird.
  ({int bpm, int? zone})? get shown => _shown;

  /// Neuer Stand vom Pulssender ([bpm] `null` = kein gültiger Puls); Ergebnis: was angezeigt werden soll.
  ({int bpm, int? zone})? update(int? bpm, {int? zone, required DateTime now}) {
    if (bpm == null) {
      _shown = null;
      _shownAt = null;
      return null;
    }
    final shown = _shown;
    final at = _shownAt;
    final due = shown == null || at == null || now.difference(at) >= interval;
    final changed = shown == null || (bpm - shown.bpm).abs() >= minimumChange || zone != shown.zone;
    if (due && changed) {
      _shown = (bpm: bpm, zone: zone);
      _shownAt = now;
    }
    return _shown;
  }
}
