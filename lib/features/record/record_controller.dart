import 'dart:async';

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

  /// Ältere Messungen taugen nicht als Startpunkt.
  static const _freshFix = Duration(seconds: 10);

  TrackSettings _settings;
  TrackSport _sport;
  PlannedRoute? _route;
  TrackGoal? _goal;
  RecordPhase _phase = RecordPhase.ready;
  TrackRecorder? _recorder;
  TrackCueTracker _cues = TrackCueTracker();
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

  /// Fortschritt zum Ziel bzw. auf der Route (0–1); `null` ohne.
  double? get progress =>
      _route != null ? _following?.fraction ?? 0 : _goal?.progress(meters: distance, seconds: elapsed);

  // Seite

  /// Seite offen: Vor dem Start schon orten, damit die ersten Meter zählen. [sport] und [route] sind die Vorauswahl; eine
  /// laufende Aufzeichnung bleibt, wie sie ist. Meldet sich erst nach dem Aufbau der Seite.
  void open({TrackSport? sport, PlannedRoute? route}) {
    _viewers++;
    if (_phase == RecordPhase.finished) _reset();
    if (_phase == RecordPhase.ready) {
      if (sport != null) _sport = sport;
      if (route != null) _choose(route);
      _listen();
      _useHeart();
    }
    scheduleMicrotask(_changed);
  }

  /// Seite zu: Ohne laufende Aufzeichnung ist die Ortung aus.
  void close() {
    if (_viewers > 0) _viewers--;
    if (_viewers == 0 && _phase != RecordPhase.running) _release();
  }

  // Vorbereitung

  void setSport(TrackSport sport) {
    if (_phase != RecordPhase.ready || sport == _sport) return;
    _sport = sport;
    if (_route case final route? when !sport.fits(route.discipline)) _setRoute(null);
    updateSettings(_settings.copyWith(sport: sport));
  }

  void setGoal(TrackGoal? goal) {
    if (_phase != RecordPhase.ready) return;
    _goal = goal;
    if (goal != null) _setRoute(null);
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

  /// Beginnen; ohne Freigabe der Ortung bleibt es bei der Meldung.
  bool start() {
    if (_phase != RecordPhase.ready || (_problem?.canOpenSettings ?? false)) return false;
    final now = _clock();
    final recorder = _recorder = TrackRecorder(
      sport: _sport,
      autoPause: _settings.autoPause,
      lapMeters: _settings.lapMeters(_sport),
    );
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
      header: RideLogFormat.header(title: _titleAt(now), route: true, sport: _sport, weight: _weight()),
    );
    final latest = _latest;
    recorder.start(now, from: latest != null && now.difference(latest.at) <= _freshFix ? latest.fix : null);
    _extendTrack();
    _useHeart();
    _setAwake(_settings.keepScreenOn);
    // Neu anmelden: ab jetzt auch bei gesperrtem Bildschirm.
    _listen();
    if (_ticks) _timer = Timer.periodic(const Duration(seconds: 1), (_) => tick());
    _say(TrackCues.started);
    _changed();
    return true;
  }

  void togglePause() {
    final recorder = _recorder;
    if (recorder == null || !isRunning) return;
    final now = _clock();
    if (recorder.isPaused) {
      recorder.resume(now);
      _track.add([]);
      _say(TrackCues.resumed);
    } else {
      recorder.pause(now);
      _writeLog(force: true);
      _say(TrackCues.paused);
    }
    _changed();
  }

  /// Runde von Hand.
  void lap() {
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
    final recording = _recording = recorder.recording(
      title: _titleAt(recorder.startedAt ?? _clock()),
      weight: _weight(),
    );
    _onFinished(recording);
    _say(TrackCues.finished(meters: recorder.distance, seconds: recorder.samples.length));
    _changed();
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
    _track.clear();
    _setRoute(null);
  }

  /// Knopf auf dem Sperrbildschirm.
  void perform(ControllerAction action) {
    if (action == ControllerAction.pauseResume) togglePause();
  }

  String _titleAt(DateTime start) => _route?.name ?? _sport.titleAt(start);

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
                : const LocationProblem('Der Standort lässt sich gerade nicht bestimmen.');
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
    }
    _watchSignal(recorder, now);
    _writeLog();
    _changed();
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
        title: 'Abseits der Route',
        body: '${state.offRouteMeters.round()} m neben „${route.name}“ – zurück zur Linie.',
      ));
    } else if (!state.isOffRoute && (before?.isOffRoute ?? false)) {
      _alert((kind: RecordAlertKind.backOnRoute, title: '', body: ''));
    }
    if (state.arrived && !(before?.arrived ?? false)) {
      _alert((kind: RecordAlertKind.arrived, title: 'Ziel erreicht', body: '„${route.name}“ geschafft.'));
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
