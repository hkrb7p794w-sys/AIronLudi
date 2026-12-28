import 'dart:async';

import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/settings/data_sources_screen.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../app_test.dart' show app;

void main() {
  setUpAll(() => initializeDateFormatting('de_DE'));

  Future<ProviderContainer> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(await tester.runAsync(() => app(onboarded: true)) as Widget);
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(tester.element(find.byType(LiquidTabBar)));
    container.read(healthImportServiceProvider).isEnabled = true;
    unawaited(
      Navigator.of(tester.element(find.byType(LiquidTabBar)))
          .push(MaterialPageRoute<void>(builder: (_) => const DataSourcesScreen())),
    );
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
    return container;
  }

  Future<void> wait(WidgetTester tester) async {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pumpAndSettle();
  }

  Future<void> tapFetch(WidgetTester tester) async {
    await tester.scrollUntilVisible(find.text('Jetzt alle abrufen'), 200, scrollable: find.byType(Scrollable).last);
    await tester.ensureVisible(find.text('Jetzt alle abrufen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Jetzt alle abrufen'));
  }

  ListTile button(WidgetTester tester) =>
      tester.widget(find.ancestor(of: find.text('Jetzt alle abrufen'), matching: find.byType(ListTile)));

  testWidgets('Wirft „Jetzt alle abrufen“, ist der Knopf bedienbar und die Meldung steht darunter', (tester) async {
    final container = await open(tester);
    final db = container.read(databaseProvider);
    Future<void> sql(String statement) async {
      unawaited(db.customStatement(statement));
      await tester.pumpAndSettle();
    }

    await sql('ALTER TABLE activity_records RENAME TO weg');
    await tapFetch(tester);
    await wait(tester);
    expect(button(tester).enabled, isTrue);
    expect(find.text('Abruf abgebrochen'), findsOneWidget);
    expect(find.textContaining('Tippe auf „Jetzt alle abrufen“'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Abruf abgebrochen')).dy,
      greaterThan(tester.getTopLeft(find.text('Jetzt alle abrufen')).dy),
    );

    await sql('ALTER TABLE weg RENAME TO activity_records');
    await tapFetch(tester);
    await wait(tester);
    expect(find.text('Abruf abgebrochen'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Schließen während des Abrufs löst keinen Fehler aus', (tester) async {
    await open(tester);
    await tapFetch(tester);
    Navigator.of(tester.element(find.byType(DataSourcesScreen))).pop();
    await tester.pumpAndSettle();
    await wait(tester);
    expect(find.byType(DataSourcesScreen), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
