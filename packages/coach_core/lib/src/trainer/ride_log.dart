/// Zwischenstand einer laufenden Fahrt als Textzeilen: zuerst der Kopf, dann je Messwert eine Zeile. Zeilen werden nur
/// angehängt; bricht die App mitten im Schreiben ab, fehlt höchstens die letzte.
library;

import 'dart:convert';

import '../garmin/garmin_workout.dart';
import '../l10n/l10n.dart';
import '../record/track_sport.dart';
import '../util/enum_codec.dart';
import 'ride_recording.dart';
import 'ride_summary.dart';

abstract final class RideLogFormat {
  static const version = 1;

  /// [sport] und [weight] nur bei einer Aufzeichnung unterwegs.
  static String header({
    required String title,
    required bool route,
    List<RideLapMark> laps = const [],
    int? ftp,
    TrackSport? sport,
    double? weight,
    String? routeID,
  }) => jsonEncode({
    'v': version,
    'title': title,
    'route': route,
    'ftp': ?ftp,
    'sport': ?sport?.rawValue,
    'weight': ?weight,
    'routeID': ?routeID,
    'laps': [
      for (final lap in laps) [lap.start, lap.kind?.name],
    ],
  });

  /// Runde, die erst unterwegs entsteht: Index des ersten Messwerts.
  static String lap(int start, {WorkoutStepKind? kind}) => jsonEncode({'lap': start, 'kind': ?kind?.name});

  /// Route, der die Aufzeichnung folgt, aus der Kopfzeile.
  static String? routeID(String? header) => switch (_decode(header)) {
    {'routeID': final String id} => id,
    _ => null,
  };

  /// Messwert mit Uhrzeit (ohne Uhrzeit gehört er nicht in die Aufzeichnung).
  static String line(RideSample sample) => jsonEncode([
    sample.time?.millisecondsSinceEpoch,
    sample.power,
    sample.cadence,
    sample.heartRate,
    sample.speed,
    sample.distance,
    sample.latitude,
    sample.longitude,
    sample.altitude,
  ]);

  /// Aufzeichnung aus den Zeilen; `null` ohne lesbaren Kopf oder ohne Messwerte. Unlesbare Zeilen fallen weg.
  static RideRecording? parse(Iterable<String> lines) {
    final Map<Object?, Object?> head;
    switch (_decode(lines.firstOrNull)) {
      case final Map<Object?, Object?> json when json['v'] == version:
        head = json;
      default:
        return null;
    }
    double? number(Object? value) => value is num ? value.toDouble() : null;
    int? whole(Object? value) => value is num ? value.toInt() : null;
    final samples = <RideSample>[];
    final marks = <RideLapMark>[];
    for (final line in lines.skip(1)) {
      final json = _decode(line);
      if (json case {'lap': final int start}) {
        marks.add((start: start, kind: _kind((json as Map)['kind'])));
      }
      if (json is! List || json.length < 9) continue;
      final time = whole(json[0]);
      if (time == null) continue;
      samples.add(
        RideSample(
          time: DateTime.fromMillisecondsSinceEpoch(time),
          power: whole(json[1]),
          cadence: number(json[2]),
          heartRate: whole(json[3]),
          speed: number(json[4]) ?? 0,
          distance: number(json[5]) ?? 0,
          latitude: number(json[6]),
          longitude: number(json[7]),
          altitude: number(json[8]),
        ),
      );
    }
    if (samples.isEmpty) return null;
    final laps = head['laps'];
    return RideRecording(
      title: head['title'] is String ? head['title']! as String : tr('Fahrt (AIronQuads)'),
      route: head['route'] == true,
      ftp: whole(head['ftp']),
      sport: enumFromRaw(TrackSport.values, head['sport']),
      weight: number(head['weight']),
      samples: samples,
      laps: [
        if (laps is List)
          for (final lap in laps)
            if (lap is List && lap.length == 2 && lap[0] is int) (start: lap[0] as int, kind: _kind(lap[1])),
        ...marks,
      ],
    );
  }

  static WorkoutStepKind? _kind(Object? name) => WorkoutStepKind.values.where((kind) => kind.name == name).firstOrNull;

  static Object? _decode(String? line) {
    if (line == null || line.isEmpty) return null;
    try {
      return jsonDecode(line);
    } on FormatException {
      return null;
    }
  }
}
