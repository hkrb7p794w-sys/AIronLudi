// Anmelden mit Apple und Google (Store-Ausgabe): Auswahl, Benutzername beim ersten Mal, Fehler, Löschen ohne Passwort.
import 'dart:convert';

import 'package:aironludi/app/edition.dart';
import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/account/account_views.dart';
import 'package:aironludi/features/account/sso_screen.dart';
import 'package:aironludi/services/account/account_service.dart';
import 'package:aironludi/services/account/sso_sign_in.dart';
import 'package:aironludi/services/http/http_transport.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/services/store/subscription_service.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:aironludi/ui/sso_button.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../app_test.dart' show app;
import '../support/fake_store.dart';

const _server = 'https://konto.example';
const _account = {'id': 'a1', 'username': 'lena.mueller', 'displayName': 'Lena Müller', 'isAdmin': false};

final class _FakeSso implements SsoSignIn {
  SsoCredential? answer = const SsoCredential(
    provider: SsoProvider.apple,
    idToken: 'a.b.c',
    nonce: 'zufall',
    displayName: 'Lena Müller',
    authorizationCode: 'einmal',
  );
  Object? error;

  @override
  Set<SsoProvider> providers = {SsoProvider.apple, SsoProvider.google};

  @override
  String get server => _server;

  @override
  Future<SsoCredential?> signIn(SsoProvider provider) async {
    if (error case final error?) throw error;
    return answer;
  }
}

/// Feste Schritte mit echter Zeit: Die Einstellungen schreiben über die Datenbank, das läuft nicht in der Testuhr.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 150));
  }
}

void main() {
  setUpAll(() => initializeDateFormatting('de_DE'));

  late _FakeSso sso;
  late (int, Object) Function(String path, Map<String, Object?> body) worker;
  final sent = <(String, Map<String, Object?>)>[];

  Future<ProviderContainer> start(
    WidgetTester tester, {
    AppEdition edition = AppEdition.store,
    bool storeTest = false,
  }) async {
    sent.clear();
    tester.view.physicalSize = const Size(1170, 6000);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final transport = FakeHttpTransport((request) {
      final path = request.url.path;
      if (!path.startsWith('/v1/account/')) return HttpResponse(404, utf8.encode('{"error": "x"}'));
      final raw = request.body;
      final body = raw == null || raw.isEmpty
          ? <String, Object?>{}
          : jsonDecode(utf8.decode(raw)) as Map<String, Object?>;
      sent.add((path, body));
      final (status, answer) = worker(path, body);
      return HttpResponse(status, utf8.encode(jsonEncode(answer)));
    });
    final scope = await tester.runAsync(
      () => app(
        onboarded: true,
        overrides: [
          editionProvider.overrideWithValue(edition),
          appStoreProvider.overrideWith((ref) => FakeStore()),
          storeTestProvider.overrideWithValue(storeTest),
          if (edition == AppEdition.store) ssoSignInProvider.overrideWithValue(sso),
          workerTransportProvider.overrideWithValue(transport),
        ],
      ),
    );
    await tester.pumpWidget(scope!);
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(LiquidTabBar), matching: find.text('Ich')));
    await tester.pumpAndSettle();
    return ProviderScope.containerOf(tester.element(find.byType(LiquidTabBar)));
  }

  setUp(() {
    sso = _FakeSso();
    worker = (path, body) => switch (path) {
      '/v1/account/sso' when !body.containsKey('username') => (404, {'error': 'Neu', 'code': 'sso_new'}),
      '/v1/account/sso' => (201, {'token': 's1.sitzung', 'account': _account}),
      '/v1/account/me' => (
        200,
        {
          'account': _account,
          'sessions': <Object?>[],
          'signIn': {
            'password': false,
            'providers': ['apple'],
          },
        },
      ),
      '/v1/account/invites' => (200, {'invites': <Object?>[]}),
      _ => (200, {'ok': true}),
    };
  });

  testWidgets('erstes Mal: Benutzername vorgeschlagen, Konto angelegt', (tester) async {
    final container = await start(tester);
    expect(find.text('Konto erstellen'), findsNothing);
    await tester.tap(find.text('Anmelden oder Konto erstellen'));
    await settle(tester);
    expect(find.byType(SsoButton), findsNWidgets(2));
    expect(find.text('Passwort'), findsNothing);

    await tester.tap(find.text('Mit Apple anmelden'));
    await settle(tester);
    expect(find.text('lena.mueller'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Benutzername'), 'ab');
    await tester.pump();
    ListTile create() => tester.widget(find.widgetWithText(ListTile, 'Konto erstellen'));
    expect(create().enabled, isFalse);
    await tester.enterText(find.widgetWithText(TextField, 'Benutzername'), 'Lena.Mueller');
    await tester.pump();
    await tester.tap(find.widgetWithText(ListTile, 'Konto erstellen'));
    await settle(tester);

    expect(find.byType(SsoScreen), findsNothing);
    final account = container.read(accountServiceProvider);
    expect(account.isSignedIn, isTrue);
    expect(account.hasPassword, isFalse);
    expect(account.workerURL, _server);
    final (path, body) = sent.lastWhere((call) => call.$2.containsKey('username'));
    expect(path, '/v1/account/sso');
    expect(body, containsPair('username', 'lena.mueller'));
    expect(body.keys, unorderedEquals(['provider', 'idToken', 'nonce', 'username', 'displayName', 'device']));
  });

  testWidgets('bekanntes Konto: sofort angemeldet, auch nach einem Neustart ohne Passwort', (tester) async {
    final normal = worker;
    worker = (path, body) =>
        path == '/v1/account/sso' ? (200, {'token': 's1.sitzung', 'account': _account}) : normal(path, body);
    final container = await start(tester);
    await tester.tap(find.text('Anmelden oder Konto erstellen'));
    await settle(tester);
    await tester.tap(find.text('Mit Google anmelden'));
    await settle(tester);
    expect(find.byType(SsoScreen), findsNothing);
    expect(find.text('@lena.mueller'), findsOneWidget);
    final restarted = AccountService(
      ai: container.read(aiClientProvider),
      settings: container.read(settingsStoreProvider),
    );
    expect(restarted.hasPassword, isFalse);
  });

  testWidgets('Abbruch bleibt still, Fehler stehen in Worten da, abgelaufene Anmeldung führt zurück', (tester) async {
    await start(tester);
    await tester.tap(find.text('Anmelden oder Konto erstellen'));
    await settle(tester);
    final answer = sso.answer;
    sso.answer = null;
    await tester.tap(find.text('Mit Apple anmelden'));
    await settle(tester);
    expect(find.byType(SsoButton), findsNWidgets(2));
    expect(sent.where((call) => call.$1 == '/v1/account/sso'), isEmpty);

    sso.error = const SsoException('Hat nicht geklappt.');
    await tester.tap(find.text('Mit Apple anmelden'));
    await settle(tester);
    expect(find.text('Hat nicht geklappt.'), findsOneWidget);

    sso
      ..error = null
      ..answer = answer;
    await tester.tap(find.text('Mit Apple anmelden'));
    await settle(tester);
    expect(find.text('Hat nicht geklappt.'), findsNothing);
    worker = (_, _) => (409, {'error': 'Dieser Benutzername ist schon vergeben.', 'code': 'username_taken'});
    await tester.tap(find.widgetWithText(ListTile, 'Konto erstellen'));
    await settle(tester);
    expect(find.text('Dieser Benutzername ist schon vergeben.'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Benutzername'), findsOneWidget);
    worker = (_, _) => (401, {'error': 'Die Anmeldung ist abgelaufen.', 'code': 'sso_expired'});
    await tester.tap(find.widgetWithText(ListTile, 'Konto erstellen'));
    await settle(tester);
    expect(find.text('Die Anmeldung ist abgelaufen.'), findsOneWidget);
    expect(find.byType(SsoButton), findsNWidgets(2));
  });

  testWidgets('Löschen bestätigt der Anbieter statt eines Passworts', (tester) async {
    final container = await start(tester);
    await tester.tap(find.text('Anmelden oder Konto erstellen'));
    await settle(tester);
    await tester.tap(find.text('Mit Apple anmelden'));
    await settle(tester);
    await tester.tap(find.widgetWithText(ListTile, 'Konto erstellen'));
    await settle(tester);
    await tester.tap(find.text('@lena.mueller'));
    await settle(tester);
    expect(find.byType(AccountDetailScreen), findsOneWidget);
    expect(find.text('Passwort ändern'), findsNothing);
    expect(find.text('Neue Einladung erstellen'), findsNothing);
    await tester.tap(find.text('Konto löschen'));
    await settle(tester);
    expect(find.textContaining('noch einmal mit Apple an'), findsOneWidget);
    await tester.tap(find.text('Endgültig löschen'));
    await settle(tester);
    final (_, body) = sent.singleWhere((call) => call.$1 == '/v1/account/delete');
    expect(body, {'provider': 'apple', 'idToken': 'a.b.c', 'nonce': 'zufall', 'authorizationCode': 'einmal'});
    expect(container.read(accountServiceProvider).isSignedIn, isFalse);
    expect(find.byType(AccountDetailScreen), findsNothing);
  });

  testWidgets('private App: Benutzername und Einladung wie bisher', (tester) async {
    await start(tester, edition: AppEdition.private);
    expect(find.text('Anmelden oder Konto erstellen'), findsNothing);
    await tester.tap(find.text('Anmelden'));
    await settle(tester);
    expect(find.byType(AccountAuthScreen), findsOneWidget);
  });

  testWidgets('Testversion der Store-Ausgabe: mit Benutzername anmelden und einladen wie privat', (tester) async {
    sso.providers = {};
    worker = (path, body) => switch (path) {
      '/v1/account/login' => (200, {'token': 's1.sitzung', 'account': _account}),
      '/v1/account/me' => (200, {'account': _account, 'sessions': <Object?>[]}),
      '/v1/account/invites' => (200, {'invites': <Object?>[]}),
      _ => (200, {'ok': true}),
    };
    final container = await start(tester, storeTest: true);
    await tester.tap(find.text('Anmelden'));
    await settle(tester);
    expect(find.byType(AccountAuthScreen), findsOneWidget);
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), _server);
    await tester.enterText(fields.at(1), 'lena.mueller');
    await tester.enterText(fields.at(2), 'ein-langes-passwort');
    await tester.pump();
    await tester.tap(find.widgetWithText(ListTile, 'Anmelden').last);
    await settle(tester);
    expect(container.read(accountServiceProvider).isSignedIn, isTrue);
    await tester.tap(find.text('Lena Müller'));
    await settle(tester);
    expect(find.text('Neue Einladung erstellen'), findsOneWidget);
  });

  testWidgets('Knöpfe: groß genug und lesbar, hell und dunkel, mit großer Schrift', (tester) async {
    final handle = tester.ensureSemantics();
    for (final brightness in Brightness.values) {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: brightness),
          home: MediaQuery(
            data: const MediaQueryData(size: Size(320, 700), textScaler: TextScaler.linear(2)),
            child: Scaffold(
              body: Column(
                children: [for (final provider in SsoProvider.values) SsoButton(provider: provider, onPressed: () {})],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    }
    handle.dispose();
  });

  test('Anbieter nur in der Store-Ausgabe, mit Server und je Plattform vollständig', () {
    const full = SsoConfig(server: _server, apple: true, googleServerClientId: 'web', googleIosClientId: 'ios');
    Set<SsoProvider> of(SsoConfig config, TargetPlatform platform, [AppEdition edition = AppEdition.store]) =>
        config.providers(edition: edition, platform: platform);
    expect(of(full, TargetPlatform.iOS), {SsoProvider.apple, SsoProvider.google});
    expect(of(full, TargetPlatform.android), {SsoProvider.google});
    expect(of(full, TargetPlatform.iOS, AppEdition.private), isEmpty);
    expect(of(SsoConfig.fromBuild, TargetPlatform.iOS), isEmpty);
    expect(of(const SsoConfig(apple: true, googleServerClientId: 'web'), TargetPlatform.iOS), isEmpty);
    // Ohne iOS-Kennung würde die Google-Anmeldung dort abstürzen.
    expect(of(const SsoConfig(server: _server, googleServerClientId: 'web'), TargetPlatform.iOS), isEmpty);
  });

  test('Zufallszahl: jedes Mal neu, Hash wie im Worker', () {
    expect(PlatformSsoSignIn.newNonce(), isNot(PlatformSsoSignIn.newNonce()));
    expect(PlatformSsoSignIn.newNonce().length, greaterThanOrEqualTo(16));
    expect(PlatformSsoSignIn.nonceHash('abc'), 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad');
  });
}
