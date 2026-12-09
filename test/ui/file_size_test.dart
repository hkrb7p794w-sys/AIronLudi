// Übersicht (Roast-PR 22): Keine Datei der App über 800 Zeilen – größere Screens und Controller in eigene Dateien
// teilen (Abschnitte, Hilfsklassen, `part`). Erzeugter Code (`*.g.dart`) zählt nicht; `coach_core` bildet die
// Swift-Dateien 1:1 ab und bleibt außen vor.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

const _limit = 800;

void main() {
  test('keine Datei in lib über $_limit Zeilen', () {
    final tooLong = <String>[];
    final files = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart') && !file.path.endsWith('.g.dart'));
    for (final file in files) {
      final lines = file.readAsLinesSync().length;
      if (lines > _limit) tooLong.add('${p.posix.joinAll(p.split(p.normalize(file.path)))}: $lines Zeilen');
    }
    expect(tooLong, isEmpty, reason: 'Bitte die Datei teilen (eigene Datei für Abschnitte oder Hilfsklassen).');
  });
}
