// Ernährungsansicht: Schnelleintrag, Mahlzeitenliste, Übersicht anpassen.
import 'dart:convert';

import 'package:aironludi/app/language.dart';
import 'package:aironludi/data/repositories/meal_repository.dart';
import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/nutrition/meal_portion_views.dart';
import 'package:aironludi/features/nutrition/nutrition_screen.dart';
import 'package:aironludi/features/nutrition/product_search_screen.dart';
import 'package:aironludi/services/http/http_transport.dart';
import 'package:aironludi/services/nutrition/open_food_facts_client.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../app_test.dart' show app;
import '../screenshots/screenshots_test.dart' show loadFonts;

void main() {
  Future<void> openNutrition(WidgetTester tester) async {
    await tester.pumpWidget(await tester.runAsync(() => app(onboarded: true)) as Widget);
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(LiquidTabBar), matching: find.text('Ernährung')));
    await tester.pumpAndSettle();
  }

  testWidgets('Nur Kalorien: Eintrag erscheint in der Mahlzeitenliste', (tester) async {
    await openNutrition(tester);
    expect(find.byType(NutritionScreen), findsOneWidget);
    await tester.tap(find.byTooltip('Erfassen'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Nur kcal'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextButton>(find.widgetWithText(TextButton, 'Eintragen')).onPressed, isNull);
    await tester.enterText(find.widgetWithText(TextField, 'Kalorien'), '650');
    await tester.enterText(find.widgetWithText(TextField, 'Was war es? (optional)'), 'Kantine');
    await tester.pump();
    await tester.tap(find.widgetWithText(TextButton, 'Eintragen'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(tester.element(find.byType(NutritionScreen)));
    final meals = await tester.runAsync(() => container.read(mealRepositoryProvider).all());
    expect(meals!.single.title, 'Kantine');
    expect(NutritionSummary.totals(meals.single.items)[Nutrient.kcal], 650);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Kantine'), 200, scrollable: _nutritionList);
    expect(find.text('Kantine'), findsWidgets);
  });

  testWidgets('Nur Kalorien: Makros und Mikros ohne Angabe zeigen keinen Mangel', (tester) async {
    await openNutrition(tester);
    await tester.tap(find.byTooltip('Erfassen'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Nur kcal'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Kalorien'), '650');
    await tester.pump();
    await tester.tap(find.widgetWithText(TextButton, 'Eintragen'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
    // Protein ist beim Schnell-Eintrag unbekannt: übrig ist höchstens das ganze Ziel.
    expect(find.textContaining('noch höchstens'), findsWidgets);
    await _reveal(tester, find.text('Alle Nährstoffe'));
    await tester.tap(find.text('Alle Nährstoffe'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Eisen'), 200, scrollable: _nutritionList);
    expect(find.text('Keine Angabe in den Einträgen'), findsWidgets);
    expect(find.textContaining(RegExp(r'^– / 1[16] mg$')), findsOneWidget);
  });

  testWidgets('Lupe: dieselbe Suche wie „+“, Markenprodukt aus Open Food Facts (Nutella) eintragen', (tester) async {
    final requests = <Uri>[];
    final transport = FakeHttpTransport((request) {
      requests.add(request.url);
      return HttpResponse(
        200,
        utf8.encode(
          jsonEncode({
            'hits': [
              {
                'code': '3017620422003',
                'product_name': 'Nutella',
                'brands': ['Ferrero'],
                'serving_quantity': 15,
                'serving_size': '15 g',
                'nutriments': {
                  'energy-kcal_100g': 539,
                  'proteins_100g': 6.3,
                  'carbohydrates_100g': 57.5,
                  'fat_100g': 30.9,
                },
              },
            ],
          }),
        ),
      );
    });
    await tester.pumpWidget(
      await tester.runAsync(
        () => app(
          onboarded: true,
          overrides: [openFoodFactsProvider.overrideWithValue(OpenFoodFactsClient(transport: transport))],
        ),
      ) as Widget,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(LiquidTabBar), matching: find.text('Ernährung')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Suchen'));
    await tester.pumpAndSettle();
    expect(find.byType(ProductSearchScreen), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'Nutella');
    await tester.pump();
    // Erst nach der Tipp-Pause online.
    expect(requests, isEmpty);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(requests.single.host, 'search.openfoodfacts.org');
    expect(find.text('Markenprodukte'), findsWidgets);
    expect(find.text('Nutella (Ferrero)'), findsOneWidget);
    await tester.tap(find.byTooltip('Nutella (Ferrero) hinzufügen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Eintragen (1)'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(tester.element(find.byType(NutritionScreen)));
    final meals = await tester.runAsync(() => container.read(mealRepositoryProvider).all());
    final item = meals!.single.items.single;
    expect((item.name, item.grams, item.barcode), ('Nutella (Ferrero)', 15.0, '3017620422003'));
    expect(NutritionSummary.totals(meals.single.items)[Nutrient.kcal], closeTo(80.85, 0.01));
  });

  testWidgets('Ganzen Tag kopieren: gestern nach heute, abwählen, alles auf einmal zurücknehmen', (tester) async {
    final today = CalendarDay.today();
    final yesterday = today.adding(-1);
    StoredMeal meal(MealCategory category, int hour, MealItem item) => StoredMeal(
      day: yesterday,
      createdAt: DateTime(yesterday.year, yesterday.month, yesterday.day, hour),
      category: category,
      title: item.name,
      items: [item],
    );
    final scope = (await tester.runAsync(() async {
      final scope = await app(onboarded: true) as UncontrolledProviderScope;
      // Vor dem Start der Oberfläche, sonst warten Schreiben und Neuladen aufeinander.
      for (final entry in [
        meal(MealCategory.breakfast, 8, QuickMealItem.quick(name: 'Müsli', kilocalories: 400)),
        meal(MealCategory.lunch, 12, QuickMealItem.quick(name: 'Pizza', kilocalories: 900)),
        meal(MealCategory.other, 15, MealItem.water(milliliters: 500)),
        meal(MealCategory.dinner, 19, QuickMealItem.quick(name: 'Suppe', kilocalories: 300)),
      ]) {
        await scope.container.read(mealRepositoryProvider).save(entry);
      }
      return scope;
    }))!;
    final repository = scope.container.read(mealRepositoryProvider);
    await tester.pumpWidget(scope);
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(LiquidTabBar), matching: find.text('Ernährung')));
    await tester.pumpAndSettle();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
    await _reveal(tester, find.text('Anderen Tag hierher kopieren'));
    await tester.tap(find.text('Anderen Tag hierher kopieren'));
    await tester.pumpAndSettle();
    expect(find.text('Kopieren · 1.600 kcal'), findsOneWidget);
    expect(
      find.descendant(of: find.widgetWithText(CheckboxListTile, 'Wasser'), matching: find.text('500 ml')),
      findsOneWidget,
    );
    Units.system = UnitSystem.imperial;
    addTearDown(() => Units.system = UnitSystem.metric);
    await tester.tap(find.widgetWithText(CheckboxListTile, 'Wasser'));
    await tester.pump();
    expect(
      find.descendant(of: find.widgetWithText(CheckboxListTile, 'Wasser'), matching: find.text('17 fl oz')),
      findsOneWidget,
    );
    Units.system = UnitSystem.metric;
    await tester.tap(find.widgetWithText(CheckboxListTile, 'Wasser'));
    await tester.pump();
    final chips = tester.element(find.byType(ChoiceChip).first);
    expect(ChipTheme.of(chips).backgroundColor, LiquidTheme.of(chips).chipOnCard);
    await tester.tap(find.widgetWithText(CheckboxListTile, 'Pizza'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kopieren · 700 kcal'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
    final copied = (await tester.runAsync(() => repository.day(today)))!;
    expect(copied.map((entry) => entry.title), ['Müsli', 'Suppe']);
    expect(find.text('2 Einträge kopiert'), findsOneWidget);
    await tester.tap(find.text('Rückgängig'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
    expect(await tester.runAsync(() => repository.day(today)), isEmpty);
    expect(await tester.runAsync(() => repository.day(yesterday)), hasLength(4));
  });

  testWidgets('Tagebuch: Nachschlag und halbe Portion am Eintrag, löschen mit Rückgängig, „+“ je Mahlzeit', (
    tester,
  ) async {
    await openNutrition(tester);
    final container = ProviderScope.containerOf(tester.element(find.byType(NutritionScreen)));
    final repository = container.read(mealRepositoryProvider);
    Future<void> wait() async {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pumpAndSettle();
    }

    Future<double> kcal() async {
      final meals = await tester.runAsync(repository.all);
      return NutritionSummary.totals([for (final meal in meals!) ...meal.items])[Nutrient.kcal] ?? 0;
    }

    // Leere Mahlzeit mit eigenem „+“: Die Mahlzeit ist im Erfassen schon gewählt.
    await _reveal(tester, find.byTooltip('Abendessen eintragen'));
    await tester.tap(find.byTooltip('Abendessen eintragen'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Nur kcal'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Kalorien'), '600');
    await tester.enterText(find.widgetWithText(TextField, 'Was war es? (optional)'), 'Kantine');
    await tester.pump();
    await tester.tap(find.widgetWithText(TextButton, 'Eintragen'));
    await wait();
    expect((await tester.runAsync(repository.all))!.single.category, MealCategory.dinner);

    final portion = find.byKey(const ValueKey('nutrition:portion:Kantine'));
    for (final (chip, expected) in const [('1½', 900.0), ('½', 300.0)]) {
      await _reveal(tester, portion);
      await tester.tap(portion);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, chip));
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('nutrition:portion-kcal'))).data,
        '${expected.round()} kcal',
      );
      await tester.tap(find.text('Übernehmen'));
      await wait();
      expect(await kcal(), expected);
      expect(find.descendant(of: portion, matching: find.text('$chip ×')), findsOneWidget);
    }

    await _reveal(tester, portion);
    await tester.drag(portion, const Offset(-500, 0));
    await wait();
    expect(await kcal(), 0);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Rückgängig'));
    await wait();
    expect(await kcal(), 300);
  });

  testWidgets('Wasser: andere Menge und falschen Eintrag löschen', (tester) async {
    await openNutrition(tester);
    final container = ProviderScope.containerOf(tester.element(find.byType(NutritionScreen)));
    Future<void> wait() async {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pumpAndSettle();
    }

    // Ziele kommen aus der Datenbank.
    await wait();
    final row = find.textContaining(RegExp(r'^Wasser \d'));
    await _reveal(tester, row);
    await tester.tap(row);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ActionChip, '500 ml'));
    await wait();
    expect(await tester.runAsync(() => container.read(mealRepositoryProvider).all()), hasLength(1));
    await tester.tap(row);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Wasser löschen'));
    await wait();
    expect(await tester.runAsync(() => container.read(mealRepositoryProvider).all()), isEmpty);
  });

  for (final (language, breakfast) in [(AppLanguage.german, 'Frühstück'), (AppLanguage.english, 'Breakfast')]) {
    testWidgets('Doppelte Schrift auf 360 pt (${language.name}): Meldung lesbar, Wochentage und Mahlzeiten ganz', (
      tester,
    ) async {
      await tester.runAsync(loadFonts);
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      addTearDown(() => L10n.language = AppLanguage.german);
      final scope = (await tester.runAsync(() async {
        final scope = await app(
          onboarded: true,
          overrides: [offersEnglishProvider.overrideWithValue(true)],
        ) as UncontrolledProviderScope;
        final now = DateTime.now();
        await scope.container
            .read(mealRepositoryProvider)
            .save(
              StoredMeal(
                day: CalendarDay.fromDate(now),
                createdAt: now,
                category: MealCategory.breakfast,
                title: 'Pizza',
                items: [QuickMealItem.quick(name: 'Pizza', kilocalories: 1427)],
              ),
            );
        await scope.container.read(languageProvider.notifier).select(language);
        return scope;
      }))!;
      await tester.pumpWidget(scope);
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: find.byType(LiquidTabBar), matching: find.text(tr('Ernährung'))));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pumpAndSettle();
      int lines(Finder text) {
        final paragraph = tester.renderObject<RenderParagraph>(
          find.descendant(of: text, matching: find.byType(RichText)),
        );
        final length = paragraph.text.toPlainText().length;
        return {
          for (final box in paragraph.getBoxesForSelection(TextSelection(baseOffset: 0, extentOffset: length)))
            box.top.round(),
        }.length;
      }

      for (final day in Weekday.values) {
        expect(lines(find.text(day.short)), 1, reason: day.short);
      }
      final add = find.text('+250 ml');
      await _reveal(tester, add);
      await tester.tap(add);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pumpAndSettle();
      final label = find.text(tr('{0} ml Wasser', [250]));
      final paragraph = tester.renderObject<RenderParagraph>(
        find.descendant(of: label, matching: find.byType(RichText)),
      );
      expect(paragraph.didExceedMaxLines, isFalse);
      expect(paragraph.size.width, greaterThan(80));
      expect(lines(find.text(tr('Rückgängig'))), 1);
      await _reveal(tester, find.text(breakfast));
      expect(lines(find.text(breakfast)), 1);
      expect(tester.takeException(), isNull);
    });
  }

  for (final (system, row, chips, undo, entry, stored) in [
    (
      UnitSystem.imperial,
      'Wasser 8 / {0}\u00a0fl\u00a0oz',
      ['8', '12', '16', '24'],
      '8 fl oz Wasser',
      '8 fl oz',
      237.0,
    ),
    (
      UnitSystem.metric,
      'Wasser 0,25 / {0} l',
      ['150', '200', '250', '330', '500', '750', '1 l'],
      '250 ml Wasser',
      '250 ml',
      250.0,
    ),
  ]) {
    testWidgets('Wasser (${system.code}): Knopf, Stand, Mengen, Einträge und „Rückgängig“', (tester) async {
      Units.system = system;
      addTearDown(() => Units.system = UnitSystem.metric);
      await tester.pumpWidget(
        await tester.runAsync(
          () => app(
            onboarded: true,
            overrides: [deviceCountryProvider.overrideWithValue(system == UnitSystem.imperial ? 'US' : 'DE')],
          ),
        ) as Widget,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: find.byType(LiquidTabBar), matching: find.text('Ernährung')));
      Future<void> wait() async {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
        await tester.pumpAndSettle();
      }

      await wait();
      final container = ProviderScope.containerOf(tester.element(find.byType(NutritionScreen)));
      final line = find.textContaining(RegExp(r'^Wasser \d'));
      await _reveal(tester, line);
      final before = tester.widget<Text>(line).data!;
      final target = RegExp(r'/ ([\d.,]+)').firstMatch(before)!.group(1)!;
      await tester.tap(find.text('+$entry'));
      await wait();
      expect(find.text(undo), findsOneWidget);
      expect(tester.widget<Text>(line).data, row.replaceAll('{0}', target));
      final meals = await tester.runAsync(() => container.read(mealRepositoryProvider).all());
      expect(meals!.single.items.single.grams, stored);

      await tester.tap(line);
      await tester.pumpAndSettle();
      final sheet = find.byType(WaterSheet);
      final labels = tester.widgetList<Text>(
        find.descendant(
          of: find.descendant(of: sheet, matching: find.byType(ActionChip)),
          matching: find.byType(Text),
        ),
      );
      final unit = system == UnitSystem.imperial ? 'fl oz' : 'ml';
      expect(labels.map((text) => text.data), [for (final chip in chips) chip.endsWith('l') ? chip : '$chip $unit']);
      expect(
        find.descendant(
          of: find.descendant(of: sheet, matching: find.byType(ListTile)),
          matching: find.text(entry),
        ),
        findsOneWidget,
      );
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      await _reveal(tester, find.text('Alle Nährstoffe'));
      await tester.tap(find.text('Alle Nährstoffe'));
      await tester.pumpAndSettle();
      final fluid = find.widgetWithText(ListTile, 'Flüssigkeit');
      await tester.scrollUntilVisible(fluid, 200, scrollable: _nutritionList);
      expect(
        find.descendant(of: fluid, matching: find.textContaining(RegExp('^${stored == 237 ? 8 : 250} / \\d+ $unit\$'))),
        findsOneWidget,
      );
    });
  }

  testWidgets('Übersicht anpassen: Karte ausblenden bleibt gespeichert', (tester) async {
    await openNutrition(tester);
    final adjust = find.text('Übersicht anpassen');
    await _reveal(tester, adjust);
    await tester.tap(adjust);
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(tester.element(find.byType(NutritionDashboardEditor)));
    final card = NutritionCard.water;
    await tester.tap(find.widgetWithText(SwitchListTile, card.label));
    await tester.pumpAndSettle();
    expect(container.read(coachSettingsProvider).nutritionDashboard.visible, isNot(contains(card)));
  });
}

/// Liste des Reiters Ernährung (mit fünf Reitern liegen mehrere Listen im Baum).
final _nutritionList = find
    .descendant(
      of: find.byType(NutritionScreen),
      matching: find.byWidgetPredicate((widget) => widget is Scrollable && widget.axisDirection == AxisDirection.down),
    )
    .first;

/// In die Mitte der Liste holen – sonst liegt der Eintrag knapp unter der schwebenden Tab-Leiste.
Future<void> _reveal(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(finder, 200, scrollable: _nutritionList);
  await Scrollable.ensureVisible(tester.element(finder), alignment: 0.5);
  await tester.pumpAndSettle();
}
