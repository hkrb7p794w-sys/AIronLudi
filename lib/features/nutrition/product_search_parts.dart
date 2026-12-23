part of 'product_search_screen.dart';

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
                    '${hit.label} · ${GermanFormat.grouped(NutritionSummary.totals(hit.items)[Nutrient.kcal] ?? 0)} kcal'
                    ' · ${macroSummary(hit.items)}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.footnote(context).copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            IconButton.filledTonal(
              tooltip: '${hit.title} hinzufügen',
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
              const Tooltip(message: 'Markenprodukt (Open Food Facts)', child: Icon(Icons.storefront, size: 16)),
            Badge(
              isLabelVisible: count > 0,
              label: Text('$count'),
              child: IconButton.filledTonal(
                tooltip: '${product.title} hinzufügen',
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

/// Unten: Korb (antippen = Menge ändern, „x“ = entfernen), Summe, Suchfeld und „Eintragen“.
class _BottomBar extends StatelessWidget {
  const _BottomBar({
    required this.query,
    required this.basket,
    required this.totals,
    required this.onEdit,
    required this.onRemove,
    required this.onChanged,
    required this.onSubmitted,
    required this.onLog,
  });

  final TextEditingController query;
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
                          label: Text('${item.name} · ${_number(item.grams)} ${item.isDrink ? 'ml' : 'g'}'),
                          tooltip: 'Menge ändern',
                          onPressed: () => onEdit(index),
                          onDeleted: () => onRemove(index),
                          deleteButtonTooltipMessage: 'Entfernen',
                        ),
                    ],
                  ),
                ),
                Text(
                  '${basket.length} ${basket.length == 1 ? 'Position' : 'Positionen'} · '
                  '${GermanFormat.grouped(totals[Nutrient.kcal] ?? 0)} kcal · ${_number(totals[Nutrient.protein] ?? 0)} g Protein · '
                  '${_number(totals[Nutrient.carbs] ?? 0)} g KH · ${_number(totals[Nutrient.fat] ?? 0)} g Fett',
                  style: AppText.caption(context).copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ],
              Row(
                spacing: 10,
                children: [
                  Expanded(
                    child: TextField(
                      controller: query,
                      textInputAction: TextInputAction.search,
                      decoration: InputDecoration(
                        hintText: 'Suchen',
                        prefixIcon: const Icon(Icons.search),
                        suffixIcon: ListenableBuilder(
                          listenable: query,
                          builder: (_, _) => query.text.isEmpty
                              ? const SizedBox.shrink()
                              : IconButton(
                                  tooltip: 'Leeren',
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
                    child: Text(basket.isEmpty ? 'Eintragen' : 'Eintragen (${basket.length})'),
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
