part of 'trainer_devices.dart';

/// Zwift-Controller von [TrainerDevices]: Plätze für beide Hälften, Tasten, Neustart einer gesperrten linken Hälfte des
/// Click v2 („Ohne Zwift-App betreiben“, [TrainerDevices.leftKeepAlive]; Wunsch vom 15.12.2026) und Tasten, die eine
/// Hälfte für die andere weiterreicht.
extension _Controllers on TrainerDevices {
  /// Platz für einen weiteren Controller: derselbe, dann einer der gleichen Art, dann ein freier, dann einer derselben
  /// Seite (links/rechts), sonst der zweite.
  _Slot _controllerSlotFor(PairedTrainerDevice device) {
    final kind = device.zwiftKind;
    bool left(PairedTrainerDevice? paired) => paired?.zwiftKind?.isLeftHalf ?? false;
    final choices = <bool Function(PairedTrainerDevice? paired)>[
      (paired) => paired?.id == device.id,
      (paired) => kind != null && paired?.zwiftKind == kind,
      (paired) => paired == null,
      (paired) => left(paired) == (kind?.isLeftHalf ?? false),
    ];
    for (final choice in choices) {
      for (final slot in _controllers) {
        if (choice(_paired(slot))) return slot;
      }
    }
    return _controllers.last;
  }

  Future<void> _startController(_Slot slot, TrainerLink link, ZwiftDeviceKind? kind) async {
    // Jeder Controller hat seinen eigenen Tastenstand: Loslassen links ist kein Loslassen rechts.
    slot.keys = ControllerKeys(buttonMapping, longPress);
    slot.kind = kind;
    void onMessage(List<int> bytes) => _onControllerMessage(slot, bytes);
    // Click v2 und Ride führen die Kennlinien unter FC82, ältere Controller unter dem langen Dienst. Bis zum
    // 15.12.2026 fragte die App nur den langen, und der Click v2 hing bei „verbindet erneut …“.
    final zwift = ZwiftProtocol.serviceOf(link.hasService, controller: true) ?? ZwiftProtocol.service;
    slot.zwiftService = zwift;
    final measurements = await link.subscribe(zwift, ZwiftProtocol.measurement);
    slot.subscriptions.add(measurements.listen(onMessage, onError: (_) {}));
    try {
      final responses = await link.subscribe(zwift, ZwiftProtocol.response, indicate: true);
      slot.subscriptions.add(responses.listen(onMessage, onError: (_) {}));
    } catch (_) {
      // Ältere Controller antworten nicht; die Tasten kommen trotzdem.
    }
    await TrainerDevices._zwift(link, zwift, ZwiftProtocol.pairController(kind));
    _watchSilence(slot);
  }

  /// Startet einen gesperrten Controller neu (linke Hälfte des Click v2 ohne Freischaltung): Danach meldet er wieder
  /// rund eine Minute. Einmal je Verbindung; bricht sie nicht von selbst ab und kommt nichts mehr, baut die App sie
  /// nach [restartGrace] neu auf, kommt doch etwas, blieb der Neustart aus.
  Future<void> _restartController(_Slot slot) async {
    final link = slot.link;
    final service = slot.zwiftService;
    if (link == null || service == null || slot.restarting || slot.state != TrainerLinkState.connected) return;
    slot.restarting = true;
    slot.silenceTimer?.cancel();
    final generation = slot.generation;
    final frames = slot.frames;
    slot.restartTimer = Timer(restartGrace, () {
      if (generation != slot.generation) return;
      if (slot.frames == frames) {
        if (_paired(slot)?.id case final id?) _lost(slot, id);
      } else {
        slot.restarting = false;
        _watchSilence(slot);
      }
    });
    try {
      await TrainerDevices._zwift(link, service, ZwiftProtocol.restart());
    } catch (error) {
      // Startet er schon neu, kommt die Bestätigung nicht mehr an.
      debugPrint('AIronQuads: Neustart des Controllers: $error');
    }
  }

  /// Linke Hälfte des Click v2 mit [leftKeepAlive]: Bleibt sie [silentAfter] lang still, ist sie vermutlich gesperrt,
  /// ohne es gemeldet zu haben. Ist sie nur unbenutzt, schadet der Neustart nicht (ein, zwei Sekunden ohne Tasten).
  void _watchSilence(_Slot slot) {
    slot.silenceTimer?.cancel();
    if (slot.kind != ZwiftDeviceKind.clickV2Left || slot.restarting || !leftKeepAlive) return;
    final generation = slot.generation;
    slot.silenceTimer = Timer(silentAfter, () {
      if (generation == slot.generation) unawaited(_restartController(slot));
    });
  }

  /// Ist die andere Hälfte von [slot] selbst verbunden? Dann zählen ihre Tasten nur dort.
  bool _otherHalfConnected(_Slot slot) {
    final other = slot.kind?.side?.other;
    return other != null &&
        _controllers.any(
          (candidate) =>
              !identical(candidate, slot) &&
              candidate.state == TrainerLinkState.connected &&
              candidate.kind?.side == other,
        );
  }

  void _onControllerMessage(_Slot slot, List<int> bytes) {
    slot.frames += 1;
    _watchSilence(slot);
    switch (ZwiftProtocol.parse(bytes)) {
      case ZwiftStatus(locked: true) when leftKeepAlive:
        unawaited(_restartController(slot));
      case ZwiftButtons(:final pressed):
        // Die linke Hälfte reicht die Tasten der rechten weiter: Sie zählen nur einmal.
        _onButtons(slot, _otherHalfConnected(slot) ? slot.kind!.withoutOtherHalf(pressed) : pressed);
      case _:
        break;
    }
  }

  void _onButtons(_Slot slot, Set<ZwiftButton> pressed) {
    final keys = slot.keys;
    final update = keys.update(pressed, _clock());
    update.actions.forEach(_actions.add);
    // Taste mit langer Belegung: nach der Haltezeit nachsehen, ob sie noch gedrückt ist.
    slot.holdTimers.removeWhere((timer) => !timer.isActive);
    for (final (:button, :press) in update.holding) {
      slot.holdTimers.add(
        Timer(longPress, () {
          if (_disposed) return;
          if (keys.held(button, press) case final action?) _actions.add(action);
        }),
      );
    }
    if (update.pressed.isEmpty) return;
    slot.lastKeyAt = _clock();
    update.pressed.forEach(_presses.add);
    _changed();
  }
}

/// Zustand einer Verbindung (Trainer, Controller oder Sensor); [key] ist der Einstellungsschlüssel der Kopplung.
class _Slot {
  _Slot(this.role, this.key);

  final TrainerDeviceRole role;
  final String key;
  var keys = ControllerKeys();

  /// Zeitgeber für lang gehaltene Tasten; enden mit der Verbindung.
  final holdTimers = <Timer>[];
  DateTime? lastKeyAt;
  TrainerLinkState state = TrainerLinkState.disconnected;
  TrainerLink? link;

  /// Dienst der Zwift-Kennlinien des verbundenen Geräts ([ZwiftProtocol.serviceOf]).
  String? zwiftService;

  /// Art des Controllers (Seite, Click v2) laut Kopplung.
  ZwiftDeviceKind? kind;

  /// Neustart gesendet (`_restartController`); der folgende Abbruch ist gewollt.
  bool restarting = false;

  /// Meldungen seit dem Verbinden: Kommt nach dem Neustart noch etwas, blieb er aus.
  int frames = 0;
  Timer? silenceTimer;
  Timer? restartTimer;
  final subscriptions = <StreamSubscription<Object?>>[];
  Timer? retryTimer;
  int attempt = 0;

  /// Letzte Werte eines eigenen Sensors und wann sie kamen.
  int? power;
  double? cadence;
  DateTime? readingAt;
  int generation = 0;
  int openRequest = 0;
}
