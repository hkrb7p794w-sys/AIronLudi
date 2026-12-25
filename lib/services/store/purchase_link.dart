import 'dart:async';
import 'dart:convert';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/legacy.dart';

import '../account/account_service.dart';
import '../ai/ai_client.dart';
import '../providers.dart';
import 'app_store.dart';
import 'subscription_service.dart';

/// Meldet das Abo dieses Geräts beim eigenen Konto (`worker/src/purchases.ts`). Der Worker fragt damit selbst beim Store
/// nach und gibt die KI des Abos frei; Verlängerungen merkt er allein.
///
/// Übertragen wird nur die Kaufkennung. Was das Abo auf dem Gerät freischaltet, hängt nicht davon ab.
final class PurchaseLink extends ChangeNotifier {
  PurchaseLink({required this._subscription, required this._account, required this._store, required this._ai}) {
    _subscription.addListener(_changed);
    _account.addListener(_changed);
    _changed();
  }

  final SubscriptionService _subscription;
  final AccountService _account;
  final AppStore _store;
  final AIClient _ai;

  /// Konto und Kauf, die der Worker in dieser Sitzung schon bestätigt oder abgelehnt hat.
  String? _settled;
  Future<void>? _running;
  bool _stale = false;
  bool _disposed = false;

  /// Abo läuft, aber ohne Konto bekommt der Worker es nicht zu sehen.
  bool get needsAccount => _subscription.plan == AppPlan.plus && !_account.isSignedIn;

  /// Warum das Abo nicht zum Konto gehört, z. B. weil es schon mit einem anderen verbunden ist.
  String? get problem => _account.isSignedIn ? _problem : null;
  String? _problem;

  void _changed() => unawaited(sync());

  /// Meldet den Kauf, falls nötig. Ohne Netz bleibt es beim nächsten Anlass; [again] fragt auch nach einem Nein neu.
  Future<void> sync({bool again = false}) async {
    if (again) _settled = null;
    // Ändert sich währenddessen etwas (z. B. ein anderes Konto), gleich danach noch einmal.
    _stale = _running != null;
    await (_running ??= _loop().whenComplete(() => _running = null));
  }

  Future<void> _loop() async {
    do {
      _stale = false;
      await _sync();
    } while (_stale && !_disposed);
  }

  Future<void> _sync() async {
    final account = _account.account?.id;
    if (_subscription.plan != AppPlan.plus || account == null || !_account.isSignedIn) return;
    final proof = await _store.proof();
    if (proof == null || _disposed) return;
    final key = '$account|${proof.purchase}';
    if (key == _settled) return;
    String? problem;
    try {
      await _ai.send(
        'v1/account/purchase',
        method: 'POST',
        body: utf8.encode(jsonEncode({'store': proof.store, 'purchase': proof.purchase})),
        auth: AIAuth.session,
      );
    } on AIHttpError catch (error) {
      if (error.code != 'purchase_in_use') return;
      problem = error.message;
    } on Object {
      return;
    }
    if (_disposed) return;
    _settled = key;
    if (problem == _problem) return;
    _problem = problem;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _subscription.removeListener(_changed);
    _account.removeListener(_changed);
    super.dispose();
  }
}

/// Nur in der Store-Ausgabe lesen.
final purchaseLinkProvider = ChangeNotifierProvider<PurchaseLink>(
  (ref) => PurchaseLink(
    subscription: ref.watch(subscriptionProvider.notifier),
    account: ref.watch(accountServiceProvider.notifier),
    store: ref.watch(appStoreProvider),
    ai: ref.watch(aiClientProvider),
  ),
);
