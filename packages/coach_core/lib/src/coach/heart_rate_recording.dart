import 'dart:math' as math;

import '../util/swift_date.dart';
import 'live_heart_rate.dart';

/// Puls einer Gym-Einheit vom Pulssender, beim Beenden zusammengefasst und mit der Einheit gespeichert.
///
/// Alle Werte sind zeitgewichtet: Sender schicken etwa einmal je Sekunde, aber nicht gleichmäßig; ein Wert zählt bis
/// zum nächsten, höchstens [HeartRateRecorder.maxGap] lang.
final class HeartRateSummary {
  const HeartRateSummary({
    required this.averageBpm,
    required this.maximumBpm,
    required this.seconds,
    this.maxHeartRate,
    this.zoneSeconds = const [],
    this.minutes = const [],
  });

  /// Durchschnitt über die gemessene Zeit.
  final int averageBpm;

  /// Höchster gemessener Wert.
  final int maximumBpm;

  /// Gemessene Zeit in Sekunden (ohne Lücken, in denen der Sender nichts geschickt hat).
  final int seconds;

  /// Maximale Herzfrequenz, mit der die Zonen berechnet wurden; `null` = keine Zonen.
  final int? maxHeartRate;

  /// Sekunden je Zone: Index 0 = unter Zone 1, 1–5 = Zone 1–5 ([LiveHeartRateZone]); leer ohne [maxHeartRate].
  final List<int> zoneSeconds;

  /// Durchschnitt je Minute ab Beginn der Einheit; `null` = in dieser Minute weniger als
  /// [HeartRateRecorder.minuteMinimum] gemessen.
  final List<int?> minutes;

  /// Anteile der Zonen 1–5 an der Zeit in Zonen (wie der Zonenbalken einer Aktivität); `null` ohne Zonen oder ohne
  /// Zeit in einer Zone.
  List<double>? get zoneShares {
    if (zoneSeconds.length != 6) return null;
    final inZones = zoneSeconds.skip(1).fold(0, (sum, value) => sum + value);
    if (inZones <= 0) return null;
    return [for (final value in zoneSeconds.skip(1)) value / inZones];
  }

  /// Zeit unter Zone 1 (Satzpausen, Sitzen) in Sekunden; 0 ohne Zonen.
  int get belowZoneSeconds => zoneSeconds.length == 6 ? zoneSeconds.first : 0;

  /// Minutenwerte mit Zeitpunkt (Mitte der Minute) für Health.
  List<({DateTime at, int bpm})> samples(DateTime start) => [
    for (final (index, bpm) in minutes.indexed)
      if (bpm != null) (at: start.add(Duration(minutes: index, seconds: 30)), bpm: bpm),
  ];

  Map<String, Object?> toJson() => {
    'averageBpm': averageBpm,
    'maximumBpm': maximumBpm,
    'seconds': seconds,
    'maxHeartRate': ?maxHeartRate,
    if (zoneSeconds.isNotEmpty) 'zoneSeconds': zoneSeconds,
    if (minutes.isNotEmpty) 'minutes': minutes,
  };

  /// `null` bei unlesbaren Daten; die Einheit bleibt dann ohne Puls lesbar.
  static HeartRateSummary? fromJson(Object? json) {
    if (json is! Map) return null;
    final average = json['averageBpm'];
    final maximum = json['maximumBpm'];
    final seconds = json['seconds'];
    if (average is! int || maximum is! int || seconds is! int) return null;
    final maxHeartRate = json['maxHeartRate'];
    final rawZones = json['zoneSeconds'];
    final zones = rawZones is List && rawZones.length == 6 && rawZones.every((value) => value is int)
        ? rawZones.cast<int>().toList()
        : const <int>[];
    final rawMinutes = json['minutes'];
    final minutes = rawMinutes is List && rawMinutes.every((value) => value == null || value is int)
        ? rawMinutes.cast<int?>().toList()
        : const <int?>[];
    return HeartRateSummary(
      averageBpm: average,
      maximumBpm: maximum,
      seconds: seconds,
      maxHeartRate: maxHeartRate is int && zones.isNotEmpty ? maxHeartRate : null,
      zoneSeconds: zones,
      minutes: minutes,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is HeartRateSummary &&
      other.averageBpm == averageBpm &&
      other.maximumBpm == maximumBpm &&
      other.seconds == seconds &&
      other.maxHeartRate == maxHeartRate &&
      _listEquals(other.zoneSeconds, zoneSeconds) &&
      _listEquals(other.minutes, minutes);

  @override
  int get hashCode =>
      Object.hash(averageBpm, maximumBpm, seconds, maxHeartRate, Object.hashAll(zoneSeconds), Object.hashAll(minutes));

  @override
  String toString() => 'HeartRateSummary(Ø $averageBpm, max $maximumBpm, ${seconds}s)';
}

bool _listEquals<T>(List<T> a, List<T> b) {
  if (a.length != b.length) return false;
  for (var index = 0; index < a.length; index++) {
    if (a[index] != b[index]) return false;
  }
  return true;
}

/// Sammelt den Puls während einer Einheit. Speichert keine Einzelwerte, sondern Zeit je Schlagzahl (für Durchschnitt
/// und Zonen, die erst beim Beenden mit der dann gültigen maximalen Herzfrequenz berechnet werden) und Summen je
/// Minute. So bleibt der Zwischenstand auch bei zwei Stunden klein genug, um ihn laufend zu sichern.
final class HeartRateRecorder {
  HeartRateRecorder({required this.sessionId, required this.start});

  /// Einheit, zu der die Werte gehören; ein Zwischenstand einer anderen Einheit wird verworfen.
  final String sessionId;

  /// Beginn der Einheit: Minute 0 der Minutenwerte.
  final DateTime start;

  /// Längste Zeit, die ein Wert gilt: Danach hat der Sender ausgesetzt (Gurt abgelegt, außer Reichweite).
  static const maxGap = Duration(seconds: 5);

  /// Gilt ein Wert ohne Nachfolger (letzter Wert, Verbindung verloren): eine Sekunde, wie ein Sender ihn schickt.
  static const lastSampleWeight = Duration(seconds: 1);

  /// Weniger gemessene Zeit ergibt keine Zusammenfassung.
  static const minimumRecorded = Duration(minutes: 1);

  /// Minuten mit weniger gemessener Zeit bleiben in [HeartRateSummary.minutes] leer.
  static const minuteMinimum = Duration(seconds: 10);

  /// Millisekunden je Schlagzahl.
  final Map<int, int> _millisByBpm = {};

  /// Je Minute ab [start]: Summe aus Schlagzahl × Millisekunden und gemessene Millisekunden.
  final Map<int, ({int weighted, int millis})> _minutes = {};

  int _maximum = 0;
  int? _lastBpm;
  DateTime? _lastAt;

  bool get isEmpty => _millisByBpm.isEmpty && _lastBpm == null;

  /// Ein Wert läuft gerade (seit dem letzten [add] kein [pause]).
  bool get isMeasuring => _lastBpm != null;

  /// Gemessene Zeit bis zum letzten Wert.
  Duration get recorded => Duration(milliseconds: _millisByBpm.values.fold(0, (sum, value) => sum + value));

  /// Neuer Wert vom Sender. Werte vor dem Beginn oder älter als der letzte werden ignoriert.
  void add(int beatsPerMinute, DateTime at) {
    if (at.isBefore(start)) return;
    if (_lastAt case final last? when at.isBefore(last)) return;
    _creditPending(until: at, cap: maxGap);
    _lastBpm = beatsPerMinute;
    _lastAt = at;
    _maximum = math.max(_maximum, beatsPerMinute);
  }

  /// Der Sender liefert gerade nichts (Verbindung verloren, kein Hautkontakt): Der letzte Wert zählt bis [at],
  /// höchstens [lastSampleWeight] – wann der Sender aufgehört hat, ist unbekannt.
  void pause(DateTime at) {
    _creditPending(until: at, cap: lastSampleWeight);
    _lastBpm = null;
    _lastAt = null;
  }

  /// Zusammenfassung mit den Zonen zu [maxHeartRate]; `null` bei weniger als [minimumRecorded]. Ändert den
  /// Zwischenstand nicht.
  HeartRateSummary? summary({int? maxHeartRate}) {
    final byBpm = Map.of(_millisByBpm);
    final minutes = Map.of(_minutes);
    if ((_lastBpm, _lastAt) case (final bpm?, final at?)) {
      _credit(byBpm, minutes, bpm, at, lastSampleWeight.inMilliseconds);
    }
    final total = byBpm.values.fold(0, (sum, value) => sum + value);
    if (total < minimumRecorded.inMilliseconds) return null;
    final weighted = byBpm.entries.fold(0, (sum, entry) => sum + entry.key * entry.value);

    var zoneSeconds = const <int>[];
    final validMax = maxHeartRate != null && maxHeartRate > 0 ? maxHeartRate : null;
    if (validMax != null) {
      final millis = List.filled(6, 0);
      for (final MapEntry(key: bpm, value: ms) in byBpm.entries) {
        millis[LiveHeartRateZone.zone(bpm, validMax)!] += ms;
      }
      zoneSeconds = [for (final ms in millis) (ms / 1000).round()];
    }

    final lastMinute = minutes.keys.fold(0, math.max);
    return HeartRateSummary(
      averageBpm: (weighted / total).round(),
      maximumBpm: _maximum,
      seconds: (total / 1000).round(),
      maxHeartRate: validMax,
      zoneSeconds: zoneSeconds,
      minutes: [
        for (var minute = 0; minute <= lastMinute; minute++)
          switch (minutes[minute]) {
            final bucket? when bucket.millis >= minuteMinimum.inMilliseconds =>
              (bucket.weighted / bucket.millis).round(),
            _ => null,
          },
      ],
    );
  }

  void _creditPending({required DateTime until, required Duration cap}) {
    final (bpm, at) = (_lastBpm, _lastAt);
    if (bpm == null || at == null) return;
    final gap = until.difference(at).inMilliseconds;
    if (gap <= 0) return;
    _credit(_millisByBpm, _minutes, bpm, at, math.min(gap, cap.inMilliseconds));
  }

  /// Rechnet [millis] ab [at] der Schlagzahl zu; über eine Minutengrenze hinweg anteilig beiden Minuten.
  void _credit(Map<int, int> byBpm, Map<int, ({int weighted, int millis})> minutes, int bpm, DateTime at, int millis) {
    byBpm[bpm] = (byBpm[bpm] ?? 0) + millis;
    var offset = at.difference(start).inMilliseconds;
    var remaining = millis;
    while (remaining > 0) {
      final minute = offset ~/ 60000;
      final part = math.min(remaining, (minute + 1) * 60000 - offset);
      final bucket = minutes[minute];
      minutes[minute] = (weighted: (bucket?.weighted ?? 0) + bpm * part, millis: (bucket?.millis ?? 0) + part);
      offset += part;
      remaining -= part;
    }
  }

  /// Zwischenstand zum Sichern während der Einheit (Gerätestand, nicht in der Sicherung).
  Map<String, Object?> toJson() => {
    'sessionId': sessionId,
    'start': swiftDateToJson(start),
    'maximum': _maximum,
    'byBpm': [
      for (final MapEntry(:key, :value) in _millisByBpm.entries) [key, value],
    ],
    'minutes': [
      for (final MapEntry(:key, :value) in _minutes.entries) [key, value.weighted, value.millis],
    ],
  };

  /// Liest einen Zwischenstand; der letzte Wert fehlt darin absichtlich, weil nach einem Neustart unklar ist, wie
  /// lange er galt.
  static HeartRateRecorder? fromJson(Object? json) {
    if (json is! Map) return null;
    final sessionId = json['sessionId'];
    final start = swiftDateFromJson(json['start']);
    final maximum = json['maximum'];
    final byBpm = json['byBpm'];
    final minutes = json['minutes'];
    if (sessionId is! String || start == null || maximum is! int || byBpm is! List || minutes is! List) return null;
    final recorder = HeartRateRecorder(sessionId: sessionId, start: start).._maximum = maximum;
    for (final entry in byBpm) {
      if (entry case [final int bpm, final int millis]) {
        recorder._millisByBpm[bpm] = millis;
      } else {
        return null;
      }
    }
    for (final entry in minutes) {
      if (entry case [final int minute, final int weighted, final int millis]) {
        recorder._minutes[minute] = (weighted: weighted, millis: millis);
      } else {
        return null;
      }
    }
    return recorder;
  }
}
