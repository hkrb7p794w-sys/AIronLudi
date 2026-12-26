import '../l10n/l10n.dart';
import '../trainer/ride_cues.dart';
import '../units/units.dart';
import '../util/german_format.dart';
import '../util/time_text.dart';
import 'track_recorder.dart';
import 'track_settings.dart';
import 'track_sport.dart';

/// Werte der Aufzeichnung als Text für Anzeige und Sperrbildschirm.
abstract final class TrackFormat {
  /// Langsamer als das ist keine sinnvolle Pace mehr (30 min/km).
  static const _slowest = 1000 / 1800;

  /// „5:32“ (Minuten je Kilometer) bzw. „27,4“ (km/h); „–“ ohne Bewegung.
  static String pace(TrackSport sport, double? speed) {
    if (!sport.usesPace) return speed == null ? '–' : decimal(Units.fromKilometers(speed * 3.6));
    if (speed == null || speed < _slowest) return '–';
    return GermanFormat.minutesSeconds((Units.splitMeters / speed).round());
  }

  static String paceUnit(TrackSport sport) => sport.usesPace ? Units.paceUnit : Units.speedUnit;

  static String paceName(TrackSport sport) =>
      sport.usesPace ? tr('Pace') : L10n.pick(german: 'Tempo', english: 'Speed');

  /// Pace mit Einheit für Listen und Sperrbildschirm („5:32 /km“).
  static String paceText(TrackSport sport, double? speed) {
    final value = pace(sport, speed);
    return value == '–' ? value : '$value ${paceUnit(sport)}';
  }

  /// Strecke in Kilometern bzw. Meilen ([Units.distanceUnit]): „5,24“ – zwei Nachkommastellen, abgerundet (ein Kilometer steht erst da, wenn er voll ist).
  static String kilometers(double meters) {
    final hundredths = (meters / Units.splitMeters * 100 + 1e-6).floor();
    return GermanFormat.mark('${hundredths ~/ 100}.${(hundredths % 100).toString().padLeft(2, '0')}');
  }

  static String clock(num seconds) {
    final whole = seconds.round();
    return whole >= 3600 ? TimeText.hms(whole) : GermanFormat.minutesSeconds(whole);
  }

  static String decimal(double value) => GermanFormat.mark(value.toStringAsFixed(1));

  /// Rundenlänge zur Wahl: „500 m“, „5 km“. In Meilen stehen 1000 für eine Meile ([TrackSettings.lapMeters]).
  static String lapLength(int? meters) => switch (meters) {
    null || 0 => tr('Aus'),
    < 1000 when !Units.isImperial => '$meters m',
    _ => '${GermanFormat.number(meters / 1000)} ${Units.distanceUnit}',
  };
}

/// Was die Stimme unterwegs sagt – kurz und in ganzen Wörtern, die die Sprachausgabe sicher liest.
abstract final class TrackCues {
  static const started = RideCue(tone: CueTone.change, speech: 'Aufzeichnung gestartet.');
  static const reopened = RideCue(tone: CueTone.change, speech: 'Aufzeichnung läuft weiter.');
  static const paused = RideCue(speech: 'Pause.');
  static const autoPaused = RideCue(speech: 'Automatische Pause.');
  static const resumed = RideCue(speech: 'Weiter.');
  static const halfway = RideCue(tone: CueTone.change, speech: 'Die Hälfte ist geschafft.');
  static const goal = RideCue(tone: CueTone.done, speech: 'Ziel erreicht. Stark!');
  static const signalLost = RideCue(speech: 'Kein GPS-Signal.');
  static const signalBack = RideCue(speech: 'GPS-Signal ist wieder da.');

  /// Ende einer Runde: „Kilometer 3. Pace 5 Minuten 32. Gesamtzeit 16 Minuten 40.“
  static RideCue lap(TrackLapEvent event, {required TrackSport sport, required Set<TrackCueField> fields}) {
    final lap = event.lap.manual ? event.lap : event.split;
    final what = lap.manual ? tr('Runde {0}: {1}', [lap.number, distance(lap.meters)]) : _mark(lap.totalMeters);
    return RideCue(
      tone: CueTone.change,
      speech: _sentences([
        what,
        // Eine Runde von Hand interessiert vor allem mit ihrer Zeit.
        if (lap.manual) tr('Rundenzeit {0}', [duration(lap.seconds.round())]),
        if (fields.contains(TrackCueField.lapPace)) ?_pace(sport, lap.speed),
        if (fields.contains(TrackCueField.averagePace))
          ?_pace(sport, lap.totalSeconds <= 0 ? 0 : lap.totalMeters / lap.totalSeconds, prefix: tr('Durchschnitt ')),
        if (fields.contains(TrackCueField.time)) tr('Gesamtzeit {0}', [duration(lap.totalSeconds.round())]),
        if (fields.contains(TrackCueField.heartRate))
          if (lap.averageHeartRate case final heart?) tr('Puls {0}', [heart]),
      ]),
    );
  }

  /// Ansage nach Zeit: „10 Minuten. 1,8 Kilometer. Pace 5 Minuten 32.“
  static RideCue time({
    required int seconds,
    required double meters,
    required TrackSport sport,
    required Set<TrackCueField> fields,
    double? speed,
    int? heartRate,
  }) => RideCue(
    tone: CueTone.change,
    speech: _sentences([
      duration(seconds),
      distance(meters),
      if (fields.contains(TrackCueField.lapPace)) ?_pace(sport, speed),
      if (fields.contains(TrackCueField.averagePace))
        ?_pace(sport, seconds <= 0 ? 0 : meters / seconds, prefix: tr('Durchschnitt ')),
      if (fields.contains(TrackCueField.heartRate) && heartRate != null) tr('Puls {0}', [heartRate]),
    ]),
  );

  /// Ende: „Aufzeichnung beendet. 5,2 Kilometer in 28 Minuten 40 Sekunden.“
  static RideCue finished({required double meters, required int seconds}) => RideCue(
    tone: CueTone.done,
    speech: tr('Aufzeichnung beendet. {0} in {1}.', [distance(meters), duration(seconds)]),
  );

  static String distance(double meters) {
    return Units.spokenDistance(meters, step: 10);
  }

  static String duration(int seconds) => RideCues.duration(seconds);

  /// Volle Kilometer als „Kilometer 3“, sonst die Strecke.
  static String _mark(double meters) {
    final count = meters / Units.splitMeters;
    if ((count - count.round()).abs() > 0.02) return distance(meters);
    return Units.isImperial ? tr('Meile {0}', [count.round()]) : tr('Kilometer {0}', [count.round()]);
  }

  /// Pace bzw. Tempo in Worten; `null` ohne Bewegung.
  static String? speed(TrackSport sport, double? speed) => _pace(sport, speed);

  static String? _pace(TrackSport sport, double? speed, {String prefix = ''}) {
    if (speed == null || TrackFormat.pace(sport, speed) == '–') return null;
    return sport.usesPace
        ? tr('{0}Pace {1}', [prefix, duration((Units.splitMeters / speed).round())])
        : Units.isImperial
        ? tr('{0}Tempo {1} Meilen pro Stunde', [prefix, GermanFormat.decimal(Units.fromKilometers(speed * 3.6))])
        : tr('{0}Tempo {1} Kilometer pro Stunde', [prefix, GermanFormat.number((speed * 36).round() / 10)]);
  }

  static String _sentences(List<String> parts) => '${parts.join('. ')}.';
}

/// Ansagen nach Zeit und zum Ziel; jede höchstens einmal.
final class TrackCueTracker {
  /// [from]: schon vergangene Sekunden einer fortgesetzten Aufzeichnung.
  TrackCueTracker({this.minutes, this.goal, int from = 0}) : _said = minutes == null ? 0 : from ~/ (minutes * 60);

  final int? minutes;
  final TrackGoal? goal;
  int _said;
  bool _half = false;
  bool _reached = false;

  bool get reached => _reached;

  /// Fällige Ansagen; [time] baut die Zeitansage.
  List<RideCue> update({required int seconds, required double meters, required RideCue Function(int seconds) time}) {
    final cues = <RideCue>[];
    if (minutes case final minutes?) {
      final due = seconds ~/ (minutes * 60);
      if (due > _said) {
        _said = due;
        cues.add(time(due * minutes * 60));
      }
    }
    if (goal case final goal?) {
      final progress = goal.progress(meters: meters, seconds: seconds);
      if (progress >= 1 && !_reached) {
        _reached = _half = true;
        cues.add(TrackCues.goal);
      } else if (progress >= 0.5 && !_half) {
        _half = true;
        cues.add(TrackCues.halfway);
      }
    }
    return cues;
  }
}
