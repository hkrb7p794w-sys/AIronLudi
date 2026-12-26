/// Wann die Store-Ausgabe um eine Bewertung bittet: nach einem Erfolg, wenn die Person die App schon kennt, und selten.
abstract final class ReviewRule {
  /// Beendete Einheiten, bevor zum ersten Mal gefragt wird.
  static const minimumSuccesses = 5;

  /// Abstand zwischen zwei Fragen. Apple zeigt den Dialog höchstens dreimal im Jahr.
  static const pause = Duration(days: 120);

  static bool shouldAsk({required int successes, required DateTime now, DateTime? lastAsked}) =>
      successes >= minimumSuccesses && (lastAsked == null || now.difference(lastAsked) >= pause);
}
