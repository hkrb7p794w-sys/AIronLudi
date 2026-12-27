import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../app/edition.dart';
import '../../data/settings/preferences.dart';
import 'app_store.dart';
import 'device_store.dart';
import 'test_app_store.dart';

/// Stand des Abos. Der letzte bekannte Stand bleibt auf dem Gerät, damit ohne Netz nichts gesperrt wird; er gehört zum
/// Store-Konto des Geräts und deshalb weder zum Benutzer noch in die Sicherung.
final class SubscriptionService extends ChangeNotifier {
  SubscriptionService({required AppStore store, required SharedPreferencesWithCache preferences})
    : _store = store,
      _preferences = preferences,
      _plan = lastKnown(preferences) {
    _events = store.events.listen(_onEvent);
    unawaited(refresh());
  }

  static const _key = 'abo.aktiv';

  /// Letzter bekannter Stand, ohne den Store zu fragen (Hintergrundläufe).
  static AppPlan lastKnown(SharedPreferencesWithCache preferences) =>
      (preferences.getBool(_key) ?? false) ? AppPlan.plus : AppPlan.free;

  final AppStore _store;
  final SharedPreferencesWithCache _preferences;
  late final StreamSubscription<StoreEvent> _events;
  bool _disposed = false;

  AppPlan get plan => _plan;
  AppPlan _plan;

  /// Letzte Meldung zum laufenden Kauf; der Kaufbildschirm zeigt sie.
  StoreEvent? get lastEvent => _lastEvent;
  StoreEvent? _lastEvent;

  Future<List<PlanOffer>> offers() => _store.offers();

  Future<void> buy(PlanPeriod period) {
    _lastEvent = null;
    return _store.buy(period);
  }

  Future<void> manage() async {
    await _store.manage();
    await refresh();
  }

  /// Stand beim Store abfragen; antwortet er nicht, bleibt der bisherige.
  Future<void> refresh() async => _set(await _store.isActive());

  /// `true`: Abo gefunden, `false`: keines, `null`: Der Store hat nicht geantwortet.
  Future<bool?> restore() async {
    final active = await _store.restore();
    _set(active);
    return active;
  }

  void _onEvent(StoreEvent event) {
    _lastEvent = event;
    if (event == StoreEvent.purchased) {
      _set(true);
      // Nachgereichte Meldungen können zu einem abgelaufenen Abo gehören: Der Store hat das letzte Wort.
      unawaited(refresh());
    }
    notifyListeners();
  }

  void _set(bool? active) {
    if (active == null || _disposed) return;
    final plan = active ? AppPlan.plus : AppPlan.free;
    if (plan == _plan) return;
    _plan = plan;
    unawaited(_preferences.setBool(_key, active));
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_events.cancel());
    super.dispose();
  }
}

final appStoreProvider = Provider<AppStore>((ref) {
  if (ref.watch(testAppStoreProvider) case final testStore?) return testStore;
  final store = DeviceAppStore();
  ref.onDispose(store.dispose);
  return store;
});

/// Nur in der Store-Ausgabe lesen; die private App braucht keinen Store.
final subscriptionProvider = ChangeNotifierProvider<SubscriptionService>((ref) {
  final service = SubscriptionService(store: ref.watch(appStoreProvider), preferences: ref.watch(preferencesProvider));
  // Zurück in der App, z. B. nach dem Kündigen in den Store-Einstellungen.
  final lifecycle = AppLifecycleListener(onResume: () => unawaited(service.refresh()));
  ref.onDispose(lifecycle.dispose);
  return service;
});

/// Was diese Ausgabe mit diesem Abo darf.
final appAccessProvider = Provider<AppAccess>((ref) {
  final edition = ref.watch(editionProvider);
  if (edition == AppEdition.private) return AppAccess.everything;
  return AppAccess(edition: edition, plan: ref.watch(subscriptionProvider.select((service) => service.plan)));
});

final legalLinksProvider = Provider<LegalLinks>((ref) => LegalLinks.fromBuild);
