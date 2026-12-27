// Gegessene Menge wählen (Wunsch vom 23.12.2026).
import 'package:aironludi/app/theme.dart';
import 'package:aironludi/features/nutrition/meal_editor.dart';
import 'package:aironludi/features/nutrition/meal_portion_views.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/inter_font.dart';

void main() {
  for (final width in [375.0, 390.0]) {
    testWidgets('Alle sechs Mengen stehen in einer Zeile (${width.round()} pt)', (tester) async {
      await tester.runAsync(loadInter);
      tester.view
        ..physicalSize = Size(width, 800)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final items = [
        MealItem(
          name: 'Nudeln',
          grams: 400,
          source: MealItemSource.manual,
          per100g: NutrientValues({Nutrient.kcal: 150}),
        ),
      ];
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: EatenAmountSection(items: items, onChanged: (_) {}),
          ),
        ),
      );
      final chips = find.byType(ChoiceChip);
      expect(chips, findsNWidgets(6));
      expect({for (var i = 0; i < 6; i++) tester.getCenter(chips.at(i)).dy}, hasLength(1));
      for (var i = 0; i < 6; i++) {
        expect(tester.getSize(chips.at(i)).width, greaterThanOrEqualTo(44));
        expect(tester.getSize(chips.at(i)).height, greaterThanOrEqualTo(44));
      }
    });
  }

  testWidgets('Nach „2 Portionen“ zeigt das Grammfeld die neue Menge, „+10“ rechnet von dort', (tester) async {
    tester.view
      ..physicalSize = const Size(1170, 2532)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final item = MealItem(
      name: 'Brot',
      grams: 50,
      source: MealItemSource.manual,
      per100g: NutrientValues({Nutrient.kcal: 250}),
    )..portion = const Portion('Scheibe', 50);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: ItemDetailScreen(item: item, onChanged: () {}),
      ),
    );
    String grams() => tester.widget<TextField>(find.widgetWithText(TextField, 'Menge')).controller!.text;
    Future<void> show(String segment) async {
      await tester.tap(find.text(segment));
      await tester.pumpAndSettle();
    }

    await tester.tap(find.widgetWithText(OutlinedButton, '2'));
    await tester.pump();
    await show('Gramm');
    expect(grams(), '100');
    await tester.tap(find.text('+10'));
    await tester.pump();
    expect((item.grams, grams()), (110, '110'));
    await show('Portionen');
    await tester.tap(find.byTooltip('Mehr'));
    await tester.pump();
    await show('Gramm');
    expect(grams(), GermanFormat.decimal(item.grams));
  });
}
