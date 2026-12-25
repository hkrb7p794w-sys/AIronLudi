part of 'product_search_screen.dart';

/// Womit „Erfassen“ beginnt: Vorschläge, Tastatur (Lupe), Kamera oder Barcode-Scanner.
enum FoodLogStart { picks, search, photo, scan }

/// Ganze Mahlzeit oder Rezept: „+“ legt alle Lebensmittel daraus in den Korb, dort einzeln änderbar.
class _MealHitRow extends StatelessWidget {
  const _MealHitRow({required this.hit, required this.added, required this.onAdd});

  final MealHit hit;
  final bool added;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.primary;
    return InkWell(
      onTap: onAdd,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
        child: Row(
          spacing: 14,
          children: [
            CircleAvatar(
              radius: 20,
              backgroundColor: color.withValues(alpha: 0.15),
              child: Icon(
                hit.recipe != null
                    ? Icons.soup_kitchen_outlined
                    : (hit.favorite ? Icons.star_border : Icons.restaurant),
                color: color,
                size: 22,
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 2,
                children: [
                  Text(hit.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodyLarge),
                  Text(
                    tr(
                      '{0} · {1} kcal'
                      ' · {2}',
                      [
                        hit.label,
                        GermanFormat.grouped(NutritionSummary.totals(hit.items)[Nutrient.kcal] ?? 0),
                        macroSummary(hit.items),
                      ],
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.footnote(context).copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            IconButton.filledTonal(
              tooltip: tr('{0} hinzufügen', [hit.title]),
              icon: Icon(added ? Icons.check : Icons.add),
              onPressed: onAdd,
            ),
          ],
        ),
      ),
    );
  }
}

class _Group extends StatelessWidget {
  const _Group({required this.title, required this.children, this.footer});

  final String title;
  final String? footer;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 4),
          child: Text(title, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
        ),
        ...children,
        if (footer case final footer?)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
            child: Text(footer, style: AppText.caption(context).copyWith(color: theme.colorScheme.onSurfaceVariant)),
          ),
      ],
    );
  }
}

/// Eine Zeile: Symbol, Name, Kurzzeile für die übliche Menge, „+“ (im Korb mit Anzahl).
class _FoodRow extends StatelessWidget {
  const _FoodRow({required this.product, required this.count, required this.onAdd, required this.onTap});

  final FoodProduct product;
  final int count;
  final VoidCallback onAdd;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDrink = product.item(grams: 1).isDrink;
    final (icon, color) = foodIcon(product.per100g, isDrink: isDrink);
    final grams = product.defaultGrams;
    final serving = product.servingText;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
        child: Row(
          spacing: 14,
          children: [
            CircleAvatar(
              radius: 20,
              backgroundColor: color.withValues(alpha: 0.15),
              child: Icon(icon, color: color, size: 22),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 2,
                children: [
                  Text(product.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodyLarge),
                  Text(
                    foodLine(product.per100g, grams, isDrink: isDrink) +
                        (serving != null && product.servingGrams == grams ? ' ($serving)' : ''),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.footnote(context).copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            if (product.source == ProductSource.openFoodFacts)
              Tooltip(message: tr('Markenprodukt (Open Food Facts)'), child: Icon(Icons.storefront, size: 16)),
            Badge(
              isLabelVisible: count > 0,
              label: Text('$count'),
              child: IconButton.filledTonal(
                tooltip: tr('{0} hinzufügen', [product.title]),
                icon: Icon(count > 0 ? Icons.check : Icons.add),
                onPressed: onAdd,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Während die KI auswertet: Weitersuchen geht, das Foto ist gesichert.
class _AnalyzingNotice extends StatelessWidget {
  const _AnalyzingNotice();

  @override
  Widget build(BuildContext context) => Column(
    children: [
      LinearProgressIndicator(minHeight: 2, semanticsLabel: tr('Wird ausgewertet')),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Text(
          tr('Wird ausgewertet … du kannst inzwischen weitersuchen.'),
          style: AppText.footnote(context).copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      ),
    ],
  );
}

/// Über dem Korb: was die KI erkannt hat, mit „Prüfen“ für Nährwerte und Ergänzungen.
class _RecognizedNotice extends StatelessWidget {
  const _RecognizedNotice({required this.result, required this.onReview});

  final MealDraft result;
  final VoidCallback? onReview;

  @override
  Widget build(BuildContext context) {
    final count = result.items.length;
    final uncertain = result.items.where((item) => item.confidence == 'niedrig' || item.confidence == 'mittel').length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
      child: Row(
        spacing: 12,
        children: [
          Icon(Icons.auto_awesome, size: 20, color: Theme.of(context).colorScheme.primary),
          Expanded(
            child: Text(
              count == 0
                  ? tr('Nichts erkannt. Bitte genauer beschreiben oder unten suchen.')
                  : tr('{0} Lebensmittel erkannt{1}, Mengen geschätzt.', [
                      count,
                      uncertain == 0 ? '' : tr(' ({0} unsicher)', [uncertain]),
                    ]),
              style: AppText.footnote(context),
            ),
          ),
          if (count > 0)
            TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
              onPressed: onReview,
              child: Text(tr('Prüfen')),
            ),
        ],
      ),
    );
  }
}

/// Unten: Korb (antippen = Menge ändern, „x“ = entfernen), Summe, Suchfeld und „Eintragen“.
class _BottomBar extends StatelessWidget {
  const _BottomBar({
    required this.query,
    required this.searchNow,
    required this.basket,
    required this.totals,
    required this.onEdit,
    required this.onRemove,
    required this.onChanged,
    required this.onSubmitted,
    required this.onLog,
  });

  final TextEditingController query;
  final bool searchNow;
  final List<MealItem> basket;
  final NutrientValues totals;
  final ValueChanged<int> onEdit;
  final ValueChanged<int> onRemove;
  final VoidCallback onChanged;
  final VoidCallback onSubmitted;
  final VoidCallback? onLog;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surfaceContainer,
      elevation: 3,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              if (basket.isNotEmpty) ...[
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    spacing: 6,
                    children: [
                      for (final (index, item) in basket.indexed)
                        InputChip(
                          avatar: item.source == MealItemSource.ai
                              ? Icon(Icons.auto_awesome, size: 16, semanticLabel: tr('Geschätzt'))
                              : null,
                          label: Text('${item.name} · ${_number(item.grams)} ${item.isDrink ? 'ml' : 'g'}'),
                          tooltip: tr('Menge ändern'),
                          onPressed: () => onEdit(index),
                          onDeleted: () => onRemove(index),
                          deleteButtonTooltipMessage: tr('Entfernen'),
                        ),
                    ],
                  ),
                ),
                Text(
                  tr(
                    '{0} {1} · '
                    '{2} kcal · {3} g Protein · '
                    '{4} g KH · {5} g Fett',
                    [
                      basket.length,
                      basket.length == 1 ? tr('Position') : tr('Positionen'),
                      GermanFormat.grouped(totals[Nutrient.kcal] ?? 0),
                      _number(totals[Nutrient.protein] ?? 0),
                      _number(totals[Nutrient.carbs] ?? 0),
                      _number(totals[Nutrient.fat] ?? 0),
                    ],
                  ),
                  style: AppText.caption(context).copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ],
              Row(
                spacing: 10,
                children: [
                  Expanded(
                    child: TextField(
                      controller: query,
                      autofocus: searchNow,
                      textInputAction: TextInputAction.search,
                      decoration: InputDecoration(
                        hintText: tr('Suchen'),
                        prefixIcon: const Icon(Icons.search),
                        suffixIcon: ListenableBuilder(
                          listenable: query,
                          builder: (_, _) => query.text.isEmpty
                              ? const SizedBox.shrink()
                              : IconButton(
                                  tooltip: tr('Leeren'),
                                  icon: const Icon(Icons.clear),
                                  onPressed: () {
                                    query.clear();
                                    onChanged();
                                  },
                                ),
                        ),
                        isDense: true,
                        filled: true,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(99),
                          borderSide: BorderSide.none,
                        ),
                      ),
                      onChanged: (_) => onChanged(),
                      onSubmitted: (_) => onSubmitted(),
                    ),
                  ),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 48),
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                    ),
                    onPressed: onLog,
                    child: Text(basket.isEmpty ? tr('Eintragen') : tr('Eintragen ({0})', [basket.length])),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
