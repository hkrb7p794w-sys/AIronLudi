import 'package:coach_core/coach_core.dart';
import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../services/providers.dart';
import '../../ui/components.dart';
import '../../ui/share_origin.dart';
import '../../ui/tokens.dart';
import '../activities/activity_parts.dart';
import 'offer_controller.dart';
import 'recipe_controller.dart';

/// Einkaufsliste nach Abteilungen mit Vorrat (Port von `ShoppingListView`).
class ShoppingListScreen extends ConsumerStatefulWidget {
  const ShoppingListScreen({super.key, required this.controller, this.offers});

  final RecipeController controller;

  /// Angebote der Woche: passende Zutaten zeigen Preis und Markt.
  final OfferController? offers;

  static String amount(double grams) =>
      grams >= 1000 ? Units.text('${GermanFormat.number((grams / 100).round() / 10)} kg') : '${grams.toInt()} g';

  /// Menge zum Einkaufen: in Stück, wo man Stück kauft („9 × Ei (500 g)“), sonst Gramm.
  static String label(ShoppingItem item) => switch ((item.count, item.portion)) {
    (final count?, final portion?) => '$count × ${portion.label} (${amount(item.grams)})',
    _ => amount(item.grams),
  };

  @override
  ConsumerState<ShoppingListScreen> createState() => _ShoppingListScreenState();
}

class _ShoppingListScreenState extends ConsumerState<ShoppingListScreen> {
  /// Gewählter Ausschnitt; `null` = erster bzw. letzter Tag mit Rezepten.
  CalendarDay? _from;
  CalendarDay? _to;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_changed);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _togglePantry(String name) {
    final settings = ref.read(coachSettingsProvider);
    settings.pantry = settings.pantry.contains(name)
        ? [
            for (final item in settings.pantry)
              if (item != name) item,
          ]
        : [...settings.pantry, name];
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(coachSettingsProvider);
    final controller = widget.controller;
    final plan = controller.plan;
    final servings = settings.recipes.servings;
    final days = [
      for (final day in plan?.days ?? const <RecipeDay>[])
        if (day.recipes.isNotEmpty) day.day,
    ]..sort();
    final today = CalendarDay.today();
    // Ohne Auswahl ab heute: Vergangene Tage des Plans kauft niemand mehr ein.
    final first = _from ?? days.firstWhereOrNull((day) => day >= today) ?? days.lastOrNull ?? today;
    final candidate = _to ?? days.lastOrNull ?? first;
    final last = candidate < first ? first : candidate;
    final all = plan == null
        ? const <ShoppingItem>[]
        : RecipePlanner.shoppingList(plan, servings: servings, from: first, to: last);
    // „Habe ich da“: nicht kaufen, sondern unten unter „Schon zu Hause“.
    final pantry = settings.pantry.toSet();
    final items = [
      for (final item in all)
        if (!pantry.contains(item.name)) item,
    ];
    final needed = {
      for (final item in all)
        if (pantry.contains(item.name)) item.name: item.grams,
    };
    final groups = <ShoppingAisle, List<ShoppingItem>>{};
    for (final item in items) {
      (groups[item.aisle] ??= []).add(item);
    }
    final offers =
        widget.offers?.usable(
          from: first,
          to: last,
          diet: settings.nutrition.diet,
          allergens: settings.recipes.allergens,
        ) ??
        const <StoreOffer>[];
    final hits = {for (final item in items) item.id: ?GroceryOffers.bestMatch(item.name, offers)};
    final savings = GroceryOffers.savings(items, offers);
    String offerText(StoreOffer hit) => [
      hit.offer.name,
      if (hit.offer.summary.isNotEmpty) hit.offer.summary,
      if (hit.store != 'Prospekt') hit.store,
    ].join(' · ');
    final secondary = Theme.of(context).colorScheme.onSurfaceVariant;
    final count = days.where((day) => day >= first && day <= last).length;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Einkaufsliste')),
        actions: [
          IconButton(
            tooltip: tr('Teilen'),
            icon: const Icon(Icons.ios_share),
            onPressed: () => SharePlus.instance.share(
              ShareParams(
                sharePositionOrigin: shareOrigin(),
                subject: tr('Einkaufsliste'),
                text: items
                    .map(
                      (item) =>
                          '${item.name}: ${ShoppingListScreen.label(item)}'
                          '${hits[item.id] == null ? '' : tr(' (Angebot: {0})', [offerText(hits[item.id]!)])}',
                    )
                    .join('\n'),
              ),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          if (days.length > 1)
            FormSection(
              header: tr('Zeitraum'),
              footer: count == 1
                  ? tr('Alle Rezepte von einem Tag zusammengeführt.')
                  : tr('Alle Rezepte von {0} Tagen zusammengeführt.', [count]),
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: DropdownButtonFormField<CalendarDay>(
                    initialValue: first,
                    isExpanded: true,
                    decoration: InputDecoration(labelText: tr('Von')),
                    items: [for (final day in days) DropdownMenuItem(value: day, child: Text(formatDay(day)))],
                    onChanged: (day) => setState(() => _from = day),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: DropdownButtonFormField<CalendarDay>(
                    key: ValueKey(first),
                    initialValue: last,
                    isExpanded: true,
                    decoration: InputDecoration(labelText: tr('Bis')),
                    items: [
                      for (final day in days)
                        if (day >= first) DropdownMenuItem(value: day, child: Text(formatDay(day))),
                    ],
                    onChanged: (day) => setState(() => _to = day),
                  ),
                ),
              ],
            ),
          if (savings.count > 0)
            FormSection(
              header: tr('Angebote'),
              footer: tr(
                'Je passende Zutat eine Packung zum Angebotspreis – Packungsgrößen und Mengen vor Ort prüfen.',
              ),
              children: [
                ListTile(
                  leading: const Icon(Icons.local_offer_outlined),
                  title: Text(
                    savings.count == 1 ? tr('1 Zutat im Angebot') : tr('{0} Zutaten im Angebot', [savings.count]),
                  ),
                  subtitle: Text(
                    tr(
                      'ca. {0}'
                      '{1}',
                      [
                        GroceryOffers.euro(savings.total),
                        savings.saved >= 0.01 ? tr(', gespart ca. {0}', [GroceryOffers.euro(savings.saved)]) : '',
                      ],
                    ),
                  ),
                ),
              ],
            ),
          // Nach Supermarkt-Abteilung, damit man den Laden einmal durchläuft statt hin und her.
          for (final aisle in ShoppingAisle.values)
            if (groups[aisle] case final list?)
              FormSection(
                header: aisle.label,
                children: [
                  for (final item in list)
                    ListTile(
                      minTileHeight: 44,
                      leading: Icon(
                        controller.checked.contains(item.id) ? Icons.check_circle : Icons.circle_outlined,
                        color: controller.checked.contains(item.id) ? AppColors.of(context).good : secondary,
                      ),
                      title: Text(
                        item.name,
                        style: TextStyle(
                          decoration: controller.checked.contains(item.id) ? TextDecoration.lineThrough : null,
                        ),
                      ),
                      subtitle: hits[item.id] == null
                          ? null
                          : Text(
                              tr('Angebot: {0}', [offerText(hits[item.id]!)]),
                              style: AppText.footnote(context).copyWith(color: secondary),
                            ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // Große Schrift: Menge umbricht, statt die Zeile zu sprengen.
                          ConstrainedBox(
                            constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.3),
                            child: Text(
                              ShoppingListScreen.label(item),
                              textAlign: TextAlign.end,
                              style: TextStyle(color: secondary),
                            ),
                          ),
                          IconButton(
                            tooltip: tr('Habe ich da'),
                            icon: const Icon(Icons.inventory_2_outlined, color: AppPalette.teal),
                            onPressed: () => _togglePantry(item.name),
                          ),
                        ],
                      ),
                      onTap: () => controller.toggle(item),
                    ),
                ],
              ),
          FormSection(
            header: tr('Schon zu Hause'),
            footer: tr(
              'Mengen für {0}, roh bzw. wie eingekauft. Was zu Hause '
              'ist, steht nicht auf der Liste; die nächsten Rezeptideen und „Was jetzt?“ verbrauchen es zuerst.',
              [
                servings == 1 ? tr('1 Person') : tr('{0} Personen', [servings]),
              ],
            ),
            children: [
              if (settings.pantry.isEmpty)
                ListTile(
                  title: Text(
                    tr('Bei einer Zutat auf das Kisten-Symbol tippen › „Habe ich da“. Sie wandert dann hierher.'),
                    style: TextStyle(color: secondary),
                  ),
                )
              else
                for (final name in settings.pantry)
                  ListTile(
                    leading: const Icon(Icons.inventory_2, color: AppPalette.teal),
                    title: Text(name),
                    subtitle: needed[name] == null
                        ? null
                        : Text(
                            tr('Für die Rezepte: {0}', [ShoppingListScreen.amount(needed[name]!)]),
                            style: AppText.footnote(context).copyWith(color: secondary),
                          ),
                    trailing: IconButton(
                      tooltip: tr('Nicht mehr da'),
                      icon: const Icon(Icons.remove_shopping_cart_outlined),
                      onPressed: () => _togglePantry(name),
                    ),
                  ),
            ],
          ),
        ],
      ),
    );
  }
}
