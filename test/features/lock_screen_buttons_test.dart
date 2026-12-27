// Ich › Sperrbildschirm: Anleitung zu den Knöpfen nur auf dem iPhone.
import 'package:aironludi/features/settings/lock_screen_settings.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../app_test.dart' show app;

void main() {
  testWidgets('Knöpfe zum Schnellstart: Anleitung auf dem iPhone, nicht auf Android', (tester) async {
    tester.view.physicalSize = const Size(1170, 7500);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(await tester.runAsync(() => app(onboarded: true)) as Widget);
    await tester.pumpAndSettle();
    final navigator = Navigator.of(tester.element(find.byType(LiquidTabBar)));
    for (final ios in [true, false]) {
      navigator.push(MaterialPageRoute<void>(builder: (_) => LockScreenSettingsScreen(ios: ios))).ignore();
      await tester.pumpAndSettle();
      expect(find.text('Statt Taschenlampe oder Kamera'), ios ? findsOneWidget : findsNothing);
      expect(find.text('Auf dem Sperrbildschirm statt als Mitteilung'), ios ? findsOneWidget : findsNothing);
      expect(find.text('Nächste Mahlzeit auch auf dem Sperrbildschirm'), ios ? findsNothing : findsOneWidget);
      expect(
        find.textContaining('Mitteilungen für Mahlzeiten kommen deshalb weiter'),
        ios ? findsNothing : findsOneWidget,
      );
      navigator.pop();
      await tester.pumpAndSettle();
    }
  });
}
