import 'dart:convert';

import '../analysis/activity_report.dart';
import '../fit/fit_decoder.dart';
import '../garmin/garmin_activity.dart';
import '../gym/exercise_library.dart';
import '../gym/gym_session.dart';
import '../routes/geo.dart';
import '../util/enum_codec.dart';
import '../util/text_prefix.dart';

/// Satz einer geteilten Krafteinheit.
final class SharedSet {
  const SharedSet({required this.reps, required this.weightKg, this.kind = SetKind.working, this.rir});

  final int reps;

  /// 0 = Körpergewicht; negativ = Unterstützung (wie `LoggedSet`).
  final double weightKg;
  final SetKind kind;
  final int? rir;

  Map<String, Object?> toJson() => {
    'reps': reps,
    'weightKg': weightKg,
    if (kind != SetKind.working) 'kind': kind.rawValue,
    'rir': ?rir,
  };

  static SharedSet? fromJson(Object? json) {
    if (json is! Map) return null;
    final reps = jsonInt(json['reps']);
    final weight = jsonDouble(json['weightKg']);
    if (reps == null || weight == null) return null;
    return SharedSet(
      reps: reps,
      weightKg: weight,
      kind: enumFromRaw(SetKind.values, json['kind']) ?? SetKind.working,
      rir: jsonInt(json['rir']),
    );
  }
}

/// Übung einer geteilten Krafteinheit mit ihren Sätzen.
final class SharedExercise {
  const SharedExercise({required this.name, required this.sets, this.timed});

  final String name;
  final List<SharedSet> sets;
  final bool? timed;

  Map<String, Object?> toJson() => {
    'name': name,
    'timed': ?timed,
    'sets': [for (final set in sets) set.toJson()],
  };

  static SharedExercise? fromJson(Object? json) {
    if (json is! Map || json['name'] is! String) return null;
    final sets = json['sets'] is List ? (json['sets'] as List).map(SharedSet.fromJson).nonNulls.toList() : null;
    if (sets == null) return null;
    final timed = json['timed'];
    return SharedExercise(name: json['name'] as String, sets: sets, timed: timed is bool ? timed : null);
  }
}

/// Alle Werte eines geteilten Trainings (seit 06.12.2026): Kennzahlen der Aufzeichnung wie in der eigenen
/// Detailansicht, die Auswertung der Uhr (Verlauf, Runden, Abschnitte), die Strecke ohne Start und Ziel und bei
/// Krafteinheiten alle Sätze. Gewicht, HRV und Schlaf gehören nicht zu einem Training und bleiben auf dem Gerät.
///
/// Der Worker speichert die Werte getrennt vom Beitrag; die App lädt sie erst beim Öffnen des Beitrags, damit der Feed
/// klein bleibt.
final class WorkoutDetail {
  const WorkoutDetail({this.activity, this.report, this.route = const [], this.exercises = const []});

  /// Um Start und Ziel ausgeblendet (m): Wer die Strecke sieht, soll nicht die Haustür sehen.
  static const hiddenMeters = 200.0;

  /// Höchstens so viele Punkte der Strecke.
  static const maxRoutePoints = 800;

  /// Obergrenze des JSON (Zeichen); der Worker nimmt bis 64 000.
  static const maxChars = 60000;

  static const maxExercises = 20;
  static const maxSets = 30;

  final GarminActivity? activity;
  final ActivityReport? report;
  final List<GeoPoint> route;
  final List<SharedExercise> exercises;

  bool get isEmpty => activity == null && report == null && route.length < 2 && exercises.isEmpty;

  /// Aktivität mit allem, was die eigene Detailseite zeigt. [report] und [fit] nur, wenn vorhanden (Auswertung bzw.
  /// Datei der Uhr); die Strecke stammt aus der Datei.
  static WorkoutDetail activityDetail(
    GarminActivity activity, {
    ActivityReport? report,
    FitActivity? fit,
    GymSession? gym,
    List<ExerciseInfo> custom = const [],
  }) => WorkoutDetail(
    activity: activity.copy()..externalID = null,
    report: report,
    route: fit == null ? const [] : privateRoute(_points(fit)),
    exercises: gym == null ? const [] : gymExercises(gym, custom: custom),
  ).fitted();

  /// Krafteinheit der App: alle abgehakten Sätze.
  static WorkoutDetail gymDetail(GymSession session, {List<ExerciseInfo> custom = const []}) =>
      WorkoutDetail(exercises: gymExercises(session, custom: custom)).fitted();

  static List<SharedExercise> gymExercises(GymSession session, {List<ExerciseInfo> custom = const []}) => [
    for (final exercise in session.exercises)
      if (exercise.loggedSets.isNotEmpty)
        SharedExercise(
          name: textPrefix(exercise.name, 60),
          timed: ExerciseLibrary.info(exercise.exerciseID, custom: custom)?.tracking == ExerciseTracking.time,
          sets: [
            for (final set in exercise.loggedSets.take(maxSets))
              SharedSet(reps: set.reps, weightKg: set.weightKg, kind: set.kind, rir: set.rir),
          ],
        ),
  ].take(maxExercises).toList();

  static List<GeoPoint> _points(FitActivity fit) => [
    for (final record in fit.records)
      if ((record.latitude, record.longitude) case (final latitude?, final longitude?))
        if (GeoPoint(latitude, longitude) case final point when point.isValid) point,
  ];

  /// Strecke ohne die ersten und letzten [hidden] Meter um Start und Ziel, vereinfacht auf höchstens
  /// [maxRoutePoints] Punkte. Zu kurz für eine sinnvolle Linie: leer.
  static List<GeoPoint> privateRoute(List<GeoPoint> points, {double hidden = hiddenMeters}) {
    if (points.length < 2) return const [];
    final start = points.first;
    final end = points.last;
    var first = 0;
    while (first < points.length && Geo.distance(points[first], start) < hidden) {
      first++;
    }
    var last = points.length - 1;
    while (last > first && Geo.distance(points[last], end) < hidden) {
      last--;
    }
    if (last - first < 1) return const [];
    final visible = [for (final point in points.sublist(first, last + 1)) GeoPoint(point.latitude, point.longitude)];
    return Geo.thin(Geo.simplify(visible, 3), maxRoutePoints);
  }

  /// Passt das JSON nicht in [maxChars]: erst die Strecke gröber, dann ohne Runden, zuletzt ohne Auswertung.
  WorkoutDetail fitted() {
    if (_length(this) <= maxChars) return this;
    final report = this.report;
    var detail = WorkoutDetail(
      activity: activity,
      report: report,
      route: Geo.thin(route, maxRoutePoints ~/ 4),
      exercises: exercises,
    );
    if (_length(detail) <= maxChars) return detail;
    if (report != null) {
      detail = WorkoutDetail(
        activity: activity,
        report: ActivityReport(
          id: report.id,
          day: report.day,
          name: report.name,
          sport: report.sport,
          version: report.version,
          laps: const [],
          splits: report.splits,
          splitMeters: report.splitMeters,
          samples: report.samples,
          byDistance: report.byDistance,
          halves: report.halves,
          pausedSeconds: report.pausedSeconds,
          movingSeconds: report.movingSeconds,
          highZonePercent: report.highZonePercent,
          averageCadence: report.averageCadence,
        ),
        route: detail.route,
        exercises: exercises,
      );
      if (_length(detail) <= maxChars) return detail;
    }
    return WorkoutDetail(activity: activity, route: detail.route, exercises: exercises);
  }

  static int _length(WorkoutDetail detail) => jsonEncode(detail.toJson()).length;

  Map<String, Object?> toJson() => {
    'activity': ?activity?.toJson(),
    'report': ?report?.toJson(),
    if (route.length > 1) 'route': Geo.encodePolyline(route, precision: 5),
    if (exercises.isNotEmpty) 'exercises': [for (final exercise in exercises) exercise.toJson()],
  };

  /// Nachsichtig: Unlesbares fällt weg, der Rest bleibt (neuere App-Versionen dürfen Felder ergänzen).
  static WorkoutDetail? fromJson(Object? json) {
    if (json is! Map) return null;
    final rawRoute = json['route'];
    final route = rawRoute is String
        ? Geo.decodePolyline(rawRoute, precision: 5).where((point) => point.isValid).toList()
        : const <GeoPoint>[];
    return WorkoutDetail(
      activity: GarminActivity.fromJson(json['activity']),
      report: ActivityReport.fromJson(json['report']),
      route: route,
      exercises: json['exercises'] is List
          ? (json['exercises'] as List).map(SharedExercise.fromJson).nonNulls.toList()
          : const [],
    );
  }
}
