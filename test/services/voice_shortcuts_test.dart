// Siri-Kurzbefehle: Anfrage vom AppDelegate (`input` über `aironludi/siri`) und Kanalname wie in Swift.
import 'dart:io';

import 'package:aironludi/services/background/voice_shortcuts.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  test('Anfrage lesen', () {
    expect(VoiceRequest.parse('today'), VoiceRequest.today);
    expect(VoiceRequest.parse('meal'), VoiceRequest.meal);
    expect(VoiceRequest.parse('nichts'), isNull);
    expect(VoiceRequest.parse(null), isNull);
  });

  test('Kanal und Einstieg wie im AppDelegate', () {
    final swift = File(p.join('ios', 'Runner', 'AppDelegate.swift')).readAsStringSync();
    expect(swift, contains('FlutterMethodChannel(name: "${VoiceShortcuts.channel.name}"'));
    expect(swift, contains('withEntrypoint: "siriShortcut"'));
    expect(swift, contains('libraryURI: "package:aironludi/services/background/voice_shortcuts.dart"'));
    for (final kind in VoiceRequest.values) {
      expect(swift, contains('SiriRequest.run(kind: "${kind.name}"'));
    }
  });
}
