/// Leistungszonen nach Anteil der FTP und der Leistungsverlauf für die Anzeige unter der Karte (Wunsch vom 23.12.2026).
library;

import 'dart:math' as math;

/// Sechs Zonen nach Anteil der FTP.
enum PowerZone {
  recovery('Erholung', 55),
  endurance('Grundlage', 75),
  tempo('Tempo', 90),
  threshold('Schwelle', 105),
  vo2max('VO2max', 120),
  anaerobic('Anaerob', null);

  const PowerZone(this.label, this.upTo);

  final String label;

  /// Obergrenze in % der FTP (einschließlich); `null` = offen.
  final int? upTo;

  int get number => index + 1;

  static PowerZone of(num watts, int ftp) {
    if (ftp <= 0) return recovery;
    final percent = watts / ftp * 100;
    return values.firstWhere((zone) => zone.upTo == null || percent <= zone.upTo!);
  }
}

/// Ein Balken im Leistungsverlauf: mittlere Watt eines kurzen Stücks.
typedef PowerBar = ({double watts, PowerZone zone});

abstract final class PowerHistory {
  /// Gezeigter Zeitraum und Dauer je Balken in Sekunden.
  static const seconds = 600;
  static const barSeconds = 10;

  /// Balken aus den Messwerten der letzten [seconds] Sekunden ([power] je Sekunde, `null` = kein Wert), älteste zuerst.
  /// [elapsed] sind die Sekunden seit dem Start: Die Balken bleiben an ihrer Stelle, statt jede Sekunde neu zu mitteln.
  static List<PowerBar> bars(List<int?> power, {required int elapsed, required int ftp}) {
    final bars = <PowerBar>[];
    var from = 0;
    // Der erste Balken kann angeschnitten sein, damit die übrigen auf vollen 10 s liegen.
    var end = barSeconds - (elapsed - power.length) % barSeconds;
    while (from < power.length) {
      final slice = power.sublist(from, math.min(end, power.length));
      final watts = slice.fold(0, (sum, value) => sum + (value ?? 0)) / slice.length;
      bars.add((watts: watts, zone: PowerZone.of(watts, ftp)));
      from = end;
      end += barSeconds;
    }
    return bars;
  }

  /// Zone, in der die meisten Balken liegen; `null` ohne Balken.
  static PowerZone? mostly(List<PowerBar> bars) {
    if (bars.isEmpty) return null;
    final counts = <PowerZone, int>{};
    for (final bar in bars) {
      counts[bar.zone] = (counts[bar.zone] ?? 0) + 1;
    }
    return counts.entries.reduce((a, b) => b.value > a.value ? b : a).key;
  }
}

/// Für eine Fahrt mit weniger oder mehr als der eigenen FTP rechnen (müde Tage), ohne sie zu ändern.
abstract final class RideFtp {
  static const standard = 100;
  static const minimum = 70;
  static const maximum = 110;
  static const step = 5;

  static int clamp(int percent) => percent.clamp(minimum, maximum);

  static int watts(int ftp, int percent) => (ftp * clamp(percent) / 100).round();
}
