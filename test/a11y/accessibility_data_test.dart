// Barrierefreiheit mit Daten (Verbesserungen Punkt 10): dieselben Richtlinien wie `accessibility_test.dart`, aber mit
// den Demo-Daten des Prüfstands – Ringe, „Jetzt dran“, Mahlzeiten, „Erfassen“ und die Live-Einheit (Satz und Pause).
// Jeder Fall läuft hell und dunkel (Kontrast im Dunkelmodus war vorher ungeprüft).
import 'package:aironludi/features/gym/active_workout_screen.dart';
import 'package:aironludi/features/gym/gym_providers.dart';
import 'package:aironludi/services/demo/demo_seed.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../app_test.dart' show app;

/// App mit Demo-Daten in iPhone-Größe; die Daten liegen vor dem ersten Bild in der Datenbank.
Future<ProviderContainer> _demo(WidgetTester tester) async {
  tester.platformDispatcher.platformBrightnessTestValue = _brightness;
  addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final scope = await tester.runAsync(() async {
    final scope = await app(onboarded: true) as UncontrolledProviderScope;
    await seedDemo(scope.container);
    return scope;
  });
  await tester.pumpWidget(scope!);
  await _settle(tester);
  return scope.container;
}

Future<void> _settle(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
  await tester.pumpAndSettle();
}

Future<void> _tab(WidgetTester tester, String tab) async {
  await tester.tap(find.descendant(of: find.byType(LiquidTabBar), matching: find.text(tab)));
  await _settle(tester);
}

Future<void> _meetsGuidelines(WidgetTester tester) async {
  await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
  await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  await expectLater(tester, meetsGuideline(textContrastGuideline));
}

/// Erscheinungsbild des laufenden Falls (die App folgt dem System).
Brightness _brightness = Brightness.light;

void main() {
  for (final brightness in Brightness.values) {
    group(brightness == Brightness.dark ? 'dunkel' : 'hell', () {
      setUp(() => _brightness = brightness);
      _cases();
    });
  }
}

void _cases() {
  testWidgets('Heute mit Daten: Ringe, Jetzt dran, Ernährung heute', (tester) async {
    final handle = tester.ensureSemantics();
    await _demo(tester);
    expect(find.bySemanticsLabel(RegExp(r'^Erholung: ')), findsOneWidget);
    await _meetsGuidelines(tester);
    handle.dispose();
  });

  testWidgets('Ernährung mit Mahlzeiten', (tester) async {
    final handle = tester.ensureSemantics();
    await _demo(tester);
    await _tab(tester, 'Ernährung');
    await _meetsGuidelines(tester);
    handle.dispose();
  });

  testWidgets('Erfassen', (tester) async {
    final handle = tester.ensureSemantics();
    await _demo(tester);
    await _tab(tester, 'Ernährung');
    await tester.tap(find.byTooltip('Erfassen').first);
    await _settle(tester);
    await _meetsGuidelines(tester);
    handle.dispose();
  });

  testWidgets('Live-Einheit: Satz und Pause', (tester) async {
    // Statusleiste wie auf dem iPhone (47 pt). Ganz oben am Rand zählte auf dem Verlauf der weichgezeichnete Rand der
    // Prüfschrift als häufigste dunkle Farbe, also fälschlich als Hintergrund von „Beenden“.
    tester.view.padding = const FakeViewPadding(top: 47 * 3);
    final handle = tester.ensureSemantics();
    final container = await _demo(tester);
    // Wie im Alltag: Training › Gym › Freies Training, dann eine Übung.
    await _tab(tester, 'Training');
    await tester.scrollUntilVisible(find.text('Gym'), 200, scrollable: find.byType(Scrollable).first);
    // Nicht unter der schwebenden Tab-Leiste antippen.
    await tester.ensureVisible(find.text('Gym'));
    await _settle(tester);
    await tester.tap(find.text('Gym'));
    await _settle(tester);
    await tester.scrollUntilVisible(find.text('Freies Training'), 200, scrollable: find.byType(Scrollable).last);
    await tester.tap(find.text('Freies Training'));
    await tester.pumpAndSettle();
    expect(find.byType(ActiveWorkoutScreen), findsOneWidget);
    final gym = container.read(gymControllerProvider)..addExercise(ExerciseLibrary.byID['bankdruecken']!);
    await tester.pump();
    expect(find.text('Satz 1 von 3'), findsOneWidget);
    await _meetsGuidelines(tester);

    await tester.tap(find.text('Satz erledigt'));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Pause'), findsOneWidget);
    await _meetsGuidelines(tester);

    gym.cancelActive();
    await tester.pump(const Duration(milliseconds: 600));
    handle.dispose();
  });
}
