import 'dart:async';
import 'dart:math' as math;

import 'package:coach_core/coach_core.dart';
import 'package:flutter/foundation.dart';

import '../../services/trainer/ride_log.dart';
import '../../services/trainer/trainer_devices.dart';

part 'indoor_ride_goal.dart';

/// Eine Fahrt in AIronQuads (Entscheidung vom 13.12.2026): jede Sekunde Werte aufzeichnen, Widerstand nachführen und
/// Schaltbefehle des Controllers umsetzen. In der freien Fahrt schaltet der Controller die Gänge, im ERG-Modus
/// verschiebt er das Ziel um je 5 W.
class IndoorRideController extends ChangeNotifier {
  IndoorRideController({
    required this.devices,
    required this.heartRateMonitor,
    required this._setup,
    this.onBikeChanged,
    required this._ftp,
    this.currentFtp,
    this.log,
    this.onFinished,
    this.onFuelRequest,
    ShiftingMode? shifting,
    this.onShiftingChanged,
    int gradeFeel = GradeFeel.standard,
    this.onGradeFeelChanged,
    int gearHardness = GearHardness.standard,
    this.onGearHardnessChanged,
    this._maxGrade,
    this.onMaxGradeChanged,
    this.records,
    this.onRecords,
    this._autoPause = false,
    this.onAutoPauseChanged,
    this._cues = RideCueMode.voice,
    this.onCuesChanged,
    this.onCue,
    this.tick = const Duration(seconds: 1),
    DateTime Function()? clock,
  }) : _chosenShifting = shifting,
       _gradeFeel = GradeFeel.clamp(gradeFeel),
       _gearHardness = GearHardness.clamp(gearHardness),
       _clock = clock ?? DateTime.now {
    _actions = devices.actions.listen(perform);
  }

  final TrainerDevices devices;

  /// Puls vom Pulssender (sonst vom Trainer, falls er einen weiterreicht).
  final int? Function() heartRateMonitor;
  RideSetup _setup;

  /// Fahrer und Rad für die Physik.
  RideSetup get setup => _setup;
  final void Function(BikeType bike)? onBikeChanged;

  /// FTP für Einheiten und Rampentest; `null` = unbekannt. Beim Start der Fahrt frisch gelesen ([currentFtp]).
  int? get ftp => _ftp;
  int? _ftp;
  final int? Function()? currentFtp;

  /// Zwischenstand auf dem Gerät: Bricht die App ab, geht die Fahrt nicht verloren.
  final RideLog? log;
  int _logged = 0;

  /// Bekommt die Aufzeichnung, sobald die Fahrt endet (Speichern im Verlauf).
  final void Function(RideRecording recording)? onFinished;

  /// Abhaken der Einnahme (Index), wenn gerade keine Karte der Verpflegung zu sehen ist.
  final void Function(int index)? onFuelRequest;
  final void Function(ShiftingMode? mode)? onShiftingChanged;
  final void Function(int percent)? onGradeFeelChanged;
  final void Function(int percent)? onGearHardnessChanged;
  final void Function(int? percent)? onMaxGradeChanged;

  /// Bestzeiten des Benutzers (für Ghost und neue Bestwerte) und wohin sie nach der Fahrt gehen.
  final RideRecords Function()? records;
  final void Function(RideRecords records)? onRecords;
  final void Function(bool on)? onAutoPauseChanged;
  final void Function(RideCueMode mode)? onCuesChanged;

  /// Gibt eine Ansage aus ([RideVoice]); was davon kommt, entscheidet [cues].
  final void Function(RideCue cue)? onCue;
  final Duration tick;
  final DateTime Function() _clock;

  /// Schritt des Ziels im ERG-Modus je Tastendruck (Vorgabe; bei festen Watt wählbar, [ergStepWatts]).
  static const ergStep = 5;

  /// So oft (Sekunden) geht der Zwischenstand aufs Gerät.
  static const logEvery = 15;

  static const RideLimit _open = (meters: null, seconds: null);

  late final StreamSubscription<ControllerAction> _actions;
  final _fuelRequests = StreamController<int>.broadcast();

  /// Eine Taste will die fällige Einnahme (Index in `fuel.intra`) abhaken.
  Stream<int> get fuelRequests => _fuelRequests.stream;
  Timer? _timer;

  RideKind _kind = RideKind.free;
  TrainerWorkout? _workout;
  IndoorRoute? _route;
  RideLimit _limit = _open;
  bool _goalReached = false;

  /// Strecke zum Weiterfahren nach Distanz oder Zeit ([RideGoal.onward]); `null` = die Fahrt endet am Ziel.
  IndoorRoute? _onward;

  /// Gefahrene Meter am Ziel, wenn danach weitergefahren wird, und die Bestwerte von dort.
  double? _goalMeters;
  List<String> _goalNews = const [];
  bool _routeErg = true;

  /// Rennplan auf der Strecke (ohne Workout) und ob der Trainer dessen Watt hält.
  PacingPlan? _pacing;
  bool _pacingErg = false;

  /// Verschiebung der Watt durch die Pulszone des laufenden Abschnitts ([HeartRateErg]).
  int _pulseOffset = 0;
  int? _pulseSegment;
  RideResult? _ghost;
  List<String> _recordNews = const [];
  FuelPlan? _fuel;
  String? _fuelPlanID;
  List<RideFuelState> _fuelStates = const [];
  RideWind _wind = RideWind.calm;
  double _headwind = 0;
  int _gradeFeel;
  int _gearHardness;
  int? _maxGrade;
  List<RouteClimb> _climbs = const [];
  RidePhase _phase = RidePhase.ready;
  int _gear = VirtualGears.startGear;
  double _gradePercent = 0;
  int _ergOffset = 0;
  int _ergStep = ergStep;
  ShiftingMode? _chosenShifting;
  int _elapsed = 0;
  double _speed = 0;
  double _distance = 0;
  final _samples = <RideSample>[];
  TrainerCommand? _lastCommand;
  int _sinceCommand = 0;
  int? _testFtp;
  RideSummary? _summary;
  RideRecording? _recording;
  bool _autoPause;
  bool _autoPaused = false;
  int _idleSeconds = 0;
  RideCueMode _cues;
  final _cueTracker = RideCueTracker();

  /// Beginn des laufenden Abschnitts ohne Pause und Index seines ersten Messwerts: jeder Messwert bekommt die Uhrzeit
  /// am Ende seiner Sekunde (gleichmäßig, auch wenn der Takt etwas schwankt).
  DateTime? _stretchStart;
  int _stretchFirst = 0;

  RideKind get kind => _kind;
  TrainerWorkout? get workout => _workout;

  /// Gefahrene Strecke (nur bei [RideKind.route]).
  IndoorRoute? get route => _route;

  /// Grenze der Fahrt auf der Strecke (Wunschdistanz oder -dauer); ohne Grenze endet sie am Ziel der Strecke.
  RideLimit get limit => _limit;

  /// Noch zu fahrende Sekunden bis zur Wunschdauer; `null` ohne Dauer.
  int? get remainingSeconds => switch (_limit.seconds) {
    final seconds? => (seconds - _elapsed).clamp(0, seconds),
    null => null,
  };

  /// Noch zu fahrende Meter bis zur Wunschdistanz (über Runden hinweg); `null` ohne Distanz.
  double? get remainingMeters => switch (_limit.meters) {
    final meters? => (meters - _distance).clamp(0, meters).toDouble(),
    null => null,
  };

  /// Ziel erreicht: am Ziel der Strecke, nach der Wunschdistanz oder -dauer, am Ende der Einheit – auch wenn es
  /// danach weiterging ([pastGoal]).
  bool get goalReached => _goalReached;

  /// Nach Distanz bzw. Zeit geht es weiter, bis die Fahrt beendet wird (Wunsch vom 15.12.2026).
  bool get pastGoal => _goalMeters != null;

  /// Workout auf einer Strecke im ERG (sonst bestimmt die Steigung den Widerstand).
  bool get routeErg => _routeErg;

  /// Verschiebung der Watt durch die Pulszone (0 ohne Pulszone).
  int get pulseOffset => _pulseOffset;

  /// Beste frühere Fahrt mit derselben Strecke und demselben Ziel, gegen die gefahren wird; `null` ohne.
  RideResult? get ghost => _ghost;

  /// Neue Bestwerte der beendeten Fahrt.
  List<String> get recordNews => _recordNews;

  /// Verpflegungsplan zur Fahrt (Fuel Planner); `null` ohne.
  FuelPlan? get fuel => _fuel;

  /// Markierung der Einträge im Ernährungstagebuch (je Fahrt eine).
  String? get fuelPlanID => _fuelPlanID;

  /// Stand je Einnahme unterwegs (gleiche Reihenfolge wie `fuel.intra`).
  List<RideFuelState> get fuelStates => List.unmodifiable(_fuelStates);

  /// Fällige Einnahme (Index in `fuel.intra`); `null`, wenn gerade nichts dran ist.
  int? get fuelDue => switch (_fuel) {
    final plan? => RideFuel.due(plan, _elapsed, _fuelStates),
    null => null,
  };

  /// Nächste Einnahme, die noch nicht dran ist.
  int? get fuelNext => switch (_fuel) {
    final plan? => RideFuel.next(plan, _elapsed),
    null => null,
  };

  /// Einnahme abhaken oder auslassen (auch wieder öffnen, z. B. bei „Rückgängig“).
  void markFuel(int index, RideFuelState state) {
    if (index < 0 || index >= _fuelStates.length || _fuelStates[index] == state) return;
    _fuelStates[index] = state;
    notifyListeners();
  }

  /// Wind auf der Strecke (wie im Wetterbericht).
  RideWind get wind => _wind;

  /// Gegenwind in Fahrerhöhe (m/s) an der aktuellen Stelle; Rückenwind negativ.
  double get headwind => _headwind;

  /// Steigungsgefühl in Prozent (nur auf Strecken).
  int get gradeFeel => _gradeFeel;

  /// Wie schwer die oberen Gänge sind (100 % wie Zwift, [GearHardness]).
  int get gearHardness => _gearHardness;
  RidePhase get phase => _phase;

  /// Automatische Pause eingeschaltet ([AutoPause]).
  bool get autoPause => _autoPause;

  /// Die Fahrt wartet auf den nächsten Tritt (automatische Pause; die Phase bleibt „fährt“).
  bool get autoPaused => _autoPaused;
  int get gear => _gear;
  double get gradePercent => _gradePercent;
  int get ergOffset => _ergOffset;

  /// Watt je Schaltvorgang im ERG-Modus dieser Fahrt.
  int get ergStepWatts => _ergStep;
  int get elapsed => _elapsed;

  /// Virtuelles Tempo in km/h (aus Leistung, Steigung und Gewicht).
  double get speedKmh => _speed * 3.6;
  double get distanceMeters => _distance;
  List<RideSample> get samples => List.unmodifiable(_samples);

  /// Ergebnis des Rampentests (75 % der besten Minute); `null`, solange keine Minute gefahren ist.
  int? get testFtp => _testFtp;
  RideSummary? get summary => _summary;

  /// Aufzeichnung der beendeten Fahrt (FIT-Datei, Eintrag im Verlauf).
  RideRecording? get recording => _recording;

  bool get isErg =>
      _kind == RideKind.workout ||
      isFtpTest ||
      ((_kind == RideKind.zone2 || _kind == RideKind.power) && _workout != null) ||
      (_kind == RideKind.route && _workout != null && _routeErg) ||
      (_kind == RideKind.route && _pacing != null && _pacingErg);

  /// Rennplan der Fahrt (nur auf einer Strecke ohne Workout).
  PacingPlan? get pacing => _pacing;

  /// Plan-Watt an der aktuellen Stelle (ohne Verschiebung).
  int? get pacingWatts => _pacing?.wattsAt(_distance);

  /// Sekunden vor (+) oder hinter (−) dem Plan an der aktuellen Stelle; `null` ohne Plan oder vor dem ersten Meter.
  int? get pacingAhead {
    final pacing = _pacing;
    if (pacing == null || _distance <= 0) return null;
    return (pacing.secondsAt(_distance) - _elapsed).round();
  }

  /// Mittlere Leistung der letzten [seconds] Sekunden (ohne Pausen); `null` ohne Messwerte.
  int? recentPower({int seconds = 30}) {
    final recent = [for (final sample in _samples.skip(math.max(0, _samples.length - seconds))) ?sample.power];
    if (recent.isEmpty) return null;
    return (recent.reduce((a, b) => a + b) / recent.length).round();
  }

  /// Schaltung, mit der gefahren wird; ohne Wahl schaltet der Trainer selbst, wenn er kann, sonst rechnet die App –
  /// auch, wenn die Strecke steiler ist, als der Trainer im SIM-Modus schafft ([routeBeyondTrainer]). „Im Trainer“
  /// ohne antwortende Zwift-Schaltung rechnet ebenfalls die App ([shiftingUnavailable]): sonst bliebe der Gang ohne
  /// Wirkung.
  ShiftingMode get shifting => switch (_chosenShifting) {
    ShiftingMode.trainer when !devices.hasVirtualGears => ShiftingMode.simulated,
    final chosen? => chosen,
    null => devices.hasVirtualGears && !routeBeyondTrainer ? ShiftingMode.trainer : ShiftingMode.simulated,
  };

  /// Gewählte Schaltung; `null` = automatisch.
  ShiftingMode? get chosenShifting => _chosenShifting;
  bool get shiftingChosen => _chosenShifting != null;

  /// „Im Trainer“ gewählt, aber die Zwift-Schaltung des Trainers antwortet (noch) nicht.
  bool get shiftingUnavailable => _chosenShifting == ShiftingMode.trainer && !devices.hasVirtualGears;

  /// Steigung in Prozent, die der Trainer im SIM-Modus schafft; `null` = keine Grenze bekannt.
  int? get maxGrade => _maxGrade;

  /// Die Strecke ist steiler, als der Trainer im SIM-Modus schafft.
  bool get routeBeyondTrainer =>
      _route != null && TrainerGradeLimit.exceeded(_route!, _maxGrade, gradeFeel: _gradeFeel);

  /// Anstieg, in dem der Fahrer gerade ist, sonst der nächste (nur auf Strecken).
  ClimbAhead? get climbAhead {
    final route = _route;
    if (route == null) return null;
    return RouteClimbs.ahead(_climbs, route.at(_distance).lapDistance, isLoop: route.isLoop, lapLength: route.length);
  }

  /// Was der Trainer zuletzt bekommen hat (zur Anzeige des Widerstands).
  TrainerCommand? get lastCommand => _lastCommand;

  TrainerPosition? get position => _workout?.at(_elapsed);

  /// Zielleistung im ERG-Modus (mit Verschiebung durch den Controller).
  int? get targetWatts {
    final watts = position?.targetWatts ?? (_pacingErg ? pacingWatts : null);
    if (watts == null) return null;
    return (watts + _ergOffset + _pulseOffset).clamp(0, 2000);
  }

  void start({
    RideKind kind = RideKind.free,
    TrainerWorkout? workout,
    IndoorRoute? route,
    RideWind wind = RideWind.calm,
    RideLimit limit = _open,
    IndoorRoute? onward,
    bool routeErg = true,
    PacingPlan? pacing,
    bool pacingErg = false,
    FuelPlan? fuel,
    bool ghost = true,
    int? ergStep,
  }) {
    if (currentFtp case final current?) _ftp = current();
    _kind = kind == RideKind.route && route == null ? RideKind.free : kind;
    _workout = switch (_kind) {
      RideKind.free => null,
      RideKind.workout || RideKind.route || RideKind.zone2 || RideKind.power => workout,
      RideKind.rampTest => RampTest.workout(ftp: ftp),
      RideKind.ftpTest20 => TwentyMinuteTest.workout(ftp: ftp),
    };
    _route = _kind == RideKind.route ? route : null;
    // Zone 2 und feste Watt nach Zeit oder Distanz haben keine Strecke, aber eine Grenze.
    _limit = (_route == null && _kind != RideKind.zone2 && _kind != RideKind.power) ? _open : limit;
    _goalReached = false;
    _onward = _route == null ? null : onward;
    _goalMeters = null;
    _goalNews = const [];
    // Ohne ERG am Trainer bleibt nur die Simulation.
    _routeErg = routeErg && devices.canHoldPower;
    _pacing = _kind == RideKind.route && _workout == null ? pacing : null;
    _pacingErg = _pacing != null && pacingErg && devices.canHoldPower;
    _pulseOffset = 0;
    _pulseSegment = null;
    _ghost = ghost && _route != null ? records?.call().best[RideRecords.keyOf(_route!, _limit)] : null;
    _recordNews = const [];
    _fuel = fuel;
    _fuelPlanID = fuel == null ? null : 'squads-${_clock().millisecondsSinceEpoch}';
    _fuelStates = List.filled(fuel?.intra.length ?? 0, RideFuelState.open);
    _climbs = _route == null ? const [] : RouteClimbs.find(_route!);
    _wind = _route == null ? RideWind.calm : wind;
    _headwind = 0;
    if (_route case final route?) _follow(route.at(0));
    _phase = RidePhase.riding;
    _elapsed = 0;
    _speed = 0;
    _distance = 0;
    _samples.clear();
    _ergOffset = 0;
    _ergStep = ergStep ?? IndoorRideController.ergStep;
    _testFtp = null;
    _summary = null;
    _recording = null;
    _logged = 0;
    log?.begin(
      start: _clock(),
      header: RideLogFormat.header(title: _recordingTitle, route: _route != null, laps: _laps, ftp: _ftp),
    );
    _beginStretch();
    _lastCommand = null;
    _sinceCommand = 0;
    _timer?.cancel();
    _timer = Timer.periodic(tick, (_) => _onTick());
    // Mit automatischer Pause läuft die Zeit erst mit dem ersten Tritt; bis dahin tritt es sich leicht an.
    _waitForPedaling();
    _cueTracker.reset();
    if (_workout case final workout?) RideCues.workout(workout, 0).forEach(_say);
    notifyListeners();
  }

  void pause() {
    if (_phase != RidePhase.riding) return;
    _phase = RidePhase.paused;
    _writeLog();
    _autoPaused = false;
    _timer?.cancel();
    // Ohne Ziel tritt es sich leicht, bis es weitergeht.
    _lightResistance();
    notifyListeners();
  }

  void resume() {
    if (_phase != RidePhase.paused) return;
    _phase = RidePhase.riding;
    _beginStretch();
    _timer = Timer.periodic(tick, (_) => _onTick());
    _waitForPedaling();
    notifyListeners();
  }

  /// Ansagen und Töne während der Fahrt (Auftrag vom 14.12.2026).
  RideCueMode get cues => _cues;

  void setCues(RideCueMode mode) {
    if (mode == _cues) return;
    _cues = mode;
    onCuesChanged?.call(mode);
    notifyListeners();
  }

  /// Stand ansagen (Controller-Taste „Ansage wiederholen“); auf ausdrücklichen Wunsch auch ohne Ansagen.
  void announce() {
    if (_phase == RidePhase.ready) return;
    final route = _route;
    final position = this.position;
    final speech = RideCues.summary(
      position: position,
      offset: _ergOffset,
      watts: position == null ? recentPower(seconds: 3) : null,
      remainingMeters:
          remainingMeters ?? (route != null && !route.isLoop ? math.max(0.0, route.length - _distance) : null),
    );
    onCue?.call(RideCue(speech: speech));
  }

  void _say(RideCue cue) {
    if (RideCues.allowed(cue, _cues) case final allowed?) onCue?.call(allowed);
  }

  /// Automatische Pause ein- oder ausschalten; aus geht es sofort weiter.
  void setAutoPause(bool on) {
    if (on == _autoPause) return;
    _autoPause = on;
    onAutoPauseChanged?.call(on);
    _idleSeconds = 0;
    if (!on && _autoPaused) _continueAfterPause();
    notifyListeners();
  }

  bool get _autoPauses => _autoPause && !isFtpTest;

  /// Rampe oder 20-Minuten-Test: ohne automatische Pause, am Ende mit FTP ([testFtp]).
  bool get isFtpTest => _kind == RideKind.rampTest || _kind == RideKind.ftpTest20;

  /// Es wird gerade gefahren (keine Pause).
  bool get pedaling => _active;

  /// Fährt und wartet nicht auf den nächsten Tritt: Befehle gehen an den Trainer.
  bool get _active => _phase == RidePhase.riding && !_autoPaused;

  /// Nach Start oder „Weiter“: mit automatischer Pause bis zum ersten Tritt warten, sonst gleich den Widerstand setzen.
  void _waitForPedaling() {
    _idleSeconds = 0;
    _autoPaused = _autoPauses;
    if (_autoPaused) {
      _lightResistance();
    } else {
      _send(force: true);
    }
  }

  void _continueAfterPause() {
    _autoPaused = false;
    _idleSeconds = 0;
    _beginStretch();
    _send(force: true);
  }

  /// Beendet die Fahrt und wertet sie aus.
  void finish() {
    if (_phase == RidePhase.finished || _phase == RidePhase.ready) return;
    _timer?.cancel();
    _timer = null;
    _phase = RidePhase.finished;
    _autoPaused = false;
    _summary = RideSummary.of(_samples);
    _recording = RideRecording(title: _recordingTitle, samples: _samples, route: _route != null, laps: _laps, ftp: ftp);
    _writeLog();
    if (onFinished case final finished?) {
      finished(_recording!);
    } else {
      log?.release();
    }
    _testFtp = _ftpFromTest();
    _updateRecords();
    unawaited(devices.apply(const SetSimulation(0)));
    notifyListeners();
  }

  /// Zurück zur Auswahl.
  void reset() {
    _timer?.cancel();
    _timer = null;
    _phase = RidePhase.ready;
    _autoPaused = false;
    _workout = null;
    _route = null;
    _pacing = null;
    _pacingErg = false;
    _limit = _open;
    _goalReached = false;
    _onward = null;
    _goalMeters = null;
    _goalNews = const [];
    _pulseOffset = 0;
    _pulseSegment = null;
    _ghost = null;
    _recordNews = const [];
    _fuel = null;
    _fuelPlanID = null;
    _fuelStates = const [];
    _wind = RideWind.calm;
    _headwind = 0;
    _kind = RideKind.free;
    _gradePercent = 0;
    notifyListeners();
  }

  /// Steigungsgrenze des Trainers ändern (`null` = keine Grenze).
  void setMaxGrade(int? percent) {
    if (percent == _maxGrade) return;
    _maxGrade = percent;
    onMaxGradeChanged?.call(percent);
    if (_active) _send(force: true);
    notifyListeners();
  }

  /// Steigungsgefühl (50–150 %): Anstiege fühlen sich steiler oder flacher an.
  void setGradeFeel(int percent) {
    final value = GradeFeel.clamp(percent);
    if (value == _gradeFeel) return;
    _gradeFeel = value;
    onGradeFeelChanged?.call(value);
    if (_active && _route != null) _send(force: true);
    notifyListeners();
  }

  /// Radtyp wechseln (Luft- und Rollwiderstand, Gewicht); wirkt sofort auf Tempo und Widerstand.
  void setBike(BikeType bike) {
    if (bike == _setup.bike) return;
    _setup = _setup.withBike(bike);
    onBikeChanged?.call(bike);
    if (_active) _send(force: true);
    notifyListeners();
  }

  void setGearHardness(int percent) {
    final value = GearHardness.clamp(percent);
    if (value == _gearHardness) return;
    _gearHardness = value;
    onGearHardnessChanged?.call(value);
    if (_active) _send(force: true);
    notifyListeners();
  }

  /// Schalten: +1 schwerer, −1 leichter. Im ERG-Modus verschiebt es das Ziel.
  void shift(int delta) {
    if (isErg) {
      _ergOffset += delta * _ergStep;
    } else {
      final next = VirtualGears.clamp(_gear + delta);
      if (next == _gear) return;
      _gear = next;
    }
    if (_active) _send(force: true);
    notifyListeners();
  }

  /// Steigung der freien Fahrt (−5 bis +15 %); auf einer Strecke bestimmt sie das Höhenprofil.
  void setGrade(double percent) {
    if (_kind == RideKind.route) return;
    final value = (percent.clamp(-5, 15) * 2).round() / 2;
    if (value == _gradePercent) return;
    _gradePercent = value;
    if (_active) _send(force: true);
    notifyListeners();
  }

  /// `null` = automatisch.
  void setShifting(ShiftingMode? mode) {
    if (mode == _chosenShifting) return;
    _chosenShifting = mode;
    onShiftingChanged?.call(mode);
    if (_active) _send(force: true);
    notifyListeners();
  }

  /// Befehl einer Controller-Taste (Belegung frei, Auftrag vom 14.12.2026) oder eines Knopfs auf dem Sperrbildschirm.
  void perform(ControllerAction action) {
    if (_phase == RidePhase.finished) return;
    switch (action) {
      case ControllerAction.shiftUp:
        shift(1);
      case ControllerAction.shiftDown:
        shift(-1);
      case ControllerAction.pauseResume:
        if (_phase == RidePhase.riding) {
          pause();
        } else if (_phase == RidePhase.paused) {
          resume();
        }
      case ControllerAction.fuelTaken:
        // Abhaken samt Ernährungstagebuch: die Karte der Verpflegung, ohne sie (Bildschirm gesperrt) [onFuelRequest].
        if (fuelDue case final due?) {
          if (_fuelRequests.hasListener) {
            _fuelRequests.add(due);
          } else {
            onFuelRequest?.call(due);
          }
        }
      case ControllerAction.announce:
        announce();
    }
  }

  void _onTick() {
    final power = devices.power;
    final cadence = devices.cadence;
    final heartRate = heartRateMonitor() ?? devices.heartRate;
    if (_autoPauses) {
      if (_autoPaused) {
        if (!AutoPause.pedaling(power: power, cadence: cadence)) return;
        _continueAfterPause();
      } else if (AutoPause.idle(
        power: power,
        cadence: cadence,
        speed: _speed,
        workoutClock: _kind == RideKind.workout,
      )) {
        _idleSeconds += 1;
        if (_idleSeconds >= AutoPause.seconds) {
          _autoPaused = true;
          _idleSeconds = 0;
          _speed = 0;
          _lightResistance();
          notifyListeners();
          return;
        }
      } else {
        _idleSeconds = 0;
      }
    }
    if (_route case final route?) _follow(route.at(_distance));
    // Auch im ERG bestimmt auf einer Strecke die Steigung das Tempo.
    final grade = isErg && _route == null ? 0.0 : _gradePercent / 100;
    _speed = CyclingPhysics.advance(
      speed: _speed,
      watts: (power ?? 0).toDouble(),
      grade: grade,
      seconds: 1,
      setup: setup,
      headwind: _headwind,
    );
    _distance += _speed;
    _elapsed += 1;
    final here = _route?.at(_distance);
    _samples.add(
      RideSample(
        power: power,
        cadence: cadence,
        heartRate: heartRate,
        speed: _speed,
        distance: _distance,
        time: (_stretchStart ?? _clock()).add(Duration(seconds: _samples.length - _stretchFirst + 1)),
        latitude: here?.latitude,
        longitude: here?.longitude,
        altitude: (_route?.hasElevation ?? false) ? here?.elevation : null,
      ),
    );
    if (_samples.length - _logged >= logEvery) _writeLog();
    if (_kind == RideKind.rampTest) {
      final recent = [
        for (final sample in _samples.skip(_samples.length > 10 ? _samples.length - 10 : 0)) sample.cadence,
      ];
      if (RampTest.exhausted(elapsed: _elapsed, recentCadence: recent)) {
        finish();
        return;
      }
    }
    _followPulse(heartRate);
    final due = fuelDue;
    _cueTracker
        .second(
          workout: _workout,
          elapsed: _elapsed,
          offset: _ergOffset,
          fuel: due == null ? null : (index: due, step: _fuel!.intra[due]),
          climb: climbAhead,
        )
        .forEach(_say);
    final workoutDone = _workout != null && _elapsed >= _workout!.totalSeconds;
    final goal =
        (_route?.at(_distance).finished ?? false) ||
        (_limit.seconds != null && _elapsed >= _limit.seconds!) ||
        (_limit.meters != null && _distance >= _limit.meters!);
    if (goal && !workoutDone && _onward != null && !_onward!.at(_distance).finished) {
      _passGoal(_onward!);
    } else if (goal || workoutDone) {
      _goalReached = true;
      // Das Ende einer Einheit sagt `RideCues.workout` an.
      if (_workout == null || _elapsed < _workout!.totalSeconds) {
        _say(const RideCue(tone: CueTone.done, speech: 'Ziel erreicht. Locker ausrollen.'));
      }
      finish();
      return;
    }
    _send();
    notifyListeners();
  }

  /// Widerstand nachführen: bei Änderung sofort, sonst alle 10 s zur Sicherheit erneut (geht ein Befehl verloren,
  /// stimmt der Widerstand bald wieder).
  void _send({bool force = false}) {
    final TrainerCommand command;
    if (isErg) {
      final watts = targetWatts;
      if (watts == null) return;
      command = SetTargetPower(watts);
    } else {
      final next = VirtualShifting.command(
        mode: shifting,
        gear: _gear,
        gradePercent: _route == null ? _gradePercent : _roundGrade(GradeFeel.apply(_gradePercent, _gradeFeel)),
        cadence: devices.cadence,
        setup: setup,
        headwind: _headwind,
        maxGrade: _maxGrade?.toDouble(),
        trainerSpeed: devices.speedKmh == null ? null : devices.speedKmh! / 3.6,
        gearsInTrainer: devices.hasVirtualGears,
        gearHardness: _gearHardness,
      );
      if (next case SetTargetPower(:final watts)) {
        final previous = _lastCommand is SetTargetPower ? (_lastCommand! as SetTargetPower).watts : null;
        final smoothed = force ? watts : VirtualShifting.smooth(previous: previous, target: watts);
        if (smoothed == null && _sinceCommand < 10) {
          _sinceCommand += 1;
          return;
        }
        command = SetTargetPower(smoothed ?? watts);
      } else {
        command = next;
      }
    }
    _sinceCommand += 1;
    if (!force && command == _lastCommand && _sinceCommand < 10) return;
    _lastCommand = command;
    _sinceCommand = 0;
    unawaited(devices.apply(command));
  }

  /// Steigung und Gegenwind an der Stelle [position] der Strecke.
  void _follow(RoutePosition position) {
    _gradePercent = _roundGrade(position.slope);
    _headwind = _wind.headwind(position.heading);
  }

  /// Steigung auf 0,1 % gerundet (weniger Befehle bei gleichem Gefühl).
  static double _roundGrade(double percent) => (percent * 10).round() / 10;

  @override
  void dispose() {
    _timer?.cancel();
    // Mitten in der Fahrt verworfen: Der Zwischenstand kommt beim nächsten Öffnen in den Verlauf.
    if (_active) _writeLog();
    if (_phase != RidePhase.finished) log?.release();
    unawaited(_actions.cancel());
    unawaited(_fuelRequests.close());
    super.dispose();
  }
}
