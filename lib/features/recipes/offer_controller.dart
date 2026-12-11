import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../data/settings/settings_store.dart';
import '../../services/ai/ai_client.dart';

/// Angebote der Woche aus Supermarkt-Prospekten: Fotos, Screenshots, ein PDF oder eingefügter Text gehen an die KI
/// (Worker-Aufgabe `offer_scan`), die Regeln prüfen die Antwort (`GroceryOffers`). Gespeichert wird je Benutzer in
/// `offers.json`; abgelaufene Prospekte fallen beim Laden weg. Gleicher Markt mit überschneidender Gültigkeit wird
/// zusammengeführt, damit sich ein langer Prospekt in mehreren Schritten einlesen lässt.
final class OfferController extends ChangeNotifier {
  OfferController({required this._store, Future<Directory> Function()? folder, DateTime Function()? clock})
    : _folder = folder ?? getApplicationSupportDirectory,
      _clock = clock ?? DateTime.now {
    store = _store.string(SettingsKeys.recipesOfferStore) ?? '';
    use = !_store.boolValue(SettingsKeys.recipesOffersIgnored);
  }

  final SettingsStore _store;
  final Future<Directory> Function() _folder;
  final DateTime Function() _clock;

  List<OfferCatalog> catalogs = [];

  /// Lieblingsmarkt, vorbelegt beim Einlesen.
  late String store;

  /// Angebote bei den Rezeptideen berücksichtigen.
  late bool use;
  bool isWorking = false;

  /// „Seiten 1–4 von 9“ während des Einlesens.
  String? progress;
  String? errorMessage;

  /// Hinweis nach dem Einlesen („34 Angebote von Lidl übernommen“).
  String? lastResult;

  CalendarDay get _today => CalendarDay.fromDate(_clock());

  /// Gültige Prospekte, neueste zuerst.
  List<OfferCatalog> get current => GroceryOffers.current(catalogs, today: _today);

  Future<File> _file() async => File(p.join((await _folder()).path, 'offers.json'));

  Future<void> load() async {
    try {
      final file = await _file();
      if (!file.existsSync()) return;
      final stored = OfferCatalog.listFromJson(jsonDecode(await file.readAsString()));
      catalogs = GroceryOffers.current(stored, today: _today);
      if (catalogs.length != stored.length) await _save();
      notifyListeners();
    } on Object {
      // Keine oder unlesbare Angebote.
    }
  }

  void setStore(String value) {
    store = value;
    unawaited(_store.setString(SettingsKeys.recipesOfferStore, value.trim().isEmpty ? null : value.trim()));
  }

  void setUse(bool value) {
    use = value;
    unawaited(_store.setBool(SettingsKeys.recipesOffersIgnored, !value));
    notifyListeners();
  }

  /// Angebote für die Rezepte im Zeitraum (leer, wenn ausgeschaltet).
  List<StoreOffer> forRecipes({
    required CalendarDay from,
    required CalendarDay to,
    required Diet diet,
    required Set<Allergen> allergens,
  }) => use ? GroceryOffers.forRecipes(current, from: from, to: to, diet: diet, allergens: allergens) : const [];

  /// Angebote für die Einkaufsliste im Zeitraum.
  List<StoreOffer> usable({
    required CalendarDay from,
    required CalendarDay to,
    required Diet diet,
    required Set<Allergen> allergens,
  }) => GroceryOffers.usable(current, from: from, to: to, diet: diet, allergens: allergens);

  /// Seiten als Bilder (JPEG, schon verkleinert): je vier eine Anfrage, nebeneinander.
  Future<bool> scanImages(AIClient ai, List<Uint8List> pages) => _scan(
    ai,
    source: OfferSource.photo,
    batches: [
      for (
        var start = 0;
        start < pages.length && start < GroceryOffers.maxImages;
        start += GroceryOffers.imagesPerRequest
      )
        [
          for (final page in pages.skip(start).take(GroceryOffers.imagesPerRequest))
            AIImage(mimeType: 'image/jpeg', data: page),
        ],
    ],
    total: pages.length.clamp(0, GroceryOffers.maxImages),
    skipped: pages.length > GroceryOffers.maxImages ? pages.length - GroceryOffers.maxImages : 0,
  );

  Future<bool> scanPdf(AIClient ai, Uint8List data) {
    if (data.length > GroceryOffers.maxPdfBytes) {
      errorMessage =
          'Das PDF ist größer als ${GroceryOffers.maxPdfBytes ~/ (1024 * 1024)} MB. Bitte Screenshots der Seiten mit '
          'Lebensmitteln wählen.';
      notifyListeners();
      return Future.value(false);
    }
    return _scan(
      ai,
      source: OfferSource.pdf,
      batches: [
        [AIImage(mimeType: 'application/pdf', data: data)],
      ],
    );
  }

  Future<bool> scanText(AIClient ai, String text) {
    if (text.trim().length < 10) {
      errorMessage = 'Bitte den Text des Prospekts einfügen (Produkte mit Preisen).';
      notifyListeners();
      return Future.value(false);
    }
    return _scan(ai, source: OfferSource.text, batches: const [[]], text: text);
  }

  Future<bool> _scan(
    AIClient ai, {
    required OfferSource source,
    required List<List<AIImage>> batches,
    String? text,
    int total = 0,
    int skipped = 0,
  }) async {
    if (isWorking || batches.isEmpty) return false;
    if (!ai.isConfigured) {
      errorMessage = AIClientError.notConfigured.message;
      notifyListeners();
      return false;
    }
    isWorking = true;
    errorMessage = null;
    lastResult = null;
    progress = total > GroceryOffers.imagesPerRequest ? '$total Seiten in ${batches.length} Teilen' : null;
    notifyListeners();
    try {
      final today = _today;
      final created = _clock();
      final input = GroceryOffers.scanInput(today: today, store: store, text: text);
      final results = await Future.wait([
        for (final batch in batches) _request(ai, input: input, images: batch, source: source, created: created),
      ]);
      final parts = [for (final result in results) ?result.catalog];
      final failures = [for (final result in results) ?result.failure];
      final scanned = GroceryOffers.merged(parts);
      if (scanned == null) {
        errorMessage = failures.firstOrNull ?? 'Im Prospekt wurden keine Lebensmittel-Angebote gefunden.';
        return false;
      }
      final stored = _add(scanned);
      lastResult = [
        '${scanned.offers.length} ${scanned.offers.length == 1 ? 'Angebot' : 'Angebote'}'
            '${stored.store.isEmpty ? '' : ' von ${stored.store}'} übernommen.',
        if (failures.isNotEmpty) '${failures.length} von ${batches.length} Teilen ließen sich nicht lesen.',
        if (skipped > 0) '$skipped weitere Seiten bitte in einem zweiten Schritt hinzufügen.',
      ].join(' ');
      await _save();
      return true;
    } finally {
      isWorking = false;
      progress = null;
      notifyListeners();
    }
  }

  /// Ein Teil. Bei einem vorübergehenden Ausfall genau ein zweiter Versuch, damit keine Kosten auflaufen.
  Future<({OfferCatalog? catalog, String? failure})> _request(
    AIClient ai, {
    required Map<String, Object?> input,
    required List<AIImage> images,
    required OfferSource source,
    required DateTime created,
  }) async {
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final response = await ai.run(GroceryOffers.task, input: input, images: images);
        final catalog = GroceryOffers.catalog(
          response.output,
          today: _today,
          created: created,
          source: source,
          store: store,
        );
        return catalog == null
            ? (catalog: null, failure: 'Im Prospekt wurden keine Lebensmittel-Angebote gefunden.')
            : (catalog: catalog, failure: null);
      } on AIHttpError catch (error) {
        if (attempt == 0 && AIErrorText.isTemporary(error.status)) {
          await Future<void>.delayed(const Duration(seconds: 2));
          continue;
        }
        return (catalog: null, failure: error.message);
      } on AIClientError catch (error) {
        return (catalog: null, failure: error.message);
      } on Object catch (error) {
        return (catalog: null, failure: '$error');
      }
    }
    return (catalog: null, failure: AIErrorText.message(status: 502, code: null, detail: ''));
  }

  static String _storeKey(String store) => FoodSearch.normalized(store).replaceAll(RegExp('[^a-z0-9]'), '');

  /// Neuer Prospekt oder – gleicher Markt, überschneidende Gültigkeit – Ergänzung eines vorhandenen.
  OfferCatalog _add(OfferCatalog scanned) {
    final key = _storeKey(scanned.store);
    final index = key.isEmpty
        ? -1
        : catalogs.indexWhere(
            (catalog) =>
                _storeKey(catalog.store) == key &&
                catalog.overlaps(scanned.validFrom, scanned.validTo) &&
                !catalog.isExpired(_today),
          );
    if (index < 0) {
      catalogs = [scanned, ...catalogs];
      return scanned;
    }
    final existing = catalogs[index];
    final merged = GroceryOffers.merged([existing, scanned])!;
    final combined = OfferCatalog(
      id: existing.id,
      store: existing.store,
      validFrom: merged.validFrom,
      validTo: merged.validTo,
      created: scanned.created,
      source: existing.source == scanned.source ? existing.source : scanned.source,
      offers: merged.offers,
    );
    catalogs = [combined, ...catalogs.where((catalog) => catalog.id != existing.id)];
    return combined;
  }

  Future<void> removeCatalog(String id) async {
    catalogs = catalogs.where((catalog) => catalog.id != id).toList();
    notifyListeners();
    await _save();
  }

  /// Falsch gelesenes Angebot entfernen; ein leerer Prospekt fällt ganz weg.
  Future<void> removeOffer(String catalogId, String offerId) async {
    catalogs = [
      for (final catalog in catalogs)
        if (catalog.id != catalogId)
          catalog
        else if (catalog.offers.any((offer) => offer.id != offerId))
          catalog..offers = catalog.offers.where((offer) => offer.id != offerId).toList(),
    ];
    notifyListeners();
    await _save();
  }

  Future<void> _save() async {
    try {
      final file = await _file();
      await file.parent.create(recursive: true);
      await file.writeAsString(jsonEncode([for (final catalog in catalogs) catalog.toJson()]), flush: true);
    } on Object {
      // Die Angebote bleiben im Speicher.
    }
  }
}
