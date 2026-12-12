// Angebote aus Supermarkt-Prospekten (neue Funktion, kein Swift-Vorbild; docs/decisions.md, „Angebote der Woche“).
import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

/// Freitag, 11.12.2026.
const today = CalendarDay(2026, 12, 11);
final created = DateTime.utc(2026, 12, 11, 9);

GroceryOffer offer(String name, {double? price, double? regular, String? group, String? quantity}) =>
    GroceryOffer(name: name, price: price, regularPrice: regular, group: group, quantity: quantity);

OfferCatalog catalogOf(List<GroceryOffer> offers, {String store = 'Lidl', CalendarDay? from, CalendarDay? to}) =>
    OfferCatalog(
      store: store,
      validFrom: from ?? today,
      validTo: to ?? today.adding(6),
      created: created,
      source: OfferSource.photo,
      offers: offers,
    );

void main() {
  group('Preise', () {
    test('Zahl und deutsche Schreibweisen', () {
      expect(GroceryOffers.price(const JsonValue(1.99)), 1.99);
      expect(GroceryOffers.price(const JsonValue('1,99')), 1.99);
      expect(GroceryOffers.price(const JsonValue('1,99 €')), 1.99);
      expect(GroceryOffers.price(const JsonValue('2.49EUR')), 2.49);
      expect(GroceryOffers.price(const JsonValue('-,99')), 0.99);
      expect(GroceryOffers.price(const JsonValue('2,-')), 2);
      expect(GroceryOffers.price(const JsonValue('3')), 3);
    });

    test('Unlesbares und Unglaubhaftes fällt weg', () {
      expect(GroceryOffers.price(null), isNull);
      expect(GroceryOffers.price(const JsonValue('ab 1,99')), isNull);
      expect(GroceryOffers.price(const JsonValue(0)), isNull);
      expect(GroceryOffers.price(const JsonValue(-1)), isNull);
      expect(GroceryOffers.price(const JsonValue(999)), isNull);
      expect(GroceryOffers.price(const JsonValue('')), isNull);
    });

    test('Ersparnis und Zusammenfassung', () {
      final value = offer('Hähnchenbrustfilet', price: 6.99, regular: 9.99, quantity: '1 kg');
      expect(value.discountPercent, 30);
      expect(value.summary, '1 kg · 6,99 € statt 9,99 € (−30 %)');
      expect(offer('Gurke', price: 0.69).summary, '0,69 €');
      expect(offer('Gurke').summary, '');
      expect(offer('Gurke', price: 0.69, regular: 0.5).discountPercent, isNull);
    });
  });

  group('Antwort lesen', () {
    test('Angebote, Markt und Gültigkeit aus dem Prospekt', () {
      final catalog = GroceryOffers.catalog(
        const JsonValue({
          'markt': 'Lidl',
          'gueltig_von': '2026-12-14',
          'gueltig_bis': '2026-12-19',
          'angebote': [
            {
              'name': 'Hähnchenbrustfilet',
              'marke': 'Metzgerfrisch',
              'preis': 6.99,
              'preis_vorher': '9,99',
              'menge': '1 kg',
              'gruppe': 'fleisch',
              'bedingung': 'mit App',
            },
            {'name': 'Rispentomaten', 'preis': '1,49', 'menge': '500 g', 'gruppe': 'gemuese'},
            // Doppelt (andere Seite des Prospekts) und ohne Namen: fallen weg.
            {'name': 'Rispentomaten', 'preis': 1.49},
            {'name': '', 'preis': 1},
            {'name': 'Skyr', 'preis': 'unlesbar', 'gruppe': 'quatsch'},
          ],
        }),
        today: today,
        created: created,
        source: OfferSource.photo,
      )!;
      expect(catalog.store, 'Lidl');
      expect(catalog.validFrom, const CalendarDay(2026, 12, 14));
      expect(catalog.validTo, const CalendarDay(2026, 12, 19));
      expect(catalog.offers.map((offer) => offer.name), ['Hähnchenbrustfilet', 'Rispentomaten', 'Skyr']);
      final chicken = catalog.offers.first;
      expect(chicken.brand, 'Metzgerfrisch');
      expect(chicken.regularPrice, 9.99);
      expect(chicken.condition, 'mit App');
      expect(chicken.group, 'fleisch');
      final skyr = catalog.offers.last;
      expect(skyr.price, isNull);
      expect(skyr.group, isNull);
    });

    test('Eingegebener Markt hat Vorrang; ohne Angebote kein Prospekt', () {
      final catalog = GroceryOffers.catalog(
        const JsonValue({
          'markt': 'Lidl Dienstleistung',
          'angebote': [
            {'name': 'Quark', 'preis': 0.79},
          ],
        }),
        today: today,
        created: created,
        source: OfferSource.text,
        store: ' Lidl ',
      )!;
      expect(catalog.store, 'Lidl');
      expect(catalog.source, OfferSource.text);
      expect(
        GroceryOffers.catalog(
          const JsonValue({'angebote': <Object?>[]}),
          today: today,
          created: created,
          source: OfferSource.photo,
        ),
        isNull,
      );
    });

    test('Ohne lesbares Datum eine Woche ab heute', () {
      final (from, to) = GroceryOffers.validity(from: null, to: null, today: today);
      expect(from, today);
      expect(to, today.adding(6));
    });

    test('Abgelaufenes, verdrehtes oder zu langes Datum wird ersetzt', () {
      // Ende schon vorbei: eine Woche ab heute.
      expect(GroceryOffers.validity(from: today.adding(-10), to: today.adding(-4), today: today), (
        today.adding(-10),
        today.adding(6),
      ));
      // Ende vor dem Beginn.
      expect(GroceryOffers.validity(from: today.adding(3), to: today.adding(1), today: today), (
        today.adding(3),
        today.adding(9),
      ));
      // Beginn weit weg (falsches Jahr gelesen).
      expect(GroceryOffers.validity(from: const CalendarDay(2025, 12, 14), to: null, today: today), (
        today,
        today.adding(6),
      ));
      // Über einen Monat gültig ist unglaubhaft.
      expect(GroceryOffers.validity(from: today, to: today.adding(60), today: today), (today, today.adding(6)));
    });

    test('Teile eines Prospekts zusammenführen', () {
      final first = catalogOf([offer('Quark', price: 0.79)], store: '', from: today, to: today.adding(3));
      final second = catalogOf(
        [offer('Quark', price: 0.79), offer('Lachsfilet', price: 3.99)],
        store: 'Aldi Süd',
        from: today.adding(1),
        to: today.adding(6),
      );
      final merged = GroceryOffers.merged([first, second])!;
      expect(merged.store, 'Aldi Süd');
      expect(merged.validFrom, today);
      expect(merged.validTo, today.adding(6));
      expect(merged.offers.map((offer) => offer.name), ['Quark', 'Lachsfilet']);
      expect(GroceryOffers.merged([]), isNull);
    });

    test('Speichern und Laden', () {
      final catalog = catalogOf([
        offer('Hähnchenbrustfilet', price: 6.99, regular: 9.99, group: 'fleisch', quantity: '1 kg'),
        offer('Gurke'),
      ]);
      final loaded = OfferCatalog.listFromJson([catalog.toJson(), 'kaputt', <String, Object?>{}]);
      expect(loaded, [catalog]);
    });

    test('Eingabe für die KI', () {
      expect(GroceryOffers.scanInput(today: today), {'heute': '2026-12-11'});
      expect(GroceryOffers.scanInput(today: today, store: ' Edeka ', text: ' Butter 1,99 '), {
        'heute': '2026-12-11',
        'markt': 'Edeka',
        'text': 'Butter 1,99',
      });
    });
  });

  group('Auswahl für die Rezepte', () {
    final catalog = catalogOf([
      offer('Schokolade', price: 0.99, regular: 1.99, group: 'suess'),
      offer('Rispentomaten', price: 1.49, regular: 1.99, group: 'gemuese'),
      offer('Lachsfilet', price: 3.99, regular: 5.99, group: 'fisch'),
      offer('Rinderhackfleisch', price: 4.44, regular: 4.99, group: 'fleisch'),
      offer('Speisequark', price: 0.79, group: 'milch'),
      offer('Erdnussbutter', price: 2.29, group: 'nuesse'),
    ]);

    test('Eiweißquellen zuerst, dann nach Ersparnis; ohne Süßes', () {
      final selected = GroceryOffers.forRecipes(
        [catalog],
        from: today,
        to: today.adding(6),
        diet: Diet.omnivore,
        allergens: const {},
      );
      expect(selected.map((entry) => entry.offer.name), [
        'Lachsfilet',
        'Rinderhackfleisch',
        'Speisequark',
        'Rispentomaten',
        'Erdnussbutter',
      ]);
      expect(selected.first.store, 'Lidl');
    });

    test('Ernährungsweise und Allergene wie bei den Rezepten', () {
      final selected = GroceryOffers.forRecipes(
        [catalog],
        from: today,
        to: today.adding(6),
        diet: Diet.vegetarian,
        allergens: const {Allergen.peanuts},
      );
      expect(selected.map((entry) => entry.offer.name), ['Speisequark', 'Rispentomaten']);
      final vegan = GroceryOffers.forRecipes(
        [catalog],
        from: today,
        to: today.adding(6),
        diet: Diet.vegan,
        allergens: const {},
      );
      expect(vegan.map((entry) => entry.offer.name), ['Rispentomaten', 'Erdnussbutter']);
    });

    test('Nur Prospekte, die im Zeitraum gelten', () {
      final nextWeek = GroceryOffers.forRecipes(
        [catalog],
        from: today.adding(7),
        to: today.adding(13),
        diet: Diet.omnivore,
        allergens: const {},
      );
      expect(nextWeek, isEmpty);
    });

    test('Höchstens 40 Angebote', () {
      final many = catalogOf([for (var index = 0; index < 60; index++) offer('Gemüse Nr. $index', group: 'gemuese')]);
      expect(
        GroceryOffers.forRecipes([many], from: today, to: today, diet: Diet.omnivore, allergens: const {}).length,
        GroceryOffers.maxForRecipes,
      );
    });

    test('Zeilen für die KI', () {
      final lines = GroceryOffers.recipeLines([
        (store: 'Lidl', offer: offer('Lachsfilet', price: 3.99, regular: 5.99, quantity: '250 g')),
        (store: 'Prospekt', offer: offer('Gurke')),
      ]);
      expect(lines, ['Lachsfilet (250 g · 3,99 € statt 5,99 € (−33 %)) bei Lidl', 'Gurke']);
    });

    test('In die Anfrage der Rezepte nur mit Angeboten', () {
      Map<String, Object?> input(List<String> offers) => RecipePlanner.input(
        days: const [],
        preferences: RecipePreferences(),
        diet: Diet.omnivore,
        goal: 'Gewicht halten',
        gaps: const [],
        favorites: const [],
        offers: offers,
      );
      expect(input(const []).containsKey('angebote'), isFalse);
      expect(input(const ['Lachsfilet (3,99 €) bei Lidl'])['angebote'], ['Lachsfilet (3,99 €) bei Lidl']);
    });

    test('Abgelaufene Prospekte fallen weg, neueste zuerst', () {
      final old = catalogOf([offer('Quark')], from: today.adding(-8), to: today.adding(-1));
      final newer = OfferCatalog(
        store: 'Edeka',
        validFrom: today,
        validTo: today.adding(5),
        created: created.add(const Duration(hours: 1)),
        source: OfferSource.pdf,
        offers: [offer('Quark')],
      );
      expect(GroceryOffers.current([old, catalog, newer], today: today), [newer, catalog]);
      expect(GroceryOffers.validUntil(catalog), 'bis 17.12.');
    });
  });

  group('Zutaten zuordnen', () {
    const hits = [
      ('Tomaten', 'Rispentomaten'),
      ('Tomate', 'Cherry-Tomaten'),
      ('Zwiebeln', 'Gemüsezwiebeln'),
      ('Hähnchenbrustfilet', 'Hähnchen-Brustfilet'),
      ('Hähnchenbrust', 'Hähnchenbrustfilet'),
      ('Hähnchenbrustfilet', 'Hähnchen'),
      ('Lachs', 'Lachsfilet'),
      ('Lachsfilets', 'Lachs'),
      ('Kartoffeln', 'Kartoffeln festkochend'),
      ('Rinderhackfleisch', 'Rinder-Hackfleisch'),
      ('Hackfleisch', 'Hackfleisch gemischt'),
      ('Quark', 'Speisequark'),
      ('Joghurt', 'Griechischer Joghurt'),
      ('Haferflocken', 'Haferflocken zart'),
      ('Eier', 'Eier aus Bodenhaltung'),
      ('Ei', 'Freilandeier'),
      ('Paprika', 'Spitzpaprika'),
      ('Bananen', 'Bio-Bananen'),
      ('Banane', 'Bananen'),
      ('Karotten', 'Möhren'),
      ('Brokkoli', 'Broccoli'),
      ('Äpfel', 'Apfel'),
      ('Champignons', 'Champignon braun'),
      ('Reis', 'Basmatireis'),
    ];
    const misses = [
      ('Reis', 'Reisnudeln'),
      ('Milch', 'Hafermilch'),
      ('Milch', 'Kokosmilch'),
      ('Tomaten', 'Tomatenmark'),
      ('Paprika', 'Paprikapulver'),
      ('Olivenöl', 'Oliven'),
      ('Butter', 'Buttermilch'),
      ('Butter', 'Erdnussbutter'),
      ('Ei', 'Reis'),
      ('Lachs', 'Lachsschinken'),
      ('Hähnchenbrustfilet', 'Hähnchen-Nuggets'),
      ('Mais', 'Maismehl'),
      ('Feta', 'Tomaten'),
    ];

    for (final (ingredient, name) in hits) {
      test('„$ingredient“ passt zu „$name“', () => expect(GroceryOffers.matches(ingredient, name), isTrue));
    }
    for (final (ingredient, name) in misses) {
      test('„$ingredient“ passt nicht zu „$name“', () => expect(GroceryOffers.matches(ingredient, name), isFalse));
    }

    test('Bestes Angebot: höchste Ersparnis, dann niedrigster Preis', () {
      final offers = <StoreOffer>[
        (store: 'Lidl', offer: offer('Rispentomaten', price: 1.49, regular: 1.99)),
        (store: 'Edeka', offer: offer('Cherrytomaten', price: 1.29, regular: 1.99)),
        (store: 'Aldi', offer: offer('Tomaten', price: 0.99)),
      ];
      expect(GroceryOffers.bestMatch('Tomaten', offers)?.store, 'Edeka');
      expect(GroceryOffers.bestMatch('Gurke', offers), isNull);
      final equal = <StoreOffer>[
        (store: 'Lidl', offer: offer('Tomaten', price: 1.49)),
        (store: 'Aldi', offer: offer('Tomaten', price: 0.99)),
      ];
      expect(GroceryOffers.bestMatch('Tomaten', equal)?.store, 'Aldi');
    });

    test('Einkaufsliste: Zahl, Summe und Ersparnis der Angebote', () {
      final offers = GroceryOffers.usable(
        [
          catalogOf([
            offer('Hähnchenbrustfilet', price: 6.99, regular: 9.99),
            offer('Rispentomaten', price: 1.49),
            offer('Schinken', price: 1.99),
          ]),
        ],
        from: today,
        to: today,
        diet: Diet.pescetarian,
        allergens: const {},
      );
      // Pescetarisch: Fleisch-Angebote zählen nicht.
      expect(offers.map((entry) => entry.offer.name), ['Rispentomaten']);
      final all = GroceryOffers.usable(
        [
          catalogOf([offer('Hähnchenbrustfilet', price: 6.99, regular: 9.99), offer('Rispentomaten', price: 1.49)]),
        ],
        from: today,
        to: today,
        diet: Diet.omnivore,
        allergens: const {},
      );
      final result = GroceryOffers.savings(const [
        ShoppingItem(name: 'Hähnchenbrustfilet', grams: 600),
        ShoppingItem(name: 'Tomaten', grams: 400),
        ShoppingItem(name: 'Reis', grams: 300),
      ], all);
      expect(result.count, 2);
      expect(result.total, closeTo(8.48, 0.001));
      expect(result.saved, closeTo(3, 0.001));
    });

    test('Zutaten eines Plans mit Angebot', () {
      MealItem item(String name) =>
          MealItem(name: name, grams: 100, source: MealItemSource.ai, per100g: NutrientValues({Nutrient.kcal: 100}));
      final plan = WeeklyRecipePlan(
        created: created,
        source: 'KI',
        notes: const [],
        days: [
          RecipeDay(
            day: today,
            scale: 1,
            recipes: [
              Recipe(
                meal: MealCategory.lunch,
                title: 'Bowl',
                minutes: 20,
                ingredients: [item('Lachsfilet'), item('Reis'), item('Tomaten')],
                steps: const [],
              ),
              Recipe(
                meal: MealCategory.dinner,
                title: 'Salat',
                minutes: 10,
                ingredients: [item('Tomaten'), item('Gurke')],
                steps: const [],
              ),
            ],
          ),
        ],
      );
      final offers = <StoreOffer>[
        (store: 'Lidl', offer: offer('Lachs', price: 3.99)),
        (store: 'Lidl', offer: offer('Rispentomaten', price: 1.49)),
      ];
      expect(GroceryOffers.matchedIngredients(plan, offers), 2);
    });
  });

  group('Automatisch suchen', () {
    OfferCatalog searched({String store = 'Lidl', DateTime? at, CalendarDay? to}) => OfferCatalog(
      store: store,
      validFrom: CalendarDay.fromDate(at ?? created),
      validTo: to ?? CalendarDay.fromDate(at ?? created).adding(5),
      created: at ?? created,
      source: OfferSource.web,
      offers: [offer('Lachsfilet', price: 3.99)],
      searchQueries: const ['Lidl Angebote diese Woche'],
    );

    test('Märkte aus der Eingabe: getrennt, ohne doppelte, höchstens drei', () {
      expect(GroceryOffers.storeList('Lidl, Edeka'), ['Lidl', 'Edeka']);
      expect(GroceryOffers.storeList('Lidl und Aldi Süd'), ['Lidl', 'Aldi Süd']);
      expect(GroceryOffers.storeList('Rewe / Penny; Netto & Kaufland'), ['Rewe', 'Penny', 'Netto']);
      expect(GroceryOffers.storeList('Edeka Südwest'), ['Edeka Südwest']);
      expect(GroceryOffers.storeList('LIDL, lidl , Lidl'), ['LIDL']);
      expect(GroceryOffers.storeList('  '), isEmpty);
      expect(GroceryOffers.storeKey(' Netto Marken-Discount'), 'nettomarkendiscount');
    });

    test('Angebotswechsel montags und donnerstags', () {
      // 11.12.2026 ist ein Freitag.
      expect(GroceryOffers.lastOfferChange(today), const CalendarDay(2026, 12, 10));
      expect(GroceryOffers.lastOfferChange(const CalendarDay(2026, 12, 10)), const CalendarDay(2026, 12, 10));
      expect(GroceryOffers.lastOfferChange(const CalendarDay(2026, 12, 9)), const CalendarDay(2026, 12, 7));
      expect(GroceryOffers.lastOfferChange(const CalendarDay(2026, 12, 7)), const CalendarDay(2026, 12, 7));
      expect(GroceryOffers.lastOfferChange(const CalendarDay(2026, 12, 13)), const CalendarDay(2026, 12, 10));
      // Nächster Wechsel: Freitag → Montag, Montag → Donnerstag, Donnerstag → Montag, Sonntag → Montag.
      expect(GroceryOffers.nextOfferChange(today), const CalendarDay(2026, 12, 14));
      expect(GroceryOffers.nextOfferChange(const CalendarDay(2026, 12, 14)), const CalendarDay(2026, 12, 17));
      expect(GroceryOffers.nextOfferChange(const CalendarDay(2026, 12, 17)), const CalendarDay(2026, 12, 21));
      expect(GroceryOffers.nextOfferChange(const CalendarDay(2026, 12, 13)), const CalendarDay(2026, 12, 14));
    });

    test('der Tag der Suche zählt in Ortszeit, auch nach dem Speichern in UTC', () {
      // Donnerstag kurz nach Mitternacht (Ortszeit) gesucht, wieder geladen: zählt als Donnerstag.
      final local = DateTime(2026, 12, 10, 0, 30);
      final reloaded = OfferCatalog.fromJson(searched(at: local).toJson())!;
      expect(reloaded.created.isUtc, isTrue);
      expect(GroceryOffers.needsSearch([reloaded], store: 'Lidl', now: DateTime(2026, 12, 10, 18)), isFalse);
    });

    test('neu suchen ohne gültige Suche seit dem letzten Wechsel', () {
      final now = DateTime(2026, 12, 11, 18);
      expect(GroceryOffers.needsSearch(const [], store: 'Lidl', now: now), isTrue);
      expect(GroceryOffers.needsSearch([searched()], store: 'Lidl', now: now), isFalse);
      expect(GroceryOffers.needsSearch([searched()], store: ' lidl', now: now), isFalse);
      expect(GroceryOffers.needsSearch([searched()], store: 'Edeka', now: now), isTrue);
      // Vor dem Donnerstag gesucht: neue Angebote seit Donnerstag.
      expect(
        GroceryOffers.needsSearch(
          [searched(at: DateTime.utc(2026, 12, 9, 9))],
          store: 'Lidl',
          now: now,
        ),
        isTrue,
      );
      // Abgelaufen.
      expect(
        GroceryOffers.needsSearch(
          [searched(to: const CalendarDay(2026, 12, 10))],
          store: 'Lidl',
          now: now,
        ),
        isTrue,
      );
      // Ein selbst eingelesener Prospekt ersetzt die Suche nicht.
      expect(
        GroceryOffers.needsSearch(
          [
            catalogOf([offer('Butter')]),
          ],
          store: 'Lidl',
          now: now,
        ),
        isTrue,
      );
      expect(GroceryOffers.needsSearch(const [], store: '  ', now: now), isFalse);
    });

    test('Eingabe und Suchvorschläge', () {
      expect(GroceryOffers.searchInput(today: today, store: ' Lidl '), {'heute': '2026-12-11', 'markt': 'Lidl'});
      expect(GroceryOffers.searchUrl('Lidl Angebote KW 51'), 'https://www.google.com/search?q=Lidl+Angebote+KW+51');
      final catalog = GroceryOffers.catalog(
        const JsonValue({
          'markt': 'Lidl',
          'angebote': [
            {'name': 'Lachsfilet', 'preis': 3.99},
          ],
          'suchanfragen': ['Lidl Angebote diese Woche', '', 'Lidl Prospekt KW 51', 'a', 'b', 'c', 'd'],
        }),
        today: today,
        created: created,
        source: OfferSource.web,
        store: 'Lidl',
      )!;
      expect(catalog.searchQueries, ['Lidl Angebote diese Woche', 'Lidl Prospekt KW 51', 'a', 'b', 'c']);
      expect(catalog.source.label, 'automatisch');
      final decoded = OfferCatalog.fromJson(catalog.toJson())!;
      expect(decoded, catalog);
      expect(decoded.searchQueries, hasLength(5));
      // Ältere gespeicherte Prospekte ohne Suchanfragen bleiben lesbar.
      expect(OfferCatalog.fromJson(catalogOf([offer('Butter')]).toJson())!.searchQueries, isEmpty);
    });
  });
}
