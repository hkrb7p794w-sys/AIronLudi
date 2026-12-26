// Nur Store-Ausgabe: Bitte um ein Update (`GET /v1/app/store`) und um eine Bewertung.
import 'dart:convert';

import 'package:aironludi/data/db/database.dart';
import 'package:aironludi/data/secure/secret_store.dart';
import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/services/ai/ai_client.dart';
import 'package:aironludi/services/http/http_transport.dart';
import 'package:aironludi/services/store/review_service.dart';
import 'package:aironludi/services/update/store_version_service.dart';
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
  });

  test('Bewertung: nach der fünften Einheit einmal, nie in der privaten App oder Demo', () async {
    var asked = 0;
    ReviewService service({bool enabled = true}) =>
        ReviewService(settings: settings, enabled: enabled, ask: () async => asked++, clock: () => now);
    for (var i = 0; i < 6; i++) {
      await service(enabled: false).workoutFinished();
    }
    expect(asked, 0);
    for (var i = 0; i < 8; i++) {
      await service().workoutFinished();
    }
    expect(asked, 1);
    await settings.setBool(SettingsKeys.demo, true);
    now = now.add(const Duration(days: 200));
    await service().workoutFinished();
    expect(asked, 1);
    await settings.setBool(SettingsKeys.demo, false);
    await service().workoutFinished();
    expect(asked, 2);
  });
}
