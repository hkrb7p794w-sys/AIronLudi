import '../calendar/calendar_day.dart';
import '../nutrition/meal_category.dart';
import '../nutrition/weight_trend.dart';
import '../util/german_format.dart';
import 'widget_snapshot.dart';

/// Gesprochene Antworten für Siri (Plan, Erholung, Ernährung, Woche; Mahlzeit, Wasser, Gewicht eintragen). Kurz, ohne Symbole
/// und Abkürzungen, die eine Sprachausgabe falsch vorliest; Zahlen mit Tausenderpunkt wie in der App.
abstract final class VoiceAnswers {
  /// Antwort, wenn noch keine Einrichtung abgeschlossen ist.
  static const notReady = 'Richte AIronLudi zuerst in der App ein.';

  /// Antwort ohne KI-Zugang (Worker nicht eingerichtet).
  static const noAI = 'Mahlzeiten per Sprache brauchen die KI. Richte sie in AIronLudi unter Ich, KI ein.';

  /// Antwort im Demo-Modus auf Einträge (Wasser, Gewicht).
  static const demo = 'Im Demo-Modus trage ich nichts ein.';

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

  /// Grenzen für ein gesagtes Gewicht; außerhalb fragt Siri nicht nach, sondern trägt nichts ein.
  static const minWeight = 30.0;
  static const maxWeight = 300.0;

  /// Grenzen für eine gesagte Wassermenge in ml.
  static const minWater = 50.0;
  static const maxWater = 3000.0;

  /// Erholung, Schlaf, Belastung und die Werte der Nacht; danach die Tagesampel.
  static String recovery(WidgetSnapshot snapshot) {
    final parts = <String>[];
    final vitals = snapshot.vitals;
    final values = <String>[
      if (vitals != null && _known(vitals.recovery.value)) 'Erholung ${_speak(vitals.recovery.value)}',
      if (vitals?.sleep case final sleep? when _known(sleep.value)) 'Schlaf ${_speak(sleep.value)}',
      for (final metric in const [HealthMetric.hrv, HealthMetric.restingHeartRate, HealthMetric.bodyBattery])
        if (snapshot.healthFor(metric)?.value case final value? when _known(value))
          '${_metricName(metric)} ${_speak(value)}',
      if (vitals != null && _known(vitals.strain.value)) 'Belastung bisher ${_speak(vitals.strain.value)}',
    ];
    parts.add(values.isEmpty ? 'Für heute liegen noch keine Erholungswerte vor.' : '${values.join(', ')}.');
    final headline = snapshot.today.headline.trim();
    if (headline.isNotEmpty) parts.add(_sentence(headline));
    return parts.join(' ');
  }

  /// Kalorien gegessen und übrig, Eiweiß und Wasser von heute.
  static String nutrition(WidgetSnapshot snapshot) {
    final nutrition = snapshot.nutrition;
    if (nutrition == null) return 'Heute ist noch nichts eingetragen.';
    final parts = [_eaten(nutrition.kcal, nutrition.kcalTarget)];
    final remaining = nutrition.kcalRemaining;
    if (remaining != null) {
      parts.add(
        remaining >= 0
            ? 'Noch ${GermanFormat.grouped(remaining)} Kalorien übrig.'
            : '${GermanFormat.grouped(-remaining)} Kalorien über dem Ziel.',
      );
    }
    final protein = nutrition.proteinTarget;
    parts.add(
      protein == null
          ? 'Eiweiß ${GermanFormat.grouped(nutrition.protein)} Gramm.'
          : 'Eiweiß ${GermanFormat.grouped(nutrition.protein)} von ${GermanFormat.grouped(protein)} Gramm.',
    );
    parts.add(_water(nutrition.waterMilliliters, nutrition.waterTarget));
    return parts.join(' ');
  }

  /// Fortschritt der Woche, Krafteinheiten und Serie.
  static String week(WidgetSnapshot snapshot) {
    final parts = <String>[];
    final progress = snapshot.today.week;
    if (progress != null && progress.trim().isNotEmpty) {
      parts.add('Diese Woche: ${_speak(progress.replaceAll(RegExp(r'\s*·\s*'), ', ').replaceAll('/', ' von '))}.');
    }
    final gym = snapshot.gym;
    if (gym != null) {
      parts.add(
        gym.weekPlanned == null
            ? 'Krafteinheiten: ${gym.weekDone}.'
            : 'Krafteinheiten: ${gym.weekDone} von ${gym.weekPlanned}.',
      );
    }
    final streak = snapshot.streak;
    if (streak != null && streak.days > 0) {
      parts.add(streak.days == 1 ? 'Serie: 1 Tag.' : 'Serie: ${streak.days} Tage.');
    }
    return parts.isEmpty ? 'Für diese Woche ist noch nichts geplant.' : parts.join(' ');
  }

  /// Bestätigung nach dem Eintragen von Wasser; [total] und [target] in ml nach dem Eintrag.
  static String waterLogged(double milliliters, {double? total, double? target}) {
    final parts = ['${GermanFormat.grouped(milliliters)} Milliliter Wasser eingetragen.'];
    if (total != null) parts.add(_water(total, target));
    return parts.join(' ');
  }

  /// Menge außerhalb von [minWater] … [maxWater].
  static const waterOutOfRange =
      'Diese Wassermenge trage ich nicht ein. Sag eine Menge zwischen 50 und 3.000 Milliliter.';

  /// Bestätigung nach dem Eintragen des Gewichts; [previous] ist die letzte Wägung vor heute.
  static String weightLogged(double kilograms, {WeightEntry? previous, CalendarDay? today}) {
    final parts = ['Gewicht ${GermanFormat.decimal(kilograms)} Kilogramm eingetragen.'];
    if (previous != null) {
      final difference = ((kilograms - previous.kilograms) * 10).round() / 10;
      final since = today != null && previous.day == today.adding(-1)
          ? 'gestern'
          : 'am ${previous.day.day}.${previous.day.month}.';
      final sentence = difference == 0
          ? 'Gleich wie $since'
          : '${GermanFormat.decimal(difference.abs())} Kilogramm ${difference < 0 ? 'weniger' : 'mehr'} als $since';
      parts.add(_sentence(sentence));
    }
    return parts.join(' ');
  }

  /// Gewicht außerhalb von [minWeight] … [maxWeight].
  static const weightOutOfRange = 'Das Gewicht kommt mir unwahrscheinlich vor. Ich habe nichts eingetragen.';

  static String _water(double milliliters, double? target) {
    final liters = GermanFormat.decimal(milliliters / 1000);
    if (target == null || target <= 0) return 'Getrunken: $liters Liter.';
    return 'Getrunken: $liters von ${GermanFormat.decimal(target / 1000)} Litern.';
  }

  static bool _known(String value) => value.trim().isNotEmpty && value.trim() != '–' && value.trim() != '-';

  static String _metricName(HealthMetric metric) => switch (metric) {
    HealthMetric.recovery => 'Erholung',
    _ => metric.title,
  };

  /// Einheiten ausschreiben, die eine Sprachausgabe sonst buchstabiert.
  static String _speak(String text) => text
      .replaceAllMapped(RegExp(r'(\d)\s*ms\b'), (match) => '${match[1]} Millisekunden')
      .replaceAllMapped(RegExp(r'(\d)\s*bpm\b'), (match) => '${match[1]} Schläge pro Minute')
      .replaceAllMapped(RegExp(r'(\d)\s*h\b'), (match) => '${match[1]} Stunden')
      .replaceAllMapped(RegExp(r'(\d)\s*min\b'), (match) => '${match[1]} Minuten')
      .replaceAllMapped(RegExp(r'(\d)\s*km\b'), (match) => '${match[1]} Kilometer');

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
