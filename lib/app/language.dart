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
  final [code, country] = language.locale.split('_');
  return Locale(code, country);
}

class LanguageController extends Notifier<AppLanguage> {
  /// Eigene Wahl; `null` = wie das Gerät.
  AppLanguage? get choice => AppLanguage.fromStored(ref.read(preferencesProvider).getString(AppLanguage.storageKey));

  @override
  AppLanguage build() => _resolve();

  AppLanguage _resolve() => L10n.language = AppLanguage.resolve(
    stored: ref.read(preferencesProvider).getString(AppLanguage.storageKey),
    device: WidgetsBinding.instance.platformDispatcher.locale.languageCode,
    enabled: ref.read(offersEnglishProvider),
  );

  Future<void> select(AppLanguage? language) async {
    final preferences = ref.read(preferencesProvider);
    await (language == null
        ? preferences.remove(AppLanguage.storageKey)
        : preferences.setString(AppLanguage.storageKey, language.code));
    state = _resolve();
  }
}

/// Baut nach einem Wechsel der Sprache alles neu, auch `const`-Widgets, die sonst ihren Text behielten. Navigation und
/// Eingaben bleiben erhalten.
class LanguageScope extends ConsumerWidget {
  const LanguageScope({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(languageProvider, (previous, next) {
      if (previous == next) return;
      void rebuild(Element element) {
        element
          ..markNeedsBuild()
          ..visitChildren(rebuild);
      }

      (context as Element).visitChildren(rebuild);
    });
    return child;
  }
}
