import 'dart:async';

import 'package:coach_core/coach_core.dart' hide Badge;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/repositories/meal_repository.dart';
import '../../services/nutrition/open_food_facts_client.dart';
import '../../services/providers.dart';
import '../../ui/kpi_ring.dart';
import '../../ui/state_views.dart';
import '../../ui/tokens.dart';
import 'capture_views.dart';
import 'meal_portion_views.dart';
import 'nutrition_controller.dart';
import 'product_amount_sheet.dart';

export 'product_amount_sheet.dart';

part 'product_search_parts.dart';

/// Ergebnis der Erfassung: Positionen zum Eintragen oder ein anderer Weg (Nur kcal, Manuell).
sealed class FoodLogResult {
  const FoodLogResult();
}

final class FoodLogItems extends FoodLogResult {
  const FoodLogItems(this.items, this.category, {this.title, this.recipes = const [], this.review});

  final List<MealItem> items;
  final MealCategory category;

  /// Name der ganzen Mahlzeit, wenn genau ein Favorit, Rezept oder früherer Eintrag gewählt wurde.
  final String? title;

  /// Eigene Rezepte darunter mit gegessener Menge (g): verringert deren Vorrat.
  final List<(OwnRecipe, double)> recipes;

  /// „Prüfen“: vor dem Eintragen im Editor öffnen.
  final MealDraft? review;
}

final class FoodLogOther extends FoodLogResult {
  const FoodLogOther(this.other, {this.category, this.basket, this.unknownBarcode});

  /// Gescannt, aber nirgends bekannt: gleich zum Anlegen.
  final String? unknownBarcode;

  /// Vorher schon gewählte Lebensmittel; werden eingetragen, bevor der andere Weg beginnt.
  final FoodLogItems? basket;

  final CaptureOther other;

  /// Ausdrücklich gewählte Mahlzeit; `null` = nach Uhrzeit.
  final MealCategory? category;
}

String _number(double value) => GermanFormat.number(value.roundToDouble());

/// Kurzzeile wie „47 kcal · 8 P · 3 K · 0 F · 75 g“ für eine Menge.
String foodLine(NutrientValues per100g, double grams, {bool isDrink = false}) {
  String part(Nutrient nutrient, String unit) => switch (per100g[nutrient]) {
    final value? => '${_number(value * grams / 100)}$unit',
    null => '–$unit',
  };
  return [
    part(Nutrient.kcal, ' kcal'),
    part(Nutrient.protein, ' P'),
    part(Nutrient.carbs, ' K'),
    part(Nutrient.fat, ' F'),
    '${_number(grams)} ${isDrink ? 'ml' : 'g'}',
  ].join(' · ');
}

/// Symbol nach Art des Lebensmittels: Getränk, eiweißreich, fettreich, leicht (Obst/Gemüse) oder kohlenhydratreich.
(IconData, Color) foodIcon(NutrientValues per100g, {required bool isDrink}) {
  if (isDrink) return (Icons.local_drink_outlined, AppPalette.lightBlue);
  final kcal = per100g[Nutrient.kcal] ?? 0;
  final protein = (per100g[Nutrient.protein] ?? 0) * 4;
  final fat = (per100g[Nutrient.fat] ?? 0) * 9;
  if (kcal > 0 && protein / kcal >= 0.35) return (Icons.egg_alt_outlined, AppPalette.deepOrange);
  if (kcal > 0 && fat / kcal >= 0.55) return (Icons.spa_outlined, AppPalette.amber);
  if (kcal < 70) return (Icons.eco_outlined, AppPalette.green);
  return (Icons.bakery_dining_outlined, AppPalette.brown);
}

/// Lebensmittel erfassen, Suche zuerst: Vorschläge passend zur Mahlzeit, „+“ legt mit der üblichen Menge in den Korb,
/// Antippen wählt die Menge. Eigene Lebensmittel und BLS sofort beim Tippen, Markenprodukte (Open Food Facts) kurz
/// danach. Oben die Tageskalorien samt Korb, unten Suchfeld und „Eintragen“ – mit dem Daumen erreichbar.
class ProductSearchScreen extends ConsumerStatefulWidget {
  const ProductSearchScreen({
    super.key,
    this.own = const [],
    this.picks = const [],
    this.category,
    this.categoryChosen = false,
    this.eaten,
    this.targets,
    this.initialQuery = '',
    this.meals = const [],
    this.scan = _openScanner,
    this.controller,
    this.foods = const [],
    this.capture = _openCapture,
    this.capturePhoto = _openCamera,
    this.start = FoodLogStart.picks,
  });

  /// Eigene bzw. schon genutzte Lebensmittel (häufig genutzte zuerst).
  final List<MealItem> own;

  /// Vorschläge ohne Suchbegriff (`ProductSearch.picks`).
  final List<MealItem> picks;
  final MealCategory? category;

  /// [category] stammt vom Nutzer („+“ bei „Mittagessen“), nicht aus der Uhrzeit.
  final bool categoryChosen;

  /// Heute schon gegessen und Tagesziele (für die Anzeige oben).
  final NutrientValues? eaten;
  final NutrientValues? targets;
  final String initialQuery;

  /// Favoriten, eigene Rezepte und frühere Mahlzeiten (`ProductSearch.mealHits`).
  final List<MealHit> meals;

  /// Barcode lesen; im Test ohne Kamera.
  final Future<String?> Function(BuildContext context) scan;

  static Future<String?> _openScanner(BuildContext context) =>
      Navigator.of(context)
          .push<String>(MaterialPageRoute(fullscreenDialog: true, builder: (_) => const BarcodeEntryScreen()));

  /// Wertet Foto und Text aus; das Ergebnis kommt in den Korb. Ohne ihn fehlt der Reiter „KI“.
  final NutritionController? controller;

  /// Gemerkte Lebensmittel (Vorrang vor der Schätzung der KI).
  final List<StoredFood> foods;

  /// Foto und/oder Beschreibung aufnehmen; im Test ohne Kamera.
  final Future<CaptureAnalyze?> Function(BuildContext context) capture;

  /// Wie [capture], aber gleich mit der Kamera ([FoodLogStart.photo]).
  final Future<CaptureAnalyze?> Function(BuildContext context) capturePhoto;

  final FoodLogStart start;

  static Future<CaptureAnalyze?> _openCapture(BuildContext context) =>
      Navigator.of(context)
          .push<CaptureAnalyze>(MaterialPageRoute(fullscreenDialog: true, builder: (_) => const CaptureScreen()));

  static Future<CaptureAnalyze?> _openCamera(BuildContext context) => Navigator.of(context).push<CaptureAnalyze>(
    MaterialPageRoute(fullscreenDialog: true, builder: (_) => const CaptureScreen(startsCamera: true)),
  );

  @override
  ConsumerState<ProductSearchScreen> createState() => _ProductSearchScreenState();
}

class _ProductSearchScreenState extends ConsumerState<ProductSearchScreen> {
  late final _query = TextEditingController(text: widget.initialQuery);
  late MealCategory _category = widget.category ?? MealCategory.guess(hour: DateTime.now().hour, minute: 0);
  late bool _categoryChosen = widget.categoryChosen;
  ProductFilter _filter = const ProductFilter();
  Timer? _debounce;
  final _online = <String, List<FoodProduct>>{};
  final _basket = <_BasketEntry>[];
  String? _loading;
  String? _error;
  bool _lookingUp = false;
  bool _analyzing = false;

  /// Letztes Ergebnis der KI im Korb: Foto und Hinweise für „Prüfen“.
  MealDraft? _recognized;

  /// Zuerst gewählte ganze Mahlzeit; gibt dem Eintrag den Namen, solange nichts dazukommt oder wegfällt.
  ({String title, Set<String> products})? _meal;

  /// Berichtigte Suchbegriffe (`null` = nichts Ähnliches), je Eingabe einmal gesucht.
  final _corrections = <String, String?>{};

  @override
  void initState() {
    super.initState();
    if (widget.initialQuery.isNotEmpty) _schedule();
    widget.controller?.addListener(_controllerChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      switch (widget.start) {
        case FoodLogStart.photo:
          unawaited(_capture(widget.capturePhoto));
        case FoodLogStart.scan:
          unawaited(_scan());
        case FoodLogStart.picks || FoodLogStart.search:
          break;
      }
    });
  }

  @override
  void dispose() {
    widget.controller?.removeListener(_controllerChanged);
    _stopCollecting();
    _debounce?.cancel();
    _query.dispose();
    super.dispose();
  }

  String get _key => FoodSearch.normalized(_query.text);

  /// Online erst nach einer Pause beim Tippen (Open Food Facts erlaubt nur wenige Suchen je Minute); Ergebnisse je
  /// Suchbegriff gemerkt.
  void _schedule() {
    _debounce?.cancel();
    setState(() => _error = null);
    final key = _key;
    if (key.length < ProductSearch.onlineMinimumLength || _online.containsKey(key)) return;
    if (!_filter.includes(ProductSource.openFoodFacts)) return;
    _debounce = Timer(const Duration(milliseconds: 700), () => unawaited(_search(key)));
  }

  Future<void> _search(String key) async {
    setState(() => _loading = key);
    try {
      final products = await ref.read(openFoodFactsProvider).search(_query.text);
      _online[key] = [for (final product in products) FoodProduct.openFoodFacts(product)];
    } on FoodLookupError catch (error) {
      _error = error.message;
    } on Object catch (error) {
      _error = tr('Open Food Facts nicht erreichbar: {0}', [error]);
    }
    if (mounted) setState(() => _loading = null);
  }

  int _indexOf(FoodProduct product) => _basket.indexWhere((entry) => entry.product.id == product.id);

  /// „+“: übliche Menge in den Korb; noch einmal „+“ legt dieselbe Menge dazu (eine Zeile statt zwei).
  void _add(FoodProduct product) {
    HapticFeedback.selectionClick();
    final index = _indexOf(product);
    setState(() {
      if (index < 0) {
        _basket.add((product: product, count: 1, item: product.item(grams: product.defaultGrams)));
      } else {
        final entry = _basket[index];
        final item = entry.item.copy()..grams = entry.item.grams + product.defaultGrams;
        _basket[index] = (product: product, count: entry.count + 1, item: item);
      }
    });
  }

  void _addMeal(MealHit hit) {
    final products = hit.items.map(FoodProduct.own).toList();
    if (_basket.isEmpty) _meal = (title: hit.title, products: {for (final product in products) product.id});
    products.forEach(_add);
  }

  // KI: Foto oder Text in denselben Korb

  void _controllerChanged() {
    final working = widget.controller?.analyzingID != null;
    if (mounted && working != _analyzing) setState(() => _analyzing = working);
  }

  /// Ab jetzt öffnet ein noch ausstehendes Ergebnis wieder den Editor – verloren geht es nicht.
  void _stopCollecting() {
    if (widget.controller?.collect == _addRecognized) widget.controller?.collect = null;
  }

  Future<void> _capture(Future<CaptureAnalyze?> Function(BuildContext context) capture) async {
    final controller = widget.controller;
    if (controller == null || controller.isWorking) return;
    final request = await capture(context);
    if (request == null || !mounted) return;
    controller
      ..preferredCategory = _categoryChosen ? _category : null
      ..collect = _addRecognized;
    // Schlägt es fehl, fragt der Ernährungsbildschirm nach (erneut, später automatisch, verwerfen); „Erneut“ landet
    // ebenfalls hier im Korb.
    await controller.analyze(request.text, photo: request.photo, foods: widget.foods);
  }

  void _addRecognized(MealDraft result) {
    if (!mounted) return;
    final products = result.items.map(FoodProduct.own).toList();
    if (_basket.isEmpty && products.isNotEmpty) {
      _meal = (title: result.title, products: {for (final product in products) product.id});
    }
    products.forEach(_add);
    setState(() => _recognized = result);
  }

  /// Korb im Editor prüfen: Nährwerte, Ergänzungen per KI, Zeitpunkt.
  void _review() {
    final chosen = _chosen;
    final recognized = _recognized;
    Navigator.of(context).pop(
      FoodLogItems(
        chosen.items,
        _category,
        review: MealDraft(
          title: chosen.title ?? '',
          category: _category,
          hint: recognized?.hint ?? '',
          items: chosen.items,
          photo: recognized?.photo,
          possiblyMissing: recognized?.possiblyMissing ?? const [],
          recipes: [for (final (recipe, _) in chosen.recipes) recipe],
          fromBasket: true,
        ),
      ),
    );
  }

  /// Scannen mit demselben Korb: Produkt gefunden → Menge wählen → auf Wunsch gleich das nächste.
  Future<void> _scan() async {
    var next = true;
    while (next) {
      if (!mounted) return;
      final code = await widget.scan(context);
      if (code == null || !mounted) return;
      FoodProduct? product;
      for (final item in widget.own) {
        if (item.barcode == code) product = FoodProduct.own(item);
      }
      if (product == null) {
        setState(() => _lookingUp = true);
        String? problem;
        try {
          product = FoodProduct.openFoodFacts(await ref.read(openFoodFactsProvider).product(code));
        } on FoodLookupError catch (error) {
          if (error != FoodLookupError.notFound) problem = error.message;
        } on Object catch (_) {
          problem = tr('Produkt nicht geladen. Bitte die Verbindung prüfen.');
        }
        if (!mounted) return;
        setState(() => _lookingUp = false);
        if (problem != null) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(problem),
              persist: false,
              action: SnackBarAction(label: tr('Erneut scannen'), onPressed: () => unawaited(_scan())),
            ),
          );
          return;
        }
      }
      if (product == null) {
        _leave(CaptureOther.barcode, unknownBarcode: code);
        return;
      }
      next = await _choose(product, scanned: true);
    }
  }

  /// Anderer Weg; schon Gewähltes geht mit und wird vorher eingetragen.
  void _leave(CaptureOther other, {String? unknownBarcode}) => Navigator.of(context).pop(
    FoodLogOther(
      other,
      category: _categoryChosen ? _category : null,
      basket: _basket.isEmpty ? null : _chosen,
      unknownBarcode: unknownBarcode,
    ),
  );

  /// Menge wählen bzw. im Korb ändern; `true` = gleich das nächste Produkt scannen.
  Future<bool> _choose(FoodProduct product, {bool scanned = false}) async {
    final before = _indexOf(product);
    final choice = await showModalBottomSheet<ProductAmount>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => ProductAmountSheet(
        product: product,
        basketGrams: before < 0 ? null : _basket[before].item.grams,
        scanned: scanned,
      ),
    );
    if (choice == null || !mounted) return false;
    final index = _indexOf(product);
    final entry = (product: product, count: 1, item: choice.item);
    setState(() => index < 0 ? _basket.add(entry) : _basket[index] = entry);
    return choice.scanNext;
  }

  int _count(FoodProduct product) => switch (_indexOf(product)) {
    < 0 => 0,
    final index => _basket[index].count,
  };

  Future<void> _close() async {
    if (_basket.isNotEmpty) {
      final discard = await confirmDiscard(
        context,
        title: tr('Auswahl verwerfen?'),
        message: tr('Die gewählten Lebensmittel sind noch nicht eingetragen.'),
      );
      if (!discard) return;
    }
    if (mounted) Navigator.of(context).pop();
  }

  FoodLogItems get _chosen {
    final products = {for (final entry in _basket) entry.product.id};
    final meal = _meal;
    return FoodLogItems(
      [for (final entry in _basket) entry.item],
      _category,
      title: meal != null && meal.products.length == products.length && meal.products.containsAll(products)
          ? meal.title
          : null,
      recipes: [
        for (final entry in _basket)
          for (final hit in widget.meals)
            if (hit.recipe case final recipe? when 'own:${recipe.name}' == entry.product.id) (recipe, entry.item.grams),
      ],
    );
  }

  bool _hasMeal(MealHit hit) => hit.items.every((item) => _indexOf(FoodProduct.own(item)) >= 0);

  NutrientValues get _basketTotals => NutritionSummary.totals([for (final entry in _basket) entry.item]);

  void _finish() => Navigator.of(context).pop(_chosen);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final key = _key;
    final filtered = _filter.highProtein || _filter.lowCalorie || _filter.sources.isNotEmpty;
    var local = ProductSearch.local(_query.text, own: widget.own, filter: _filter);
    var meals = filtered ? const <MealHit>[] : ProductSearch.meals(_query.text, hits: widget.meals);
    // Vertippt: nichts gefunden, aber ein ähnliches Wort bekannt.
    String? corrected;
    if (key.isNotEmpty && local.isEmpty && meals.isEmpty && !filtered) {
      corrected = _corrections.putIfAbsent(key, () => ProductSearch.corrected(_query.text, own: widget.own));
      if (corrected != null) {
        local = ProductSearch.local(corrected, own: widget.own, filter: _filter);
        meals = ProductSearch.meals(corrected, hits: widget.meals);
      }
    }
    // Rezepte stehen oben als Mahlzeit, nicht noch einmal als Lebensmittel.
    final recipes = {
      for (final hit in meals)
        if (hit.recipe case final recipe?) 'own:${recipe.name}',
    };
    local = local.where((product) => !recipes.contains(product.id)).toList();
    final online = (_online[key] ?? const <FoodProduct>[]).where(_filter.matches).toList();
    final picks = [for (final item in widget.picks) FoodProduct.own(item)];
    final pickNames = {for (final item in widget.picks) FoodSearch.normalized(item.name)};
    final recent = [
      for (final item in widget.own)
        if (!pickNames.contains(FoodSearch.normalized(item.name))) FoodProduct.own(item),
    ].take(12).toList();
    // Ganze Mahlzeiten von neulich zum Wiederholen, ohne etwas zu tippen.
    final earlier = widget.meals.where((hit) => !hit.favorite && hit.recipe == null).take(5).toList();
    final secondary = theme.colorScheme.onSurfaceVariant;

    Widget row(FoodProduct product) =>
        _FoodRow(product: product, count: _count(product), onAdd: () => _add(product), onTap: () => _choose(product));

    // Name beginnt mit der Eingabe: Mahlzeit zuerst. Sonst zuerst die passendsten Lebensmittel („Brokkoli“ vor
    // „Hähnchen, Reis und Brokkoli“).
    final start = corrected ?? key;
    final (named, containing) = (
      [
        for (final hit in meals)
          if (FoodSearch.normalized(hit.title).startsWith(start)) hit,
      ],
      [
        for (final hit in meals)
          if (!FoodSearch.normalized(hit.title).startsWith(start)) hit,
      ],
    );
    final first = containing.isEmpty ? 30 : 4;
    Widget mealRow(MealHit hit) => _MealHitRow(hit: hit, added: _hasMeal(hit), onAdd: () => _addMeal(hit));

    final page = Scaffold(
      appBar: AppBar(
        leading: IconButton(tooltip: tr('Schließen'), icon: const Icon(Icons.close), onPressed: _close),
        titleSpacing: 0,
        title: _CategoryChip(
          category: _category,
          onChanged: (category) => setState(() {
            _category = category;
            _categoryChosen = true;
          }),
        ),
        actions: [
          if (widget.targets?[Nutrient.kcal] case final goal? when goal > 0)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: _KilocaloriePill(
                eaten: (widget.eaten?[Nutrient.kcal] ?? 0) + (_basketTotals[Nutrient.kcal] ?? 0),
                goal: goal,
              ),
            ),
        ],
      ),
      body: Column(
        children: [
          _Ways(
            onSelect: (other) => other == CaptureOther.barcode ? unawaited(_scan()) : _leave(other),
            onCapture: widget.controller == null ? null : () => unawaited(_capture(widget.capture)),
          ),
          if (_analyzing)
            const _AnalyzingNotice()
          else if (_lookingUp)
            LinearProgressIndicator(minHeight: 2, semanticsLabel: tr('Produkt wird gesucht'))
          else
            const Divider(height: 1),
          Expanded(
            child: ListView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.only(bottom: 16),
              children: [
                if (key.isNotEmpty)
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
                    child: Row(
                      spacing: 8,
                      children: [
                        for (final source in ProductSource.values)
                          FilterChip(
                            label: Text(source.label),
                            selected: _filter.sources.contains(source),
                            onSelected: (on) {
                              final sources = {..._filter.sources};
                              on ? sources.add(source) : sources.remove(source);
                              setState(() => _filter = _filter.copyWith(sources: sources));
                              _schedule();
                            },
                          ),
                        FilterChip(
                          label: Text(tr('Viel Protein')),
                          selected: _filter.highProtein,
                          onSelected: (on) => setState(() => _filter = _filter.copyWith(highProtein: on)),
                        ),
                        FilterChip(
                          label: Text(tr('Kalorienarm')),
                          selected: _filter.lowCalorie,
                          onSelected: (on) => setState(() => _filter = _filter.copyWith(lowCalorie: on)),
                        ),
                      ],
                    ),
                  ),
                if (key.isEmpty) ...[
                  if (picks.isNotEmpty)
                    _Group(
                      title: tr('Vorschläge · {0}', [_category.label]),
                      children: [for (final product in picks) row(product)],
                    ),
                  if (meals.isNotEmpty)
                    _Group(title: tr('Favoriten und Rezepte'), children: [for (final hit in meals) mealRow(hit)]),
                  if (earlier.isNotEmpty)
                    _Group(title: tr('Zuletzt gegessen'), children: [for (final hit in earlier) mealRow(hit)]),
                  if (recent.isNotEmpty)
                    _Group(
                      title: tr('Zuletzt verwendete Lebensmittel'),
                      children: [for (final product in recent) row(product)],
                    ),
                  if (picks.isEmpty && recent.isEmpty && meals.isEmpty && earlier.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        tr(
                          'Unten ein Lebensmittel oder Produkt suchen, z. B. „Skyr“. Was du oft isst, steht hier künftig '
                          'als Vorschlag zur passenden Mahlzeit.',
                        ),
                        style: TextStyle(color: secondary),
                      ),
                    ),
                ],
                if (corrected != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                    child: Text(tr('Ähnliche Treffer für „{0}“', [corrected]), style: TextStyle(color: secondary)),
                  ),
                if (key.isNotEmpty) ...[
                  if (named.isNotEmpty)
                    _Group(title: tr('Mahlzeiten und Rezepte'), children: [for (final hit in named) mealRow(hit)]),
                  if (local.isNotEmpty)
                    _Group(
                      title: tr('Lebensmittel'),
                      children: [for (final product in local.take(first)) row(product)],
                    ),
                  if (containing.isNotEmpty)
                    _Group(title: tr('Mahlzeiten damit'), children: [for (final hit in containing) mealRow(hit)]),
                  if (local.length > first)
                    _Group(
                      title: tr('Weitere Lebensmittel'),
                      children: [for (final product in local.skip(first).take(30)) row(product)],
                    ),
                ],
                if (_filter.includes(ProductSource.openFoodFacts) && key.length >= ProductSearch.onlineMinimumLength)
                  _Group(
                    title: tr('Markenprodukte'),
                    footer: tr(
                      'Quelle: Open Food Facts (ODbL). Angaben der Community – bitte mit der Packung vergleichen.',
                    ),
                    children: [
                      if (_loading == key)
                        ListTile(
                          leading: SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                          title: Text(tr('Suche bei Open Food Facts …')),
                        )
                      else if (_error case final error?)
                        ErrorNotice(
                          title: tr('Markenprodukte nicht geladen'),
                          message: error,
                          onRetry: () => unawaited(_search(key)),
                        )
                      else if (_online.containsKey(key) && online.isEmpty)
                        ListTile(title: Text(tr('Keine Markenprodukte gefunden.')))
                      else
                        for (final product in online) row(product),
                    ],
                  ),
                if (key.isNotEmpty && local.isEmpty && meals.isEmpty && !_filter.includes(ProductSource.openFoodFacts))
                  ListTile(title: Text(tr('Nichts gefunden.'))),
              ],
            ),
          ),
          if (_recognized case final recognized? when !_analyzing)
            _RecognizedNotice(result: recognized, onReview: _basket.isEmpty ? null : _review),
          _BottomBar(
            query: _query,
            searchNow: widget.start == FoodLogStart.search,
            basket: [for (final entry in _basket) entry.item],
            totals: _basketTotals,
            onEdit: (index) => unawaited(_choose(_basket[index].product)),
            onRemove: (index) => setState(() => _basket.removeAt(index)),
            onChanged: _schedule,
            onSubmitted: () {
              _debounce?.cancel();
              if (_key.length >= ProductSearch.onlineMinimumLength &&
                  !_online.containsKey(_key) &&
                  _filter.includes(ProductSource.openFoodFacts)) {
                unawaited(_search(_key));
              }
            },
            onLog: _basket.isEmpty || _analyzing ? null : _finish,
          ),
        ],
      ),
    );
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        didPop ? _stopCollecting() : unawaited(_close());
      },
      child: page,
    );
  }
}

/// Zeile im Korb; [count] = wie oft „+“ getippt wurde.
typedef _BasketEntry = ({FoodProduct product, int count, MealItem item});

/// Mahlzeit wählen (Frühstück, Mittagessen …), vorbelegt nach Uhrzeit.
class _CategoryChip extends StatelessWidget {
  const _CategoryChip({required this.category, required this.onChanged});

  final MealCategory category;
  final ValueChanged<MealCategory> onChanged;

  @override
  Widget build(BuildContext context) => PopupMenuButton<MealCategory>(
    tooltip: tr('Mahlzeit'),
    initialValue: category,
    onSelected: onChanged,
    itemBuilder: (_) => [
      for (final value in MealCategory.values) PopupMenuItem(value: value, child: Text(value.label)),
    ],
    // Tap-Fläche mindestens 44 pt hoch, die Kapsel selbst bleibt schmal.
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                // Deckend: Die durchscheinende Fläche ließ im Dunkelmodus den Leuchtschein des Hintergrunds durch
                // (weiße Schrift auf hellem Fleck, 3,2 : 1 – je nach Länge der Mahlzeit, also nach Uhrzeit).
                color: Color.alphaBlend(
                  Theme.of(context).colorScheme.surfaceContainerHighest,
                  Theme.of(context).colorScheme.surface,
                ),
                borderRadius: BorderRadius.circular(99),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 4,
                children: [
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        category.label,
                        maxLines: 1,
                        style: AppText.callout(context).copyWith(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                  const Icon(Icons.expand_more, size: 18),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// „1.661 / 2.822“ mit Ring: Tageskalorien einschließlich Korb gegen das Ziel.
class _KilocaloriePill extends StatelessWidget {
  const _KilocaloriePill({required this.eaten, required this.goal});

  final double eaten;
  final double goal;

  @override
  Widget build(BuildContext context) {
    final fraction = eaten / goal;
    final color = fraction > 1.1
        ? AppColors.of(context).alert
        : fraction > 1
        ? AppColors.of(context).caution
        : Theme.of(context).colorScheme.primary;
    return Semantics(
      label: tr('{0} von {1} kcal', [GermanFormat.grouped(eaten), GermanFormat.grouped(goal)]),
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: [
          ProgressRing(fraction: fraction, color: color, size: 28, stroke: 4),
          Text(
            '${GermanFormat.grouped(eaten)} / ${GermanFormat.grouped(goal)}',
            style: const TextStyle(fontWeight: FontWeight.w600, fontFeatures: [FontFeature.tabularFigures()]),
          ),
        ],
      ),
    );
  }
}

/// Andere Wege zu erfassen, als Reiter über der Suche.
class _Ways extends StatelessWidget {
  const _Ways({required this.onSelect, required this.onCapture});

  final ValueChanged<CaptureOther> onSelect;
  final VoidCallback? onCapture;

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    // Gewählter Reiter: Text dunkler als der Akzent, auf der getönten Leiste sonst unter 4,5 : 1.
    final selectedText = Theme.of(context).colorScheme.onPrimaryContainer;
    Widget way(String label, IconData icon, VoidCallback? onTap, {bool selected = false}) => Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: selected ? primary : Colors.transparent, width: 3)),
          ),
          child: Row(
            spacing: 6,
            children: [
              Icon(icon, size: 20, color: selected ? selectedText : null),
              Text(
                label,
                style: TextStyle(fontWeight: FontWeight.w600, color: selected ? selectedText : null),
              ),
            ],
          ),
        ),
      ),
    );
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        children: [
          way(tr('Suchen'), Icons.search, null, selected: true),
          way(tr('Scannen'), Icons.qr_code_scanner, () => onSelect(CaptureOther.barcode)),
          if (onCapture != null) way('KI · Foto/Text', Icons.auto_awesome, onCapture),
          way(tr('Nur kcal'), Icons.bolt, () => onSelect(CaptureOther.quick)),
          way(tr('Manuell'), Icons.edit_note, () => onSelect(CaptureOther.manual)),
        ],
      ),
    );
  }
}
