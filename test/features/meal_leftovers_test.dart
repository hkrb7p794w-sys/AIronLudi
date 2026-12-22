// Reste-Foto nach dem Essen und Anteil beim Foto-Eintrag (Wunsch vom 21.12.2026).
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:aironludi/data/db/database.dart';
import 'package:aironludi/data/repositories/meal_repository.dart';
import 'package:aironludi/data/secure/secret_store.dart';
import 'package:aironludi/data/settings/coach_settings.dart';
import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/features/nutrition/meal_editor.dart';
import 'package:aironludi/features/nutrition/meal_leftovers_views.dart';
import 'package:aironludi/features/nutrition/nutrition_controller.dart';
import 'package:aironludi/services/ai/ai_client.dart';
import 'package:aironludi/services/http/http_transport.dart';
import 'package:aironludi/services/nutrition/open_food_facts_client.dart';
import 'package:aironludi/services/nutrition/pending_analysis.dart';
import 'package:aironludi/services/providers.dart';
import 'package:coach_core/coach_core.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

/// Antwort der KI auf `meal_leftovers`: 100 g Nudeln übrig, Soße aufgegessen.
const _leftovers = {
  'model': 'test',
  'provider': 'test',
  'output': {
    'reste': [
      {'nr': 1, 'rest_g': 100},
      {'nr': 2, 'rest_g': 0},
    ],
    'hinweis': '',
  },
};

void main() {
  late CoachDatabase db;
  late SettingsStore store;
  late AIClient ai;
  late Directory temp;
  late NutritionController model;
  final photo = Uint8List.fromList([0xFF, 0xD8, 1, 2, 3]);
  final requests = <HttpRequest>[];

  setUpAll(() => initializeDateFormatting('de_DE'));

  setUp(() async {
    db = CoachDatabase(NativeDatabase.memory());
    store = await SettingsStore.open(db);
    await store.setString(SettingsKeys.workerURL, 'https://coach-ai.example.workers.dev');
    temp = Directory.systemTemp.createTempSync('leftovers');
    requests.clear();
    ai = AIClient(
      secrets: Secrets.memory({SecretKey.aiAppToken: 'tok'}),
      settings: store,
      transport: FakeHttpTransport((request) {
        requests.add(request);
        return HttpResponse(200, utf8.encode(jsonEncode(_leftovers)));
      }),
    );
    model = NutritionController(
      meals: MealRepository(db),
      settings: CoachSettings(store)..profile = UserProfile.seasonPlan,
      ai: ai,
      openFoodFacts: OpenFoodFactsClient(transport: FakeHttpTransport((_) => HttpResponse(404, const []))),
      pendingStore: PendingAnalysisStore(store, folder: temp.path),
      clock: () => DateTime(2026, 12, 21, 13),
    );
  });

  tearDown(() async {
    await store.close();
    await db.close();
    temp.deleteSync(recursive: true);
  });

  List<MealItem> pasta() => [
    MealItem(
      name: 'Nudeln gekocht',
      grams: 250,
      source: MealItemSource.ai,
      per100g: NutrientValues({Nutrient.kcal: 150}),
    ),
    MealItem(name: 'Tomatensoße', grams: 150, source: MealItemSource.ai, per100g: NutrientValues({Nutrient.kcal: 60})),
  ];

  test('Controller: Foto und Positionen an meal_leftovers, Reste abgezogen', () async {
    final result = await model.leftovers(pasta(), photo);
    expect(result, isNotNull);
    expect(result!.items.map((item) => item.grams), [150, 150]);
    expect(result.items.first.plannedGrams, 250);
    expect(result.summary, 'Übrig: 100 g Nudeln gekocht');
    final body = utf8.decode(requests.single.body!);
    expect(body, contains('meal_leftovers'));
    expect(body, contains('"positionen"'));
    expect(body, contains('"images"'));
  });

  Future<MealDraft> openEditor(WidgetTester tester, MealDraft draft) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          aiClientProvider.overrideWithValue(ai),
          leftoverPhotoProvider.overrideWithValue((_) async => photo),
        ],
        child: MaterialApp(
          home: MealEditorScreen(draft: draft, controller: model, foods: const []),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return draft;
  }

  testWidgets('„Sichern“ doppelt getippt: nur eine Mahlzeit', (tester) async {
    await openEditor(tester, MealDraft(title: 'Nudeln', category: MealCategory.lunch, hint: '', items: pasta()));
    final save = tester.widget<TextButton>(find.widgetWithText(TextButton, 'Sichern'));
    await tester.runAsync(() async {
      save.onPressed!();
      save.onPressed!();
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    final stored = await tester.runAsync(() => MealRepository(db).all());
    expect(stored, hasLength(1));
  });

  testWidgets('neue Mahlzeit vom Foto: „Wie viel isst du davon?“ statt „Menge für alle“', (tester) async {
    final draft = await openEditor(
      tester,
      MealDraft(title: 'Nudeln', category: MealCategory.lunch, hint: '', items: pasta(), photo: photo),
    );
    final header = find.textContaining('WIE VIEL ISST DU DAVON?');
    await tester.dragUntilVisible(header, find.byType(ListView).first, const Offset(0, -200));
    await tester.pumpAndSettle();
    expect(header, findsOneWidget);
    expect(find.text('MENGE FÜR ALLE'), findsNothing);
    await tester.tap(find.text('50 %'));
    await tester.pumpAndSettle();
    expect(draft.items.map((item) => item.grams), [125, 75]);
    expect(find.textContaining('50 % VON 400 G'), findsOneWidget);
  });

  testWidgets('Reste fotografieren: Kamera, KI, angepasste Mengen und Zusammenfassung', (tester) async {
    final draft = await openEditor(
      tester,
      MealDraft(title: 'Nudeln', category: MealCategory.lunch, hint: '', items: pasta(), photo: photo),
    );
    final tile = find.byKey(const ValueKey('nutrition:reste'));
    await tester.dragUntilVisible(tile, find.byType(ListView).first, const Offset(0, -200));
    await tester.pumpAndSettle();
    await tester.tap(tile);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reste fotografieren').last);
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(draft.items.map((item) => item.grams), [150, 150]);
    expect(find.textContaining('Übrig: 100 g Nudeln gekocht'), findsOneWidget);
  });
}
