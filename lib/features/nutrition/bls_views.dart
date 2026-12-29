import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';

import '../../ui/components.dart';

/// Herkunft der Nährwerte für Fußnoten: BLS mit Eintrag, KI als Schätzung.
String mealItemSourceText(MealItem item) => switch (item.source) {
  MealItemSource.bls => '${BLS.sourceLabel}${item.blsCode == null ? '' : ' – ${BLS.food(item.blsCode!)?.title ?? ''}'}',
  MealItemSource.ai => tr('KI, geschätzt'),
  _ => tr(item.source.rawValue),
};

/// Kernwerte je 100 g.
String blsSummary(NutrientValues values) {
  final parts = [
    (Nutrient.kcal, 'kcal'),
    (Nutrient.protein, 'g P'),
    (Nutrient.carbs, tr('g KH')),
    (Nutrient.fat, 'g F'),
  ];
  return tr('je 100 g: {0}', [
    [
      for (final (nutrient, unit) in parts)
        if (values[nutrient] case final value?) '${value.round()} $unit',
    ].join(' · '),
  ]);
}

/// Lebensmittel im Bundeslebensmittelschlüssel suchen und übernehmen (offline, rund 7.000 Einträge).
class BLSPickerScreen extends StatefulWidget {
  const BLSPickerScreen({super.key, required this.initialQuery, required this.onSelect});

  final String initialQuery;
  final ValueChanged<BLSFood> onSelect;

  @override
  State<BLSPickerScreen> createState() => _BLSPickerScreenState();
}

class _BLSPickerScreenState extends State<BLSPickerScreen> {
  late final _query = TextEditingController(text: widget.initialQuery)..addListener(() => setState(() {}));

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = _query.text;
    final results = BLS.search(query, limit: 40);
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Lebensmittel suchen')),
        bottom: SearchRow(
          height: searchRowHeight(context),
          child: AppSearchField(
            controller: _query,
            autofocus: widget.initialQuery.isEmpty,
            hint: tr('Lebensmittel im BLS'),
          ),
        ),
      ),
      body: ListView(
        children: [
          FormSection(
            footer: tr('Quelle: {0}. Nährwerte je 100 g, so wie im Namen beschrieben (roh, gekocht …).', [
              BLS.attribution,
            ]),
            children: [
              if (results.isEmpty)
                ListTile(
                  title: Text(
                    query.runes.length < 2 ? tr('Suchbegriff eingeben, z. B. „Haferflocken“.') : tr('Nichts gefunden.'),
                  ),
                ),
              for (final food in results)
                ListTile(
                  title: Text(food.title, maxLines: 2),
                  subtitle: Text(blsSummary(food.per100g)),
                  onTap: () {
                    widget.onSelect(food);
                    Navigator.of(context).pop();
                  },
                ),
            ],
          ),
        ],
      ),
    );
  }
}
