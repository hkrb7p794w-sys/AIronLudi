// Textknöpfe der Navigationsleiste („Sichern“, „Abbrechen“) stehen ohne Glas auf den Lichtflecken des Hintergrunds:
// Kontrast ≥ 4,5 : 1, hell und dunkel (docs/decisions.md, „Kontrast der Textknöpfe in der Navigationsleiste“).
import 'dart:math' as math;

import 'package:aironludi/app/theme.dart';
import 'package:aironludi/features/ai/prompt_library_screen.dart';
import 'package:aironludi/features/endurance/endurance_screens.dart';
import 'package:aironludi/features/plan/my_week_screen.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../app_test.dart' show app;
import '../support/inter_font.dart';

double _contrast(Color a, Color b) {
  final first = a.computeLuminance(), second = b.computeLuminance();
  return (math.max(first, second) + 0.05) / (math.min(first, second) + 0.05);
}

void main() {
  setUpAll(loadInter);

  test('Textknöpfe und Leiste: ≥ 4,5 : 1 auf jedem Lichtfleck, in jedem Design', () {
    for (final design in AppDesign.values) {
      for (final theme in [AppTheme.light(design), AppTheme.dark(design)]) {
        final liquid = theme.extension<LiquidTheme>()!;
        final colors = [
          theme.textButtonTheme.style!.foregroundColor!.resolve({})!,
          theme.iconButtonTheme.style!.foregroundColor!.resolve({})!,
          theme.appBarTheme.foregroundColor!,
        ];
        for (final base in [liquid.base, liquid.baseEnd]) {
          for (final glow in liquid.glows) {
            final ground = Color.alphaBlend(glow.color, base);
            for (final color in colors) {
              expect(_contrast(color, ground), greaterThanOrEqualTo(4.5), reason: '$design ${theme.brightness} $glow');
            }
          }
        }
      }
    }
  });

  final screens = <String, Widget Function()>{
    'Prompt': () => PromptEditor(template: PromptLibrary.builtIn.first),
    'Schwellen': () => const ThresholdsScreen(initial: AthleteThresholds()),
    'Ausdauerplan': () => const EndurancePlanSetupScreen(),
    'Aktivität nachtragen': () => const ManualActivityScreen(),
  };
  for (final brightness in Brightness.values) {
    for (final MapEntry(key: name, value: screen) in screens.entries) {
      testWidgets('$name (${brightness.name}): Kontrast', (tester) async {
        tester.view.physicalSize = const Size(1170, 2532);
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);
        tester.platformDispatcher.platformBrightnessTestValue = brightness;
        addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
        final handle = tester.ensureSemantics();
        await tester.pumpWidget(await tester.runAsync(() => app(onboarded: true)) as Widget);
        await tester.pumpAndSettle();
        Navigator.of(tester.element(find.byType(LiquidTabBar))).push(MaterialPageRoute<void>(builder: (_) => screen()));
        await tester.pumpAndSettle();
        expect(find.descendant(of: find.byType(AppBar), matching: find.byType(TextButton)), findsWidgets);
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        handle.dispose();
      });
    }
  }
}
