import 'dart:convert';

import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

/// Tasten frei belegen (Auftrag vom 14.12.2026, Punkt 4).
void main() {
  final at = DateTime.utc(2026, 12, 14, 18);
  DateTime after(int milliseconds) => at.add(Duration(milliseconds: milliseconds));

  test('Vorgabe wie bisher; eigene Belegung, zurück zur Vorgabe, JSON', () {
    const standard = ControllerMapping.standard;
    expect(standard.of(ZwiftButton.shiftUpRight), const ButtonBinding(short: ControllerAction.shiftUp));
    expect(standard.of(ZwiftButton.b), const ButtonBinding(short: ControllerAction.shiftDown));
    expect(standard.of(ZwiftButton.y), const ButtonBinding());
    expect(standard.isStandard, isTrue);

    final custom = standard
        .withBinding(
          ZwiftButton.b,
          const ButtonBinding(short: ControllerAction.shiftDown, long: ControllerAction.pauseResume),
        )
        .withBinding(ZwiftButton.y, const ButtonBinding(short: ControllerAction.fuelTaken))
        .withBinding(ZwiftButton.shiftDownLeft, const ButtonBinding());
    expect(custom.customized, {ZwiftButton.b, ZwiftButton.y, ZwiftButton.shiftDownLeft});
    expect(custom.of(ZwiftButton.shiftDownLeft), const ButtonBinding(), reason: '„Nichts“ bleibt nichts');

    final restored = ControllerMapping.fromJson(jsonDecode(jsonEncode(custom.toJson())));
    for (final button in ZwiftButton.values) {
      expect(restored.of(button), custom.of(button), reason: button.name);
    }

    // Wieder wie die Vorgabe: keine eigene Angabe mehr.
    final back = custom.withBinding(ZwiftButton.b, const ButtonBinding(short: ControllerAction.shiftDown));
    expect(back.customized, {ZwiftButton.y, ZwiftButton.shiftDownLeft});

    // Unbekanntes aus einer neueren Version wird übergangen.
    final future = ControllerMapping.fromJson({
      'b': {'short': 'teleport', 'long': 'pauseResume'},
      'joystick': {'short': 'shiftUp'},
      'y': 'kaputt',
    });
    expect(future.of(ZwiftButton.b), const ButtonBinding(long: ControllerAction.pauseResume));
    expect(future.customized, {ZwiftButton.b});
    expect(ControllerMapping.fromJson(null).isStandard, isTrue);
  });

  test('Kurz und lang: mit langer Belegung entscheidet die Dauer', () {
    final keys = ControllerKeys(
      ControllerMapping.standard.withBinding(
        ZwiftButton.b,
        const ButtonBinding(short: ControllerAction.shiftDown, long: ControllerAction.pauseResume),
      ),
    );

    // Kurz: der kurze Befehl kommt beim Loslassen.
    var update = keys.update({ZwiftButton.b}, at);
    expect(update.actions, isEmpty);
    expect(update.pressed, [ZwiftButton.b]);
    final first = update.holding.single;
    expect(first.button, ZwiftButton.b);
    expect(keys.update({}, after(300)).actions, [ControllerAction.shiftDown]);
    expect(keys.held(ZwiftButton.b, first.press), isNull, reason: 'schon losgelassen');

    // Lang: der lange Befehl kommt, wenn die Haltezeit um ist, einmal, und beim Loslassen nichts mehr.
    final second = keys.update({ZwiftButton.b}, after(1000)).holding.single;
    expect(keys.held(ZwiftButton.b, first.press), isNull, reason: 'Zeitgeber eines früheren Drucks');
    expect(keys.held(ZwiftButton.b, second.press), ControllerAction.pauseResume);
    expect(keys.held(ZwiftButton.b, second.press), isNull);
    expect(keys.update({}, after(2100)).actions, isEmpty);

    // Kam der Zeitgeber nicht mehr dran, entscheidet beim Loslassen die Dauer.
    keys.update({ZwiftButton.b}, after(3000));
    expect(keys.update({}, after(3700)).actions, [ControllerAction.pauseResume]);

    // Tasten ohne lange Belegung schalten weiter sofort, auch wenn eine andere gehalten wird.
    keys.update({ZwiftButton.b}, after(4000));
    update = keys.update({ZwiftButton.b, ZwiftButton.shiftUpRight}, after(4100));
    expect(update.actions, [ControllerAction.shiftUp]);
    expect(update.holding, isEmpty);
  });

  test('Nur lang belegt: kurz drücken bewirkt nichts', () {
    final keys = ControllerKeys(
      ControllerMapping.standard.withBinding(ZwiftButton.y, const ButtonBinding(long: ControllerAction.fuelTaken)),
      const Duration(milliseconds: 100),
    );
    keys.update({ZwiftButton.y}, at);
    expect(keys.update({}, after(50)).actions, isEmpty);
    final press = keys.update({ZwiftButton.y}, after(200)).holding.single.press;
    expect(keys.held(ZwiftButton.y, press), ControllerAction.fuelTaken);
  });
}
