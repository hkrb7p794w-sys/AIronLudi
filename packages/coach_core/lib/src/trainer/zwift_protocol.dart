/// Zwift-Protokoll über Bluetooth: Tasten des Zwift Click (v1 und v2), Play und Ride sowie die eingebaute
/// Gangschaltung von „Zwift Ready“-Trainern (Übersetzung und Steigung an den Trainer, der den Widerstand selbst
/// rechnet). Nicht offiziell dokumentiert; Kennungen, Nachrichten und Tastenbelegung nach Incyclist
/// (github.com/incyclist/devices, MIT-Lizenz, © 2021 Incyclist; siehe THIRD_PARTY_NOTICES.md).
library;

import 'dart:convert';

/// Kennungen des Dienstes und seiner Kennlinien.
abstract final class ZwiftProtocol {
  /// Dienst der Controller und der Gangschaltung im Trainer.
  static const service = '00000001-19ca-4651-86e5-fa29dcdd09d1';

  /// Kurzform, unter der Click v2, Ride und manche Trainer den Dienst ankündigen.
  static const advertisedService = 'fc82';

  /// Tasten, Fahrdaten und Lebenszeichen (Benachrichtigungen).
  static const measurement = '00000002-19ca-4651-86e5-fa29dcdd09d1';

  /// Befehle (Schreiben ohne Antwort).
  static const command = '00000003-19ca-4651-86e5-fa29dcdd09d1';

  /// Antworten (Indications), u. a. die Bestätigung „RideOn“.
  static const response = '00000004-19ca-4651-86e5-fa29dcdd09d1';

  /// Herstellerkennung in den Herstellerdaten der Ankündigung.
  static const companyId = 0x094a;

  static final _rideOn = ascii.encode('RideOn');

  /// Art des Geräts aus den Herstellerdaten (Kennung [companyId], erstes Byte der Nutzdaten).
  static ZwiftDeviceKind? kindOf({required int companyId, required List<int> payload}) {
    if (companyId != ZwiftProtocol.companyId || payload.isEmpty) return null;
    return ZwiftDeviceKind.values.where((kind) => kind.code == payload.first).firstOrNull;
  }

  /// Verbindungsgruß an einen Controller. Der Click v2 erwartet die lange Form, ältere Geräte (ohne Verschlüsselung)
  /// nur „RideOn“.
  static List<int> pairController(ZwiftDeviceKind? kind) =>
      kind?.isClickV2 ?? false ? [..._rideOn, 0x02, 0x03] : [..._rideOn];

  /// Verbindungsgruß an die Gangschaltung eines Trainers.
  static List<int> pairTrainer() => [..._rideOn, 0x02, 0x01];

  /// Antwort „RideOn…“ auf den Gruß.
  static bool isPairConfirmation(List<int> bytes) =>
      bytes.length >= _rideOn.length && Iterable<int>.generate(_rideOn.length).every((i) => bytes[i] == _rideOn[i]);

  /// Startet die Gangschaltung des Trainers; er antwortet mit Fahrdaten.
  static List<int> hubStart() => const [0x41, 0x08, 0x05];

  /// Gewichte (einmal je Fahrt, als eigener Befehl – manche Trainer lehnen sie zusammen mit der Übersetzung ab).
  static List<int> weights({required double riderKg, double bikeKg = 10}) => [
    0x04,
    ..._Proto.message(5, [..._Proto.uint(4, (bikeKg * 100).round()), ..._Proto.uint(5, (riderKg * 100).round())]),
  ];

  /// Übersetzung (Kettenblatt ÷ Ritzel × Laufrad-Faktor) des virtuellen Gangs.
  static List<int> gearRatio(double ratio) => [0x04, ..._Proto.message(5, _Proto.uint(2, (ratio * 10000).round()))];

  /// Steigung und Fahrwiderstände. Eine Steigung von genau 0 nehmen manche Trainer nicht an, daher mindestens 0,01 %.
  static List<int> simulation({
    required double gradePercent,
    double crr = 0.004,
    double cwa = 0.51,
    double windSpeed = 0,
  }) {
    var incline = (gradePercent * 100).round();
    if (incline == 0) incline = 1;
    return [
      0x04,
      ..._Proto.message(4, [
        ..._Proto.sint(1, (windSpeed * 100).round()),
        ..._Proto.sint(2, incline),
        ..._Proto.uint(3, (cwa * 10000).round()),
        ..._Proto.uint(4, (crr * 100000).round()),
      ]),
    ];
  }

  /// Liest eine Meldung der Kennlinie [measurement]. `null` für Unbekanntes oder Abgeschnittenes.
  static ZwiftMessage? parse(List<int> bytes) {
    if (bytes.isEmpty) return null;
    final body = bytes.sublist(1);
    switch (bytes.first) {
      case 0x23:
        // Ride und Click v2: Bitfeld aller Tasten, 0 = gedrückt.
        final map = _Proto.decode(body)[1];
        if (map is! int) return null;
        return ZwiftButtons({
          for (final button in ZwiftButton.values)
            if (button.bit != null && map & button.bit! == 0) button,
        });
      case 0x37:
        // Click v1: Plus und Minus, 0 = gedrückt.
        final fields = _Proto.decode(body);
        return ZwiftButtons({if (fields[1] == 0) ZwiftButton.plus, if (fields[2] == 0) ZwiftButton.minus});
      case 0x03:
        final fields = _Proto.decode(body);
        int? read(int number) => fields[number] is int ? fields[number] as int : null;
        return ZwiftRidingData(
          power: read(1),
          cadence: read(2),
          speedKmh: read(3).let((value) => value / 100),
          heartRate: read(4),
        );
      case 0x19:
        return const ZwiftPing();
      default:
        return null;
    }
  }
}

/// Geräteart laut Herstellerdaten.
enum ZwiftDeviceKind {
  playRight(0x02),
  playLeft(0x03),
  rideRight(0x07),
  rideLeft(0x08),
  click(0x09),
  clickV2Right(0x0a),
  clickV2Left(0x0b);

  const ZwiftDeviceKind(this.code);

  final int code;

  bool get isClickV2 => this == clickV2Right || this == clickV2Left;

  /// Linke Hälfte eines zweiteiligen Controllers: sperrt Zwift sie, kommen ihre Tasten nur nach einer Freischaltung
  /// durch die Zwift-App (etwa alle 24 Stunden). Die rechte Hälfte meldet immer.
  bool get isLeftHalf => this == clickV2Left || this == rideLeft || this == playLeft;

  String get label => switch (this) {
    clickV2Right => 'Zwift Click (rechts)',
    clickV2Left => 'Zwift Click (links)',
    click => 'Zwift Click',
    rideRight => 'Zwift Ride (rechts)',
    rideLeft => 'Zwift Ride (links)',
    playRight => 'Zwift Play (rechts)',
    playLeft => 'Zwift Play (links)',
  };
}

/// Tasten der Zwift-Controller; [bit] ist die Stelle im Bitfeld von Ride und Click v2.
enum ZwiftButton {
  left(0x01),
  up(0x02),
  right(0x04),
  down(0x08),
  a(0x10),
  b(0x20),
  y(0x40),
  z(0x80),
  shiftUpLeft(0x0100),
  shiftDownLeft(0x0200),
  powerUpLeft(0x0400),
  powerLeft(0x0800),
  shiftUpRight(0x1000),
  shiftDownRight(0x2000),
  powerUpRight(0x4000),
  powerRight(0x8000),

  /// Click v1.
  plus(null),
  minus(null);

  const ZwiftButton(this.bit);

  final int? bit;
}

/// Was eine Taste beim Fahren bewirkt.
enum ControllerAction { shiftUp, shiftDown }

/// Meldung eines Controllers oder Trainers.
sealed class ZwiftMessage {
  const ZwiftMessage();
}

/// Gerade gedrückte Tasten.
final class ZwiftButtons extends ZwiftMessage {
  const ZwiftButtons(this.pressed);

  final Set<ZwiftButton> pressed;
}

/// Fahrdaten der Gangschaltung im Trainer (Antwort auf [ZwiftProtocol.hubStart]).
final class ZwiftRidingData extends ZwiftMessage {
  const ZwiftRidingData({this.power, this.cadence, this.speedKmh, this.heartRate});

  final int? power;
  final int? cadence;
  final double? speedKmh;
  final int? heartRate;
}

/// Lebenszeichen.
final class ZwiftPing extends ZwiftMessage {
  const ZwiftPing();
}

/// Macht aus dem Tastenzustand einzelne Schaltbefehle: ausgelöst wird beim Drücken (nicht beim Loslassen), damit das
/// Schalten sofort greift. Belegung wie bei BikeControl im Modus „nur rechts“: „+“ schaltet schwerer, „B“ leichter –
/// so genügt die rechte Hälfte des Click v2, die Zwift nicht sperrt. Das „−“ der linken Hälfte schaltet ebenfalls
/// leichter.
final class ZwiftKeyTracker {
  Set<ZwiftButton> _pressed = const {};

  static ControllerAction? actionOf(ZwiftButton button) => switch (button) {
    ZwiftButton.shiftUpRight || ZwiftButton.plus => ControllerAction.shiftUp,
    ZwiftButton.b ||
    ZwiftButton.shiftUpLeft ||
    ZwiftButton.shiftDownLeft ||
    ZwiftButton.shiftDownRight ||
    ZwiftButton.minus => ControllerAction.shiftDown,
    _ => null,
  };

  /// Neuer Tastenzustand; liefert die Befehle der eben gedrückten Tasten.
  List<ControllerAction> update(Set<ZwiftButton> pressed) {
    final fresh = pressed.difference(_pressed);
    _pressed = Set.unmodifiable(pressed);
    return [
      for (final button in ZwiftButton.values)
        if (fresh.contains(button)) ?actionOf(button),
    ];
  }
}

/// Kleinster Teil von Protocol Buffers, den die Nachrichten brauchen: ganze Zahlen und eingebettete Nachrichten.
abstract final class _Proto {
  static List<int> varint(int value) {
    var rest = value;
    final bytes = <int>[];
    do {
      var byte = rest & 0x7f;
      rest = rest >>> 7;
      if (rest != 0) byte |= 0x80;
      bytes.add(byte);
    } while (rest != 0);
    return bytes;
  }

  static List<int> uint(int number, int value) => [...varint(number << 3), ...varint(value)];

  /// Vorzeichenbehaftet mit ZigZag (`sint32`).
  static List<int> sint(int number, int value) => uint(number, ((value << 1) ^ (value >> 31)) & 0xffffffff);

  static List<int> message(int number, List<int> body) => [
    ...varint((number << 3) | 2),
    ...varint(body.length),
    ...body,
  ];

  /// Felder einer Nachricht: Zahlen als `int`, eingebettete Daten als `List<int>`. Endet die Nachricht mitten in einem
  /// Feld, gelten die bis dahin vollständigen Felder.
  static Map<int, Object> decode(List<int> bytes) {
    final fields = <int, Object>{};
    var offset = 0;
    int? read() {
      var value = 0;
      var shift = 0;
      while (offset < bytes.length) {
        final byte = bytes[offset++];
        value |= (byte & 0x7f) << shift;
        if (byte & 0x80 == 0) return value;
        shift += 7;
        if (shift > 63) return null;
      }
      return null;
    }

    while (offset < bytes.length) {
      final tag = read();
      if (tag == null) break;
      final number = tag >> 3;
      switch (tag & 7) {
        case 0:
          final value = read();
          if (value == null) return fields;
          fields[number] = value;
        case 2:
          final length = read();
          if (length == null || offset + length > bytes.length) return fields;
          fields[number] = bytes.sublist(offset, offset + length);
          offset += length;
        case 1:
          offset += 8;
        case 5:
          offset += 4;
        default:
          return fields;
      }
    }
    return fields;
  }
}

extension on int? {
  double? let(double Function(int value) transform) => this == null ? null : transform(this!);
}
