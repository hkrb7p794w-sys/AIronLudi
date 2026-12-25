import 'dart:math' as math;

import 'package:collection/collection.dart';

import '../calendar/calendar_day.dart';
import '../json/json_value.dart';
import '../l10n/l10n.dart';
import '../util/enum_codec.dart';
import '../util/german_format.dart';
import '../util/swift_date.dart';
import '../util/text_prefix.dart';
import 'food_search.dart';
import 'meal.dart';
import 'nutrition_settings.dart';
import 'recipe_plan.dart';

/// Woher die Angebote eines Prospekts stammen.
enum OfferSource implements RawEnum {
  photo('Foto'),
  pdf('PDF'),
  text('Text'),

  /// Ohne Zutun: Die KI sucht die Angebote mit der Google-Suche (Worker-Aufgabe `offer_search`).
  web('automatisch');

  const OfferSource(this._label);

  final String _label;
  String get label => tr(_label);

  @override
  String get rawValue => name;

  static OfferSource? fromRaw(Object? raw) => enumFromRaw(values, raw);
}

/// Ein Angebot aus einem Supermarkt-Prospekt (von der KI gelesen, von der App geprüft).
final class GroceryOffer {
  GroceryOffer({
    String? id,
    required this.name,
    this.brand,
    this.price,
    this.regularPrice,
    this.quantity,
    this.group,
    this.condition,
  }) : id = id ?? newUuid();

  final String id;

  /// Allgemeine Bezeichnung ohne Marke, z. B. „Hähnchenbrustfilet“.
  final String name;
  final String? brand;

  /// Angebotspreis in Euro; `null`, wenn er nicht lesbar war.
  final double? price;

  /// Streichpreis bzw. bisheriger Preis in Euro (nur, wenn höher als der Angebotspreis).
  final double? regularPrice;

  /// Packungsgröße wie im Prospekt, z. B. „500 g“ oder „6 Stück“.
  final String? quantity;

  /// Lebensmittelgruppe wie bei den Rezepten (`gemuese`, `fleisch` …).
  final String? group;

  /// Bedingung, z. B. „mit App“ oder „ab 2 Stück“.
  final String? condition;

  /// Ersparnis in Prozent (gerundet), wenn ein höherer Preis bekannt ist.
  int? get discountPercent {
    final (price, regular) = (this.price, regularPrice);
    if (price == null || regular == null || regular <= price || regular <= 0) return null;
    return ((1 - price / regular) * 100).round();
  }

  /// „1,99 €“; leer ohne Preis.
  String get priceText => price == null ? '' : GroceryOffers.euro(price!);

  /// Packung, Preis und Ersparnis in einer Zeile: „1 kg · 6,99 € statt 9,99 € (−30 %)“.
  String get summary => [
    if (quantity case final quantity? when quantity.isNotEmpty) quantity,
    if (price != null)
      [
        priceText,
        if (regularPrice case final regular? when discountPercent != null)
          tr('statt {0} (−{1} %)', [GroceryOffers.euro(regular), discountPercent]),
      ].join(' '),
    if (condition case final condition? when condition.isNotEmpty) condition,
  ].join(' · ');

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    if (brand != null) 'brand': brand,
    if (price != null) 'price': price,
    if (regularPrice != null) 'regularPrice': regularPrice,
    if (quantity != null) 'quantity': quantity,
    if (group != null) 'group': group,
    if (condition != null) 'condition': condition,
  };

  static GroceryOffer? fromJson(Object? json) {
    if (json is! Map) return null;
    final (id, name) = (json['id'], json['name']);
    if (id is! String || name is! String || name.isEmpty) return null;
    String? optional(String key) => json[key] is String ? json[key] as String : null;
    double? number(String key) => json[key] is num ? (json[key] as num).toDouble() : null;
    return GroceryOffer(
      id: id,
      name: name,
      brand: optional('brand'),
      price: number('price'),
      regularPrice: number('regularPrice'),
      quantity: optional('quantity'),
      group: optional('group'),
      condition: optional('condition'),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is GroceryOffer &&
      other.id == id &&
      other.name == name &&
      other.brand == brand &&
      other.price == price &&
      other.regularPrice == regularPrice &&
      other.quantity == quantity &&
      other.group == group &&
      other.condition == condition;

  @override
  int get hashCode => Object.hash(id, name, brand, price, regularPrice, quantity, group, condition);

  @override
  String toString() => 'GroceryOffer($name, $priceText)';
}

/// Die Angebote eines Prospekts mit Markt und Gültigkeit.
final class OfferCatalog {
  OfferCatalog({
    String? id,
    required this.store,
    required this.validFrom,
    required this.validTo,
    required this.created,
    required this.source,
    required this.offers,
    this.searchQueries = const [],
  }) : id = id ?? newUuid();

  final String id;

  /// Nur bei [OfferSource.web]: Suchanfragen der Google-Suche (als Suchvorschläge angezeigt).
  final List<String> searchQueries;

  /// Name des Supermarkts, z. B. „Lidl“; leer, wenn unbekannt.
  String store;
  CalendarDay validFrom;
  CalendarDay validTo;
  final DateTime created;
  final OfferSource source;
  List<GroceryOffer> offers;

  /// „Lidl“ bzw. „Prospekt“ ohne Marktnamen.
  String get title => store.trim().isEmpty ? tr('Prospekt') : store.trim();

  bool isExpired(CalendarDay today) => validTo < today;

  /// Gilt an mindestens einem Tag zwischen [from] und [to].
  bool overlaps(CalendarDay from, CalendarDay to) => validFrom <= to && from <= validTo;

  Map<String, Object?> toJson() => {
    'id': id,
    'store': store,
    'validFrom': validFrom.iso,
    'validTo': validTo.iso,
    'created': swiftDateToJson(created),
    'source': source.rawValue,
    'offers': [for (final offer in offers) offer.toJson()],
    if (searchQueries.isNotEmpty) 'searchQueries': searchQueries,
  };

  static OfferCatalog? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final store = json['store'];
    final validFrom = CalendarDay.tryParse('${json['validFrom']}');
    final validTo = CalendarDay.tryParse('${json['validTo']}');
    final created = swiftDateFromJson(json['created']);
    final source = OfferSource.fromRaw(json['source']);
    final offers = json['offers'] is List
        ? (json['offers'] as List).map(GroceryOffer.fromJson).nonNulls.toList()
        : null;
    if (id is! String ||
        store is! String ||
        validFrom == null ||
        validTo == null ||
        created == null ||
        source == null ||
        offers == null) {
      return null;
    }
    return OfferCatalog(
      id: id,
      store: store,
      validFrom: validFrom,
      validTo: validTo,
      created: created,
      source: source,
      offers: offers,
      searchQueries: json['searchQueries'] is List
          ? (json['searchQueries'] as List).whereType<String>().toList()
          : const [],
    );
  }

  /// Liste gespeicherter Prospekte; unlesbare Einträge fallen weg.
  static List<OfferCatalog> listFromJson(Object? json) =>
      json is List ? json.map(fromJson).nonNulls.toList() : const [];

  @override
  bool operator ==(Object other) =>
      other is OfferCatalog &&
      other.id == id &&
      other.store == store &&
      other.validFrom == validFrom &&
      other.validTo == validTo &&
      other.created.isAtSameMomentAs(created) &&
      other.source == source &&
      const ListEquality<GroceryOffer>().equals(other.offers, offers) &&
      const ListEquality<String>().equals(other.searchQueries, searchQueries);

  @override
  int get hashCode => Object.hash(id, store, validFrom, validTo, source);
}

/// Ein Angebot mit dem Markt, aus dessen Prospekt es stammt.
typedef StoreOffer = ({String store, GroceryOffer offer});

/// Angebote aus Supermarkt-Prospekten für die Rezeptideen. Die KI liest den Prospekt (Foto, Screenshot, PDF oder
/// Text; Worker-Aufgabe `offer_scan`), die Regeln prüfen die Antwort, wählen die Angebote für die Rezepte aus
/// (Ernährungsweise, Allergene, Lebensmittelgruppe, Ersparnis) und ordnen die Zutaten der Einkaufsliste zu.
abstract final class GroceryOffers {
  static const task = 'offer_scan';

  /// Angebote ohne Zutun suchen (Gemini mit Google-Suche, siehe [needsSearch]).
  static const searchTask = 'offer_search';

  /// So viele Märkte sucht die App höchstens automatisch („Lidl, Edeka, Aldi“).
  static const maxStores = 3;

  /// So viele Suchanfragen werden als Suchvorschläge gespeichert.
  static const maxSearchQueries = 5;

  /// Bilder je Anfrage (Grenze des Workers) und insgesamt je Prospekt.
  static const imagesPerRequest = 4;
  static const maxImages = 12;

  /// Größtes PDF: Base64 macht es um ein Drittel größer, der Worker nimmt höchstens 8 MiB an.
  static const maxPdfBytes = 5 * 1024 * 1024;
  static const maxTextLength = 12000;
  static const maxOffers = 150;

  /// So viele Angebote gehen höchstens in die Anfrage für die Rezepte.
  static const maxForRecipes = 40;

  /// Ohne lesbares Datum gilt ein Prospekt eine Woche ab dem Einlesen.
  static const defaultDays = 7;

  /// Längste glaubhafte Gültigkeit eines Prospekts.
  static const maxDays = 31;

  static const groups = {
    'gemuese', 'obst', 'vollkorn', 'getreide', 'kartoffel', 'huelsenfruechte', 'nuesse', 'milch', 'fisch_fett', //
    'fisch', 'ei', 'fleisch', 'fett', 'suess', 'getraenk', 'alkohol', 'sonstiges',
  };

  /// Gruppen, die für Rezepte nichts beitragen (Süßes, Getränke, Alkohol).
  static const ignoredForRecipes = {'suess', 'getraenk', 'alkohol'};

  /// Reihenfolge für die Rezepte: zuerst Eiweißquellen, dann Obst und Gemüse, dann Beilagen.
  static const _groupRank = {
    'fleisch': 0, 'fisch': 0, 'fisch_fett': 0, 'ei': 1, 'milch': 1, 'huelsenfruechte': 1, 'gemuese': 2, 'obst': 2, //
    'kartoffel': 3, 'vollkorn': 3, 'getreide': 3, 'nuesse': 4, 'fett': 5,
  };

  static String euro(double value) => '${GermanFormat.mark(value.toStringAsFixed(2))} €';

  // Eingabe für die KI

  static Map<String, Object?> scanInput({required CalendarDay today, String store = '', String? text}) => {
    'heute': today.iso,
    if (store.trim().isNotEmpty) 'markt': textPrefix(store.trim(), 40),
    if (text != null && text.trim().isNotEmpty) 'text': textPrefix(text.trim(), maxTextLength),
  };

  static Map<String, Object?> searchInput({required CalendarDay today, required String store}) => {
    'heute': today.iso,
    'markt': textPrefix(store.trim(), 40),
  };

  // Automatisch suchen

  /// Vergleichsschlüssel für Märkte: „EDEKA“, „Edeka“ und „edeka “ sind derselbe.
  static String storeKey(String store) => FoodSearch.normalized(store).replaceAll(RegExp('[^a-z0-9]'), '');

  /// Märkte aus der Eingabe der Person: „Lidl, Edeka“, „Lidl und Aldi“, „Rewe / Penny“. Gleiche nur einmal, höchstens
  /// [maxStores]. „Edeka Südwest“ bleibt ein Markt (Region gehört dazu).
  static List<String> storeList(String text) {
    final seen = <String>{};
    return [
      for (final part in text.split(RegExp(r'\s*(?:[,;/+&]|\bund\b)\s*')))
        if (part.trim() case final store when store.isNotEmpty && seen.add(storeKey(store))) textPrefix(store, 40),
    ].take(maxStores).toList();
  }

  /// Letzter Angebotswechsel: Die Märkte wechseln die Angebote montags (Wochenprospekt) und donnerstags (zweite
  /// Wochenhälfte).
  static CalendarDay lastOfferChange(CalendarDay today) {
    final index = today.weekdayIndex;
    return today.adding(index >= 3 ? 3 - index : -index);
  }

  /// Nächster Angebotswechsel nach [today] (Montag oder Donnerstag).
  static CalendarDay nextOfferChange(CalendarDay today) {
    final index = today.weekdayIndex;
    return today.adding(index < 3 ? 3 - index : 7 - index);
  }

  /// Muss für [store] neu gesucht werden? Ja, solange seit dem letzten Angebotswechsel keine gültige automatische
  /// Suche für diesen Markt gespeichert ist. Selbst eingelesene Prospekte ersetzen die Suche nicht: Sie decken oft
  /// nur einen Teil ab und werden zusammen mit ihr genutzt.
  static bool needsSearch(List<OfferCatalog> catalogs, {required String store, required DateTime now}) {
    final today = CalendarDay.fromDate(now);
    final change = lastOfferChange(today);
    final key = storeKey(store);
    if (key.isEmpty) return false;
    return !catalogs.any(
      (catalog) =>
          catalog.source == OfferSource.web &&
          storeKey(catalog.store) == key &&
          !catalog.isExpired(today) &&
          // Gespeichert wird in UTC: der Tag zählt in Ortszeit, sonst gälte eine Suche kurz nach Mitternacht als alt.
          !(CalendarDay.fromDate(catalog.created.toLocal()) < change),
    );
  }

  /// Link zur Google-Suche für einen Suchvorschlag.
  static String searchUrl(String query) => Uri.https('www.google.com', '/search', {'q': query}).toString();

  // Antwort prüfen

  /// Preis aus der Antwort: Zahl oder Text wie „1,99“, „1.99 €“ oder „-.99“. Unglaubhafte Preise fallen weg.
  static double? price(JsonValue? value) {
    final raw = value?.raw;
    double? parsed;
    if (raw is num) {
      parsed = raw.toDouble();
    } else if (raw is String) {
      final cleaned = raw.replaceAll(RegExp(r'[€\s]|EUR', caseSensitive: false), '').replaceAll(',', '.');
      if (RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(cleaned)) {
        parsed = double.tryParse(cleaned);
      } else if (RegExp(r'^\d+\.-$').hasMatch(cleaned)) {
        // „2,-“
        parsed = double.tryParse(cleaned.substring(0, cleaned.length - 2));
      } else if (RegExp(r'^-?\.\d{1,2}$').hasMatch(cleaned)) {
        // „-,99“
        parsed = double.tryParse('0${cleaned.replaceFirst('-', '')}');
      }
    }
    if (parsed == null || !parsed.isFinite || parsed <= 0 || parsed >= 500) return null;
    return (parsed * 100).roundToDouble() / 100;
  }

  static String? _optionalText(JsonValue? value, int max) {
    final text = value?.textValue?.replaceAll(RegExp(r'\s+'), ' ').trim();
    return text == null || text.isEmpty ? null : textPrefix(text, max);
  }

  /// Ein Angebot aus der Antwort; ohne Namen `null`.
  static GroceryOffer? offer(JsonValue value) {
    final name = _optionalText(value['name'], 80);
    if (name == null || name.length < 2) return null;
    final price = GroceryOffers.price(value['preis']);
    final regular = GroceryOffers.price(value['preis_vorher']);
    final group = value['gruppe']?.textValue?.trim().toLowerCase();
    return GroceryOffer(
      name: name,
      brand: _optionalText(value['marke'], 40),
      price: price,
      regularPrice: regular != null && price != null && regular > price ? regular : null,
      quantity: _optionalText(value['menge'], 30),
      group: groups.contains(group) ? group : null,
      condition: _optionalText(value['bedingung'], 60),
    );
  }

  static String _key(GroceryOffer offer) => '${FoodSearch.normalized(offer.name)}|${offer.price}';

  /// Liest die Antwort der Worker-Aufgaben `offer_scan` und `offer_search`. Datum: aus dem Prospekt, sonst eine Woche ab [today];
  /// [store] (vom Nutzer eingegeben) hat Vorrang vor dem erkannten Markt. Ohne Angebote `null`.
  static OfferCatalog? catalog(
    JsonValue output, {
    required CalendarDay today,
    required DateTime created,
    required OfferSource source,
    String store = '',
  }) {
    final raw = output['angebote']?.arrayValue ?? const <JsonValue>[];
    final seen = <String>{};
    final offers = [
      for (final offer in raw.map(offer).nonNulls)
        if (seen.add(_key(offer))) offer,
    ].take(maxOffers).toList();
    if (offers.isEmpty) return null;
    final (from, to) = validity(
      from: CalendarDay.tryParse(output['gueltig_von']?.textValue?.trim() ?? ''),
      to: CalendarDay.tryParse(output['gueltig_bis']?.textValue?.trim() ?? ''),
      today: today,
    );
    final detected = _optionalText(output['markt'], 40) ?? '';
    return OfferCatalog(
      store: store.trim().isNotEmpty ? textPrefix(store.trim(), 40) : detected,
      validFrom: from,
      validTo: to,
      created: created,
      source: source,
      offers: offers,
      searchQueries: [
        for (final query in output['suchanfragen']?.arrayValue ?? const <JsonValue>[]) ?_optionalText(query, 120),
      ].take(maxSearchQueries).toList(),
    );
  }

  /// Gültigkeit prüfen: Ende nicht vor dem Beginn, nicht schon abgelaufen, höchstens [maxDays] lang. Sonst eine Woche
  /// ab [today] bzw. ab dem lesbaren Beginn.
  static (CalendarDay, CalendarDay) validity({
    required CalendarDay? from,
    required CalendarDay? to,
    required CalendarDay today,
  }) {
    var start = from ?? today;
    // Ein Beginn weit in der Vergangenheit oder Zukunft ist eher falsch gelesen.
    if (start.daysUntil(today).abs() > maxDays) start = today;
    var end = to;
    if (end == null || end < start || start.daysUntil(end) > maxDays || end < today) {
      end = (start < today ? today : start).adding(defaultDays - 1);
    }
    return (start, end);
  }

  /// Teile eines Prospekts (je bis zu vier Seiten eine Anfrage) zusammenführen: Markt aus dem ersten Teil mit Namen,
  /// Gültigkeit von allen, gleiche Angebote einmal.
  static OfferCatalog? merged(List<OfferCatalog> parts) {
    if (parts.isEmpty) return null;
    final seen = <String>{};
    final offers = [
      for (final offer in parts.expand((part) => part.offers))
        if (seen.add(_key(offer))) offer,
    ].take(maxOffers).toList();
    final first = parts.first;
    return OfferCatalog(
      store: parts.map((part) => part.store).firstWhereOrNull((store) => store.isNotEmpty) ?? '',
      validFrom: parts.map((part) => part.validFrom).min,
      validTo: parts.map((part) => part.validTo).max,
      created: first.created,
      source: first.source,
      offers: offers,
    );
  }

  /// Gespeicherte Prospekte ohne abgelaufene, neueste zuerst.
  static List<OfferCatalog> current(List<OfferCatalog> catalogs, {required CalendarDay today}) =>
      catalogs.where((catalog) => !catalog.isExpired(today)).toList()..sort((a, b) => b.created.compareTo(a.created));

  /// Angebote, die Ernährungsweise oder Allergenen widersprechen (gleiche Regeln wie bei den Rezepten).
  static bool suits(GroceryOffer offer, {required Diet diet, required Set<Allergen> allergens}) =>
      RecipePlanner.violations(offer.name, diet: diet, allergens: allergens).isEmpty;

  /// Auswahl für die Rezepte im Zeitraum [from]–[to]: nur gültige Prospekte, nur Passendes, ohne Süßes und Getränke;
  /// Eiweißquellen und Gemüse zuerst, dann nach Ersparnis. Höchstens [maxForRecipes].
  static List<StoreOffer> forRecipes(
    List<OfferCatalog> catalogs, {
    required CalendarDay from,
    required CalendarDay to,
    required Diet diet,
    required Set<Allergen> allergens,
  }) {
    final seen = <String>{};
    final candidates = [
      for (final catalog in catalogs.where((catalog) => catalog.overlaps(from, to)))
        for (final offer in catalog.offers)
          if (!ignoredForRecipes.contains(offer.group) &&
              suits(offer, diet: diet, allergens: allergens) &&
              seen.add(FoodSearch.normalized(offer.name)))
            (store: catalog.title, offer: offer),
    ];
    int rank(StoreOffer entry) => _groupRank[entry.offer.group] ?? 6;
    mergeSort(
      candidates,
      compare: (a, b) {
        final byGroup = rank(a).compareTo(rank(b));
        if (byGroup != 0) return byGroup;
        return (b.offer.discountPercent ?? 0).compareTo(a.offer.discountPercent ?? 0);
      },
    );
    return candidates.take(maxForRecipes).toList();
  }

  /// Eine Zeile je Angebot für die KI: „Hähnchenbrustfilet (1 kg · 6,99 € statt 9,99 € (−30 %)) bei Lidl“.
  static List<String> recipeLines(List<StoreOffer> offers) => [
    for (final entry in offers)
      textPrefix(
        [
          entry.offer.name,
          if (entry.offer.summary.isNotEmpty) '(${entry.offer.summary})',
          if (entry.store.isNotEmpty && entry.store != 'Prospekt') tr('bei {0}', [entry.store]),
        ].join(' '),
        160,
      ),
  ];

  // Zutaten den Angeboten zuordnen

  static const _stopWords = {
    'aus', 'bio', 'der', 'die', 'das', 'und', 'mit', 'oder', 'in', 'im', 'vom', 'von', 'je', 'ca', 'frisch', //
    'frische', 'frischer', 'frisches', 'deutsch', 'deutsche', 'deutscher', 'deutsches', 'natur', 'klasse', 'ganz', //
    'ganze', 'packung', 'pack', 'stueck', 'gramm', 'kg', 'ml', 'xxl', 'mini', 'original', 'premium', 'regional', //
    'extra', 'fein', 'feine', 'zart', 'zarte', 'saftig', 'saftige', 'knackig', 'knackige', 'lose', 'light', 'roh', //
    'gekocht', 'gegart', 'verschiedene', 'sorten', 'sorte', 'versch', 'qualitaet', 'tk', 'tiefgekuehlt', 'gross', //
    'klein', 'kleine', 'grosse', 'neue', 'neu',
  };

  /// Teilstücke: „Lachs“ passt zu „Lachsfilet“, „Hähnchen“ zu „Hähnchenbrustfilet“.
  static const _cuts = {
    'filet', 'filets', 'brustfilet', 'brust', 'steak', 'steaks', 'stuecke', 'wuerfel', 'scheiben', 'streifen', //
    'geschnetzeltes', 'keule', 'keulen', 'schenkel', 'medaillons',
  };

  /// Gleiche Sache, andere Schreibweise (nach dem Kürzen der Endung).
  static const _aliases = {'karott': 'moehr', 'broccoli': 'brokkoli', 'aepfel': 'apfel', 'eier': 'ei'};

  static List<String> _words(String name) =>
      FoodSearch.normalized(name)
          .split(RegExp('[^a-z]+'))
          .where((word) => word.length > 1 && !_stopWords.contains(word))
          .toList();

  /// Pluralendungen kürzen, damit „Tomate“ und „Tomaten“ gleich sind („Reis“ und „Lachs“ bleiben).
  static String _stem(String word) {
    var stem = word;
    if (stem.length > 5 && stem.endsWith('en')) {
      stem = stem.substring(0, stem.length - 2);
    } else if (stem.length > 4 && (stem.endsWith('ln') || stem.endsWith('rn'))) {
      stem = stem.substring(0, stem.length - 1);
    } else if (stem.length > 4 && stem.endsWith('e')) {
      stem = stem.substring(0, stem.length - 1);
    } else if (stem.length > 4 && RegExp('[aon]s\$').hasMatch(stem)) {
      stem = stem.substring(0, stem.length - 1);
    }
    return _aliases[stem] ?? _aliases[word] ?? stem;
  }

  /// Ganze Bezeichnung, einzelne Wörter und Wortpaare (für „Rinder-Hackfleisch“ ↔ „Rinderhackfleisch“), jeweils wie
  /// geschrieben und ohne Pluralendung.
  static ({Set<String> full, Set<String> parts}) _candidates(String name) {
    final words = _words(name);
    final joined = words.join();
    return (
      full: {
        if (joined.isNotEmpty) ...{joined, _stem(joined)},
      },
      parts: {
        for (final word in words) ...{word, _stem(word)},
        for (var index = 0; index + 1 < words.length; index++) ...{
          words[index] + words[index + 1],
          _stem(words[index] + words[index + 1]),
        },
      },
    );
  }

  /// „Rispentomaten“ endet auf „Tomaten“: passt. „Hafermilch“ ist aber keine „Milch“, „Erdnussbutter“ keine Butter.
  static bool _headMatch(String a, String b) {
    if (a == b) return true;
    final (short, long) = a.length <= b.length ? (a, b) : (b, a);
    if (short.length < 4 || !long.endsWith(short)) return false;
    final prefix = long.substring(0, long.length - short.length);
    return !RecipePlanner.plantPrefixes.any(prefix.startsWith);
  }

  static bool _cutMatch(String a, String b) {
    final (short, long) = a.length <= b.length ? (a, b) : (b, a);
    return short.length >= 4 && long.startsWith(short) && _cuts.contains(long.substring(short.length));
  }

  /// Eier, auch im Plural am Wortende („Freilandeier“, das `RecipePlanner.isEgg` nicht kennt).
  static bool _isEgg(String name) =>
      RecipePlanner.isEgg(name) || RecipePlanner.words(name).any((word) => word.endsWith('eier'));

  /// Passt die Zutat [ingredient] zum Angebot [offer]? Bewusst vorsichtig: lieber ein Angebot übersehen als ein
  /// falsches anzeigen; die Liste zeigt immer den Namen des Angebots dazu.
  static bool matches(String ingredient, String offer) {
    if (_isEgg(ingredient) && _isEgg(offer)) return true;
    final a = _candidates(ingredient);
    final b = _candidates(offer);
    if (a.full.isEmpty || b.full.isEmpty) return false;
    // Teilstücke nur über die ganze Bezeichnung: „Hähnchen-Nuggets“ sind kein „Hähnchenbrustfilet“.
    if (a.full.any((x) => b.full.any((y) => _cutMatch(x, y)))) return true;
    final left = {...a.full, ...a.parts};
    final right = {...b.full, ...b.parts};
    return left.any((x) => right.any((y) => _headMatch(x, y)));
  }

  /// Bestes Angebot für eine Zutat: höchste Ersparnis, dann niedrigster Preis. Nur aus [offers] (schon geprüft).
  static StoreOffer? bestMatch(String ingredient, List<StoreOffer> offers) {
    final hits = offers.where((entry) => matches(ingredient, entry.offer.name)).toList();
    if (hits.isEmpty) return null;
    return hits.reduce((best, entry) {
      final (a, b) = (best.offer.discountPercent ?? 0, entry.offer.discountPercent ?? 0);
      if (a != b) return b > a ? entry : best;
      return (entry.offer.price ?? double.infinity) < (best.offer.price ?? double.infinity) ? entry : best;
    });
  }

  /// Alle passenden, gültigen Angebote (für die Einkaufsliste), ohne Ernährungsweise-Verstöße.
  static List<StoreOffer> usable(
    List<OfferCatalog> catalogs, {
    required CalendarDay from,
    required CalendarDay to,
    required Diet diet,
    required Set<Allergen> allergens,
  }) => [
    for (final catalog in catalogs.where((catalog) => catalog.overlaps(from, to)))
      for (final offer in catalog.offers)
        if (suits(offer, diet: diet, allergens: allergens)) (store: catalog.title, offer: offer),
  ];

  /// Zahl der Zutaten eines Plans mit passendem Angebot (für den Hinweis nach dem Erstellen).
  static int matchedIngredients(WeeklyRecipePlan plan, List<StoreOffer> offers) {
    final names = {
      for (final item in plan.days.expand((day) => day.recipes).expand((recipe) => recipe.ingredients))
        item.name.toLowerCase().trim(),
    };
    return names.where((name) => bestMatch(name, offers) != null).length;
  }

  /// Summe der Angebotspreise über die Einkaufsliste: jede passende Zutat einmal mit einer Packung. Grobe Orientierung
  /// („ca.“), weil Packungsgrößen und Mengen selten genau zusammenpassen.
  static ({int count, double total, double saved}) savings(List<ShoppingItem> items, List<StoreOffer> offers) {
    var count = 0;
    var total = 0.0;
    var saved = 0.0;
    for (final item in items) {
      final hit = bestMatch(item.name, offers);
      final price = hit?.offer.price;
      if (hit == null || price == null) continue;
      count++;
      total += price;
      saved += math.max(0, (hit.offer.regularPrice ?? price) - price);
    }
    return (count: count, total: total, saved: saved);
  }

  /// „Lidl, Edeka“ – Märkte der gültigen Prospekte.
  static String stores(List<OfferCatalog> catalogs) => catalogs.map((catalog) => catalog.title).toSet().join(', ');

  /// Zeitraum lesbar: „bis 19.12.“.
  static String validUntil(OfferCatalog catalog) =>
      tr('bis {0}', [GermanFormat.date(catalog.validTo).substring(0, 6).trim()]);
}
