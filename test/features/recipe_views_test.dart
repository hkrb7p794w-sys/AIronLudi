// Rezeptideen: Einstieg in Ernährung, Zeitraum, Wünsche und Allergene, ohne Worker ein Hinweis; Gericht tauschen,
// Mengen wie beim Kochen, „Schon zu Hause“ und Stück in der Einkaufsliste, heute oben, Rückfrage vor „Neu erstellen“.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:aironludi/app/user_providers.dart';
import 'package:aironludi/data/secure/secret_store.dart';
import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/recipes/recipe_controller.dart';
import 'package:aironludi/features/recipes/recipe_views.dart';
import 'package:aironludi/services/ai/ai_client.dart';
import 'package:aironludi/services/http/http_transport.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/common.dart';

import '../app_test.dart' show app;

void main() {
  setUpAll(() => initializeDateFormatting('de_DE'));

  testWidgets('Rezeptideen: Zeitraum, Erstellen ohne Worker, Wünsche', (tester) async {
    tester.view.physicalSize = const Size(1170, 3600);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(await tester.runAsync(() => app(onboarded: true)) as Widget);
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(tester.element(find.byType(LiquidTabBar)));
    unawaited(
      Navigator.of(tester.element(find.byType(LiquidTabBar)))
          .push(MaterialPageRoute<void>(builder: (_) => const RecipesScreen())),
    );
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
    expect(find.text('7 Tage'), findsOneWidget);
    expect(find.textContaining('Ziel je Tag:'), findsOneWidget);
    await tester.tap(find.byTooltip('Weniger'));
    await tester.pumpAndSettle();
    expect(find.text('6 Tage'), findsOneWidget);

    await tester.tap(find.text('Rezeptideen erstellen'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Für Rezeptideen muss der KI-Worker'), findsOneWidget);

    await tester.tap(find.text('Wünsche und Allergene'));
    await tester.pumpAndSettle();
    expect(find.byType(RecipePreferencesScreen), findsOneWidget);
    await tester.tap(find.text(Allergen.values.first.label));
    await tester.pumpAndSettle();
    final recipes = container.read(coachSettingsProvider).recipes;
    expect(recipes.allergens, {Allergen.values.first});
    await tester.tap(find.text(Allergen.values.first.label));
    await tester.pumpAndSettle();
    expect(container.read(coachSettingsProvider).recipes.allergens, isEmpty);
    expect(tester.takeException(), isNull);
  });

  test('Einkaufsmengen ab einem Kilo in kg', () {
    expect(ShoppingListScreen.amount(850), '850 g');
    expect(ShoppingListScreen.amount(1240), '1,2 kg');
  });

  group('Wochenplan', () {
    late Directory folder;
    setUp(() => folder = Directory.systemTemp.createTempSync('recipe_views'));
    tearDown(() => folder.deleteSync(recursive: true));

    MealItem item(String name, double grams, {Portion? portion}) => MealItem(
      name: name,
      grams: grams,
      source: MealItemSource.ai,
      per100g: NutrientValues({Nutrient.kcal: 150, Nutrient.protein: 10}),
      portion: portion,
    );

    Map<String, Object?> dish(String title) => {
      'titel': title,
      'mahlzeit': 'abendessen',
      'minuten': 20,
      'zubereitung': ['Kochen.'],
      'zutaten': [
        {
          'name': 'Testbohnen $title',
          'menge_g': 400,
          'naehrwerte_100g': {'kcal': 150, 'protein_g': 10},
        },
      ],
    };

    Exception? failure;
    setUp(() => failure = null);

    /// App mit Worker-Attrappe (antwortet auf „Was jetzt?“ mit drei Gerichten) und einem Plan für heute.
    Future<(ProviderContainer, RecipeController, List<String>)> start(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1170, 4200);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final tasks = <String>[];
      final transport = FakeHttpTransport((request) {
        if (failure case final error?) throw error;
        final body = jsonDecode(utf8.decode(request.body!)) as Map;
        tasks.add(body['task'] as String);
        final output = {
          'gerichte': [dish('Linsen-Dal'), dish('Chili sin Carne'), dish('Gemüsecurry')],
        };
        return HttpResponse(200, utf8.encode(jsonEncode({'output': output, 'model': 'test', 'provider': 'test'})));
      });
      final scope = await tester.runAsync(() async {
        final scope = await app(
          onboarded: true,
          overrides: [
            workerTransportProvider.overrideWithValue(transport),
            userFolderProvider.overrideWithValue(folder.path),
          ],
        ) as UncontrolledProviderScope;
        await scope.container
            .read(settingsStoreProvider)
            .setString(AIClient.urlKey, 'https://coach.example.workers.dev');
        await scope.container.read(secretsProvider).set(SecretKey.aiAppToken, 'app');
        return scope;
      });
      await tester.pumpWidget(scope!);
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(tester.element(find.byType(LiquidTabBar)));
      final controller = RecipeController(store: container.read(settingsStoreProvider), folder: () async => folder)
        ..plan = WeeklyRecipePlan(
          created: DateTime.now(),
          source: 'Test',
          notes: [],
          days: [
            RecipeDay(
              day: CalendarDay.today(),
              scale: 1,
              recipes: [
                Recipe(
                  meal: MealCategory.dinner,
                  title: 'Linsen-Dal',
                  minutes: 25,
                  ingredients: [
                    item('Testlinsen', 400),
                    item('Testei', 120, portion: const Portion('Ei', 50)),
                    item('Testöl', 10, portion: const Portion('EL', 10)),
                  ],
                  steps: const ['Kochen.'],
                ),
              ],
            ),
          ],
        );
      return (container, controller, tasks);
    }

    Future<void> open(WidgetTester tester, Widget screen) async {
      unawaited(
        Navigator.of(tester.element(find.byType(LiquidTabBar))).push(MaterialPageRoute<void>(builder: (_) => screen)),
      );
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pumpAndSettle();
    }

    testWidgets('Rezept: Mengen wie beim Kochen, anderes Gericht vorschlagen und nehmen', (tester) async {
      final (container, controller, tasks) = await start(tester);
      final settings = container.read(coachSettingsProvider);
      settings.recipes = settings.recipes..servings = 2;
      final recipe = controller.plan!.days.single.recipes.single;
      await open(tester, RecipeDetailScreen(recipe: recipe, controller: controller));
      expect(find.textContaining('alle Mengen mal 2 nehmen'), findsOneWidget);
      expect(find.text('2½ Ei (120 g)'), findsOneWidget);
      expect(find.text('1 EL (10 g)'), findsOneWidget);
      expect(find.text('400 g'), findsOneWidget);
      expect(find.text('Als Mahlzeit eintragen …'), findsOneWidget);

      await tester.tap(find.text('Anderes Gericht vorschlagen'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pumpAndSettle();
      expect(tasks.where((task) => task != 'personal_note'), ['meal_now']);
      // „Linsen-Dal“ steht schon im Plan und fällt weg.
      expect(find.text('Chili sin Carne'), findsOneWidget);
      expect(find.text('Gemüsecurry'), findsOneWidget);
      expect(find.text('Andere Vorschläge'), findsOneWidget);

      await tester.tap(find.text('Chili sin Carne'));
      // Speichern braucht echte Zeit (Datei), erst danach schließt der Bildschirm.
      for (var round = 0; round < 30 && find.byType(RecipeDetailScreen).evaluate().isNotEmpty; round++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
        await tester.pumpAndSettle();
      }
      expect(controller.plan!.days.single.recipes.single.title, 'Chili sin Carne');
      expect(find.byType(RecipeDetailScreen), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Datenbankfehler beim Tauschen: Satz statt SQL und Werte', (tester) async {
      final (_, controller, _) = await start(tester);
      failure = SqliteException(
        extendedResultCode: 19,
        message: 'UNIQUE constraint failed',
        causingStatement: 'INSERT INTO settings VALUES (?)',
        parametersToStatement: ['Privatwert'],
      );
      final recipe = controller.plan!.days.single.recipes.single;
      await open(tester, RecipeDetailScreen(recipe: recipe, controller: controller));

      await tester.tap(find.text('Anderes Gericht vorschlagen'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pumpAndSettle();

      expect(find.text('Das hat nicht geklappt. Bitte versuche es noch einmal.'), findsOneWidget);
      expect(find.textContaining(RegExp('SqliteException|INSERT|Privatwert')), findsNothing);
    });

    testWidgets('Rezept ohne Plan (Kühlschrank): kein Tauschen; eingetragen bleibt eingetragen', (tester) async {
      final (_, controller, _) = await start(tester);
      final recipe = controller.plan!.days.single.recipes.single;
      await open(tester, RecipeDetailScreen(recipe: recipe));
      expect(find.text('Anderes Gericht vorschlagen'), findsNothing);
      Navigator.of(tester.element(find.byType(RecipeDetailScreen))).pop();
      await tester.pumpAndSettle();

      controller.markLogged(recipe.id);
      await open(tester, RecipeDetailScreen(recipe: recipe, controller: controller));
      expect(find.text('Eingetragen'), findsOneWidget);
      expect(find.text('Anderes Gericht vorschlagen'), findsOneWidget);
    });

    testWidgets('Rezeptideen: heute oben; „Neu erstellen“ fragt erst nach', (tester) async {
      final (_, controller, tasks) = await start(tester);
      await tester.runAsync(
        () => File(p.join(folder.path, 'recipes.json')).writeAsString(jsonEncode(controller.plan!.toJson())),
      );
      await open(tester, const RecipesScreen());
      // Der Plan wird erst nach dem Aufbau aus der Datei gelesen (braucht echte Zeit).
      for (var round = 0; round < 30 && find.text('HEUTE').evaluate().isEmpty; round++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
        await tester.pumpAndSettle();
      }
      expect(find.text('HEUTE'), findsOneWidget);
      // Ohne Scrollen ganz oben, noch vor dem Foto-Einstieg (die Woche folgt weiter unten).
      final top = tester.getTopLeft(find.text('Linsen-Dal').first).dy;
      expect(top, lessThan(tester.getTopLeft(find.text('Was koche ich daraus? (Foto)')).dy));

      final regenerate = find.widgetWithText(ListTile, 'Neu erstellen');
      await tester.scrollUntilVisible(regenerate, 200, scrollable: find.byType(Scrollable).first);
      await tester.tap(regenerate);
      await tester.pumpAndSettle();
      expect(find.text('Plan neu erstellen?'), findsOneWidget);
      await tester.tap(find.text('Abbrechen'));
      await tester.pumpAndSettle();
      expect(find.text('Plan neu erstellen?'), findsNothing);
      expect(tasks.where((task) => task != 'personal_note' && task != 'offer_search'), isEmpty);
      // Abgebrochen: Der Plan bleibt, nichts wurde angefragt.
      expect(regenerate, findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Einkaufsliste: was zu Hause ist, steht unter „Schon zu Hause“', (tester) async {
      final (container, controller, _) = await start(tester);
      container.read(coachSettingsProvider).pantry = const ['Testlinsen'];
      // Gestern steht noch im Plan, eingekauft wird ab heute.
      controller.plan!.days.insert(
        0,
        RecipeDay(
          day: CalendarDay.today().adding(-1),
          scale: 1,
          recipes: [
            Recipe(
              meal: MealCategory.lunch,
              title: 'Gestern',
              minutes: 10,
              ingredients: [item('Testreis', 150)],
              steps: const ['Kochen.'],
            ),
          ],
        ),
      );
      await open(tester, ShoppingListScreen(controller: controller));
      expect(find.text('Testreis'), findsNothing);
      // Eier kauft man in Stück (aufgerundet), Öl in Gramm.
      expect(find.text('3 × Ei (120 g)'), findsOneWidget);
      expect(find.text('10 g'), findsOneWidget);
      expect(find.text('SCHON ZU HAUSE'), findsOneWidget);
      expect(find.text('Testlinsen'), findsOneWidget);
      expect(find.text('Für die Rezepte: 400 g'), findsOneWidget);
      expect(find.text('Testei'), findsOneWidget);

      // „Habe ich da“ beim Ei: Es wandert nach unten, „Nicht mehr da“ holt es zurück.
      await tester.tap(
        find.descendant(
          of: find.ancestor(of: find.text('Testei'), matching: find.byType(ListTile)),
          matching: find.byTooltip('Habe ich da'),
        ),
      );
      await tester.pumpAndSettle();
      expect(container.read(coachSettingsProvider).pantry, contains('Testei'));
      expect(find.text('Für die Rezepte: 120 g'), findsOneWidget);
      await tester.tap(find.byTooltip('Nicht mehr da').last);
      await tester.pumpAndSettle();
      expect(container.read(coachSettingsProvider).pantry, isNot(contains('Testei')));
      expect(tester.takeException(), isNull);
    });
  });
}
