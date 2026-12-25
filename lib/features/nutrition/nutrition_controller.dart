import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';

import '../../data/repositories/meal_repository.dart';
import '../../data/settings/coach_settings.dart';
import '../../services/ai/ai_client.dart';
import '../../services/nutrition/open_food_facts_client.dart';
import '../../services/nutrition/pending_analysis.dart';
import '../../services/nutrition/pending_meal_service.dart';
import 'day_targets.dart';
import 'meal_draft.dart';

export 'day_targets.dart';
export 'meal_draft.dart';

part 'nutrition_meal_actions.dart';

/// Tagesziele, Summen und die Wege, eine Mahlzeit zu erfassen (Foto, Text, Barcode, manuell). Port von
/// `NutritionViewModel`.
final class NutritionController extends ChangeNotifier {
  NutritionController({
    required this._meals,
    required this._settings,
    required this._ai,
    OpenFoodFactsClient? openFoodFacts,
    PendingAnalysisStore? pendingStore,
    DateTime Function()? clock,
  }) : _openFoodFacts = openFoodFacts ?? OpenFoodFactsClient(),
       _clock = clock ?? DateTime.now {
    today = CalendarDay.fromDate(_clock());
    if (pendingStore != null) {
      _pendingMeals = PendingMealService(
        store: pendingStore,
        ai: _ai,
        meals: _meals,
        settings: _settings,
        clock: _clock,
      );
    }
    pending = pendingStore?.load() ?? [];
  }

  final MealRepository _meals;
  final CoachSettings _settings;
  final AIClient _ai;
  final OpenFoodFactsClient _openFoodFacts;
  final DateTime Function() _clock;

  /// Warteschlange der Fotos und Beschreibungen, die noch ausgewertet werden müssen.
  PendingMealService? _pendingMeals;

  /// Heute laut letzter Aktualisierung.
  late CalendarDay today;

  /// Im Wochenstreifen gewählter Tag; `null` = heute.
  CalendarDay? selectedDay;
  CalendarDay get day => selectedDay ?? today;

  /// Zuletzt per Schnell-Leiste eingetragen – für „Rückgängig“.
  ///
  /// [replaced]: Platzhalter des Fuel Planners, die diese Mahlzeit ersetzt hat (kommen bei „Rückgängig“ zurück).
  /// [also]: gleichzeitig eingetragene Mahlzeiten (ganzer Tag kopiert).
  ({StoredMeal record, String label, List<StoredMeal> replaced, List<StoredMeal> also})? lastLogged;

  /// Mahlzeit vor der letzten Änderung (gelöscht, verschoben, andere Menge) – für „Rückgängig“.
  ({StoredMeal previous, String label})? lastChange;

  /// Zuletzt eingetragenes eigenes Rezept mit dem Vorrat davor (für „Rückgängig“).
  List<({String mealID, String recipeID, double? remaining})> _lastRecipes = const [];
  NutritionTargets? targets;
  NutrientValues totals = NutrientValues();

  /// Ist-Werte des Tages mit Lücken je Nährstoff (`FoodAggregation`); [totals] ist deren Summe.
  FoodIntake intake = FoodIntake.empty;
  bool isWorking = false;
  List<String> reviewPoints = [];
  String? reviewModel;
  List<String> reviewSources = [];
  String? errorMessage;
  MealDraft? draft;

  /// Zeitpunkt des letzten Speicherns im Entwurf (z. B. Rezept „eingetragen“).
  DateTime? lastSaved;

  /// Vorgewählte Mahlzeit (z. B. „+“ bei „Mittagessen“ im Widget); gilt für den nächsten Entwurf.
  MealCategory? preferredCategory;

  /// Barcode ohne Treffer bei Open Food Facts – selbst anlegen oder Etikett fotografieren.
  String? missingBarcode;

  /// Fotos und Beschreibungen, die noch ausgewertet werden müssen (ohne Netz, KI überlastet, Zeitüberschreitung).
  List<PendingAnalysis> pending = [];

  /// Gerade laufende Auswertung (erscheint nicht in der Warteschlange).
  String? analyzingID;

  /// Angetippte Auswertung ist fehlgeschlagen: Foto und Beschreibung sind gesichert; der Bildschirm fragt, wie es
  /// weitergeht (erneut versuchen, später automatisch eintragen, verwerfen). [temporary]: Netz oder KI überlastet –
  /// ein späterer Versuch lohnt.
  ({PendingAnalysis item, String message, bool temporary})? failedAnalysis;

  /// Wartende Auswertungen ohne die gerade laufende.
  List<PendingAnalysis> get waiting => [
    for (final item in pending)
      if (item.id != analyzingID) item,
  ];

  /// Solange „Erfassen“ offen ist: Ergebnisse der KI gehen dorthin in den Korb statt als eigener Entwurf in den Editor.
  ValueChanged<MealDraft>? collect;

  List<Recipe> nowSuggestions = [];
  List<String> nowNotes = [];

  void _changed() => notifyListeners();

  /// Entwurf öffnen (z. B. aus den Schnellzugriffen beim Erfassen).
  void present(MealDraft value) {
    draft = value;
    _changed();
  }

  /// Vorgewählte Mahlzeit vor der Einschätzung der KI, sonst deren Vorschlag, sonst Uhrzeit.
  MealCategory currentCategoryOr(MealCategory? guess) {
    if (preferredCategory case final preferred?) {
      preferredCategory = null;
      return preferred;
    }
    return guess ?? category(_clock());
  }

  /// Mahlzeit für einen neuen Entwurf: vorgewählt, sonst nach Uhrzeit.
  MealCategory currentCategory(DateTime date) {
    if (preferredCategory case final preferred?) {
      preferredCategory = null;
      return preferred;
    }
    return category(date);
  }

  static MealCategory category(DateTime date) => MealCategory.guess(hour: date.hour, minute: date.minute);

  void update({
    required List<StoredMeal> meals,
    required List<GarminActivity> activities,
    required GarminProfile? profile,
    required bool hasGarminData,
    RecoveryLevel? recovery,
    DateTime? now,
  }) {
    today = CalendarDay.fromDate(now ?? _clock());
    if (selectedDay == today) selectedDay = null;
    final day = this.day;
    targets = DayTargets.forDay(
      day,
      activities: activities,
      settings: _settings,
      profile: profile,
      hasGarminData: hasGarminData,
      recovery: day == today ? recovery : null,
      today: today,
    );
    intake = FoodAggregation.of([
      for (final meal in meals)
        if (meal.day == day) ...meal.items,
    ]);
    totals = intake.totals;
    _changed();
  }

  // Was jetzt?

  /// Drei Gerichte zu dem, was heute noch übrig ist; Ernährungsweise und Allergene prüft die App.
  Future<void> suggestNow(List<StoredFood> foods, {DateTime? now}) async {
    final targets = this.targets;
    if (targets == null) return;
    if (!_ai.isConfigured) {
      errorMessage = AIClientError.notConfigured.message;
      _changed();
      return;
    }
    final remaining = NutrientValues();
    for (final nutrient in const [Nutrient.kcal, Nutrient.protein, Nutrient.carbs, Nutrient.fat]) {
      final left = (targets.values[nutrient] ?? 0) - (totals[nutrient] ?? 0);
      remaining[nutrient] = left > 0 ? left : 0;
    }
    final kcal = MealNow.targetKilocalories(remaining[Nutrient.kcal] ?? 0);
    if (kcal == null) {
      nowSuggestions = [];
      nowNotes = [tr('Heute ist kaum noch etwas übrig – höchstens ein kleiner, proteinreicher Snack.')];
      _changed();
      return;
    }
    await _work(() async {
      final input = MealNow.input(
        remaining: remaining,
        category: currentCategory(now ?? _clock()),
        diet: _settings.nutrition.diet,
        preferences: _settings.recipes,
        pantry: _settings.pantry,
        favorites: [for (final food in foods.take(15)) food.name],
      );
      final response = await _ai.run('meal_now', input: input);
      final result = MealNow.suggestions(
        response.output,
        targetKilocalories: kcal,
        diet: _settings.nutrition.diet,
        allergens: _settings.recipes.allergens,
      );
      nowSuggestions = result.recipes;
      nowNotes = result.notes;
      if (result.recipes.isEmpty) errorMessage = tr('Keine passenden Vorschläge erhalten – bitte noch einmal.');
    });
  }

  /// Vorschlag übernehmen: Entwurf zum Prüfen (Portion, Zutaten, Zeitpunkt).
  void draftFromRecipe(
    Recipe recipe, {
    String hint = 'Vorschlag „Was jetzt?“ (Nährwerte KI-geschätzt)',
    DateTime? now,
  }) {
    draft = MealDraft(
      title: recipe.title,
      category: currentCategory(now ?? _clock()),
      hint: hint,
      items: recipe.ingredients,
    );
    _changed();
  }

  // Warteschlange

  void _reloadPending() => pending = _pendingMeals?.store.load() ?? pending;

  /// Beim Öffnen und bei Rückkehr in die App: fällige automatische Einträge direkt eintragen (mit „Rückgängig“), dann
  /// die nächste fällige ohne „automatisch“ auswerten und im Editor zeigen. Fehlschläge hier fragen nicht nach – sie
  /// bleiben mit Meldung in der Warteschlange.
  Future<void> retryPending(List<StoredFood> foods) async {
    final service = _pendingMeals;
    if (service == null || isWorking || draft != null || !_ai.isConfigured) return;
    _reloadPending();
    if (pending.isEmpty) {
      _changed();
      return;
    }
    isWorking = true;
    _changed();
    try {
      final logged = await service.processDue();
      if (logged.isNotEmpty) {
        final last = logged.last;
        lastLogged = (
          record: last,
          label: tr('{0} automatisch nachgetragen', [last.title]),
          replaced: const <StoredMeal>[],
          also: const [],
        );
      }
    } finally {
      isWorking = false;
      _reloadPending();
      _changed();
    }
    final now = _clock();
    final next = pending.where((item) => !item.autoLog && item.isDue(now)).firstOrNull;
    if (next != null && draft == null) await _analyzePending(next, foods, reportFailure: false);
  }

  /// „Jetzt auswerten“ bzw. „Erneut versuchen“: sofort, mit Editor; schlägt es fehl, fragt der Bildschirm erneut.
  Future<bool> retryItem(PendingAnalysis item, List<StoredFood> foods) {
    failedAnalysis = null;
    return _analyzePending(item, foods, reportFailure: true);
  }

  /// „Später automatisch eintragen“: Ergebnis ohne Rückfrage ins Tagebuch, auch im Hintergrund.
  Future<void> autoLogLater(PendingAnalysis item) async {
    failedAnalysis = null;
    final store = _pendingMeals?.store;
    if (store == null) return;
    final current = store.reload(item) ?? item;
    store.put(current.copyWith(autoLog: true));
    _reloadPending();
    _changed();
  }

  /// Fehlgeschlagene Auswertung bleibt in der Warteschlange (Dialog ohne Wahl geschlossen).
  void keepFailed() {
    failedAnalysis = null;
    _changed();
  }

  Future<void> removePending(PendingAnalysis item) async {
    if (failedAnalysis?.item.id == item.id) failedAnalysis = null;
    _pendingMeals?.store.remove(item);
    pending = pending.where((other) => other.id != item.id).toList();
    _changed();
  }

  /// Gespeichertes Foto einer wartenden Auswertung (Vorschau).
  Uint8List? pendingPhoto(PendingAnalysis item) => _pendingMeals?.store.photo(item);

  Future<bool> _analyzePending(PendingAnalysis item, List<StoredFood> foods, {required bool reportFailure}) async {
    final service = _pendingMeals;
    if (service == null) return false;
    if (!_ai.isConfigured) {
      errorMessage = AIClientError.notConfigured.message;
      _changed();
      return false;
    }
    if (isWorking) return false;
    var succeeded = false;
    isWorking = true;
    analyzingID = item.id;
    errorMessage = null;
    _changed();
    try {
      await service.analyze(
        item,
        foods: foods,
        then: (current, analysis) {
          final result = _draftFrom(
            analysis,
            text: current.text,
            foods: foods,
            photo: service.store.photo(current),
            pending: current,
          );
          reportFailure ? _deliver(result) : draft = result;
          succeeded = true;
        },
      );
    } on Object catch (error) {
      if (reportFailure) {
        final current = service.store.reload(item) ?? item;
        failedAnalysis = (
          item: current,
          message: MealAnalyzer.message(error),
          temporary: MealAnalyzer.isTemporary(error),
        );
      }
    } finally {
      isWorking = false;
      analyzingID = null;
      _reloadPending();
      _changed();
    }
    return succeeded;
  }

  // Erfassen

  void newManualDraft({DateTime? now}) {
    draft = MealDraft(
      title: '',
      category: currentCategory(now ?? _clock()),
      hint: '',
      items: [MealItem(name: '', grams: 100, source: MealItemSource.manual, per100g: NutrientValues())],
    );
    _changed();
  }

  /// Unbekannter Barcode: leere Position mit Barcode – beim Speichern merkt sich die App das Produkt.
  void draftForMissingBarcode(String barcode, {DateTime? now}) {
    missingBarcode = null;
    final item = MealItem(name: '', grams: 100, source: MealItemSource.manual, per100g: NutrientValues())
      ..barcode = barcode;
    draft = MealDraft(
      title: '',
      category: currentCategory(now ?? _clock()),
      hint: tr('Werte vom Etikett je 100 g'),
      items: [item],
    );
    _changed();
  }

  /// Nährwerttabelle fotografiert: die KI liest Name, Werte je 100 g und Portion; gespeichert unter dem Barcode.
  /// [photo] ist bereits verkleinert (ohne EXIF/GPS).
  Future<void> readLabel(Uint8List photo, {String? barcode, DateTime? now}) async {
    if (!_ai.isConfigured) {
      errorMessage = AIClientError.notConfigured.message;
      _changed();
      return;
    }
    await _work(() async {
      final response = await _ai.run(
        'nutrition_label',
        images: [AIImage(mimeType: 'image/jpeg', data: photo)],
      );
      final item = NutritionLabel.item(response.output);
      if (item == null) throw AIClientError.http(200, tr('Auf dem Foto war keine Nährwerttabelle lesbar.'));
      item.barcode = barcode;
      draft = MealDraft(
        title: item.name,
        category: currentCategory(now ?? _clock()),
        hint: tr('Vom Etikett gelesen – bitte kurz prüfen.'),
        items: [item],
      );
    });
  }

  /// Zeitpunkt für einen Eintrag am gewählten Tag: heute jetzt, sonst derselbe Tag zur aktuellen Uhrzeit.
  DateTime timestamp({DateTime? now}) {
    final at = now ?? _clock();
    today = CalendarDay.fromDate(at);
    if (day == today) return at;
    return DateTime(day.year, day.month, day.day, at.hour, at.minute);
  }

  /// Ein Tipp: Mahlzeit sofort eintragen (Schnell-Leiste, „wie gestern“, Suche, Wasser) – mit „Rückgängig“.
  Future<void> log({
    required String title,
    required MealCategory category,
    required List<MealItem> items,
    String? label,
    DateTime? now,
  }) async {
    final fresh = [for (final item in items) item.copy()..id = newUuid()];
    if (fresh.isEmpty) return;
    // Die App kann über Mitternacht offen geblieben sein.
    final at = now ?? _clock();
    today = CalendarDay.fromDate(at);
    final record = StoredMeal(
      day: day,
      createdAt: timestamp(now: at),
      category: category,
      title: title,
      items: fresh,
    );
    await _meals.save(record);
    await _meals.rememberFoods(fresh, at: at);
    final replaced = await _meals.replaceFuelPlaceholders(record);
    lastChange = null;
    lastLogged = (
      record: record,
      label: _replacedLabel(label ?? tr('{0} eingetragen', [title]), replaced),
      replaced: replaced,
      also: const [],
    );
    _changed();
  }

  static String _replacedLabel(String label, List<StoredMeal> replaced) =>
      replaced.isEmpty ? label : tr('{0} · Plan-Platzhalter ersetzt', [label]);

  /// Portion (oder Gramm) eines eigenen Rezepts vom Topf eintragen und den Vorrat verringern.
  Future<void> logOwnRecipe(OwnRecipe recipe, {double? grams, DateTime? now}) async {
    final item = recipe.item(grams: grams);
    await log(title: recipe.name, category: currentCategory(now ?? _clock()), items: [item], now: now);
    consumeRecipe(recipe, item.grams);
  }

  /// Vorrat eines Rezepts um die gerade eingetragene Menge verringern („Rückgängig“ stellt ihn wieder her).
  void consumeRecipe(OwnRecipe recipe, double grams) {
    final stored = _settings.ownRecipes.where((other) => other.id == recipe.id).firstOrNull;
    if (stored == null) return;
    if (lastLogged case final last?) {
      _lastRecipes = [
        if (_lastRecipes.firstOrNull?.mealID == last.record.id) ..._lastRecipes,
        (mealID: last.record.id, recipeID: recipe.id, remaining: stored.remainingPortions),
      ];
    }
    _takeFromStock(recipe, grams);
  }

  void _takeFromStock(OwnRecipe recipe, double grams) => _settings.ownRecipes = [
    for (final other in _settings.ownRecipes)
      if (other.id == recipe.id) (other..consume(grams)) else other,
  ];

  void edit(StoredMeal record) {
    draft = MealDraft(
      record: record,
      title: record.title,
      category: record.category,
      hint: record.hint,
      items: [for (final item in record.items) item.copy()],
      date: record.createdAt,
    );
    _changed();
  }

  /// KI-Analyse von Foto und/oder Text. Foto und Beschreibung werden vorher gesichert und erst nach erfolgreicher
  /// Auswertung gelöscht; schlägt sie fehl, steht [failedAnalysis] bereit (erneut versuchen, später automatisch
  /// eintragen, verwerfen) – nichts muss neu aufgenommen werden. [photo] ist bereits verkleinert (ohne EXIF/GPS).
  Future<bool> analyze(String text, {Uint8List? photo, required List<StoredFood> foods}) async {
    if (!_ai.isConfigured) {
      errorMessage = AIClientError.notConfigured.message;
      _changed();
      return false;
    }
    final store = _pendingMeals?.store;
    if (store == null) return _analyzeDirectly(text, photo: photo, foods: foods);
    final preferred = preferredCategory;
    preferredCategory = null;
    final at = _clock();
    final item = store.create(
      text: text,
      photo: photo,
      created: at,
      mealTime: timestamp(now: at),
      category: preferred,
    );
    pending = [...pending, item];
    return _analyzePending(item, foods, reportFailure: true);
  }

  /// Ohne Ablage (Tests, Vorschau): direkt auswerten, Fehler als Meldung.
  Future<bool> _analyzeDirectly(String text, {Uint8List? photo, required List<StoredFood> foods}) async {
    var succeeded = false;
    await _work(() async {
      final analysis = await MealAnalyzer.request(_ai, _settings, text: text, photo: photo, foods: foods);
      _deliver(_draftFrom(analysis, text: text, foods: foods, photo: photo));
      succeeded = true;
    });
    return succeeded;
  }

  void _deliver(MealDraft result) {
    if (collect case final collect?) {
      collect(result);
    } else {
      draft = result;
    }
  }

  MealDraft _draftFrom(
    MealAnalysis analysis, {
    required String text,
    required List<StoredFood> foods,
    Uint8List? photo,
    PendingAnalysis? pending,
  }) {
    final at = pending?.eatenAt;
    return MealDraft(
      title: analysis.title.isEmpty ? text : analysis.title,
      category: pending == null
          ? currentCategoryOr(analysis.category)
          : (pending.category ?? analysis.category ?? category(at!)),
      hint: analysis.hint,
      items: [for (final item in analysis.items) preferKnownFood(item, foods)],
      date: at,
      photo: photo,
      possiblyMissing: analysis.possiblyMissing,
    );
  }

  /// Ergänzt einen Entwurf per KI („noch 150 g Hähnchenbrust und 1 EL Olivenöl“). Liefert nur die neuen Positionen; die
  /// bestehenden schickt die App als Bestand mit, damit die KI sie nicht wiederholt – überschrieben wird nie etwas.
  Future<({List<MealItem> items, String hint})?> amend(
    List<MealItem> items,
    String text, {
    Uint8List? photo,
    required List<StoredFood> foods,
  }) async {
    final request = text.trim();
    if (request.isEmpty) return null;
    final input = {
      'text': request,
      'diet': _settings.nutrition.diet.rawValue,
      'bestand': [
        for (final item in items) {'name': item.name, 'menge_g': item.grams},
      ],
    };
    try {
      final response = await _ai.run(
        'meal_amend',
        input: input,
        images: photo == null ? const [] : [AIImage(mimeType: 'image/jpeg', data: photo)],
      );
      final amendment = MealAnalysis.amendment(response.output);
      errorMessage = null;
      return (items: [for (final item in amendment.items) preferKnownFood(item, foods)], hint: amendment.hint);
    } on Object catch (error) {
      // Ohne Meldung an den Screen: Der würde den Text anzeigen und leeren, bevor der Editor ihn liest.
      errorMessage = error is AIClientError ? error.message : '$error';
      return null;
    }
  }

  /// Reste-Foto nach dem Essen (Wunsch vom 21.12.2026): Die KI schätzt die übrigen Gramm je Position, die App zieht sie
  /// ab. Liefert die angepassten Positionen samt Zusammenfassung; `null` bei einem Fehler ([errorMessage]).
  Future<({List<MealItem> items, String summary, String hint})?> leftovers(
    List<MealItem> items,
    Uint8List photo,
  ) async {
    if (items.isEmpty) return null;
    try {
      final response = await _ai.run(
        'meal_leftovers',
        input: MealLeftovers.input(items),
        images: [AIImage(mimeType: 'image/jpeg', data: photo)],
      );
      final parsed = MealLeftovers.parse(response.output, count: items.length);
      errorMessage = null;
      return (
        items: MealLeftovers.apply(items, parsed.rests),
        summary: MealLeftovers.summary(items, parsed.rests),
        hint: parsed.hint,
      );
    } on Object catch (error) {
      // Ohne Meldung an den Screen: Der würde den Text anzeigen und leeren, bevor der Editor ihn liest.
      errorMessage = error is AIClientError ? error.message : '$error';
      return null;
    }
  }

  Future<void> lookup(String barcode, List<StoredFood> foods) async {
    await _work(() async {
      final key = 'barcode:$barcode';
      MealItem? item = foods.where((food) => food.key == key).firstOrNull?.item;
      if (item == null) {
        try {
          final product = await _openFoodFacts.product(barcode);
          item = product.item();
          await _meals.storeFood(item);
        } on FoodLookupError catch (error) {
          if (error == FoodLookupError.notFound) {
            missingBarcode = barcode;
            return;
          }
          rethrow;
        }
      }
      final fresh = item.copy()..id = newUuid();
      final existing = draft;
      if (existing != null) {
        existing.items = [...existing.items, fresh];
      } else {
        draft = MealDraft(title: fresh.name, category: currentCategory(_clock()), hint: '', items: [fresh]);
      }
    });
  }

  /// Speichert den Entwurf und merkt sich die Lebensmittel für Vorschläge und KI-Hinweise.
  Future<void> save(MealDraft draft) async {
    today = CalendarDay.fromDate(_clock());
    final items = draft.items.where((item) => item.name.trim().isNotEmpty && item.grams > 0).toList();
    if (items.isEmpty) {
      errorMessage = tr('Mindestens eine Position mit Name und Menge eintragen.');
      _changed();
      return;
    }
    final title = draft.title.isEmpty ? items.map((item) => item.name).join(', ') : draft.title;
    if (draft.record case final record?) {
      record
        ..title = title
        ..category = draft.category
        ..items = items;
      // Eintrag aus dem Fuel Planner bearbeitet: gehört jetzt dir – erneutes Übernehmen des Plans lässt ihn stehen.
      if (FuelDiary.marker(record.hint) != null) record.hint = FuelDiary.editedHint;
      if (draft.date case final date?) {
        record
          ..createdAt = date
          ..day = CalendarDay.fromDate(date);
      }
      await _meals.save(record);
      // Platzhalter im Editor durch echte Lebensmittel ersetzt oder verschoben: andere Platzhalter dürfen weichen.
      await _meals.replaceFuelPlaceholders(record);
    } else {
      // Ohne eigenen Zeitpunkt: gewählter Tag zur aktuellen Uhrzeit.
      final day = draft.date == null ? this.day : CalendarDay.fromDate(draft.date!);
      final record = StoredMeal(
        day: day,
        createdAt: draft.date ?? timestamp(),
        category: draft.category,
        title: title,
        hint: draft.hint,
        items: items,
      );
      await _meals.save(record);
      final replaced = await _meals.replaceFuelPlaceholders(record);
      if (replaced.isNotEmpty) {
        lastLogged = (
          record: record,
          label: _replacedLabel(tr('{0} eingetragen', [title]), replaced),
          replaced: replaced,
          also: const [],
        );
      }
    }
    await _meals.rememberFoods(items, at: _clock());
    for (final recipe in draft.recipes) {
      final item = items.where((item) => item.name == recipe.name).firstOrNull;
      if (item != null) _takeFromStock(recipe, item.grams);
    }
    this.draft = null;
    lastSaved = _clock();
    _changed();
  }

  // Auswertung

  /// Regeln, auf die sich die Ernährungsauswertung stützen darf.
  static const reviewEvidence = [
    'nutrition.energy',
    'nutrition.carbs',
    'nutrition.protein',
    'nutrition.reds',
    'recovery.sleep',
  ];

  Future<void> review({
    required List<StoredMeal> meals,
    required List<GarminActivity> activities,
    required String recovery,
  }) async {
    final targets = this.targets;
    if (targets == null) return;
    if (!_ai.isConfigured) {
      errorMessage = AIClientError.notConfigured.message;
      _changed();
      return;
    }
    await _work(() async {
      final todays = meals.where((meal) => meal.day == day).toList();
      final input = L10n.inGerman(() {
        // Saisonplan: Wochentag, Phase und Fixpunkte aus dem Plan; sonst Ziel und eigene Einheiten des Tages.
        final String weekdayName;
        final String phaseName;
        final List<String> plannedTexts;
        if (_settings.profile.mode == ProfileMode.season) {
          final week = WeeklyVolume.from(activities, weekContaining: day);
          final plan = SeasonPlan.state(today: day, config: _settings.season, week: week);
          weekdayName = plan.weekday;
          phaseName = plan.phase.rawValue;
          plannedTexts = [for (final item in plan.todayFixed) item.text];
        } else {
          final weekday = Weekday.of(day);
          weekdayName = weekday.long;
          phaseName = _settings.coachingProfile.goal.label;
          plannedTexts = [for (final slot in _settings.schedule(day).slots(weekday)) slot.title];
        }
        final training = [
          for (final activity in activities.where((activity) => activity.day == day))
            '${activity.name ?? activity.typeKey ?? 'Aktivität'} ${((activity.durationSeconds ?? 0) / 60).round()} min'
                '${activity.trainingLoad == null ? '' : ', Belastung ${activity.trainingLoad!.round()}'}',
        ];
        return {
          'weekday': weekdayName,
          'time': DateFormat.Hm('de_DE').format(_clock()),
          'dayType': targets.dayType.label,
          'dayTypeSource': targets.source.rawValue,
          'phase': phaseName,
          'training': training,
          'planned': plannedTexts,
          'recovery': recovery,
          'goal': _settings.nutrition.goal.label,
          'diet': _settings.nutrition.diet.label,
          'mealCount': todays.length.toDouble(),
          'meals': [for (final meal in todays) '${meal.category.label}: ${meal.title}'],
          'nutrients': [
            for (final nutrient in Nutrient.values)
              if (targets.values[nutrient] case final target?)
                {
                  'label': nutrient.label,
                  'unit': nutrient.unit,
                  // Unbekannt (keine Angabe) statt 0, bei Lücken mit Zahl der Einträge ohne Angabe.
                  'actual': intake.isUnknown(nutrient) ? null : totals[nutrient] ?? 0,
                  'target': target,
                  'upperLimit': nutrient.isUpperLimit,
                  if (nutrient.isReference) 'reference': true,
                  if (intake.isPartial(nutrient)) 'missing': intake.missingCount(nutrient),
                },
          ],
          'evidence': CoachingNote.evidenceInput(reviewEvidence),
        };
      });
      final response = await _ai.run('nutrition_review', input: input);
      reviewPoints = CoachingNote.points(response.output);
      reviewSources = CoachingNote.sources(response.output);
      reviewModel = response.model;
    });
  }

  // Hilfen

  /// Eigene, schon einmal gespeicherte Lebensmittel haben Vorrang vor der KI-Schätzung (Nährwerte je 100 g).
  static MealItem preferKnownFood(MealItem item, List<StoredFood> foods) => MealAnalyzer.preferKnownFood(item, foods);

  Future<void> _work(Future<void> Function() operation) async {
    if (isWorking) return;
    isWorking = true;
    errorMessage = null;
    _changed();
    try {
      await operation();
    } on Object catch (error) {
      errorMessage = switch (error) {
        AIClientError(:final message) || FoodLookupError(:final message) => message,
        _ => '$error',
      };
    } finally {
      isWorking = false;
      _changed();
    }
  }
}
