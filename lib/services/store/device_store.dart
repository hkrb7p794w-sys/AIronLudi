import 'dart:async';

import 'package:coach_core/coach_core.dart' show tr;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_android/billing_client_wrappers.dart';
import 'package:in_app_purchase_android/in_app_purchase_android.dart';
import 'package:in_app_purchase_storekit/in_app_purchase_storekit.dart';
import 'package:in_app_purchase_storekit/store_kit_2_wrappers.dart' hide AppStore;
import 'package:url_launcher/url_launcher.dart';

import 'app_store.dart';

/// App Store (StoreKit 2) und Google Play. Entsteht nur in der Store-Ausgabe; die private App fasst den Store nie an.
final class DeviceAppStore implements AppStore {
  DeviceAppStore() {
    _purchases = _store.purchaseStream.listen(
      (purchases) => unawaited(_handle(purchases)),
      onError: (Object _) => _events.add(StoreEvent.failed),
    );
  }

  final _store = InAppPurchase.instance;
  final _events = StreamController<StoreEvent>.broadcast();
  final _products = <PlanPeriod, ProductDetails>{};
  late final StreamSubscription<List<PurchaseDetails>> _purchases;

  static String get _unavailable =>
      tr('Der Store ist gerade nicht erreichbar. Prüfe deine Verbindung und versuche es noch einmal.');

  bool get _isIos => defaultTargetPlatform == TargetPlatform.iOS;

  void dispose() {
    unawaited(_purchases.cancel());
    unawaited(_events.close());
  }

  @override
  Stream<StoreEvent> get events => _events.stream;

  Future<void> _handle(List<PurchaseDetails> purchases) async {
    for (final purchase in purchases) {
      if (PlanPeriod.byID(purchase.productID) == null && purchase.productID.isNotEmpty) continue;
      // Ohne Bestätigung bucht Google nach drei Tagen zurück und der App Store meldet den Kauf bei jedem Start.
      if (purchase.pendingCompletePurchase) {
        try {
          await _store.completePurchase(purchase);
        } on Object {
          // Der Store meldet den Kauf beim nächsten Start noch einmal.
        }
      }
      if (_events.isClosed) return;
      _events.add(switch (purchase.status) {
        PurchaseStatus.purchased || PurchaseStatus.restored => StoreEvent.purchased,
        PurchaseStatus.pending => StoreEvent.pending,
        PurchaseStatus.canceled => StoreEvent.cancelled,
        PurchaseStatus.error => StoreEvent.failed,
      });
    }
  }

  @override
  Future<List<PlanOffer>> offers() async {
    try {
      if (!await _store.isAvailable()) throw StoreException(_unavailable);
      final response = await _store.queryProductDetails({for (final period in PlanPeriod.values) period.productID});
      final offers = <PlanPeriod, PlanOffer>{};
      for (final product in response.productDetails) {
        final offer = await _offer(product);
        // Google liefert je Angebot einen Eintrag: Der mit Testphase geht vor, er kommt nur für Berechtigte.
        if (offer == null || (offers[offer.period]?.trialDays ?? -1) >= offer.trialDays) continue;
        offers[offer.period] = offer;
        _products[offer.period] = product;
      }
      if (offers.isEmpty) throw StoreException(_unavailable);
      return [for (final period in PlanPeriod.values) ?offers[period]];
    } on PlatformException {
      throw StoreException(_unavailable);
    }
  }

  Future<PlanOffer?> _offer(ProductDetails product) async {
    final period = PlanPeriod.byID(product.id);
    if (period == null) return null;
    if (product is GooglePlayProductDetails) {
      final index = product.subscriptionIndex;
      final phases = index == null
          ? const <PricingPhaseWrapper>[]
          : product.productDetails.subscriptionOfferDetails?[index].pricingPhases ?? const <PricingPhaseWrapper>[];
      if (phases.isEmpty) return null;
      final free = phases.where((phase) => phase.priceAmountMicros == 0).firstOrNull;
      return PlanOffer(
        period: period,
        price: phases.last.formattedPrice,
        amount: phases.last.priceAmountMicros / 1e6,
        currency: phases.last.priceCurrencyCode,
        trialDays: free == null ? 0 : daysOf(free.billingPeriod),
      );
    }
    return PlanOffer(
      period: period,
      price: product.price,
      amount: product.rawPrice,
      currency: product.currencyCode,
      trialDays: product is AppStoreProduct2Details ? await _appleTrial(product.sk2Product) : 0,
    );
  }

  /// Testphase nur nennen, wenn Apple sie dieser Person auch gibt.
  Future<int> _appleTrial(SK2Product product) async {
    final trial = product.subscription?.promotionalOffers
        .where(
          (offer) =>
              offer.type == SK2SubscriptionOfferType.introductory &&
              offer.paymentMode == SK2SubscriptionOfferPaymentMode.freeTrial,
        )
        .firstOrNull;
    if (trial == null) return 0;
    try {
      if (!await SK2Product.isIntroductoryOfferEligible(product.id)) return 0;
    } on PlatformException {
      return 0;
    }
    final unit = switch (trial.period.unit) {
      SK2SubscriptionPeriodUnit.day => 1,
      SK2SubscriptionPeriodUnit.week => 7,
      SK2SubscriptionPeriodUnit.month => 30,
      SK2SubscriptionPeriodUnit.year => 365,
    };
    return trial.period.value * unit * trial.periodCount;
  }

  /// Tage einer Dauer nach ISO 8601, wie Google sie nennt: „P1W“ = 7, „P7D“ = 7.
  @visibleForTesting
  static int daysOf(String period) {
    const units = {'D': 1, 'W': 7, 'M': 30, 'Y': 365};
    return RegExp(r'(\d+)([DWMY])')
        .allMatches(period)
        .fold(0, (sum, match) => sum + int.parse(match.group(1)!) * units[match.group(2)!]!);
  }

  @override
  Future<void> buy(PlanPeriod period) async {
    final product = _products[period];
    if (product == null) throw StoreException(_unavailable);
    try {
      final started = await _store.buyNonConsumable(purchaseParam: PurchaseParam(productDetails: product));
      if (!started) throw StoreException(tr('Der Kauf ließ sich nicht starten. Bitte versuche es noch einmal.'));
    } on PlatformException {
      throw StoreException(tr('Der Kauf ließ sich nicht starten. Bitte versuche es noch einmal.'));
    }
  }

  /// Laufende Abos als Kennungen für den Worker; wirft, wenn der Store nicht antwortet.
  Future<List<PurchaseProof>> _running() async {
    if (_isIos) {
      // Apple nennt hier nur laufende Abos, auch in der Kulanzzeit nach einer geplatzten Zahlung.
      return [
        for (final item in await SK2Transaction.currentEntitlements())
          if (PlanPeriod.byID(item.productId) != null) (store: 'apple', purchase: item.id),
      ];
    }
    final addition = _store.getPlatformAddition<InAppPurchaseAndroidPlatformAddition>();
    final response = await addition.queryPastPurchases();
    if (response.error != null) throw StoreException(_unavailable);
    return [
      for (final item in response.pastPurchases)
        if (PlanPeriod.byID(item.productID) != null &&
            item.billingClientPurchase.purchaseState == PurchaseStateWrapper.purchased)
          (store: 'google', purchase: item.billingClientPurchase.purchaseToken),
    ];
  }

  @override
  Future<bool?> isActive() async {
    try {
      return (await _running()).isNotEmpty;
    } on Object {
      return null;
    }
  }

  @override
  Future<PurchaseProof?> proof() async {
    try {
      return (await _running()).firstOrNull;
    } on Object {
      return null;
    }
  }

  @override
  Future<bool?> restore() async {
    if (_isIos) {
      try {
        await _store.getPlatformAddition<InAppPurchaseStoreKitPlatformAddition>().sync();
      } on Object {
        return null;
      }
    }
    return isActive();
  }

  @override
  Future<void> manage() async {
    if (_isIos) {
      await _store.getPlatformAddition<InAppPurchaseStoreKitPlatformAddition>().showManageSubscriptions();
    } else {
      await launchUrl(
        Uri.parse('https://play.google.com/store/account/subscriptions'),
        mode: LaunchMode.externalApplication,
      );
    }
  }
}
