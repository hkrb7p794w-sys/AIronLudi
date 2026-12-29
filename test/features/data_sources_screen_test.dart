import 'dart:async';

import 'package:aironludi/data/secure/secret_store.dart';
import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/settings/data_sources_screen.dart';
import 'package:aironludi/services/garmin/garmin_client.dart';
import 'package:aironludi/services/health/health_source.dart';
import 'package:aironludi/services/http/http_transport.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../app_test.dart' show app;

final class _PendingSource implements HealthSource {
  _PendingSource(this.isAvailable);

  @override
  final Future<bool> isAvailable;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUpAll(() => initializeDateFormatting('de_DE'));

  Future<ProviderContainer> open(WidgetTester tester, {List<Override> overrides = const []}) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(await tester.runAsync(() => app(onboarded: true, overrides: overrides)) as Widget);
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
    expect(find.textContaining('Beim Abrufen ist etwas schiefgegangen.'), findsOneWidget);
    expect(find.textContaining('SqliteException'), findsNothing);
    expect(find.textContaining('„Jetzt abrufen“'), findsNothing);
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

  testWidgets('Fehler einer einzelnen Quelle bleibt an der Quelle', (tester) async {
    final garmin = FakeHttpTransport((_) => HttpResponse(500, const []));
    final container = await open(
      tester,
      overrides: [
        garminClientProvider.overrideWith(
          (ref) => GarminClient(secrets: ref.watch(secretsProvider), transport: garmin),
        ),
      ],
    );
    unawaited(container.read(secretsProvider).set(SecretKey.garminAPIKey, 'key'));
    await tester.pumpAndSettle();
    await tapFetch(tester);
    await wait(tester);
    await tester.scrollUntilVisible(
      find.textContaining('Letzter Fehler: Garmin-Server-Fehler'),
      -200,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Abruf abgebrochen'), findsNothing);
    await tester.scrollUntilVisible(find.text('Jetzt alle abrufen'), 200, scrollable: find.byType(Scrollable).last);
    expect(button(tester).enabled, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Schließen während des Abrufs löst keinen Fehler aus', (tester) async {
    final available = Completer<bool>();
    await open(tester, overrides: [healthSourceProvider.overrideWithValue(_PendingSource(available.future))]);
    await tapFetch(tester);
    await tester.pump();
    Navigator.of(tester.element(find.byType(DataSourcesScreen))).pop();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(DataSourcesScreen), findsNothing);
    available.complete(false);
    await wait(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('„Letzter Fehler“ wird ganz gezeigt, nicht auf zwei Zeilen gekürzt', (tester) async {
    final container = await open(tester);
    final sources = container.read(appModelProvider).sources;
    unawaited(sources.recordFailure(DataProvider.appleHealth, error: 'Erlaube den Zugriff in den Einstellungen.'));
    await wait(tester);
    final row = find.textContaining('Letzter Fehler: ', skipOffstage: false);
    expect(tester.widget<Text>(row).maxLines, isNull);
  });

  testWidgets('früher gespeicherter Rohtext als letzter Fehler erscheint nicht', (tester) async {
    final container = await open(tester);
    final sources = container.read(appModelProvider).sources;
    unawaited(sources.recordFailure(DataProvider.appleHealth, error: 'SqliteException(1): no such table'));
    await wait(tester);
    expect(find.text('Letzter Fehler: Die Daten kamen nicht an.', skipOffstage: false), findsOneWidget);
    expect(find.textContaining('SqliteException', skipOffstage: false), findsNothing);
  });
}
