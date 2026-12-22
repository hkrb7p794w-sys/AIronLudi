// Zwei Muster, die Schrift unlesbar machen (Prüfung der App, 22.12.2026):
// 1. `surfaceContainer…` ist im Theme schon fast durchsichtig; `withValues(alpha: …)` macht daraus eine dichte Fläche.
// 2. `AppText` bringt die Textfarbe des Hintergrunds mit; auf gefüllten Knöpfen überschreibt sie die helle Schrift.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

Iterable<File> _sources() =>
    Directory('lib').listSync(recursive: true).whereType<File>().where((file) => file.path.endsWith('.dart'));

/// Der Aufruf ab [start] bis zur passenden schließenden Klammer.
String _call(String source, int start) {
  var depth = 0;
  for (var i = source.indexOf('(', start); i < source.length; i++) {
    if (source[i] == '(') depth++;
    if (source[i] == ')' && --depth == 0) return source.substring(start, i + 1);
  }
  return source.substring(start);
}

void main() {
  test('Glasflächen werden nicht über withValues verdichtet', () {
    final found = [
      for (final file in _sources())
        if (RegExp(r'surfaceContainer\w*\s*\.withValues\(').hasMatch(file.readAsStringSync())) file.path,
    ];
    expect(found, isEmpty);
  });

  test('Beschriftung gefüllter Knöpfe mit AppText nennt ihre Farbe', () {
    final found = <String>[];
    for (final file in _sources()) {
      final source = file.readAsStringSync();
      for (final button in RegExp(r'FilledButton(\.icon)?\(').allMatches(source)) {
        final call = _call(source, button.start);
        for (final text in RegExp(r'\bText\(').allMatches(call)) {
          final label = _call(call, text.start);
          if (label.contains('AppText.') && !label.contains('color:')) found.add('${file.path}: $label');
        }
      }
    }
    expect(found, isEmpty);
  });
}
