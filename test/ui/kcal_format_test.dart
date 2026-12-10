// Kalorien mit Tausenderpunkt (Inkonsistenz I-5): „2.400 kcal“ wie auf den Training-Seiten und in den Widgets, nicht
// „2400 kcal“. Neue Stellen sollen `GermanFormat.grouped` bzw. `formatKilocalories` nutzen.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  test('Kalorien in lib/ nur mit Tausenderpunkt', () {
    // `${x.round()} kcal`, `${GermanFormat.number(x)} kcal`, `$kcal kcal` und Kennzahlen `('…', '${x.round()}', 'kcal')`.
    final patterns = [
      RegExp(r'\.(round|toInt|truncate)\(\)\} ?kcal'),
      RegExp(r'GermanFormat\.number\(.*\)\} kcal'),
      RegExp(r'\$[a-zA-Z_]+ kcal'),
      RegExp(r"\.(round|toInt)\(\)\}', 'kcal'"),
    ];
    final wrong = [
      for (final entity in Directory('lib').listSync(recursive: true))
        if (entity is File && entity.path.endsWith('.dart'))
          for (final (index, line) in entity.readAsLinesSync().indexed)
            if (patterns.any((pattern) => pattern.hasMatch(line)))
              '${p.relative(entity.path)}:${index + 1}: ${line.trim()}',
    ];
    expect(wrong, isEmpty);
  });
}
