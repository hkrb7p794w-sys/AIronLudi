import 'dart:convert';

/// Trainingsplan als Datei von außen („Teilen › AIronLudi“, z. B. aus Claude): Textdatei, Markdown oder JSON. Der
/// Inhalt geht an den KI-Import (`CoachImport`), der Plan, Saisonplan-Änderungen, Workouts und Wettkämpfe liest.
abstract final class PlanFile {
  /// Größer ist keine Antwort einer KI.
  static const maxBytes = 2 * 1024 * 1024;

  static const _extensions = {'txt', 'text', 'md', 'markdown', 'json'};

  /// Endung einer Datei, die als Trainingsplan gelesen wird. Dateien ohne Endung zählen dazu (geteilter Text).
  static bool isPlanFile(String name) {
    final dot = name.lastIndexOf('.');
    if (dot < 0) return true;
    return _extensions.contains(name.substring(dot + 1).toLowerCase());
  }

  /// Text der Datei: UTF-8 (fehlerhafte Zeichen ersetzt), ohne Byte-Order-Mark, Zeilenenden vereinheitlicht.
  static String decode(List<int> bytes) {
    var text = utf8.decode(bytes, allowMalformed: true);
    if (text.startsWith('\uFEFF')) text = text.substring(1);
    return text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  }
}
