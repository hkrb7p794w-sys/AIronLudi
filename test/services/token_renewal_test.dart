import 'dart:convert';

import 'package:aironludi/data/db/database.dart';
import 'package:aironludi/data/repositories/metrics_repository.dart';
import 'package:aironludi/data/secure/secret_store.dart';
import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/services/ai/ai_client.dart';
import 'package:aironludi/services/garmin/garmin_connect_session.dart';
import 'package:aironludi/services/http/http_transport.dart';
import 'package:aironludi/services/whoop/whoop_service.dart';
import 'package:coach_core/coach_core.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

/// Vordergrund und Hintergrundabruf bzw. Siri laufen mit eigenem Speicher ([Secrets]) auf demselben Schlüsselbund. Die
/// Server hier machen das Refresh-Token mit jeder Erneuerung ungültig (wie WHOOP).
void main() {
  late CoachDatabase db;
  late SettingsStore settings;
  late InMemorySecretStore keychain;
  late DateTime now;
  late String valid;
  late int renewals;

  HttpResponse json(Object value, {int status = 200}) => HttpResponse(status, utf8.encode(jsonEncode(value)));

  setUp(() async {
    db = CoachDatabase(NativeDatabase.memory());
    settings = await SettingsStore.open(db);
    now = DateTime.utc(2026, 11, 14, 8);
    valid = 'r0';
    renewals = 0;
  });

  tearDown(() async {
    await settings.close();
    await db.close();
  });

  HttpResponse renew(String? refreshToken) {
    if (refreshToken != valid) return json({'error': 'invalid_grant'}, status: 400);
    renewals++;
    valid = 'r$renewals';
    return json({'access_token': 'a$renewals', 'refresh_token': valid, 'expires_in': 3600});
  }

  group('WHOOP', () {
    setUp(() async {
      await settings.setString(AIClient.urlKey, 'https://coach.example.workers.dev');
      keychain = InMemorySecretStore({
        SecretKey.aiAppToken: 'app',
        SecretKey.whoopToken: jsonEncode(
          WhoopToken(accessToken: 'a0', refreshToken: 'r0', expiresAt: now.add(const Duration(minutes: 30))).toJson(),
        ),
      });
    });

    Future<WhoopService> open() async {
      final secrets = await Secrets.load(keychain);
      return WhoopService(
        secrets: secrets,
        settings: settings,
        activities: ActivityRepository(db),
        clock: () => now,
        ai: AIClient(
          secrets: secrets,
          settings: settings,
          transport: FakeHttpTransport(
            (request) => renew((jsonDecode(utf8.decode(request.body!)) as Map)['refresh_token'] as String?),
          ),
        ),
        transport: FakeHttpTransport((_) => json({'records': <Object>[]})),
      );
    }

    test('nach einer Erneuerung im Hintergrund bleibt die App verbunden', () async {
      final foreground = await open();
      now = now.add(const Duration(hours: 2));
      await (await open()).sync();
      expect(renewals, 1);

      // Das neue Token gilt noch: übernehmen, nicht erneuern.
      await foreground.sync();
      expect(renewals, 1);
      expect(foreground.isConnected, isTrue);

      // Auch dieses ist inzwischen abgelaufen: mit dem neuen Refresh-Token erneuern.
      final other = await open();
      now = now.add(const Duration(hours: 2));
      await other.sync();
      now = now.add(const Duration(hours: 2));
      await foreground.sync();
      expect(renewals, 3);
      expect(foreground.isConnected, isTrue);
      expect(await keychain.read(SecretKey.whoopToken), contains('a3'));
    });

    test('wirklich abgelaufen: Zugang wird vergessen', () async {
      final service = await open();
      now = now.add(const Duration(hours: 2));
      valid = 'widerrufen';
      await expectLater(service.refreshProfile(), throwsA(isA<WhoopError>()));
      expect(service.isConnected, isFalse);
      expect(await keychain.read(SecretKey.whoopToken), isNull);
    });
  });

  group('Garmin', () {
    HttpResponse? override;

    setUp(() {
      override = null;
      keychain = InMemorySecretStore({
        SecretKey.garminConnectToken: jsonEncode(
          ConnectToken(
            accessToken: 'a0',
            refreshToken: 'r0',
            clientID: 'X',
            expiresAt: now.subtract(const Duration(minutes: 1)),
          ).toJson(),
        ),
      });
    });

    Future<GarminConnectSession> open() async => GarminConnectSession(
      secrets: await Secrets.load(keychain),
      settings: settings,
      clock: () => now,
      pause: () async {},
      makeTransport: ({bool cookies = false}) => FakeHttpTransport(
        (request) => override ?? renew(Uri.splitQueryString(utf8.decode(request.body!))['refresh_token']),
      ),
    );

    test('gleichzeitige Abrufe erneuern nur einmal', () async {
      final session = await open();
      final tokens = await Future.wait([session.validToken(), session.validToken(), session.validToken()]);
      expect(tokens.map((token) => token.accessToken), everyElement('a1'));
      expect(renewals, 1);
      expect(session.isLoggedIn, isTrue);
    });

    test('nach einer Erneuerung im Hintergrund bleibt die App angemeldet', () async {
      final foreground = await open();
      await (await open()).validToken();
      expect((await foreground.validToken()).accessToken, 'a1');
      expect(renewals, 1);
    });

    test('Abruflimit und Serverfehler melden nicht ab', () async {
      final session = await open();
      for (final status in [429, 503]) {
        override = HttpResponse(status, utf8.encode(''));
        await expectLater(session.validToken(), throwsA(isA<GarminAPIError>()));
        expect(session.isLoggedIn, isTrue);
      }
      override = null;
      expect((await session.validToken()).accessToken, 'a1');
    });

    test('abgelehntes Token: abgemeldet', () async {
      final session = await open();
      valid = 'widerrufen';
      await expectLater(session.validToken(), throwsA(GarminConnectError.needsLogin));
      expect(session.isLoggedIn, isFalse);
    });
  });
}
