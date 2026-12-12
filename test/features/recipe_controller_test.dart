// Rezeptideen: Zeitraum, Ziele je Tag, Erstellen in Teilen, fehlende Tage nachfordern, Speichern, Einkaufsliste;
// Wochenmenü vor den Rezepten, Meal-Prep-Reste, Gericht tauschen, eingetragene Rezepte.
import 'dart:convert';
import 'dart:io';

import 'package:aironludi/data/db/database.dart';
import 'package:aironludi/data/secure/secret_store.dart';
import 'package:aironludi/data/settings/coach_settings.dart';
import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/features/recipes/recipe_controller.dart';
import 'package:aironludi/services/ai/ai_client.dart';
import 'package:aironludi/services/http/http_transport.dart';
import 'package:coach_core/coach_core.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, Object?> _dish(String title, String meal, String food, double kcal) => {
  'titel': title,
  'mahlzeit': meal,
  'minuten': 15,
  'zubereitung': ['Alles mischen.'],
  'zutaten': [
    {
      'name': food,
      'menge_g': 200,
      'naehrwerte_100g': {'kcal': kcal, 'protein_g': 12},
    },
  ],
};

void main() {
  late CoachDatabase db;
  late SettingsStore store;
  late Directory folder;
  final now = DateTime(2026, 11, 16, 9);

  setUp(() async {
    db = CoachDatabase(NativeDatabase.memory());
    store = await SettingsStore.open(db);
    folder = Directory.systemTemp.createTempSync('recipes');
  });

  tearDown(() async {
    await store.close();
    await db.close();
  });

  AIClient ai({required bool skipLastDay, List<int>? batchSizes}) {
    final transport = FakeHttpTransport((request) {
      final body = jsonDecode(utf8.decode(request.body!)) as Map;
      // Alter Worker ohne Wochenmenü: Die Rezepte entstehen wie bisher.
      if (body['task'] == 'weekly_menu') {
        return HttpResponse(400, utf8.encode(jsonEncode({'error': 'Unbekannte Aufgabe', 'code': 'bad_request'})));
      }
      final days = ((body['input'] as Map)['days'] as List).cast<Map<String, Object?>>();
      batchSizes?.add(days.length);
      final output = {
        'tage': [
          for (final day in days)
            if (!(skipLastDay && day['datum'] == '2026-11-18'))
              {
                'datum': day['datum'],
                'gerichte': [
                  _dish('Porridge', 'fruehstueck', 'Haferflocken', 370),
                  _dish('Nudeln mit Linsen', 'mittagessen', 'Rote Linsen', 340),
                  _dish('Gemüsepfanne', 'abendessen', 'Kartoffeln', 300),
                ],
              },
        ],
      };
      return HttpResponse(200, utf8.encode(jsonEncode({'output': output, 'model': 'test', 'provider': 'test'})));
    });
    return AIClient(secrets: Secrets.memory({SecretKey.aiAppToken: 'app'}), settings: store, transport: transport);
  }

  test('Zeitraum, gleiche Ziele, Erstellen in Teilen, fehlende Tage und Einkaufsliste', () async {
    await store.setString(AIClient.urlKey, 'https://coach.example.workers.dev');
    final settings = CoachSettings(store);
    final controller = RecipeController(store: store, folder: () async => folder, clock: () => now)
      ..setPeriod(start: CalendarDay.fromDate(now), days: 3);
    controller.update(settings: settings, garminProfile: null, meals: const []);
    expect(controller.targets.map((target) => target.day.iso), ['2026-11-16', '2026-11-17', '2026-11-18']);
    expect(controller.targets.map((target) => target.kcal).toSet(), hasLength(1));

    final sizes = <int>[];
    await controller.generate(
      ai: ai(skipLastDay: true, batchSizes: sizes),
      settings: settings,
      favorites: const [],
    );
    // Zwei Anfragen (2 + 1 Tage), dann der fehlende Tag einmal nachgefordert – die Antwort lässt ihn wieder weg.
    expect(sizes, [2, 1, 1]);
    expect(controller.plan!.days.map((day) => day.day.iso), ['2026-11-16', '2026-11-17']);
    expect(controller.missing.single.day.iso, '2026-11-18');
    expect(controller.plan!.notes.last, contains('„Fehlende Tage erstellen“'));

    await controller.generate(ai: ai(skipLastDay: false), settings: settings, favorites: const [], missingOnly: true);
    expect(controller.missing, isEmpty);
    expect(controller.plan!.days, hasLength(3));

    // Gespeichert wie in Swift (recipes.json) und wieder lesbar.
    final reloaded = RecipeController(store: store, folder: () async => folder, clock: () => now);
    await reloaded.load();
    expect(reloaded.plan!.days, hasLength(3));
    expect(reloaded.length, 3);

    final list = RecipePlanner.shoppingList(controller.plan!, servings: 2);
    controller.toggle(list.first);
    expect(controller.checked, {list.first.id});
    expect(RecipeController(store: store, folder: () async => folder, clock: () => now).checked, {list.first.id});
  });

  test('Eiweiß-Hinweis für Tage, an denen die Rezepte deutlich unter dem Proteinziel liegen', () async {
    await store.setString(AIClient.urlKey, 'https://coach.example.workers.dev');
    final settings = CoachSettings(store);
    final controller = RecipeController(store: store, folder: () async => folder, clock: () => now)
      ..setPeriod(start: CalendarDay.fromDate(now), days: 1);
    controller.update(settings: settings, garminProfile: null, meals: const []);
    await controller.generate(ai: ai(skipLastDay: false), settings: settings, favorites: const []);
    final target = controller.targets.single;
    final protein = controller.plan!.days.single.totals[Nutrient.protein]!;
    expect(protein, lessThan(RecipeChecks.proteinShare * target.protein));
    expect(controller.plan!.notes.where(RecipeChecks.isProteinNote), [
      'Montag: ca. ${protein.round()} statt ${target.protein.round()} g Protein – Proteinquelle vergrößern oder eine '
          'eiweißreiche Beilage ergänzen.',
    ]);
  });

  test('ohne Worker ein Hinweis', () async {
    final controller = RecipeController(store: store, folder: () async => folder, clock: () => now);
    controller.update(settings: CoachSettings(store), garminProfile: null, meals: const []);
    final ai = AIClient(
      secrets: Secrets.memory({}),
      settings: store,
      transport: FakeHttpTransport((_) => HttpResponse(500, [])),
    );
    await controller.generate(ai: ai, settings: CoachSettings(store), favorites: const []);
    expect(controller.errorMessage, contains('KI-Worker'));
    expect(controller.plan, isNull);
  });

  group('Wochenmenü, Reste und Tauschen', () {
    /// Worker-Attrappe: [respond] je Aufgabe (Status, Ausgabe); merkt sich alle Anfragen.
    AIClient worker(
      List<Map<String, Object?>> bodies,
      (int, Map<String, Object?>) Function(String task, Map<String, Object?> input) respond,
    ) => AIClient(
      secrets: Secrets.memory({SecretKey.aiAppToken: 'app'}),
      settings: store,
      transport: FakeHttpTransport((request) {
        final body = (jsonDecode(utf8.decode(request.body!)) as Map).cast<String, Object?>();
        bodies.add(body);
        final (status, output) = respond(body['task']! as String, (body['input']! as Map).cast<String, Object?>());
        final response = status == 200 ? {'output': output, 'model': 'test', 'provider': 'test'} : output;
        return HttpResponse(status, utf8.encode(jsonEncode(response)));
      }),
    );

    /// Rezepte zu den angefragten Tagen: Montag Abend Linsen-Dal, Dienstag Mittag der Rest (andere Zutat, damit man
    /// sieht, dass das Rezept vom Vorabend übernommen wird), dazu je ein Frühstück.
    Map<String, Object?> recipesFor(Map<String, Object?> input) => {
      'tage': [
        for (final day in (input['days']! as List).cast<Map<String, Object?>>())
          {
            'datum': day['datum'],
            'gerichte': [
              _dish('Porridge ${day['datum']}', 'fruehstueck', 'Haferflocken', 370),
              if (day['datum'] == '2026-11-16') _dish('Linsen-Dal', 'abendessen', 'Rote Linsen', 340),
              if (day['datum'] == '2026-11-17') ...[
                _dish('Linsen-Dal (Rest)', 'mittagessen', 'Andere Linsen', 300),
                _dish('Ofengemüse', 'abendessen', 'Kartoffeln', 300),
              ],
              if (day['datum'] == '2026-11-18') _dish('Nudelsalat', 'mittagessen', 'Nudeln', 350),
            ],
          },
      ],
    };

    final menu = {
      'tage': [
        {
          'datum': '2026-11-16',
          'gerichte': [
            {
              'mahlzeit': 'abendessen',
              'titel': 'Linsen-Dal',
              'hauptzutaten': ['Linsen', 'Spinat'],
            },
          ],
        },
        {
          'datum': '2026-11-17',
          'gerichte': [
            {
              'mahlzeit': 'mittagessen',
              'titel': 'Linsen-Dal',
              'hauptzutaten': ['Linsen', 'Spinat'],
            },
            {
              'mahlzeit': 'abendessen',
              'titel': 'Ofengemüse',
              'hauptzutaten': ['Kartoffeln', 'Brokkoli'],
            },
          ],
        },
        {
          'datum': '2026-11-18',
          'gerichte': [
            {
              'mahlzeit': 'mittagessen',
              'titel': 'Nudelsalat',
              'hauptzutaten': ['Nudeln', 'Brokkoli'],
            },
          ],
        },
      ],
    };

    Future<(RecipeController, CoachSettings)> setUpPlan({int days = 3}) async {
      await store.setString(AIClient.urlKey, 'https://coach.example.workers.dev');
      final settings = CoachSettings(store)
        ..recipes = (RecipePreferences()..mealPrep = true)
        ..pantry = const ['Reis'];
      final controller = RecipeController(store: store, folder: () async => folder, clock: () => now)
        ..setPeriod(start: CalendarDay.fromDate(now), days: days);
      controller.update(settings: settings, garminProfile: null, meals: const []);
      return (controller, settings);
    }

    test('erst das Menü, jeder Teil bekommt seine Tage daraus; Reste vom Vorabend; Fortschritt', () async {
      final (controller, settings) = await setUpPlan();
      final bodies = <Map<String, Object?>>[];
      final client = worker(bodies, (task, input) => (200, task == 'weekly_menu' ? menu : recipesFor(input)));
      final steps = <String?>[];
      controller.addListener(() {
        if (steps.lastOrNull != controller.progress) steps.add(controller.progress);
      });
      await controller.generate(ai: client, settings: settings, favorites: const ['Skyr']);
      expect(controller.errorMessage, isNull);
      expect(steps, ['Wochenmenü wird geplant …', 'Rezepte werden ausgearbeitet …', null]);
      expect([for (final body in bodies) body['task']], ['weekly_menu', 'weekly_recipes', 'weekly_recipes']);

      final menuInput = bodies.first['input']! as Map;
      expect((menuInput['days'] as List).length, 3);
      expect(menuInput['pantry'], ['Reis']);
      expect(menuInput['favorites'], ['Skyr']);
      expect(menuInput['mealPrep'], isTrue);
      expect(menuInput.containsKey('evidence'), isFalse);
      expect(menuInput.containsKey('vermeiden'), isFalse);

      final first = bodies[1]['input']! as Map;
      expect(first['menue'], [
        '2026-11-16 Abendessen: Linsen-Dal (Hauptzutaten: Linsen, Spinat)',
        '2026-11-17 Mittagessen: Linsen-Dal (Hauptzutaten: Linsen, Spinat)',
        '2026-11-17 Abendessen: Ofengemüse (Hauptzutaten: Kartoffeln, Brokkoli)',
      ]);
      expect(first['wochenzutaten'], ['Linsen', 'Spinat', 'Brokkoli', 'Kartoffeln', 'Nudeln']);
      expect(first['pantry'], ['Reis']);
      final second = bodies[2]['input']! as Map;
      expect(second['menue'], ['2026-11-18 Mittagessen: Nudelsalat (Hauptzutaten: Nudeln, Brokkoli)']);

      // Dienstag Mittag ist der Rest vom Montagabend: gleiches Rezept, gleiche Zutaten.
      final lunch = controller.plan!.day(CalendarDay.fromDate(now).adding(1))!.recipes[1];
      expect(lunch.meal, MealCategory.lunch);
      expect(lunch.title, 'Linsen-Dal');
      expect(lunch.ingredients.single.name, 'Rote Linsen');

      // Neu erstellen: Die Gerichte des bisherigen Plans gehen als „diesmal andere“ mit.
      bodies.clear();
      await controller.generate(ai: client, settings: settings, favorites: const []);
      final avoid = (bodies.first['input']! as Map)['vermeiden'] as List;
      expect(avoid, containsAll(['Linsen-Dal', 'Ofengemüse', 'Nudelsalat']));
    });

    test('ohne brauchbares Menü entstehen die Rezepte trotzdem', () async {
      final (controller, settings) = await setUpPlan(days: 1);
      final bodies = <Map<String, Object?>>[];
      final client = worker(
        bodies,
        (task, input) =>
            task == 'weekly_menu' ? (502, {'error': 'kaputt', 'code': 'ai_invalid'}) : (200, recipesFor(input)),
      );
      await controller.generate(ai: client, settings: settings, favorites: const []);
      expect(controller.plan!.days, hasLength(1));
      expect((bodies.last['input']! as Map).containsKey('menue'), isFalse);
      expect(controller.errorMessage, isNull);
    });

    test('Gericht tauschen: drei Vorschläge ohne Doppeltes, ersetzt samt Rest, gespeichert', () async {
      final (controller, settings) = await setUpPlan(days: 2);
      final bodies = <Map<String, Object?>>[];
      final client = worker(bodies, (task, input) {
        if (task == 'meal_now') {
          return (
            200,
            {
              'gerichte': [
                _dish('Ofengemüse', 'abendessen', 'Kartoffeln', 300),
                _dish('Chili sin Carne', 'abendessen', 'Kidneybohnen', 340),
                _dish('Gemüsecurry', 'abendessen', 'Kichererbsen', 340),
              ],
            },
          );
        }
        return (200, task == 'weekly_menu' ? menu : recipesFor(input));
      });
      await controller.generate(ai: client, settings: settings, favorites: const []);
      final list = RecipePlanner.shoppingList(controller.plan!, servings: 1);
      controller.toggle(list.first);
      final dinner = controller.plan!.day(CalendarDay.fromDate(now))!.recipes.last;
      expect(dinner.title, 'Linsen-Dal');

      final result = await controller.swapSuggestions(dinner, ai: client, settings: settings, favorites: const []);
      expect(result.error, isNull);
      expect(result.recipes.map((recipe) => recipe.title), ['Chili sin Carne', 'Gemüsecurry']);
      final input = bodies.last['input']! as Map;
      expect(bodies.last['task'], 'meal_now');
      expect(input['mahlzeit'], 'abendessen');
      expect(input['vermeiden'], containsAll(['Linsen-Dal', 'Ofengemüse']));
      expect(input['einkauf'], contains('Haferflocken'));
      expect(input['pantry'], ['Reis']);

      expect(await controller.replace(dinner.id, result.recipes.first), isTrue);
      final tuesday = controller.plan!.day(CalendarDay.fromDate(now).adding(1))!;
      expect(controller.plan!.day(CalendarDay.fromDate(now))!.recipes.last.title, 'Chili sin Carne');
      expect(tuesday.recipes[1].title, 'Chili sin Carne');
      expect(tuesday.recipes[1].ingredients.single.name, 'Kidneybohnen');
      // Abgehakte Einkäufe bleiben; der Plan ist gespeichert.
      expect(controller.checked, {list.first.id});
      final reloaded = RecipeController(store: store, folder: () async => folder, clock: () => now);
      await reloaded.load();
      expect(reloaded.plan!.day(CalendarDay.fromDate(now))!.recipes.last.title, 'Chili sin Carne');
      expect(await controller.replace('gibt es nicht', result.recipes.last), isFalse);
    });

    test('Gericht tauschen: verständlicher Fehler', () async {
      final (controller, settings) = await setUpPlan(days: 1);
      var failing = false;
      final client = worker([], (task, input) {
        if (failing) return (503, {'error': 'überlastet'});
        return (200, task == 'weekly_menu' ? menu : recipesFor(input));
      });
      await controller.generate(ai: client, settings: settings, favorites: const []);
      failing = true;
      final dinner = controller.plan!.days.single.recipes.last;
      final result = await controller.swapSuggestions(dinner, ai: client, settings: settings, favorites: const []);
      expect(result.recipes, isEmpty);
      expect(result.error, contains('Fehlercode 503'));
    });

    test('eingetragene Rezepte bleiben gemerkt, bis ein neuer Plan kommt', () async {
      final (controller, settings) = await setUpPlan(days: 1);
      final client = worker([], (task, input) => (200, task == 'weekly_menu' ? menu : recipesFor(input)));
      await controller.generate(ai: client, settings: settings, favorites: const []);
      final recipe = controller.plan!.days.single.recipes.first;
      controller.markLogged(recipe.id);
      expect(RecipeController(store: store, folder: () async => folder, clock: () => now).logged, {recipe.id});
      await controller.generate(ai: client, settings: settings, favorites: const []);
      expect(controller.logged, isEmpty);
    });
  });
}
