import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../ui/components.dart';

/// Gewählte Menge; [scanNext] = danach gleich das nächste Produkt scannen.
typedef ProductAmount = ({MealItem item, bool scanNext});

/// Menge eines Lebensmittels wählen: übliche Menge, Portion, Haushaltsmaß (EL, Scheibe, Stück …) oder 100 g als Bezug,
/// davon ½ bis 3, oder frei eingeben.
class ProductAmountSheet extends StatefulWidget {
  const ProductAmountSheet({super.key, required this.product, this.basketGrams, this.scanned = false});

  /// Vom Barcode-Scan: bietet „Hinzufügen und weiter scannen“ an.
  final bool scanned;

  final FoodProduct product;

  /// Menge im Korb, wenn das Lebensmittel dort schon liegt (dann wird sie geändert).
  final double? basketGrams;

  @override
  State<ProductAmountSheet> createState() => _ProductAmountSheetState();
}

class _ProductAmountSheetState extends State<ProductAmountSheet> {
  static const _factors = [0.5, 1.0, 1.5, 2.0, 3.0];
  static const _maximum = 5000.0;

  /// Bezug für ½ · 1 · 1½ · 2. Beginnt mit der Menge, die auch in der Zeile stand.
  late double _base = widget.basketGrams ?? widget.product.defaultGrams;
  late double _grams = _base;

  /// Angetipptes Haushaltsmaß; der Eintrag heißt dann „2 × EL (20 g)“.
  Portion? _measure;

  /// Maße, die das Lebensmittel nicht schon selbst als Portion mitbringt.
  late final _measures = [
    for (final measure in widget.product.measures)
      if (measure.grams != widget.product.servingGrams &&
          measure.name.toLowerCase() != widget.product.servingText?.toLowerCase())
        measure,
  ];

  late final _field = TextEditingController(text: GermanFormat.number(_grams));

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  void _set(double grams, {double? base, Portion? measure}) {
    setState(() {
      if (base != null) _measure = measure;
      _grams = (grams * 10).roundToDouble() / 10;
      _base = base ?? _base;
    });
    _field.text = GermanFormat.number(_grams);
  }

  void _finish({bool scanNext = false}) {
    final item = widget.product.item(grams: _grams);
    if (_measure case final measure?) {
      item.portion = measure;
    } else if (_base == 100 && widget.product.source == ProductSource.bls && widget.product.servingGrams != 100) {
      // Bewusst in Gramm gewählt: „100 g“ statt „10 × EL“.
      item.portion = null;
    }
    Navigator.of(context).pop<ProductAmount>((item: item, scanNext: scanNext));
  }

  @override
  Widget build(BuildContext context) {
    final product = widget.product;
    final unit = product.item(grams: 1).isDrink ? 'ml' : 'g';
    final serving = product.servingGrams;
    String amount(double grams) => '${GermanFormat.number(grams)} $unit';
    String value(Nutrient nutrient, String unit) => switch (product.amount(nutrient, _grams)) {
      final amount? => '${GermanFormat.number(amount.roundToDouble())} $unit',
      null => '–',
    };
    // „Scheibe (30 g)“; Packungsangaben nennen die Menge meist schon selbst.
    final servingText = product.servingText ?? tr('Portion');
    final servingLabel = RegExp(r'\d').hasMatch(servingText) ? servingText : '$servingText (${amount(serving ?? 0)})';
    final usual = product.defaultGrams;
    final valid = _grams > 0 && _grams <= _maximum;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              Text(product.title, style: Theme.of(context).textTheme.titleMedium),
              Wrap(
                spacing: 8,
                children: [
                  if (usual != serving && usual != 100 && !_measures.any((measure) => measure.grams == usual))
                    ChoiceChip(
                      label: Text(tr('Zuletzt {0}', [amount(usual)])),
                      selected: _base == usual,
                      onSelected: (_) => _set(usual, base: usual),
                    ),
                  if (serving != null)
                    ChoiceChip(
                      label: Text(servingLabel),
                      selected: _base == serving,
                      onSelected: (_) => _set(serving, base: serving),
                    ),
                  for (final measure in _measures)
                    ChoiceChip(
                      label: Text('${measure.label} (${amount(measure.grams)})'),
                      selected: _base == measure.grams,
                      onSelected: (_) => _set(measure.grams, base: measure.grams, measure: measure),
                    ),
                  if (serving != 100 && !_measures.any((measure) => measure.grams == 100))
                    ChoiceChip(
                      label: Text('100 $unit'),
                      selected: _base == 100,
                      onSelected: (_) => _set(100, base: 100),
                    ),
                ],
              ),
              Row(
                spacing: 8,
                children: [
                  for (final factor in _factors)
                    Expanded(
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(44, 44),
                          padding: EdgeInsets.zero,
                          side: (_grams - _base * factor).abs() < 0.06
                              ? BorderSide(color: Theme.of(context).colorScheme.primary, width: 2)
                              : null,
                        ),
                        onPressed: () => _set(_base * factor),
                        child: Text('${PortionGuess.format(factor)} ×'),
                      ),
                    ),
                ],
              ),
              TextField(
                controller: _field,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9,.]'))],
                decoration: InputDecoration(labelText: tr('Menge'), suffixText: unit),
                // Leeres Feld = keine Menge; vorher wurde still die alte eingetragen.
                onChanged: (text) => setState(() => _grams = parseNumber(text) ?? 0),
              ),
              Text(
                tr(
                  '{0} · Protein {1} · '
                  'Kohlenhydrate {2} · Fett {3}',
                  [
                    value(Nutrient.kcal, 'kcal'),
                    value(Nutrient.protein, 'g'),
                    value(Nutrient.carbs, 'g'),
                    value(Nutrient.fat, 'g'),
                  ],
                ),
              ),
              FilledButton.icon(
                icon: Icon(widget.basketGrams == null ? Icons.add : Icons.check),
                label: Text(widget.basketGrams == null ? tr('Zur Mahlzeit hinzufügen') : tr('Menge ändern')),
                onPressed: valid ? _finish : null,
              ),
              if (widget.scanned)
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                  icon: const Icon(Icons.qr_code_scanner),
                  label: Text(tr('Hinzufügen und weiter scannen')),
                  onPressed: valid ? () => _finish(scanNext: true) : null,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
