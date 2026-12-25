import 'package:aironludi/data/db/database.dart';
import 'package:aironludi/data/repositories/meal_repository.dart';
import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/nutrition/nutrition_controller.dart';
import 'package:aironludi/features/today/today_screen.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
import 'package:drift/drift.dart' show ApplyInterceptor, QueryExecutor, QueryInterceptor;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../app_test.dart' show app;

final class _FailingInserts extends QueryInterceptor {
  bool fail = false;

  @override
  Future<int> runInsert(QueryExecutor executor, String statement, List<Object?> args) {
    if (fail && statement.contains('meal_records')) throw StateError('Datenbank gesperrt');
    return super.runInsert(executor, statement, args);
  }
}

MealItem _food(String name, double kilocalories) => MealItem(
  name: name,
  grams: 100,
  source: MealItemSource.manual,
  per100g: NutrientValues({Nutrient.kcal: kilocalories}),
);

StoredMeal _meal(int daysAgo, String name, double kilocalories, {String hint = ''}) {
  final day = CalendarDay.today().adding(-daysAgo);
  return StoredMeal(
    day: day,
    createdAt: DateTime(day.year, day.month, day.day, DateTime.now().hour, DateTime.now().minute),
    category: NutritionController.category(DateTime.now()),
    title: name,
    hint: hint,
    items: [_food(name, kilocalories)],
  );
}

Future<void> _wait(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
  await tester.pumpAndSettle();
}

Future<void> _save(MealRepository repository, List<StoredMeal> meals) async {
  for (final meal in meals) {
    await repository.save(meal);
  }
}

Future<ProviderContainer> _start(WidgetTester tester, List<StoredMeal> meals, {QueryInterceptor? interceptor}) async {
  tester.view.physicalSize = const Size(1170, 4800);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  MealRepository? repository;
  if (interceptor != null) {
    final db = CoachDatabase(NativeDatabase.memory().interceptWith(interceptor));
    addTearDown(() => tester.runAsync(db.close));
    repository = MealRepository(db);
    await tester.runAsync(() => _save(repository!, meals));
  }
  await tester.pumpWidget(
    await tester.runAsync(
      () => app(
        onboarded: true,
        overrides: [if (repository != null) mealRepositoryProvider.overrideWithValue(repository)],
      ),
    ) as Widget,
  );
  await tester.pumpAndSettle();
  await _wait(tester);
  final container = ProviderScope.containerOf(tester.element(find.byType(LiquidTabBar)));
  container.read(coachSettingsProvider).nutrition = NutritionSettings()
    ..weightKilograms = 74
    ..heightCentimeters = 180
    ..age = 34
    ..isFemale = false;
  if (repository == null) await tester.runAsync(() => _save(container.read(mealRepositoryProvider), meals));
  final settings = container.read(coachSettingsProvider);
  settings.todayDashboard = settings.todayDashboard;
  await _wait(tester);
  return container;
}

Future<List<StoredMeal>> _todays(WidgetTester tester, ProviderContainer container) async =>
    (await tester.runAsync(() => container.read(mealRepositoryProvider).day(CalendarDay.today())))!;

Finder _row(String name) => find.bySemanticsLabel('$name eintragen');

int _remaining(WidgetTester tester) {
  final text = tester.widget<Text>(find.textContaining('kcal übrig')).data!;
  return int.parse(text.replaceAll(RegExp(r'[^0-9]'), ''));
}

void main() {
  testWidgets('höchstens drei Zeilen mit Name und Kalorien über „Mahlzeit erfassen“', (tester) async {
    await _start(tester, [
      _meal(1, 'Porridge', 410),
      _meal(1, 'Skyr', 180),
      _meal(1, 'Banane', 90),
      _meal(1, 'Brot', 250),
    ]);
    final rows = find.bySemanticsLabel(RegExp(r' eintragen$'));
    expect(rows, findsNWidgets(3));
    expect(_row('Porridge'), findsOneWidget);
    expect(find.text('410 kcal'), findsOneWidget);
    for (final element in rows.evaluate()) {
      expect(tester.getSize(find.byElementPredicate((other) => other == element)).height, greaterThanOrEqualTo(44));
    }
    expect(
      tester.getBottomLeft(_row('Banane')).dy,
      lessThanOrEqualTo(tester.getTopLeft(find.text('Mahlzeit erfassen')).dy),
    );
  });

  testWidgets('ein Tipp trägt ein, „Rückgängig“ stellt auch den Platzhalter wieder her', (tester) async {
    final placeholder = _meal(
      0,
      'Plan ${FuelDiary.placeholderSuffix}',
      400,
      hint: FuelDiary.hint('test', FuelPhase.pre),
    );
    final container = await _start(tester, [_meal(1, 'Porridge', 410), placeholder]);
    expect(FuelDiary.isPlaceholder(hint: placeholder.hint, items: placeholder.items), isTrue);
    final before = _remaining(tester);

    await tester.tap(_row('Porridge'));
    await _wait(tester);
    var meals = await _todays(tester, container);
    expect(meals.map((meal) => meal.title), ['Porridge']);
    expect(meals.single.items.single.grams, 100);
    expect(_remaining(tester), before - 10);
    expect(_row('Porridge'), findsNothing);
    expect(find.text('Porridge eingetragen · Plan-Platzhalter ersetzt'), findsOneWidget);

    await tester.tap(find.text('Rückgängig'));
    await _wait(tester);
    meals = await _todays(tester, container);
    expect(meals.map((meal) => meal.title), ['Plan ${FuelDiary.placeholderSuffix}']);
    expect(_remaining(tester), before);
    expect(_row('Porridge'), findsOneWidget);
  });

  testWidgets('„Rückgängig“ verschwindet nach 5 Sekunden', (tester) async {
    await _start(tester, [_meal(1, 'Porridge', 410)]);
    await tester.tap(_row('Porridge'));
    await _wait(tester);
    await tester.pump(const Duration(seconds: 4));
    expect(find.text('Rückgängig'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('Rückgängig'), findsNothing);
  });

  testWidgets('schnelles Doppeltippen trägt nur einmal ein, auch wenn die nächste Zeile nachrückt', (tester) async {
    final container = await _start(tester, [_meal(1, 'Porridge', 410), _meal(1, 'Skyr', 180)]);
    final position = tester.getCenter(_row('Porridge'));
    await tester.tapAt(position);
    await tester.tapAt(position);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tapAt(position);
    await _wait(tester);
    expect((await _todays(tester, container)).map((meal) => meal.title), ['Porridge']);

    await tester.pump(const Duration(seconds: 1));
    await tester.tap(_row('Skyr'));
    await _wait(tester);
    expect(await _todays(tester, container), hasLength(2));
  });

  testWidgets('ohne Vorschläge bleibt die Karte wie bisher', (tester) async {
    await _start(tester, []);
    expect(find.byType(TodayScreen), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp(r' eintragen$')), findsNothing);
    expect(find.text('Mahlzeit erfassen'), findsOneWidget);
    expect(find.textContaining('noch nichts erfasst'), findsOneWidget);
  });

  testWidgets('Speichern schlägt fehl: Meldung, nichts wird gezählt', (tester) async {
    final failing = _FailingInserts();
    final container = await _start(tester, [_meal(1, 'Porridge', 410)], interceptor: failing);
    final before = _remaining(tester);
    failing.fail = true;
    await tester.tap(_row('Porridge'));
    await _wait(tester);
    expect(find.text('Nicht gespeichert. Bitte noch einmal versuchen.'), findsOneWidget);
    expect(find.text('Rückgängig'), findsNothing);
    expect(await _todays(tester, container), isEmpty);
    expect(_remaining(tester), before);
    expect(container.read(errorLogProvider).entries.first.context, 'Mahlzeit eintragen');
  });
}
