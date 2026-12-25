import 'package:aironludi/data/db/database.dart';
import 'package:aironludi/data/repositories/meal_repository.dart';
import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/nutrition/nutrition_controller.dart';
import 'package:aironludi/features/today/today_nutrition.dart';
import 'package:aironludi/features/today/today_screen.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
import 'package:drift/drift.dart' show ApplyInterceptor, QueryExecutor, QueryInterceptor;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../app_test.dart' show app;

final class _FailingAfterSave extends QueryInterceptor {
  bool fail = false;
  bool _readsFail = false;

  @override
  Future<int> runInsert(QueryExecutor executor, String statement, List<Object?> args) {
    if (fail && statement.contains('food_records')) {
      _readsFail = true;
      throw StateError('Datenbank gesperrt');
    }
    return super.runInsert(executor, statement, args);
  }

  @override
  Future<List<Map<String, Object?>>> runSelect(QueryExecutor executor, String statement, List<Object?> args) {
    if (_readsFail && statement.contains('meal_records')) throw StateError('Datenbank gesperrt');
    return super.runSelect(executor, statement, args);
  }
}

final class _FailingInserts extends QueryInterceptor {
  _FailingInserts([this.table = 'meal_records']);

  final String table;
  bool fail = false;

  @override
  Future<int> runInsert(QueryExecutor executor, String statement, List<Object?> args) {
    if (fail && statement.contains(table)) throw StateError('Datenbank gesperrt');
    return super.runInsert(executor, statement, args);
  }
}

MealItem _food(String name, double kilocalories) => MealItem(
  name: name,
  grams: 100,
  source: MealItemSource.manual,
  per100g: NutrientValues({Nutrient.kcal: kilocalories}),
);

StoredMeal _meal(int daysAgo, String name, double kilocalories, {String hint = '', MealCategory? category}) {
  final day = CalendarDay.today().adding(-daysAgo);
  return StoredMeal(
    day: day,
    createdAt: DateTime(day.year, day.month, day.day, DateTime.now().hour, DateTime.now().minute),
    category: category ?? NutritionController.category(DateTime.now()),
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

Future<ProviderContainer> _start(
  WidgetTester tester,
  List<StoredMeal> meals, {
  QueryInterceptor? interceptor,
  DateTime Function()? clock,
  Size size = const Size(1170, 4800),
}) async {
  tester.view.physicalSize = size;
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
        overrides: [
          if (repository != null) mealRepositoryProvider.overrideWithValue(repository),
          if (clock != null) todayNutritionClockProvider.overrideWithValue(clock),
        ],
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

Finder _rows() => find.bySemanticsLabel(RegExp(r'^(?!Noch einmal).* eintragen$'));

int _remaining(WidgetTester tester) {
  final text = tester.widget<Text>(find.textContaining('kcal übrig')).data!;
  return int.parse(text.replaceAll(RegExp(r'[^0-9]'), ''));
}

DateTime _todayAt(int hour, int minute) {
  final day = CalendarDay.today();
  return DateTime(day.year, day.month, day.day, hour, minute);
}

List<StoredMeal> _breakfastAndLunch() => [
  _meal(1, 'Porridge', 410, category: MealCategory.breakfast),
  _meal(1, 'Nudeln', 650, category: MealCategory.lunch),
];

Future<void> _returnToApp(WidgetTester tester) async {
  for (final state in [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ]) {
    tester.binding.handleAppLifecycleStateChanged(state);
  }
  await _wait(tester);
}

void main() {
  testWidgets('Plan-Platzhalter von gestern wird nicht vorgeschlagen', (tester) async {
    await _start(tester, [
      _meal(1, 'Porridge', 410),
      _meal(1, 'Plan ${FuelDiary.placeholderSuffix}', 400, hint: FuelDiary.hint('test', FuelPhase.pre)),
    ]);
    expect(_rows(), findsOneWidget);
    expect(_row('Porridge'), findsOneWidget);
  });

  testWidgets('Beschriftung nur mit Vorschlägen', (tester) async {
    await _start(tester, [_meal(1, 'Porridge', 410)]);
    expect(find.text('Noch einmal eintragen'), findsOneWidget);
    await tester.tap(_row('Porridge'));
    await _wait(tester);
    expect(find.text('Noch einmal eintragen'), findsNothing);
  });

  testWidgets('zurück in der App gelten die Vorschläge zur neuen Uhrzeit', (tester) async {
    var now = _todayAt(8, 0);
    await _start(tester, _breakfastAndLunch(), clock: () => now);
    expect(_row('Porridge'), findsOneWidget);
    now = _todayAt(12, 30);
    await _returnToApp(tester);
    expect(_row('Porridge'), findsNothing);
    expect(_row('Nudeln'), findsOneWidget);
  });

  testWidgets('veraltete Zeile trägt nichts ein, sondern baut neu auf', (tester) async {
    var now = _todayAt(8, 0);
    final container = await _start(tester, _breakfastAndLunch(), clock: () => now);
    now = _todayAt(12, 30);
    await tester.tap(_row('Porridge'));
    await _wait(tester);
    expect(await _todays(tester, container), isEmpty);
    expect(_row('Porridge'), findsNothing);

    await tester.pump(const Duration(seconds: 1));
    await tester.tap(_row('Nudeln'));
    await _wait(tester);
    expect((await _todays(tester, container)).single.category, MealCategory.lunch);
  });

  testWidgets('Fehler erst nach dem Speichern: eingetragen mit „Rückgängig“', (tester) async {
    final failing = _FailingInserts('food_records');
    final container = await _start(tester, [_meal(1, 'Porridge', 410)], interceptor: failing);
    failing.fail = true;
    await tester.tap(_row('Porridge'));
    await _wait(tester);
    expect(find.textContaining('Nicht gespeichert'), findsNothing);
    expect(find.text('Porridge eingetragen'), findsOneWidget);
    expect(await _todays(tester, container), hasLength(1));

    await tester.tap(find.text('Rückgängig'));
    await _wait(tester);
    expect(await _todays(tester, container), isEmpty);
  });

  testWidgets('auch die Nachprüfung scheitert: Meldung „Nicht gespeichert“', (tester) async {
    final failing = _FailingAfterSave();
    await _start(tester, [_meal(1, 'Porridge', 410)], interceptor: failing);
    failing.fail = true;
    await tester.tap(_row('Porridge'));
    await _wait(tester);
    expect(find.text('Nicht gespeichert. Bitte noch einmal versuchen.'), findsOneWidget);
  });

  testWidgets('lange Meldung bleibt bei 360 pt und großer Schrift in der Fläche', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    const name = 'Proteinshake mit Haferflocken, Banane, Erdnussmus, Heidelbeeren und Honig';
    final container = await _start(tester, [
      _meal(1, name, 256),
      _meal(0, 'Plan ${FuelDiary.placeholderSuffix}', 250, hint: FuelDiary.hint('test', FuelPhase.pre)),
    ], size: const Size(1080, 2220));
    await tester.scrollUntilVisible(
      _row(name),
      200,
      scrollable: find.descendant(of: find.byType(TodayScreen), matching: find.byType(Scrollable)).first,
    );
    await tester.ensureVisible(_row(name));
    await tester.pumpAndSettle();
    await tester.tap(_row(name));
    await _wait(tester);

    final surface = find.descendant(of: find.byType(SnackBar), matching: find.byType(Material)).first;
    final shape = tester.widget<Material>(surface).shape!;
    final outline = shape.getOuterPath(tester.getRect(surface));
    final undo = find.text('Rückgängig');
    final message = find.text('Proteinshake mit Haferflocken… eingetragen · Plan-Platzhalter ersetzt');
    expect(tester.renderObject<RenderParagraph>(message).didExceedMaxLines, isFalse);
    for (final text in [message, undo]) {
      final rect = tester.getRect(text);
      for (final corner in [rect.topLeft, rect.topRight, rect.bottomLeft, rect.bottomRight]) {
        expect(outline.contains(corner), isTrue, reason: '$corner von $text außerhalb von ${tester.getRect(surface)}');
      }
    }

    await tester.tap(undo);
    await _wait(tester);
    expect((await _todays(tester, container)).map((meal) => meal.title), ['Plan ${FuelDiary.placeholderSuffix}']);
  });

  testWidgets('höchstens drei Zeilen mit Name und Kalorien über „Mahlzeit erfassen“', (tester) async {
    await _start(tester, [
      _meal(1, 'Porridge', 410),
      _meal(1, 'Skyr', 180),
      _meal(1, 'Banane', 90),
      _meal(1, 'Brot', 250),
    ]);
    final rows = _rows();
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
    expect(_rows(), findsNothing);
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
