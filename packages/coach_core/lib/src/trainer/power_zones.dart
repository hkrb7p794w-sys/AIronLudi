/// Leistungszonen nach Anteil der FTP (sieben Zonen nach Coggan) für das Leistungsband in AIronQuads.
library;

import 'dart:math' as math;

import '../l10n/l10n.dart';
import 'ride_summary.dart';

abstract final class PowerZones {
  static const count = 7;

  /// Obergrenze der Zonen 1–6 als Anteil der FTP; darüber Zone 7.
  static const upper = [0.55, 0.75, 0.90, 1.05, 1.20, 1.50];

  static const names = ['Erholung', 'Grundlage', 'Tempo', 'Schwelle', 'VO2max', 'Anaerob', 'Sprint'];

  /// Zone 1–7 für [watts].
  static int zone(num watts, int ftp) {
    if (ftp <= 0) return 1;
    final share = watts / ftp;
    final index = upper.indexWhere((limit) => share <= limit);
    return index < 0 ? count : index + 1;
  }

  static String name(int zone) => zoneWord(names[zone.clamp(1, count) - 1]);

  static String zoneWord(String name) => switch (name) {
    'Grundlage' => L10n.pick(german: name, english: 'Endurance'),
    'Tempo' => name,
    _ => tr(name),
  };
}

/// Verlauf der letzten Minuten als Balken.
abstract final class PowerBand {
  /// Zeitraum und Dauer eines Balkens in Sekunden.
  static const seconds = 300;
  static const barSeconds = 5;
  static const bars = seconds ~/ barSeconds;

  /// Mittlere Watt je Balken, der neueste zuletzt; `null` ohne Messwert. Die Grenzen liegen fest auf der Fahrzeit,
  /// damit ein Balken seine Höhe behält, während das Band weiterläuft.
  static List<int?> of(List<RideSample> samples) {
    if (samples.isEmpty) return const [];
    final last = (samples.length - 1) ~/ barSeconds;
    final first = math.max(0, last - bars + 1);
    return [for (var bar = first; bar <= last; bar++) _average(samples, bar * barSeconds)];
  }

  static int? _average(List<RideSample> samples, int from) {
    var sum = 0;
    var values = 0;
    for (var index = from; index < math.min(from + barSeconds, samples.length); index++) {
      if (samples[index].power case final power?) {
        sum += power;
        values += 1;
      }
    }
    return values == 0 ? null : (sum / values).round();
  }
}
