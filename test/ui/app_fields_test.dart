import 'dart:math' as math;

import 'package:aironludi/data/settings/appearance.dart';
import 'package:aironludi/features/settings/discipline_settings.dart';
import 'package:aironludi/features/settings/nutrition_settings_screen.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/ui/components.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../app_test.dart' show app;
import '../support/inter_font.dart';

Future<ProviderContainer> _show(
  WidgetTester tester,
  Widget screen, {
  Size size = const Size(360, 800),
  double scale = 1,
  Brightness brightness = Brightness.light,
  AppDesign? design,
}) async {
  tester.view.physicalSize = size * 3;
  tester.view.devicePixelRatio = 3;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  tester.platformDispatcher.platformBrightnessTestValue = brightness;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearAllTestValues);
  await tester.pumpWidget(await tester.runAsync(() => app(onboarded: true)) as Widget);
  await tester.pumpAndSettle();
  final container = ProviderScope.containerOf(tester.element(find.byType(LiquidTabBar)));
  if (design != null) {
    await tester.runAsync(() => container.read(appDesignProvider.notifier).select(design));
    await tester.pumpAndSettle();
  }
  Navigator.of(tester.element(find.byType(LiquidTabBar)))
      .push(MaterialPageRoute<void>(builder: (_) => screen))
      .ignore();
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
  await tester.pumpAndSettle();
  return container;
}

double _contrast(Color a, Color b) {
  final first = a.computeLuminance();
  final second = b.computeLuminance();
  return (math.max(first, second) + 0.05) / (math.min(first, second) + 0.05);
}

List<String> _brokenWords(WidgetTester tester) {
  final broken = <String>[];
  for (final paragraph in tester.renderObjectList<RenderParagraph>(find.byType(RichText))) {
    final text = paragraph.text.toPlainText();
    for (final word in RegExp(r'[A-Za-zÄÖÜäöüß]+').allMatches(text)) {
      final boxes = paragraph.getBoxesForSelection(TextSelection(baseOffset: word.start, extentOffset: word.end));
      if (boxes.map((box) => box.top.round()).toSet().length > 1) broken.add(word.group(0)!);
    }
  }
  return broken;
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('de_DE');
    await loadInter();
  });

  for (final (name, brightness, design) in [
    ('hell', Brightness.light, AppDesign.clean),
    ('dunkel', Brightness.dark, AppDesign.clean),
    ('Athletisch', Brightness.dark, AppDesign.athletic),
    ('Ausdauer', Brightness.dark, AppDesign.endurance),
  ]) {
    testWidgets('Platzhalter im Feld erreicht 4,5 : 1 ($name)', (tester) async {
      await _show(
        tester,
        Scaffold(body: AppSearchField(hint: 'Suchbegriff')),
        brightness: brightness,
        design: design,
      );
      final context = tester.element(find.byType(AppSearchField));
      final theme = Theme.of(context);
      final liquid = theme.extension<LiquidTheme>()!;
      final decoration = tester.widget<TextField>(find.byType(TextField)).decoration!;
      for (final page in [liquid.base, Color.alphaBlend(liquid.glassFill, liquid.base)]) {
        final field = Color.alphaBlend(decoration.fillColor!, page);
        final hint = Color.alphaBlend(theme.inputDecorationTheme.hintStyle!.color!, field);
        expect(_contrast(hint, field), greaterThanOrEqualTo(4.5));
      }
    });
  }

  testWidgets('Suchfeld: gefüllt und rund, Fokus im Akzent, Löschen-Knopf leert und meldet', (tester) async {
    final changes = <String>[];
    await _show(
      tester,
      Scaffold(
        body: AppSearchField(hint: 'Suchbegriff', onChanged: changes.add),
      ),
    );
    final decoration = tester.widget<TextField>(find.byType(TextField)).decoration!;
    final accent = Theme.of(tester.element(find.byType(AppSearchField))).colorScheme.primary;
    final enabled = decoration.enabledBorder! as OutlineInputBorder;
    final focused = decoration.focusedBorder! as OutlineInputBorder;
    expect(decoration.filled, isTrue);
    expect(enabled.borderSide, BorderSide.none);
    expect(enabled.borderRadius.topLeft.x, LiquidRadii.pill);
    expect(focused.borderSide.color, accent);
    expect(find.byTooltip('Suche leeren'), findsNothing);
    await tester.enterText(find.byType(TextField), 'Hafer');
    await tester.pump();
    await tester.tap(find.byTooltip('Suche leeren'));
    await tester.pump();
    expect(changes, ['Hafer', '']);
    expect(find.text('Hafer'), findsNothing);
  });

  testWidgets('Auswahlzeile: Der Wert steht rechtsbündig vor dem Pfeil', (tester) async {
    const value = 'Ohne';
    await _show(
      tester,
      Scaffold(
        body: ListView(
          children: [
            MenuPickerTile<String>(
              title: 'Ziel',
              value: value,
              values: const [value],
              label: (v) => v,
              onChanged: (_) {},
            ),
          ],
        ),
      ),
    );
    final row = tester.getRect(find.byType(ListTile));
    final icon = tester.getRect(find.byIcon(Icons.unfold_more));
    expect(row.right - icon.right, 16);
    expect(icon.left - tester.getRect(find.text(value)).right, 8);
  });

  testWidgets('Ernährungsweise steht wie die anderen Auswahlzeilen rechts, bei großer Schrift darunter', (
    tester,
  ) async {
    final container = await _show(tester, const NutritionSettingsScreen(), size: const Size(393, 3000));
    final diet = container.read(coachSettingsProvider).nutrition.diet.label;
    final tile = find.widgetWithText(ListTile, 'Ernährungsweise');
    final icon = tester.getRect(find.descendant(of: tile, matching: find.byIcon(Icons.unfold_more)));
    expect(tester.getRect(tile).right - icon.right, 16);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    await tester.pumpAndSettle();
    expect(
      tester.getRect(find.text(diet)).top,
      greaterThanOrEqualTo(tester.getRect(find.text('Ernährungsweise')).bottom),
    );
    tester.view.physicalSize = const Size(360, 3000) * 3;
    await tester.pumpAndSettle();
    expect(_brokenWords(tester), isNot(contains('Ernährungsweise')));
  });

  testWidgets('Einstellungen „Laufen“ bei großer Schrift: kein Wort bricht in der Mitte um', (tester) async {
    await _show(tester, const EnduranceSettingsScreen(sport: TrainingSport.run), size: const Size(360, 3000), scale: 2);
    expect(_brokenWords(tester), isEmpty);
  });
}
