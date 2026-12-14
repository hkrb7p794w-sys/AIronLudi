import 'dart:io';

import 'package:aironludi/services/trainer/ride_voice.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:path/path.dart' as p;

/// Ansagen und Töne bei gesperrtem Bildschirm (Entscheidung vom 14.12.2026, „Fahrt bei gesperrtem Bildschirm“).
void main() {
  test('iOS: Wiedergabe statt „ambient“, unter Musik gemischt; Sprache macht sie leiser, Töne nicht', () {
    final tone = SystemRideVoice.toneContext();
    expect(tone.iOS.category, AVAudioSessionCategory.playback);
    expect(tone.iOS.options, {AVAudioSessionOptions.mixWithOthers});
    expect(tone.android.audioFocus, AndroidAudioFocus.none);
    expect(SystemRideVoice.speechCategory, IosTextToSpeechAudioCategory.playback);
    expect(SystemRideVoice.speechOptions, [
      IosTextToSpeechAudioCategoryOptions.mixWithOthers,
      IosTextToSpeechAudioCategoryOptions.duckOthers,
      IosTextToSpeechAudioCategoryOptions.interruptSpokenAudioAndMixWithOthers,
    ]);
    expect(SystemRideVoice.speechMode, IosTextToSpeechAudioMode.voicePrompt);
  });

  test('iOS darf im Hintergrund Ton ausgeben (Hintergrundmodus „audio“)', () {
    final plist = File(p.join('ios', 'Runner', 'Info.plist')).readAsStringSync();
    final modes = RegExp(r'<key>UIBackgroundModes</key>\s*<array>(.*?)</array>', dotAll: true).firstMatch(plist);
    expect(modes, isNotNull);
    expect(modes!.group(1), contains('<string>audio</string>'));
    // Die Verbindung zum Trainer bleibt wie bisher.
    expect(modes.group(1), contains('<string>bluetooth-central</string>'));
  });
}
