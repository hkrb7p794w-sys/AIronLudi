/// Geführte Atemübungen: feste Rhythmen, Phase und Füllstand zu jedem Zeitpunkt.
library;

import 'dart:math' as math;

import '../l10n/l10n.dart';

enum BreathPhase {
  breatheIn('Einatmen'),
  holdFull('Atem halten'),
  breatheOut('Ausatmen'),
  holdEmpty('Atem halten');

  const BreathPhase(this._label);

  final String _label;
  String get label => tr(_label);
}

/// Stand zu einem Zeitpunkt. [fill]: 0 leer bis 1 voll; [remaining]: Sekunden bis zur nächsten Phase, aufgerundet.
typedef BreathPosition = ({BreathPhase phase, int remaining, double fill});

enum BreathingExercise {
  calm('Ruhig werden', 'Sechs Atemzüge pro Minute', 5, 0, 5, 0),
  unwind('Vor dem Schlafen', 'Länger aus als ein', 4, 0, 6, 0),
  box('Fokus vor dem Start', 'Ein, halten, aus, halten – je 4 Sekunden', 4, 4, 4, 4);

  const BreathingExercise(this._title, this._detail, this._in, this._full, this._out, this._empty);

  final String _title;
  final String _detail;
  final int _in;
  final int _full;
  final int _out;
  final int _empty;

  String get title => tr(_title);
  String get detail => tr(_detail);

  int get cycleSeconds => _in + _full + _out + _empty;

  /// Dauer für [minutes] Minuten, aufgerundet auf ganze Atemzüge: Die Übung endet nie mitten im Ausatmen.
  Duration duration(int minutes) => Duration(seconds: (minutes * 60 / cycleSeconds).ceil() * cycleSeconds);

  BreathPosition at(Duration elapsed) {
    var rest = elapsed.inMilliseconds / 1000 % cycleSeconds;
    for (final (phase, seconds) in [
      (BreathPhase.breatheIn, _in),
      (BreathPhase.holdFull, _full),
      (BreathPhase.breatheOut, _out),
      (BreathPhase.holdEmpty, _empty),
    ]) {
      if (rest < seconds) {
        final eased = (1 - math.cos(math.pi * rest / seconds)) / 2;
        return (
          phase: phase,
          remaining: (seconds - rest).ceil(),
          fill: switch (phase) {
            BreathPhase.breatheIn => eased,
            BreathPhase.holdFull => 1,
            BreathPhase.breatheOut => 1 - eased,
            BreathPhase.holdEmpty => 0,
          },
        );
      }
      rest -= seconds;
    }
    return (phase: BreathPhase.breatheIn, remaining: _in, fill: 0);
  }
}
