import 'package:coach_core/coach_core.dart';
import 'package:drift/drift.dart';

import '../db/database.dart';
import 'json_bytes.dart';

/// Tageswerte (wie `DailyMetricsRecord`): je Tag ein Datensatz mit JSON `DailyMetrics`.
final class MetricsRepository {
  MetricsRepository(this._db);

  final CoachDatabase _db;

  Future<List<DailyMetrics>> all() async => [
    for (final row in await (_db.select(
      _db.dailyMetricsRecords,
    )..orderBy([(t) => OrderingTerm(expression: t.dayKey)])).get())
      ?decodeJson(row.payload, DailyMetrics.fromJson),
  ];

  /// Tage von [from] bis [to] (einschließlich), aufsteigend.
  Future<List<DailyMetrics>> range({required CalendarDay from, required CalendarDay to}) async {
    final query = _db.select(_db.dailyMetricsRecords)
      ..where((t) => t.dayKey.isBetweenValues(from.iso, to.iso))
      ..orderBy([(t) => OrderingTerm(expression: t.dayKey)]);
    return [for (final row in await query.get()) ?decodeJson(row.payload, DailyMetrics.fromJson)];
  }

  Future<DailyMetrics?> day(CalendarDay day) async {
    final row = await (_db.select(_db.dailyMetricsRecords)..where((t) => t.dayKey.equals(day.iso))).getSingleOrNull();
    return row == null ? null : decodeJson(row.payload, DailyMetrics.fromJson);
  }

  /// Mit dem Gespeicherten zusammenführen (vorhandene Felder bleiben, neue überschreiben), wie `update(_:)`.
  Future<void> merge(DailyMetrics metrics, {DateTime? at}) async {
    final existing = await day(metrics.day);
    await replace(existing == null ? metrics : existing.merging(metrics), at: at);
  }

  /// Ersetzt die Werte des Tages (nach dem Zusammenführen aller Quellen).
  Future<void> replace(DailyMetrics metrics, {DateTime? at}) => _db
      .into(_db.dailyMetricsRecords)
      .insertOnConflictUpdate(
        DailyMetricsRecordsCompanion.insert(
          dayKey: metrics.day.iso,
          payload: encodeJson(metrics.toJson()),
          updatedAt: at ?? DateTime.now(),
        ),
      );

  /// Jüngster gespeicherter Tag (Start des nächsten Abrufs).
  Future<CalendarDay?> latestDay() async {
    final query = _db.select(_db.dailyMetricsRecords)
      ..orderBy([(t) => OrderingTerm(expression: t.dayKey, mode: OrderingMode.desc)])
      ..limit(1);
    final row = await query.getSingleOrNull();
    return row == null ? null : CalendarDay.tryParse(row.dayKey);
  }

  /// Zeitpunkt der letzten Änderung je Tag.
  Future<Map<String, DateTime>> updatedAt() async => {
    for (final row in await _db.select(_db.dailyMetricsRecords).get()) row.dayKey: row.updatedAt,
  };
}

/// Aktivitäten (wie `ActivityRecord`): je ID ein Datensatz mit JSON `GarminActivity`.
final class ActivityRepository {
  ActivityRepository(this._db);

  final CoachDatabase _db;

  /// Alle Aktivitäten. Ohne [includeParallel] nur, was zählt: Zweitaufzeichnungen eines anderen Geräts
  /// (`GarminActivity.parallelOf`, z. B. WHOOP neben Garmin) fallen weg, damit Summen, Belastung und Kalorien jede
  /// Einheit nur einmal zählen. Verlauf, Export und Abgleich lesen mit [includeParallel] beide.
  Future<List<GarminActivity>> all({bool includeParallel = false}) async {
    final activities = [
      for (final row in await (_db.select(
        _db.activityRecords,
      )..orderBy([(t) => OrderingTerm(expression: t.startLocal)])).get())
        ?decodeJson(row.payload, GarminActivity.fromJson),
    ];
    return includeParallel ? activities : _counted(activities);
  }

  Future<List<GarminActivity>> range({
    required CalendarDay from,
    required CalendarDay to,
    bool includeParallel = false,
  }) async {
    final query = _db.select(_db.activityRecords)
      ..where((t) => t.dayKey.isBetweenValues(from.iso, to.iso))
      ..orderBy([(t) => OrderingTerm(expression: t.startLocal)]);
    final activities = [for (final row in await query.get()) ?decodeJson(row.payload, GarminActivity.fromJson)];
    return includeParallel ? activities : _counted(activities);
  }

  /// Zählende Aktivitäten: Eine Zweitaufzeichnung, deren Hauptaufzeichnung nicht mehr da ist (gelöscht), zählt wieder.
  Future<List<GarminActivity>> _counted(List<GarminActivity> activities) async {
    final mains = {for (final activity in activities) ?activity.parallelOf};
    if (mains.isEmpty) return activities;
    final present = {
      for (final row in await (_db.select(_db.activityRecords)..where((t) => t.garminID.isIn(mains.toList()))).get())
        row.garminID,
    };
    return [
      for (final activity in activities)
        if (activity.counts || !present.contains(activity.parallelOf)) activity,
    ];
  }

  Future<GarminActivity?> byID(int id) async {
    final row = await (_db.select(_db.activityRecords)..where((t) => t.garminID.equals(id))).getSingleOrNull();
    return row == null ? null : decodeJson(row.payload, GarminActivity.fromJson);
  }

  Future<void> upsert(GarminActivity activity) => upsertAll([activity]);

  /// Speichert oder ersetzt. Eine Zweitaufzeichnung bleibt markiert, wenn der Abruf sie neu liefert (die Markierung
  /// kennt nur die App); `SourceStore.deduplicateActivities` prüft sie nach jedem Abruf neu.
  Future<void> upsertAll(Iterable<GarminActivity> activities) async {
    final list = activities.toList();
    if (list.isEmpty) return;
    final unmarked = [
      for (final activity in list)
        if (activity.parallelOf == null) activity.id,
    ];
    final marks = <int, int>{};
    if (unmarked.isNotEmpty) {
      for (final row in await (_db.select(_db.activityRecords)..where((t) => t.garminID.isIn(unmarked))).get()) {
        if (decodeJson(row.payload, GarminActivity.fromJson)?.parallelOf case final main?) marks[row.garminID] = main;
      }
    }
    await _db.batch((batch) {
      batch.insertAllOnConflictUpdate(_db.activityRecords, [
        for (final activity in list)
          ActivityRecordsCompanion.insert(
            garminID: Value(activity.id),
            dayKey: activity.day?.iso ?? '',
            startLocal: activity.startLocal ?? '',
            payload: encodeJson(
              (marks[activity.id] == null ? activity : (activity.copy()..parallelOf = marks[activity.id])).toJson(),
            ),
          ),
      ]);
    });
  }

  /// Markierung als Zweitaufzeichnung setzen oder aufheben (ohne den Inhalt sonst zu ändern).
  Future<void> setParallel(Map<int, int?> marks) async {
    if (marks.isEmpty) return;
    await _db.transaction(() async {
      for (final row in await (_db.select(
        _db.activityRecords,
      )..where((t) => t.garminID.isIn(marks.keys.toList()))).get()) {
        final activity = decodeJson(row.payload, GarminActivity.fromJson);
        if (activity == null) continue;
        await (_db.update(_db.activityRecords)..where((t) => t.garminID.equals(row.garminID))).write(
          ActivityRecordsCompanion(
            payload: Value(encodeJson((activity.copy()..parallelOf = marks[row.garminID]).toJson())),
          ),
        );
      }
    });
  }

  Future<int> delete(Iterable<int> ids) =>
      (_db.delete(_db.activityRecords)..where((t) => t.garminID.isIn(ids.toList()))).go();
}

/// Letzte Rohantwort je Endpunkt (Diagnose).
final class RawResponseRepository {
  RawResponseRepository(this._db);

  final CoachDatabase _db;

  Future<void> store(String endpoint, List<int> body, {DateTime? at}) => _db
      .into(_db.rawResponseRecords)
      .insertOnConflictUpdate(
        RawResponseRecordsCompanion.insert(
          endpoint: endpoint,
          fetchedAt: at ?? DateTime.now(),
          body: Uint8List.fromList(body),
        ),
      );

  /// Letzte gespeicherte Rohantwort eines Endpunkts.
  Future<Uint8List?> body(String endpoint) async =>
      (await (_db.select(_db.rawResponseRecords)..where((t) => t.endpoint.equals(endpoint))).getSingleOrNull())?.body;

  Future<List<RawResponseRow>> all() =>
      (_db.select(_db.rawResponseRecords)..orderBy([(t) => OrderingTerm(expression: t.endpoint)])).get();
}
