import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:coach_core/coach_core.dart';
import 'package:collection/collection.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../services/nutrition/meal_photo.dart';
import '../../services/providers.dart';
import '../../ui/components.dart';
import '../../ui/liquid.dart';
import '../../ui/state_views.dart';
import '../../ui/tokens.dart';
import 'offer_controller.dart';

/// Seiten aus der Mediathek (Fotos oder Screenshots), verkleinert und ohne Metadaten; leer bei Abbruch.
Future<List<Uint8List>> pickOfferPages() async {
  final files = await ImagePicker().pickMultiImage(limit: GroceryOffers.maxImages, requestFullMetadata: false);
  final pages = await Future.wait([for (final file in files) file.readAsBytes().then(MealPhoto.page)]);
  return pages.nonNulls.toList();
}

/// Eine Seite mit der Kamera fotografieren.
Future<List<Uint8List>> takeOfferPage() async {
  final file = await ImagePicker().pickImage(source: ImageSource.camera, requestFullMetadata: false);
  if (file == null) return const [];
  final page = await MealPhoto.page(await file.readAsBytes());
  return [?page];
}

/// PDF wählen; `null` bei Abbruch.
Future<Uint8List?> pickOfferPdf() async {
  final files = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['pdf']);
  final path = files.isEmpty ? null : files.first.path;
  return path == null ? null : File(path).readAsBytes();
}

/// Kurzfassung für die Rezeptideen: Lieblingsmarkt eintragen bzw. gültige Angebote und der Schalter „berücksichtigen“.
class OfferSummarySection extends StatelessWidget {
  const OfferSummarySection({super.key, required this.controller, required this.onOpen});

  final OfferController controller;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final current = controller.current;
    final stores = controller.stores;
    final count = current.fold(0, (sum, catalog) => sum + catalog.offers.length);
    final String? subtitle;
    if (controller.isSearching) {
      subtitle = tr('Angebote werden gesucht …');
    } else if (current.isNotEmpty) {
      subtitle =
          '$count ${count == 1 ? tr('Angebot') : tr('Angebote')} · ${current.map(GroceryOffers.validUntil).toSet().join(', ')}';
    } else if (stores.isEmpty) {
      subtitle = tr('Die Angebote kommen dann jede Woche von selbst');
    } else if (controller.searchError != null) {
      subtitle = tr('Angebote nicht gefunden – tippen für Details');
    } else {
      subtitle = controller.auto ? tr('Angebote werden beim Erstellen gesucht') : tr('Prospekt hinzufügen');
    }
    return FormSection(
      header: tr('Angebote der Woche'),
      footer: current.isEmpty
          ? tr(
              'Trag deinen Supermarkt ein: Die App sucht seine Angebote jede Woche selbst, die Rezeptideen bauen darauf '
              'auf und die Einkaufsliste zeigt die Preise.',
            )
          : tr(
              'Die Rezeptideen nutzen bevorzugt Angebote, die zu Ernährungsweise und Allergenen passen. Die Tagesziele '
              'gehen vor.',
            ),
      children: [
        ListTile(
          leading: const Icon(Icons.local_offer_outlined),
          title: Text(
            current.isNotEmpty
                ? GroceryOffers.stores(current)
                : stores.isEmpty
                ? tr('Lieblingsmarkt eintragen')
                : stores.join(', '),
          ),
          subtitle: Text(subtitle),
          trailing: const DisclosureChevron(),
          onTap: onOpen,
        ),
        if (current.isNotEmpty)
          SwitchListTile.adaptive(
            title: Text(tr('Bei Rezeptideen berücksichtigen')),
            value: controller.use,
            onChanged: controller.setUse,
          ),
      ],
    );
  }
}

/// Suchvorschlag in der Google-Suche öffnen.
Future<void> openOfferSearch(String query) async {
  await launchUrl(Uri.parse(GroceryOffers.searchUrl(query)), mode: LaunchMode.externalApplication);
}

/// Angebote der Woche: Lieblingsmärkte eintragen (die KI sucht ihre Angebote selbst), zusätzlich Prospekte einlesen
/// (Fotos/Screenshots, Kamera, PDF, Text), Angebote prüfen und falsch gelesene entfernen. Die KI sucht bzw. liest ab,
/// die App prüft Preise, Gültigkeit, Ernährungsweise und Allergene.
class OfferScreen extends ConsumerStatefulWidget {
  const OfferScreen({
    super.key,
    required this.controller,
    this.pickPages = pickOfferPages,
    this.takePage = takeOfferPage,
    this.pickPdf = pickOfferPdf,
    this.openSearch = openOfferSearch,
  });

  final OfferController controller;
  final Future<List<Uint8List>> Function() pickPages;
  final Future<List<Uint8List>> Function() takePage;
  final Future<Uint8List?> Function() pickPdf;
  final Future<void> Function(String query) openSearch;

  @override
  ConsumerState<OfferScreen> createState() => _OfferScreenState();
}

class _OfferScreenState extends ConsumerState<OfferScreen> {
  late final TextEditingController _store = TextEditingController(text: widget.controller.store);

  /// Letzter Versuch, damit „Erneut versuchen“ dasselbe noch einmal schickt.
  Future<void> Function()? _retry;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_changed);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_changed);
    _store.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _run(Future<bool> Function() scan) async {
    _retry = () => _run(scan);
    await scan();
  }

  Future<void> _images(Future<List<Uint8List>> Function() pick) async {
    final pages = await pick();
    if (pages.isEmpty || !mounted) return;
    final ai = ref.read(aiClientProvider);
    await _run(() => widget.controller.scanImages(ai, pages));
  }

  Future<void> _pdf() async {
    final data = await widget.pickPdf();
    if (data == null || !mounted) return;
    final ai = ref.read(aiClientProvider);
    await _run(() => widget.controller.scanPdf(ai, data));
  }

  /// Angebote der eingetragenen Märkte suchen (`force`: auch, wenn schon gesucht wurde).
  Future<void> _search({bool force = false}) async {
    FocusScope.of(context).unfocus();
    await widget.controller.refreshAuto(ref.read(aiClientProvider), trigger: AITrigger.user, force: force);
  }

  Future<void> _text() async {
    final text = await showDialog<String>(context: context, builder: (_) => const _OfferTextDialog());
    if (text == null || text.trim().isEmpty || !mounted) return;
    final ai = ref.read(aiClientProvider);
    await _run(() => widget.controller.scanText(ai, text));
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final settings = ref.watch(coachSettingsProvider);
    final diet = settings.nutrition.diet;
    final allergens = settings.recipes.allergens;
    final current = controller.current;
    final muted = AppColors.muted(context);
    final busy = controller.isWorking || controller.isSearching;
    final lastSearch = current
        .where((catalog) => catalog.source == OfferSource.web)
        .map((catalog) => catalog.created)
        .maxOrNull;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Angebote der Woche'))),
      body: Stack(
        children: [
          ListView(
            padding: const EdgeInsets.only(bottom: 32),
            children: [
              FormSection(
                header: tr('Automatisch'),
                footer: tr(
                  'Die KI sucht die Angebote deiner Märkte mit der Google-Suche, nach jedem Angebotswechsel '
                  '(montags und donnerstags) neu. Bis zu {0} Märkte, durch Komma getrennt; '
                  'bei Edeka und Rewe hilft die Stadt, z. B. „Edeka Köln“. Preise können abweichen; Falsches einfach '
                  'entfernen.',
                  [GroceryOffers.maxStores],
                ),
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                    child: TextField(
                      controller: _store,
                      textCapitalization: TextCapitalization.words,
                      textInputAction: TextInputAction.search,
                      decoration: InputDecoration(labelText: tr('Deine Märkte, z. B. Lidl, Edeka')),
                      onChanged: (value) {
                        controller.setStore(value);
                        setState(() {});
                      },
                      onSubmitted: (_) => unawaited(_search()),
                    ),
                  ),
                  SwitchListTile.adaptive(
                    title: Text(tr('Angebote automatisch suchen')),
                    value: controller.auto,
                    onChanged: controller.setAuto,
                  ),
                  ListTile(
                    enabled: !busy && controller.stores.isNotEmpty,
                    leading: const Icon(Icons.travel_explore),
                    title: Text(tr('Jetzt suchen')),
                    subtitle: lastSearch == null ? null : Text(tr('Zuletzt gesucht: {0}', [_formatTime(lastSearch)])),
                    onTap: () => unawaited(_search(force: true)),
                  ),
                  if (controller.searchError case final error?)
                    ErrorNotice(
                      title: tr('Angebote nicht gefunden'),
                      message: error,
                      busy: busy,
                      onRetry: () => unawaited(_search(force: true)),
                    ),
                ],
              ),
              FormSection(
                header: tr('Prospekt selbst hinzufügen'),
                footer: tr(
                  'Bis zu {0} Seiten auf einmal; weitere Seiten einfach danach hinzufügen – '
                  'gleicher Markt wird zusammengeführt. PDF bis {1} MB. '
                  'Die KI liest die Angebote ab; kurz prüfen und Falsches entfernen.',
                  [GroceryOffers.maxImages, GroceryOffers.maxPdfBytes ~/ (1024 * 1024)],
                ),
                children: [
                  ListTile(
                    enabled: !busy,
                    leading: const Icon(Icons.photo_library_outlined),
                    title: Text(tr('Fotos oder Screenshots wählen')),
                    onTap: () => _images(widget.pickPages),
                  ),
                  ListTile(
                    enabled: !busy,
                    leading: const Icon(Icons.photo_camera_outlined),
                    title: Text(tr('Seite fotografieren')),
                    onTap: () => _images(widget.takePage),
                  ),
                  ListTile(
                    enabled: !busy,
                    leading: const Icon(Icons.picture_as_pdf_outlined),
                    title: Text(tr('PDF wählen')),
                    onTap: _pdf,
                  ),
                  ListTile(
                    enabled: !busy,
                    leading: const Icon(Icons.notes),
                    title: Text(tr('Text einfügen')),
                    subtitle: Text(tr('Aus der Website oder App des Markts kopiert')),
                    onTap: _text,
                  ),
                  if (controller.errorMessage case final error?)
                    ErrorNotice(
                      title: tr('Prospekt nicht gelesen'),
                      message: error,
                      busy: busy,
                      onRetry: () => unawaited(_retry?.call()),
                    ),
                  if (controller.lastResult case final result? when controller.errorMessage == null)
                    ListTile(
                      leading: Icon(Icons.check_circle_outline, color: AppColors.of(context).good),
                      title: Text(result),
                    ),
                ],
              ),
              if (current.isEmpty && !busy)
                Padding(
                  padding: const EdgeInsets.all(LiquidSpacing.page),
                  child: Text(
                    controller.stores.isEmpty
                        ? tr('Noch keine Angebote. Trag oben deinen Markt ein – die Angebote kommen dann von selbst.')
                        : tr('Noch keine Angebote. Tippe auf „Jetzt suchen“ oder füge einen Prospekt hinzu.'),
                    textAlign: TextAlign.center,
                    style: AppText.footnote(context).copyWith(color: muted),
                  ),
                ),
              for (final catalog in current)
                _CatalogSection(
                  catalog: catalog,
                  diet: diet,
                  allergens: allergens,
                  onRemoveOffer: (offer) => unawaited(controller.removeOffer(catalog.id, offer.id)),
                  onRemove: () => unawaited(controller.removeCatalog(catalog.id)),
                  onSearch: (query) => unawaited(widget.openSearch(query)),
                ),
            ],
          ),
          if (busy)
            Center(
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 12,
                    children: [
                      const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                      Flexible(
                        child: Semantics(
                          liveRegion: true,
                          child: Text(
                            controller.isSearching
                                ? tr('Angebote werden gesucht …')
                                : [tr('Prospekt wird gelesen …'), ?controller.progress].join('\n'),
                            style: TextStyle(color: muted),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// „heute 9:05“ bzw. „10.12. 18:30“.
String _formatTime(DateTime time) {
  final local = time.toLocal();
  final now = DateTime.now();
  final clock = '${local.hour}:${local.minute.toString().padLeft(2, '0')}';
  final sameDay = local.year == now.year && local.month == now.month && local.day == now.day;
  return sameDay
      ? tr('heute {0}', [clock])
      : '${GermanFormat.date(CalendarDay.fromDate(local)).substring(0, 6)} $clock';
}

class _CatalogSection extends StatelessWidget {
  const _CatalogSection({
    required this.catalog,
    required this.diet,
    required this.allergens,
    required this.onRemoveOffer,
    required this.onRemove,
    required this.onSearch,
  });

  final OfferCatalog catalog;
  final Diet diet;
  final Set<Allergen> allergens;
  final void Function(GroceryOffer offer) onRemoveOffer;
  final VoidCallback onRemove;
  final void Function(String query) onSearch;

  @override
  Widget build(BuildContext context) {
    final muted = AppColors.muted(context);
    final unsuitable = catalog.offers
        .where((offer) => !GroceryOffers.suits(offer, diet: diet, allergens: allergens))
        .length;
    final web = catalog.source == OfferSource.web;
    return FormSection(
      header: '${catalog.title} · ${GroceryOffers.validUntil(catalog)}',
      footer: [
        tr(
          '{0} {1} '
          '{2}, '
          'gültig {3}–{4}.',
          [
            catalog.offers.length,
            catalog.offers.length == 1 ? tr('Angebot') : tr('Angebote'),
            web ? tr('automatisch gefunden') : tr('aus {0}', [catalog.source.label]),
            GermanFormat.date(catalog.validFrom).substring(0, 6),
            GermanFormat.date(catalog.validTo).substring(0, 6),
          ],
        ),
        if (unsuitable > 0)
          unsuitable == 1
              ? tr('1 passt nicht zu Ernährungsweise oder Allergenen und wird nicht verwendet.')
              : tr('{0} passen nicht zu Ernährungsweise oder Allergenen und werden nicht verwendet.', [unsuitable]),
      ].join(' '),
      children: [
        for (final offer in catalog.offers)
          () {
            final fits = GroceryOffers.suits(offer, diet: diet, allergens: allergens);
            final detail = [?offer.brand, offer.summary].where((text) => text.isNotEmpty);
            return ListTile(
              minTileHeight: 44,
              title: Text(offer.name, style: fits ? null : TextStyle(color: muted)),
              subtitle: detail.isEmpty && fits
                  ? null
                  : Text([...detail, if (!fits) tr('passt nicht')].join(' · '), style: TextStyle(color: muted)),
              trailing: IconButton(
                tooltip: tr('{0} entfernen', [offer.name]),
                icon: const Icon(Icons.remove_circle_outline),
                onPressed: () => onRemoveOffer(offer),
              ),
            );
          }(),
        // Suchvorschläge der Google-Suche (Bedingung für Antworten mit der Google-Suche; docs/decisions.md). Als
        // Zeilen statt Chips, damit lange Suchbegriffe und große Schrift umbrechen statt überzulaufen.
        if (catalog.searchQueries.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Text(tr('Gefunden mit der Google-Suche'), style: AppText.footnote(context).copyWith(color: muted)),
          ),
        for (final query in catalog.searchQueries)
          ListTile(
            minTileHeight: 44,
            leading: const Icon(Icons.search),
            title: Text(query),
            trailing: const Icon(Icons.open_in_new),
            onTap: () => onSearch(query),
          ),
        ListTile(
          leading: Icon(Icons.delete_outline, color: AppColors.of(context).alert),
          title: Text(
            web ? tr('Angebote entfernen') : tr('Prospekt entfernen'),
            style: TextStyle(color: AppColors.of(context).alert),
          ),
          onTap: onRemove,
        ),
      ],
    );
  }
}

/// Text des Prospekts einfügen (z. B. von der Website kopiert).
class _OfferTextDialog extends StatefulWidget {
  const _OfferTextDialog();

  @override
  State<_OfferTextDialog> createState() => _OfferTextDialogState();
}

class _OfferTextDialogState extends State<_OfferTextDialog> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(tr('Text einfügen')),
    content: TextField(
      controller: _text,
      autofocus: true,
      minLines: 4,
      maxLines: 10,
      maxLength: GroceryOffers.maxTextLength,
      decoration: InputDecoration(hintText: tr('z. B. Hähnchenbrustfilet 1 kg 6,99 € statt 9,99 €')),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr('Abbrechen'))),
      TextButton(onPressed: () => Navigator.of(context).pop(_text.text), child: Text(tr('Lesen'))),
    ],
  );
}
