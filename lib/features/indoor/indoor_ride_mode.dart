part of 'indoor_ride_controller.dart';

/// Widerstand während der Fahrt umstellen: Trainer hält Watt (ERG) oder bildet Steigung und Gang nach (Simulation);
/// dazu Schaltung, Steigungsgefühl und Rad (eigene Datei wegen der Grenze von 800 Zeilen).
extension RideResistance on IndoorRideController {
  /// Ohne eigenes Ziel und ohne Messwert hält der Trainer diese Watt.
  static const heldWattsDefault = 120;

  /// Nicht bei FTP-Tests (ihr Ablauf braucht den Trainer) und nur, wenn der Trainer Watt halten kann.
  bool get canSwitchErg =>
      !isFtpTest && devices.canHoldPower && (_phase == RidePhase.riding || _phase == RidePhase.paused);

  /// Die Fahrt hat ein eigenes Ziel (Workout, Zone 2, feste Watt, Rennplan); sonst hält ERG die Watt von eben.
  bool get hasErgTarget => position != null || _pacing != null;

  /// Zwischen ERG und Simulation wechseln (Wunsch vom 23.12.2026). Ohne eigenes Ziel hält der Trainer im ERG die
  /// Leistung der letzten Sekunden; Schalten verschiebt sie.
  void setErg(bool on) {
    if (!canSwitchErg || on == isErg) return;
    if (!hasErgTarget) {
      _ergOffset = 0;
      final recent = on ? recentPower(seconds: 10) ?? 0 : 0;
      _heldWatts = on ? (recent < 50 ? heldWattsDefault : (recent / 5).round() * 5) : null;
    }
    _ergChoice = on;
    _pulseOffset = 0;
    if (_active) _send(force: true);
    _changed();
  }

  /// Steigungsgrenze des Trainers ändern (`null` = keine Grenze).
  void setMaxGrade(int? percent) {
    if (percent == _maxGrade) return;
    _maxGrade = percent;
    onMaxGradeChanged?.call(percent);
    if (_active) _send(force: true);
    _changed();
  }

  /// Steigungsgefühl (50–150 %): Anstiege fühlen sich steiler oder flacher an.
  void setGradeFeel(int percent) {
    final value = GradeFeel.clamp(percent);
    if (value == _gradeFeel) return;
    _gradeFeel = value;
    onGradeFeelChanged?.call(value);
    if (_active && _route != null) _send(force: true);
    _changed();
  }

  /// Radtyp wechseln (Luft- und Rollwiderstand, Gewicht); wirkt sofort auf Tempo und Widerstand.
  void setBike(BikeType bike) {
    if (bike == _setup.bike) return;
    _setup = _setup.withBike(bike);
    onBikeChanged?.call(bike);
    if (_active) _send(force: true);
    _changed();
  }

  /// Wie schwer die oberen Gänge sind.
  void setGearHardness(int percent) {
    final value = GearHardness.clamp(percent);
    if (value == _gearHardness) return;
    _gearHardness = value;
    onGearHardnessChanged?.call(value);
    if (_active) _send(force: true);
    _changed();
  }

  /// Schaltung wählen; `null` = automatisch.
  void setShifting(ShiftingMode? mode) {
    if (mode == _chosenShifting) return;
    _chosenShifting = mode;
    onShiftingChanged?.call(mode);
    if (_active) _send(force: true);
    _changed();
  }

  /// Fahrt beginnt oder endet: Widerstand wieder wie gestartet.
  void _resetMode() {
    _ergChoice = null;
    _heldWatts = null;
    _afterWorkout = false;
    _pastWorkout = null;
    _workoutEnd = 0;
  }

  /// Das Workout ist zu Ende, die Strecke nicht (Wunsch vom 23.12.2026): in der Simulation weiter bis zum Ziel.
  void _passWorkout() {
    _pastWorkout = _workout;
    _workoutEnd = _elapsed;
    _workout = null;
    _change = null;
    _pulseSegment = null;
    _pulseOffset = 0;
    _ergOffset = 0;
    _ergChoice = false;
    _say(
      const RideCue(
        tone: CueTone.done,
        speech: 'Einheit geschafft. Die Strecke geht weiter, jetzt bestimmt die Steigung den Widerstand.',
      ),
    );
  }

  /// Stand auf der gespeicherten Strecke melden.
  void _reportProgress() {
    final origin = _origin;
    if (origin == null || _distance <= 0) return;
    onProgress?.call(origin.progress(_distance, date: _clock()));
  }
}
