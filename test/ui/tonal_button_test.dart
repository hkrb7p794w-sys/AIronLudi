// Tonale Knöpfe brauchen `tonalButtonStyle`: Das Theme füllt gefüllte Knöpfe im Dunkelmodus dunkler, und ohne
// eigene Farben erbten `FilledButton.tonal` diese Fläche (hellblaue Schrift auf Blau, 1,9 : 1).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  test('FilledButton.tonal in lib/ nur mit tonalButtonStyle', () {
    final missing = <String>[];
    for (final file in Directory('lib').listSync(recursive: true).whereType<File>()) {
      if (!file.path.endsWith('.dart')) continue;
      final source = file.readAsStringSync();
      for (final match in RegExp(r'FilledButton\.tonal(Icon)?\(').allMatches(source)) {
        // Der Stil steht als erstes Argument oder in den Zeilen direkt danach.
        final call = source.substring(match.end, (match.end + 300).clamp(0, source.length));
        if (!call.contains('tonalButtonStyle(')) {
          final line = '\n'.allMatches(source.substring(0, match.start)).length + 1;
          missing.add('${p.posix.joinAll(p.split(file.path))}:$line');
        }
      }
    }
    expect(missing, isEmpty);
  });
}
