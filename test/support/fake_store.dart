import 'dart:async';

import 'package:aironludi/services/store/app_store.dart';

/// Store ohne Gerät: Die Tests setzen den Stand und schicken die Meldungen selbst.
final class FakeStore implements AppStore {
  final controller = StreamController<StoreEvent>.broadcast(sync: true);
  bool? active = false;
  bool offline = false;
  int trialDays = 7;
  final bought = <PlanPeriod>[];
  int managed = 0;

  @override
  Stream<StoreEvent> get events => controller.stream;

  @override
  Future<List<PlanOffer>> offers() async {
    if (offline) throw const StoreException('Der Store ist gerade nicht erreichbar.');
    return [
      PlanOffer(period: PlanPeriod.yearly, price: '49,99 €', amount: 49.99, currency: 'EUR', trialDays: trialDays),
      const PlanOffer(period: PlanPeriod.monthly, price: '7,99 €', amount: 7.99, currency: 'EUR'),
    ];
  }

  @override
  Future<void> buy(PlanPeriod period) async => bought.add(period);

  @override
  Future<bool?> isActive() async => active;

  @override
  Future<PurchaseProof?> proof() async => active ?? false ? (store: 'apple', purchase: '2000') : null;

  @override
  Future<bool?> restore() async => active;

  @override
  Future<void> manage() async => managed++;
}
