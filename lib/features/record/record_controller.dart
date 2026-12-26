import 'dart:async';
import 'dart:io';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/foundation.dart';

import '../../services/heart_rate/heart_rate_monitor.dart';
import '../../services/record/track_location.dart';
import '../../services/routing/location_source.dart';
import '../../services/trainer/ride_log.dart';

enum RecordPhase { ready, running, finished }

/// Hinweis unterwegs: im Vordergrund Vibration, sonst Mitteilung (`recordAlertProvider`).
enum RecordAlertKind { offRoute, backOnRoute, arrived }

typedef RecordAlert = ({RecordAlertKind kind, String title, String body});

/// Aufzeichnung unterwegs mit dem Telefon (Auftrag vom 23.12.2026): Ortung, Uhr, Puls, Ansagen und auf Wunsch die
/// Navigation entlang einer Route. Gerechnet wird in `TrackRecorder`. Läuft weiter, wenn die Seite zu ist.
class RecordController extends ChangeNotifier {
  RecordController({
    required this._location,
    required this._heart,
    required TrackSettings settings,
    required this._onSettings,
    required this._log,
    required this._onFinished,
    required this._onCue,
    required this._stopVoice,
    required this._weight,
    required this._screenAwake,
    required this._directions,
    required this._alert,
    DateTime Function()? clock,
    this._ticks = true,
  }) : _settings = settings,
       _sport = settings.sport,
       _clock = clock ?? DateTime.now;

  final TrackLocationSource _location;
  final HeartRateMonitor _heart;
  final void Function(TrackSettings settings) _onSettings;
  final RideLog _log;
  final void Function(RideRecording recording) _onFinished;
  final void Function(RideCue cue) _onCue;
  final void Function() _stopVoice;
  final double? Function() _weight;
  final Future<void> Function(bool on) _screenAwake;
  final Future<RouteDirections> Function(PlannedRoute route) _directions;
  final void Function(RecordAlert alert) _alert;
  final DateTime Function() _clock;

  /// In Tests treibt [tick] die Uhr.
  final bool _ticks;

  /// So viele Messwerte sammeln, bevor sie auf den Speicher gehen (rund alle zehn Sekunden).
  static const _logEvery = 10;

  /// Nach so langer Zeit ohne Signal kommt die Ansage.
  static const _signalLostAfter = 30;

  /// Nach einem Fehler der Ortung erneut versuchen.
  static const _retryAfter = Duration(seconds: 5);

  /// So alt darf eine unterbrochene Aufzeichnung sein, damit sie weiterlaufen kann.
  static const resumable = Duration(hours: 2);

  static const _countdownFrom = 3;

  /// Ältere Messungen taugen nicht als Startpunkt.
  static const _freshFix = Duration(seconds: 10);

  TrackSettings _settings;
  TrackSport _sport;
  PlannedRoute? _route;
  TrackGoal? _goal;
  TrackWorkout? _workout;
  int? _pace;
  String? _title;
  int? _countdown;
  Timer? _countdownTimer;
  RecordPhase _phase = RecordPhase.ready;
  TrackRecorder? _recorder;
  TrackCueTracker _cues = TrackCueTracker();
  TrackWorkoutRunner? _runner;
  TrackPaceGuard _guard = TrackPaceGuard();
  RideRecording? _recording;
  RouteFollower? _follower;
  TurnByTurn? _nav;
  NavigationUpdate? _guidance;
  FollowState? _following;
  final List<List<GeoPoint>> _track = [];

  StreamSubscription<TrackFix>? _fixes;
  Timer? _timer;
  DateTime? _retryAt;
  LocationProblem? _problem;
  bool _precise = true;
  ({TrackFix fix, DateTime at})? _latest;
  int _logged = 0;
  int _viewers = 0;
  int _withoutSignal = 0;
  bool _signalLost = false;
  bool _usesHeart = false;
  bool _awake = false;
  bool _disposed = false;

  RecordPhase get phase => _phase;
  TrackSettings get settings => _settings;
  TrackSport get sport => _sport;
  PlannedRoute? get route => _route;
  TrackGoal? get goal => _goal;

  /// Geführte Einheit; sie bestimmt die Runden.
  TrackWorkout? get workout => _workout;

  /// Zielpace für die ganze Aktivität in Sekunden je Kilometer (nur zu Fuß).
  int? get pace => _pace;

  /// Sekunden bis zum Start; `null` = zählt nicht.
  int? get countdown => _countdown;

  /// Laufender Schritt der Einheit; `null` ohne Einheit oder nach dem letzten.
  TrackStep? get step => _runner?.step;
  TrackStep? get nextStep => _runner?.next;
  String? get stepRemaining => _runner?.remaining(seconds: elapsed, meters: distance);

  /// Vorgabe, die gerade gilt.
  TrackPace? get targetPace {
    if (!_sport.usesPace) return null;
    if (step case final step?) return step.pace;
    return _pace == null ? null : TrackPace.perKilometer(_pace!);
  }

  /// Sekunden bis zum Ziel bzw. Ende der Route beim bisherigen Schnitt; `null`, solange er nichts aussagt.
  double? get remainingSeconds {
    final speed = averageSpeed;
    if (elapsed < 60) return null;
    if (_route != null) {
      final left = _following?.remainingMeters;
      return left == null || speed < 0.3 ? null : left / speed;
    }
    return _goal?.remainingSeconds(meters: distance, seconds: elapsed, speed: speed);
  }

  /// Nur während der Aufzeichnung und in der Zusammenfassung.
  TrackRecorder? get recorder => _recorder;

  /// Fertige Aufzeichnung ([RecordPhase.finished]).
  RideRecording? get recording => _recording;
  LocationProblem? get problem => _problem;

  /// „Genauer Standort“ ist erlaubt.
  bool get precise => _precise;
  NavigationUpdate? get guidance => _guidance;
  FollowState? get following => _following;

  /// Gegangener Weg für die Karte, je Abschnitt zwischen Pausen von Hand.
  List<List<GeoPoint>> get track => _track;
  bool get isRunning => _phase == RecordPhase.running;
  bool get isPaused => _recorder?.isPaused ?? false;

  /// Eine Seite zeigt die Aufzeichnung gerade.
  bool get isViewed => _viewers > 0;
  int get elapsed => _recorder?.elapsed(_clock()) ?? 0;
  double get distance => _recorder?.distance ?? 0;
  double? get currentSpeed => _recorder?.currentSpeed(_clock());
  double get averageSpeed => _recorder?.averageSpeed(_clock()) ?? 0;
  ({int number, double meters, double seconds}) get currentLap =>
      _recorder?.currentLap(_clock()) ?? (number: 1, meters: 0, seconds: 0);

  int? get heartRate => _heart.beatsPerMinute;

  /// Eigene Lage; `null` ohne brauchbare Messung.
  GeoPoint? get position {
    final fix = _latest?.fix;
    return fix != null && fix.isUsable ? fix.point : _recorder?.position;
  }

  TrackSignal get signal {
    final latest = _latest;
    if (latest == null || _clock().difference(latest.at) > _freshFix) return TrackSignal.none;
    return TrackSignal.of(latest.fix.accuracy);
  }

  /// Fortschritt im Schritt der Einheit, auf der Route bzw. zum Ziel (0–1); `null` ohne.
  double? get progress => step != null
      ? _runner!.progress(seconds: elapsed, meters: distance)
      : _route != null
      ? _following?.fraction ?? 0
      : _goal?.progress(meters: distance, seconds: elapsed);

  // Seite

  /// Seite offen: Vor dem Start schon orten, damit die ersten Meter zählen. [sport] und [route] sind die Vorauswahl; eine
  /// laufende Aufzeichnung bleibt, wie sie ist. Meldet sich erst nach dem Aufbau der Seite.
  void open({TrackSport? sport, PlannedRoute? route, TrackWorkout? workout}) {
    _viewers++;
    if (_phase == RecordPhase.finished) _reset();
    if (_phase == RecordPhase.ready) {
      if (sport != null) _sport = sport;
      if (route != null) _choose(route);
      // Ein neuer Einstieg bringt keine Einheit vom vorigen mit.
      if (sport != null || route != null || workout != null) _guideBy(workout);
      _listen();
      _useHeart();
    } else if (_fixes == null) {
      // Nach einer Unterbrechung wiederhergestellt: erst jetzt orten.
      _listen();
      _useHeart();
    }
    scheduleMicrotask(_changed);
  }

  /// Seite zu: Ohne laufende Aufzeichnung ist die Ortung aus.
  void close() {
    if (_viewers > 0) _viewers--;
    if (_viewers > 0) return;
    _stopCountdown();
    if (_phase != RecordPhase.running) _release();
  }

  // Vorbereitung

  void setSport(TrackSport sport) {
    if (_phase != RecordPhase.ready || sport == _sport) return;
    // Eine Zielpace gibt es auf dem Rad nicht.
    if (sport.usesPace != _sport.usesPace) _workout = null;
    _sport = sport;
    if (_route case final route? when !sport.fits(route.discipline)) _setRoute(null);
    updateSettings(_settings.copyWith(sport: sport));
  }

  void setGoal(TrackGoal? goal) {
    if (_phase != RecordPhase.ready) return;
    _goal = goal;
    if (goal != null) {
      _setRoute(null);
      _workout = null;
    }
    _changed();
  }

  /// Einheit mit Schritten; geht auch entlang einer Route.
  void setWorkout(TrackWorkout? workout) {
    if (_phase != RecordPhase.ready) return;
    _guideBy(workout);
    _changed();
  }

  void _guideBy(TrackWorkout? workout) {
    _workout = workout;
    if (workout == null) return;
    _goal = null;
    _pace = null;
  }

  void setPace(int? pace) {
    if (_phase != RecordPhase.ready) return;
    _pace = pace;
    _changed();
  }

  /// Route zum Ablaufen bzw. Abfahren; die Sportart folgt ihr.
  void setRoute(PlannedRoute? route) {
    if (_phase != RecordPhase.ready) return;
    route == null ? _setRoute(null) : _choose(route);
    _changed();
  }

  void _choose(PlannedRoute route) {
    _setRoute(route);
    _goal = null;
    // Eine Laufroute lässt sich auch gehen: nur wechseln, wenn die gewählte Sportart nicht passt.
    if (!_sport.fits(route.discipline)) _sport = TrackSport.ofRoute(route.discipline);
  }

  void _setRoute(PlannedRoute? route) {
    _route = route;
    _guidance = null;
    _following = null;
    if (route == null) {
      _follower = null;
      _nav = null;
      return;
    }
    _follower = RouteFollower(route.points, offRouteDistance: route.discipline.isBike ? 60 : 50);
    // Sofort aus der Form der Linie, ersetzt durch Hinweise aus dem Straßennetz, sobald sie geladen sind.
    _nav = TurnByTurn(ManeuverDetector.fromGeometry(route.points), discipline: route.discipline);
    unawaited(_loadDirections(route));
  }

  Future<void> _loadDirections(PlannedRoute route) async {
    try {
      final directions = await _directions(route);
      final nav = _nav;
      if (_disposed || nav == null || !identical(route, _route) || !directions.fromStreetData) return;
      _nav = TurnByTurn(directions, discipline: route.discipline)..continueFrom(nav);
      _changed();
    } on Object {
      // Die Hinweise aus der Form der Linie bleiben.
    }
  }

  void updateSettings(TrackSettings settings) {
    final before = _settings;
    _settings = settings;
    _onSettings(settings);
    if (before.voice && !settings.voice) _stopVoice();
    if (_phase == RecordPhase.running) _setAwake(settings.keepScreenOn);
    _changed();
  }

  // Ablauf

  /// Beginnen, auf Wunsch nach einem Countdown: Zeit, das Telefon einzustecken. Noch einmal tippen bricht ihn ab.
  void launch() {
    if (_countdown != null) {
      _stopCountdown();
      _changed();
      return;
    }
    if (_phase != RecordPhase.ready || (_problem?.canOpenSettings ?? false)) return;
    if (!_settings.countdown) {
      start();
      return;
    }
    _countdown = _countdownFrom;
    _say(const RideCue(tone: CueTone.countdown));
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      final left = _countdown! - 1;
      if (left <= 0) {
        if (!start()) _changed();
        return;
      }
      _countdown = left;
      _say(const RideCue(tone: CueTone.countdown));
      _changed();
    });
    _changed();
  }

  void _stopCountdown() {
    _countdownTimer?.cancel();
    _countdownTimer = null;
    _countdown = null;
  }

  /// Sofort beginnen; ohne Freigabe der Ortung bleibt es bei der Meldung.
  bool start() {
    _stopCountdown();
    if (_phase != RecordPhase.ready || (_problem?.canOpenSettings ?? false)) return false;
    final now = _clock();
    final recorder = _recorder = TrackRecorder(
      sport: _sport,
      // Bei einer Einheit setzen die Schritte die Runden, und die Erholung im Stehen zählt weiter.
      autoPause: _settings.autoPause && _workout == null,
      lapMeters: _workout == null ? _settings.lapMeters(_sport) : null,
    );
    final runner = _runner = _workout == null ? null : TrackWorkoutRunner(_workout!);
    _guard = TrackPaceGuard();
    _title = null;
    _cues = TrackCueTracker(minutes: _settings.cueMinutes, goal: _goal);
    _track
      ..clear()
      ..add([]);
    _recording = null;
    _logged = 0;
    _withoutSignal = 0;
    _signalLost = false;
    _phase = RecordPhase.running;
    _log.begin(
      start: now,
      header: _header(now, laps: [if (runner?.step case final step?) (start: 0, kind: step.kind)]),
    );
    final latest = _latest;
    recorder.start(
      now,
      from: latest != null && now.difference(latest.at) <= _freshFix ? latest.fix : null,
      kind: runner?.step?.kind,
    );
    _extendTrack();
    _useHeart();
    _setAwake(_settings.keepScreenOn);
    // Neu anmelden: ab jetzt auch bei gesperrtem Bildschirm.
    _listen();
    _startTimer();
    _say(TrackCues.started);
    if (runner != null) _say(runner.announce(_sport));
    _changed();
    return true;
  }

  String _header(DateTime start, {List<RideLapMark> laps = const []}) => RideLogFormat.header(
    title: _titleAt(start),
    route: true,
    laps: laps,
    sport: _sport,
    weight: _weight(),
    routeID: _route?.id,
  );

  void _startTimer() {
    _timer?.cancel();
    if (_ticks) _timer = Timer.periodic(const Duration(seconds: 1), (_) => tick());
  }

  void togglePause() {
    final recorder = _recorder;
    if (recorder == null || !isRunning) return;
    final now = _clock();
    if (recorder.isPaused) {
      recorder.resume(now);
      if (_fixes == null) {
        _listen();
        _useHeart();
      }
      _track.add([]);
      _say(TrackCues.resumed);
    } else {
      recorder.pause(now);
      _writeLog(force: true);
      _say(TrackCues.paused);
    }
    _changed();
  }

  /// Runde von Hand; in einer Einheit der nächste Schritt.
  void lap() {
    if (step != null) {
      if (_recorder?.state == TrackState.recording) _nextStep();
      _changed();
      return;
    }
    final event = _recorder?.lap(_clock());
    if (event != null) _handle([event]);
    _changed();
  }

  void finish() {
    final recorder = _recorder;
    if (recorder == null || !isRunning) return;
    recorder.finish(_clock());
    _timer?.cancel();
    _timer = null;
    _writeLog(force: true);
    _phase = RecordPhase.finished;
    _setAwake(false);
    _release();
    _onFinished(_recording = _record(recorder));
    _say(TrackCues.finished(meters: recorder.distance, seconds: recorder.samples.length));
    _changed();
  }

  RideRecording _record(TrackRecorder recorder) =>
      recorder.recording(title: _titleAt(recorder.startedAt ?? _clock()), weight: _weight(), sport: _sport);

  /// Fertige Aufzeichnung berichtigen; der Eintrag im Verlauf wird ersetzt.
  void edit({required String title, required TrackSport sport}) {
    final recorder = _recorder;
    if (recorder == null || _phase != RecordPhase.finished) return;
    final before = _titleAt(recorder.startedAt ?? _clock());
    _sport = sport;
    final name = title.trim();
    // Unverändert folgt der Name weiter der Sportart.
    if (name.isNotEmpty && name != before) _title = name;
    _onFinished(_recording = _record(recorder));
    _changed();
  }

  /// Versehentlich beendet: dieselbe Aufzeichnung weiterführen. Der Eintrag im Verlauf wird beim nächsten Ende ersetzt.
  void continueRecording() {
    final recorder = _recorder;
    if (recorder == null || _phase != RecordPhase.finished) return;
    final now = _clock();
    recorder.reopen(now);
    _phase = RecordPhase.running;
    _recording = null;
    _log
      ..begin(
        start: now,
        header: _header(recorder.startedAt ?? now, laps: recorder.lapMarks),
      )
      ..append(recorder.samples);
    _logged = recorder.samples.length;
    _continue(recorder);
    _say(TrackCues.reopened);
    _changed();
  }

  /// Vom System oder einem Absturz unterbrochene Aufzeichnung übernehmen: Sie steht in der Pause, „Weiter“ setzt sie
  /// fort. `false`, wenn sie zu alt ist oder schon eine andere läuft.
  bool restore(File file, RideRecording recording, {PlannedRoute? route}) {
    final sport = recording.sport;
    if (_phase != RecordPhase.ready || _viewers > 0 || sport == null) return false;
    if (_clock().difference(recording.end) > resumable) return false;
    _sport = sport;
    _setRoute(route);
    _goal = null;
    _workout = null;
    _runner = null;
    _title = recording.title;
    _recorder = TrackRecorder.restore(
      recording,
      sport: sport,
      autoPause: _settings.autoPause,
      lapMeters: _settings.lapMeters(sport),
    );
    _cues = TrackCueTracker(minutes: _settings.cueMinutes, from: recording.samples.length);
    _track.clear();
    DateTime? before;
    for (final sample in recording.samples) {
      final (latitude, longitude) = (sample.latitude, sample.longitude);
      if (latitude == null || longitude == null) continue;
      if (before == null || sample.time!.difference(before) > const Duration(seconds: 2)) _track.add([]);
      before = sample.time;
      final point = GeoPoint(latitude, longitude);
      final last = _track.last.lastOrNull;
      if (last == null || Geo.distance(last, point) >= 4) _track.last.add(point);
    }
    if (_track.isEmpty) _track.add([]);
    _log.resume(file);
    _logged = recording.samples.length;
    _recording = null;
    _withoutSignal = 0;
    _signalLost = false;
    _guard = TrackPaceGuard();
    _phase = RecordPhase.running;
    _setAwake(_settings.keepScreenOn);
    _startTimer();
    _changed();
    return true;
  }

  void _continue(TrackRecorder recorder) {
    _withoutSignal = 0;
    _signalLost = false;
    _track.add([]);
    _useHeart();
    _setAwake(_settings.keepScreenOn);
    _listen();
    _startTimer();
  }

  /// Zusammenfassung schließen: bereit für die nächste Aufzeichnung.
  void reset() {
    if (_phase != RecordPhase.finished) return;
    _reset();
    if (_viewers > 0) {
      _listen();
      _useHeart();
    }
    _changed();
  }

  void _reset() {
    _phase = RecordPhase.ready;
    _recorder = null;
    _recording = null;
    _goal = null;
    _workout = null;
    _runner = null;
    _pace = null;
    _title = null;
    _track.clear();
    _setRoute(null);
  }

  /// Knopf auf dem Sperrbildschirm.
  void perform(ControllerAction action) {
    if (action == ControllerAction.pauseResume) togglePause();
  }

  String _titleAt(DateTime start) => _title ?? _route?.name ?? _workout?.name ?? _sport.titleAt(start);

  // Ortung und Uhr

  void _listen() {
    unawaited(_fixes?.cancel());
    _retryAt = null;
    _fixes = _location
        .watch(background: _phase == RecordPhase.running)
        .listen(
          _onFix,
          onError: (Object error) {
            _problem = error is LocationProblem
                ? error
                : LocationProblem(tr('Der Standort lässt sich gerade nicht bestimmen.'));
            _retryAt = _clock().add(_retryAfter);
            _changed();
          },
          onDone: () => _retryAt ??= _clock().add(_retryAfter),
        );
    unawaited(_checkPrecision());
  }

  /// Nach einer Meldung (z. B. Freigabe in den Einstellungen erteilt) erneut orten.
  void retryLocation() {
    _problem = null;
    _listen();
    _changed();
  }

  Future<void> _checkPrecision() async {
    final precise = await _location.isPrecise();
    if (_disposed || precise == _precise) return;
    _precise = precise;
    _changed();
  }

  void _onFix(TrackFix fix) {
    final now = _clock();
    if (_latest == null) unawaited(_checkPrecision());
    _latest = (fix: fix, at: now);
    _problem = null;
    final recorder = _recorder;
    if (isRunning && recorder != null) {
      recorder.heartRate(heartRate, now);
      _handle(recorder.addFix(fix, now: now));
      if (recorder.state != TrackState.paused) {
        _extendTrack();
        if (fix.isUsable) _follow(fix.point);
      }
    }
    _changed();
  }

  /// Jede Sekunde.
  void tick() {
    final recorder = _recorder;
    if (recorder == null || !isRunning) return;
    final now = _clock();
    if (_retryAt case final at? when !now.isBefore(at)) _listen();
    recorder.heartRate(heartRate, now);
    _handle(recorder.tick(now));
    final seconds = recorder.elapsed(now);
    if (recorder.state == TrackState.recording) {
      final cues = _cues.update(
        seconds: seconds,
        meters: recorder.distance,
        time: (seconds) => TrackCues.time(
          seconds: seconds,
          meters: recorder.distance,
          sport: _sport,
          fields: _settings.fields,
          speed: recorder.currentSpeed(now),
          heartRate: heartRate,
        ),
      );
      cues.forEach(_say);
      _guide(recorder, now, seconds);
    }
    _watchSignal(recorder, now);
    _writeLog();
    _changed();
  }

  /// Schritte der Einheit und Zielpace.
  void _guide(TrackRecorder recorder, DateTime now, int seconds) {
    if (_runner case final runner? when !runner.isDone) {
      if (runner.isDue(seconds: seconds, meters: recorder.distance)) {
        _nextStep();
      } else {
        runner.cues(seconds: seconds, meters: recorder.distance).forEach(_say);
      }
    }
    final cue = _guard.update(target: targetPace, speed: recorder.currentSpeed(now), seconds: seconds);
    if (cue != null) _say(cue);
  }

  void _nextStep() {
    final (recorder, runner) = (_recorder, _runner);
    if (recorder == null || runner == null) return;
    final now = _clock();
    final finished = runner.step;
    final next = runner.next?.kind;
    final event = recorder.lap(now, next: next);
    if (event != null) _log.lap(recorder.lapMarks[event.lap.number].start, kind: next);
    runner.advance(seconds: recorder.elapsed(now), meters: recorder.distance);
    _say(runner.announce(_sport, finished: finished?.kind == WorkoutStepKind.interval ? event?.lap : null));
  }

  void _watchSignal(TrackRecorder recorder, DateTime now) {
    if (recorder.state == TrackState.paused) return;
    if (signal == TrackSignal.none) {
      _withoutSignal++;
      if (_withoutSignal == _signalLostAfter) {
        _signalLost = true;
        _say(TrackCues.signalLost);
      }
    } else {
      _withoutSignal = 0;
      if (_signalLost) _say(TrackCues.signalBack);
      _signalLost = false;
    }
  }

  void _handle(List<TrackEvent> events) {
    for (final event in events) {
      switch (event) {
        case TrackLapEvent():
          _log.lap(_recorder!.lapMarks[event.lap.number].start);
          _say(TrackCues.lap(event, sport: _sport, fields: _settings.fields));
        case TrackAutoPauseEvent(:final paused):
          _say(paused ? TrackCues.autoPaused : TrackCues.resumed);
      }
    }
  }

  void _extendTrack() {
    final point = _recorder?.position;
    if (point == null || _track.isEmpty) return;
    final last = _track.last.lastOrNull;
    if (last == null || Geo.distance(last, point) >= 4) _track.last.add(point);
  }

  void _follow(GeoPoint point) {
    final (route, follower, nav) = (_route, _follower, _nav);
    if (route == null || follower == null || nav == null) return;
    final before = _following;
    final state = _following = follower.update(point);
    if (state.isOffRoute && !(before?.isOffRoute ?? false)) {
      _alert((
        kind: RecordAlertKind.offRoute,
        title: tr('Abseits der Route'),
        body: tr('{0} neben „{1}“ – zurück zur Linie.', [Units.shortDistance(state.offRouteMeters), route.name]),
      ));
    } else if (!state.isOffRoute && (before?.isOffRoute ?? false)) {
      _alert((kind: RecordAlertKind.backOnRoute, title: '', body: ''));
    }
    if (state.arrived && !(before?.arrived ?? false)) {
      _alert((kind: RecordAlertKind.arrived, title: tr('Ziel erreicht'), body: tr('„{0}“ geschafft.', [route.name])));
    }
    final guidance = _guidance = nav.update(
      progressMeters: state.progressMeters,
      offRoute: state.isOffRoute,
      arrived: state.arrived,
    );
    for (final sentence in guidance.speech) {
      _say(RideCue(speech: sentence));
    }
  }

  void _say(RideCue cue) {
    if (_settings.voice) _onCue(cue);
  }

  void _writeLog({bool force = false}) {
    final recorder = _recorder;
    if (recorder == null) return;
    final open = recorder.samples.length - _logged;
    if (open == 0 || (!force && open < _logEvery)) return;
    _log.append(recorder.samples.skip(_logged).toList());
    _logged = recorder.samples.length;
  }

  void _useHeart() {
    if (_usesHeart) return;
    _usesHeart = true;
    _heart.acquire();
  }

  void _release() {
    _stopCountdown();
    unawaited(_fixes?.cancel());
    _fixes = null;
    _retryAt = null;
    _latest = null;
    if (_usesHeart) _heart.release();
    _usesHeart = false;
  }

  void _setAwake(bool on) {
    if (on == _awake) return;
    _awake = on;
    unawaited(_screenAwake(on));
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    // Benutzerwechsel mitten in der Aufzeichnung: Der Zwischenstand geht beim nächsten Öffnen in den Verlauf.
    if (isRunning) {
      _recorder?.finish(_clock());
      _writeLog(force: true);
      _stopVoice();
    }
    _setAwake(false);
    _release();
    super.dispose();
  }
}
