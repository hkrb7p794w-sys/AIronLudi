// Abo beim eigenen Konto melden: nur mit laufendem Abo und Konto, einmal je Kauf, Ablehnung wird gezeigt.
import 'dart:async';
import 'dart:convert';

import 'package:aironludi/data/db/database.dart';
import 'package:aironludi/data/secure/secret_store.dart';
import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/services/account/account_service.dart';
import 'package:aironludi/services/ai/ai_client.dart';
import 'package:aironludi/services/http/http_transport.dart';
import 'package:aironludi/services/store/app_store.dart';
import 'package:aironludi/services/store/purchase_link.dart';
import 'package:aironludi/services/store/subscription_service.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

final class _Store implements AppStore {
  final controller = StreamController<StoreEvent>.broadcast(sync: true);
  PurchaseProof? running;

  @override
  Stream<StoreEvent> get events => controller.stream;
  @override
  Future<PurchaseProof?> proof() async => running;
  @override
  Future<bool?> isActive() async => running != null;
  @override
  Future<bool?> restore() => isActive();
  @override
  Future<List<PlanOffer>> offers() async => const [];
  @override
  Future<void> buy(PlanPeriod period) async {}
  @override
  Future<void> manage() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late CoachDatabase db;
  late SettingsStore settings;
  late _Store store;
  late SubscriptionService subscription;
  late AccountService account;
  late PurchaseLink link;
  late (int, String) answer;
  final reported = <Object?>[];

  setUp(() async {
    db = CoachDatabase(NativeDatabase.memory());
    settings = await SettingsStore.open(db);
    reported.clear();
    answer = (200, '{"plan": "plus", "expiresAt": 1}');
    SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
    var accounts = 0;
    final transport = FakeHttpTransport((request) {
      final (status, body) = switch (request.url.path) {
        '/v1/account/login' => (
          200,
          '{"token": "s1.${'a' * 42}${++accounts}", "account": '
              '{"id": "konto$accounts", "username": "lena", "displayName": "Lena", "isAdmin": false}}',
        ),
        '/v1/account/purchase' => () {
          reported.add(jsonDecode(utf8.decode(request.body!)));
          return answer;
        }(),
        _ => (200, '{}'),
      };
      return HttpResponse(status, utf8.encode(body));
    });
    final ai = AIClient(secrets: Secrets.memory(), settings: settings, transport: transport);
    await ai.configure(url: 'https://coach-ai.example.workers.dev', token: '');
    account = AccountService(ai: ai, settings: settings, device: 'Test');
    store = _Store();
    subscription = SubscriptionService(
      store: store,
      preferences: await SharedPreferencesWithCache.create(cacheOptions: const SharedPreferencesWithCacheOptions()),
    );
    link = PurchaseLink(subscription: subscription, account: account, store: store, ai: ai);
  });

  tearDown(() async {
    link.dispose();
    subscription.dispose();
    await store.controller.close();
    await settings.close();
    await db.close();
  });

  Future<void> login() => account.login(username: 'lena', password: 'ein-langes-passwort');

  Future<void> buy([String purchase = '2000']) async {
    store.running = (store: 'apple', purchase: purchase);
    store.controller.add(StoreEvent.purchased);
    await pumpEventQueue();
    await link.sync();
  }

  test('erst mit Konto und Abo, dann genau einmal', () async {
    await login();
    await link.sync();
    expect(reported, isEmpty);
    await account.logout();
    await buy();
    expect(reported, isEmpty);
    expect(link.needsAccount, isTrue);

    await login();
    await link.sync();
    await link.sync();
    expect(reported, [
      {'store': 'apple', 'purchase': '2000'},
    ]);
    expect(link.needsAccount, isFalse);
    expect(link.problem, isNull);
  });

  test('anderes Konto und neuer Kauf werden wieder gemeldet', () async {
    await login();
    await buy();
    await account.logout();
    await login();
    await link.sync();
    expect(reported, hasLength(2));
    await buy('3000');
    expect(reported, hasLength(3));
  });

  test('gehört das Abo zu einem anderen Konto, steht der Grund da, bis es geklärt ist', () async {
    answer = (409, '{"error": "Dieses Abo gehört schon zu einem anderen Konto.", "code": "purchase_in_use"}');
    await login();
    await buy();
    expect(link.problem, 'Dieses Abo gehört schon zu einem anderen Konto.');
    await link.sync();
    expect(reported, hasLength(1));
    answer = (200, '{"plan": "plus"}');
    await link.sync(again: true);
    expect(link.problem, isNull);
  });

  test('bei einem Ausfall später noch einmal, das Abo auf dem Gerät bleibt', () async {
    answer = (502, '{"error": "Store antwortet nicht", "code": "store_down"}');
    await login();
    await buy();
    expect(link.problem, isNull);
    expect(subscription.plan.name, 'plus');
    answer = (200, '{"plan": "plus"}');
    final before = reported.length;
    await link.sync();
    await link.sync();
    expect(reported, hasLength(before + 1));
  });
}
