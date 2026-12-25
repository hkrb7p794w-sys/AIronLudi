import 'package:coach_core/coach_core.dart';
import 'package:flutter/foundation.dart';

import '../../data/secure/secret_store.dart';
import '../../data/settings/coach_settings.dart';
import '../garmin/garmin_calendar.dart';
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

  /// Ob die letzte Übertragung oder Prüfung ohne Fehler durchlief.
  bool lastSucceeded = false;

  bool get garminConnected => _connect.isLoggedIn;
  bool get hasIntervalsKey => intervals.isConfigured;

  Future<void> setIntervalsKey(String? key) async {
    await secrets.set(SecretKey.intervalsApiKey, key?.trim());
    notifyListeners();
  }

  /// Verbindung zu intervals.icu prüfen: Name des Athleten oder Fehlermeldung.
  Future<String> checkIntervals() async {
    lastSucceeded = false;
    try {
      final name = await intervals.athleteName(athlete: settings.seasonPlan.intervalsAthlete);
      lastSucceeded = true;
      return name == null || name.isEmpty ? tr('Verbunden.') : tr('Verbunden als {0}.', [name]);
    } on Object catch (error) {
      return _detail(error);
    }
  }

  static String _detail(Object error) => switch (error) {
    GarminAPIError(:final message) || GarminConnectError(:final message) || IntervalsError(:final message) => message,
    HttpTransportException(:final message) => message,
    _ => '$error',
  };

  Future<int?> _createGarmin(SeasonTransferItem item) =>
      GarminCalendar.create(_connect.sendJson, payload: GarminWorkout.payload(item.watch!), day: item.day);

  /// Überträgt die kommenden Einheiten aus [schedule] (wirksamer Plan, Zeitraum siehe [SeasonTransfer]); [activities] und [gymDays]
  /// markieren Erledigtes. Liefert die Zusammenfassung oder `null`, wenn nichts zu tun war.
  Future<String?> run({
    required SeasonSchedule? schedule,
    required List<GarminActivity> activities,
    required Set<CalendarDay> gymDays,
  }) async {
    if (isRunning || schedule == null || settings.profile.mode != ProfileMode.season) return null;
    isRunning = true;
    lastSucceeded = false;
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
      var succeeded = true;
      if (garmin) {
        final result = await syncTransfers(
          wanted: plan.of(TransferTarget.garmin),
          done: plan.done,
          synced: options.garmin,
          today: today,
          create: _createGarmin,
          delete: (id) => GarminCalendar.delete(_connect.sendJson, id),
          describe: _detail,
        );
        succeeded = succeeded && result.succeeded;
        lines.add(result.summary(tr('Uhr')));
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
        succeeded = succeeded && result.succeeded;
        lines.add(result.summary(tr('Zwift')));
      }
      // Nur den Stand übernehmen: Anpassungen und Schalter könnten sich inzwischen geändert haben.
      settings.seasonPlan = settings.seasonPlan.copy()
        ..garmin = options.garmin
        ..intervals = options.intervals;
      lastResult = lines.join(' ');
      lastSucceeded = succeeded;
      return lastResult;
    } finally {
      isRunning = false;
      notifyListeners();
    }
  }
}
