part of 'meal_editor.dart';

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
          result.items.map((item) => item.label).join(', '),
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
