/// Workout im Squad (Auftrag vom 14.12.2026, Punkt 5): alle fahren dieselbe Einheit, jede Person nach ihrer eigenen
/// FTP. Der Worker (`worker/src/squads.ts`) bekommt die Abschnitte in Promille der FTP von wem den Squad erstellt.
library;

import 'dart:math' as math;

import '../coach/live_heart_rate.dart';
import '../garmin/garmin_workout.dart';
import '../l10n/l10n.dart';
import 'trainer_workout.dart';

/// Ein Workout, wie es im Squad gespeichert ist.
final class SquadWorkout {
  const SquadWorkout({required this.title, required this.segments, this.erg = true});

  /// Höchstens so viele Abschnitte und so lang insgesamt (wie im Worker).
  static const maxSegments = 500;
  static const maxSeconds = 12 * 3600;

  final String title;

  /// Auf einer Strecke im ERG (sonst bestimmt die Steigung den Widerstand); ohne Strecke immer ERG.
  final bool erg;
  final List<SquadSegment> segments;

  int get totalSeconds => segments.fold(0, (sum, segment) => sum + segment.seconds);

  /// Aus einer Einheit mit den Watt aus [ftp]; Pulsbereiche werden mit [maxHeartRate] zur Zone, damit sie bei allen
  /// zum eigenen Puls passen. Mehr als [maxSegments] Abschnitte bzw. [maxSeconds] fallen weg; ein
  /// Abschnitt darüber hinaus (offene Dauer) wird auf den Rest gekürzt.
  static SquadWorkout from(TrainerWorkout workout, {required int ftp, int? maxHeartRate, bool erg = true}) {
    int permille(int watts) => ftp <= 0 ? 0 : (watts / ftp * 1000).round().clamp(0, 3000);
    final segments = <SquadSegment>[];
    var total = 0;
    for (final segment in workout.segments) {
      if (segments.length == maxSegments || total == maxSeconds) break;
      final seconds = math.min(segment.seconds, maxSeconds - total);
      total += seconds;
      final heartRate = segment.heartRate;
      segments.add(
        SquadSegment(
          seconds: seconds,
          start: permille(segment.startWatts),
          end: permille(segment.endWatts),
          kind: segment.kind,
          label: segment.label,
          cadence: segment.cadence?.clamp(30, 150),
          zone: heartRate == null || maxHeartRate == null
              ? null
              : LiveHeartRateZone.zone(((heartRate.low + heartRate.high) / 2).round(), maxHeartRate),
        ),
      );
    }
    return SquadWorkout(title: workout.title, segments: segments, erg: erg);
  }

  /// Zum Fahren mit der eigenen [ftp]; Pulszonen bekommen mit [maxHeartRate] ihren Bereich in bpm.
  TrainerWorkout toTrainer({required int ftp, int? maxHeartRate}) {
    int watts(int permille) => (permille * ftp / 1000).round();
    return TrainerWorkout(
      title: title,
      segments: [
        for (final segment in segments)
          TrainerSegment(
            seconds: segment.seconds,
            startWatts: watts(segment.start),
            endWatts: watts(segment.end),
            kind: segment.kind,
            label: segment.label,
            cadence: segment.cadence,
            target: segment.targetLabel,
            heartRate: switch ((segment.zone, maxHeartRate)) {
              (final zone?, final max?) when zone >= 1 => LiveHeartRateZone.range(zone, max),
              _ => null,
            },
          ),
      ],
    );
  }

  Map<String, Object?> toJson() => {
    'title': title,
    'erg': erg,
    'segments': [for (final segment in segments) segment.toJson()],
  };

  /// `null` bei unlesbaren Daten (wie der Worker prüft).
  static SquadWorkout? fromJson(Object? json) {
    if (json is! Map || json['segments'] is! List) return null;
    final raw = json['segments'] as List;
    if (raw.isEmpty || raw.length > maxSegments) return null;
    final segments = [for (final item in raw) SquadSegment.fromJson(item)];
    if (segments.contains(null)) return null;
    final title = json['title'];
    return SquadWorkout(
      title: title is String && title.trim().isNotEmpty ? title.trim() : 'Workout',
      erg: json['erg'] != false,
      segments: segments.nonNulls.toList(),
    );
  }
}

/// Abschnitt im Squad: Start und Ende in Promille der FTP, Pulszone 1–5 statt bpm.
final class SquadSegment {
  const SquadSegment({
    required this.seconds,
    required this.start,
    required this.end,
    required this.kind,
    this.label = '',
    this.cadence,
    this.zone,
  });

  final int seconds;
  final int start;
  final int end;
  final WorkoutStepKind kind;
  final String label;
  final int? cadence;
  final int? zone;

  /// Vorgabe wie in eigenen Workouts: „88 % FTP“, „45–75 % FTP“ bzw. „Zone 2“.
  String get targetLabel {
    if (zone case final zone? when zone >= 1) return tr('Zone {0}', [zone]);
    final (from, to) = ((start / 10).round(), (end / 10).round());
    return from == to ? '$from % FTP' : '$from–$to % FTP';
  }

  Map<String, Object?> toJson() => {
    's': seconds,
    'a': start,
    if (end != start) 'b': end,
    'k': kind.name,
    if (label.trim().isNotEmpty) 'l': label.trim(),
    'c': ?cadence,
    if (zone case final zone? when zone >= 1) 'z': zone,
  };

  static SquadSegment? fromJson(Object? json) {
    if (json is! Map) return null;
    final (seconds, start, end, kind) = (json['s'], json['a'], json['b'] ?? json['a'], json['k']);
    final stepKind = WorkoutStepKind.values.where((value) => value.name == kind).firstOrNull;
    if (seconds is! int || start is! int || end is! int || stepKind == null || seconds <= 0) return null;
    final (label, cadence, zone) = (json['l'], json['c'], json['z']);
    return SquadSegment(
      seconds: seconds.clamp(1, SquadWorkout.maxSeconds),
      start: start.clamp(0, 3000),
      end: end.clamp(0, 3000),
      kind: stepKind,
      label: label is String ? label : '',
      cadence: cadence is int ? cadence.clamp(30, 150) : null,
      zone: zone is int ? zone.clamp(1, 5) : null,
    );
  }
}
