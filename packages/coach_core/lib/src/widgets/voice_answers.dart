import '../calendar/calendar_day.dart';
import '../l10n/l10n.dart';
import '../nutrition/meal_category.dart';
import '../nutrition/weight_trend.dart';
import '../units/units.dart';
import '../util/german_format.dart';
import 'widget_snapshot.dart';

/// Gesprochene Antworten für Siri (Plan, Erholung, Ernährung, Woche; Mahlzeit, Wasser, Gewicht eintragen). Kurz, ohne Symbole
/// und Abkürzungen, die eine Sprachausgabe falsch vorliest; Zahlen mit Tausenderpunkt wie in der App.
abstract final class VoiceAnswers {
  /// Antwort, wenn noch keine Einrichtung abgeschlossen ist.
  static String get notReady => tr('Richte AIronLudi zuerst in der App ein.');

  /// Antwort ohne KI-Zugang (Worker nicht eingerichtet).
  static String get noAI => tr('Mahlzeiten per Sprache brauchen die KI. Richte sie in AIronLudi unter Ich, KI ein.');

  /// Antwort im Demo-Modus auf Einträge (Wasser, Gewicht).
  static String get demo => tr('Im Demo-Modus trage ich nichts ein.');

  /// Antwort, wenn nichts gesagt wurde.
  static String get emptyMeal => tr('Ich habe nicht verstanden, was du gegessen hast.');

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
      parts.add(tr('Heute steht keine Einheit an.'));
    } else if (open.isEmpty) {
      parts.add(
        sessions.length == 1
            ? tr('Deine Einheit heute ist erledigt.')
            : tr('Alle {0} Einheiten heute sind erledigt.', [done]),
      );
    } else {
      final already = done == 0 ? '' : tr(' Erledigt: {0}.', [done]);
      parts.add(tr('Heute steht an: {0}.{1}', [_list(open), already]));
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
    final parts = [
      tr('Eingetragen: {0}, {1} Kalorien, als {2}.', [title, GermanFormat.grouped(kcal.round()), category.label]),
    ];
    if (kcalToday != null && kcalTarget != null) {
      final rest = (kcalTarget - kcalToday).round();
      parts.add(
        rest >= 0
            ? tr('Heute noch {0} Kalorien übrig.', [GermanFormat.grouped(rest)])
            : tr('Heute {0} Kalorien über dem Ziel.', [GermanFormat.grouped(-rest)]),
      );
    }
    return parts.join(' ');
  }

  /// Auswertung gescheitert: Der Text bleibt als offene Auswertung in der App.
  static String mealPending(String reason) => tr(
    'Das konnte ich gerade nicht auswerten{0}. Ich trage es nach, sobald es geht.',
    [reason.isEmpty ? '' : ' ($reason)'],
  );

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
      if (vitals != null && _known(vitals.recovery.value)) tr('Erholung {0}', [_speak(vitals.recovery.value)]),
      if (vitals?.sleep case final sleep? when _known(sleep.value)) tr('Schlaf {0}', [_speak(sleep.value)]),
      for (final metric in const [HealthMetric.hrv, HealthMetric.restingHeartRate, HealthMetric.bodyBattery])
        if (snapshot.healthFor(metric)?.value case final value? when _known(value))
          '${_metricName(metric)} ${_speak(value)}',
      if (vitals != null && _known(vitals.strain.value)) tr('Belastung bisher {0}', [_speak(vitals.strain.value)]),
    ];
    parts.add(values.isEmpty ? tr('Für heute liegen noch keine Erholungswerte vor.') : '${values.join(', ')}.');
    final headline = snapshot.today.headline.trim();
    if (headline.isNotEmpty) parts.add(_sentence(headline));
    return parts.join(' ');
  }

  /// Kalorien gegessen und übrig, Eiweiß und Wasser von heute.
  static String nutrition(WidgetSnapshot snapshot) {
    final nutrition = snapshot.nutrition;
    if (nutrition == null) return tr('Heute ist noch nichts eingetragen.');
    final parts = [_eaten(nutrition.kcal, nutrition.kcalTarget)];
    final remaining = nutrition.kcalRemaining;
    if (remaining != null) {
      parts.add(
        remaining >= 0
            ? tr('Noch {0} Kalorien übrig.', [GermanFormat.grouped(remaining)])
            : tr('{0} Kalorien über dem Ziel.', [GermanFormat.grouped(-remaining)]),
      );
    }
    final protein = nutrition.proteinTarget;
    parts.add(
      protein == null
          ? tr('Eiweiß {0} Gramm.', [GermanFormat.grouped(nutrition.protein)])
          : tr('Eiweiß {0} von {1} Gramm.', [GermanFormat.grouped(nutrition.protein), GermanFormat.grouped(protein)]),
    );
    parts.add(_water(nutrition.waterMilliliters, nutrition.waterTarget));
    return parts.join(' ');
  }

  /// Fortschritt der Woche, Krafteinheiten und Serie.
  static String week(WidgetSnapshot snapshot) {
    final parts = <String>[];
    final progress = snapshot.today.week;
    if (progress != null && progress.trim().isNotEmpty) {
      parts.add(
        tr('Diese Woche: {0}.', [_speak(progress.replaceAll(RegExp(r'\s*·\s*'), ', ').replaceAll('/', tr(' von ')))]),
      );
    }
    final gym = snapshot.gym;
    if (gym != null) {
      parts.add(
        gym.weekPlanned == null
            ? tr('Krafteinheiten: {0}.', [gym.weekDone])
            : tr('Krafteinheiten: {0} von {1}.', [gym.weekDone, gym.weekPlanned]),
      );
    }
    final streak = snapshot.streak;
    if (streak != null && streak.days > 0) {
      parts.add(streak.days == 1 ? tr('Serie: 1 Tag.') : tr('Serie: {0} Tage.', [streak.days]));
    }
    return parts.isEmpty ? tr('Für diese Woche ist noch nichts geplant.') : parts.join(' ');
  }

  /// Bestätigung nach dem Eintragen von Wasser; [total] und [target] in ml nach dem Eintrag.
  static String waterLogged(double milliliters, {double? total, double? target}) {
    final parts = [
      tr(Units.isImperial ? '{0} Flüssigunzen Wasser eingetragen.' : '{0} Milliliter Wasser eingetragen.', [
        GermanFormat.grouped(Units.fromMilliliters(milliliters)),
      ]),
    ];
    if (total != null) parts.add(_water(total, target));
    return parts.join(' ');
  }

  /// Menge außerhalb von [minWater] … [maxWater].
  static String get waterOutOfRange => tr(
    Units.isImperial
        ? 'Diese Wassermenge trage ich nicht ein. Sag eine Menge zwischen 2 und 100 Flüssigunzen.'
        : 'Diese Wassermenge trage ich nicht ein. Sag eine Menge zwischen 50 und 3.000 Milliliter.',
  );

  /// Bestätigung nach dem Eintragen des Gewichts; [previous] ist die letzte Wägung vor heute.
  static String weightLogged(double kilograms, {WeightEntry? previous, CalendarDay? today}) {
    final parts = [
      tr(Units.isImperial ? 'Gewicht {0} Pfund eingetragen.' : 'Gewicht {0} Kilogramm eingetragen.', [
        GermanFormat.decimal(Units.fromKilograms(kilograms)),
      ]),
    ];
    if (previous != null) {
      final difference = ((kilograms - previous.kilograms) * 10).round() / 10;
      final since = today != null && previous.day == today.adding(-1)
          ? tr('gestern')
          : tr('am {0}', [GermanFormat.dayMonth(previous.day)]);
      final sentence = difference == 0
          ? tr('Gleich wie {0}', [since])
          : tr(
              switch ((Units.isImperial, difference < 0)) {
                (true, true) => '{0} Pfund weniger als {1}',
                (true, false) => '{0} Pfund mehr als {1}',
                (false, true) => '{0} Kilogramm weniger als {1}',
                (false, false) => '{0} Kilogramm mehr als {1}',
              },
              [GermanFormat.decimal(Units.fromKilograms(difference.abs())), since],
            );
      parts.add(_sentence(sentence));
    }
    return parts.join(' ');
  }

  /// Gewicht außerhalb von [minWeight] … [maxWeight].
  static String get weightOutOfRange => tr('Das Gewicht kommt mir unwahrscheinlich vor. Ich habe nichts eingetragen.');

  static String _water(double milliliters, double? target) {
    if (Units.isImperial) return _fluidOunces(milliliters, target);
    final liters = GermanFormat.decimal(milliliters / 1000);
    if (target == null || target <= 0) return tr('Getrunken: {0} Liter.', [liters]);
    return tr('Getrunken: {0} von {1} Litern.', [liters, GermanFormat.decimal(target / 1000)]);
  }

  static String _fluidOunces(double milliliters, double? target) {
    final ounces = GermanFormat.grouped(Units.fromMilliliters(milliliters));
    if (target == null || target <= 0) return tr('Getrunken: {0} Flüssigunzen.', [ounces]);
    return tr('Getrunken: {0} von {1} Flüssigunzen.', [ounces, GermanFormat.grouped(Units.fromMilliliters(target))]);
  }

  static bool _known(String value) => value.trim().isNotEmpty && value.trim() != '–' && value.trim() != '-';

  static String _metricName(HealthMetric metric) => switch (metric) {
    HealthMetric.recovery => tr('Erholung'),
    _ => metric.title,
  };

  /// Einheiten ausschreiben, die eine Sprachausgabe sonst buchstabiert.
  static String _speak(String text) => text
      .replaceAllMapped(RegExp(r'(\d)\s*ms\b'), (match) => tr('{0} Millisekunden', [match[1]]))
      .replaceAllMapped(RegExp(r'(\d)\s*bpm\b'), (match) => tr('{0} Schläge pro Minute', [match[1]]))
      .replaceAllMapped(RegExp(r'(\d)\s*h\b'), (match) => tr('{0} Stunden', [match[1]]))
      .replaceAllMapped(RegExp(r'(\d)\s*min\b'), (match) => tr('{0} Minuten', [match[1]]))
      .replaceAllMapped(RegExp(r'(\d)\s*km\b'), (match) => tr('{0} Kilometer', [match[1]]))
      .replaceAllMapped(RegExp(r'(\d)\s*mi\b'), (match) => tr('{0} Meilen', [match[1]]));

  static String _session(WidgetSession session) {
    final target = session.target.replaceAll(RegExp(r'\s*·\s*'), ', ').trim();
    return target.isEmpty ? session.title : '${session.title}, $target';
  }

  static String _list(List<String> items) =>
      items.length == 1 ? items.single : tr('{0} und {1}', [items.sublist(0, items.length - 1).join('; '), items.last]);

  static String _eaten(double kcal, double? target) {
    final eaten = GermanFormat.grouped(kcal.round());
    if (target == null || target <= 0) return tr('Gegessen: {0} Kalorien.', [eaten]);
    return tr('Gegessen: {0} von {1} Kalorien.', [eaten, GermanFormat.grouped(target.round())]);
  }

  static String _sentence(String text) => RegExp(r'[.!?]$').hasMatch(text) ? text : '$text.';
}
