import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../data/atomic_file.dart';
import '../../data/settings/settings_store.dart';
import '../../services/ai/ai_client.dart';
import '../../ui/error_text.dart';

/// Angebote der Woche aus Supermarkt-Prospekten. Ohne Zutun sucht die KI die Angebote der Lieblingsmärkte mit der
/// Google-Suche (Worker-Aufgabe `offer_search`, nach jedem Angebotswechsel montags und donnerstags neu, siehe
/// [refreshAuto]). Zusätzlich lassen sich Prospekte selbst einlesen: Fotos, Screenshots, ein PDF oder eingefügter Text
/// gehen an die KI (`offer_scan`). Die Regeln prüfen jede Antwort (`GroceryOffers`). Gespeichert wird je Benutzer in
/// `offers.json`; abgelaufene Prospekte fallen beim Laden weg. Gleicher Markt mit überschneidender Gültigkeit wird
/// zusammengeführt, damit sich ein langer Prospekt in mehreren Schritten einlesen lässt.
final class OfferController extends ChangeNotifier {
  OfferController({required this._store, Future<Directory> Function()? folder, DateTime Function()? clock})
    : _folder = folder ?? getApplicationSupportDirectory,
      _clock = clock ?? DateTime.now {
    store = _store.string(SettingsKeys.recipesOfferStore) ?? '';
    use = !_store.boolValue(SettingsKeys.recipesOffersIgnored);
    auto = !_store.boolValue(SettingsKeys.recipesOffersAutoOff);
    try {
      final paused = jsonDecode(_store.string(SettingsKeys.recipesOfferSearchPaused) ?? '{}');
      if (paused is Map) {
        for (final MapEntry(:key, :value) in paused.entries) {
          if (DateTime.tryParse('$value') case final time?) _pausedUntil['$key'] = time;
        }
      }
    } on FormatException {
      // Unlesbar: keine Pause.
    }
  }

  /// Nach einer erfolglosen automatischen Suche so lange nicht erneut (Kosten, Kontingent).
  static const retryAfter = Duration(hours: 6);

  final SettingsStore _store;
  final Future<Directory> Function() _folder;
  final DateTime Function() _clock;

  List<OfferCatalog> catalogs = [];

  /// Lieblingsmärkte („Lidl, Edeka“); automatisch gesucht und beim Einlesen vorbelegt.
  late String store;

  /// Angebote bei den Rezeptideen berücksichtigen.
  late bool use;

  /// Angebote der Lieblingsmärkte automatisch suchen.
  late bool auto;
  bool isWorking = false;

  /// Automatische Suche läuft.
  bool isSearching = false;

  /// Letzter Fehler der automatischen Suche (je Markt eine Zeile).
  String? searchError;
  Future<void>? _searching;

  /// Automatische Suche je Markt pausiert bis (Schlüssel aus `GroceryOffers.storeKey`).
  final Map<String, DateTime> _pausedUntil = {};
  Future<void>? _loading;
  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  /// Eine Suche kann den Bildschirm überdauern (Rezeptideen verlassen): Ergebnis speichern, aber niemanden mehr
  /// benachrichtigen.
  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  /// „Seiten 1–4 von 9“ während des Einlesens.
  String? progress;
  String? errorMessage;

  /// Hinweis nach dem Einlesen („34 Angebote von Lidl übernommen“).
  String? lastResult;

  CalendarDay get _today => CalendarDay.fromDate(_clock());

  /// Gültige Prospekte, neueste zuerst.
  List<OfferCatalog> get current => GroceryOffers.current(catalogs, today: _today);

  Future<File> _file() async => File(p.join((await _folder()).path, 'offers.json'));

  /// Gespeicherte Angebote laden; [refreshAuto] wartet darauf, damit nicht gesucht wird, was schon gespeichert ist.
  Future<void> load() => _loading = _load();

  Future<void> _load() async {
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
    searchError = null;
    unawaited(_store.setString(SettingsKeys.recipesOfferStore, value.trim().isEmpty ? null : value.trim()));
  }

  void setAuto(bool value) {
    auto = value;
    unawaited(_store.setBool(SettingsKeys.recipesOffersAutoOff, !value));
    notifyListeners();
  }

  /// Märkte für die automatische Suche („Lidl, Edeka“ → zwei).
  List<String> get stores => GroceryOffers.storeList(store);

  /// Markt beim Einlesen eines Prospekts: nur, wenn genau einer eingetragen ist; sonst erkennt ihn die KI.
  String get _scanStore => stores.length == 1 ? stores.single : '';

  bool _paused(String store) => _pausedUntil[GroceryOffers.storeKey(store)]?.isAfter(_clock()) ?? false;

  void _pause(String key, DateTime? until) {
    if (until == null) {
      _pausedUntil.remove(key);
    } else {
      _pausedUntil[key] = until;
    }
    unawaited(
      _store.setString(
        SettingsKeys.recipesOfferSearchPaused,
        _pausedUntil.isEmpty
            ? null
            : jsonEncode({for (final MapEntry(:key, :value) in _pausedUntil.entries) key: value.toIso8601String()}),
      ),
    );
  }

  /// Gefundene Angebote eines Markts entfernt: bis zum nächsten Angebotswechsel nicht wieder suchen.
  void _dismissed(OfferCatalog catalog) {
    if (catalog.source != OfferSource.web) return;
    final next = GroceryOffers.nextOfferChange(_today);
    _pause(GroceryOffers.storeKey(catalog.store), DateTime(next.year, next.month, next.day));
  }

  /// Märkte, für die jetzt gesucht werden müsste (ohne pausierte).
  List<String> get dueStores => [
    for (final store in stores)
      if (GroceryOffers.needsSearch(catalogs, store: store, now: _clock()) && !_paused(store)) store,
  ];

  /// Sucht die Angebote der Lieblingsmärkte, wenn seit dem letzten Angebotswechsel noch nicht gesucht wurde
  /// (`force`: sofort, alle Märkte). Läuft schon eine Suche, wartet der Aufruf auf sie. Fehler landen in [searchError],
  /// die Rezeptideen gehen dann ohne die gesuchten Angebote weiter. Die KI-Stufe in den Einstellungen gilt: Beim
  /// Öffnen (`automatic`) nur bei „Vollständig“, beim Erstellen der Rezepte (`user`) auch bei „Nur auf Anfrage“.
  Future<void> refreshAuto(AIClient ai, {AITrigger trigger = AITrigger.automatic, bool force = false}) async {
    await _loading;
    if (_searching case final running?) return running;
    if (!force && !auto) return;
    final due = force ? stores : dueStores;
    if (due.isEmpty) return;
    if (!ai.allows(GroceryOffers.searchTask, trigger: trigger)) {
      if (force) {
        searchError = ai.isConfigured
            ? AIPolicy.blockedMessage(ai.settings().mode)
            : AIClientError.notConfigured.message;
        notifyListeners();
      }
      return;
    }
    final search = _searching = _search(ai, due, trigger);
    try {
      await search;
    } finally {
      if (identical(_searching, search)) _searching = null;
    }
  }

  Future<void> _search(AIClient ai, List<String> due, AITrigger trigger) async {
    isSearching = true;
    searchError = null;
    notifyListeners();
    try {
      final created = _clock();
      final today = _today;
      final results = await Future.wait([
        for (final store in due) _searchStore(ai, store, today: today, created: created, trigger: trigger),
      ]);
      final errors = <String>[];
      for (final (index, result) in results.indexed) {
        final key = GroceryOffers.storeKey(due[index]);
        if (result.catalog case final catalog?) {
          // Die neue Suche ersetzt die alte für diesen Markt; selbst eingelesene Prospekte bleiben.
          catalogs = [
            catalog,
            ...catalogs.where((old) => !(old.source == OfferSource.web && GroceryOffers.storeKey(old.store) == key)),
          ];
          _pause(key, null);
        } else {
          _pause(key, created.add(retryAfter));
          errors.add(result.failure ?? tr('Für {0} wurden gerade keine Angebote gefunden.', [due[index]]));
        }
      }
      searchError = errors.isEmpty ? null : errors.join('\n');
      await _save();
    } finally {
      isSearching = false;
      notifyListeners();
    }
  }

  Future<({OfferCatalog? catalog, String? failure})> _searchStore(
    AIClient ai,
    String store, {
    required CalendarDay today,
    required DateTime created,
    required AITrigger trigger,
  }) async {
    try {
      final response = await ai.run(
        GroceryOffers.searchTask,
        input: GroceryOffers.searchInput(today: today, store: store),
        trigger: trigger,
      );
      final catalog = GroceryOffers.catalog(
        response.output,
        today: today,
        created: created,
        source: OfferSource.web,
        store: store,
      );
      return catalog == null || catalog.isExpired(today)
          ? (catalog: null, failure: tr('Für {0} wurden gerade keine aktuellen Angebote gefunden.', [store]))
          : (catalog: catalog, failure: null);
    } on AIHttpError catch (error) {
      return (catalog: null, failure: searchFailure(store, status: error.status, code: error.code) ?? error.message);
    } on AIClientError catch (error) {
      return (catalog: null, failure: error.message);
    } on Object catch (error) {
      return (
        catalog: null,
        failure: userErrorText(
          error,
          tr('Laden hat nicht geklappt. Prüfe die Verbindung und versuche es noch einmal.'),
        ),
      );
    }
  }

  /// Verständlicher Text für Fehler, die bei der Suche eine eigene Ursache haben.
  @visibleForTesting
  static String? searchFailure(String store, {required int status, required String? code}) => switch ((status, code)) {
    // Ältere Worker kennen die Aufgabe nicht („Unbekannte Aufgabe“).
    (400, _) => tr(
      'Der KI-Worker kennt die automatische Suche noch nicht. Bitte den Worker aktualisieren (ab Version 0.8.0).',
    ),
    (502, 'ai_invalid') => tr('Für {0} wurden gerade keine aktuellen Angebote gefunden.', [store]),
    (502, 'ai_unavailable') => tr(
      'Die automatische Suche braucht Google Gemini im KI-Worker (nicht mit „Datenschutz zuerst“). Den Prospekt '
      'kannst du auch selbst hinzufügen.',
    ),
    _ => null,
  };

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
      errorMessage = tr(
        'Das PDF ist größer als {0} MB. Bitte Screenshots der Seiten mit '
        'Lebensmitteln wählen.',
        [GroceryOffers.maxPdfBytes ~/ (1024 * 1024)],
      );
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
      errorMessage = tr('Bitte den Text des Prospekts einfügen (Produkte mit Preisen).');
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
    progress = total > GroceryOffers.imagesPerRequest ? tr('{0} Seiten in {1} Teilen', [total, batches.length]) : null;
    notifyListeners();
    try {
      final today = _today;
      final created = _clock();
      final input = GroceryOffers.scanInput(today: today, store: _scanStore, text: text);
      final results = await Future.wait([
        for (final batch in batches) _request(ai, input: input, images: batch, source: source, created: created),
      ]);
      final parts = [for (final result in results) ?result.catalog];
      final failures = [for (final result in results) ?result.failure];
      final scanned = GroceryOffers.merged(parts);
      if (scanned == null) {
        errorMessage = failures.firstOrNull ?? tr('Im Prospekt wurden keine Lebensmittel-Angebote gefunden.');
        return false;
      }
      final stored = _add(scanned);
      lastResult = [
        tr(
          '{0} {1}'
          '{2} übernommen.',
          [
            scanned.offers.length,
            scanned.offers.length == 1 ? tr('Angebot') : tr('Angebote'),
            stored.store.isEmpty ? '' : tr(' von {0}', [stored.store]),
          ],
        ),
        if (failures.isNotEmpty) tr('{0} von {1} Teilen ließen sich nicht lesen.', [failures.length, batches.length]),
        if (skipped > 0) tr('{0} weitere Seiten bitte in einem zweiten Schritt hinzufügen.', [skipped]),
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
          store: _scanStore,
        );
        return catalog == null
            ? (catalog: null, failure: tr('Im Prospekt wurden keine Lebensmittel-Angebote gefunden.'))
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
        return (
          catalog: null,
          failure: userErrorText(
            error,
            tr('Laden hat nicht geklappt. Prüfe die Verbindung und versuche es noch einmal.'),
          ),
        );
      }
    }
    return (catalog: null, failure: AIErrorText.message(status: 502, code: null, detail: ''));
  }

  /// Neuer Prospekt oder – gleicher Markt, überschneidende Gültigkeit – Ergänzung eines vorhandenen.
  OfferCatalog _add(OfferCatalog scanned) {
    final key = GroceryOffers.storeKey(scanned.store);
    final index = key.isEmpty
        ? -1
        : catalogs.indexWhere(
            (catalog) =>
                GroceryOffers.storeKey(catalog.store) == key &&
                // Die automatische Suche bleibt getrennt: Sie wird beim nächsten Wechsel ganz ersetzt.
                catalog.source != OfferSource.web &&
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
    catalogs.where((catalog) => catalog.id == id).forEach(_dismissed);
    catalogs = catalogs.where((catalog) => catalog.id != id).toList();
    notifyListeners();
    await _save();
  }

  /// Falsch gelesenes Angebot entfernen; ein leerer Prospekt fällt ganz weg.
  Future<void> removeOffer(String catalogId, String offerId) async {
    catalogs
        .where((catalog) => catalog.id == catalogId && catalog.offers.every((offer) => offer.id == offerId))
        .forEach(_dismissed);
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
      await file.replaceString(jsonEncode([for (final catalog in catalogs) catalog.toJson()]));
    } on Object {
      // Die Angebote bleiben im Speicher.
    }
  }
}
