import 'package:coach_core/coach_core.dart';
import 'package:url_launcher/url_launcher.dart';

/// Öffnet einen neuen Chat in Claude („In Claude öffnen“, `ExternalChat`). In Tests ersetzbar.
class ExternalChatLauncher {
  ExternalChatLauncher({Future<bool> Function(Uri url, LaunchMode mode)? open})
    : _open = open ?? ((url, mode) => launchUrl(url, mode: mode));

  final Future<bool> Function(Uri url, LaunchMode mode) _open;

  /// Zuerst die Claude-App (Universal Link bzw. App Link), ohne sie im Browser; `true`, wenn etwas aufging.
  Future<bool> openClaude() async {
    final url = ExternalChat.claudeNewChat;
    try {
      if (await _open(url, LaunchMode.externalNonBrowserApplication)) return true;
    } on Object {
      // Keine App für den Link: dann der Browser.
    }
    try {
      return await _open(url, LaunchMode.externalApplication);
    } on Object {
      return false;
    }
  }
}
