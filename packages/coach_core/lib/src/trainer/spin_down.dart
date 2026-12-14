import 'ftms.dart';

/// Abschnitte der Kalibrierung per Spin-Down.
enum SpinDownPhase {
  /// Befehl gesendet, Trainer hat noch nicht geantwortet.
  starting,

  /// Auf Tempo treten, bis der Trainer „Aufhören“ meldet.
  speedUp,

  /// Nicht mehr treten, Schwungrad auslaufen lassen.
  coast,
  success,
  failed,
}

/// Warum eine Kalibrierung nicht geklappt hat.
enum SpinDownFailure {
  /// Der Trainer kennt den Befehl nicht.
  notSupported,

  /// Eine andere App steuert den Trainer.
  notPermitted,

  /// Der Trainer meldet einen Fehler (z. B. zu früh aufgehört oder zu langsam).
  error,

  /// Keine Antwort in [SpinDownState.timeout].
  timeout,

  /// Verbindung zum Trainer abgebrochen.
  disconnected,
}

/// Wie das Tempo zum Zielbereich des Trainers steht, solange angetreten wird.
enum SpinDownPace { faster, hold, slower }

/// Kalibrierung eines FTMS-Trainers per Spin-Down (Entscheidung vom 14.12.2026): Die App sendet „Spin Down Control ›
/// Start“, der Trainer nennt einen Tempobereich, man tritt bis dahin, hört auf seine Meldung hin auf („Stop Pedaling“)
/// und lässt das Schwungrad auslaufen; am Ende meldet er Erfolg oder Fehler. Abläufe nach Anhang 3 der Spezifikation:
/// Zum Aufhören wird nur auf die Meldung des Trainers aufgefordert, nicht schon beim Erreichen des Tempos.
///
/// Unveränderlich: jede Meldung ergibt einen neuen Zustand.
final class SpinDownState {
  const SpinDownState._({required this.phase, this.targetLowKmh, this.targetHighKmh, this.spinDownTime, this.failure});

  /// Gerade gestartet.
  const SpinDownState.started() : this._(phase: SpinDownPhase.starting);

  /// So lange darf der ganze Ablauf dauern, sonst gilt er als gescheitert ([SpinDownFailure.timeout]).
  static const timeout = Duration(minutes: 2);

  final SpinDownPhase phase;

  /// Tempobereich, den der Trainer vorgibt (fehlt, wenn er keinen nennt).
  final double? targetLowKmh;
  final double? targetHighKmh;

  /// Auslaufzeit, wenn der Trainer sie mit dem Erfolg meldet.
  final Duration? spinDownTime;
  final SpinDownFailure? failure;

  bool get finished => phase == SpinDownPhase.success || phase == SpinDownPhase.failed;

  /// Antwort am Kontrollpunkt auf den Startbefehl.
  SpinDownState onResponse(FtmsResponse response) {
    if (response.opCode != Ftms.spinDownOpCode || phase != SpinDownPhase.starting) return this;
    return switch (response.result) {
      FtmsResult.success => _targets(response.parameters),
      FtmsResult.notSupported => fail(SpinDownFailure.notSupported),
      FtmsResult.controlNotPermitted => fail(SpinDownFailure.notPermitted),
      FtmsResult.invalidParameter || FtmsResult.failed => fail(SpinDownFailure.error),
    };
  }

  /// Meldung über „Fitness Machine Status“.
  SpinDownState onStatus(List<int> bytes) {
    if (finished) return this;
    return switch (FtmsStatus.spinDown(bytes)) {
      FtmsSpinDownStatus.stopPedaling => _with(SpinDownPhase.coast),
      FtmsSpinDownStatus.success => SpinDownState._(
        phase: SpinDownPhase.success,
        targetLowKmh: targetLowKmh,
        targetHighKmh: targetHighKmh,
        spinDownTime: FtmsStatus.spinDownTime(bytes),
      ),
      FtmsSpinDownStatus.error => fail(SpinDownFailure.error),
      FtmsSpinDownStatus.requested || null => this,
    };
  }

  /// Gescheitert aus Sicht der App (keine Antwort, Verbindung weg, Befehl nicht gesendet); ein Ausgang bleibt.
  SpinDownState fail(SpinDownFailure reason) => finished
      ? this
      : SpinDownState._(
          phase: SpinDownPhase.failed,
          targetLowKmh: targetLowKmh,
          targetHighKmh: targetHighKmh,
          failure: reason,
        );

  /// Schneller, halten oder etwas langsamer – nur beim Antreten und mit bekanntem Bereich.
  SpinDownPace? pace(double? speedKmh) {
    final low = targetLowKmh;
    final high = targetHighKmh;
    if (phase != SpinDownPhase.speedUp || speedKmh == null || low == null || high == null) return null;
    if (speedKmh < low) return SpinDownPace.faster;
    if (speedKmh > high) return SpinDownPace.slower;
    return SpinDownPace.hold;
  }

  SpinDownState _targets(List<int> parameters) {
    if (parameters.length < 4) return _with(SpinDownPhase.speedUp);
    // Tabelle 4.22 nennt erst den unteren Wert, das Ablaufbeispiel erst den oberen: kleiner Wert ist unten.
    final first = (parameters[0] | (parameters[1] << 8)) / 100;
    final second = (parameters[2] | (parameters[3] << 8)) / 100;
    final low = first < second ? first : second;
    final high = first < second ? second : first;
    return SpinDownState._(
      phase: SpinDownPhase.speedUp,
      targetLowKmh: low > 0 ? low : null,
      targetHighKmh: high > 0 ? high : null,
    );
  }

  SpinDownState _with(SpinDownPhase next) =>
      SpinDownState._(phase: next, targetLowKmh: targetLowKmh, targetHighKmh: targetHighKmh);
}
