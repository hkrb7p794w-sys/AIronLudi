part of 'nutrition_screen.dart';

/// Zeile mit großem „+“ (sofort eintragen).
class _QuickRow extends StatelessWidget {
  const _QuickRow({required this.title, required this.detail, required this.onAdd});

  final String title;
  final String detail;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) => ListTile(
    title: Text(title, maxLines: 2),
    subtitle: Text(detail),
    onTap: onAdd,
    trailing: IconButton(
      tooltip: tr('{0} eintragen', [title]),
      iconSize: 32,
      icon: Icon(Icons.add_circle, color: Theme.of(context).colorScheme.primary),
      onPressed: onAdd,
    ),
  );
}

/// Eintrag im Tagebuch: Antippen öffnet ihn, rechts die gegessene Menge (½, 1, 1½ …) und alle weiteren Aktionen.
class _MealRow extends StatelessWidget {
  const _MealRow({required this.meal, required this.onTap, required this.onPortion, required this.onActions});

  final StoredMeal meal;
  final VoidCallback onTap;
  final VoidCallback onPortion;
  final VoidCallback onActions;

  @override
  Widget build(BuildContext context) {
    final kcal = NutritionSummary.totals(meal.items)[Nutrient.kcal] ?? 0;
    final portion = MealPortion.text(MealPortion.eatenFraction(meal.items));
    return InkWell(
      onTap: onTap,
      onLongPress: onActions,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 2,
                children: [
                  Text(
                    meal.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.callout(context).copyWith(fontWeight: FontWeight.w600),
                  ),
                  Text(tr('{0} kcal', [GermanFormat.grouped(kcal)]), style: AppText.callout(context)),
                  Text(
                    macroSummary(meal.items),
                    style: AppText.footnote(context).copyWith(color: AppColors.muted(context)),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Semantics(
              button: true,
              label: tr('Gegessene Menge von {0}: {1}', [meal.title, MealPortion.label(meal.items)]),
              excludeSemantics: true,
              onTap: onPortion,
              child: OutlinedButton(
                key: ValueKey('nutrition:portion:${meal.title}'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(48, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                ),
                onPressed: onPortion,
                child: Text(portion.endsWith('%') ? portion : '$portion ×'),
              ),
            ),
            IconButton(
              tooltip: tr('Aktionen für {0}', [meal.title]),
              icon: const Icon(Icons.more_horiz),
              onPressed: onActions,
            ),
          ],
        ),
      ),
    );
  }
}

/// Kopf einer Mahlzeit im Tagebuch: Name, Summe und „+“, das gleich in diese Mahlzeit einträgt.
class _CategoryRow extends StatelessWidget {
  const _CategoryRow({required this.category, required this.kilocalories, required this.onAdd});

  final MealCategory category;

  /// `null` = noch nichts eingetragen.
  final double? kilocalories;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onAdd,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
      child: Row(
        children: [
          Expanded(child: WholeWordsText(category.label, style: AppText.headline(context))),
          const SizedBox(width: 8),
          if (kilocalories case final kcal?)
            Text(
              tr('{0} kcal', [GermanFormat.grouped(kcal)]),
              style: AppText.callout(context).copyWith(color: AppColors.muted(context)),
            ),
          IconButton(
            tooltip: tr('{0} eintragen', [category.label]),
            icon: Icon(Icons.add_circle_outline, color: Theme.of(context).colorScheme.primary),
            onPressed: onAdd,
          ),
        ],
      ),
    ),
  );
}

/// „Rückgängig“ nach einem Schnell-Eintrag; verschwindet nach 5 Sekunden.
class _UndoBar extends StatefulWidget {
  const _UndoBar({super.key, required this.label, required this.onUndo, required this.onTimeout});

  final String label;
  final VoidCallback onUndo;
  final VoidCallback onTimeout;

  @override
  State<_UndoBar> createState() => _UndoBarState();
}

class _UndoBarState extends State<_UndoBar> {
  Timer? _timer;

  void _start() {
    _timer?.cancel();
    _timer = Timer(const Duration(seconds: 5), widget.onTimeout);
  }

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void didUpdateWidget(_UndoBar old) {
    super.didUpdateWidget(old);
    if (old.label != widget.label) _start();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final stacked = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    final message = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.check_circle, color: AppColors.of(context).good),
        const SizedBox(width: 8),
        Flexible(
          child: stacked
              ? WholeWordsText(widget.label)
              : Text(widget.label, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      ],
    );
    final undo = TextButton(
      onPressed: widget.onUndo,
      child: WholeWordsText(tr('Rückgängig'), style: const TextStyle(fontWeight: FontWeight.bold)),
    );
    return Material(
      elevation: 3,
      shape: stacked ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)) : const StadiumBorder(),
      child: Padding(
        padding: stacked ? const EdgeInsets.fromLTRB(16, 8, 8, 4) : const EdgeInsets.only(left: 16, right: 4),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width - 120, minHeight: 48),
          child: stacked
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [message, undo],
                )
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(child: message),
                    undo,
                  ],
                ),
        ),
      ),
    );
  }
}

/// „Nur Kalorien“: Restaurant, Kantine, unterwegs – Schätzung ohne Lebensmittel.
class QuickEntryScreen extends StatefulWidget {
  const QuickEntryScreen({super.key, this.category});

  /// Vorgewählte Mahlzeit, sonst nach Uhrzeit.
  final MealCategory? category;

  @override
  State<QuickEntryScreen> createState() => _QuickEntryScreenState();
}

class _QuickEntryScreenState extends State<QuickEntryScreen> {
  final _name = TextEditingController();
  final _kcal = TextEditingController();
  final _protein = TextEditingController();
  final _carbs = TextEditingController();
  final _fat = TextEditingController();
  late MealCategory _category = widget.category ?? NutritionController.category(DateTime.now());

  @override
  void initState() {
    super.initState();
    _kcal.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    for (final controller in [_name, _kcal, _protein, _carbs, _fat]) {
      controller.dispose();
    }
    super.dispose();
  }

  Widget _number(String label, String unit, TextEditingController controller) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
    child: TextField(
      controller: controller,
      keyboardType: TextInputType.number,
      decoration: InputDecoration(labelText: label, suffixText: unit),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final kcal = parseNumber(_kcal.text) ?? 0;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Nur Kalorien')),
        leading: BarTextButton(tr('Abbrechen'), onPressed: () => Navigator.of(context).pop()),
        leadingWidth: 100,
        actions: [
          TextButton(
            onPressed: kcal <= 0
                ? null
                : () {
                    final title = _name.text.trim().isEmpty ? tr('Schnell-Eintrag') : _name.text.trim();
                    final item = QuickMealItem.quick(
                      name: title,
                      kilocalories: kcal,
                      protein: parseNumber(_protein.text),
                      carbs: parseNumber(_carbs.text),
                      fat: parseNumber(_fat.text),
                    );
                    Navigator.of(context).pop((title, _category, item));
                  },
            child: Text(tr('Eintragen')),
          ),
        ],
      ),
      body: ListView(
        children: [
          FormSection(
            footer: tr('Nur Kalorien reichen; Makros helfen bei der Tagesbilanz. Wird als Schätzung markiert.'),
            children: [
              _number(tr('Kalorien'), 'kcal', _kcal),
              _number(tr('Protein'), 'g', _protein),
              _number(tr('Kohlenhydrate'), 'g', _carbs),
              _number(tr('Fett'), 'g', _fat),
            ],
          ),
          FormSection(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: TextField(
                  controller: _name,
                  decoration: InputDecoration(labelText: tr('Was war es? (optional)')),
                ),
              ),
              StackingTile(
                title: Text(tr('Mahlzeit')),
                trailing: DropdownButton<MealCategory>(
                  value: _category,
                  underline: const SizedBox.shrink(),
                  items: [
                    for (final category in MealCategory.values)
                      DropdownMenuItem(value: category, child: Text(category.label)),
                  ],
                  onChanged: (category) => setState(() => _category = category ?? _category),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Karten ein- und ausblenden und sortieren.
class NutritionDashboardEditor extends ConsumerWidget {
  const NutritionDashboardEditor({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(coachSettingsProvider);
    final dashboard = settings.nutritionDashboard;
    void change(void Function(NutritionDashboard value) update) {
      final copy = NutritionDashboard.fromJson(dashboard.toJson());
      update(copy);
      settings.nutritionDashboard = copy;
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Übersicht anpassen')),
        actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: CompactText(tr('Fertig')))],
      ),
      body: Column(
        children: [
          Expanded(
            child: ReorderableListView(
              onReorderItem: (from, to) =>
                  change((value) => value.move(fromOffsets: {from}, toOffset: to > from ? to + 1 : to)),
              children: [
                for (final card in dashboard.order)
                  SwitchListTile.adaptive(
                    key: ValueKey(card),
                    secondary: const Icon(Icons.drag_handle),
                    title: Text(card.label),
                    value: !dashboard.hidden.contains(card),
                    onChanged: (visible) => change((value) => value.setVisible(card, visible: visible)),
                  ),
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              tr(
                'Ziehen zum Sortieren. Ausgeblendete Karten bleiben hier und lassen sich jederzeit wieder einschalten.',
              ),
            ),
          ),
          TextButton(
            onPressed: () => settings.nutritionDashboard = NutritionDashboard(),
            child: Text(tr('Standard wiederherstellen')),
          ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }
}
