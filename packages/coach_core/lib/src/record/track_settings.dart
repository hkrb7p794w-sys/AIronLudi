import '../l10n/l10n.dart';
import '../units/units.dart';
import '../util/enum_codec.dart';
import 'track_sport.dart';
import 'track_workout.dart';

/// Was die Ansage je Runde enthält (die Distanz kommt immer).
enum TrackCueField implements RawEnum {
  time('time', 'Gesamtzeit'),
  lapPace('lapPace', 'Pace bzw. Tempo der Runde'),
  averagePace('averagePace', 'Durchschnitt'),
  heartRate('heartRate', 'Puls');

  const TrackCueField(this.rawValue, this._label);

  @override
  final String rawValue;
  final String _label;
  String get label => tr(_label);
}

/// Einstellungen der Aufzeichnung (Schlüssel `record.settings`). Rundenlänge je Sportart, alles andere gemeinsam.
final class TrackSettings {
  const TrackSettings({
    this.sport = TrackSport.run,
    this.laps = const {},
    this.voice = true,
    this.cueMinutes,
    this.fields = defaultFields,
    this.autoPause = true,
    this.keepScreenOn = false,
    this.liveActivity = true,
    this.countdown = true,
    this.showsMap = true,
    this.intervals = const TrackIntervals(),
  });

  static const defaultFields = {TrackCueField.time, TrackCueField.lapPace};

  /// Zeitansagen in Minuten zur Wahl.
  static const minuteChoices = [5, 10, 15, 30];

  /// Zuletzt gewählt.
  final TrackSport sport;

  /// Rundenlänge in Metern je Sportart; 0 = keine automatischen Runden, fehlt = Vorgabe.
  final Map<TrackSport, int> laps;

  /// Ansagen an.
  final bool voice;

  /// Zusätzlich alle so viele Minuten; `null` = aus.
  final int? cueMinutes;
  final Set<TrackCueField> fields;
  final bool autoPause;
  final bool keepScreenOn;

  /// Auf dem Sperrbildschirm zeigen.
  final bool liveActivity;

  /// Vor dem Start drei Sekunden herunterzählen.
  final bool countdown;

  /// Unterwegs die Karte; sonst Strecke, Zeit und Pace groß.
  final bool showsMap;

  /// Zuletzt eingestellte Intervalle.
  final TrackIntervals intervals;

  /// Gewählte Rundenlänge: 1000 steht für einen Kilometer bzw. eine Meile, 0 für „nur von Hand“.
  int lapChoice(TrackSport sport) => laps[sport] ?? sport.defaultLap;

  /// Rundenlänge in Metern; `null` = nur von Hand.
  int? lapMeters(TrackSport sport) => switch (lapChoice(sport)) {
    0 => null,
    final meters => (meters / 1000 * Units.splitMeters).round(),
  };

  TrackSettings copyWith({
    TrackSport? sport,
    Map<TrackSport, int>? laps,
    bool? voice,
    int? Function()? cueMinutes,
    Set<TrackCueField>? fields,
    bool? autoPause,
    bool? keepScreenOn,
    bool? liveActivity,
    bool? countdown,
    bool? showsMap,
    TrackIntervals? intervals,
  }) => TrackSettings(
    sport: sport ?? this.sport,
    laps: laps ?? this.laps,
    voice: voice ?? this.voice,
    cueMinutes: cueMinutes == null ? this.cueMinutes : cueMinutes(),
    fields: fields ?? this.fields,
    autoPause: autoPause ?? this.autoPause,
    keepScreenOn: keepScreenOn ?? this.keepScreenOn,
    liveActivity: liveActivity ?? this.liveActivity,
    countdown: countdown ?? this.countdown,
    showsMap: showsMap ?? this.showsMap,
    intervals: intervals ?? this.intervals,
  );

  TrackSettings withLap(TrackSport sport, int? meters) => copyWith(laps: {...laps, sport: meters ?? 0});

  Map<String, Object?> toJson() => {
    'sport': sport.rawValue,
    'laps': {for (final MapEntry(:key, :value) in laps.entries) key.rawValue: value},
    'voice': voice,
    'cueMinutes': ?cueMinutes,
    'fields': [for (final field in fields) field.rawValue],
    'autoPause': autoPause,
    'keepScreenOn': keepScreenOn,
    'liveActivity': liveActivity,
    'countdown': countdown,
    'showsMap': showsMap,
    'intervals': intervals.toJson(),
  };

  static TrackSettings fromJson(Object? json) {
    if (json is! Map) return const TrackSettings();
    bool flag(String key, {required bool fallback}) => json[key] is bool ? json[key] as bool : fallback;
    final laps = json['laps'];
    final minutes = json['cueMinutes'];
    final fields = json['fields'];
    return TrackSettings(
      sport: enumFromRaw(TrackSport.values, json['sport']) ?? TrackSport.run,
      laps: {
        if (laps is Map)
          for (final sport in TrackSport.values)
            if (laps[sport.rawValue] case final int meters when meters == 0 || sport.lapChoices.contains(meters))
              sport: meters,
      },
      voice: flag('voice', fallback: true),
      cueMinutes: minutes is int && minuteChoices.contains(minutes) ? minutes : null,
      fields: fields is List ? {for (final field in fields) ?enumFromRaw(TrackCueField.values, field)} : defaultFields,
      autoPause: flag('autoPause', fallback: true),
      keepScreenOn: flag('keepScreenOn', fallback: false),
      liveActivity: flag('liveActivity', fallback: true),
      countdown: flag('countdown', fallback: true),
      showsMap: flag('showsMap', fallback: true),
      intervals: TrackIntervals.fromJson(json['intervals']),
    );
  }
}

/// Ziel einer Aufzeichnung: Kilometer oder Minuten (höchstens eines).
final class TrackGoal {
  const TrackGoal.distance(double this.meters) : seconds = null;
  const TrackGoal.time(int this.seconds) : meters = null;

  final double? meters;
  final int? seconds;

  /// Voraussichtlich noch so viele Sekunden bei [speed] m/s; `null` ohne Tempo.
  double? remainingSeconds({required double meters, required int seconds, required double speed}) {
    if (this.seconds case final target?) return (target - seconds).clamp(0, target).toDouble();
    return speed < 0.3 ? null : (this.meters! - meters).clamp(0, this.meters!) / speed;
  }

  double progress({required double meters, required int seconds}) {
    final share = this.meters != null ? meters / this.meters! : seconds / this.seconds!;
    return share.clamp(0.0, 1.0);
  }

  @override
  bool operator ==(Object other) => other is TrackGoal && other.meters == meters && other.seconds == seconds;

  @override
  int get hashCode => Object.hash(meters, seconds);
}
