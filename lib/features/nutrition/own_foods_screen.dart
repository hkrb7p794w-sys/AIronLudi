import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/repositories/meal_repository.dart';
import '../../data/storage.dart';
import '../../ui/components.dart';
import '../../ui/error_text.dart';
import '../../ui/tokens.dart';
import 'meal_editor.dart';

/// Gemerkte Lebensmittel ansehen, ändern und löschen (häufig genutzte zuerst). Eingetragene Mahlzeiten bleiben, wie sie
/// sind.
class OwnFoodsScreen extends ConsumerStatefulWidget {
  const OwnFoodsScreen({super.key});

  @override
  ConsumerState<OwnFoodsScreen> createState() => _OwnFoodsScreenState();
}

class _OwnFoodsScreenState extends ConsumerState<OwnFoodsScreen> {
  final _search = TextEditingController();
  List<StoredFood>? _foods;
  String? _error;

  MealRepository get _repository => ref.read(mealRepositoryProvider);

  @override
  void initState() {
    super.initState();
    _search.addListener(() => setState(() {}));
    unawaited(_load());
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final foods = await _repository.foods();
      if (mounted) {
        setState(() {
          _foods = foods;
          _error = null;
        });
      }
    } on Object catch (error) {
      if (mounted) {
        setState(() => _error = userErrorText(error, tr('Das hat nicht geklappt. Bitte versuche es noch einmal.')));
      }
    }
  }

  Future<void> _edit(StoredFood food) async {
    final item = food.item?.copy();
    if (item == null) return;
    var changed = false;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ItemDetailScreen(item: item, onChanged: () => changed = true),
      ),
    );
    if (!changed) return;
    if (item.name.trim().isEmpty) item.name = food.name;
    await _repository.replaceFood(food.key, item);
    await _load();
  }

  Future<bool> _confirmDelete(StoredFood food) async =>
      await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text(tr('„{0}“ löschen?', [tr(food.name)])),
          content: Text(
            tr(
              'Portion und eigene Nährwerte gehen verloren. Eingetragene Mahlzeiten bleiben, und beim nächsten Eintragen '
              'merkt sich die App das Lebensmittel neu.',
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(dialog).pop(false), child: Text(tr('Abbrechen'))),
            TextButton(
              onPressed: () => Navigator.of(dialog).pop(true),
              child: Text(tr('Löschen'), style: TextStyle(color: AppColors.of(context).alert)),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _delete(StoredFood food) async {
    if (!await _confirmDelete(food)) return;
    await _repository.deleteFood(food.key);
    await _load();
  }

  static String _caption(StoredFood food) {
    final item = food.item;
    if (item == null) return tr('Nicht lesbar');
    final kcal = item.per100g[Nutrient.kcal];
    return [
      if (kcal != null) tr('{0} kcal je 100 {1}', [GermanFormat.grouped(kcal), item.isDrink ? 'ml' : 'g']),
      if (food.useCount > 0) tr('{0}-mal eingetragen', [food.useCount]),
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final foods = _foods;
    final query = _search.text.trim().toLowerCase();
    final shown = [
      for (final food in foods ?? const <StoredFood>[])
        if ([food.name, tr(food.name)].any((name) => name.toLowerCase().contains(query))) food,
    ];
    return Scaffold(
      appBar: AppBar(title: Text(tr('Eigene Lebensmittel'))),
      body: switch ((foods, _error)) {
        (_, final error?) => ListView(
          children: [
            ListTile(title: Text(tr('Laden hat nicht geklappt')), subtitle: Text(error)),
            ListTile(leading: const Icon(Icons.refresh), title: Text(tr('Erneut versuchen')), onTap: _load),
          ],
        ),
        (null, _) => const Center(child: CircularProgressIndicator()),
        _ => Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: AppSearchField(controller: _search, hint: tr('Lebensmittel suchen')),
            ),
            Expanded(
              child: shown.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        query.isEmpty
                            ? tr('Noch keine Lebensmittel. Die App merkt sich, was du einträgst.')
                            : tr('Nichts gefunden.'),
                      ),
                    )
                  : ListView.builder(
                      itemCount: shown.length,
                      itemBuilder: (context, index) {
                        final food = shown[index];
                        return ListTile(
                          key: ValueKey('lebensmittel:${food.key}'),
                          title: Text(tr(food.name)),
                          subtitle: Text(_caption(food)),
                          onTap: food.item == null ? null : () => _edit(food),
                          trailing: IconButton(
                            tooltip: tr('{0} löschen', [tr(food.name)]),
                            icon: const Icon(Icons.delete_outline),
                            onPressed: () => _delete(food),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      },
    );
  }
}
