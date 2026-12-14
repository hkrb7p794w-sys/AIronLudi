/// Bluetooth „Fitness Machine Service“ (FTMS, Bluetooth SIG): offener Standard, über den Smart-Trainer wie der Van
/// Rysel D100 Watt, Trittfrequenz und Tempo melden und Widerstand annehmen – Watt halten (ERG) oder Steigung
/// nachbilden (SIM). Nur Bytes, keine Bluetooth-Bibliothek: die App schreibt und liest damit.
library;

/// Vollständige 128-Bit-Kennung in Kleinbuchstaben; 16- und 32-Bit-Kurzformen liegen auf der Bluetooth-Basis. Zum
/// Vergleichen von Kennungen aus Suche, Diensten und Konstanten.
String fullBleUuid(String uuid) {
  var value = uuid.trim().toLowerCase();
  if (value.startsWith('0x')) value = value.substring(2);
  return switch (value.length) {
    4 => '0000$value-0000-1000-8000-00805f9b34fb',
    8 => '$value-0000-1000-8000-00805f9b34fb',
    _ => value,
  };
}

/// Kennungen des Dienstes (16-Bit-Kurzform, wie Bluetooth-Bibliotheken sie annehmen).
abstract final class Ftms {
  static const service = '1826';

  /// „Fitness Machine Feature“: was der Trainer kann (lesen).
  static const feature = '2acc';

  /// „Indoor Bike Data“: Messwerte etwa einmal pro Sekunde (Benachrichtigungen).
  static const indoorBikeData = '2ad2';

  /// „Fitness Machine Control Point“: Befehle schreiben, Antworten als Indications.
  static const controlPoint = '2ad9';

  /// „Fitness Machine Status“ (Benachrichtigungen, z. B. Kontrolle verloren).
  static const status = '2ada';

  /// Steuerung anfordern – muss vor jedem anderen Befehl kommen.
  static List<int> requestControl() => const [0x00];

  static List<int> reset() => const [0x01];

  static List<int> startOrResume() => const [0x07];

  /// Anhalten (1) bzw. Pausieren (2).
  static List<int> stop({bool pause = false}) => [0x08, if (pause) 0x02 else 0x01];

  /// ERG: der Trainer hält [watts] unabhängig von der Trittfrequenz.
  static List<int> targetPower(int watts) => [0x05, ..._int16(watts.clamp(0, 2000))];

  /// SIM: Steigung in Prozent, Rollwiderstand [crr] (dimensionslos) und Luftwiderstand [cw] in kg/m
  /// (½ · Luftdichte · cW · Stirnfläche). Werte außerhalb des Formats werden begrenzt.
  /// Befehl „Spin Down Control“ (Kalibrieren, [SpinDownState]).
  static const spinDownOpCode = 0x13;

  /// Kalibrierung starten; der Trainer antwortet mit dem Tempobereich und meldet den Ablauf über [status].
  static List<int> spinDown() => const [spinDownOpCode, 0x01];

  static List<int> simulation({
    required double gradePercent,
    double windSpeed = 0,
    double crr = 0.004,
    double cw = 0.51,
  }) => [
    0x11,
    ..._int16((windSpeed * 1000).round().clamp(-32768, 32767)),
    ..._int16((gradePercent * 100).round().clamp(-32768, 32767)),
    (crr * 10000).round().clamp(0, 255),
    (cw * 100).round().clamp(0, 255),
  ];

  static List<int> _int16(int value) {
    final raw = value & 0xffff;
    return [raw & 0xff, raw >> 8];
  }
}

/// Eine Meldung der Kennlinie „Indoor Bike Data“. Felder fehlen, wenn der Trainer sie nicht sendet.
final class IndoorBikeData {
  const IndoorBikeData({this.speedKmh, this.cadence, this.power, this.heartRate, this.distanceMeters});

  /// Tempo, das der Trainer selbst errechnet (bei festem Ritzel nur bedingt aussagekräftig).
  final double? speedKmh;

  /// Trittfrequenz in U/min.
  final double? cadence;
  final int? power;
  final int? heartRate;
  final int? distanceMeters;

  /// Liest die Bytes nach der Spezifikation (Flags in den ersten zwei Bytes). `null` bei zu kurzen Daten.
  static IndoorBikeData? parse(List<int> bytes) {
    if (bytes.length < 2) return null;
    final flags = bytes[0] | (bytes[1] << 8);
    var offset = 2;
    bool has(int bit) => flags & (1 << bit) != 0;
    int? take(int length, {bool signed = false}) {
      if (offset + length > bytes.length) return null;
      var value = 0;
      for (var index = 0; index < length; index++) {
        value |= bytes[offset + index] << (8 * index);
      }
      offset += length;
      if (signed && value & (1 << (8 * length - 1)) != 0) value -= 1 << (8 * length);
      return value;
    }

    double? speed;
    double? cadence;
    int? distance;
    int? power;
    int? heartRate;
    // Bit 0 („More Data“) ist umgekehrt: 0 bedeutet, dass das aktuelle Tempo folgt.
    if (!has(0)) speed = take(2).let((value) => value / 100);
    if (has(1)) take(2); // Durchschnittstempo
    if (has(2)) cadence = take(2).let((value) => value / 2);
    if (has(3)) take(2); // Durchschnittliche Trittfrequenz
    if (has(4)) distance = take(3);
    if (has(5)) take(2); // Widerstandsstufe
    if (has(6)) power = take(2, signed: true);
    if (has(7)) take(2); // Durchschnittsleistung
    if (has(8)) {
      take(2);
      take(2);
      take(1);
    }
    if (has(9)) heartRate = take(1);
    return IndoorBikeData(
      speedKmh: speed,
      cadence: cadence,
      power: power,
      heartRate: heartRate == 0 ? null : heartRate,
      distanceMeters: distance,
    );
  }
}

/// Was der Trainer laut „Fitness Machine Feature“ kann.
final class FtmsFeatures {
  const FtmsFeatures({
    this.cadence = false,
    this.power = false,
    this.targetPower = false,
    this.simulation = false,
    this.resistance = false,
    this.spinDown = false,
  });

  final bool cadence;
  final bool power;

  /// ERG (Watt vorgeben).
  final bool targetPower;

  /// SIM (Steigung, Roll- und Luftwiderstand vorgeben).
  final bool simulation;
  final bool resistance;

  /// Kalibrieren per Spin-Down ([Ftms.spinDown]).
  final bool spinDown;

  static FtmsFeatures parse(List<int> bytes) {
    if (bytes.length < 8) return const FtmsFeatures();
    final machine = bytes[0] | (bytes[1] << 8) | (bytes[2] << 16) | (bytes[3] << 24);
    final target = bytes[4] | (bytes[5] << 8) | (bytes[6] << 16) | (bytes[7] << 24);
    return FtmsFeatures(
      cadence: machine & (1 << 1) != 0,
      power: machine & (1 << 14) != 0,
      resistance: target & (1 << 2) != 0,
      targetPower: target & (1 << 3) != 0,
      simulation: target & (1 << 13) != 0,
      spinDown: target & (1 << 15) != 0,
    );
  }
}

/// Ergebnis eines Befehls am „Control Point“.
enum FtmsResult {
  success(0x01),
  notSupported(0x02),
  invalidParameter(0x03),
  failed(0x04),
  controlNotPermitted(0x05);

  const FtmsResult(this.code);

  final int code;
}

/// Stand der Kalibrierung, den der Trainer über „Fitness Machine Status“ meldet.
enum FtmsSpinDownStatus {
  /// Der Trainer bittet um eine Kalibrierung (freiwillige Meldung).
  requested(0x01),
  success(0x02),
  error(0x03),

  /// Jetzt aufhören zu treten und auslaufen lassen.
  stopPedaling(0x04);

  const FtmsSpinDownStatus(this.code);

  final int code;
}

/// Meldungen über „Fitness Machine Status“ (erstes Byte), soweit die App sie braucht.
abstract final class FtmsStatus {
  static const reset = 0x01;
  static const spinDownStatus = 0x14;
  static const controlPermissionLost = 0xff;

  /// Stand der Kalibrierung, `null` bei anderen Meldungen.
  static FtmsSpinDownStatus? spinDown(List<int> bytes) => bytes.length < 2 || bytes[0] != spinDownStatus
      ? null
      : FtmsSpinDownStatus.values.where((value) => value.code == bytes[1]).firstOrNull;

  /// Auslaufzeit, die manche Trainer mit dem Erfolg melden (Millisekunden, UINT16).
  static Duration? spinDownTime(List<int> bytes) {
    if (spinDown(bytes) != FtmsSpinDownStatus.success || bytes.length < 4) return null;
    final milliseconds = bytes[2] | (bytes[3] << 8);
    return milliseconds == 0 ? null : Duration(milliseconds: milliseconds);
  }

  /// Der Trainer nimmt keine Befehle mehr an, bis die App die Steuerung erneut anfordert: nach einem Reset oder wenn
  /// eine andere App sie übernommen hat.
  static bool needsControl(List<int> bytes) =>
      bytes.isNotEmpty && (bytes[0] == reset || bytes[0] == controlPermissionLost);
}

/// Antwort des Trainers auf einen Befehl (`0x80`, Befehl, Ergebnis, bei manchen Befehlen weitere Werte).
final class FtmsResponse {
  const FtmsResponse(this.opCode, this.result, [this.parameters = const []]);

  final int opCode;
  final FtmsResult result;

  /// Werte nach dem Ergebnis, z. B. der Tempobereich beim Spin-Down.
  final List<int> parameters;

  static FtmsResponse? parse(List<int> bytes) {
    if (bytes.length < 3 || bytes[0] != 0x80) return null;
    final result = FtmsResult.values.where((value) => value.code == bytes[2]).firstOrNull;
    return result == null ? null : FtmsResponse(bytes[1], result, List.unmodifiable(bytes.skip(3)));
  }
}

extension on int? {
  double? let(double Function(int value) transform) => this == null ? null : transform(this!);
}
