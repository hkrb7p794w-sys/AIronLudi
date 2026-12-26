import 'dart:convert';

import 'package:aironludi/data/db/database.dart';
import 'package:aironludi/data/repositories/gym_repository.dart';
import 'package:aironludi/data/repositories/meal_repository.dart';
import 'package:aironludi/data/repositories/metrics_repository.dart';
import 'package:aironludi/data/secure/secret_store.dart';
import 'package:aironludi/data/settings/coach_settings.dart';
import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/services/ai/ai_client.dart';
import 'package:aironludi/services/http/http_transport.dart';
import 'package:aironludi/services/store/usage_statistics_service.dart';
import 'package:coach_core/coach_core.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late CoachDatabase db;
  late SettingsStore store;
  late CoachSettings settings;
  late DateTime now;
  late List<HttpRequest> requests;
  late int status;

  setUp(() async {
    db = CoachDatabase(NativeDatabase.memory());
    store = await SettingsStore.open(db);
    now = DateTime(2027, 3, 1, 8);
    requests = [];
    status = 200;
    settings = CoachSettings(store, asksConsent: true, clock: () => now)
      ..grant(ConsentKind.health)
      ..profile = UserProfile(onboardingDone: true);
  });

  tearDown(() async {
    await store.close();
    await db.close();
  });

  Future<UsageStatisticsService> service({String server = 'https://store.example.dev', CoachSettings? custom}) async {
    final ai = AIClient(
      secrets: Secrets.memory(),
      settings: store,
      transport: FakeHttpTransport((request) {
        requests.add(request);
        return HttpResponse(status, utf8.encode('{"ok": true}'));
      }),
    );
    await ai.configure(url: 'https://coach-ai.example.workers.dev', token: 'gast-token');
    return UsageStatisticsService(
      ai: ai,
      store: store,
      settings: custom ?? settings,
      meals: MealRepository(db),
      gym: GymRepository(db),
      activities: ActivityRepository(db),
      errors: () => const [],
      access: () => const AppAccess(edition: AppEdition.store, plan: AppPlan.free),
      hasAccount: () => true,
      server: server,
      isIOS: true,
      clock: () => now,
    );
  }

  test('ohne Zustimmung, in der Demo und in der privaten App geht nichts hinaus', () async {
    now = now.add(const Duration(days: 60));
    await (await service()).runIfDue();
    final private = CoachSettings(store, clock: () => now)..grant(ConsentKind.statistics);
    now = now.add(const Duration(days: 60));
    await (await service(custom: private)).runIfDue();
    settings.grant(ConsentKind.statistics);
    now = now.add(const Duration(days: 60));
    await store.setBool(SettingsKeys.demo, true);
    await (await service()).runIfDue();
    expect(requests, isEmpty);
  });

  test('einmal im Monat, ohne Token und nur mit bekannten Antworten', () async {
    settings.grant(ConsentKind.statistics);
    await (await service()).runIfDue();
    expect(requests, isEmpty, reason: 'erste Woche');
    now = now.add(const Duration(days: 8));
    for (var i = 0; i < 3; i++) {
      await (await service()).runIfDue();
    }
    expect(requests, hasLength(1));
    final request = requests.single;
    expect('${request.url}', 'https://store.example.dev/v1/statistics');
    expect(request.headers.keys.map((key) => key.toLowerCase()), isNot(contains('authorization')));
    final body = jsonDecode(utf8.decode(request.body!)) as Map;
    expect(body.keys, ['answers']);
    for (final MapEntry(:key, :value) in (body['answers'] as Map).entries) {
      expect(UsageStatistics.catalog[key], containsAll(value as List), reason: '$key');
    }
    now = now.add(const Duration(days: 30));
    await (await service()).runIfDue();
    expect(requests, hasLength(2));
    settings.revoke(ConsentKind.statistics);
    now = now.add(const Duration(days: 31));
    await (await service()).runIfDue();
    expect(requests, hasLength(2), reason: 'widerrufen');
  });

  test('nach einem Fehler beim nächsten Öffnen erneut', () async {
    settings.grant(ConsentKind.statistics);
    now = now.add(const Duration(days: 8));
    status = 503;
    await (await service()).runIfDue();
    status = 200;
    await (await service()).runIfDue();
    await (await service()).runIfDue();
    expect(requests, hasLength(2));
  });
}
