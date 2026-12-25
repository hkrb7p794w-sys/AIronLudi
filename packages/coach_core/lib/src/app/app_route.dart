import '../l10n/l10n.dart';
import '../nutrition/meal_category.dart';
import 'app_terms.dart';

/// Reiter der App. Gym liegt im Reiter Training, die KI-Empfehlungen sind von „Heute“ aus erreichbar
/// (Entscheidung vom 10.11.2026: Platz für den Reiter „Aktivitäten“).
/// Reiter der App (seit Stufe 4 des Roasts: Heute · Plan · Verlauf · Ernährung · Ich).
enum AppTab { today, plan, history, nutrition, me }

/// Ziele, die von außen angesprungen werden: Schnellaktionen am App-Icon, Kurzbefehle/Siri und Widgets. Eine Route
/// wählt den Reiter und optional eine Aktion darin; als Link `coach://open/<route>`.
enum AppRoute {
  today('Heute', null),

  /// Gesundheitsbereich (Morning Report, Widgets, Body Battery) im Reiter Training.
  health('Health öffnen', 'Morgenbericht, Body Battery, Schlaf'),
  nutrition('Ernährung', null),

  /// Erfassen-Bildschirm der Ernährung öffnen.
  logMeal('Mahlzeit erfassen', 'Foto, Text, Barcode oder Suche'),

  /// Erfassen gleich mit der Kamera (Auswertung per KI) bzw. mit dem Barcode-Scanner (Knöpfe am Sperrbildschirm).
  photoMeal('Mahlzeit fotografieren', 'Kamera, die KI schätzt Nährwerte'),
  scanFood('Barcode scannen', 'Produkt gleich eintragen'),
  gym('Gym', null),

  /// Laufende Einheit öffnen, sonst die nächste geplante starten (zählt erst mit dem ersten Satz).
  startWorkout('Training starten', 'Nächste Einheit oder laufende fortsetzen'),

  /// AIronQuads (Smart-Trainer).
  indoor('AIronQuads', 'Fahrt auf dem Smart-Trainer'),

  /// Laufen, Gehen oder Radfahren mit dem Telefon aufzeichnen; eine laufende Aufzeichnung geht wieder auf.
  record('Aufzeichnen', 'Lauf oder Radfahrt mit GPS'),
  ai('KI', null),

  /// KI-Analyse über alle Themen anstoßen (nur wenn die KI eingerichtet und erlaubt ist).
  aiAnalysis('KI-Analyse starten', 'Alle Themen auswerten'),

  /// Reiter Plan (Belastung heute, Wochenplan, Saison) – Ziel der Trainings-Kacheln in den Widgets.
  plan('Trainingsplan', null),

  /// „Deine Woche“ (persönlich) bzw. Saisonplan – Ziel der Wochen-Kachel.
  week('Woche', 'Einheiten dieser Woche'),

  /// Schlaf-Coach – Ziel der Schlaf-Kachel.
  sleep('Schlaf', null),

  /// Body Battery im Tagesverlauf – Ziel der Body-Battery-Kachel.
  bodyBattery('Body Battery', null);

  const AppRoute(this._title, this._subtitle);

  final String _title;
  final String? _subtitle;

  String get title => AppTerms.text(tr(_title));
  String? get subtitle => switch (_subtitle) {
    final text? => AppTerms.text(tr(text)),
    null => null,
  };

  static const scheme = 'coach';
  static const host = 'open';

  /// Route aus einem Link `coach://open/<route>`, sonst `null`.
  static AppRoute? fromUri(Uri uri) {
    if (uri.scheme != scheme || uri.host != host) return null;
    final name = uri.pathSegments.where((segment) => segment.isNotEmpty).firstOrNull ?? '';
    return values.where((route) => route.name == name).firstOrNull;
  }

  Uri get uri => Uri.parse('$scheme://$host/$name');

  /// „Mahlzeit erfassen“ für eine bestimmte Mahlzeit (Mahlzeiten-Widget): `coach://open/logMeal?mahlzeit=…`.
  static Uri logMealUri(MealCategory category) => Uri.parse('${logMeal.uri}?mahlzeit=${category.rawValue}');

  /// Mahlzeit aus einem Link (`?mahlzeit=mittagessen`), sonst `null`.
  static MealCategory? mealCategoryFrom(Uri uri) => MealCategory.fromRaw(uri.queryParameters['mahlzeit']);

  /// Reiter der Route. Gym-Ziele öffnen den Gym-Bereich im Reiter Plan, Gesundheit den Reiter Verlauf, KI-Ziele die
  /// Empfehlungen über „Heute“.
  AppTab get tab => switch (this) {
    today || ai || aiAnalysis => AppTab.today,
    gym || startWorkout || indoor || record || plan || week => AppTab.plan,
    health || sleep || bodyBattery => AppTab.history,
    nutrition || logMeal || photoMeal || scanFood => AppTab.nutrition,
  };

  /// Aktion im Reiter, die die Zielansicht einmal ausführt (danach gilt die Route als erledigt).
  bool get hasAction => switch (this) {
    health || logMeal || photoMeal || scanFood || gym || startWorkout || indoor || record => true,
    ai || aiAnalysis || week || sleep || bodyBattery => true,
    today || nutrition || plan => false,
  };

  /// Bereich, den der Reiter zuerst öffnen muss, bevor die Zielansicht die Aktion übernimmt.
  AppRoute? get opensArea => switch (this) {
    gym || startWorkout => gym,
    ai || aiAnalysis => ai,
    _ => null,
  };
}

/// Schnellaktionen beim langen Drücken auf das App-Icon. iOS zeigt höchstens vier eigene Einträge; angeboten wird
/// nur, was für die Person auch funktioniert (kein „Training starten“ ohne Krafttraining, keine KI ohne Worker).
abstract final class QuickActions {
  static const limit = 4;

  static List<AppRoute> routes({required bool trainsStrength, required bool aiAvailable}) {
    final routes = <AppRoute>[
      if (trainsStrength) AppRoute.startWorkout,
      AppRoute.logMeal,
      AppRoute.health,
      if (aiAvailable) AppRoute.aiAnalysis,
    ];
    return routes.take(limit).toList();
  }
}
