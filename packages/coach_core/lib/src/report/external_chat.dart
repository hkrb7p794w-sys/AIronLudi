import '../l10n/l10n.dart';

/// Auswertung in einer KI-App über das eigene Konto (z. B. Claude, kostenlos im Rahmen des eigenen Plans): Prompt samt
/// Daten in die Zwischenablage, App öffnen, Antwort kopieren, in AIronLudi übernehmen (`CoachImport`).
///
/// Bewusst ohne vorausgefüllten Link (`claude.ai/new?q=…`): Mit Daten ist der Text zu lang für eine Adresse, und ob die
/// Apps den Parameter übernehmen, ist nicht zugesichert. Die Zwischenablage funktioniert mit jeder App.
abstract final class ExternalChat {
  /// Neuer Chat in Claude: öffnet die Claude-App, falls installiert, sonst den Browser.
  static final claudeNewChat = Uri.parse('https://claude.ai/new');

  /// Was nach dem Zurückkommen in der Zwischenablage steht.
  static ExternalAnswer answer(String? clipboard, {required String? sent}) {
    final text = clipboard?.trim() ?? '';
    if (text.isEmpty) return ExternalAnswer.empty;
    if (sent != null && text == sent.trim()) return ExternalAnswer.ownPrompt;
    return ExternalAnswer.answer;
  }

  /// Hinweis, wenn noch keine Antwort in der Zwischenablage steht.
  static String? hint(ExternalAnswer answer) => switch (answer) {
    ExternalAnswer.empty => tr(
      'Die Zwischenablage ist leer. Kopiere in der KI-App die ganze Antwort (Kopieren-Symbol unter der Antwort) und '
      'tippe dann erneut auf „Antwort übernehmen“.',
    ),
    ExternalAnswer.ownPrompt => tr(
      'In der Zwischenablage steht noch der Prompt. Kopiere in der KI-App die Antwort (Kopieren-Symbol unter der '
      'Antwort) und tippe dann erneut auf „Antwort übernehmen“.',
    ),
    ExternalAnswer.answer => null,
  };
}

enum ExternalAnswer {
  /// Nichts kopiert.
  empty,

  /// Noch der eigene Prompt: Die Antwort wurde nicht kopiert.
  ownPrompt,

  /// Etwas anderes: vermutlich die Antwort der KI (ob ein Block darin steht, prüft `CoachImport`).
  answer,
}
