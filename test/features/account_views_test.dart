// Konto: Abschnitt in den Einstellungen, Anmeldefenster mit Prüfungen, Wiederherstellungscode, Einladungslink.
import 'dart:async';
import 'dart:convert';

import 'package:aironludi/app/deep_links.dart';
import 'package:aironludi/features/account/account_views.dart';
import 'package:aironludi/features/account/recovery_code_screen.dart';
import 'package:aironludi/features/settings/settings_screen.dart';
import 'package:aironludi/services/http/http_transport.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../app_test.dart' show app;
import '../support/inter_font.dart';

Future<ProviderContainer> _signedInDetail(WidgetTester tester, HttpTransport transport) async {
  final container = await _start(tester, overrides: [workerTransportProvider.overrideWithValue(transport)]);
  final account = container.read(accountServiceProvider);
  tester.view.physicalSize = const Size(1170, 9000);
  unawaited(
    account.useServer('https://coach.example.workers.dev').then((_) => account.login(username: 'lena', password: 'x')),
  );
  for (var step = 0; step < 20 && !account.isSignedIn; step++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await tester.pump(const Duration(milliseconds: 150));
  }
  expect(account.isSignedIn, isTrue);
  unawaited(
    Navigator.of(tester.element(find.byType(LiquidTabBar)))
        .push(MaterialPageRoute<void>(builder: (_) => const AccountDetailScreen())),
  );
  await tester.pumpAndSettle();
  return container;
}

HttpResponse _session() => HttpResponse(
  200,
  utf8.encode(
    '{"token": "s1.x", "account": {"id": "a1", "username": "lena", "displayName": "Lena", "isAdmin": false}, '
    '"sessions": [], "invites": []}',
  ),
);

Future<ProviderContainer> _start(WidgetTester tester, {List<Override> overrides = const []}) async {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(await tester.runAsync(() => app(onboarded: true, overrides: overrides)) as Widget);
  await tester.pumpAndSettle();
  return ProviderScope.containerOf(tester.element(find.byType(LiquidTabBar)));
}

void main() {
  setUpAll(() => initializeDateFormatting('de_DE'));

  test('Datum des Workers kurz', () {
    expect(AccountDetailScreen.shortDate('2026-11-28T09:30:00.000Z'), '28. Nov. 2026');
    expect(AccountDetailScreen.shortDate('kaputt'), 'kaputt');
  });

  testWidgets('Einstellungen: Konto erstellen mit Prüfungen', (tester) async {
    await _start(tester);
    // Einstellungen liegen im Reiter „Ich“ (vorher Zahnrad auf „Heute“).
    await tester.tap(find.descendant(of: find.byType(LiquidTabBar), matching: find.text('Ich')));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(find.text('KONTO'), findsOneWidget);
    await tester.tap(find.text('Konto erstellen'));
    await tester.pumpAndSettle();
    expect(find.byType(AccountAuthScreen), findsOneWidget);
    // Ohne gespeicherten Server: Feld für den Server.
    expect(find.text('SERVER'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Benutzername'), 'ab');
    await tester.enterText(find.widgetWithText(TextField, 'Passwort'), 'kurz');
    await tester.pump();
    expect(find.textContaining('Passwort'), findsWidgets);
    final submit = tester.widget<ListTile>(find.widgetWithText(ListTile, 'Konto erstellen').last);
    expect(submit.enabled, isFalse);
    await tester.tap(find.text('Anmelden').first);
    await tester.pumpAndSettle();
    expect(find.text('Anzeigename (z. B. Vorname)'), findsNothing);
  });

  testWidgets('Wiederherstellungscode erst nach Bestätigung schließen', (tester) async {
    var done = false;
    await tester.pumpWidget(
      MaterialApp(
        home: RecoveryCodeScreen(code: 'ABCD-EFGH-IJKL-MNOP', onDone: () => done = true),
      ),
    );
    await tester.tap(find.text('Fertig'));
    expect(done, isFalse);
    await tester.tap(find.text('Ich habe den Code sicher aufbewahrt'));
    await tester.pump();
    await tester.tap(find.text('Fertig'));
    expect(done, isTrue);
  });

  testWidgets('Einladungslink öffnet die Registrierung mit Code', (tester) async {
    final container = await _start(tester);
    container
        .read(incomingLinkProvider.notifier)
        .open(Uri.parse('coach://account?worker=https%3A%2F%2Fcoach.example.workers.dev&invite=ABCDE12345'));
    await tester.pumpAndSettle();
    expect(find.byType(AccountAuthScreen), findsOneWidget);
    expect(find.textContaining('Du wurdest eingeladen'), findsOneWidget);
    expect(find.text('ABCDE12345'), findsOneWidget);
    expect(container.read(incomingLinkProvider), isNull);
  });

  testWidgets('Überall abmelden ohne Netz: Meldung, Konto bleibt, erneut versuchen meldet ab', (tester) async {
    var offline = false;
    final transport = FakeHttpTransport((request) {
      if (offline) throw const HttpTransportException('Keine Verbindung zum Server.');
      return HttpResponse(
        200,
        utf8.encode(
          '{"token": "s1.x", "account": {"id": "a1", "username": "lena", "displayName": "Lena", "isAdmin": false}, '
          '"sessions": [], "invites": []}',
        ),
      );
    });
    final container = await _start(tester, overrides: [workerTransportProvider.overrideWithValue(transport)]);
    final account = container.read(accountServiceProvider);
    tester.view.physicalSize = const Size(1170, 9000);
    unawaited(
      account
          .useServer('https://coach.example.workers.dev')
          .then((_) => account.login(username: 'lena', password: 'x')),
    );
    for (var step = 0; step < 20 && !account.isSignedIn; step++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump(const Duration(milliseconds: 150));
    }
    expect(account.isSignedIn, isTrue);
    unawaited(
      Navigator.of(tester.element(find.byType(LiquidTabBar)))
          .push(MaterialPageRoute<void>(builder: (_) => const AccountDetailScreen())),
    );
    await tester.pumpAndSettle();
    offline = true;
    await tester.tap(find.text('Auf allen Geräten abmelden'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Überall abmelden'));
    await tester.pumpAndSettle();
    expect(find.byType(AccountDetailScreen), findsOneWidget);
    expect(account.isSignedIn, isTrue);
    expect(find.text('Nicht überall abgemeldet'), findsOneWidget);
    offline = false;
    await tester.tap(find.text('Erneut versuchen'));
    await tester.pumpAndSettle();
    expect(account.isSignedIn, isFalse);
    expect(find.byType(AccountDetailScreen), findsNothing);
  });

  testWidgets('Konto löschen ohne Netz: Der Fehler steht da, nichts wirft', (tester) async {
    var offline = false;
    final transport = FakeHttpTransport((request) {
      if (offline) throw const HttpTransportException('Keine Verbindung zum Server.');
      return _session();
    });
    final container = await _signedInDetail(tester, transport);
    offline = true;
    await tester.tap(find.text('Konto löschen'));
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(1080, 1920);
    tester.view.viewInsets = const FakeViewPadding(bottom: 900);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    tester.view.resetViewInsets();
    tester.platformDispatcher.clearTextScaleFactorTestValue();
    tester.view.physicalSize = const Size(1170, 9000);
    await tester.pumpAndSettle();
    await tester.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), 'geheim');
    await tester.tap(find.text('Endgültig löschen'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.textContaining('Keine Verbindung zum Server.'), findsOneWidget);
    expect(container.read(accountServiceProvider).isSignedIn, isTrue);
  });

  testWidgets('Überall abmelden: Während der Anfrage dreht sich ein kleiner Kreis in der Zeile', (tester) async {
    Completer<void>? gate;
    final transport = FakeHttpTransport((request) async {
      await gate?.future;
      return _session();
    });
    await _signedInDetail(tester, transport);
    gate = Completer<void>();
    await tester.tap(find.text('Auf allen Geräten abmelden'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Überall abmelden'));
    await tester.pump(const Duration(milliseconds: 500));
    final row = find.widgetWithText(ListTile, 'Auf allen Geräten abmelden');
    expect(find.descendant(of: row, matching: find.byType(CircularProgressIndicator)), findsOneWidget);
    gate.complete();
    await tester.pumpAndSettle();
  });

  for (final scale in [1.3, 2.0]) {
    testWidgets('Registrieren bei Schrift $scale auf schmalem Gerät: nichts abgeschnitten', (tester) async {
      await loadInter();
      tester.view.physicalSize = const Size(1080, 6000);
      tester.view.devicePixelRatio = 3;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      await tester.pumpWidget(await tester.runAsync(() => app(onboarded: true)) as Widget);
      await tester.pumpAndSettle();
      unawaited(
        Navigator.of(
          tester.element(find.byType(LiquidTabBar)),
        ).push(MaterialPageRoute<void>(builder: (_) => const AccountAuthScreen(initialMode: AccountAuthMode.register))),
      );
      await tester.pumpAndSettle();
      final cut = [
        for (final paragraph in tester.renderObjectList<RenderParagraph>(
          find.descendant(of: find.byType(AccountAuthScreen), matching: find.byType(RichText)),
        ))
          if (paragraph.didExceedMaxLines) paragraph.text.toPlainText(),
      ];
      expect(cut, isEmpty);
      final label = find.text('Anzeigename (z. B. Vorname)');
      final field = find.ancestor(of: label, matching: find.byType(MergeSemantics)).first;
      final input = find.descendant(of: field, matching: find.byType(TextField));
      expect(tester.getRect(input).top, greaterThanOrEqualTo(tester.getRect(label).bottom));
      expect(tester.widget<TextField>(input).decoration!.filled, isNot(true));
    });
  }
}
