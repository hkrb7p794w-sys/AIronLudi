import 'dart:isolate';

import 'app_language.dart';
import 'en/catalog.dart';

/// Übersetzung mit dem deutschen Text als Schlüssel. So bleibt die deutsche App unverändert, und fehlt eine Übersetzung,
/// steht dort der deutsche Text statt einer leeren Stelle.
abstract final class L10n {
  /// Sprache der angezeigten Texte; gesetzt von der App beim Start und beim Umschalten.
  static AppLanguage language = AppLanguage.german;

  static T pick<T>({required T german, required T english}) => switch (language) {
    AppLanguage.german => german,
    AppLanguage.english => english,
  };

  /// Rechnet [work] in einem eigenen Isolate; dort gilt sonst wieder Deutsch, weil jedes Isolate eigene Werte hat.
  static Future<T> isolate<T>(T Function() work) => Isolate.run(_carrying(language, work));

  static T Function() _carrying<T>(AppLanguage language, T Function() work) => () {
    L10n.language = language;
    return work();
  };

  static final _placeholder = RegExp(r'\{(\d+)\}');

  /// Setzt [args] an die Stellen `{0}`, `{1}` …
  static String fill(String text, List<Object?> args) => args.isEmpty
      ? text
      : text.replaceAllMapped(_placeholder, (match) {
          final index = int.parse(match[1]!);
          return index < args.length ? '${args[index]}' : match[0]!;
        });
}

/// Text in der Sprache der App: `tr('Noch {0} km', [rest])`. Nur beim Anzeigen aufrufen; gespeichert, verglichen und
/// an die Rechenregeln gegeben wird immer der deutsche Text. Neue Texte in `l10n/en/` eintragen.
String tr(String german, [List<Object?> args = const []]) =>
    L10n.fill(L10n.language == AppLanguage.english ? englishCatalog[german] ?? german : german, args);
