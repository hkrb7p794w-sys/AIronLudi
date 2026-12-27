import 'package:aironludi/services/store/app_store.dart';
import 'package:aironludi/services/store/subscription_service.dart';
import 'package:aironludi/services/store/test_app_store.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  late SharedPreferencesWithCache preferences;
  late TestAppStore store;
  late SubscriptionService service;

  setUpAll(() => initializeDateFormatting('de_DE'));

  setUp(() async {
    SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
    preferences = await SharedPreferencesWithCache.create(cacheOptions: const SharedPreferencesWithCacheOptions());
    store = TestAppStore(preferences);
    service = SubscriptionService(store: store, preferences: preferences);
  });

  tearDown(() {
    service.dispose();
    store.dispose();
  });

  test('Angebote: Jahresabo zuerst, feste Preise', () async {
    final offers = await service.offers();
    expect([for (final offer in offers) offer.period], [PlanPeriod.yearly, PlanPeriod.monthly]);
    expect([for (final offer in offers) offer.priceText], ['49,99\u00a0€', '7,99\u00a0€']);
    expect([for (final offer in offers) offer.amount], [49.99, 7.99]);
  });

  test('Kaufen schaltet frei, bleibt nach einem Neustart und liefert keinen Kaufnachweis', () async {
    await service.refresh();
    expect(service.plan, AppPlan.free);
    await service.buy(PlanPeriod.monthly);
    await pumpEventQueue();
    expect(service.plan, AppPlan.plus);
    expect(service.lastEvent, StoreEvent.purchased);
    expect(await store.proof(), isNull);
    final restarted = TestAppStore(preferences);
    addTearDown(restarted.dispose);
    expect(await restarted.isActive(), isTrue);
  });

  test('Wiederherstellen findet nur ein früheres Abo', () async {
    expect(await service.restore(), isFalse);
    expect(service.plan, AppPlan.free);
    await service.buy(PlanPeriod.yearly);
    await store.setActive(false);
    await service.refresh();
    expect(service.plan, AppPlan.free);
    expect(await service.restore(), isTrue);
    expect(service.plan, AppPlan.plus);
  });

  test('Verwalten nennt den Schalter der Testversion', () async {
    await expectLater(
      service.manage(),
      throwsA(isA<StoreException>().having((error) => error.message, 'Text', contains('Ich › Allgemein'))),
    );
  });
}
