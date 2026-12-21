part of 'indoor_ride_controller.dart';

/// Wertung am Ziel, Weiterfahren danach, Titel und FTP-Auswertung (eigene Datei wegen der Grenze von 800 Zeilen).
extension _RideGoalRecords on IndoorRideController {
  /// Titel der Aufzeichnung im Verlauf.
  String get _recordingTitle => switch (_kind) {
    RideKind.free => 'Freie Fahrt (AIronQuads)',
    RideKind.workout => _workout?.title ?? 'Einheit (AIronQuads)',
    RideKind.rampTest => 'FTP-Rampentest',
    RideKind.ftpTest20 => 'FTP-Test 20 Minuten',
    RideKind.zone2 => _workout?.title ?? 'Zone 2 (AIronQuads)',
    RideKind.route => [?_workout?.title, _route?.title ?? 'Strecke (AIronQuads)'].join(' · '),
  };

  /// FTP aus einem Test: Rampe 75 % der besten Minute, 20-Minuten-Test 95 % der besten 20 Minuten.
  int? _ftpFromTest() {
    final watts = [for (final sample in _samples) sample.power ?? 0];
    return switch (_kind) {
      RideKind.rampTest => RampTest.ftp(watts),
      RideKind.ftpTest20 => TwentyMinuteTest.ftp(watts),
      _ => null,
    };
  }

  /// Bestzeiten nach einer Fahrt auf einer Strecke: Strecke und Ziel nur, wenn bis zum Ziel gefahren, Anstiege immer,
  /// wenn sie ganz gefahren wurden.
  void _updateRecords() {
    final route = _route;
    final records = this.records;
    if (route == null || records == null || _samples.isEmpty) return;
    final date = _clock();
    if (_goalMeters case final goal?) {
      // Strecke und Ziel sind am Ziel gewertet; jetzt nur noch die Anstiege danach.
      final update = records().add(
        null,
        climbs: RideRecords.climbResults(route: route, climbs: _climbs, samples: _samples, date: date, after: goal),
      );
      _recordNews = [..._goalNews, ...update.news];
      onRecords?.call(update.records);
      return;
    }
    // Bis zum Ziel heißt: Strecke zu Ende oder Grenze aus „Wie weit?“ erreicht (nicht nur das Workout vorbei).
    final completed =
        (_limit.seconds != null && _elapsed >= _limit.seconds!) ||
        (_limit.meters != null && _distance >= _limit.meters!) ||
        route.at(_distance).finished;
    final update = records().add(
      RideRecords.result(
        route: route,
        limit: _limit,
        samples: _samples,
        date: date,
        elevationGain: (_recording ?? RideRecording(title: '', samples: _samples, route: true)).elevationGain,
        workout: _workout?.title,
      ),
      climbs: RideRecords.climbResults(route: route, climbs: _climbs, samples: _samples, date: date),
      completed: completed,
    );
    _recordNews = update.news;
    onRecords?.call(update.records);
  }

  /// Ziel erreicht, und es geht weiter (Wunsch vom 15.12.2026): Strecke und Ziel jetzt werten (zählt wie eine am Ziel
  /// beendete Fahrt), dann ohne Grenze auf [onward] weiter – ohne Ghost und Rennplan, die gelten nur bis zum Ziel. Eine
  /// Einheit läuft weiter bis zu ihrem Ende.
  void _passGoal(IndoorRoute onward) {
    _goalReached = true;
    _updateRecords();
    _goalNews = _recordNews;
    _goalMeters = _distance;
    _route = onward;
    _limit = IndoorRideController._open;
    _onward = null;
    _climbs = RouteClimbs.find(onward);
    _ghost = null;
    _pacing = null;
    _pacingErg = false;
    _say(const RideCue(tone: CueTone.done, speech: 'Ziel erreicht. Du fährst weiter, bis du beendest.'));
  }
}
