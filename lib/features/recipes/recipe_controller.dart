import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../data/atomic_file.dart';
import '../../data/repositories/meal_repository.dart';
import '../../data/settings/coach_settings.dart';
import '../../data/settings/settings_store.dart';
import '../../services/ai/ai_client.dart';
import '../../ui/error_text.dart';
import '../ai/coach_facts.dart';

/// Rezeptideen für einen frei gewählten Zeitraum (1 bis 14 Tage): gleiche Tagesziele aus dem Durchschnitt einer
/// typischen Woche, Lücken der letzten zwei Wochen und häufige Lebensmittel als Eingabe; die KI schlägt Gerichte vor,
/// die Regeln prüfen und passen an. Tage ohne brauchbare Rezepte werden einmal nachgefordert (Port von
/// `RecipeViewModel`, Teil Wochen-Rezepte). Neu: erst das Wochenmenü in einer Anfrage, dann die Rezepte in Teilen
/// (Abwechslung, gemeinsamer Einkauf, Meal-Prep-Reste); einzelne Gerichte lassen sich tauschen.
final class RecipeController extends ChangeNotifier {
  RecipeController({required this._store, Future<Directory> Function()? folder, DateTime Function()? clock})
    : _folder = folder ?? getApplicationSupportDirectory,
      _clock = clock ?? DateTime.now {
    final today = CalendarDay.fromDate(_clock());
    checked = {...?_store.read(SettingsKeys.recipesChecked, _strings, null)};
    logged = {...?_store.read(SettingsKeys.recipesLogged, _strings, null)};
    start = CalendarDay.tryParse(_store.string(SettingsKeys.recipesPeriodStart) ?? '') ?? today;
    final stored = _store.intValue(SettingsKeys.recipesPeriodDays) ?? 0;
    length = stored > 0 ? stored.clamp(1, RecipePlanner.maxPeriodDays) : defaultLength;
  }

  static const defaultLength = 7;

  final SettingsStore _store;
  final Future<Directory> Function() _folder;
  final DateTime Function() _clock;

  late CalendarDay start;
  late int length;
  WeeklyRecipePlan? plan;
  List<RecipeDayTarget> targets = const [];
  List<String> gaps = const [];
  bool isWorking = false;
  String? errorMessage;

  /// Was gerade passiert (Angebote suchen, Menü planen, Rezepte ausarbeiten) – für die Fortschrittsanzeige.
  String? progress;

  /// Abgehakte Einträge der Einkaufsliste.
  Set<String> checked = {};

  /// Als Mahlzeit eingetragene Rezepte (IDs) des aktuellen Plans.
  Set<String> logged = {};

  static List<String>? _strings(Object? json) => json is List ? [for (final item in json) '$item'] : null;

  Future<File> _file() async => File(p.join((await _folder()).path, 'recipes.json'));

  /// Gespeicherten Plan laden (im JSON-Format der Swift-App).
  Future<void> load() async {
    try {
      final file = await _file();
      if (!file.existsSync()) return;
      plan = WeeklyRecipePlan.fromJson(jsonDecode(await file.readAsString()));
      notifyListeners();
    } on Object {
      // Kein oder unlesbarer Plan.
    }
  }

  /// Zeitraum wählen (ab heute, 1 bis 14 Tage); die Ziele werden mit dem nächsten `update` neu berechnet.
  void setPeriod({required CalendarDay start, required int days}) {
    final today = CalendarDay.fromDate(_clock());
    this.start = start < today ? today : start;
    length = days.clamp(1, RecipePlanner.maxPeriodDays);
    unawaited(_store.setString(SettingsKeys.recipesPeriodStart, this.start.iso));
    unawaited(_store.setInt(SettingsKeys.recipesPeriodDays, length));
    notifyListeners();
  }

  /// Tage des Zeitraums, für die es noch keine Rezepte gibt.
  List<RecipeDayTarget> get missing => RecipePlanner.missing(targets, plan: plan);

  /// Geplante Einheiten eines Tages: eigener Wochenplan (mit Ausnahmen) oder Saisonplan, dazu der Ausdauerplan.
  static ({List<TemplateItem> items, List<String> sessions}) planned(CalendarDay day, CoachSettings settings) {
    final List<TemplateItem> week;
    if (settings.profile.mode == ProfileMode.personal) {
      week = settings.schedule(day).templateItems(Weekday.of(day));
    } else {
      week = SeasonPlan.state(today: day, config: settings.season, week: WeeklyVolume()).todayFixed;
    }
    final items = NutritionPlanner.withEndurance(week, settings.endurancePlan?.slotsOn(day) ?? const []);
    return (items: items, sessions: [for (final item in items) item.text]);
  }

  /// Tagesziele und Lücken neu berechnen. Die Ziele sind an jedem Tag gleich: der Durchschnitt der nächsten sieben Tage
  /// aus Plan und Ernährungszielen – die Rezepte hängen nicht an einzelnen Trainingstagen.
  void update({
    required CoachSettings settings,
    required GarminProfile? garminProfile,
    required List<StoredMeal> meals,
  }) {
    final today = CalendarDay.fromDate(_clock());
    // Ein gespeicherter Beginn in der Vergangenheit rückt auf heute.
    if (start < today) start = today;
    final reference = [
      for (var offset = 0; offset < 7; offset++)
        () {
          final day = today.adding(offset);
          final planned = RecipeController.planned(day, settings);
          final values = NutritionPlanner.compute(
            activities: const [],
            // Wie im Tagebuch: Ohne Abo zählt Training nicht mit.
            planItems: settings.access().hasTrainingTargets ? planned.items : const [],
            settings: settings.nutrition,
            garminProfile: garminProfile,
            day: day,
            hasGarminData: false,
          );
          return RecipeDayTarget.fromTargets(day: day, sessions: planned.sessions, targets: values);
        }(),
    ];
    targets = RecipePlanner.uniformTargets(
      days: RecipePlanner.period(start: start, days: length),
      reference: reference,
    );
    gaps = nutritionGaps(meals: meals, settings: settings, garminProfile: garminProfile, today: today);
    notifyListeners();
  }

  /// Hinweise zu den Angeboten beginnen so (beim Neuerstellen überholt).
  static const offerNotePrefix = 'Angebote: ';

  /// Letzter Satz des Hinweises zu fehlenden Tagen; daran wird er beim nächsten Erstellen erkannt.
  static String get _retryHint => tr('„Fehlende Tage erstellen“ versucht es noch einmal.');

  /// Rezepte für den Zeitraum erstellen. [missingOnly]: nur Tage ohne Rezepte ergänzen, vorhandene bleiben.
  /// [offers]: Angebote der Woche (gesucht oder aus dem Prospekt, schon nach Ernährungsweise und Allergenen gefiltert).
  Future<void> generate({
    required AIClient ai,
    required CoachSettings settings,
    required List<String> favorites,
    bool missingOnly = false,
    List<StoreOffer> offers = const [],

    /// Statt [offers]: erst laden, wenn die Anfrage startet (automatische Angebotssuche mit Fortschrittsanzeige).
    Future<List<StoreOffer>> Function()? loadOffers,
  }) async {
    if (!ai.isConfigured) {
      errorMessage = tr('Für Rezeptideen muss der KI-Worker eingerichtet sein (Ich › Technik › KI-Worker).');
      notifyListeners();
      return;
    }
    final wanted = missingOnly ? missing : targets;
    if (isWorking || wanted.isEmpty) return;
    isWorking = true;
    _progress(loadOffers == null ? null : tr('Angebote werden geladen …'));
    if (loadOffers != null) {
      try {
        offers = await loadOffers();
      } on Object {
        // Ohne Angebote weiter; die Rezepte gehen vor.
      }
    }
    final now = _clock();
    final offerLines = GroceryOffers.recipeLines(offers);
    try {
      _progress(tr('Wochenmenü wird geplant …'));
      final menu = await _requestMenu(wanted, ai: ai, settings: settings, favorites: favorites, offers: offerLines);
      _progress(tr('Rezepte werden ausgearbeitet …'));
      final first = await _requestDays(
        wanted,
        ai: ai,
        settings: settings,
        favorites: favorites,
        offers: offerLines,
        menu: menu,
        now: now,
      );
      var result = first.plan;
      // Tage ohne brauchbare Rezepte (Antwort unvollständig oder alle Gerichte verworfen) genau einmal nachfordern.
      final open = RecipePlanner.missing(wanted, plan: result);
      if (open.isNotEmpty && result != null) {
        final second = (await _requestDays(
          open,
          ai: ai,
          settings: settings,
          favorites: favorites,
          offers: offerLines,
          menu: menu,
          now: now,
        )).plan;
        if (second != null) result = result.adding(second);
      }
      if (result == null) {
        errorMessage =
            first.failures.firstOrNull ?? tr('Die KI hat keine brauchbaren Rezepte geliefert. Bitte erneut versuchen.');
        return;
      }
      var merged = result;
      if (missingOnly && plan != null) merged = plan!.adding(merged);
      // Meal-Prep: Das Mittagessen nach einem gleichnamigen Abendessen ist dasselbe Rezept (Rest vom Vorabend).
      RecipeLeftovers.link(merged);
      // Hinweise zu fehlenden Tagen sind nach dem zweiten Anlauf überholt; unten steht der aktuelle Stand.
      final stillOpen = RecipePlanner.missing(targets, plan: merged);
      final matched = offers.isEmpty ? 0 : GroceryOffers.matchedIngredients(merged, offers);
      final stores = {for (final entry in offers) entry.store}.where((store) => store != 'Prospekt').join(', ');
      merged.notes = [
        for (final note in merged.notes)
          if (!note.endsWith('keine Rezepte erhalten.') &&
              !note.endsWith('versucht es noch einmal.') &&
              !note.endsWith(_retryHint) &&
              !note.startsWith(offerNotePrefix) &&
              !note.startsWith(tr(offerNotePrefix)) &&
              !RecipeChecks.isProteinNote(note))
            note,
        // Die Mengen passen nur die Energie an: Tage mit deutlich zu wenig Protein benennen.
        ...RecipeChecks.protein(merged, targets),
        if (stillOpen.isNotEmpty)
          tr('Für {0} gab es keine passenden Rezepte. {1}', [
            stillOpen.length == 1 ? tr('1 Tag') : tr('{0} Tage', [stillOpen.length]),
            _retryHint,
          ]),
        if (offers.isNotEmpty)
          tr('{0}{1}{2}.', [
            tr(offerNotePrefix),
            matched == 1 ? tr('1 Zutat im Angebot') : tr('{0} Zutaten im Angebot', [matched]),
            stores.isEmpty ? '' : tr(' bei {0}', [stores]),
          ]),
      ];
      await _storePlan(merged, keepChecked: missingOnly);
      errorMessage = null;
    } finally {
      isWorking = false;
      progress = null;
      notifyListeners();
    }
  }

  void _progress(String? text) {
    progress = text;
    notifyListeners();
  }

  /// Wochenmenü für alle angefragten Tage in einer Anfrage. Schlägt es fehl (alter Worker, KI liefert nichts
  /// Brauchbares), entstehen die Rezepte wie bisher ohne Menü – die Rezepte gehen vor.
  Future<WeeklyMenu?> _requestMenu(
    List<RecipeDayTarget> days, {
    required AIClient ai,
    required CoachSettings settings,
    required List<String> favorites,
    required List<String> offers,
  }) async {
    try {
      final input = WeeklyMenu.input(
        recipeInput: _input(days, settings: settings, favorites: favorites, offers: offers),
        // Gerichte des bisherigen Plans: beim Neuerstellen diesmal andere, beim Ergänzen keine doppelten.
        avoid: WeeklyMenu.titles(plan),
      );
      final response = await ai.run(WeeklyMenu.task, input: input);
      return WeeklyMenu.parse(response.output, targets: days);
    } on Object {
      return null;
    }
  }

  Map<String, Object?> _input(
    List<RecipeDayTarget> days, {
    required CoachSettings settings,
    required List<String> favorites,
    required List<String> offers,
    WeeklyMenu? menu,
  }) => RecipePlanner.input(
    days: days,
    preferences: settings.recipes,
    diet: settings.nutrition.diet,
    goal: L10n.inGerman(() => settings.coachingProfile.goal.label),
    gaps: gaps,
    favorites: favorites,
    offers: offers,
    pantry: settings.pantry,
    menu: menu?.lines([for (final day in days) day.day]) ?? const [],
    weekIngredients: menu?.ingredients ?? const [],
  );

  /// Nebeneinander in Teilen: Eine Antwort über viele Tage überschreitet das Antwortlimit der KI.
  Future<({WeeklyRecipePlan? plan, List<String> failures})> _requestDays(
    List<RecipeDayTarget> days, {
    required AIClient ai,
    required CoachSettings settings,
    required List<String> favorites,
    required List<String> offers,
    required WeeklyMenu? menu,
    required DateTime now,
  }) async {
    final results = await Future.wait([
      for (final batch in RecipeBatches.batches(days))
        _requestBatch(batch, ai: ai, settings: settings, favorites: favorites, offers: offers, menu: menu, now: now),
    ]);
    final parts = [for (final result in results) ?result.plan];
    final failures = [for (final result in results) ?result.failure];
    return (plan: RecipeBatches.merged(parts, created: now), failures: failures);
  }

  /// Ein Teil der Woche. Bei einem vorübergehenden Ausfall genau ein zweiter Versuch, damit keine Kosten auflaufen.
  Future<({WeeklyRecipePlan? plan, String? failure})> _requestBatch(
    List<RecipeDayTarget> days, {
    required AIClient ai,
    required CoachSettings settings,
    required List<String> favorites,
    required List<String> offers,
    required WeeklyMenu? menu,
    required DateTime now,
  }) async {
    final nutrition = settings.nutrition;
    final input = _input(days, settings: settings, favorites: favorites, offers: offers, menu: menu);
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final response = await ai.run('weekly_recipes', input: input);
        final plan = RecipePlanner.plan(
          response.output,
          targets: days,
          diet: nutrition.diet,
          allergens: settings.recipes.allergens,
          source: tr('KI · {0}', [response.model]),
          created: now,
        );
        if (plan == null) {
          return (plan: null, failure: tr('Die KI hat keine brauchbaren Rezepte geliefert. Bitte erneut versuchen.'));
        }
        return (plan: plan, failure: null);
      } on AIHttpError catch (error) {
        if (attempt == 0 && AIErrorText.isTemporary(error.status)) {
          await Future<void>.delayed(const Duration(seconds: 2));
          continue;
        }
        return (plan: null, failure: error.message);
      } on Object catch (error) {
        return (
          plan: null,
          failure: userErrorText(error, tr('Das hat nicht geklappt. Bitte versuche es noch einmal.')),
        );
      }
    }
    return (plan: null, failure: AIErrorText.message(status: 502, code: null, detail: ''));
  }

  /// Drei andere Gerichte für [recipe] (gleiche Mahlzeit und Energie, nichts, was schon im Plan steht). Fehler kommen
  /// als verständlicher Text zurück.
  Future<({List<Recipe> recipes, String? error})> swapSuggestions(
    Recipe recipe, {
    required AIClient ai,
    required CoachSettings settings,
    required List<String> favorites,
    List<StoreOffer> offers = const [],
  }) async {
    final plan = this.plan;
    if (plan == null) return (recipes: const <Recipe>[], error: tr('Kein Plan vorhanden.'));
    if (!ai.isConfigured) {
      return (
        recipes: const <Recipe>[],
        error: tr('Dafür muss der KI-Worker eingerichtet sein (Ich › Technik › KI-Worker).'),
      );
    }
    try {
      final input = RecipeSwap.input(
        recipe: recipe,
        plan: plan,
        diet: settings.nutrition.diet,
        preferences: settings.recipes,
        pantry: settings.pantry,
        favorites: favorites,
        offers: GroceryOffers.recipeLines(offers),
      );
      final response = await ai.run(RecipeSwap.task, input: input);
      final result = RecipeSwap.suggestions(
        response.output,
        replacing: recipe,
        plan: plan,
        diet: settings.nutrition.diet,
        allergens: settings.recipes.allergens,
      );
      if (result.recipes.isEmpty) {
        return (recipes: const <Recipe>[], error: tr('Keine passenden anderen Gerichte erhalten – bitte noch einmal.'));
      }
      return (recipes: result.recipes, error: null);
    } on AIHttpError catch (error) {
      return (recipes: const <Recipe>[], error: error.message);
    } on Object catch (error) {
      return (
        recipes: const <Recipe>[],
        error: userErrorText(error, tr('Das hat nicht geklappt. Bitte versuche es noch einmal.')),
      );
    }
  }

  /// Gericht im Plan ersetzen (samt Meal-Prep-Rest am Folgetag) und speichern; Einkaufsliste und Haken bleiben.
  Future<bool> replace(String recipeId, Recipe recipe) async {
    final plan = this.plan;
    if (plan == null || !RecipeSwap.replace(plan, recipeId: recipeId, recipe: recipe)) return false;
    if (targets.isNotEmpty) plan.notes = RecipeChecks.refreshed(plan, targets);
    await _storePlan(plan, keepChecked: true);
    notifyListeners();
    return true;
  }

  /// Rezept als eingetragen merken (Haken in der Tagesliste).
  void markLogged(String recipeId) {
    if (!logged.add(recipeId)) return;
    unawaited(_store.setJson(SettingsKeys.recipesLogged, logged.toList()));
    notifyListeners();
  }

  void toggle(ShoppingItem item) {
    checked.contains(item.id) ? checked.remove(item.id) : checked.add(item.id);
    unawaited(_store.setJson(SettingsKeys.recipesChecked, checked.toList()));
    notifyListeners();
  }

  Future<void> _storePlan(WeeklyRecipePlan value, {bool keepChecked = false}) async {
    plan = value;
    if (!keepChecked) {
      checked = {};
      logged = {};
      await _store.setJson(SettingsKeys.recipesChecked, const <String>[]);
      await _store.setJson(SettingsKeys.recipesLogged, const <String>[]);
    }
    try {
      final file = await _file();
      await file.replaceString(jsonEncode(value.toJson()));
    } on Object {
      // Der Plan bleibt im Speicher.
    }
  }
}
