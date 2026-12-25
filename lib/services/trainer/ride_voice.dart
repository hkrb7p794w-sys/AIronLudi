import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter_tts/flutter_tts.dart';

/// Gibt Ansagen und Töne während einer Fahrt in AIronQuads aus (Auftrag vom 14.12.2026, Punkt 3).
abstract interface class RideVoice {
  /// Ton sofort (der Countdown muss pünktlich sein), Sprache nacheinander, damit sich nichts überlagert.
  void play(RideCue cue);

  /// Laufende Ansage abbrechen (Ende der Fahrt).
  void stop();
}

/// Ohne Ausgabe (Tests, Hintergrund); `createAppContainer` setzt [SystemRideVoice].
final class SilentRideVoice implements RideVoice {
  const SilentRideVoice();

  @override
  void play(RideCue cue) {}

  @override
  void stop() {}
}

/// Sprachausgabe des Systems (iOS AVSpeechSynthesizer, Android TextToSpeech) und Töne aus den Assets. Fehler (keine
/// deutsche Stimme, kein Lautsprecher) verschluckt sie: Ansagen sind Beiwerk.
///
/// iOS spielt beides als Wiedergabe („playback“, Entscheidung vom 14.12.2026), nicht „ambient“ wie die Pausentöne im
/// Gym: „ambient“ verstummt mit dem gesperrten Bildschirm und dem Stummschalter, und während der Fahrt liegt das
/// Telefon oft gesperrt da (Sperrbildschirm, Hintergrundmodus `audio`). Laufende Musik spielt weiter; während einer
/// Ansage wird sie leiser, bei Tönen nicht (sonst pumpt sie im Countdown).
final class SystemRideVoice implements RideVoice {
  /// Pause zwischen Ton und Sprache, damit beides nicht übereinanderliegt.
  static const _afterTone = Duration(milliseconds: 700);

  /// Töne: unter laufende Musik gemischt, auch bei gesperrtem Bildschirm.
  static AudioContext toneContext() => AudioContext(
    iOS: AudioContextIOS(options: const {AVAudioSessionOptions.mixWithOthers}),
    android: const AudioContextAndroid(
      contentType: AndroidContentType.sonification,
      usageType: AndroidUsageType.assistanceSonification,
      audioFocus: AndroidAudioFocus.none,
    ),
  );

  /// Sprache: wie Navigations-Ansagen (Modus „voicePrompt“) – Musik währenddessen leiser, Podcasts halten kurz an;
  /// `flutter_tts` gibt beides nach jeder Ansage wieder frei.
  static const speechCategory = IosTextToSpeechAudioCategory.playback;
  static const speechOptions = [
    IosTextToSpeechAudioCategoryOptions.mixWithOthers,
    IosTextToSpeechAudioCategoryOptions.duckOthers,
    IosTextToSpeechAudioCategoryOptions.interruptSpokenAudioAndMixWithOthers,
  ];
  static const speechMode = IosTextToSpeechAudioMode.voicePrompt;

  FlutterTts? _tts;
  AudioPlayer? _player;
  Future<void> _queue = Future.value();
  var _generation = 0;

  @override
  void play(RideCue cue) {
    if (cue.tone case final tone?) unawaited(_tone(tone));
    final speech = cue.speech;
    if (speech == null) return;
    final generation = _generation;
    _queue = _queue.then((_) async {
      if (generation != _generation) return;
      if (cue.tone != null) await Future<void>.delayed(_afterTone);
      if (generation != _generation) return;
      await _speak(speech);
    });
  }

  @override
  void stop() {
    _generation += 1;
    unawaited(_tts?.stop().then<void>((_) {}, onError: (Object _) {}));
  }

  Future<void> _tone(CueTone tone) async {
    try {
      final player = _player ??= AudioPlayer();
      await player.setAudioContext(toneContext());
      await player.play(AssetSource('sounds/${toneFile(tone)}'));
    } on Object {
      // Ohne Ton geht die Fahrt weiter.
    }
  }

  Future<void> _speak(String text) async {
    try {
      final tts = _tts ??= await _setUp(FlutterTts());
      await tts.setLanguage(L10n.language.locale.replaceAll('_', '-'));
      // Ein Ton davor hat die Sitzung der App für sich eingestellt (ohne Leiser): vor jeder Ansage zurück.
      await tts.setIosAudioCategory(speechCategory, speechOptions, speechMode);
      await tts.speak(text);
    } on Object {
      // Ohne Stimme bleiben die Töne.
    }
  }

  static Future<FlutterTts> _setUp(FlutterTts tts) async {
    await tts.awaitSpeakCompletion(true);
    return tts;
  }

  /// Datei unter `assets/sounds` je Ton.
  static String toneFile(CueTone tone) => switch (tone) {
    CueTone.countdown => 'rest-beep.wav',
    CueTone.change => 'rest-chime.wav',
    CueTone.done => 'rest-bell.wav',
  };
}

/// Für Tests: merkt sich, was ausgegeben worden wäre.
final class FakeRideVoice implements RideVoice {
  final List<RideCue> played = [];
  var stopped = 0;

  List<String> get speech => [for (final cue in played) ?cue.speech];

  @override
  void play(RideCue cue) => played.add(cue);

  @override
  void stop() => stopped += 1;
}
