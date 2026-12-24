// Kleiner Schreiber für Vektorkacheln (nur Tests).
import 'dart:convert';
import 'dart:typed_data';

List<int> varint(int value) {
  final result = <int>[];
  var rest = value;
  while (rest > 0x7f) {
    result.add(rest & 0x7f | 0x80);
    rest >>= 7;
  }
  return result..add(rest);
}

List<int> block(int field, List<int> bytes) => [...varint(field << 3 | 2), ...varint(bytes.length), ...bytes];

List<int> number(int field, int value) => [...varint(field << 3), ...varint(value)];

int zigzag(int value) => value >= 0 ? value * 2 : -value * 2 - 1;

/// Linie (Typ 2), Fläche (3) oder Punkt (1) mit absoluten Koordinaten bei 4096 Einheiten je Kachel.
typedef TestFeature = ({int type, Map<String, String> tags, List<(int, int)> points});

Uint8List encodeTile(Map<String, List<TestFeature>> layers) => Uint8List.fromList([
  for (final MapEntry(key: name, value: features) in layers.entries) ...block(3, _layer(name, features)),
]);

List<int> _layer(String name, List<TestFeature> features) {
  final keys = {for (final feature in features) ...feature.tags.keys}.toList();
  final values = {for (final feature in features) ...feature.tags.values}.toList();
  return [
    ...block(1, utf8.encode(name)),
    for (final feature in features)
      ...block(2, [
        ...block(2, [
          for (final MapEntry(:key, :value) in feature.tags.entries) ...[
            ...varint(keys.indexOf(key)),
            ...varint(values.indexOf(value)),
          ],
        ]),
        ...number(3, feature.type),
        ...block(4, _geometry(feature)),
      ]),
    for (final key in keys) ...block(3, utf8.encode(key)),
    for (final value in values) ...block(4, block(1, utf8.encode(value))),
    ...number(5, 4096),
    ...number(15, 2),
  ];
}

List<int> _geometry(TestFeature feature) {
  var (x, y) = feature.points.first;
  final result = [...varint(1 << 3 | 1), ...varint(zigzag(x)), ...varint(zigzag(y))];
  if (feature.points.length > 1) result.addAll(varint(feature.points.length - 1 << 3 | 2));
  for (final (nextX, nextY) in feature.points.skip(1)) {
    result.addAll([...varint(zigzag(nextX - x)), ...varint(zigzag(nextY - y))]);
    (x, y) = (nextX, nextY);
  }
  if (feature.type == 3) result.addAll(varint(1 << 3 | 7));
  return result;
}
