import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/bootstrap.dart';
import '../../data/settings/settings_store.dart';
import '../../data/storage.dart';
import '../nutrition/pending_meal_service.dart' show MealAnalyzer;
import '../providers.dart';
import '../widgets/widget_providers.dart';
import 'background_refresh.dart';

/// Was Siri wissen will (`SiriRequest` im `AppDelegate`).
enum VoiceRequest {
  /// „Was steht heute an“: Plan, Tagesampel und Kalorien vorlesen.
  today,

  /// „Ich habe … gegessen“: Mahlzeit per KI auswerten und eintragen.
  meal;

  static VoiceRequest? parse(Object? value) => values.where((request) => request.name == value).firstOrNull;
}

/// Siri-Kurzbefehle (nur iOS): Der `AppDelegate` startet dafür eine eigene Engine ohne Oberfläche mit dem Einstieg
/// [siriShortcut]. Dart fragt über `aironludi/siri` nach der Anfrage (`input`), antwortet mit dem gesprochenen Satz
/// (`answer`) und meldet das Ende (`finished`); danach endet die Engine. Die Antwort kommt vor dem Versorgen der
/// Widgets, damit Siri nicht wartet.
abstract final class VoiceShortcuts {
  static const channel = MethodChannel('aironludi/siri');

  /// Antwort auf [request]; [text] ist bei [VoiceRequest.meal] das Gesagte. Danach: Widgets versorgen (in [after]).
  static Future<String> answer(
    ProviderContainer container,
    VoiceRequest request,
    String text, {
    void Function(Future<void> Function() work)? after,
  }) async {
    final model = container.read(appModelProvider);
    final settings = container.read(coachSettingsProvider);
    if (!settings.profile.onboardingDone) return VoiceAnswers.notReady;
    final publisher = container.read(widgetPublisherProvider);
    switch (request) {
      case VoiceRequest.today:
        await model.start();
        return VoiceAnswers.today(await publisher.snapshot());
      case VoiceRequest.meal:
        if (text.trim().isEmpty) return VoiceAnswers.emptyMeal;
        final service = container.read(pendingMealServiceProvider);
        if (!service.isConfigured || model.isDemo) return VoiceAnswers.noAI;
        try {
          final meal = await service.logSpoken(text);
          final nutrition = (await publisher.snapshot()).nutrition;
          after?.call(publisher.publish);
          return VoiceAnswers.mealLogged(
            title: meal.title,
            kcal: meal.items.fold<double>(0, (sum, item) => sum + (item.amounts[Nutrient.kcal] ?? 0)),
            category: meal.category,
            kcalToday: nutrition?.kcal,
            kcalTarget: nutrition?.kcalTarget,
          );
        } on Object catch (error) {
          after?.call(BackgroundRefresh.scheduleMeals);
          return VoiceAnswers.mealPending(MealAnalyzer.message(error));
        }
    }
  }
}

/// Einstieg der Siri-Kurzbefehle (iOS): eigene Engine ohne Oberfläche, gestartet von `SiriRequest` im `AppDelegate`.
@pragma('vm:entry-point')
void siriShortcut() {
  unawaited(() async {
    var spoken = 'Das hat leider nicht geklappt. Öffne AIronLudi und versuche es dort.';
    final later = <Future<void> Function()>[];
    ProviderContainer? container;
    try {
      await prepareBackgroundIsolate();
      final input = await VoiceShortcuts.channel.invokeMapMethod<String, Object?>('input');
      final request = VoiceRequest.parse(input?['kind']);
      if (request != null) {
        container = await createAppContainer();
        spoken = await VoiceShortcuts.answer(container, request, '${input?['text'] ?? ''}', after: later.add);
      }
    } on Object {
      // Antwort bleibt der allgemeine Hinweis.
    }
    try {
      await VoiceShortcuts.channel.invokeMethod<void>('answer', spoken);
    } on Object {
      // Ohne native Gegenseite (Tests) nichts zu melden.
    }
    final open = container;
    if (open != null) {
      for (final work in later) {
        try {
          await work();
        } on Object {
          // Widgets kommen mit dem nächsten Abruf.
        }
      }
      try {
        await open.read(settingsStoreProvider).setDate(SettingsKeys.backgroundRun, DateTime.now());
      } on Object {
        // Ohne Marke liest die App beim nächsten Öffnen ohnehin alles neu.
      }
      final database = open.read(databaseProvider);
      open.dispose();
      await database.close();
    }
    try {
      await VoiceShortcuts.channel.invokeMethod<void>('finished');
    } on Object {
      // Ohne native Gegenseite (Tests) nichts zu melden.
    }
  }());
}
