import 'dart:async';

import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/settings/lock_screen_settings.dart';
import 'package:aironludi/features/settings/notification_settings_screen.dart';
import 'package:aironludi/features/settings/nutrition_settings_screen.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../app_test.dart' show app;

void main() {
  const texts = <(String, Widget, String, String)>[
    (
      'Mitteilungen',
      NotificationSettingsScreen(),
      'Zur gewohnten Zeit steht die Erinnerung auf dem Sperrbildschirm statt als Mitteilung',
      'Zur gewohnten Zeit kommt eine Mitteilung',
    ),
    (
      'Ernährung',
      NutritionSettingsScreen(),
      'Farbig und in voller Breite: Serie und je Mahlzeit ein Ring',
      'Als dauerhafte, lautlose Mitteilung: Serie',
    ),
    (
      'Sperrbildschirm',
      LockScreenSettingsScreen(),
      'Statt einer Mitteilung zeigt „Mahlzeiten heute“ die nächste Mahlzeit',
      'Mitteilungen für Mahlzeiten kommen deshalb weiter zur gewohnten Zeit',
    ),
    (
      'Sperrbildschirm, Schalter',
      LockScreenSettingsScreen(),
      'Auf dem Sperrbildschirm statt als Mitteilung',
      'Nächste Mahlzeit auch auf dem Sperrbildschirm',
    ),
  ];
  for (final iphone in [true, false]) {
    for (final (name, screen, iphoneText, androidText) in texts) {
      testWidgets('$name: Text zur Daueranzeige der Mahlzeiten ${iphone ? 'auf dem iPhone' : 'auf Android'}', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(1170, 12000);
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);
        final root = await tester.runAsync(() async {
          final root = await app(
            onboarded: true,
            overrides: [mealsReplaceNotificationsProvider.overrideWithValue(iphone)],
          ) as UncontrolledProviderScope;
          final store = root.container.read(settingsStoreProvider);
          await store.setBool(SettingsKeys.mealsLiveActivity, true);
          await store.setBool(SettingsKeys.mealsLiveReminders, true);
          return root;
        });
        await tester.pumpWidget(root!);
        await tester.pumpAndSettle();
        unawaited(
          Navigator.of(tester.element(find.byType(LiquidTabBar))).push(MaterialPageRoute<void>(builder: (_) => screen)),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining(iphoneText), iphone ? findsOneWidget : findsNothing);
        expect(find.textContaining(androidText), iphone ? findsNothing : findsOneWidget);
      });
    }
  }
}
