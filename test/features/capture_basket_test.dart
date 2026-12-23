// Ernährung: Foto und Text (KI) landen im selben Korb wie Suche und Scan; „Prüfen“ öffnet alles zusammen im Editor.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:aironludi/data/db/database.dart';
import 'package:aironludi/data/repositories/meal_repository.dart';
import 'package:aironludi/data/secure/secret_store.dart';
import 'package:aironludi/data/settings/coach_settings.dart';
import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/features/nutrition/capture_views.dart';
import 'package:aironludi/features/nutrition/nutrition_controller.dart';
import 'package:aironludi/features/nutrition/product_search_screen.dart';
import 'package:aironludi/services/ai/ai_client.dart';
import 'package:aironludi/services/http/http_transport.dart';
import 'package:aironludi/services/nutrition/pending_analysis.dart';
import 'package:coach_core/coach_core.dart' hide Badge;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart' show ImageSource;

const _analysis = {
  'model': 'test',
  'provider': 'test',
  'output': {
    'titel': 'Nudeln mit Soße',
    'kategorie': 'abendessen',
    'hinweis': 'Portion geschätzt.',
    'vielleicht_vergessen': ['Parmesan'],
    'items': [
      {
        'name': 'Nudeln',
        'menge_g': 250,
        'sicherheit': 'mittel',
        'pro_100g': {'kcal': 150, 'protein_g': 5, 'kohlenhydrate_g': 30, 'fett_g': 1},
      },
      {
        'name': 'Tomatensoße',
        'menge_g': 120,
        'sicherheit': 'hoch',
        'pro_100g': {'kcal': 60, 'protein_g': 1, 'kohlenhydrate_g': 8, 'fett_g': 2},
      },
    ],
  },
};

/// Controller ohne Netz, nur für den Start der Erfassung.
Future<NutritionController> _plainController(WidgetTester tester) async {
  late NutritionController controller;
  await tester.runAsync(() async {
    final db = CoachDatabase(NativeDatabase.memory());
    final store = await SettingsStore.open(db);
    final folder = Directory.systemTemp.createTempSync('start');
    controller = NutritionController(
      meals: MealRepository(db),
      settings: CoachSettings(store),
      ai: AIClient(
        secrets: Secrets.memory(const {}),
        settings: store,
        transport: FakeHttpTransport((_) => HttpResponse(500, const [])),
      ),
      pendingStore: PendingAnalysisStore(store, folder: folder.path),
    );
    addTearDown(
      () => tester.runAsync(() async {
        controller.dispose();
        await store.close();
        await db.close();
        folder.deleteSync(recursive: true);
      }),
    );
  });
  return controller;
}

void main() {
  late CoachDatabase db;
  late SettingsStore store;
  late Directory temp;
  late NutritionController controller;

  Future<FoodLogResult? Function()> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      temp = Directory.systemTemp.createTempSync('basket');
      db = CoachDatabase(NativeDatabase.memory());
      store = await SettingsStore.open(db);
      await store.setString(SettingsKeys.workerURL, 'https://coach-ai.example.workers.dev');
      controller = NutritionController(
        meals: MealRepository(db),
        settings: CoachSettings(store),
        ai: AIClient(
          secrets: Secrets.memory(const {SecretKey.aiAppToken: 'test'}),
          settings: store,
          transport: FakeHttpTransport((_) => HttpResponse(200, utf8.encode(jsonEncode(_analysis)))),
        ),
        pendingStore: PendingAnalysisStore(store, folder: temp.path),
      );
    });
    addTearDown(
      () => tester.runAsync(() async {
        controller.dispose();
        await store.close();
        await db.close();
        temp.deleteSync(recursive: true);
      }),
    );
    FoodLogResult? result;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => result = await Navigator.of(context).push<FoodLogResult>(
                MaterialPageRoute(
                  builder: (_) => ProductSearchScreen(
                    own: [
                      MealItem(
                        name: 'Apfelschorle',
                        grams: 300,
                        isDrink: true,
                        source: MealItemSource.manual,
                        per100g: NutrientValues({Nutrient.kcal: 25}),
                      ),
                    ],
                    controller: controller,
                    capture: (_) async => CaptureAnalyze('Nudeln', Uint8List.fromList([1, 2, 3])),
                  ),
                ),
              ),
              child: const Text('öffnen'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('öffnen'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Apfelschorle hinzufügen'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.bySemanticsLabel('KI · Foto/Text'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('KI · Foto/Text'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pumpAndSettle();
    return () => result;
  }

  testWidgets('Start mit Kamera bzw. Scanner (Knöpfe am Sperrbildschirm) öffnet sie genau einmal', (tester) async {
    for (final start in FoodLogStart.values) {
      final opened = <FoodLogStart>[];
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          child: MaterialApp(
            home: ProductSearchScreen(
              controller: await _plainController(tester),
              start: start,
              capture: (_) async => fail('ohne Kamera geöffnet'),
              capturePhoto: (_) async {
                opened.add(FoodLogStart.photo);
                return null;
              },
              scan: (_) async {
                opened.add(FoodLogStart.scan);
                return null;
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(opened, [if (start == FoodLogStart.photo || start == FoodLogStart.scan) start], reason: start.name);
    }
  });

  testWidgets('„Mahlzeit fotografieren“ öffnet gleich die Kamera; nach einem Abbruch bleibt die Seite', (tester) async {
    final sources = <ImageSource>[];
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: CaptureScreen(
            startsCamera: true,
            pickPhoto: (source) async {
              sources.add(source);
              return null;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(sources, [ImageSource.camera]);
    expect(find.byType(CaptureScreen), findsOneWidget);
  });

  testWidgets('Kein Zugriff auf die Kamera: Hinweis statt Stille', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: CaptureScreen(
            startsCamera: true,
            pickPhoto: (_) async => throw PlatformException(code: 'camera_access_denied'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Kamera nicht verfügbar'), findsOneWidget);
  });

  testWidgets('Foto kommt zur Schorle in denselben Korb und wird mit ihr eingetragen', (tester) async {
    final result = await open(tester);
    expect(find.byType(ProductSearchScreen), findsOneWidget);
    expect(controller.draft, isNull);
    expect(find.textContaining('2 Lebensmittel erkannt (1 unsicher), Mengen geschätzt'), findsOneWidget);
    await tester.tap(find.text('Eintragen (3)'));
    await tester.pumpAndSettle();
    final items = (result() as FoodLogItems).items;
    expect(items.map((item) => (item.name, item.grams)), [
      ('Apfelschorle', 300.0),
      ('Nudeln', 250.0),
      ('Tomatensoße', 120.0),
    ]);
    expect(items[1].source, MealItemSource.ai);
    // Danach geht ein Ergebnis wieder in den Editor.
    expect(controller.collect, isNull);
  });

  testWidgets('„Prüfen“ nimmt alles mit in den Editor, samt Foto und Hinweisen', (tester) async {
    final result = await open(tester);
    await tester.tap(find.text('Prüfen'));
    await tester.pumpAndSettle();
    final review = (result() as FoodLogItems).review!;
    expect(review.items, hasLength(3));
    expect(review.photo, [1, 2, 3]);
    expect(review.hint, 'Portion geschätzt.');
    expect(review.possiblyMissing, ['Parmesan']);
  });
}
