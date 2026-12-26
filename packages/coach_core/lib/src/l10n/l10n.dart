import 'dart:async';
import 'dart:isolate';

import '../app/app_terms.dart';
import 'app_language.dart';
import 'en/catalog.dart';
import 'store_texts.dart';

/// Übersetzung mit dem deutschen Text als Schlüssel. So bleibt die deutsche App unverändert, und fehlt eine Übersetzung,
/// steht dort der deutsche Text statt einer leeren Stelle.
abstract final class L10n {
  /// Sprache der angezeigten Texte; gesetzt von der App beim Start und beim Umschalten.
  static AppLanguage get language => Zone.current[_zoneKey] as AppLanguage? ?? _language;
  static set language(AppLanguage value) => _language = value;
  static bool get isEnglish => language == AppLanguage.english;
  static AppLanguage _language = AppLanguage.german;
  static final _zoneKey = Object();

  /// Rechnet [work] mit deutschen Texten, auch über `await` hinweg: für Exporte, Prüfungen und Anfragen an die KI, deren
  /// Aufbau feste deutsche Bezeichnungen erwartet.
  static T inGerman<T>(T Function() work) => runZoned(work, zoneValues: {_zoneKey: AppLanguage.german});

  /// Englische Fassung eines Textes, unabhängig von der gewählten Sprache; `null` ohne Eintrag.
  static String? english(String german) => englishCatalog[german];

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
/// an die Rechenregeln gegeben wird immer der deutsche Text. Neue Texte in `l10n/en/` eintragen. Den Namen der App setzt
/// [AppTerms.brand] je Ausgabe ein; Texte zum eigenen Betrieb haben im Store eine andere Fassung ([storeTexts]).
String tr(String german, [List<Object?> args = const []]) {
  final english = L10n.isEnglish;
  final store = AppTerms.pick(null, storeTexts[german]);
  final text = store == null ? (english ? englishCatalog[german] ?? german : german) : (english ? store.en : store.de);
  return L10n.fill(AppTerms.brand(text), args);
}

/// Übersetztes Hauptwort mitten im Satz: Englisch klein („More fibre“), Deutsch bleibt groß. Abkürzungen behalten ihre
/// Schreibweise („HRV“, „pH“).
String inSentence(String translated) => L10n.isEnglish && RegExp('^[A-Z][a-z]').hasMatch(translated)
    ? '${translated[0].toLowerCase()}${translated.substring(1)}'
    : translated;
