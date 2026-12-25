/// Zeichnet eine Aktivität aus den Positionen des Telefons auf (Auftrag vom 23.12.2026): Strecke, Zeit ohne Pausen,
/// Runden und Höhenmeter. Reine Rechnung ohne Uhr und Ortung; beides reicht die App herein.
library;

import 'dart:math' as math;

import '../garmin/garmin_workout.dart';
import '../l10n/l10n.dart';
import '../routes/geo.dart';
import '../trainer/ride_recording.dart';
import '../trainer/ride_summary.dart';
import 'track_sport.dart';

/// Eine Messung der Ortung.
final class TrackFix {
  const TrackFix({
    required this.time,
    required this.latitude,
    required this.longitude,
    required this.accuracy,
    this.altitude,
    this.altitudeAccuracy,
    this.speed,
  });

  /// Zeitpunkt der Messung laut Gerät.
  final DateTime time;
  final double latitude;
  final double longitude;

  /// Unsicherheit der Lage in Metern.
  final double accuracy;
  final double? altitude;
  final double? altitudeAccuracy;

  /// Tempo in m/s laut Ortung; `null`, wenn unbekannt.
  final double? speed;

  /// Ungenauere Messungen (Funkzelle, Häuserschlucht) würden Haken in die Strecke zeichnen.
  static const maxAccuracy = 35.0;

  GeoPoint get point => GeoPoint(latitude, longitude);

  bool get isUsable => point.isValid && accuracy > 0 && accuracy <= maxAccuracy;
}

/// Güte des Signals für die Anzeige.
enum TrackSignal {
  none('Kein GPS-Signal'),
  weak('GPS schwach'),
  good('GPS gut');

  const TrackSignal(this._label);

  final String _label;
  String get label => tr(_label);

  static TrackSignal of(double? accuracy) => switch (accuracy) {
    null => none,
    > 0 && <= 12 => good,
    > 0 && <= TrackFix.maxAccuracy => weak,
    _ => none,
  };
}

enum TrackState { ready, recording, autoPaused, paused, finished }

/// Abgeschlossene Runde.
final class TrackLap {
  const TrackLap({
    required this.number,
    required this.meters,
    required this.seconds,
    required this.totalMeters,
    required this.totalSeconds,
    this.manual = false,
    this.averageHeartRate,
  });

  final int number;
  final double meters;
  final double seconds;

  /// Stand der ganzen Aktivität am Ende der Runde.
  final double totalMeters;
  final double totalSeconds;

  /// Per Knopf gesetzt, sonst nach Distanz.
  final bool manual;
  final int? averageHeartRate;

  double get speed => seconds <= 0 ? 0 : meters / seconds;
}

sealed class TrackEvent {
  const TrackEvent();
}

/// Eine Runde ist zu Ende. [lap] zählt seit der vorigen Marke; [split] seit der vorigen Marke nach Distanz (weicht nur
/// ab, wenn dazwischen von Hand eine Runde gesetzt wurde).
final class TrackLapEvent extends TrackEvent {
  const TrackLapEvent(this.lap, this.split);

  final TrackLap lap;
  final TrackLap split;
}

/// Die automatische Pause beginnt bzw. endet.
final class TrackAutoPauseEvent extends TrackEvent {
  const TrackAutoPauseEvent({required this.paused});

  final bool paused;
}

typedef _Anchor = ({DateTime time, GeoPoint point, double accuracy, double? altitude, double? speed});

typedef _Mark = ({int start, double meters, double seconds});

final class TrackRecorder {
  TrackRecorder({required this.sport, this.autoPause = true, this.lapMeters});

  /// Unterbrochene Aufzeichnung ab ihrem Zwischenstand, in der Pause: [resume] setzt sie fort.
  TrackRecorder.restore(RideRecording recording, {required this.sport, this.autoPause = true, this.lapMeters}) {
    final kept = recording.samples;
    samples.addAll(kept);
    _startedAt = recording.start;
    _distance = kept.last.distance;
    for (final sample in kept) {
      _climb.add(sample.altitude);
    }
    _altitude = kept.last.altitude;
    _marks.add((start: 0, kind: recording.laps.first.kind));
    final length = lapMeters?.toDouble();
    for (final mark in recording.laps.skip(1)) {
      final (before, after) = (kept[mark.start - 1].distance, mark.start < 2 ? 0.0 : kept[mark.start - 2].distance);
      // Eine Runde nach Distanz endet auf die volle Länge, auch wenn der Messwert knapp dahinter liegt.
      final full = length == null ? null : (before / length).floor() * length;
      final automatic = full != null && full > 0 && after < full;
      final meters = automatic ? full : before;
      final seconds = mark.start.toDouble();
      _closeLap(meters: meters, seconds: seconds, index: mark.start, manual: !automatic, next: mark.kind);
      if (automatic) _splitStart = (start: mark.start, meters: meters, seconds: seconds);
    }
    _state = TrackState.paused;
  }

  final TrackSport sport;
  final bool autoPause;

  /// Automatische Runde alle so viele Meter; `null` = nur von Hand.
  final int? lapMeters;

  /// So lange (s) ohne Bewegung, dann steht die Person.
  static const stillSeconds = 5.0;

  /// Unmögliche Sprünge in Folge, bis die neue Lage trotzdem gilt (ohne Strecke dazwischen).
  static const maxRejected = 4;

  /// Ohne Signal warten die Sekunden auf die nächste Messung (Tunnel: gerade Verbindung). Höchstens so lange, damit ein
  /// Absturz nicht alles kostet.
  static const maxWaitWithoutStart = Duration(minutes: 2);
  static const maxWait = Duration(minutes: 10);

  /// Älter ist eine Lage aus dem Zwischenspeicher. Kommt sie wiederholt, geht nur die Uhr des Geräts anders.
  static const maxAge = Duration(seconds: 20);

  final List<RideSample> samples = [];
  final List<TrackLap> laps = [];
  final List<RideLapMark> _marks = [];
  final _climb = ClimbCounter();
  final List<(DateTime, int?)> _pulse = [];

  TrackState _state = TrackState.ready;
  DateTime? _startedAt;

  /// Beginn des laufenden Abschnitts ohne Pause und Messwerte bis dahin.
  DateTime _segmentStart = DateTime(2000);
  int _base = 0;
  double _distance = 0;
  double? _altitude;

  /// Letzte übernommene Lage, letzte brauchbare Messung und Zeitpunkt der letzten überhaupt.
  _Anchor? _anchor;
  _Anchor? _last;
  DateTime? _heardAt;
  double? _accuracy;
  int _rejected = 0;

  /// Kleinster Abstand zwischen Empfang und Zeitstempel: gleicht eine abweichende Uhr der Ortung aus.
  Duration? _skew;
  int _stale = 0;

  _Mark _lapStart = (start: 0, meters: 0, seconds: 0);
  _Mark _splitStart = (start: 0, meters: 0, seconds: 0);

  TrackState get state => _state;
  bool get isRunning => _state != TrackState.ready && _state != TrackState.finished;
  bool get isPaused => _state == TrackState.paused || _state == TrackState.autoPaused;
  DateTime? get startedAt => _startedAt;
  double get distance => _distance;
  double get ascent => _climb.ascent;
  double get descent => _climb.descent;

  /// Marken der Runden für [RideRecording].
  List<RideLapMark> get lapMarks => List.unmodifiable(_marks);

  /// Letzte übernommene Lage.
  GeoPoint? get position => (_last ?? _anchor)?.point;

  /// Zeit ohne Pausen in Sekunden.
  int elapsed(DateTime now) {
    if (_state != TrackState.recording) return samples.length;
    return math.max(samples.length, _base + now.difference(_segmentStart).inSeconds);
  }

  TrackSignal signal(DateTime now) {
    final heard = _heardAt;
    if (heard == null || now.difference(heard).inSeconds > 10) return TrackSignal.none;
    return TrackSignal.of(_accuracy);
  }

  double averageSpeed(DateTime now) {
    final seconds = elapsed(now);
    return seconds == 0 ? 0 : _distance / seconds;
  }

  /// Tempo der letzten rund 15 Sekunden in m/s; 0 in der Pause, `null` ohne Signal oder zu Beginn.
  double? currentSpeed(DateTime now) {
    if (isPaused) return 0;
    if (_state != TrackState.recording || signal(now) == TrackSignal.none) return null;
    final count = math.min(15, samples.length - _base);
    if (count < 5) return null;
    final from = samples.length - count - 1;
    final before = from < 0 ? 0.0 : samples[from].distance;
    // Sekunden, die noch auf die nächste Messung warten; ein paar davon sind normal.
    final waiting = math.max(0, elapsed(now) - samples.length - 4);
    return (samples.last.distance - before) / (count + waiting);
  }

  /// Laufende Runde.
  ({int number, double meters, double seconds}) currentLap(DateTime now) => (
    number: laps.length + 1,
    meters: _distance - _lapStart.meters,
    seconds: math.max(0, elapsed(now) - _lapStart.seconds).toDouble(),
  );

  int? get averageHeartRate => RideSummary.of(samples).averageHeartRate;

  /// Beginn; [from]: letzte Messung davor, damit die ersten Meter zählen.
  /// [kind]: Art des ersten Schritts einer geführten Einheit.
  void start(DateTime now, {TrackFix? from, WorkoutStepKind? kind}) {
    if (_state != TrackState.ready) return;
    _state = TrackState.recording;
    _startedAt = _segmentStart = now;
    _marks.add((start: 0, kind: kind));
    if (from != null && from.isUsable) {
      _heardAt = now;
      _accuracy = from.accuracy;
      _anchor = _last = _toAnchor(from, now);
    }
  }

  /// Puls vom Sender; gilt ab [now].
  void heartRate(int? beats, DateTime now) {
    if (_pulse.lastOrNull?.$2 == beats) return;
    _pulse.add((now, beats));
  }

  /// Neue Messung, empfangen um [now].
  List<TrackEvent> addFix(TrackFix fix, {required DateTime now}) {
    final delay = now.difference(fix.time);
    final skew = _skew;
    if (skew == null && delay > maxAge && ++_stale < maxRejected) return const [];
    _heardAt = now;
    _accuracy = fix.accuracy;
    if (skew == null || delay < skew) _skew = delay;
    if (!fix.isUsable || !isRunning || _state == TrackState.paused) return const [];
    final time = fix.time.add(_skew!);
    final anchor = _anchor;
    if (anchor == null) {
      final events = time.isAfter(_segmentStart) ? _emit(time) : const <TrackEvent>[];
      final placed = _toAnchor(fix, time.isAfter(_segmentStart) ? time : _segmentStart);
      _anchor = _last = placed;
      return events;
    }
    final last = _last ?? anchor;
    if (!time.isAfter(last.time)) return const [];
    final since = _seconds(last.time, time);
    if (Geo.distance(last.point, fix.point) > sport.maxSpeed * since + fix.accuracy + last.accuracy) {
      _rejected++;
      if (_rejected < maxRejected) return const [];
      // Die Lage stimmt offenbar doch: dort weiter, ohne den Sprung als Strecke zu zählen.
      _rejected = 0;
      final events = _state == TrackState.recording ? _emit(time) : const <TrackEvent>[];
      _anchor = _last = _toAnchor(fix, time);
      return events;
    }
    _rejected = 0;
    final here = _toAnchor(fix, time);
    _last = here;
    final moved = Geo.distance(anchor.point, here.point);
    final step = (fix.accuracy * 0.4).clamp(3.0, 8.0);
    final moving = (fix.speed ?? 0) >= sport.movingSpeed;
    if (_state == TrackState.autoPaused) {
      if (moved < math.max(6, step * 1.5) && !(moving && moved >= 2)) return const [];
      final speed = math.max(fix.speed ?? 0, sport.easySpeed);
      final began = time.subtract(Duration(milliseconds: (moved / speed * 1000).round()));
      _state = TrackState.recording;
      _segmentStart = began.isAfter(anchor.time) ? began : anchor.time;
      _base = samples.length;
      _anchor = (
        time: _segmentStart,
        point: anchor.point,
        accuracy: anchor.accuracy,
        altitude: anchor.altitude,
        speed: null,
      );
      return [const TrackAutoPauseEvent(paused: false), ..._moveTo(here, moved)];
    }
    if (moved >= step) return _moveTo(here, moved);
    // Bei ungenauem Signal ist der Schritt größer: langsames Gehen braucht dafür länger und ist kein Stillstand.
    if (moving || _seconds(anchor.time, time) < math.max(stillSeconds, step / sport.movingSpeed)) return const [];
    if (autoPause) {
      _state = TrackState.autoPaused;
      return const [TrackAutoPauseEvent(paused: true)];
    }
    final events = _emit(time);
    _anchor = (time: time, point: anchor.point, accuracy: anchor.accuracy, altitude: here.altitude, speed: 0);
    return events;
  }

  /// Regelmäßig aufrufen: ohne Signal läuft die Zeit trotzdem weiter.
  List<TrackEvent> tick(DateTime now) {
    if (_state != TrackState.recording) return const [];
    final waited = now.difference(_segmentStart).inSeconds - (samples.length - _base);
    if (waited < (_anchor == null ? maxWaitWithoutStart : maxWait).inSeconds) return const [];
    final events = _emit(now);
    _anchor = _last = null;
    return events;
  }

  void pause(DateTime now) {
    if (_state == TrackState.recording) _flush(now);
    if (!isRunning) return;
    _state = TrackState.paused;
    // Weg während der Pause zählt nicht.
    _anchor = _last = null;
    _rejected = 0;
  }

  void resume(DateTime now) {
    if (!isPaused) return;
    _state = TrackState.recording;
    _segmentStart = now;
    _base = samples.length;
    if (_anchor case final anchor?) {
      _anchor = _last = (
        time: now,
        point: anchor.point,
        accuracy: anchor.accuracy,
        altitude: anchor.altitude,
        speed: null,
      );
    }
  }

  /// Runde von Hand; `null` in der Pause oder direkt nach der letzten. [next]: Art des Schritts, der jetzt beginnt.
  TrackLapEvent? lap(DateTime now, {WorkoutStepKind? next}) {
    if (_state != TrackState.recording) return null;
    _flush(now);
    if (samples.length <= _lapStart.start) return null;
    final lap = _closeLap(
      meters: _distance,
      seconds: samples.length.toDouble(),
      index: samples.length,
      manual: true,
      next: next,
    );
    return TrackLapEvent(lap, lap);
  }

  void finish(DateTime now) {
    if (_state == TrackState.recording) _flush(now);
    _state = TrackState.finished;
  }

  /// Doch noch nicht fertig: weiter ab [now]; die Zeit dazwischen zählt als Pause.
  void reopen(DateTime now) {
    if (_state != TrackState.finished) return;
    _state = TrackState.paused;
    _anchor = _last = null;
    resume(now);
  }

  /// [sport]: berichtigte Sportart, sonst die der Aufzeichnung.
  RideRecording recording({required String title, double? weight, TrackSport? sport}) => RideRecording(
    title: title,
    samples: samples,
    route: true,
    laps: _marks,
    sport: sport ?? this.sport,
    weight: weight,
  );

  _Anchor _toAnchor(TrackFix fix, DateTime time) {
    final height = fix.altitude;
    final accuracy = fix.altitudeAccuracy;
    if (height != null && height.isFinite && (accuracy == null || (accuracy > 0 && accuracy <= 20))) {
      final before = _altitude;
      final since = _last == null ? 0.0 : _seconds(_last!.time, time);
      // Gleitend über rund zehn Sekunden: Die Höhe springt stärker als die Lage.
      _altitude = before == null ? height : before + (height - before) * (1 - math.exp(-math.max(since, 1) / 10));
    }
    return (
      time: time,
      point: fix.point,
      accuracy: fix.accuracy,
      altitude: _altitude,
      speed: fix.speed != null && fix.speed! >= 0 ? fix.speed : null,
    );
  }

  List<TrackEvent> _moveTo(_Anchor here, double meters) {
    final events = _emit(here.time, to: here, meters: meters);
    // Die Runden stehen schon; jetzt gilt der ganze Weg.
    _anchor = here;
    return events;
  }

  /// Bis [now] abschließen, auch wenn der letzte Schritt noch zu klein war.
  void _flush(DateTime now) {
    final anchor = _anchor;
    final last = _last;
    if (anchor != null && last != null && last.time.isAfter(anchor.time)) {
      final moved = Geo.distance(anchor.point, last.point);
      if (moved >= 1.5) _moveTo(last, moved);
    }
    _emit(now);
    if (_anchor case final place? when now.isAfter(place.time)) {
      _anchor = _last = (time: now, point: place.point, accuracy: place.accuracy, altitude: place.altitude, speed: 0);
    }
  }

  /// Messwerte für jede volle Sekunde bis [until]: auf dem Weg nach [to] gleichmäßig verteilt, sonst am Ort.
  List<TrackEvent> _emit(DateTime until, {_Anchor? to, double meters = 0}) {
    final events = <TrackEvent>[];
    final from = _anchor;
    final begin = _distance;
    final span = to == null || from == null ? 0.0 : _seconds(from.time, to.time);
    while (true) {
      final time = _segmentStart.add(Duration(seconds: samples.length - _base + 1));
      if (time.isAfter(until)) break;
      final share = to == null || from == null || span <= 0
          ? 0.0
          : (_seconds(from.time, time) / span).clamp(0.0, 1.0).toDouble();
      double? between(double? a, double? b) => a == null || b == null ? (a ?? b) : a + (b - a) * share;
      final altitude = between(from?.altitude, to?.altitude);
      _climb.add(altitude);
      final sample = RideSample(
        time: time,
        latitude: between(from?.point.latitude, to?.point.latitude),
        longitude: between(from?.point.longitude, to?.point.longitude),
        altitude: altitude,
        heartRate: _pulseAt(time),
        speed: to == null ? 0 : math.min(sport.maxSpeed, to.speed ?? (span <= 0 ? 0 : meters / span)),
        distance: begin + meters * share,
      );
      final before = samples.lastOrNull?.distance ?? 0;
      samples.add(sample);
      _crossings(before, sample.distance, events);
    }
    if (to != null) _distance = begin + meters;
    return events;
  }

  /// Runden nach Distanz, die mit dem letzten Messwert voll sind; der Zeitpunkt auf Bruchteile genau.
  void _crossings(double before, double after, List<TrackEvent> events) {
    final length = lapMeters;
    if (length == null || length <= 0) return;
    while (true) {
      final target = ((_splitStart.meters / length).round() + 1) * length.toDouble();
      if (after < target) return;
      final share = after <= before ? 1.0 : ((target - before) / (after - before)).clamp(0.0, 1.0);
      final seconds = samples.length - 1 + share;
      final split = _lapSince(_splitStart, meters: target, seconds: seconds, index: samples.length);
      final lap = _closeLap(meters: target, seconds: seconds, index: samples.length);
      _splitStart = (start: samples.length, meters: target, seconds: seconds);
      events.add(TrackLapEvent(lap, split));
    }
  }

  TrackLap _closeLap({
    required double meters,
    required double seconds,
    required int index,
    bool manual = false,
    WorkoutStepKind? next,
  }) {
    final lap = _lapSince(_lapStart, meters: meters, seconds: seconds, index: index, manual: manual);
    laps.add(lap);
    _marks.add((start: index, kind: next));
    _lapStart = (start: index, meters: meters, seconds: seconds);
    return lap;
  }

  TrackLap _lapSince(
    _Mark mark, {
    required double meters,
    required double seconds,
    required int index,
    bool manual = false,
  }) {
    final hearts = [
      for (final sample in samples.sublist(mark.start, index))
        if (sample.heartRate case final heart? when heart > 0) heart,
    ];
    return TrackLap(
      number: laps.length + 1,
      meters: meters - mark.meters,
      seconds: seconds - mark.seconds,
      totalMeters: meters,
      totalSeconds: seconds,
      manual: manual,
      averageHeartRate: hearts.isEmpty ? null : (hearts.reduce((a, b) => a + b) / hearts.length).round(),
    );
  }

  int? _pulseAt(DateTime time) {
    while (_pulse.length > 1 && !_pulse[1].$1.isAfter(time)) {
      _pulse.removeAt(0);
    }
    final first = _pulse.firstOrNull;
    return first == null || first.$1.isAfter(time) ? null : first.$2;
  }

  static double _seconds(DateTime from, DateTime to) => to.difference(from).inMicroseconds / 1e6;
}
