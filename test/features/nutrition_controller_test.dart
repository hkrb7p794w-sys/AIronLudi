// Port von `NutritionViewModelTests` und `PersonalizationAppTests.nutritionUsesTheOwnWeekPlan`.
import 'dart:convert';
import 'dart:typed_data';

import 'package:aironludi/data/db/database.dart';
import 'package:aironludi/data/repositories/meal_repository.dart';
import 'package:aironludi/data/secure/secret_store.dart';
import 'package:aironludi/data/settings/coach_settings.dart';
import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/features/nutrition/nutrition_controller.dart';
import 'package:aironludi/services/ai/ai_client.dart';
import 'package:aironludi/services/http/http_transport.dart';
import 'package:aironludi/services/nutrition/open_food_facts_client.dart';
import 'package:aironludi/services/nutrition/pending_meal_service.dart';
import 'package:coach_core/coach_core.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

/// Freitag, 23.10.2026, mittags (laut Musterwoche Pull & Push → leichter Tag).
final friday = DateTime(2026, 10, 23, 12);

void main() {
  late CoachDatabase db;
  late SettingsStore store;
  late CoachSettings settings;
  late MealRepository meals;
  final requests = <HttpRequest>[];
  late String body;

  setUpAll(() => initializeDateFormatting('de_DE'));

  setUp(() async {
    db = CoachDatabase(NativeDatabase.memory());
    store = await SettingsStore.open(db);
    settings = CoachSettings(store)..profile = UserProfile.seasonPlan;
    meals = MealRepository(db);
    requests.clear();
    body = '{}';
  });

  tearDown(() async {
    await store.close();
    await db.close();
  });

  NutritionController controller([Secrets? secrets]) {
    final transport = FakeHttpTransport((request) {
      requests.add(request);
      return HttpResponse(200, utf8.encode(body));
    });
    return NutritionController(
      meals: meals,
      settings: settings,
      ai: AIClient(secrets: secrets ?? Secrets.memory(), settings: store, transport: transport),
      openFoodFacts: OpenFoodFactsClient(transport: transport),
      clock: () => friday,
    );
  }

  test('„Nur Kalorien“ wird kein Lebensmittel und verfälscht keine KI-Mahlzeit', () async {
    final quick = QuickMealItem.quick(name: 'Pizza', kilocalories: 800);
    await meals.rememberFoods([quick]);
    expect(await meals.foods(), isEmpty);
    // Alt-Eintrag einer früheren Version.
    await meals.storeFood(quick);
    expect(await meals.foods(), isEmpty);
    final fromAI = MealItem(
      name: 'Pizza',
      grams: 400,
      source: MealItemSource.ai,
      per100g: NutrientValues({Nutrient.kcal: 240}),
    );
    expect(MealAnalyzer.preferKnownFood(fromAI, await meals.foods()).amounts[Nutrient.kcal], 960);
    await meals.rememberFoods([fromAI]);
    expect((await meals.foods()).single.item!.per100g[Nutrient.kcal], 240);
  });

  test('Von Hand berichtigte Nährwerte gelten beim nächsten Scan', () async {
    MealItem scanned(double kcal) => MealItem(
      name: 'Müsli',
      grams: 60,
      source: MealItemSource.openFoodFacts,
      barcode: '4000000000006',
      per100g: NutrientValues({Nutrient.kcal: kcal}),
    );
    await meals.storeFood(scanned(40));
    await meals.rememberFoods([scanned(41)]);
    expect((await meals.foods()).single.item!.per100g[Nutrient.kcal], 40, reason: 'ohne Korrektur bleibt es');
    await meals.rememberFoods([scanned(400)..corrected = true]);
    expect((await meals.foods()).single.item!.per100g[Nutrient.kcal], 400);
  });

  test('Eigenes Rezept: Rückgängig gibt die Portion zurück', () async {
    settings.ownRecipes = [
      OwnRecipe(
        id: 'chili',
        name: 'Chili',
        ingredients: [
          MealItem(
            name: 'Bohnen',
            grams: 1000,
            source: MealItemSource.manual,
            per100g: NutrientValues({Nutrient.kcal: 100}),
          ),
        ],
        portions: 4,
        remainingPortions: 3,
      ),
    ];
    final model = controller();
    await model.logOwnRecipe(settings.ownRecipes.single);
    expect(settings.ownRecipes.single.remainingPortions, 2);
    await model.undoLastLog();
    expect(settings.ownRecipes.single.remainingPortions, 3);
    expect(await meals.all(), isEmpty);
  });

  test('Tag kopieren: gleiche Uhrzeit, gegessene Menge, Original bleibt; „Rückgängig“ nimmt alles zurück', () async {
    final model = controller();
    final target = CalendarDay.fromDate(friday);
    final source = target.adding(-3);
    final item = MealItem(
      name: 'Reis',
      grams: 100,
      source: MealItemSource.manual,
      per100g: NutrientValues({Nutrient.kcal: 130}),
      plannedGrams: 200,
    );
    for (final hour in [8, 19]) {
      await meals.save(
        StoredMeal(
          day: source,
          createdAt: DateTime(source.year, source.month, source.day, hour, 30),
          category: hour == 8 ? MealCategory.breakfast : MealCategory.dinner,
          title: 'Reis',
          items: [item.copy()],
        ),
      );
    }
    model.selectedDay = source;
    final originals = await meals.day(source);
    await model.copyMeals(originals, to: target);
    expect(model.day, target);
    final copies = await meals.day(target);
    expect(copies.map((meal) => (meal.createdAt.toLocal().hour, meal.createdAt.toLocal().minute)), [(8, 30), (19, 30)]);
    expect(copies.map((meal) => meal.category), [MealCategory.breakfast, MealCategory.dinner]);
    expect(copies.first.items.single.grams, 100);
    expect({
      for (final meal in [...originals, ...copies]) meal.id,
    }, hasLength(4));
    await model.undoLastLog();
    expect(await meals.day(target), isEmpty);
    expect(await meals.day(source), hasLength(2));
  });

  test('Aus dem Korb geprüft: Rezept verringert beim Sichern den Vorrat um die gegessene Menge', () async {
    final recipe = OwnRecipe(
      name: 'Chili',
      ingredients: [
        MealItem(
          name: 'Bohnen',
          grams: 1000,
          source: MealItemSource.manual,
          per100g: NutrientValues({Nutrient.kcal: 100}),
        ),
      ],
      portions: 4,
      remainingPortions: 3,
    );
    settings.ownRecipes = [recipe];
    await controller().save(
      MealDraft(
        title: '',
        category: MealCategory.lunch,
        hint: '',
        items: [recipe.item(grams: 500)],
        recipes: [recipe],
        fromBasket: true,
      ),
    );
    expect(settings.ownRecipes.single.remainingPortions, 1);
  });

  test('Fehler beim Reste-Foto geht an den Editor, nicht an den Screen dahinter', () async {
    final model = controller();
    var notified = 0;
    model.addListener(() => notified++);
    final items = [QuickMealItem.quick(name: 'Pizza', kilocalories: 800)];
    expect(await model.leftovers(items, Uint8List(0)), isNull);
    expect(model.errorMessage, isNotNull);
    expect(notified, 0);
  });

  test('Vorgewählte Mahlzeit gilt auch beim Scannen', () async {
    await meals.storeFood(
      MealItem(
        name: 'Müsli',
        grams: 60,
        source: MealItemSource.openFoodFacts,
        barcode: '4000000000006',
        per100g: NutrientValues({Nutrient.kcal: 400}),
      ),
    );
    final model = controller()..preferredCategory = MealCategory.dinner;
    await model.lookup('4000000000006', await meals.foods());
    expect(model.draft!.category, MealCategory.dinner);
    expect(model.preferredCategory, isNull);
  });

  test('Open Food Facts gestört: kein „Produkt nicht gefunden“', () async {
    Future<FoodLookupError> error(int status) async {
      final client = OpenFoodFactsClient(transport: FakeHttpTransport((_) => HttpResponse(status, utf8.encode('{}'))));
      try {
        await client.product('4000000000006');
      } on FoodLookupError catch (error) {
        return error;
      }
      fail('Fehler erwartet');
    }

    expect(await error(503), isA<FoodLookupNetwork>());
    expect(await error(404), FoodLookupError.notFound);
  });

  test('Wägung am selben Tag berichtigt oder gelöscht: Körpergewicht zieht nach', () {
    final today = CalendarDay.fromDate(friday);
    void refresh() => settings.refreshGoalGuards(settings.weights, day: today);
    settings.logWeight(80, on: today.adding(-3));
    refresh();
    settings.logWeight(97, on: today);
    refresh();
    expect(settings.nutrition.weightKilograms, 97);
    settings.logWeight(79, on: today);
    refresh();
    expect(settings.nutrition.weightKilograms, 79);
    settings.removeWeight(today);
    refresh();
    expect(settings.nutrition.weightKilograms, 80);
    // Eine Eingabe in den Einstellungen bleibt gültig, bis eine neue Wägung kommt.
    settings.nutrition = settings.nutrition.copy()..weightKilograms = 78;
    refresh();
    expect(settings.nutrition.weightKilograms, 78);
  });

  test('Anpassung aus dem Gewichtsverlauf: nächster Schritt erst nach zwei Wochen', () {
    final today = CalendarDay.fromDate(friday);
    const advice = WeightTrendAdvice(
      kind: WeightAdviceKind.eatLess,
      message: 'weniger',
      kilocalories: -250,
      evidenceIDs: [],
    );
    WeightTrendAdvice after(CalendarDay? adjusted) =>
        WeightTrend.adviceAfter(advice: advice, adjusted: adjusted, today: today);
    expect(after(null).kilocalories, -250);
    expect(after(today).kilocalories, 0);
    expect(after(today.adding(-13)).kilocalories, 0);
    expect(after(today.adding(-14)).kilocalories, -250);
    final settings = NutritionSettings()..energyAdjustedDay = today;
    expect(settings.copy().energyAdjustedDay, today);
  });

  test('gespeicherte Mahlzeit zählt zu den Summen von heute', () async {
    final model = controller()..update(meals: const [], activities: const [], profile: null, hasGarminData: false);
    await model.save(
      MealDraft(
        title: '',
        category: MealCategory.breakfast,
        hint: '',
        items: [
          MealItem(
            name: 'Haferflocken',
            grams: 80,
            source: MealItemSource.manual,
            per100g: NutrientValues({Nutrient.kcal: 360, Nutrient.protein: 13}),
          ),
        ],
      ),
    );
    final stored = await meals.all();
    final foods = await meals.foods();
    expect(stored, hasLength(1));
    expect(stored.first.title, 'Haferflocken');
    expect(foods.first.useCount, 1);
    expect(model.draft, isNull);

    model.update(meals: stored, activities: const [], profile: null, hasGarminData: false);
    expect(model.totals[Nutrient.kcal], 288);
    expect(model.targets?.dayType, DayType.light);
    expect(model.targets?.source, TargetsSource.planned);
  });

  test('leerer Entwurf wird abgelehnt', () async {
    final model = controller();
    await model.save(
      MealDraft(
        title: '',
        category: MealCategory.snack,
        hint: '',
        items: [MealItem(name: ' ', grams: 0, source: MealItemSource.manual, per100g: NutrientValues())],
      ),
    );
    expect(model.errorMessage, isNotNull);
    expect(await meals.all(), isEmpty);
  });

  test('Barcode: Entwurf und Produkt im Zwischenspeicher', () async {
    body =
        '{"status": 1, "product": {"product_name": "Skyr", "serving_quantity": 150, '
        '"nutriments": {"energy-kcal_100g": 63}}}';
    final model = controller();
    await model.lookup('4006381333931', const []);
    expect(requests.first.headers['User-Agent'], OpenFoodFacts.userAgent);
    final item = model.draft!.items.first;
    expect(item.name, 'Skyr');
    expect(item.grams, 150);
    expect((await meals.foods()).first.key, 'barcode:4006381333931');
  });

  test('ungültiger Barcode zeigt einen Fehler', () async {
    final model = controller();
    await model.lookup('123', const []);
    expect(model.errorMessage, contains('Barcode'));
    expect(model.draft, isNull);
  });

  test('Schnell-Eintrag am gewählten Tag und Rückgängig', () async {
    final model = controller()..update(meals: const [], activities: const [], profile: null, hasGarminData: false);
    // Donnerstag nachtragen.
    const thursday = CalendarDay(2026, 10, 22);
    model.selectedDay = thursday;
    await model.log(
      title: 'Skyr',
      category: MealCategory.snack,
      items: [QuickMealItem.quick(kilocalories: 150, protein: 25)],
    );
    final logged = await meals.all();
    expect(logged.first.day, thursday);
    expect(CalendarDay.fromDate(logged.first.createdAt), thursday);
    expect(model.lastLogged?.label, 'Skyr eingetragen');
    await model.undoLastLog();
    expect(await meals.all(), isEmpty);

    await model.log(title: 'Wasser', category: MealCategory.snack, items: [MealItem.water(milliliters: 250)]);
    final water = await meals.all();
    expect(water.first.isWater, isTrue);
    expect(MealRepository.entries(water), isEmpty);
  });

  test('Menge ändern, verschieben, löschen: Rückgängig stellt den Eintrag her', () async {
    final model = controller()..update(meals: const [], activities: const [], profile: null, hasGarminData: false);
    final rice = MealItem(
      name: 'Reis',
      grams: 200,
      source: MealItemSource.manual,
      per100g: NutrientValues({Nutrient.kcal: 130}),
    );
    await model.log(title: 'Reis', category: MealCategory.lunch, items: [rice]);
    Future<StoredMeal> stored() async => (await meals.all()).single;

    expect(await model.changePortion(await stored(), MealPortion.adjusted((await stored()).items, 1.5)), isTrue);
    expect((await stored()).items.single.grams, 300);
    expect(model.lastChange?.label, 'Reis: 1½ Portionen · 300 statt 200 g');
    // Noch einmal: von der ganzen Portion aus, nicht von den 300 g.
    await model.changePortion(await stored(), MealPortion.adjusted((await stored()).items, 0.5));
    expect((await stored()).items.single.grams, 100);
    await model.undoLastChange();
    expect((await stored()).items.single.grams, 300);

    await model.move(await stored(), MealCategory.dinner);
    await model.undoLastChange();
    expect((await stored()).category, MealCategory.lunch);

    await model.delete(await stored());
    expect(await meals.all(), isEmpty);
    await model.undoLastChange();
    expect((await stored()).title, 'Reis');
    expect(model.lastChange, isNull);

    final none = [(await stored()).items.single.copy()..grams = 0];
    expect(await model.changePortion(await stored(), none), isFalse);
    expect(model.errorMessage, isNotNull);
  });

  test('Halb gegessen: gemerkt wird die ganze Portion', () async {
    final rice = MealItem(
      name: 'Reis',
      grams: 200,
      source: MealItemSource.manual,
      per100g: NutrientValues({Nutrient.kcal: 130}),
    );
    await meals.rememberFoods(MealPortion.adjusted([rice], 0.5));
    final food = (await meals.foods()).single.item!;
    expect((food.grams, food.plannedGrams), (200, null));
  });

  test('persönliches Profil: Ziele aus dem eigenen Wochenplan', () {
    final profile = UserProfile(
      mode: ProfileMode.personal,
      onboardingDone: true,
      sports: const [TrainingSport.run, TrainingSport.strength],
      goal: FitnessGoal.loseWeight,
    );
    profile.schedule = profile.schedule
        .withSlots(const [SessionSlot(TrainingSport.run, SessionIntensity.hard)], Weekday.friday)
        .withSlots(const [SessionSlot(TrainingSport.strength, SessionIntensity.hard)], Weekday.saturday);
    settings.profile = profile;
    final model = controller();
    // Freitag: harter Lauf geplant, noch keine Aktivität. Swift-Test: `.hard`; der (gleiche) Code liefert für
    // `SessionIntensity.hard` aber `DayType.moderate` (`SessionSlot.plannedDayType`), siehe docs/decisions.md.
    model.update(meals: const [], activities: const [], profile: null, hasGarminData: false, now: friday);
    expect(model.targets?.dayType, DayType.moderate);
    expect(model.targets?.source, TargetsSource.planned);
    // Samstag: Krafttraining → leichter Tag. Sonntag: nichts geplant.
    model.update(
      meals: const [],
      activities: const [],
      profile: null,
      hasGarminData: false,
      now: friday.add(const Duration(days: 1)),
    );
    expect(model.targets?.dayType, DayType.light);
    model.update(
      meals: const [],
      activities: const [],
      profile: null,
      hasGarminData: false,
      now: friday.add(const Duration(days: 2)),
    );
    expect(model.targets?.dayType, DayType.restDay);
  });

  test('KI-Auswertung erscheint nur an dem Tag, für den sie erstellt wurde', () async {
    body = jsonEncode({
      'output': {
        'punkte': ['Mehr Protein.'],
      },
      'model': 'test',
      'provider': 'test',
    });
    await store.setString(SettingsKeys.workerURL, 'https://worker.example');
    final model = controller(Secrets.memory({SecretKey.aiAppToken: 'app-token'}));
    void show(CalendarDay? day) {
      model.selectedDay = day;
      model.update(meals: const [], activities: const [], profile: null, hasGarminData: false, now: friday);
    }

    show(null);
    final running = model.review(meals: const [], activities: const [], recovery: '');
    final yesterday = CalendarDay.fromDate(friday).adding(-1);
    show(yesterday);
    await running;
    expect(model.reviewPoints, isEmpty);
    expect(model.reviewModel, isNull);
    show(null);
    expect(model.reviewPoints, ['Mehr Protein.']);
    expect(model.reviewModel, 'test');
    model.update(
      meals: const [],
      activities: const [],
      profile: null,
      hasGarminData: false,
      now: friday.add(const Duration(days: 1)),
    );
    expect(model.reviewPoints, isEmpty);
  });

  test('Eigenes Lebensmittel per Barcode: 12- und 13-stellig treffen sich, gespeichert bleibt wie es ist', () async {
    for (final (stored, scanned) in [('0049000006346', '049000006346'), ('036000291452', '0036000291452')]) {
      await meals.storeFood(
        MealItem(name: stored, grams: 100, source: MealItemSource.manual, per100g: NutrientValues())..barcode = stored,
      );
      final model = controller();
      await model.lookup(scanned, await meals.foods());
      expect(model.draft?.items.single.barcode, stored);
    }
    expect(requests, isEmpty);
  });
}
