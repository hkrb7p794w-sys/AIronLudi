// Angebote der Woche: Prospekt einlesen (Bilder in Teilen, PDF, Text), zusammenführen, speichern, in den Rezepten.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:aironludi/data/db/database.dart';
import 'package:aironludi/data/secure/secret_store.dart';
import 'package:aironludi/data/settings/coach_settings.dart';
import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/features/recipes/offer_controller.dart';
import 'package:aironludi/features/recipes/recipe_controller.dart';
import 'package:aironludi/services/ai/ai_client.dart';
import 'package:aironludi/services/http/http_transport.dart';
import 'package:coach_core/coach_core.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late CoachDatabase db;
  late SettingsStore store;
  late Directory folder;
  final now = DateTime(2026, 12, 11, 9);
  final today = CalendarDay.fromDate(now);

  setUp(() async {
    db = CoachDatabase(NativeDatabase.memory());
    store = await SettingsStore.open(db);
    await store.setString(AIClient.urlKey, 'https://coach.example.workers.dev');
    folder = Directory.systemTemp.createTempSync('offers');
  });

  tearDown(() async {
    await store.close();
    await db.close();
    folder.deleteSync(recursive: true);
  });

  /// Worker-Attrappe: antwortet je Anfrage mit [respond] und merkt sich die Anfragen.
  AIClient ai(List<Map<String, Object?>> bodies, Map<String, Object?> Function(Map<String, Object?> body) respond) =>
      AIClient(
        secrets: Secrets.memory({SecretKey.aiAppToken: 'app'}),
        settings: store,
        transport: FakeHttpTransport((request) {
          final body = (jsonDecode(utf8.decode(request.body!)) as Map).cast<String, Object?>();
          bodies.add(body);
          final output = respond(body);
          return HttpResponse(200, utf8.encode(jsonEncode({'output': output, 'model': 'test', 'provider': 'test'})));
        }),
      );

  OfferController controller() => OfferController(store: store, folder: () async => folder, clock: () => now);

  test('Bilder in Teilen zu je vier, ein Prospekt, gespeichert und wieder geladen', () async {
    final bodies = <Map<String, Object?>>[];
    var call = 0;
    final client = ai(bodies, (body) {
      call++;
      return {
        'markt': call == 1 ? 'Lidl' : '',
        'gueltig_von': '2026-12-14',
        'gueltig_bis': '2026-12-19',
        'angebote': [
          {'name': 'Angebot $call', 'preis': 1.99, 'gruppe': 'gemuese'},
          {'name': 'Rispentomaten', 'preis': 1.49, 'preis_vorher': 1.99, 'gruppe': 'gemuese'},
        ],
      };
    });
    final offers = controller()..setStore('');
    final pages = [
      for (var index = 0; index < 9; index++) Uint8List.fromList([index]),
    ];
    expect(await offers.scanImages(client, pages), isTrue);
    expect(bodies, hasLength(3));
    expect([for (final body in bodies) (body['images']! as List).length], [4, 4, 1]);
    expect(bodies.first['task'], 'offer_scan');
    expect((bodies.first['input']! as Map)['heute'], '2026-12-11');
    final catalog = offers.current.single;
    expect(catalog.store, 'Lidl');
    expect(catalog.validTo, const CalendarDay(2026, 12, 19));
    // Gleiches Angebot aus mehreren Teilen nur einmal.
    expect(catalog.offers.where((offer) => offer.name == 'Rispentomaten'), hasLength(1));
    expect(catalog.offers, hasLength(4));
    expect(offers.lastResult, '4 Angebote von Lidl übernommen.');

    final reloaded = controller();
    await reloaded.load();
    expect(reloaded.current.single.offers, hasLength(4));
  });

  test('gleicher Markt wird ergänzt, eingegebener Markt gilt, Text und Grenzen', () async {
    final bodies = <Map<String, Object?>>[];
    final client = ai(
      bodies,
      (body) => {
        'markt': 'LIDL Dienstleistung',
        'angebote': [
          {'name': (body['input']! as Map).containsKey('text') ? 'Quark' : 'Lachsfilet', 'preis': 2.99},
        ],
      },
    );
    final offers = controller()..setStore('Lidl');
    expect(store.string(SettingsKeys.recipesOfferStore), 'Lidl');
    await offers.scanImages(client, [
      Uint8List.fromList([1]),
    ]);
    await offers.scanText(client, 'Quark 500 g 0,79 € statt 1,19 €');
    expect((bodies.last['input']! as Map)['text'], 'Quark 500 g 0,79 € statt 1,19 €');
    expect((bodies.last['input']! as Map)['markt'], 'Lidl');
    expect(bodies.last.containsKey('images'), isFalse);
    expect(offers.current, hasLength(1));
    expect(offers.current.single.offers.map((offer) => offer.name), ['Lachsfilet', 'Quark']);

    // Zu kurzer Text und zu großes PDF gehen gar nicht erst an die KI.
    final before = bodies.length;
    expect(await offers.scanText(client, 'kurz'), isFalse);
    expect(offers.errorMessage, contains('Text des Prospekts'));
    expect(await offers.scanPdf(client, Uint8List(GroceryOffers.maxPdfBytes + 1)), isFalse);
    expect(offers.errorMessage, contains('PDF ist größer'));
    expect(bodies.length, before);

    await offers.scanPdf(client, Uint8List.fromList([0x25, 0x50, 0x44, 0x46]));
    expect(((bodies.last['images']! as List).single as Map)['mimeType'], 'application/pdf');
  });

  test('Entfernen, abgelaufene Prospekte fallen beim Laden weg, Schalter', () async {
    final client = ai(
      [],
      (_) => {
        'markt': 'Edeka',
        'gueltig_von': '2026-12-07',
        'gueltig_bis': '2026-12-12',
        'angebote': [
          {'name': 'Hähnchenbrustfilet', 'preis': 6.99, 'gruppe': 'fleisch'},
          {'name': 'Gurke', 'preis': 0.69, 'gruppe': 'gemuese'},
        ],
      },
    );
    final offers = controller();
    await offers.scanImages(client, [
      Uint8List.fromList([1]),
    ]);
    final catalog = offers.current.single;
    await offers.removeOffer(catalog.id, catalog.offers.first.id);
    expect(offers.current.single.offers.map((offer) => offer.name), ['Gurke']);

    // Vegetarisch: das Fleisch-Angebot ginge ohnehin nicht an die Rezepte.
    expect(
      offers.forRecipes(from: today, to: today.adding(6), diet: Diet.vegetarian, allergens: const {}),
      hasLength(1),
    );
    offers.setUse(false);
    expect(store.boolValue(SettingsKeys.recipesOffersIgnored), isTrue);
    expect(offers.forRecipes(from: today, to: today.adding(6), diet: Diet.omnivore, allergens: const {}), isEmpty);
    expect(controller().use, isFalse);

    // Drei Tage später ist der Prospekt abgelaufen.
    final later = OfferController(
      store: store,
      folder: () async => folder,
      clock: () => now.add(const Duration(days: 3)),
    );
    await later.load();
    expect(later.current, isEmpty);
    expect(jsonDecode(File('${folder.path}/offers.json').readAsStringSync()), isEmpty);

    await offers.removeCatalog(catalog.id);
    expect(offers.current, isEmpty);
  });

  test('unlesbares Foto: kein Hinweis auf die Verbindung', () async {
    final client = ai([], (_) => throw StateError('invalid image data'));
    final offers = controller();
    expect(
      await offers.scanImages(client, [
        Uint8List.fromList([1]),
      ]),
      isFalse,
    );
    expect(offers.errorMessage, 'Das Auswerten hat nicht geklappt. Bitte versuche es noch einmal.');
  });

  test('Fehler des Workers: verständliche Meldung, nichts gespeichert', () async {
    final client = AIClient(
      secrets: Secrets.memory({SecretKey.aiAppToken: 'app'}),
      settings: store,
      transport: FakeHttpTransport(
        (_) => HttpResponse(
          502,
          utf8.encode(jsonEncode({'error': 'KI-Antwort war nicht brauchbar', 'code': 'ai_invalid'})),
        ),
      ),
    );
    final offers = controller();
    expect(
      await offers.scanImages(client, [
        Uint8List.fromList([1]),
      ]),
      isFalse,
    );
    expect(offers.errorMessage, isNotNull);
    expect(offers.current, isEmpty);
  });

  test('Rezeptideen bekommen die Angebote und nennen, wie viele Zutaten daraus stammen', () async {
    final bodies = <Map<String, Object?>>[];
    final client = ai(bodies, (body) {
      final days = ((body['input']! as Map)['days'] as List).cast<Map<String, Object?>>();
      return {
        'tage': [
          for (final day in days)
            {
              'datum': day['datum'],
              'gerichte': [
                {
                  'titel': 'Lachs mit Tomaten',
                  'mahlzeit': 'abendessen',
                  'minuten': 20,
                  'zubereitung': ['Garen.'],
                  'zutaten': [
                    {
                      'name': 'Lachsfilet',
                      'menge_g': 400,
                      'naehrwerte_100g': {'kcal': 200, 'protein_g': 20, 'carbs_g': 0, 'fat_g': 13},
                    },
                    {
                      'name': 'Tomaten',
                      'menge_g': 300,
                      'naehrwerte_100g': {'kcal': 20, 'protein_g': 1, 'carbs_g': 3, 'fat_g': 0},
                    },
                  ],
                },
              ],
            },
        ],
      };
    });
    final settings = CoachSettings(store);
    final recipes = RecipeController(store: store, folder: () async => folder, clock: () => now)
      ..setPeriod(start: today, days: 1);
    recipes.update(settings: settings, garminProfile: null, meals: const []);
    final offers = <StoreOffer>[
      (store: 'Lidl', offer: GroceryOffer(name: 'Lachs', price: 3.99, regularPrice: 5.99)),
      (store: 'Lidl', offer: GroceryOffer(name: 'Rispentomaten', price: 1.49)),
    ];
    await recipes.generate(ai: client, settings: settings, favorites: const [], offers: offers);
    // Erst das Wochenmenü, dann die Rezepte – beide kennen die Angebote.
    expect([for (final body in bodies) body['task']], ['weekly_menu', 'weekly_recipes']);
    final lines = ['Lachs (3,99 € statt 5,99 € (−33 %)) bei Lidl', 'Rispentomaten (1,49 €) bei Lidl'];
    expect((bodies.first['input']! as Map)['angebote'], lines);
    final input = bodies.last['input']! as Map;
    expect(input['angebote'], lines);
    expect(recipes.plan!.notes, contains('Angebote: 2 Zutaten im Angebot bei Lidl.'));

    // Neu erstellen ohne Angebote: kein alter Hinweis.
    await recipes.generate(ai: client, settings: settings, favorites: const []);
    expect(recipes.plan!.notes.where((note) => note.startsWith(RecipeController.offerNotePrefix)), isEmpty);
    expect((bodies.last['input']! as Map).containsKey('angebote'), isFalse);
  });

  group('Automatisch suchen', () {
    /// Worker-Attrappe mit Status: [respond] liefert (Status, Antwort).
    AIClient aiWith(
      List<Map<String, Object?>> bodies,
      (int, Map<String, Object?>) Function(Map<String, Object?>) respond,
    ) => AIClient(
      secrets: Secrets.memory({SecretKey.aiAppToken: 'app'}),
      settings: store,
      transport: FakeHttpTransport((request) {
        final body = (jsonDecode(utf8.decode(request.body!)) as Map).cast<String, Object?>();
        bodies.add(body);
        final (status, response) = respond(body);
        return HttpResponse(status, utf8.encode(jsonEncode(response)));
      }),
    );

    Map<String, Object?> found(String store) => {
      'output': {
        'markt': store,
        'gueltig_von': '2026-12-10',
        'gueltig_bis': '2026-12-12',
        'angebote': [
          {'name': 'Lachsfilet $store', 'preis': 3.99, 'preis_vorher': 5.99, 'gruppe': 'fisch'},
        ],
        'suchanfragen': ['$store Angebote diese Woche'],
      },
      'model': 'test',
      'provider': 'gemini',
    };

    test('sucht jeden Markt einmal je Angebotswechsel und ersetzt die alte Suche', () async {
      final bodies = <Map<String, Object?>>[];
      final client = aiWith(bodies, (body) => (200, found('${(body['input']! as Map)['markt']}')));
      final offers = controller()..setStore('Lidl, Edeka');
      await offers.refreshAuto(client);
      expect([for (final body in bodies) body['task']], ['offer_search', 'offer_search']);
      expect(
        [for (final body in bodies) body['input']],
        [
          {'heute': '2026-12-11', 'markt': 'Lidl'},
          {'heute': '2026-12-11', 'markt': 'Edeka'},
        ],
      );
      expect(offers.current.map((catalog) => catalog.store), unorderedEquals(['Lidl', 'Edeka']));
      final lidl = offers.current.firstWhere((catalog) => catalog.store == 'Lidl');
      expect(lidl.source, OfferSource.web);
      expect(lidl.searchQueries, ['Lidl Angebote diese Woche']);
      expect(offers.searchError, isNull);

      // Schon gesucht: keine neue Anfrage, auch nicht nach dem Neuladen.
      await offers.refreshAuto(client);
      final reloaded = controller();
      await reloaded.load();
      await reloaded.refreshAuto(client);
      expect(bodies, hasLength(2));
      expect(reloaded.current, hasLength(2));

      // „Jetzt suchen“: neu, die alte Suche desselben Markts fällt weg.
      await reloaded.refreshAuto(client, trigger: AITrigger.user, force: true);
      expect(bodies, hasLength(4));
      expect(reloaded.current, hasLength(2));
    });

    test('Bildschirm verlassen während der Suche: Ergebnis wird trotzdem gespeichert', () async {
      final client = aiWith([], (body) => (200, found('Lidl')));
      final offers = controller()..setStore('Lidl');
      final search = offers.refreshAuto(client);
      offers.dispose();
      await search;
      final reloaded = controller();
      await reloaded.load();
      expect(reloaded.current.single.store, 'Lidl');
    });

    test('gefundene Angebote entfernt: bis zum nächsten Angebotswechsel keine neue Suche', () async {
      final bodies = <Map<String, Object?>>[];
      var clock = now;
      final client = aiWith(bodies, (body) => (200, found('Lidl')));
      OfferController make() => OfferController(store: store, folder: () async => folder, clock: () => clock);
      final offers = make()..setStore('Lidl');
      await offers.refreshAuto(client);
      expect(bodies, hasLength(1));
      await offers.removeCatalog(offers.current.single.id);
      await offers.refreshAuto(client);
      // Auch nach einem Neustart nicht vor Montag.
      clock = DateTime(2026, 12, 13, 20);
      await make().refreshAuto(client);
      expect(bodies, hasLength(1));
      clock = DateTime(2026, 12, 14, 7);
      final monday = make();
      await monday.refreshAuto(client);
      expect(bodies, hasLength(2));

      // Letztes Angebot einzeln entfernt: wie den ganzen Katalog.
      final catalog = monday.current.single;
      await monday.removeOffer(catalog.id, catalog.offers.single.id);
      await monday.refreshAuto(client);
      expect(bodies, hasLength(2));
      // „Jetzt suchen“ geht trotzdem.
      await monday.refreshAuto(client, trigger: AITrigger.user, force: true);
      expect(bodies, hasLength(3));
    });

    test('wartet auf das Laden: Gespeichertes wird nicht noch einmal gesucht', () async {
      final bodies = <Map<String, Object?>>[];
      final client = aiWith(bodies, (body) => (200, found('Lidl')));
      final first = controller()..setStore('Lidl');
      await first.refreshAuto(client);
      expect(bodies, hasLength(1));
      // Neuer Bildschirm: Laden und Suchen fast gleichzeitig (z. B. sofort „Rezepte erstellen“).
      final second = controller();
      unawaited(second.load());
      await second.refreshAuto(client, trigger: AITrigger.user);
      expect(bodies, hasLength(1));
      expect(second.current, hasLength(1));
    });

    test('gleichzeitige Aufrufe warten auf dieselbe Suche', () async {
      final bodies = <Map<String, Object?>>[];
      final client = aiWith(bodies, (body) => (200, found('Lidl')));
      final offers = controller()..setStore('Lidl');
      await Future.wait([offers.refreshAuto(client), offers.refreshAuto(client, trigger: AITrigger.user)]);
      expect(bodies, hasLength(1));
    });

    test('ausgeschaltet, ohne Markt oder bei „Nur auf Anfrage“ beim Öffnen: keine Anfrage', () async {
      final bodies = <Map<String, Object?>>[];
      final client = aiWith(bodies, (body) => (200, found('Lidl')));
      await controller().refreshAuto(client);
      final off = controller()
        ..setStore('Lidl')
        ..setAuto(false);
      await off.refreshAuto(client);
      expect(controller().auto, isFalse);
      expect(bodies, isEmpty);

      final onRequest = controller()..setAuto(true);
      client.settings = () => const AISettings(mode: AIMode.onRequest);
      await onRequest.refreshAuto(client);
      expect(bodies, isEmpty);
      // Beim Erstellen der Rezepte (angetippt) schon.
      await onRequest.refreshAuto(client, trigger: AITrigger.user);
      expect(bodies, hasLength(1));
    });

    test('nichts gefunden: Hinweis, sechs Stunden Pause, dann erneut', () async {
      final bodies = <Map<String, Object?>>[];
      var clock = now;
      final client = aiWith(bodies, (body) => (502, {'error': 'KI-Antwort war nicht brauchbar', 'code': 'ai_invalid'}));
      OfferController make() => OfferController(store: store, folder: () async => folder, clock: () => clock);
      final offers = make()..setStore('Lidl');
      await offers.refreshAuto(client);
      expect(bodies, hasLength(1));
      expect(offers.searchError, 'Für Lidl wurden gerade keine aktuellen Angebote gefunden.');
      expect(offers.current, isEmpty);

      // Auch nach einem Neustart erst nach der Pause.
      clock = now.add(const Duration(hours: 5));
      await make().refreshAuto(client);
      expect(bodies, hasLength(1));
      clock = now.add(OfferController.retryAfter);
      await make().refreshAuto(client);
      expect(bodies, hasLength(2));
    });

    test('verständliche Fehler', () {
      expect(OfferController.searchFailure('Lidl', status: 400, code: null), contains('ab Version 0.8.0'));
      expect(OfferController.searchFailure('Lidl', status: 502, code: 'ai_unavailable'), contains('Google Gemini'));
      expect(OfferController.searchFailure('Lidl', status: 429, code: null), isNull);
    });

    test('eingelesener Prospekt bleibt neben der Suche, Markt nur bei genau einem', () async {
      final bodies = <Map<String, Object?>>[];
      final client = aiWith(
        bodies,
        (body) => body['task'] == 'offer_search'
            ? (200, found('Lidl'))
            : (
                200,
                {
                  'output': {
                    'markt': 'Edeka',
                    'angebote': [
                      {'name': 'Butter', 'preis': 1.99},
                    ],
                  },
                  'model': 'test',
                  'provider': 'test',
                },
              ),
      );
      final offers = controller()..setStore('Lidl, Edeka');
      await offers.refreshAuto(client);
      expect(await offers.scanText(client, 'Butter 250 g 1,99 €'), isTrue);
      // Zwei Märkte eingetragen: die KI erkennt den Markt des Prospekts.
      expect((bodies.last['input']! as Map).containsKey('markt'), isFalse);
      expect(offers.current.map((catalog) => (catalog.store, catalog.source)), contains(('Edeka', OfferSource.text)));
      expect(offers.current.where((catalog) => catalog.source == OfferSource.web), hasLength(2));
    });

    test('Rezepte: gesucht wird erst, wenn die Anfrage startet', () async {
      final bodies = <Map<String, Object?>>[];
      final client = aiWith(bodies, (body) {
        if (body['task'] == 'offer_search') return (200, found('Lidl'));
        final day = (((body['input']! as Map)['days'] as List).first as Map).cast<String, Object?>();
        return (
          200,
          {
            'output': {
              'tage': [
                {
                  'datum': day['datum'],
                  'gerichte': [
                    {
                      'titel': 'Lachs mit Reis',
                      'mahlzeit': 'abendessen',
                      'minuten': 20,
                      'zubereitung': ['Garen.'],
                      'zutaten': [
                        {
                          'name': 'Lachsfilet',
                          'menge_g': 400,
                          'naehrwerte_100g': {'kcal': 200, 'protein_g': 20, 'carbs_g': 0, 'fat_g': 13},
                        },
                      ],
                    },
                  ],
                },
              ],
            },
            'model': 'test',
            'provider': 'test',
          },
        );
      });
      final settings = CoachSettings(store);
      final recipes = RecipeController(store: store, folder: () async => folder, clock: () => now)
        ..setPeriod(start: today, days: 1);
      recipes.update(settings: settings, garminProfile: null, meals: const []);
      final offers = controller()..setStore('Lidl');
      await recipes.generate(
        ai: client,
        settings: settings,
        favorites: const [],
        loadOffers: () async {
          expect(recipes.isWorking, isTrue);
          await offers.refreshAuto(client, trigger: AITrigger.user);
          return offers.forRecipes(
            from: today,
            to: today,
            diet: settings.nutrition.diet,
            allergens: settings.recipes.allergens,
          );
        },
      );
      expect([for (final body in bodies) body['task']], ['offer_search', 'weekly_menu', 'weekly_recipes']);
      expect((bodies.last['input']! as Map)['angebote'], ['Lachsfilet Lidl (3,99 € statt 5,99 € (−33 %)) bei Lidl']);
    });
  });
}
