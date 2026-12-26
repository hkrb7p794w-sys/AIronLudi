/// Erfolge, nach denen die Bitte um eine Bewertung passt. Größeres zählt mehr.
enum ReviewMoment {
  /// Gym-Einheit, Aufzeichnung oder Fahrt drinnen beendet und Auswertung geschlossen.
  workout(1),

  /// Frühstück, Mittag- und Abendessen eines Tages eingetragen; höchstens einmal am Tag.
  foodDay(1),

  /// Neue Trophäe angesehen.
  trophy(2);

  const ReviewMoment(this.points);

  final int points;
}

/// Wann die Store-Ausgabe um eine Bewertung bittet: nach einem Erfolg, wenn die Person die App schon kennt, und selten.
/// Beide Stores verbieten, vorher nach der Zufriedenheit zu fragen, Sterne vorzugeben oder etwas dafür zu versprechen.
abstract final class ReviewRule {
  /// Punkte aus [ReviewMoment] seit der letzten Bitte.
  static const minimumPoints = 5;

  /// Erst wer die App eine Woche nutzt, kann etwas über sie sagen.
  static const acquaintance = Duration(days: 7);

  /// Abstand zwischen zwei Bitten. Apple zeigt den Dialog höchstens dreimal im Jahr.
  static const pause = Duration(days: 120);

  /// Nach einem Fehler in der App ist kein guter Moment.
  static const afterError = Duration(days: 2);

  static bool shouldAsk({
    required int points,
    required DateTime now,
    required DateTime firstSuccess,
    DateTime? lastAsked,
    DateTime? lastError,
  }) =>
      points >= minimumPoints &&
      now.difference(firstSuccess) >= acquaintance &&
      (lastAsked == null || now.difference(lastAsked) >= pause) &&
      (lastError == null || now.difference(lastError) >= afterError);
}
