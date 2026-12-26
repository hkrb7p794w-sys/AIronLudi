import 'package:coach_core/coach_core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/settings/preferences.dart';

/// Lässt sich in diesem Build Englisch wählen? Tests setzen es um.
final offersEnglishProvider = Provider<bool>((ref) => AppLanguage.offersEnglish);

/// Sprache der App: die Wahl unter Ich › Allgemein, sonst die Sprache des Geräts. Setzt auch [L10n.language], aus dem
/// die Texte lesen; nach einem Benutzerwechsel gilt damit dessen Wahl.
final languageProvider = NotifierProvider<LanguageController, AppLanguage>(LanguageController.new);

Locale languageLocale(AppLanguage language) {
  final locale = language == AppLanguage.english && L10n.american ? L10n.americanLocale : language.locale;
  final [code, country] = locale.split('_');
  return Locale(code, country);
}

class LanguageController extends Notifier<AppLanguage> {
  /// Eigene Wahl; `null` = wie das Gerät.
  AppLanguage? get choice => AppLanguage.fromStored(ref.read(preferencesProvider).getString(AppLanguage.storageKey));

  @override
  AppLanguage build() => _resolve();

  AppLanguage _resolve() {
    final device = WidgetsBinding.instance.platformDispatcher.locale;
    L10n.country = ref.read(deviceCountryProvider);
    L10n.american = L10n.country == 'US';
    ref.read(unitsProvider);
    return L10n.language = AppLanguage.resolve(
      stored: ref.read(preferencesProvider).getString(AppLanguage.storageKey),
      device: device.languageCode,
      enabled: ref.read(offersEnglishProvider),
    );
  }

  Future<void> select(AppLanguage? language) async {
    final preferences = ref.read(preferencesProvider);
    await (language == null
        ? preferences.remove(AppLanguage.storageKey)
        : preferences.setString(AppLanguage.storageKey, language.code));
    state = _resolve();
  }
}

/// Maßeinheiten: die Wahl unter Ich › Allgemein, sonst nach dem Land des Geräts. Setzt auch [Units.system].
final unitsProvider = NotifierProvider<UnitsController, UnitSystem>(UnitsController.new);

class UnitsController extends Notifier<UnitSystem> {
  /// Eigene Wahl; `null` = wie das Gerät.
  UnitSystem? get choice => UnitSystem.fromStored(ref.read(preferencesProvider).getString(UnitSystem.storageKey));

  @override
  UnitSystem build() => _resolve();

  UnitSystem _resolve() => Units.system = UnitSystem.resolve(
    stored: ref.read(preferencesProvider).getString(UnitSystem.storageKey),
    country: ref.read(deviceCountryProvider),
  );

  Future<void> select(UnitSystem? system) async {
    final preferences = ref.read(preferencesProvider);
    await (system == null
        ? preferences.remove(UnitSystem.storageKey)
        : preferences.setString(UnitSystem.storageKey, system.code));
    state = _resolve();
  }
}

/// Land des Geräts („US“). Tests laufen auf einem amerikanischen Gerät und bekommen ohne eigene Angabe keins.
final deviceCountryProvider = Provider<String?>(
  (ref) => readsDeviceCountry ? WidgetsBinding.instance.platformDispatcher.locale.countryCode : null,
);
bool readsDeviceCountry = true;

/// Baut nach einem Wechsel der Sprache oder der Einheiten alles neu, auch `const`-Widgets, die sonst ihren Text
/// behielten. Navigation und Eingaben bleiben erhalten.
class LanguageScope extends ConsumerWidget {
  const LanguageScope({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void rebuildAll(Object? previous, Object? next) {
      if (previous == next) return;
      void rebuild(Element element) {
        element
          ..markNeedsBuild()
          ..visitChildren(rebuild);
      }

      (context as Element).visitChildren(rebuild);
    }

    ref
      ..listen(languageProvider, rebuildAll)
      ..listen(unitsProvider, rebuildAll);
    return child;
  }
}
