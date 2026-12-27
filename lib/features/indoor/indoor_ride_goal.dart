part of 'indoor_ride_controller.dart';

/// Was gefahren wird.
enum RideKind {
  /// Freie Fahrt: schalten, Steigung selbst wählen.
  free,

  /// Einheit aus dem Plan im ERG-Modus (der Trainer hält die Watt).
  workout,

  /// FTP-Rampentest.
  rampTest,

  /// FTP-Test über 20 Minuten.
  ftpTest20,

  /// Zone 2: Der Trainer hält im ERG die Grundlagen-Watt aus der FTP (mit Pulssender dem Puls folgend). Gefahren wird
  /// eine feste Zeit, eine Distanz oder – über [RideKind.route] – eine Strecke.
  zone2,

  /// Feste Watt (Wunsch vom 21.12.2026): Der Trainer hält im ERG eine gewählte Leistung, Hoch- und Runterschalten hebt
  /// bzw. senkt sie ([IndoorRideController.ergStepWatts]). Nach Zeit, Kilometern, offen oder – über [RideKind.route]
  /// – auf einer Strecke.
  power,

  /// Strecke nachfahren: die Steigung kommt aus dem Höhenprofil, geschaltet wird wie in der freien Fahrt. Mit einem
  /// Workout hält der Trainer im ERG dessen Watt (die Strecke bestimmt nur das Tempo) oder die Steigung bleibt der
  /// Widerstand und das Workout zeigt die Ziele ([IndoorRideController.routeErg]).
  route,
}

enum RidePhase { ready, riding, paused, finished }

/// Anzeigen während der Fahrt: Abstand zum Plan, Schnitt der letzten Sekunden, nächster Anstieg.
extension RideLiveValues on IndoorRideController {
  /// Sekunden vor (+) oder hinter (−) dem Plan an der aktuellen Stelle; `null` ohne Plan, vor dem ersten Meter und nach
  /// einem Sprung.
  int? get pacingAhead {
    final pacing = _pacing;
    if (pacing == null || _distance <= 0 || _jumped) return null;
    return (pacing.secondsAt(_distance) - _elapsed).round();
  }

  /// Mittlere Leistung der letzten [seconds] Sekunden (ohne Pausen); `null` ohne Messwerte.
  int? recentPower({int seconds = 30}) {
    final recent = [for (final sample in _samples.skip(math.max(0, _samples.length - seconds))) ?sample.power];
    if (recent.isEmpty) return null;
    return (recent.reduce((a, b) => a + b) / recent.length).round();
  }

  /// Anstieg, in dem der Fahrer gerade ist, sonst der nächste (nur auf Strecken).
  ClimbAhead? get climbAhead {
    final route = _route;
    if (route == null) return null;
    return RouteClimbs.ahead(_climbs, route.at(_distance).lapDistance, isLoop: route.isLoop, lapLength: route.length);
  }
}

/// Wertung am Ziel, Weiterfahren danach, Titel, Zwischenstand, Pulszone und FTP-Auswertung (eigene Datei wegen der Grenze von 800 Zeilen).
extension _RideGoalRecords on IndoorRideController {
  /// Titel der Aufzeichnung im Verlauf.
  String get _recordingTitle => switch (_kind) {
    RideKind.free => tr('Freie Fahrt (AIronQuads)'),
    RideKind.workout => _workout?.title ?? tr('Einheit (AIronQuads)'),
    RideKind.rampTest => tr('FTP-Rampentest'),
    RideKind.ftpTest20 => tr('FTP-Test 20 Minuten'),
    RideKind.zone2 => _workout?.title ?? tr('Zone 2 (AIronQuads)'),
    RideKind.power => tr('Feste Watt (AIronQuads)'),
    RideKind.route => [?(_workout ?? _pastWorkout)?.title, _route?.title ?? tr('Strecke (AIronQuads)')].join(' · '),
  };

  /// FTP aus einem Test: Rampe 75 % der besten Minute, 20-Minuten-Test 95 % der besten 20 Minuten.
  int? _ftpFromTest() {
    final watts = [for (final sample in _samples) sample.power ?? 0];
    return switch (_kind) {
      RideKind.rampTest => RampTest.ftpOfRide(watts),
      RideKind.ftpTest20 => TwentyMinuteTest.ftpOfRide(watts),
      _ => null,
    };
  }

  bool get _rampExhausted => RampTest.exhausted(
    elapsed: _elapsed,
    recent: _samples.sublist(math.max(_stretchFirst, _samples.length - RampTest.exhaustedSeconds)),
    targetWatts: targetWatts ?? 0,
  );

  /// Bestzeiten nach einer Fahrt auf einer Strecke: Strecke und Ziel nur, wenn bis zum Ziel gefahren, Anstiege immer,
  /// wenn sie ganz gefahren wurden.
  void _updateRecords() {
    final route = _route;
    final records = this.records;
    if (route == null || records == null || _samples.isEmpty) return;
    if (_jumped) {
      _recordNews = _goalNews;
      return;
    }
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
        workout: (_workout ?? _pastWorkout)?.title,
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
    // Mit dem Rennplan endet auch sein Ziel im ERG.
    if (_pacing != null) _ergChoice = null;
    _pacing = null;
    _pacingErg = false;
    _say(RideCue(tone: CueTone.done, speech: tr('Ziel erreicht. Du fährst weiter, bis du beendest.')));
  }

  /// Neuer Abschnitt nach Start oder Pause; nie vor dem letzten Messwert.
  void _beginStretch() {
    final now = _clock();
    final last = _samples.lastOrNull?.time;
    _stretchStart = last != null && now.isBefore(last) ? last : now;
    _stretchFirst = _samples.length;
  }

  List<RideLapMark> get _laps => switch (_workout ?? _pastWorkout) {
    null => const [],
    final workout => [
      ...RideRecording.workoutLaps(workout),
      if (_pastWorkout != null) (start: _workoutEnd, kind: null),
    ],
  };

  void _writeLog() {
    log?.append(_samples.skip(_logged));
    _logged = _samples.length;
  }

  /// Pulszone im ERG: neue Verschiebung je Abschnitt, dann alle 15 s nachführen.
  void _followPulse(int? heartRate) {
    final at = position;
    if (at == null) return;
    if (at.index != _pulseSegment) {
      _pulseSegment = at.index;
      _pulseOffset = 0;
    }
    final range = at.segment.heartRate;
    if (!isErg || range == null) return;
    _pulseOffset = HeartRateErg.adjust(
      offset: _pulseOffset,
      secondsIn: at.secondsIn,
      heartRate: heartRate,
      range: range,
    );
  }

  void _lightResistance() {
    unawaited(devices.apply(const SetSimulation(0)));
    _lastCommand = const SetSimulation(0);
  }
}

/// Zu Freunden im Squad springen (Wunsch vom 23.12.2026): an ihrer Stelle auf der Strecke weiterfahren.
extension RideJump on IndoorRideController {
  /// Näher dran lohnt kein Sprung.
  static const minimumMeters = 100.0;

  /// Nach einem Sprung zählt die Fahrt nicht für Bestzeiten.
  bool get hasJumped => _jumped;

  /// Selbst gefahrene Meter, ohne Übersprungenes; [distanceMeters] ist die Stelle auf der Strecke.
  double get riddenMeters => _distance - _jumpMeters;

  /// Geht nur auf einer Strecke und nicht ans Ziel oder darüber hinaus: Das würde die Fahrt beenden.
  bool canJumpTo(double meters) {
    final route = _route;
    if (route == null || (_phase != RidePhase.riding && _phase != RidePhase.paused)) return false;
    if (meters < 0 || (meters - _distance).abs() < minimumMeters || route.at(meters).finished) return false;
    return _limit.meters == null || meters < _limit.meters!;
  }

  /// Weiter bei [meters] auf der Strecke; Zeit und Tempo laufen weiter, der Ghost entfällt.
  bool jumpTo(double meters) {
    if (!canJumpTo(meters)) return false;
    _jumpMeters += meters - _distance;
    _distance = meters;
    _jumped = true;
    _ghost = null;
    _follow(_route!.at(meters));
    if (_active) _send(force: true);
    _changed();
    return true;
  }
}

/// Einheit während der Fahrt geändert: ursprüngliche Watt der verbleibenden Abschnitte und der gewählte Anteil.
class _WorkoutChange {
  _WorkoutChange(this.base);

  TrainerWorkout base;
  int percent = 100;
}

/// Abschnitt überspringen und Watt um einige Prozent ändern (Vorschlag aus der Prüfung vom 22.12.2026).
extension RideWorkoutChanges on IndoorRideController {
  /// Einheit mit festen Abschnitten; nicht bei FTP-Tests (die Auswertung braucht den ganzen Ablauf) und nicht bei
  /// offenen Abschnitten (feste Watt, Zone 2 nach Kilometern).
  bool get canChangeWorkout =>
      !isFtpTest &&
      (_phase == RidePhase.riding || _phase == RidePhase.paused) &&
      (position?.segment.seconds ?? PowerHold.openSeconds) < PowerHold.openSeconds;

  bool get canSkipSegment => canChangeWorkout && position?.next != null;

  /// Anteil der geplanten Watt, mit dem gefahren wird (100 = wie geplant).
  int get workoutIntensity => _change?.percent ?? 100;

  /// Ab dem laufenden Abschnitt [percent] % der geplanten Watt.
  void setWorkoutIntensity(int percent) {
    final at = position;
    if (!canChangeWorkout || at == null) return;
    final value = percent.clamp(TrainerWorkout.minimumIntensity, TrainerWorkout.maximumIntensity);
    if (value == workoutIntensity) return;
    final change = _change ??= _WorkoutChange(_workout!);
    change.percent = value;
    _workout = _workout!.withIntensity(value, base: change.base, from: at.index);
    if (_phase == RidePhase.riding && !_autoPaused) _send(force: true);
    _changed();
  }

  /// Der laufende Abschnitt endet jetzt, der nächste beginnt; die Einheit wird um den Rest kürzer.
  void skipSegment() {
    if (!canSkipSegment) return;
    _change?.base = _change!.base.skipping(_elapsed);
    _workout = _workout!.skipping(_elapsed);
    _pulseSegment = null;
    if (_phase == RidePhase.riding && !_autoPaused) _send(force: true);
    RideCues.workout(_workout!, _elapsed, offset: _ergOffset).forEach(_say);
    _changed();
  }
}
