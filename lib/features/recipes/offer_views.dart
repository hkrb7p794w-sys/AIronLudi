import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:coach_core/coach_core.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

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

/// Kurzfassung für die Rezeptideen: Prospekt hinzufügen bzw. gültige Angebote und der Schalter „berücksichtigen“.
class OfferSummarySection extends StatelessWidget {
  const OfferSummarySection({super.key, required this.controller, required this.onOpen});

  final OfferController controller;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final current = controller.current;
    final count = current.fold(0, (sum, catalog) => sum + catalog.offers.length);
    return FormSection(
      header: 'Angebote der Woche',
      footer: current.isEmpty
          ? 'Prospekt deines Supermarkts als Foto, Screenshot, PDF oder Text – die Rezeptideen bauen dann auf den '
                'Angeboten auf, die Einkaufsliste zeigt die Preise.'
          : 'Die Rezeptideen nutzen bevorzugt Angebote, die zu Ernährungsweise und Allergenen passen. Die Tagesziele '
                'gehen vor.',
      children: [
        ListTile(
          leading: const Icon(Icons.local_offer_outlined),
          title: Text(current.isEmpty ? 'Prospekt hinzufügen' : GroceryOffers.stores(current)),
          subtitle: current.isEmpty
              ? null
              : Text(
                  '$count ${count == 1 ? 'Angebot' : 'Angebote'} · '
                  '${current.map(GroceryOffers.validUntil).toSet().join(', ')}',
                ),
          trailing: const DisclosureChevron(),
          onTap: onOpen,
        ),
        if (current.isNotEmpty)
          SwitchListTile.adaptive(
            title: const Text('Bei Rezeptideen berücksichtigen'),
            value: controller.use,
            onChanged: controller.setUse,
          ),
      ],
    );
  }
}

/// Angebote der Woche: Prospekt einlesen (Fotos/Screenshots, Kamera, PDF, Text), gelesene Angebote prüfen und falsch
/// gelesene entfernen. Die KI liest ab, die App prüft Preise, Gültigkeit, Ernährungsweise und Allergene.
class OfferScreen extends ConsumerStatefulWidget {
  const OfferScreen({
    super.key,
    required this.controller,
    this.pickPages = pickOfferPages,
    this.takePage = takeOfferPage,
    this.pickPdf = pickOfferPdf,
  });

  final OfferController controller;
  final Future<List<Uint8List>> Function() pickPages;
  final Future<List<Uint8List>> Function() takePage;
  final Future<Uint8List?> Function() pickPdf;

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
    final busy = controller.isWorking;
    return Scaffold(
      appBar: AppBar(title: const Text('Angebote der Woche')),
      body: Stack(
        children: [
          ListView(
            padding: const EdgeInsets.only(bottom: 32),
            children: [
              FormSection(
                header: 'Prospekt hinzufügen',
                footer:
                    'Bis zu ${GroceryOffers.maxImages} Seiten auf einmal; weitere Seiten einfach danach hinzufügen – '
                    'gleicher Markt wird zusammengeführt. PDF bis ${GroceryOffers.maxPdfBytes ~/ (1024 * 1024)} MB. '
                    'Die KI liest die Angebote ab; kurz prüfen und Falsches entfernen.',
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                    child: TextField(
                      controller: _store,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(labelText: 'Markt, z. B. Lidl, Edeka oder Rewe'),
                      onChanged: controller.setStore,
                    ),
                  ),
                  ListTile(
                    enabled: !busy,
                    leading: const Icon(Icons.photo_library_outlined),
                    title: const Text('Fotos oder Screenshots wählen'),
                    onTap: () => _images(widget.pickPages),
                  ),
                  ListTile(
                    enabled: !busy,
                    leading: const Icon(Icons.photo_camera_outlined),
                    title: const Text('Seite fotografieren'),
                    onTap: () => _images(widget.takePage),
                  ),
                  ListTile(
                    enabled: !busy,
                    leading: const Icon(Icons.picture_as_pdf_outlined),
                    title: const Text('PDF wählen'),
                    onTap: _pdf,
                  ),
                  ListTile(
                    enabled: !busy,
                    leading: const Icon(Icons.notes),
                    title: const Text('Text einfügen'),
                    subtitle: const Text('Aus der Website oder App des Markts kopiert'),
                    onTap: _text,
                  ),
                  if (controller.errorMessage case final error?)
                    ErrorNotice(
                      title: 'Prospekt nicht gelesen',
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
                    'Noch keine Angebote. Am schnellsten: Screenshots der Prospektseiten in der App deines Markts '
                    'machen und oben „Fotos oder Screenshots wählen“.',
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
                            ['Prospekt wird gelesen …', ?controller.progress].join('\n'),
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

class _CatalogSection extends StatelessWidget {
  const _CatalogSection({
    required this.catalog,
    required this.diet,
    required this.allergens,
    required this.onRemoveOffer,
    required this.onRemove,
  });

  final OfferCatalog catalog;
  final Diet diet;
  final Set<Allergen> allergens;
  final void Function(GroceryOffer offer) onRemoveOffer;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final muted = AppColors.muted(context);
    final unsuitable = catalog.offers
        .where((offer) => !GroceryOffers.suits(offer, diet: diet, allergens: allergens))
        .length;
    return FormSection(
      header: '${catalog.title} · ${GroceryOffers.validUntil(catalog)}',
      footer: [
        '${catalog.offers.length} ${catalog.offers.length == 1 ? 'Angebot' : 'Angebote'} aus ${catalog.source.label}, '
            'gültig ${GermanFormat.date(catalog.validFrom).substring(0, 6)}–${GermanFormat.date(catalog.validTo).substring(0, 6)}.',
        if (unsuitable > 0)
          '$unsuitable ${unsuitable == 1 ? 'passt' : 'passen'} nicht zu Ernährungsweise oder Allergenen und '
              '${unsuitable == 1 ? 'wird' : 'werden'} nicht verwendet.',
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
                  : Text([...detail, if (!fits) 'passt nicht'].join(' · '), style: TextStyle(color: muted)),
              trailing: IconButton(
                tooltip: '${offer.name} entfernen',
                icon: const Icon(Icons.remove_circle_outline),
                onPressed: () => onRemoveOffer(offer),
              ),
            );
          }(),
        ListTile(
          leading: Icon(Icons.delete_outline, color: AppColors.of(context).alert),
          title: Text('Prospekt entfernen', style: TextStyle(color: AppColors.of(context).alert)),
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
    title: const Text('Text einfügen'),
    content: TextField(
      controller: _text,
      autofocus: true,
      minLines: 4,
      maxLines: 10,
      maxLength: GroceryOffers.maxTextLength,
      decoration: const InputDecoration(hintText: 'z. B. Hähnchenbrustfilet 1 kg 6,99 € statt 9,99 €'),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Abbrechen')),
      TextButton(onPressed: () => Navigator.of(context).pop(_text.text), child: const Text('Lesen')),
    ],
  );
}
