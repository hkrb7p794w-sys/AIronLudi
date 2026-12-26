// Nur Store-Ausgabe: Bitte um ein Update (`GET /v1/app/store`) und um eine Bewertung.
import 'dart:convert';

import 'package:aironludi/data/db/database.dart';
import 'package:aironludi/data/secure/secret_store.dart';
import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/services/ai/ai_client.dart';
import 'package:aironludi/services/http/http_transport.dart';
import 'package:aironludi/services/store/review_service.dart';
import 'package:aironludi/services/update/store_version_service.dart';
import 'package:coach_core/coach_core.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late CoachDatabase db;
  late SettingsStore settings;
  late DateTime now;

  setUp(() async {
    db = CoachDatabase(NativeDatabase.memory());
    settings = await SettingsStore.open(db);
    now = DateTime.utc(2027, 3, 1, 8);
  });

  tearDown(() async {
    await settings.close();
    await db.close();
  });

  group('Update', () {
    var minBuild = 0;
    var requests = 0;

    Future<StoreVersionService> service({int? installed = 40, bool enabled = true, bool isIOS = true}) async {
      requests = 0;
      final ai = AIClient(
        secrets: Secrets.memory(),
        settings: settings,
        transport: FakeHttpTransport((_) {
          requests++;
          return HttpResponse(
            200,
            utf8.encode('{"minBuild": $minBuild, "ios": "https://apps.apple.com/app/id1", "android": ""}'),
          );
        }),
      );
      await ai.configure(url: 'https://coach-ai.example.workers.dev', token: 'gast-token');
      return StoreVersionService(
        ai: ai,
        settings: settings,
        installedBuild: () async => installed,
        enabled: enabled,
        isIOS: isIOS,
        clock: () => now,
      );
    }

    test('nur eine zu alte Version bittet um ein Update, auch nach einem Neustart gleich wieder', () async {
      minBuild = 40;
      final current = await service();
      await current.check();
      expect(current.requiredUpdate, isNull);
      await current.check();
      expect(requests, 1, reason: 'höchstens einmal am Tag');

      minBuild = 41;
      now = now.add(StoreVersionService.interval);
      for (var start = 0; start < 2; start++) {
        final old = await service();
        await old.check();
        expect(old.requiredUpdate, Uri.parse('https://apps.apple.com/app/id1'));
      }
    });

    test('ohne Seite im Store, ohne Build-Nummer und in der privaten App kein Hinweis', () async {
      minBuild = 99;
      for (final service in [
        await service(isIOS: false),
        await service(installed: null),
        await service(enabled: false),
      ]) {
        await service.check();
        expect(service.requiredUpdate, isNull);
      }
    });

    test('fragt auch ohne Konto beim festen Server, ohne Token', () async {
      final sent = <HttpRequest>[];
      final service = StoreVersionService(
        ai: AIClient(
          secrets: Secrets.memory(),
          settings: settings,
          transport: FakeHttpTransport((request) {
            sent.add(request);
            return HttpResponse(200, utf8.encode('{"minBuild": 41, "ios": "https://apps.apple.com/app/id1"}'));
          }),
        ),
        settings: settings,
        installedBuild: () async => 40,
        enabled: true,
        server: 'https://store.example.dev',
        isIOS: true,
        clock: () => now,
      );
      await service.check();
      expect('${sent.single.url}', 'https://store.example.dev/v1/app/store');
      expect(sent.single.headers.keys.map((key) => key.toLowerCase()), isNot(contains('authorization')));
      expect(service.requiredUpdate, isNotNull);
    });
  });

  group('Bewertung', () {
    var asked = 0;
    DateTime? lastError;
    setUp(() {
      asked = 0;
      lastError = null;
    });
    ReviewService service({bool enabled = true, bool isIOS = false, String id = ''}) => ReviewService(
      settings: settings,
      enabled: enabled,
      lastError: () => lastError,
      ask: () async => asked++,
      open: () async {},
      clock: () => now,
      isIOS: isIOS,
      appStoreID: id,
    );
    Future<void> workouts(int count) async {
      for (var i = 0; i < count; i++) {
        await service().succeeded(ReviewMoment.workout);
      }
    }

    test('erst nach fünf Punkten und einer Woche, dann 120 Tage Ruhe und wieder fünf Punkte', () async {
      await workouts(8);
      expect(asked, 0, reason: 'erster Tag');
      now = now.add(const Duration(days: 7));
      await workouts(1);
      expect(asked, 1);
      now = now.add(const Duration(days: 119));
      await workouts(6);
      expect(asked, 1);
      now = now.add(const Duration(days: 1));
      await workouts(1);
      expect(asked, 2);
      now = now.add(const Duration(days: 130));
      await workouts(4);
      expect(asked, 2, reason: 'Punkte zählen neu');
    });

    test('Ernährungstag zählt einmal am Tag, Trophäe doppelt', () async {
      for (var i = 0; i < 5; i++) {
        await service().succeeded(ReviewMoment.foodDay);
      }
      now = now.add(const Duration(days: 8));
      await service().succeeded(ReviewMoment.trophy);
      expect(asked, 0);
      await service().succeeded(ReviewMoment.trophy);
      expect(asked, 1);
    });

    test('nie in der privaten App, in der Demo oder kurz nach einem Fehler', () async {
      await workouts(5);
      now = now.add(const Duration(days: 10));
      await service(enabled: false).succeeded(ReviewMoment.workout);
      await settings.setBool(SettingsKeys.demo, true);
      await workouts(1);
      await settings.setBool(SettingsKeys.demo, false);
      lastError = now.subtract(const Duration(hours: 5));
      await workouts(1);
      expect(asked, 0);
      now = now.add(const Duration(days: 2));
      await workouts(1);
      expect(asked, 1);
    });

    test('Eintrag unter Ich: iPhone erst mit Store-Nummer; danach keine Bitte mehr', () async {
      expect(service().canOpenStore, isTrue);
      expect(service(enabled: false).canOpenStore, isFalse);
      expect(service(isIOS: true).canOpenStore, isFalse);
      expect(service(isIOS: true, id: '123').canOpenStore, isTrue);
      await workouts(4);
      expect(await service().openStore(), isTrue);
      now = now.add(const Duration(days: 20));
      await workouts(6);
      expect(asked, 0);
    });
  });
}
