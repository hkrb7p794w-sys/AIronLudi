// Vektorkacheln (Mapbox Vector Tile 2.1) lesen – für die Straßenkarte des Routenplaners aus OpenFreeMap-Daten.
import 'dart:convert';
import 'dart:typed_data';

import '../l10n/l10n.dart';

enum VectorShape { point, line, polygon }

/// Ein Objekt einer Ebene (Straße, Waldfläche, Ortsname …).
final class VectorFeature {
  const VectorFeature(this.shape, this.properties, this.parts);

  final VectorShape shape;
  final Map<String, Object?> properties;

  /// Linienzüge bzw. Ringe, je abwechselnd x und y als Anteil der Kachel (0…1, am Rand etwas darüber hinaus).
  final List<Float32List> parts;

  String? text(String key) => properties[key] is String ? properties[key]! as String : null;
}

/// Ebenen einer Kachel nach Namen.
final class VectorTile {
  const VectorTile(this.layers);

  final Map<String, List<VectorFeature>> layers;

  List<VectorFeature> operator [](String layer) => layers[layer] ?? const [];

  /// Liest nur die Ebenen in [only]; kaputte Daten: [FormatException].
  static VectorTile decode(Uint8List bytes, {required Set<String> only}) {
    try {
      final layers = <String, List<VectorFeature>>{};
      final reader = _Reader(bytes);
      while (reader.next()) {
        if (reader.field != 3) {
          reader.skip();
          continue;
        }
        if (_layer(reader.bytes(), only) case (final name, final features)?) (layers[name] ??= []).addAll(features);
      }
      return VectorTile(layers);
    } on RangeError {
      throw FormatException(tr('Vektorkachel unvollständig'));
    }
  }

  static (String, List<VectorFeature>)? _layer(Uint8List bytes, Set<String> only) {
    var name = '';
    var extent = 4096;
    final keys = <String>[];
    final values = <Object?>[];
    final raw = <Uint8List>[];
    final reader = _Reader(bytes);
    while (reader.next()) {
      switch (reader.field) {
        case 1:
          name = utf8.decode(reader.bytes());
          if (!only.contains(name)) return null;
        case 2:
          raw.add(reader.bytes());
        case 3:
          keys.add(utf8.decode(reader.bytes()));
        case 4:
          values.add(_value(reader.bytes()));
        case 5:
          extent = reader.varint();
        default:
          reader.skip();
      }
    }
    if (!only.contains(name) || extent <= 0) return null;
    return (name, [for (final feature in raw) ?_feature(feature, keys, values, extent)]);
  }

  static Object? _value(Uint8List bytes) {
    final reader = _Reader(bytes);
    Object? value;
    while (reader.next()) {
      switch (reader.field) {
        case 1:
          value = utf8.decode(reader.bytes(), allowMalformed: true);
        case 2:
          value = reader.fixed(4).getFloat32(0, Endian.little);
        case 3:
          value = reader.fixed(8).getFloat64(0, Endian.little);
        case 4 || 5:
          value = reader.varint();
        case 6:
          value = _zigzag(reader.varint());
        case 7:
          value = reader.varint() != 0;
        default:
          reader.skip();
      }
    }
    return value;
  }

  static int _zigzag(int value) => (value >> 1) ^ -(value & 1);

  static VectorFeature? _feature(Uint8List bytes, List<String> keys, List<Object?> values, int extent) {
    VectorShape? shape;
    final properties = <String, Object?>{};
    var parts = const <Float32List>[];
    final reader = _Reader(bytes);
    while (reader.next()) {
      switch (reader.field) {
        case 2:
          final tags = _Reader(reader.bytes());
          while (tags.hasMore) {
            final key = tags.varint(), value = tags.varint();
            if (key < keys.length && value < values.length) properties[keys[key]] = values[value];
          }
        case 3:
          shape = switch (reader.varint()) {
            1 => VectorShape.point,
            2 => VectorShape.line,
            3 => VectorShape.polygon,
            _ => null,
          };
        case 4:
          parts = _geometry(reader.bytes(), extent);
        default:
          reader.skip();
      }
    }
    return shape == null || parts.isEmpty ? null : VectorFeature(shape, properties, parts);
  }

  static List<Float32List> _geometry(Uint8List bytes, int extent) {
    final reader = _Reader(bytes);
    final parts = <Float32List>[];
    var current = <double>[];
    void finish() {
      if (current.isNotEmpty) parts.add(Float32List.fromList(current));
      current = [];
    }

    var x = 0, y = 0;
    while (reader.hasMore) {
      final command = reader.varint();
      final count = command >> 3;
      switch (command & 7) {
        case 1 || 2:
          for (var index = 0; index < count; index++) {
            x += _zigzag(reader.varint());
            y += _zigzag(reader.varint());
            if (command & 7 == 1) finish();
            current.addAll([x / extent, y / extent]);
          }
        case 7:
          if (current.length >= 2) current.addAll([current[0], current[1]]);
        default:
          throw FormatException(tr('Unbekannter Zeichenbefehl in der Vektorkachel'));
      }
    }
    finish();
    return parts;
  }
}

/// Minimaler Leser für das Protobuf-Format.
final class _Reader {
  _Reader(this._data);

  final Uint8List _data;
  int _at = 0;
  int field = 0;
  int _wire = 0;

  bool get hasMore => _at < _data.length;

  bool next() {
    if (!hasMore) return false;
    final tag = varint();
    field = tag >> 3;
    _wire = tag & 7;
    return true;
  }

  int varint() {
    var result = 0;
    for (var shift = 0; shift < 64; shift += 7) {
      final byte = _data[_at++];
      result |= (byte & 0x7f) << shift;
      if (byte < 0x80) return result;
    }
    throw FormatException(tr('Zahl zu lang in der Vektorkachel'));
  }

  Uint8List bytes() {
    final length = varint();
    if (length < 0 || _at + length > _data.length) throw FormatException(tr('Vektorkachel unvollständig'));
    final result = Uint8List.sublistView(_data, _at, _at + length);
    _at += length;
    return result;
  }

  ByteData fixed(int length) {
    final result = ByteData.sublistView(_data, _at, _at + length);
    _at += length;
    return result;
  }

  void skip() {
    switch (_wire) {
      case 0:
        varint();
      case 1:
        _at += 8;
      case 2:
        bytes();
      case 5:
        _at += 4;
      default:
        throw FormatException(tr('Unbekannter Feldtyp in der Vektorkachel'));
    }
  }
}
