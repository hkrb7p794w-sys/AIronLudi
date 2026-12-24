import 'dart:async';

import 'package:coach_core/coach_core.dart';

import 'live_activities.dart';

/// Schickt den Stand einer Fahrt oder Aufzeichnung gedrosselt ([RideLiveThrottle]) auf den Sperrbildschirm und beendet
/// ihn genau einmal. Gemeinsam für AIronQuads und die Aufzeichnung unterwegs; beide nutzen dieselbe Live-Aktivität.
class RideLivePresenter {
  RideLivePresenter({required this.host, this.onShownChanged, DateTime Function()? clock})
    : clock = clock ?? DateTime.now;

  final LiveActivityHost host;

  /// Erschienen bzw. beendet: „Mahlzeiten heute“ tritt zurück bzw. kommt wieder.
  final void Function()? onShownChanged;
  final DateTime Function() clock;
  final _throttle = RideLiveThrottle();
  bool _shown = false;
  bool _held = false;

  /// Steht gerade auf dem Sperrbildschirm.
  bool get shown => _shown;

  /// Neuer Stand; geschickt wird nur, was der Drossel genügt.
  void show(RideLiveState state, {required String title, required DateTime now}) {
    final next = _throttle.next(state, now: now);
    if (next == null) return;
    _held = false;
    unawaited(host.updateRide(next, title: title));
    if (_shown) return;
    _shown = true;
    onShownChanged?.call();
  }

  /// Anzeige beenden; mit [hold] (Titel der Fahrt) läuft die Fahrt ohne Anzeige weiter.
  void end({String? hold}) {
    final held = hold != null;
    if (!_shown && _held == held) return;
    final wasShown = _shown;
    _shown = false;
    _held = held;
    _throttle.reset();
    unawaited(host.updateRide(null, title: hold ?? '', running: held));
    if (wasShown) onShownChanged?.call();
  }
}
