import 'package:aironludi/app/language.dart';
import 'package:aironludi/features/settings/settings_sections.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../app_test.dart' show app;

void main() {
  setUpAll(() async {
    await initializeDateFormatting('de_DE');
    await initializeDateFormatting(AppLanguage.english.locale);
  });
  tearDown(() => L10n.language = AppLanguage.german);

  Future<void> open(WidgetTester tester, {required bool offered}) async {
    tester.view.physicalSize = const Size(1170, 4000);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final scope = await tester.runAsync(
      () => app(onboarded: true, overrides: [offersEnglishProvider.overrideWithValue(offered)]),
    );
    await tester.pumpWidget(scope!);
    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.byType(LiquidTabBar))).push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(body: ListView(children: const [AppearanceSettingsSection()])),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('Umschalten wirkt sofort, auch auf const-Widgets, und zurück', (tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('de', 'DE');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    await open(tester, offered: true);
    expect(find.text('Dunkel'), findsOneWidget);
    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();
    expect(find.text('Dark'), findsOneWidget);
    expect(find.text('Dunkel'), findsNothing);
    expect(find.text('Same as device'), findsOneWidget);
    expect(Localizations.localeOf(tester.element(find.text('Dark'))), const Locale('en', 'GB'));
    await tester.tap(find.text('Deutsch'));
    await tester.pumpAndSettle();
    expect(find.text('Dunkel'), findsOneWidget);
  });

  testWidgets('Solange Englisch unvollständig ist: keine Auswahl und immer Deutsch', (tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('en', 'US');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    await open(tester, offered: false);
    expect(find.text('English'), findsNothing);
    expect(find.text('Dunkel'), findsOneWidget);
  });
}
