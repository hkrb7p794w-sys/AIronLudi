import '../nutrition/meal_category.dart';
import '../util/german_format.dart';
import 'widget_snapshot.dart';

/// Gesprochene Antworten für Siri (Kurzbefehle „Was steht heute an“ und „Ich habe … gegessen“). Kurz, ohne Symbole
/// und Abkürzungen, die eine Sprachausgabe falsch vorliest; Zahlen mit Tausenderpunkt wie in der App.
abstract final class VoiceAnswers {
  /// Antwort, wenn noch keine Einrichtung abgeschlossen ist.
  static const notReady = 'Richte AIronLudi zuerst in der App ein.';

  /// Antwort ohne KI-Zugang (Worker nicht eingerichtet).
  static const noAI = 'Mahlzeiten per Sprache brauchen die KI. Richte sie in AIronLudi unter Ich, KI ein.';

  /// Antwort, wenn nichts gesagt wurde.
  static const emptyMeal = 'Ich habe nicht verstanden, was du gegessen hast.';

  /// Plan, Tagesampel und Ernährung von heute aus dem frischen Stand der Widgets.
  static String today(WidgetSnapshot snapshot) {
    final parts = <String>[];
    final sessions = snapshot.today.sessions;
    final open = [
      for (final session in sessions)
        if (!session.done) _session(session),
    ];
    final done = sessions.length - open.length;
    if (sessions.isEmpty) {
      parts.add('Heute steht keine Einheit an.');
    } else if (open.isEmpty) {
      parts.add(
        sessions.length == 1 ? 'Deine Einheit heute ist erledigt.' : 'Alle $done Einheiten heute sind erledigt.',
      );
    } else {
      final already = done == 0 ? '' : ' Erledigt: $done.';
      parts.add('Heute steht an: ${_list(open)}.$already');
    }
    final headline = snapshot.today.headline.trim();
    if (headline.isNotEmpty) parts.add(_sentence(headline));
    final nutrition = snapshot.nutrition;
    if (nutrition != null) parts.add(_eaten(nutrition.kcal, nutrition.kcalTarget));
    return parts.join(' ');
  }

  /// Bestätigung nach dem Eintragen einer gesagten Mahlzeit; [kcalToday] und [kcalTarget] für den Rest des Tages.
  static String mealLogged({
    required String title,
    required double kcal,
    required MealCategory category,
    double? kcalToday,
    double? kcalTarget,
  }) {
    final parts = ['Eingetragen: $title, ${GermanFormat.grouped(kcal.round())} Kalorien, als ${category.label}.'];
    if (kcalToday != null && kcalTarget != null) {
      final rest = (kcalTarget - kcalToday).round();
      parts.add(
        rest >= 0
            ? 'Heute noch ${GermanFormat.grouped(rest)} Kalorien übrig.'
            : 'Heute ${GermanFormat.grouped(-rest)} Kalorien über dem Ziel.',
      );
    }
    return parts.join(' ');
  }

  /// Auswertung gescheitert: Der Text bleibt als offene Auswertung in der App.
  static String mealPending(String reason) =>
      'Das konnte ich gerade nicht auswerten${reason.isEmpty ? '' : ' ($reason)'}. Ich trage es nach, sobald es geht.';

  static String _session(WidgetSession session) {
    final target = session.target.replaceAll(RegExp(r'\s*·\s*'), ', ').trim();
    return target.isEmpty ? session.title : '${session.title}, $target';
  }

  static String _list(List<String> items) =>
      items.length == 1 ? items.single : '${items.sublist(0, items.length - 1).join('; ')} und ${items.last}';

  static String _eaten(double kcal, double? target) {
    final eaten = GermanFormat.grouped(kcal.round());
    if (target == null || target <= 0) return 'Gegessen: $eaten Kalorien.';
    return 'Gegessen: $eaten von ${GermanFormat.grouped(target.round())} Kalorien.';
  }

  static String _sentence(String text) => RegExp(r'[.!?]$').hasMatch(text) ? text : '$text.';
}
