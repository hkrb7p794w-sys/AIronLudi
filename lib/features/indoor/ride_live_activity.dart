import 'dart:async';

import 'package:coach_core/coach_core.dart';

import '../../services/activities/live_activities.dart';
import 'indoor_ride_controller.dart';

/// Fahrt auf dem Sperrbildschirm (Auftrag vom 14.12.2026, Punkt 6): Live-Aktivität unter iOS, laufende Mitteilung
/// unter Android. Schickt den Stand der Fahrt gedrosselt ([RideLiveThrottle]) und beendet ihn mit der Fahrt; die Knöpfe
/// (Pause bzw. weiter, Verpflegung abhaken) gehen als [ControllerAction] an die Fahrt wie die Tasten am Controller.
/// Mit ausgeschaltetem Schalter läuft die Fahrt ohne Anzeige weiter: Android behält den Vordergrunddienst mit einer
/// schlichten Mitteilung, sonst friert es die App bei gesperrtem Bildschirm ein (Entscheidung vom 14.12.2026).
final class RideLiveActivity {
  RideLiveActivity({
    required this.host,
    required this.enabled,
    this.maxHeartRate,
    this.onShownChanged,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final LiveActivityHost host;

  /// Schalter unter Ich › Sperrbildschirm (an, solange ihn niemand ausschaltet).
  final bool Function() enabled;

  /// Maximalpuls für die Zone; `null` ohne.
  final int? Function()? maxHeartRate;

  /// Erschienen bzw. beendet: „Mahlzeiten heute“ tritt zurück bzw. kommt wieder.
  final void Function()? onShownChanged;
  final DateTime Function() _clock;
  final _throttle = RideLiveThrottle();
  IndoorRideController? _ride;
  bool _shown = false;
  bool _held = false;

  /// Die Fahrt steht gerade auf dem Sperrbildschirm.
  bool get shown => _shown;

  /// An [ride] binden (eine Fahrt zur Zeit).
  void attach(IndoorRideController ride) {
    _ride?.removeListener(update);
    _ride = ride;
    ride.addListener(update);
    host.onRideAction = ride.perform;
    update();
  }

  /// Fahrt weg (Seite verlassen, Benutzerwechsel): Aktivität beenden.
  void detach() {
    _ride?.removeListener(update);
    _ride = null;
    host.onRideAction = null;
    _end();
  }

  /// Neuer Stand der Fahrt (jede Sekunde und bei jeder Änderung); geschickt wird nur, was der Drossel genügt.
  void update() {
    final ride = _ride;
    if (ride == null) {
      _end();
      return;
    }
    final now = _clock();
    final running = ride.phase == RidePhase.riding || ride.phase == RidePhase.paused;
    if (!running || !enabled()) {
      // Schalter aus: Die Fahrt läuft ohne Anzeige weiter (Android hält die Verbindung im Hintergrund).
      _end(hold: running ? titleOf(ride) : null);
      return;
    }
    final state = stateOf(ride, now: now, maxHeartRate: maxHeartRate?.call());
    final next = state == null ? null : _throttle.next(state, now: now);
    if (next == null) return;
    _held = false;
    unawaited(host.updateRide(next, title: titleOf(ride)));
    if (_shown) return;
    _shown = true;
    onShownChanged?.call();
  }

  /// Anzeige beenden; mit [hold] (Titel der Fahrt) läuft die Fahrt ohne Anzeige weiter.
  void _end({String? hold}) {
    final held = hold != null;
    if (!_shown && _held == held) return;
    final wasShown = _shown;
    _shown = false;
    _held = held;
    _throttle.reset();
    unawaited(host.updateRide(null, title: hold ?? '', running: held));
    if (wasShown) onShownChanged?.call();
  }

  /// Überschrift wie oben auf der Seite der Fahrt.
  static String titleOf(IndoorRideController ride) => switch (ride.kind) {
    RideKind.free => 'Freie Fahrt',
    RideKind.workout => ride.workout?.title ?? 'Einheit',
    RideKind.rampTest => 'FTP-Test',
    RideKind.ftpTest20 => 'FTP-Test 20 min',
    RideKind.zone2 => 'Zone 2',
    RideKind.power => 'Feste Watt',
    RideKind.route => ride.route?.title ?? 'Strecke',
  };

  /// Stand der Fahrt; `null`, solange keine läuft (bereit, Auswertung).
  static RideLiveState? stateOf(IndoorRideController ride, {required DateTime now, int? maxHeartRate}) {
    final phase = ride.phase;
    if (phase != RidePhase.riding && phase != RidePhase.paused) return null;
    final devices = ride.devices;
    final heartRate = ride.heartRateMonitor() ?? devices.heartRate;
    final onRoute = ride.kind == RideKind.route;
    final rampTest = ride.kind == RideKind.rampTest;
    final position = rampTest ? null : ride.position;
    final fuel = ride.fuel;
    final due = ride.fuelDue;
    final target = ride.targetWatts;
    return RideLive.state(
      now: now,
      elapsed: ride.elapsed,
      paused: phase == RidePhase.paused || ride.autoPaused,
      position: position,
      segments: ride.workout?.segments.length,
      offset: ride.ergOffset,
      target: target,
      watts: devices.power,
      cadence: devices.cadence?.round(),
      heartRate: heartRate,
      heartRateZone: heartRate == null ? null : LiveHeartRateZone.zone(heartRate, maxHeartRate),
      meters: ride.distanceMeters,
      totalMeters: ride.limit.meters?.toDouble() ?? (onRoute ? ride.route?.length : null),
      totalSeconds: ride.limit.seconds,
      grade: onRoute && position == null ? ride.gradePercent : null,
      label: rampTest && target != null ? 'FTP-Test · $target W' : null,
      fuel: fuel != null && due != null && due < fuel.intra.length ? RideFuel.reminder(fuel.intra[due]) : null,
    );
  }
}
