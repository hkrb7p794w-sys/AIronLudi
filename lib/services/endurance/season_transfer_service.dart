import 'dart:convert';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/foundation.dart';

import '../../data/secure/secret_store.dart';
import '../../data/settings/coach_settings.dart';
import '../garmin/garmin_connect_session.dart';
import '../http/http_transport.dart';
import 'intervals_client.dart';

/// Überträgt den wirksamen Saisonplan automatisch (`SeasonTransfer`): Schwimmeinheiten und auf Wunsch
/// Qualitätsläufe in den Garmin-Kalender (→ Uhr), Rad-Einheiten über intervals.icu an Zwift. Läuft nach jedem Abruf
/// und nach übernommenen KI-Anpassungen; ersetzt nur, was sich geändert hat (Fingerabdruck), und merkt sich den Stand
/// in `coach.seasonPlan`.
final class SeasonTransferService extends ChangeNotifier {
  SeasonTransferService({
    required this.settings,
    required this._connect,
    required this.secrets,
    HttpTransport? intervalsTransport,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now,
       intervals = IntervalsClient(
         apiKey: () => secrets.string(SecretKey.intervalsApiKey),
         transport: intervalsTransport,
       );

  final CoachSettings settings;
  final Secrets secrets;
  final IntervalsClient intervals;
  final GarminConnectSession _connect;
  final DateTime Function() _clock;

  bool isRunning = false;

  /// Ergebnis der letzten Übertragung („Uhr: 1 neu. Zwift: aktuell.“).
  String? lastResult;

  bool get garminConnected => _connect.isLoggedIn;
  bool get hasIntervalsKey => intervals.isConfigured;

  Future<void> setIntervalsKey(String? key) async {
    await secrets.set(SecretKey.intervalsApiKey, key?.trim());
    notifyListeners();
  }

  /// Verbindung zu intervals.icu prüfen: Name des Athleten oder Fehlermeldung.
  Future<String> checkIntervals() async {
    try {
      final name = await intervals.athleteName(athlete: settings.seasonPlan.intervalsAthlete);
      return name == null || name.isEmpty ? 'Verbunden.' : 'Verbunden als $name.';
    } on Object catch (error) {
      return _detail(error);
    }
  }

  static String _detail(Object error) => switch (error) {
    GarminAPIError(:final message) || GarminConnectError(:final message) || IntervalsError(:final message) => message,
    HttpTransportException(:final message) => message,
    _ => '$error',
  };

  Future<int?> _createGarmin(SeasonTransferItem item) async {
    final body = utf8.encode(jsonEncode(GarminWorkout.payload(item.watch!)));
    final response = decodeGarminJson(
      await _connect.sendJson(method: 'POST', path: GarminWorkout.createPath, json: body),
    );
    final id = GarminWorkout.workoutID(response);
    if (id == null) return null;
    await _connect.sendJson(
      method: 'POST',
      path: GarminWorkout.schedulePath(id),
      json: utf8.encode(jsonEncode(GarminWorkout.scheduleBody(item.day))),
    );
    return id;
  }

  /// Überträgt die kommenden [SeasonTransfer.days] Tage aus [schedule] (wirksamer Plan); [activities] und [gymDays]
  /// markieren Erledigtes. Liefert die Zusammenfassung oder `null`, wenn nichts zu tun war.
  Future<String?> run({
    required SeasonSchedule? schedule,
    required List<GarminActivity> activities,
    required Set<CalendarDay> gymDays,
  }) async {
    if (isRunning || schedule == null || settings.profile.mode != ProfileMode.season) return null;
    isRunning = true;
    notifyListeners();
    try {
      final options = settings.seasonPlan.copy();
      final today = CalendarDay.fromDate(_clock());
      final garmin = garminConnected && (options.syncSwim || options.syncRuns || options.garmin.isNotEmpty);
      final zwift = hasIntervalsKey && (options.syncZwift || options.intervals.isNotEmpty);
      if (!garmin && !zwift) return null;
      final plan = SeasonTransfer.plan(
        schedule: schedule,
        config: settings.season,
        settings: options,
        today: today,
        activities: activities,
        gymDays: gymDays,
        decisions: settings.competitionDecisions,
        garmin: garmin,
        intervals: zwift,
      );
      final lines = <String>[];
      if (garmin) {
        final result = await syncTransfers(
          wanted: plan.of(TransferTarget.garmin),
          done: plan.done,
          synced: options.garmin,
          today: today,
          create: _createGarmin,
          delete: (id) => _connect.sendJson(method: 'DELETE', path: GarminWorkout.workoutPath(id), json: const []),
          describe: _detail,
        );
        lines.add(result.summary('Uhr'));
      }
      if (zwift) {
        final athlete = options.intervalsAthlete;
        final result = await syncTransfers(
          wanted: plan.of(TransferTarget.intervals),
          done: plan.done,
          synced: options.intervals,
          today: today,
          create: (item) => intervals.createRide(
            athlete: athlete,
            day: item.day,
            name: item.name,
            zwo: SeasonTransfer.zwo(item, ftp: settings.season.ftpWatts),
          ),
          delete: (id) => intervals.deleteEvent(athlete: athlete, id: id),
          describe: _detail,
        );
        lines.add(result.summary('Zwift'));
      }
      // Nur den Stand übernehmen: Anpassungen und Schalter könnten sich inzwischen geändert haben.
      settings.seasonPlan = settings.seasonPlan.copy()
        ..garmin = options.garmin
        ..intervals = options.intervals;
      lastResult = lines.join(' ');
      return lastResult;
    } finally {
      isRunning = false;
      notifyListeners();
    }
  }
}
