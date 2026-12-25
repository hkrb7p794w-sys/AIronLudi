import 'dart:math' as math;

import '../l10n/l10n.dart';
import '../nutrition/hydration.dart';
import '../nutrition/meal_category.dart';
import '../util/german_format.dart';
import 'widget_snapshot.dart';

/// Kopfzeile der Mahlzeiten-Anzeigen (Homescreen-Widget, Karte auf dem Sperrbildschirm): ein Satz, der zum Stand
/// des Tages passt – was eingetragen ist, was als Nächstes ansteht, wie viel übrig ist, wie die Serie steht.
/// Feste Regeln, keine KI. Kein Druck: nichts droht mit Verlust, und ohne Kalorienziel (z. B. gesperrte
/// Gewichtsziele) nennt der Satz keine Kalorien.
abstract final class MealHeadline {
  /// Kurze Namen, damit der Satz in eine Zeile passt.
  static String name(MealCategory category) => switch (category) {
    MealCategory.breakfast => tr('Frühstück'),
    MealCategory.lunch => tr('Mittagessen'),
    MealCategory.dinner => tr('Abendessen'),
    MealCategory.snack || MealCategory.other => tr('Snack'),
  };

  /// [meals]: Mahlzeiten des Tages in fester Reihenfolge (`MealSplit.order`). [kcalRemaining]: übrige Kalorien
  /// (negativ = darüber); `null` ohne Ziel. [streak]: Serie der Mahlzeiten. [hour]: Stunde des Tages (0–23), für den
  /// Satz vor dem ersten Eintrag.
  static String text({
    required List<WidgetMealPart> meals,
    required double? kcalRemaining,
    double? kcalTarget,
    required WidgetStreak? streak,
    required int hour,
  }) {
    final mains = meals
        .where((meal) => meal.category != MealCategory.snack && meal.category != MealCategory.other)
        .toList();
    final logged = meals.where((meal) => meal.kcal > 0).toList();
    final loggedMains = mains.where((meal) => meal.kcal > 0).toList();
    final days = streak?.days ?? 0;

    // Noch nichts eingetragen: nach Tageszeit, mit laufender Serie der nächste Tag.
    if (logged.isEmpty) {
      if (days >= 2) return tr('Tag {0} der Serie – los geht’s', [days + 1]);
      if (hour < 10) return tr('Guten Morgen – Frühstück eintragen?');
      if (hour < 15) return tr('Mittagessen eintragen?');
      if (hour < 21) return tr('Heute noch nichts eingetragen');
      return tr('Noch kurz den Tag eintragen?');
    }

    // Alle Hauptmahlzeiten eingetragen: Tagesbilanz.
    if (mains.isNotEmpty && loggedMains.length == mains.length) {
      if (kcalRemaining == null) {
        return days >= 3 ? tr('Alles eingetragen – Tag {0} der Serie', [days]) : tr('Alles eingetragen – stark!');
      }
      final tolerance = math.max((kcalTarget ?? 2000) * 0.07, 100);
      if (kcalRemaining.abs() <= tolerance) return tr('Tagesziel getroffen – stark!');
      if (kcalRemaining > 0) return tr('Alles eingetragen · noch {0} kcal frei', [GermanFormat.grouped(kcalRemaining)]);
      return tr('Alles eingetragen · {0} kcal über Ziel', [GermanFormat.grouped((-kcalRemaining))]);
    }

    // Dazwischen: die nächste offene Hauptmahlzeit nach der zuletzt eingetragenen, sonst die erste offene.
    final lastIndex = mains.lastIndexWhere((meal) => meal.kcal > 0);
    WidgetMealPart? open;
    for (final meal in mains.skip(lastIndex + 1)) {
      if (meal.kcal <= 0) {
        open = meal;
        break;
      }
    }
    open ??= mains.where((meal) => meal.kcal <= 0).firstOrNull;
    if (open == null) {
      // Nur ein Snack eingetragen (keine Hauptmahlzeiten in der Liste).
      return tr('Eingetragen – weiter so!');
    }
    final next = name(open.category);
    if (loggedMains.isEmpty) return tr('Snack notiert – {0} eintragen?', [next]);
    if (loggedMains.length == mains.length - 1) {
      if (kcalRemaining != null && kcalRemaining > 0) {
        return tr('Noch {0} kcal – {1} fehlt', [GermanFormat.grouped(kcalRemaining), next]);
      }
      return tr('Fast komplett – {0} fehlt noch', [next]);
    }
    if (streak != null && streak.isRunning) return tr('Tag {0} der Serie – {1} steht an', [streak.days, next]);
    return tr('Guter Start – {0} steht an', [next]);
  }

  /// Satz für einen Widget-Stand.
  static String forSnapshot(WidgetSnapshot snapshot, {required int hour}) {
    final nutrition = snapshot.nutrition;
    if (nutrition == null) return tr('Mahlzeiten');
    final meals =
        nutrition.meals ??
        [for (final category in MealSplit.order) WidgetMealPart(category: category, kcal: 0, target: null)];
    return text(
      meals: meals,
      kcalRemaining: nutrition.kcalRemaining,
      kcalTarget: nutrition.kcalTarget,
      streak: snapshot.mealStreak,
      hour: hour,
    );
  }
}
