import Foundation

// Texte der nativen Teile auf Deutsch und Englisch. Der deutsche Text ist der Schlüssel (wie `tr` in Dart); die
// englischen Fassungen stehen in `en.lproj` und entstehen mit `dart run tool/native_texts.dart` aus dem Katalog in `coach_core`.
// Es gilt die Sprache, die in der App gewählt ist (`NativeLanguage`, je Ziel eigene Ablage), nicht die des Geräts.

/// Text in der Sprache der App; `{0}`, `{1}` … werden durch die Werte ersetzt.
nonisolated func tr(_ german: String, _ values: Any...) -> String {
  var parts = NativeText.translated(german).components(separatedBy: "{")
  var result = parts.removeFirst()
  for part in parts {
    guard let end = part.firstIndex(of: "}"), let index = Int(part[..<end]), values.indices.contains(index) else {
      result += "{" + part
      continue
    }
    result += "\(values[index])" + part[part.index(after: end)...]
  }
  return result
}

nonisolated enum NativeText {
  /// Sprache der App; bevor sie einmal offen war, die des Geräts.
  static var isEnglish: Bool {
    (NativeLanguage.stored ?? Bundle.main.preferredLocalizations.first ?? "de").hasPrefix("en")
  }

  static func translated(_ german: String) -> String {
    guard isEnglish, let path = Bundle.main.path(forResource: "en", ofType: "lproj"), let bundle = Bundle(path: path)
    else { return german }
    return bundle.localizedString(forKey: german, value: german, table: nil)
  }
}
