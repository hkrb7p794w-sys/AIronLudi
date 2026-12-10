// Wegangaben in Hinweisen (Inkonsistenz I-2): Jede Angabe „Ich › …“ in `lib/` muss zu einer Seite oder Zeile der Suche
// unter „Ich“ führen (`settings_index.dart`); alte Angaben „Einstellungen › …“ für Seiten der App gibt es nicht mehr.
import 'dart:io';

import 'package:aironludi/features/settings/settings_index.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// Gültige Wege ab „Ich“: jede Seite mit allen Teilwegen, jede Zeile der Suche hinter ihrer Seite, dazu die Abschnitte
/// „Konto“ und „Profil“ direkt unter „Ich“.
Set<String> _validTrails() {
  final trails = <String>{'Konto', 'Profil'};
  void add(List<String> path) {
    for (var length = 1; length <= path.length; length++) {
      trails.add(path.take(length).join(' › '));
    }
  }

  for (final page in SettingsPage.values) {
    add(page.path);
  }
  for (final entry in settingsEntries()) {
    add([...entry.page.path, entry.title]);
  }
  return trails;
}

/// Quelltext mit zusammengefügten Zeichenketten (`'…' '…'` über Zeilen) und Kommentarzeilen.
String _joined(String source) => source
    .replaceAll(RegExp(r"'\s*\n\s*'"), '')
    .replaceAll(RegExp(r'"\s*\n\s*"'), '')
    .replaceAll(RegExp(r'\s*\n\s*//+ ?'), ' ');

/// Liest den Weg ab [start] (hinter „Ich › “): je Stück der längste Name, der einen gültigen Weg fortsetzt.
/// `null`, wenn schon das erste Stück oder ein Stück nach „ › “ keinen gültigen Weg ergibt.
String? _trailAt(String text, int start, Set<String> trails, List<String> names) {
  var position = start;
  String? trail;
  while (true) {
    String? next;
    for (final name in names) {
      if (!text.startsWith(name, position)) continue;
      final candidate = trail == null ? name : '$trail › $name';
      if (!trails.contains(candidate)) continue;
      final after = position + name.length;
      if (after < text.length && RegExp(r'[\p{L}\p{N}-]', unicode: true).hasMatch(text[after])) continue;
      next = candidate;
      position = after;
      break;
    }
    if (next == null) return null;
    trail = next;
    if (!text.startsWith(' › ', position)) return trail;
    position += 3;
  }
}

void main() {
  final files = [
    for (final entity in Directory('lib').listSync(recursive: true))
      if (entity is File && entity.path.endsWith('.dart')) entity,
  ]..sort((a, b) => a.path.compareTo(b.path));
  final trails = _validTrails();
  final names = {for (final trail in trails) ...trail.split(' › ')}.toList()
    ..sort((a, b) => b.length.compareTo(a.length));

  test('jede Angabe „Ich › …“ führt zu einer Seite oder Zeile unter „Ich“', () {
    final wrong = <String>[];
    var checked = 0;
    for (final file in files) {
      final text = _joined(file.readAsStringSync());
      for (final match in RegExp('Ich › ').allMatches(text)) {
        checked++;
        if (_trailAt(text, match.end, trails, names) == null) {
          final end = (match.end + 60).clamp(0, text.length);
          wrong.add('${p.relative(file.path)}: ${text.substring(match.start, end).split('\n').first}');
        }
      }
    }
    expect(checked, greaterThan(20), reason: 'Die Suche nach Wegangaben findet nichts mehr.');
    expect(wrong, isEmpty, reason: 'Weg unter „Ich“ gibt es nicht (Namen wie in settings_index.dart)');
  });

  test('keine alten Angaben „Einstellungen › …“ für Seiten der App', () {
    // Erlaubt sind Wege in fremden Apps: Garmin Connect (Personal API Key) und intervals.icu (Developer Settings).
    final old = RegExp(r'Einstellungen › (?!Personal API Key|Developer Settings)');
    final wrong = [
      for (final file in files)
        for (final match in old.allMatches(_joined(file.readAsStringSync())))
          '${p.relative(file.path)}: ${match.group(0)}…',
    ];
    expect(wrong, isEmpty);
  });

  test('der Leser erkennt richtige und falsche Wege', () {
    String? read(String text) => _trailAt(text, 0, trails, names);
    expect(read('Training und Fitness › Laufen › Herzfrequenz ein'), 'Training und Fitness › Laufen › Herzfrequenz');
    expect(read('Technik › KI-Worker).'), 'Technik › KI-Worker');
    expect(read('KI und Automatisierung › Eigener Claude-Key)'), 'KI und Automatisierung › Eigener Claude-Key');
    expect(read('KI legt sie bei'), 'KI');
    expect(read('KI › Worker'), isNull);
    expect(read('Saison & Ziele'), isNull);
  });
}
