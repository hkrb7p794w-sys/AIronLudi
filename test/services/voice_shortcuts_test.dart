// Siri-Kurzbefehle: Anfrage vom AppDelegate (`input` über `aironludi/siri`) und Kanalname wie in Swift.
import 'dart:io';

import 'package:aironludi/data/db/database.dart';
import 'package:aironludi/data/repositories/meal_repository.dart';
import 'package:aironludi/data/secure/secret_store.dart';
import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/data/storage.dart';
import 'package:aironludi/services/ai/ai_client.dart';
import 'package:aironludi/services/background/voice_shortcuts.dart';
import 'package:aironludi/services/http/http_transport.dart';
import 'package:aironludi/services/providers.dart';
import 'package:coach_core/coach_core.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../app_test.dart' show app;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Mahlzeit per Siri: unbekannter Fehler ohne Klammer, niemand sagt sie doppelt', () async {
    final scope = await app(
      onboarded: true,
      overrides: [
        aiClientProvider.overrideWith(
          (ref) => AIClient(
            secrets: Secrets.memory({SecretKey.aiAppToken: 'tok'}),
            settings: ref.watch(settingsStoreProvider),
            transport: FakeHttpTransport((_) => throw StateError('errno 7')),
          ),
        ),
      ],
    ) as UncontrolledProviderScope;
    final container = scope.container;
    await container
        .read(settingsStoreProvider)
        .setString(SettingsKeys.workerURL, 'https://coach-ai.example.workers.dev');
    final answer = await VoiceShortcuts.answer(container, VoiceRequest.meal, 'Haferbrei', after: (_) {});
    expect(answer, VoiceAnswers.mealPending(''));
  });

  test('Anfrage lesen', () {
    expect(VoiceRequest.parse('today'), VoiceRequest.today);
    expect(VoiceRequest.parse('meal'), VoiceRequest.meal);
    expect(VoiceRequest.parse('water'), VoiceRequest.water);
    expect(VoiceRequest.parse('weight'), VoiceRequest.weight);
    expect(VoiceRequest.parse('nichts'), isNull);
    expect(VoiceRequest.parse(null), isNull);
  });

  test('Kanal und Einstieg wie im AppDelegate', () {
    final swift = File(p.join('ios', 'Runner', 'AppDelegate.swift')).readAsStringSync();
    expect(swift, contains('FlutterMethodChannel(name: "${VoiceShortcuts.channel.name}"'));
    expect(swift, contains('withEntrypoint: "siriShortcut"'));
    expect(swift, contains('libraryURI: "package:aironludi/services/background/voice_shortcuts.dart"'));
    for (final kind in VoiceRequest.values) {
      expect(swift, contains('SiriRequest.run(kind: "${kind.name}"'));
    }
  });

  test('Wasser eintragen: eigener Eintrag mit Mahlzeit nach Uhrzeit, zählt zum Wasser des Tages', () async {
    final db = CoachDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final meals = MealRepository(db);
    final now = DateTime(2026, 12, 21, 15, 30);
    final record = await VoiceShortcuts.logWater(meals, 330, now: now);
    expect(record.title, 'Wasser');
    expect(record.category, MealCategory.guess(hour: 15, minute: 30));
    final today = await meals.day(CalendarDay.fromDate(now));
    expect(today, hasLength(1));
    expect(Hydration.total([for (final meal in today) ...meal.items]).drinks, 330);
  });

  test('Bereiche für Siri und Sperrbildschirm sind Routen der App', () {
    final swift = File(p.join('ios', 'Shared', 'AppSection.swift')).readAsStringSync();
    final cases = RegExp(r'enum AppSection: String, AppEnum \{\s*case ([^\n]+)').firstMatch(swift)!.group(1)!;
    for (final name in cases.split(',').map((name) => name.trim())) {
      expect(AppRoute.fromUri(Uri.parse('coach://open/$name')), isNotNull, reason: name);
    }
  });
}
