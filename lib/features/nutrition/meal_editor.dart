import 'dart:async';
import 'dart:convert';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/repositories/meal_repository.dart';
import '../../services/ai/ai_client.dart';
import '../../services/providers.dart';
import '../../ui/components.dart';
import '../../ui/dates.dart';
import '../../ui/tokens.dart';
import 'bls_views.dart';
import 'meal_leftovers_views.dart';
import 'meal_portion_views.dart';
import 'nutrition_controller.dart';

bool isUncertain(MealItem item) => item.confidence == 'niedrig' || item.confidence == 'mittel';

/// Prüfen und Anpassen einer Mahlzeit vor dem Speichern. Oben steht, was danach vom Tag übrig ist; Positionen sind
/// kompakte Zeilen mit ± (Portion bzw. 10 g), Antippen öffnet Menge und Nährwerte. Unsichere Schätzungen sind gelb
/// markiert.
class MealEditorScreen extends ConsumerStatefulWidget {
  const MealEditorScreen({super.key, required this.draft, required this.controller, required this.foods});

  final MealDraft draft;
  final NutritionController controller;
  final List<StoredFood> foods;

  @override
  ConsumerState<MealEditorScreen> createState() => _MealEditorScreenState();
}

class _MealEditorScreenState extends ConsumerState<MealEditorScreen> {
  MealDraft get draft => widget.draft;
  late final _title = TextEditingController(text: draft.title);
  bool _saving = false;
  late final String _before = _snapshot;

  String get _snapshot => jsonEncode([
    _title.text,
    draft.category.rawValue,
    draft.date?.toIso8601String(),
    for (final item in draft.items) item.toJson(),
  ]);

  /// Geändert oder frisch von der KI ausgewertet: Abbrechen würde Arbeit wegwerfen.
  bool get _hasUnsaved =>
      (draft.record == null && (draft.photo != null || draft.date != null || draft.fromBasket)) || _snapshot != _before;

  @override
  void initState() {
    super.initState();
    _before;
  }

  Future<void> _cancel() async {
    if (_hasUnsaved) {
      final discard = await confirmDiscard(
        context,
        title: draft.record == null ? tr('Mahlzeit verwerfen?') : tr('Änderungen verwerfen?'),
        message: draft.record == null ? tr('Sie ist noch nicht eingetragen.') : tr('Der Eintrag bleibt, wie er war.'),
      );
      if (!discard) return;
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  /// Übrige kcal des Tages ohne diese Mahlzeit (beim Bearbeiten zählt die alte Fassung nicht doppelt).
  double? get _remainingBefore {
    final target = widget.controller.targets?.values[Nutrient.kcal];
    if (target == null) return null;
    final old = draft.record == null ? 0 : NutritionSummary.totals(draft.record!.items)[Nutrient.kcal] ?? 0;
    return target - ((widget.controller.totals[Nutrient.kcal] ?? 0) - old);
  }

  Future<void> _openItem(MealItem item) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ItemDetailScreen(item: item, onChanged: () => setState(() {})),
      ),
    );
    setState(() {});
  }

  Future<void> _pickDate() async {
    final current = draft.date ?? widget.controller.timestamp();
    final date = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(hours: 1)),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(current));
    if (time == null) return;
    setState(() {
      draft.date = DateTime(date.year, date.month, date.day, time.hour, time.minute);
      draft.category = NutritionController.category(draft.date!);
    });
  }

  @override
  Widget build(BuildContext context) {
    final ai = ref.watch(aiClientProvider);
    final muted = TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_cancel());
      },
      child: _page(context, ai, muted),
    );
  }

  Widget _page(BuildContext context, AIClient ai, TextStyle muted) {
    return Scaffold(
      appBar: AppBar(
        title: Text(draft.record == null ? tr('Neue Mahlzeit') : tr('Mahlzeit bearbeiten')),
        leading: BarTextButton(tr('Abbrechen'), onPressed: _cancel),
        leadingWidth: 100,
        actions: [
          TextButton(
            onPressed: () async {
              // Zweites Tippen während des Speicherns legte die Mahlzeit doppelt an.
              if (_saving) return;
              _saving = true;
              draft.title = _title.text;
              await widget.controller.save(draft).whenComplete(() => _saving = false);
              if (widget.controller.draft == null && context.mounted) Navigator.of(context).pop();
              if (widget.controller.errorMessage case final message? when context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
              }
            },
            child: Text(tr('Sichern'), style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
      body: ListView(
        children: [
          FormSection(
            children: [DraftSummary(items: draft.items, remainingBefore: _remainingBefore)],
          ),
          // Bei jeder Mahlzeit gleich oben: Anteil oder Nachschlag wählen, Reste fotografieren.
          if (draft.items.any((item) => item.name.trim().isNotEmpty && (item.plannedGrams ?? item.grams) > 0))
            EatenAmountSection(
              items: draft.items,
              header: draft.record == null ? tr('Wie viel isst du davon?') : null,
              onChanged: (items) => setState(() => draft.items = items),
              leftovers: draft.record == null && draft.photo == null
                  ? null
                  : LeftoversTile(
                      items: draft.items,
                      controller: widget.controller,
                      onChanged: (items) => setState(() => draft.items = items),
                    ),
            ),
          FormSection(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: TextField(
                  controller: _title,
                  decoration: InputDecoration(labelText: tr('Titel')),
                ),
              ),
              ListTile(
                title: Text(tr('Mahlzeit')),
                trailing: DropdownButton<MealCategory>(
                  value: draft.category,
                  underline: const SizedBox.shrink(),
                  items: [
                    for (final category in MealCategory.values)
                      DropdownMenuItem(value: category, child: Text(category.label)),
                  ],
                  onChanged: (category) => setState(() => draft.category = category ?? draft.category),
                ),
              ),
              // Nachtragen: Zeitpunkt wählen, die Mahlzeit folgt der Uhrzeit.
              ListTile(
                title: Text(tr('Zeitpunkt')),
                trailing: Text(dateFormat('d. MMM, HH:mm').format(draft.date ?? widget.controller.timestamp())),
                onTap: _pickDate,
              ),
              if (draft.hint.isNotEmpty)
                ListTile(
                  leading: const Icon(Icons.info_outline),
                  title: Text(FuelDiary.visibleHint(draft.hint), style: muted),
                ),
            ],
          ),
          FormSection(
            header: tr('Positionen'),
            footer: draft.items.any(isUncertain) ? tr('Gelb = unsichere Schätzung, bitte Menge prüfen.') : null,
            children: [
              for (final item in draft.items)
                Dismissible(
                  key: ValueKey(item.id),
                  direction: DismissDirection.endToStart,
                  background: Container(
                    color: AppColors.of(context).alert,
                    alignment: Alignment.centerRight,
                    padding: const EdgeInsets.only(right: 16),
                    child: const Icon(Icons.delete, color: AppPalette.onColor),
                  ),
                  onDismissed: (_) =>
                      setState(() => draft.items = draft.items.where((other) => other != item).toList()),
                  child: _ItemRow(item: item, onOpen: () => _openItem(item), onChanged: () => setState(() {})),
                ),
              ListTile(
                leading: const Icon(Icons.add),
                title: Text(tr('Position hinzufügen')),
                onTap: () {
                  final item = MealItem(name: '', grams: 100, source: MealItemSource.manual, per100g: NutrientValues());
                  setState(() => draft.items = [...draft.items, item]);
                  _openItem(item);
                },
              ),
              if (widget.foods.isNotEmpty)
                PopupMenuButton<StoredFood>(
                  onSelected: (food) {
                    final item = food.item;
                    if (item != null) setState(() => draft.items = [...draft.items, item.copy()..id = newUuid()]);
                  },
                  itemBuilder: (_) => [
                    for (final food in widget.foods.take(30)) PopupMenuItem(value: food, child: Text(food.name)),
                  ],
                  child: ListTile(leading: Icon(Icons.star_border), title: Text(tr('Aus eigenen Lebensmitteln'))),
                ),
            ],
          ),
          if (ai.allows('meal_amend'))
            AmendSection(
              draft: draft,
              controller: widget.controller,
              foods: widget.foods,
              onChanged: () => setState(() {}),
            ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

/// Summe groß oben: kcal, Makros und „danach … kcal übrig“; Lücken in den Nährwerten werden genannt.
class DraftSummary extends StatelessWidget {
  const DraftSummary({super.key, required this.items, required this.remainingBefore});

  final List<MealItem> items;
  final double? remainingBefore;

  @override
  Widget build(BuildContext context) {
    final totals = NutritionSummary.totals(items);
    final kcal = totals[Nutrient.kcal] ?? 0;
    final theme = Theme.of(context);
    final missing = NutrientCheck.missing(Nutrient.protein, items);
    final after = remainingBefore == null ? null : remainingBefore! - kcal;
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Wrap statt Row: Bei großer Schrift rutscht „danach … übrig“ unter die kcal statt überzulaufen.
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.end,
            spacing: 12,
            children: [
              Text(
                tr('{0} kcal', [GermanFormat.grouped(kcal)]),
                style: theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.bold),
              ),
              if (after != null)
                Text(
                  after >= 0
                      ? tr('danach {0} übrig', [GermanFormat.grouped(after)])
                      : tr('danach {0} drüber', [GermanFormat.grouped(-after)]),
                  style: TextStyle(
                    color: after >= 0 ? theme.colorScheme.onSurfaceVariant : AppColors.of(context).alert,
                  ),
                ),
            ],
          ),
          Text(
            tr(
              'Protein {0} g · KH {1} g · '
              'Fett {2} g',
              [
                (totals[Nutrient.protein] ?? 0).round(),
                (totals[Nutrient.carbs] ?? 0).round(),
                (totals[Nutrient.fat] ?? 0).round(),
              ],
            ),
            style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
          ),
          if (missing > 0 && items.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                missing == 1
                    ? tr('Bei 1 Position fehlen Makros – Summe ohne sie.')
                    : tr('Bei {0} Positionen fehlen Makros.', [missing]),
                style: AppText.caption(context).copyWith(color: AppColors.of(context).caution),
              ),
            ),
        ],
      ),
    );
  }
}

/// Kompakte Zeile: Name, Menge, kcal und Protein; ± ändert um eine Portion bzw. 10 g.
class _ItemRow extends StatelessWidget {
  const _ItemRow({required this.item, required this.onOpen, required this.onChanged});

  final MealItem item;
  final VoidCallback onOpen;
  final VoidCallback onChanged;

  void _step(double direction) {
    if (item.portionCount case final count?) {
      final next = count + direction * (count < 1 ? 0.5 : 1);
      item.setPortions(next < 0 ? 0 : next);
    } else {
      final next = item.grams + direction * 10;
      item.grams = next < 0 ? 0 : next;
    }
    onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final amounts = item.amounts;
    return ListTile(
      leading: isUncertain(item)
          ? Semantics(
              label: tr('Unsichere Schätzung'),
              child: const CircleAvatar(radius: 4, backgroundColor: AppPalette.amber),
            )
          : null,
      title: Text(item.name.isEmpty ? tr('Neue Position') : item.name, maxLines: 2),
      subtitle: Text(
        // Geschützte Leerzeichen: Zahl und Einheit bleiben bei großer Schrift zusammen.
        tr(
          '{0} · {1} kcal · '
          '{2} g P{3}',
          [
            item.amountLabel,
            (amounts[Nutrient.kcal] ?? 0).round(),
            (amounts[Nutrient.protein] ?? 0).round(),
            item.source == MealItemSource.ai ? tr(' · geschätzt') : '',
          ],
        ),
      ),
      onTap: onOpen,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton.filledTonal(tooltip: tr('Weniger'), icon: const Icon(Icons.remove), onPressed: () => _step(-1)),
          IconButton.filledTonal(tooltip: tr('Mehr'), icon: const Icon(Icons.add), onPressed: () => _step(1)),
        ],
      ),
    );
  }
}

/// Menge (Portionen oder Gramm), eigene Portion und Nährwerte je 100 g einer Position.
class ItemDetailScreen extends StatefulWidget {
  const ItemDetailScreen({super.key, required this.item, required this.onChanged});

  final MealItem item;
  final VoidCallback onChanged;

  @override
  State<ItemDetailScreen> createState() => _ItemDetailScreenState();
}

class _ItemDetailScreenState extends State<ItemDetailScreen> {
  MealItem get item => widget.item;
  bool _inPortions = true;
  late final _name = TextEditingController(text: item.name);
  late final _portionName = TextEditingController(text: item.portion?.name ?? '');
  late final _portionGrams = TextEditingController(
    text: item.portion == null ? '' : GermanFormat.decimal(item.portion!.grams),
  );
  late final _grams = TextEditingController(text: GermanFormat.decimal(item.grams));

  static const _nutrients = [
    Nutrient.kcal,
    Nutrient.protein,
    Nutrient.carbs,
    Nutrient.sugar,
    Nutrient.fat,
    Nutrient.saturatedFat,
    Nutrient.fiber,
  ];

  void _changed() {
    setState(() {});
    widget.onChanged();
  }

  void _setGrams(double grams) {
    item.grams = grams < 0 ? 0 : grams;
    _grams.text = GermanFormat.decimal(item.grams);
    _changed();
  }

  @override
  void dispose() {
    for (final controller in [_name, _portionName, _portionGrams, _grams]) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final unit = item.isDrink ? 'ml' : 'g';
    final blsFood = item.source == MealItemSource.bls && item.blsCode != null ? BLS.food(item.blsCode!) : null;
    final warning = NutrientCheck.energyMismatch(item.per100g);
    final portion = item.portion;
    return Scaffold(
      appBar: AppBar(
        title: Text(item.name.isEmpty ? tr('Position') : item.name),
        actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr('Fertig')))],
      ),
      body: ListView(
        children: [
          FormSection(
            footer: item.source == MealItemSource.ai
                ? tr(
                    'Nährwerte sind von der KI geschätzt. Im Bundeslebensmittelschlüssel (BLS) stehen gemessene Werte.',
                  )
                : null,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: TextField(
                  controller: _name,
                  decoration: InputDecoration(labelText: tr('Lebensmittel')),
                  onChanged: (text) {
                    item.name = text;
                    widget.onChanged();
                  },
                ),
              ),
              ListTile(
                leading: blsFood == null ? const Icon(Icons.search) : null,
                title: Text(blsFood == null ? tr('Nährwerte aus dem BLS übernehmen') : 'BLS'),
                trailing: blsFood == null ? null : Text(blsFood.name),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => BLSPickerScreen(
                      initialQuery: item.searchTerm ?? item.name,
                      onSelect: (food) {
                        final applied = BLS.apply(food, item);
                        item
                          ..name = applied.name
                          ..per100g = applied.per100g
                          ..source = applied.source
                          ..blsCode = applied.blsCode
                          ..isDrink = applied.isDrink;
                        _name.text = item.name;
                        _changed();
                      },
                    ),
                  ),
                ),
              ),
            ],
          ),
          FormSection(
            header: tr('Menge · {0} kcal', [GermanFormat.grouped((item.amounts[Nutrient.kcal] ?? 0))]),
            children: [
              if (portion != null)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: SegmentedButton<bool>(
                    segments: [
                      ButtonSegment(value: true, label: Text(tr('Portionen'))),
                      ButtonSegment(value: false, label: Text(item.isDrink ? 'ml' : tr('Gramm'))),
                    ],
                    selected: {_inPortions},
                    onSelectionChanged: (selection) => setState(() => _inPortions = selection.first),
                  ),
                ),
              if (portion != null && _inPortions) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(
                    children: [
                      for (final count in PortionGuess.quickCounts)
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.all(4),
                            child: ((item.portionCount ?? 0) - count).abs() < 0.01
                                ? FilledButton(onPressed: () {}, child: Text(PortionGuess.format(count)))
                                : OutlinedButton(
                                    onPressed: () {
                                      item.setPortions(count);
                                      _changed();
                                    },
                                    child: Text(PortionGuess.format(count)),
                                  ),
                          ),
                        ),
                    ],
                  ),
                ),
                ListTile(
                  title: Text('${PortionGuess.format(item.portionCount ?? 0)} × ${portion.name}'),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: tr('Weniger'),
                        icon: const Icon(Icons.remove),
                        onPressed: () {
                          final next = (item.portionCount ?? 0) - 0.5;
                          item.setPortions(next < 0 ? 0 : next);
                          _changed();
                        },
                      ),
                      IconButton(
                        tooltip: tr('Mehr'),
                        icon: const Icon(Icons.add),
                        onPressed: () {
                          final next = (item.portionCount ?? 0) + 0.5;
                          item.setPortions(next > 50 ? 50 : next);
                          _changed();
                        },
                      ),
                    ],
                  ),
                ),
              ] else
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      OutlinedButton(onPressed: () => _setGrams(item.grams - 10), child: const Text('−10')),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _grams,
                          textAlign: TextAlign.center,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: InputDecoration(labelText: tr('Menge'), suffixText: unit),
                          onChanged: (text) {
                            item.grams = parseNumber(text) ?? item.grams;
                            _changed();
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(onPressed: () => _setGrams(item.grams + 10), child: const Text('+10')),
                    ],
                  ),
                ),
              if (item.amountText case final text? when text.isNotEmpty)
                ListTile(title: Text(tr('Schätzung: {0}', [text]), style: Theme.of(context).textTheme.bodySmall)),
            ],
          ),
          FormSection(
            header: tr('Eigene Portion'),
            footer: tr('Die App merkt sich Portion und Menge je Lebensmittel für das nächste Mal.'),
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: TextField(
                  controller: _portionName,
                  decoration: InputDecoration(labelText: tr('Name, z. B. Scheibe')),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: TextField(
                  controller: _portionGrams,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(labelText: tr('Gramm je Portion'), suffixText: 'g'),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              ListTile(
                title: Text(portion == null ? tr('Portion festlegen') : tr('Portion ändern')),
                enabled: (parseNumber(_portionGrams.text) ?? 0) > 0,
                onTap: () {
                  final grams = parseNumber(_portionGrams.text);
                  if (grams == null || grams <= 0) return;
                  final name = _portionName.text.trim();
                  item.portion = Portion(name.isEmpty ? tr('Portion') : name, grams);
                  _inPortions = true;
                  _changed();
                },
              ),
              // Übliche Maße zum Antippen, statt Name und Gramm selbst einzutragen.
              if (HouseholdMeasures.of(item.name, isDrink: item.isDrink) case final measures when measures.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Wrap(
                      spacing: 8,
                      children: [
                        for (final measure in measures)
                          ActionChip(
                            label: Text('${measure.name} (${GermanFormat.number(measure.grams)} $unit)'),
                            onPressed: () {
                              item.portion = measure;
                              _portionName.text = measure.name;
                              _portionGrams.text = GermanFormat.decimal(measure.grams);
                              _inPortions = true;
                              _changed();
                            },
                          ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          FormSection(
            header: tr('Nährwerte je 100 {0}', [unit]),
            footer: tr('„–“ = unbekannt; zählt in der Summe nicht mit. Quelle: {0}.', [mealItemSourceText(item)]),
            children: [
              for (final nutrient in _nutrients)
                _NutrientField(
                  key: ValueKey('${item.id}-${nutrient.rawValue}-${item.source.rawValue}'),
                  nutrient: nutrient,
                  value: item.per100g[nutrient],
                  onChanged: (value) {
                    item.per100g[nutrient] = value;
                    item.corrected = true;
                    _changed();
                  },
                ),
              if (warning != null)
                ListTile(
                  leading: Icon(Icons.warning_amber_rounded, color: AppColors.of(context).caution),
                  title: Text(warning, style: TextStyle(color: AppColors.of(context).caution)),
                ),
            ],
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

class _NutrientField extends StatefulWidget {
  const _NutrientField({super.key, required this.nutrient, required this.value, required this.onChanged});

  final Nutrient nutrient;
  final double? value;
  final ValueChanged<double?> onChanged;

  @override
  State<_NutrientField> createState() => _NutrientFieldState();
}

class _NutrientFieldState extends State<_NutrientField> {
  late final _text = TextEditingController(text: widget.value == null ? '' : GermanFormat.decimal(widget.value!));

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListTile(
    title: Text(widget.nutrient.label),
    trailing: SizedBox(
      width: 130,
      child: TextField(
        controller: _text,
        textAlign: TextAlign.end,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(hintText: '–', suffixText: widget.nutrient.unit, border: InputBorder.none),
        onChanged: (text) => widget.onChanged(text.trim().isEmpty ? null : parseNumber(text)),
      ),
    ),
  );
}

/// „Fehlt etwas?“ im Entwurf: per Text oder über Hinweise auf oft Übersehenes ergänzen. Die KI liefert nur neue
/// Positionen, die angehängt werden; bestehende bleiben, wie sie sind, und lassen sich weiter bearbeiten.
class AmendSection extends StatefulWidget {
  const AmendSection({
    super.key,
    required this.draft,
    required this.controller,
    required this.foods,
    required this.onChanged,
  });

  final MealDraft draft;
  final NutritionController controller;
  final List<StoredFood> foods;
  final VoidCallback onChanged;

  @override
  State<AmendSection> createState() => _AmendSectionState();
}

class _AmendSectionState extends State<AmendSection> {
  final _text = TextEditingController();
  bool _working = false;
  String? _note;

  @override
  void initState() {
    super.initState();
    _text.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _amend() async {
    final draft = widget.draft;
    setState(() => _working = true);
    final result = await widget.controller.amend(draft.items, _text.text, photo: draft.photo, foods: widget.foods);
    if (!mounted) return;
    setState(() {
      _working = false;
      if (result == null) {
        _note = widget.controller.errorMessage;
        widget.controller.errorMessage = null;
        return;
      }
      if (result.items.isEmpty) {
        _note = result.hint.isEmpty ? tr('Nichts zu ergänzen erkannt – bitte genauer beschreiben.') : result.hint;
        return;
      }
      draft.items = [...draft.items, ...result.items];
      final kcal = (NutritionSummary.totals(result.items)[Nutrient.kcal] ?? 0).round();
      _note = tr(
        'Ergänzt: {0} ({1} kcal, geschätzt).'
        '{2}',
        [
          result.items.map((item) => item.name).join(', '),
          GermanFormat.grouped(kcal),
          result.hint.isEmpty ? '' : ' ${result.hint}',
        ],
      );
      final added = {for (final item in result.items) FoodSearch.normalized(item.name)};
      draft.possiblyMissing = draft.possiblyMissing
          .where((hint) => !added.any((name) => name.contains(FoodSearch.normalized(hint))))
          .toList();
      _text.clear();
    });
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final draft = widget.draft;
    return FormSection(
      header: tr('Fehlt etwas?'),
      footer: tr(
        'Ergänzungen kommen als neue Positionen dazu – nichts Bestehendes wird überschrieben. Mengen und Nährwerte '
        'der KI sind Schätzungen; prüfe sie oder ändere sie durch Antippen.',
      ),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: TextField(
            controller: _text,
            minLines: 1,
            maxLines: 4,
            decoration: InputDecoration(hintText: tr('z. B. noch 150 g Hähnchenbrust und 1 EL Olivenöl')),
          ),
        ),
        if (draft.possiblyMissing.isNotEmpty)
          Padding(
            padding: const EdgeInsets.all(8),
            child: Wrap(
              spacing: 8,
              children: [
                for (final hint in draft.possiblyMissing)
                  ActionChip(
                    label: Text('+ $hint'),
                    onPressed: () => _text.text = _text.text.isEmpty ? hint : '${_text.text}, $hint',
                  ),
              ],
            ),
          ),
        ListTile(
          leading: const Icon(Icons.auto_awesome),
          title: Text(_working ? tr('Wird ergänzt …') : tr('Per KI ergänzen')),
          enabled: !_working && _text.text.trim().isNotEmpty,
          onTap: _amend,
        ),
        if (_note case final note?) ListTile(title: Text(note, style: Theme.of(context).textTheme.bodySmall)),
      ],
    );
  }
}
