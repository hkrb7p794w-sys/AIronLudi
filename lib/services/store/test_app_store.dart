import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../app/edition.dart';
import '../../data/settings/preferences.dart';
import 'app_store.dart';

final class TestAppStore implements AppStore {
  TestAppStore(this._preferences);

  static const _activeKey = 'abo.testversion';

  final SharedPreferencesWithCache _preferences;
  final _events = StreamController<StoreEvent>.broadcast();

  @override
  Stream<StoreEvent> get events => _events.stream;

  @override
  Future<List<PlanOffer>> offers() async => [
    _offer(PlanPeriod.yearly, 49.99, trialDays: 7),
    _offer(PlanPeriod.monthly, 7.99),
  ];

  static PlanOffer _offer(PlanPeriod period, double amount, {int trialDays = 0}) => PlanOffer(
    period: period,
    price: NumberFormat.simpleCurrency(locale: L10n.locale, name: 'EUR').format(amount),
    amount: amount,
    currency: 'EUR',
    trialDays: trialDays,
  );

  Future<void> setActive(bool active) => _preferences.setBool(_activeKey, active);

  @override
  Future<void> buy(PlanPeriod period) async {
    await setActive(true);
    _events.add(StoreEvent.purchased);
  }

  @override
  Future<bool?> isActive() async => _preferences.getBool(_activeKey) ?? false;

  @override
  Future<PurchaseProof?> proof() async => null;

  @override
  Future<bool?> restore() async {
    final everActive = _preferences.getBool(_activeKey) != null;
    if (everActive) await setActive(true);
    return everActive;
  }

  @override
  Future<void> manage() async =>
      throw StoreException(tr('In der Testversion schaltest du das Abo unter Ich › Allgemein um.'));

  void dispose() => unawaited(_events.close());
}

final testAppStoreProvider = Provider<TestAppStore?>((ref) {
  if (!ref.watch(storeTestProvider) || ref.watch(editionProvider) != AppEdition.store) return null;
  final store = TestAppStore(ref.watch(preferencesProvider));
  ref.onDispose(store.dispose);
  return store;
});
