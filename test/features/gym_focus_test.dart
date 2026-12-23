import 'package:aironludi/features/gym/active_workout_screen.dart';
import 'package:aironludi/features/gym/gym_controller.dart';
import 'package:aironludi/features/gym/gym_providers.dart';
import 'package:aironludi/features/today/today_screen.dart';
import 'package:aironludi/ui/exercise_figure.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../app_test.dart' show app;
import '../support/inter_font.dart';

/// Fokus-Karte der Live-Einheit: Gewicht, Wiederholungen und „Satz erledigt“ sind ohne Scrollen bedienbar.
void main() {
  setUpAll(loadInter);

  Future<GymController> open(WidgetTester tester, Size size, FakeViewPadding insets) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = size
      ..padding = insets
      ..viewPadding = insets;
    addTearDown(tester.view.reset);
    final root = await tester.runAsync(() => app(onboarded: true)) as UncontrolledProviderScope;
    await tester.pumpWidget(root);
    await tester.pumpAndSettle();
    final gym = root.container.read(gymControllerProvider)
      ..startEmpty()
      // Langer Name über zwei Zeilen und hoher Kabelturm, wie auf dem Bild der Rückmeldung.
      ..addExercise(ExerciseLibrary.byID['rudern_kabel']!)
      ..addExercise(ExerciseLibrary.byID['bankdruecken']!);
    gym.active!.exercises.first.name = 'Enges Rudern am Kabel Sitzend';
    // Im Reiter öffnen: Die Reiterleiste bleibt sichtbar und nimmt Platz weg, wie auf dem Gerät.
    Navigator.of(tester.element(find.byType(TodayScreen)))
        .push(MaterialPageRoute<void>(builder: (_) => const ActiveWorkoutScreen()));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(LiquidTabBar).hitTestable(), findsOneWidget);
    return gym;
  }

  /// Unterkante der Eingabe gegen die Unterkante des Scrollbereichs.
  void expectVisible(WidgetTester tester) {
    final area = tester.getRect(
      find.descendant(of: find.byType(FocusCard), matching: find.byType(SingleChildScrollView)).first,
    );
    for (final icon in [Icons.remove, Icons.add]) {
      expect(find.byIcon(icon), findsNWidgets(2));
      for (var index = 0; index < 2; index++) {
        final button = tester.getRect(find.byIcon(icon).at(index)).inflate(12);
        expect(button.bottom, lessThanOrEqualTo(area.bottom), reason: '$icon unter dem Rand');
        expect(button.top, greaterThanOrEqualTo(area.top));
      }
    }
  }

  for (final (name, size, insets, motion) in const [
    ('iPhone 15', Size(393, 852), FakeViewPadding(top: 59, bottom: 34), true),
    ('iPhone SE', Size(375, 667), FakeViewPadding(top: 20), false),
    ('Android klein', Size(360, 640), FakeViewPadding(top: 24), false),
  ]) {
    testWidgets('$name: Eingabe ohne Scrollen, auch in der Pause', (tester) async {
      final gym = await open(tester, size, insets);
      expectVisible(tester);
      expect(find.text('Satz erledigt').hitTestable(), findsOneWidget);
      if (motion) {
        expect(tester.getSize(find.byType(ExerciseFigure)).height, greaterThan(110));
      }
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('Satz erledigt'));
      await tester.pump(const Duration(seconds: 1));
      expect(gym.restEndsAt, isNotNull);
      expectVisible(tester);
      expect(tester.takeException(), isNull);
      gym.cancelActive();
      await tester.pump();
    });
  }

  testWidgets('andere Übung gewählt: die Karte beginnt wieder oben', (tester) async {
    final gym = await open(tester, const Size(393, 852), const FakeViewPadding(top: 59, bottom: 34));
    await tester.drag(find.byType(FocusCard), const Offset(0, -300));
    await tester.pump();
    gym.focus(gym.active!.exercises.last.id);
    await tester.pump();
    await tester.pump();
    expectVisible(tester);
    gym.cancelActive();
    await tester.pump();
  });
}
