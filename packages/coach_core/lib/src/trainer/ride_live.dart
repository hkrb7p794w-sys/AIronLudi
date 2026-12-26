import '../l10n/l10n.dart';
import '../units/units.dart';
import '../util/german_format.dart';
import 'ride_cues.dart';
import 'trainer_workout.dart';

/// Eigener Wert auf dem Sperrbildschirm: „5:32“, darunter klein „Schnitt /km“; [spoken] zum Vorlesen.
typedef LiveMetric = ({String value, String caption, String spoken});

/// Stand der Fahrt für den Sperrbildschirm: Live-Aktivität unter iOS, laufende Mitteilung unter Android (Kanal
/// `aironludi/activities`, Methode `updateRide`). Nur Texte und Zahlen; die Uhren laufen auf dem Gerät selbst (Beginn
/// der Fahrzeit und Ende des Abschnitts als Zeitpunkt), damit die App nur bei Änderungen schicken muss.
final class RideLiveState {
  const RideLiveState({
    required this.headline,
    required this.detail,
    required this.elapsed,
    required this.paused,
    this.next,
    this.watts,
    this.target,
    this.cadence,
    this.heartRate,
    this.heartRateZone,
    this.startedAt,
    this.segmentEndsAt,
    this.progress,
    this.fuel,
    this.symbol,
    this.badge,
    this.metrics = const [],
  });

  /// „Belastung · 260 W“ bzw. auf einer Strecke ohne Workout „5,2 % Steigung“.
  final String headline;

  /// „Abschnitt 3 von 8“ bzw. „12,4 von 42,0 km“ – ohne laufende Zeit (die zeigen Uhr und Fortschritt).
  final String detail;

  /// „Danach: Erholung · 150 W“; `null` im letzten Abschnitt und ohne Workout.
  final String? next;

  /// Fahrzeit ohne Pausen in Sekunden.
  final int elapsed;
  final bool paused;
  final int? watts;

  /// Ziel-Watt (Workout, ERG, Rennplan).
  final int? target;
  final int? cadence;
  final int? heartRate;

  /// Zone 0–5 zum Puls; `null` ohne maximale Herzfrequenz.
  final int? heartRateZone;

  /// Beginn der Fahrzeit ohne Pausen; `null` in der Pause.
  final DateTime? startedAt;

  /// Ende des Abschnitts; `null` in der Pause und ohne Workout.
  final DateTime? segmentEndsAt;

  /// Fortschritt der ganzen Fahrt 0–1; `null` ohne Ziel.
  final double? progress;

  /// Fällige Verpflegung („1 × Gel klassisch, 200 ml Wasser“); `null`, wenn nichts fällig ist.
  final String? fuel;

  /// Aufzeichnung unterwegs (`TrackLive`): SF-Symbol, Schild („Lauf“) und Werte statt Watt und Trittfrequenz.
  final String? symbol;
  final String? badge;
  final List<LiveMetric> metrics;

  /// Unterscheidet sich etwas, das sofort auf den Sperrbildschirm gehört (Pause, Ziel, Verpflegung, Uhren – ein neuer
  /// Abschnitt verschiebt seine Uhr)? Watt, Trittfrequenz, Puls, Steigung, Kilometer und Fortschritt dürfen warten
  /// ([RideLiveThrottle]); auf GPX-Strecken ändert sich die Steigung fast jede Sekunde.
  bool differsMarkedly(RideLiveState other) =>
      // Unterwegs steht hier die Entfernung zum Abbiegen; sie ändert sich mit jedem Schritt.
      (badge == null && next != other.next) ||
      paused != other.paused ||
      target != other.target ||
      fuel != other.fuel ||
      _moved(startedAt, other.startedAt) ||
      _moved(segmentEndsAt, other.segmentEndsAt);

  /// Uhren: Die Zeitpunkte schwanken je Sekunde um Bruchteile; erst ab zwei Sekunden (Pause, neuer Abschnitt) zählt es.
  static bool _moved(DateTime? a, DateTime? b) {
    if (a == null || b == null) return (a == null) != (b == null);
    return a.difference(b).abs() > const Duration(seconds: 2);
  }

  /// Für den Kanal: Zeitpunkte in Sekunden seit 1970.
  Map<String, Object?> toChannel() => {
    'headline': headline,
    'detail': detail,
    'next': next,
    'elapsed': elapsed,
    'paused': paused,
    'watts': watts,
    'target': target,
    'cadence': cadence,
    'heartRate': heartRate,
    'heartRateZone': heartRateZone,
    'startedAt': startedAt == null ? null : startedAt!.millisecondsSinceEpoch / 1000,
    'segmentEndsAt': segmentEndsAt == null ? null : segmentEndsAt!.millisecondsSinceEpoch / 1000,
    'progress': progress,
    'fuel': fuel,
    'symbol': symbol,
    'badge': badge,
    'metrics': [
      for (final metric in metrics) {'value': metric.value, 'caption': metric.caption, 'spoken': metric.spoken},
    ],
  };

  @override
  bool operator ==(Object other) =>
      other is RideLiveState &&
      other.headline == headline &&
      other.detail == detail &&
      other.next == next &&
      other.elapsed == elapsed &&
      other.paused == paused &&
      other.watts == watts &&
      other.target == target &&
      other.cadence == cadence &&
      other.heartRate == heartRate &&
      other.heartRateZone == heartRateZone &&
      other.startedAt == startedAt &&
      other.segmentEndsAt == segmentEndsAt &&
      other.progress == progress &&
      other.fuel == fuel &&
      other.symbol == symbol &&
      other.badge == badge &&
      _sameMetrics(other.metrics, metrics);

  static bool _sameMetrics(List<LiveMetric> a, List<LiveMetric> b) {
    if (a.length != b.length) return false;
    for (var index = 0; index < a.length; index++) {
      if (a[index] != b[index]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    headline,
    detail,
    next,
    elapsed,
    paused,
    watts,
    target,
    cadence,
    heartRate,
    heartRateZone,
    startedAt,
    segmentEndsAt,
    progress,
    fuel,
    symbol,
    badge,
    Object.hashAll(metrics),
  );

  @override
  String toString() => 'RideLiveState($headline · $detail${paused ? ' · Pause' : ''})';
}

/// Regeln für den Stand auf dem Sperrbildschirm. Feste Regeln, keine KI.
abstract final class RideLive {
  /// Stand der Fahrt zum Zeitpunkt [now].
  ///
  /// [position]: Stelle im Workout (`null` ohne Workout); [offset]: Verschiebung der Watt durch die Tasten.
  /// [meters]/[totalMeters]: Strecke bzw. Ziel nach Kilometern; [totalSeconds]: Ziel nach Zeit ohne Workout.
  /// [segments]: Zahl der Abschnitte des Workouts. [grade]: Steigung in Prozent auf einer Strecke ohne Workout.
  /// [label]: Überschrift ohne Workout und Strecke (FTP-Test). [fuel]: fällige Verpflegung.
  static RideLiveState state({
    required DateTime now,
    required int elapsed,
    required bool paused,
    TrainerPosition? position,
    int? segments,
    int offset = 0,
    int? target,
    int? watts,
    int? cadence,
    int? heartRate,
    int? heartRateZone,
    double meters = 0,
    double? totalMeters,
    int? totalSeconds,
    double? grade,
    String? label,
    String? fuel,
  }) {
    final running = !paused;
    final segment = position?.segment;
    final next = position?.next;
    final String headline;
    final String detail;
    if (position != null && segment != null) {
      headline = '${name(segment)} · ${aim(segment, position.secondsIn, offset: offset)}';
      detail = totalMeters == null
          ? segments == null
                ? tr('Abschnitt {0}', [position.index + 1])
                : tr('Abschnitt {0} von {1}', [position.index + 1, segments])
          : _distance(meters, totalMeters);
    } else if (grade != null) {
      headline = gradeText(grade);
      detail = _distance(meters, totalMeters);
    } else {
      headline = label ?? (target != null ? tr('Ziel {0} W', [target]) : tr('Freie Fahrt'));
      detail = _distance(meters, totalMeters);
    }
    return RideLiveState(
      headline: headline,
      detail: detail,
      next: next == null ? null : tr('Danach: {0} · {1}', [name(next), aim(next, 0, offset: offset)]),
      elapsed: elapsed,
      paused: paused,
      watts: watts,
      target: target,
      cadence: cadence,
      heartRate: heartRate,
      heartRateZone: heartRate == null ? null : heartRateZone,
      startedAt: running ? now.subtract(Duration(seconds: elapsed)) : null,
      segmentEndsAt: running && position != null ? now.add(Duration(seconds: position.remainingInSegment)) : null,
      progress: progress(
        elapsed: elapsed,
        position: position,
        meters: meters,
        totalMeters: totalMeters,
        totalSeconds: totalSeconds,
      ),
      fuel: fuel,
    );
  }

  /// Name eines Abschnitts: seine Bezeichnung, sonst die Art („Belastung“).
  static String name(TrainerSegment segment) {
    final label = segment.label.trim();
    return label.isEmpty ? RideCues.kindName(segment.kind) : label;
  }

  /// Ziel eines Abschnitts: Pulsbereich, Rampe („150→200 W“) oder Watt.
  static String aim(TrainerSegment segment, int secondsIn, {int offset = 0}) {
    if (segment.heartRate case final range?) return tr('Puls {0}–{1}', [range.low, range.high]);
    int watts(int value) => value + offset < 0 ? 0 : value + offset;
    if (segment.isRamp) return '${watts(segment.startWatts)}→${watts(segment.endWatts)} W';
    return '${watts(segment.wattsAt(secondsIn))} W';
  }

  /// „5,2 % Steigung“, „3 % Gefälle“, „Flach“.
  static String gradeText(double grade) {
    final rounded = (grade * 10).round() / 10;
    if (rounded.abs() < 0.5) return tr('Flach');
    final value = GermanFormat.decimal(rounded.abs());
    return rounded > 0 ? tr('{0} % Steigung', [value]) : tr('{0} % Gefälle', [value]);
  }

  /// Fortschritt 0–1: Workout nach Zeit, Ziel nach Kilometern oder nach Zeit; sonst `null`.
  static double? progress({
    required int elapsed,
    TrainerPosition? position,
    double meters = 0,
    double? totalMeters,
    int? totalSeconds,
  }) {
    double share(double done, double total) => total <= 0 ? 0 : (done / total).clamp(0.0, 1.0);
    if (totalMeters != null) return share(meters, totalMeters);
    if (position != null) return share(position.elapsed.toDouble(), position.totalSeconds.toDouble());
    if (totalSeconds != null) return share(elapsed.toDouble(), totalSeconds.toDouble());
    return null;
  }

  /// „1:05:09“ bzw. „5:09“.
  static String clock(int seconds) {
    final hours = seconds ~/ 3600;
    final minutes = (seconds % 3600 ~/ 60).toString().padLeft(hours > 0 ? 2 : 1, '0');
    final rest = (seconds % 60).toString().padLeft(2, '0');
    return hours > 0 ? '$hours:$minutes:$rest' : '$minutes:$rest';
  }

  /// „12,4 von 42,0 km“ bzw. „12,4 km“.
  static String _distance(double meters, double? total) {
    String km(double value) => GermanFormat.mark((value / 1000).toStringAsFixed(1));
    return total == null ? Units.text('${km(meters)} km') : tr('{0} von {1} km', [km(meters), km(total)]);
  }
}

/// Wie oft der Stand an den Sperrbildschirm geht: Abschnitt, Pause, Ziel und Verpflegung sofort, Watt, Puls und
/// Fortschritt höchstens alle [interval] (wie der Puls der Gym-Einheit, `LockScreenPulse`) – iOS drosselt sonst.
final class RideLiveThrottle {
  static const interval = Duration(seconds: 5);

  RideLiveState? _sent;
  DateTime? _sentAt;

  /// Zuletzt geschickter Stand.
  RideLiveState? get sent => _sent;

  /// Was jetzt geschickt werden soll; `null` = nichts (unverändert oder zu früh).
  RideLiveState? next(RideLiveState state, {required DateTime now}) {
    final sent = _sent;
    final at = _sentAt;
    if (sent == state) return null;
    final due = sent == null || at == null || state.differsMarkedly(sent) || now.difference(at) >= interval;
    if (!due) return null;
    _sent = state;
    _sentAt = now;
    return state;
  }

  /// Fahrt vorbei: Der nächste Stand geht sofort.
  void reset() {
    _sent = null;
    _sentAt = null;
  }
}
