import 'zwift_protocol.dart';

/// Was eine Taste beim Fahren bewirkt. Frei belegbar (Auftrag vom 14.12.2026, Punkt 4).
enum ControllerAction {
  shiftUp,
  shiftDown,

  /// Pausieren bzw. weiterfahren.
  pauseResume,

  /// Fällige Verpflegung abhaken (wie der Knopf auf der Karte, mit Eintrag im Ernährungstagebuch).
  fuelTaken,

  /// Stand ansagen: Abschnitt, Restzeit und Watt (`RideCues.summary`).
  announce,
}

/// Belegung einer Taste: kurz drücken und lang halten; `null` bedeutet nichts.
final class ButtonBinding {
  const ButtonBinding({this.short, this.long});

  final ControllerAction? short;
  final ControllerAction? long;

  @override
  bool operator ==(Object other) => other is ButtonBinding && other.short == short && other.long == long;

  @override
  int get hashCode => Object.hash(short, long);
}

/// Belegung aller Tasten. Ohne eigene Angabe gilt die Vorgabe wie bei BikeControl im Modus „nur rechts“: „+“ schaltet
/// schwerer, „B“ leichter – so genügt die rechte Hälfte des Click v2, die Zwift nicht sperrt; das „−“ der linken
/// Hälfte schaltet ebenfalls leichter. Gespeichert unter `trainer.buttons`, nur Abweichungen von der Vorgabe.
final class ControllerMapping {
  const ControllerMapping([this._custom = const {}]);

  static const standard = ControllerMapping();

  /// Ab dieser Dauer gilt eine Taste als lang gehalten.
  static const longPress = Duration(milliseconds: 600);

  final Map<ZwiftButton, ButtonBinding> _custom;

  /// Vorgabe ohne eigene Belegung.
  static ControllerAction? standardAction(ZwiftButton button) => switch (button) {
    ZwiftButton.shiftUpRight || ZwiftButton.plus => ControllerAction.shiftUp,
    ZwiftButton.b ||
    ZwiftButton.shiftUpLeft ||
    ZwiftButton.shiftDownLeft ||
    ZwiftButton.shiftDownRight ||
    ZwiftButton.minus => ControllerAction.shiftDown,
    _ => null,
  };

  ButtonBinding of(ZwiftButton button) => _custom[button] ?? ButtonBinding(short: standardAction(button));

  /// Tasten mit eigener Belegung.
  Set<ZwiftButton> get customized => _custom.keys.toSet();

  bool get isStandard => _custom.isEmpty;

  /// Neue Belegung für [button]; entspricht sie der Vorgabe, fällt die eigene Angabe weg.
  ControllerMapping withBinding(ZwiftButton button, ButtonBinding binding) {
    final next = Map.of(_custom);
    if (binding == ButtonBinding(short: standardAction(button))) {
      next.remove(button);
    } else {
      next[button] = binding;
    }
    return ControllerMapping(Map.unmodifiable(next));
  }

  Map<String, Object?> toJson() => {
    for (final MapEntry(:key, :value) in _custom.entries)
      key.name: {'short': value.short?.name, 'long': value.long?.name},
  };

  /// Liest eine gespeicherte Belegung; Unbekanntes (z. B. aus einer neueren Version) wird übergangen.
  static ControllerMapping fromJson(Object? json) {
    if (json is! Map) return standard;
    ControllerAction? action(Object? name) => ControllerAction.values.where((value) => value.name == name).firstOrNull;
    final custom = <ZwiftButton, ButtonBinding>{};
    for (final MapEntry(:key, :value) in json.entries) {
      final button = ZwiftButton.values.where((value) => value.name == key).firstOrNull;
      if (button == null || value is! Map) continue;
      custom[button] = ButtonBinding(short: action(value['short']), long: action(value['long']));
    }
    return ControllerMapping(Map.unmodifiable(custom));
  }
}

/// Was ein neuer Tastenstand ergibt: fällige Befehle, die eben gedrückten Tasten (zum Erkennen beim Belegen) und die
/// Tasten, deren Haltezeit die App abwarten muss ([ControllerKeys.held], je Druck eine Nummer).
typedef ControllerKeysUpdate = ({
  List<ControllerAction> actions,
  List<ZwiftButton> pressed,
  List<({ZwiftButton button, int press})> holding,
});

/// Macht aus dem Tastenstand eines Controllers Befehle nach der [mapping]. Eine Taste ohne Belegung für langes Halten
/// löst beim Drücken aus, damit das Schalten sofort greift. Mit ihr entscheidet die Dauer: Loslassen vor [longPress]
/// gibt den kurzen Befehl; ist die Haltezeit um ([held], vom Zeitgeber der App), kommt der lange, beim Loslassen dann
/// nichts mehr.
final class ControllerKeys {
  ControllerKeys([this.mapping = ControllerMapping.standard, this.longPress = ControllerMapping.longPress]);

  ControllerMapping mapping;
  final Duration longPress;

  Set<ZwiftButton> _pressed = const {};
  int _presses = 0;
  final _held = <ZwiftButton, ({int press, DateTime since})>{};
  final _fired = <ZwiftButton>{};

  ControllerKeysUpdate update(Set<ZwiftButton> pressed, DateTime now) {
    final fresh = pressed.difference(_pressed);
    final released = _pressed.difference(pressed);
    _pressed = Set.unmodifiable(pressed);
    final actions = <ControllerAction>[];
    final holding = <({ZwiftButton button, int press})>[];
    for (final button in ZwiftButton.values) {
      if (released.contains(button)) {
        final held = _held.remove(button);
        if (held != null && !_fired.remove(button)) {
          final binding = mapping.of(button);
          final long = now.difference(held.since) >= longPress;
          if (long ? binding.long : binding.short case final action?) actions.add(action);
        }
      }
      if (fresh.contains(button)) {
        final binding = mapping.of(button);
        if (binding.long != null) {
          _presses += 1;
          _held[button] = (press: _presses, since: now);
          holding.add((button: button, press: _presses));
        } else if (binding.short case final action?) {
          actions.add(action);
        }
      }
    }
    return (
      actions: actions,
      pressed: [
        for (final button in ZwiftButton.values)
          if (fresh.contains(button)) button,
      ],
      holding: holding,
    );
  }

  /// Die Haltezeit des Drucks [press] ist um: Ist die Taste noch gedrückt, einmal ihr langer Befehl.
  ControllerAction? held(ZwiftButton button, int press) {
    if (_held[button]?.press != press || !_fired.add(button)) return null;
    return mapping.of(button).long;
  }
}
