import 'en/worker.dart';
import 'l10n.dart';

/// Meldungen des Workers kommen deutsch an und werden erst hier übersetzt. So braucht der Worker keine zweite Fassung,
/// und ältere Worker funktionieren weiter.
abstract final class WorkerErrors {
  static final List<(RegExp, String)> _patterns = [
    for (final german in workerEnglish.keys)
      if (german.contains('{0}')) (RegExp('^${german.split('{0}').map(RegExp.escape).join('(.+?)')}\$'), german),
  ];

  static String text(String error) {
    if (!L10n.isEnglish) return error;
    if (L10n.english(error) != null) return tr(error);
    for (final (pattern, german) in _patterns) {
      if (pattern.firstMatch(error) case final match?) return tr(german, [match[1]]);
    }
    return error;
  }
}
