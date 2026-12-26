import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../data/settings/settings_store.dart';
import '../ai/ai_client.dart';

/// Store-Ausgabe: Passt diese Version nicht mehr zum Server, bittet die App um ein Update (`GET /v1/app/store`). Alles auf dem
/// Gerät geht weiter, deshalb ist es ein Hinweis und keine Sperre.
final class StoreVersionService extends ChangeNotifier {
  StoreVersionService({
    required this._ai,
    required this._settings,
    required this._installedBuild,
    required this._enabled,
    this._server = '',
    bool? isIOS,
    DateTime Function()? clock,
  }) : _isIOS = isIOS ?? (!kIsWeb && Platform.isIOS),
       _clock = clock ?? DateTime.now;

  /// Gerätestand, nicht in der Sicherung.
  static const lastCheckKey = 'update.lastStoreCheck';
  static const interval = Duration(hours: 24);

  final AIClient _ai;
  final SettingsStore _settings;
  final Future<int?> Function() _installedBuild;
  final bool _enabled;

  /// Fester Server der Store-Ausgabe; leer = der eingestellte.
  final String _server;
  final bool _isIOS;
  final DateTime Function() _clock;

  /// Seite der App im Store, sobald ein Update nötig ist.
  Uri? get requiredUpdate => _required;
  Uri? _required;

  Future<void> check() async {
    // Auch ohne Konto: Wer nur das Tagebuch nutzt, braucht das Update genauso.
    final server = _server.isEmpty ? _ai.workerURL : _server;
    if (!_enabled || server.isEmpty) return;
    final now = _clock();
    final last = _settings.date(lastCheckKey);
    if (_required == null && last != null && !now.isBefore(last) && now.difference(last) < interval) return;
    try {
      final data = await _ai.send(
        'v1/app/store',
        method: 'GET',
        auth: AIAuth.none,
        server: server,
        timeout: const Duration(seconds: 15),
      );
      final json = jsonDecode(utf8.decode(data));
      final installed = await _installedBuild();
      if (json is! Map || installed == null) return;
      final (minBuild, url) = (json['minBuild'], json[_isIOS ? 'ios' : 'android']);
      final page = url is String ? Uri.tryParse(url) : null;
      final next = minBuild is int && installed < minBuild && page != null && page.isScheme('https') ? page : null;
      // Ein nötiges Update beim nächsten Start gleich wieder zeigen.
      await _settings.setDate(lastCheckKey, next == null ? now : null);
      if (next == _required) return;
      _required = next;
      notifyListeners();
    } on Object {
      // Kein Netz oder älterer Server: kein Hinweis.
    }
  }
}
