import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

void main() {
  test('Befehl, Fähigkeit und Meldungen nach FTMS 1.0.1', () {
    expect(Ftms.spinDown(), [0x13, 0x01]);
    // Bit 15 der Zielwerte: „Spin Down Control Supported“.
    expect(FtmsFeatures.parse([0x02, 0x40, 0, 0, 0x08, 0xa0, 0, 0]).spinDown, isTrue);
    expect(FtmsFeatures.parse([0x02, 0x40, 0, 0, 0x08, 0x20, 0, 0]).spinDown, isFalse);
    final response = FtmsResponse.parse([0x80, 0x13, 0x01, 0xc4, 0x09, 0x8c, 0x0a])!;
    expect(response.opCode, Ftms.spinDownOpCode);
    expect(response.parameters, [0xc4, 0x09, 0x8c, 0x0a]);
    expect(FtmsStatus.spinDown([0x14, 0x04]), FtmsSpinDownStatus.stopPedaling);
    expect(FtmsStatus.spinDown([0x14, 0x01]), FtmsSpinDownStatus.requested);
    expect(FtmsStatus.spinDown([0x04, 0x02]), isNull);
    expect(FtmsStatus.spinDownTime([0x14, 0x02, 0x10, 0x27]), const Duration(seconds: 10));
    expect(FtmsStatus.spinDownTime([0x14, 0x02]), isNull);
    // Ein Spin-Down-Status verlangt keine neue Steuerung.
    expect(FtmsStatus.needsControl([0x14, 0x02]), isFalse);
  });

  test('Ablauf: Tempobereich, antreten, aufhören auf Meldung, Erfolg mit Auslaufzeit', () {
    var state = const SpinDownState.started();
    expect(state.phase, SpinDownPhase.starting);
    // Antwort auf andere Befehle zählt nicht.
    expect(state.onResponse(FtmsResponse.parse([0x80, 0x00, 0x01])!), same(state));

    // 25,00 bis 27,00 km/h.
    state = state.onResponse(FtmsResponse.parse([0x80, 0x13, 0x01, 0xc4, 0x09, 0x8c, 0x0a])!);
    expect(state.phase, SpinDownPhase.speedUp);
    expect(state.targetLowKmh, 25);
    expect(state.targetHighKmh, 27);
    expect(state.pace(null), isNull);
    expect(state.pace(18), SpinDownPace.faster);
    expect(state.pace(26), SpinDownPace.hold);
    expect(state.pace(29), SpinDownPace.slower);

    // Das Tempo allein heißt noch nicht aufhören (Anhang 3): erst die Meldung des Trainers.
    state = state.onStatus([0x14, 0x04]);
    expect(state.phase, SpinDownPhase.coast);
    expect(state.pace(26), isNull);

    state = state.onStatus([0x14, 0x02, 0x10, 0x27]);
    expect(state.phase, SpinDownPhase.success);
    expect(state.finished, isTrue);
    expect(state.spinDownTime, const Duration(seconds: 10));
    // Danach ändert nichts mehr den Ausgang.
    expect(state.onStatus([0x14, 0x03]).phase, SpinDownPhase.success);
    expect(state.fail(SpinDownFailure.disconnected).phase, SpinDownPhase.success);
  });

  test('Bereich in umgekehrter Reihenfolge und ohne Bereich', () {
    final reversed = const SpinDownState.started().onResponse(
      FtmsResponse.parse([0x80, 0x13, 0x01, 0x8c, 0x0a, 0xc4, 0x09])!,
    );
    expect((reversed.targetLowKmh, reversed.targetHighKmh), (25.0, 27.0));

    final bare = const SpinDownState.started().onResponse(FtmsResponse.parse([0x80, 0x13, 0x01])!);
    expect(bare.phase, SpinDownPhase.speedUp);
    expect(bare.targetLowKmh, isNull);
    expect(bare.pace(30), isNull);
  });

  test('Fehler: nicht unterstützt, andere App, Trainer meldet Fehler, keine Antwort, Verbindung weg', () {
    SpinDownState answer(int result) =>
        const SpinDownState.started().onResponse(FtmsResponse.parse([0x80, 0x13, result])!);
    expect(answer(0x02).failure, SpinDownFailure.notSupported);
    expect(answer(0x05).failure, SpinDownFailure.notPermitted);
    expect(answer(0x04).failure, SpinDownFailure.error);

    final riding = answer(0x01);
    expect(riding.onStatus([0x14, 0x03]).failure, SpinDownFailure.error);
    expect(riding.fail(SpinDownFailure.timeout).failure, SpinDownFailure.timeout);
    final lost = riding.fail(SpinDownFailure.disconnected);
    expect((lost.phase, lost.failure), (SpinDownPhase.failed, SpinDownFailure.disconnected));
    // Der erste Ausgang bleibt.
    expect(lost.fail(SpinDownFailure.timeout).failure, SpinDownFailure.disconnected);
  });
}
