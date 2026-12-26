import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/settings/appearance.dart';
import '../ui/liquid.dart';
import '../ui/wide_layout.dart';
import 'deep_links.dart';
import 'language.dart';
import 'router.dart';
import 'theme.dart';

class AIronLudiApp extends ConsumerWidget {
  const AIronLudiApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(routerProvider);
    // Links von außen (Widgets, Schnellaktionen, Einladungen) mitlaufen lassen.
    ref.watch(deepLinkListenerProvider);
    ref.watch(quickActionsProvider);
    final design = ref.watch(appDesignProvider);
    final language = ref.watch(languageProvider);
    return MaterialApp.router(
      title: AppTerms.appName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(design),
      darkTheme: AppTheme.dark(design),
      themeMode: themeModeFor(ref.watch(appearanceProvider), design),
      locale: languageLocale(language),
      supportedLocales: [for (final value in AppLanguage.values) languageLocale(value)],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      routerConfig: router,
      // Grundschicht unter allen Seiten, Dialogen und Sheets: Verlauf mit Lichtflecken; auf
      // Tablets stehen die Seiten davor als Spalte.
      builder: (context, child) => LanguageScope(
        child: LiquidBackground(child: WideLayout(child: child ?? const SizedBox.shrink())),
      ),
    );
  }
}
