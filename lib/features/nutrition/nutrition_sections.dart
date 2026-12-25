part of 'nutrition_screen.dart';

/// Abschnitte und Aktionen der Ernährungsseite: Aktionen je Mahlzeit, Warteschlange, Check-in, KI-Auswertung, Suche.
extension _NutritionSections on _NutritionScreenState {
  Future<void> _mealActions(StoredMeal meal) async {
    final settings = ref.read(coachSettingsProvider);
    final favorite = MealShortcuts.favorite(meal.items, favorites: settings.favoriteMeals);
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              leading: const Icon(Icons.pie_chart_outline),
              title: const Text('Gegessene Menge ändern'),
              subtitle: const Text('Halbe Portion, ¾, Nachschlag …'),
              onTap: () {
                Navigator.of(sheet).pop();
                unawaited(_changePortion(meal));
              },
            ),
            ListTile(
              leading: const Icon(Icons.replay),
              title: const Text('Erneut eintragen'),
              onTap: () {
                Navigator.of(sheet).pop();
                _after(_controller.repeatMeal(meal));
              },
            ),
            for (final target in MealCategory.values.where((category) => category != meal.category))
              ListTile(
                leading: const Icon(Icons.swap_vert),
                title: Text('Verschieben nach ${target.label}'),
                onTap: () {
                  Navigator.of(sheet).pop();
                  _after(_controller.move(meal, target));
                },
              ),
            if (favorite != null)
              ListTile(
                leading: const Icon(Icons.star_border),
                title: const Text('Aus Favoriten entfernen'),
                onTap: () {
                  Navigator.of(sheet).pop();
                  settings.favoriteMeals = settings.favoriteMeals.where((other) => other.id != favorite.id).toList();
                },
              )
            else
              ListTile(
                leading: const Icon(Icons.star),
                title: const Text('Als Favorit merken'),
                onTap: () {
                  Navigator.of(sheet).pop();
                  settings.favoriteMeals = [
                    ...settings.favoriteMeals,
                    FavoriteMeal(title: meal.title, items: meal.items, category: meal.category),
                  ];
                },
              ),
            if (ref.read(aiClientProvider).isConfigured)
              ListTile(
                leading: const Icon(Icons.ios_share),
                title: const Text('Teilen …'),
                onTap: () {
                  Navigator.of(sheet).pop();
                  _push((_) => ShareMealScreen(title: meal.title, items: meal.items), fullscreen: true);
                },
              ),
            ListTile(
              leading: const Icon(Icons.restaurant_menu),
              title: const Text('Als eigenes Rezept speichern'),
              onTap: () async {
                Navigator.of(sheet).pop();
                final save = await showDialog<bool>(
                  context: context,
                  builder: (dialog) => AlertDialog(
                    title: const Text('Als eigenes Rezept speichern'),
                    content: const Text(
                      'Unter „Eigene Rezepte“ kannst du Portionen und gekochtes Gewicht für Meal-Prep festlegen.',
                    ),
                    actions: [
                      TextButton(onPressed: () => Navigator.of(dialog).pop(false), child: const Text('Abbrechen')),
                      TextButton(onPressed: () => Navigator.of(dialog).pop(true), child: const Text('Sichern')),
                    ],
                  ),
                );
                if (save ?? false) {
                  settings.ownRecipes = [...settings.ownRecipes, OwnRecipe.fromMeal(meal.title, meal.items)];
                }
              },
            ),
            ListTile(
              leading: Icon(Icons.delete_outline, color: AppColors.of(context).alert),
              title: Text('Löschen', style: TextStyle(color: AppColors.of(context).alert)),
              onTap: () {
                Navigator.of(sheet).pop();
                _after(_controller.delete(meal));
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _pendingSection() {
    final waiting = _controller.waiting;
    final automatic = waiting.any((item) => item.autoLog);
    return FormSection(
      header: 'Wartet auf Auswertung',
      footer: automatic
          ? 'Gesichert. Automatisch eingetragene Fotos wertet die App aus, sobald Netz und KI verfügbar sind – auch im '
                'Hintergrund – mit der Uhrzeit der Aufnahme. Antippen wertet sofort aus.'
          : 'Gesichert, bis die Auswertung klappt. Antippen wertet sofort aus, Wischen löscht.',
      children: [
        for (final item in waiting)
          Dismissible(
            key: ValueKey(item.id),
            direction: DismissDirection.endToStart,
            background: Container(color: AppColors.of(context).alert),
            onDismissed: (_) => _controller.removePending(item),
            child: _PendingRow(
              item: item,
              photo: _controller.pendingPhoto(item),
              enabled: !_controller.isWorking,
              onTap: () => _after(_controller.retryItem(item, _foods)),
            ),
          ),
      ],
    );
  }

  Widget _checkInSection() => FormSection(
    header: 'Wochen-Check-in',
    footer:
        'Einmal pro Woche: Passt dein Verlauf zum Ziel? Falls nicht, schlägt die App eine Anpassung der Tagesziele vor '
        '– sie ändert nichts ohne dein OK.',
    children: [
      ListTile(
        leading: const Icon(Icons.event_available),
        title: const Text('Gewichtstrend und Verbrauch ansehen'),
        trailing: const DisclosureChevron(),
        onTap: () => _push((_) => const WeightTrendScreen()),
      ),
      ListTile(
        title: const Text('Diese Woche überspringen'),
        onTap: () {
          final settings = ref.read(coachSettingsProvider);
          settings.nutrition = settings.nutrition.copy()..lastCheckInDay = _controller.today;
        },
      ),
    ],
  );

  Widget _reviewSection() {
    final ai = ref.read(aiClientProvider);
    final controller = _controller;
    return FormSection(
      header: 'KI-Auswertung',
      footer: controller.reviewModel != null
          ? 'KI · ${controller.reviewModel}. Schätzungen – Nährwerte aus Fotos können deutlich abweichen.'
          : (!ai.isConfigured ? 'Dafür den KI-Worker in den Einstellungen einrichten.' : null),
      children: [
        for (final point in controller.reviewPoints) ListTile(title: Text(point)),
        if (!ref.watch(appAccessProvider).canAsk('nutrition_review'))
          const PlusNotice(feature: PlusFeature.coach, title: 'Ernährung und Training auswerten')
        else
          ListTile(
            leading: const Icon(Icons.auto_awesome),
            title: const Text('Ernährung und Training auswerten'),
            enabled: !controller.isWorking && ai.allows('nutrition_review'),
            onTap: () => controller.review(meals: _meals, activities: _activities, recovery: _recoveryText),
          ),
      ],
    );
  }
}

/// Wartende Auswertung: Vorschau des Fotos, Beschreibung, Stand (automatisch / letzter Fehler) und Uhrzeit der Aufnahme.
class _PendingRow extends StatelessWidget {
  const _PendingRow({required this.item, required this.photo, required this.enabled, required this.onTap});

  final PendingAnalysis item;
  final Uint8List? photo;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final time = DateFormat.Hm('de_DE').format(item.eatenAt.toLocal());
    final status = item.autoLog
        ? 'Wird automatisch eingetragen'
        : (item.lastError == null ? 'Antippen zum Auswerten' : 'Fehlgeschlagen – antippen zum erneuten Versuch');
    return ListTile(
      enabled: enabled,
      onTap: onTap,
      leading: photo == null
          ? Icon(item.hasPhoto ? Icons.photo_outlined : Icons.chat_bubble_outline)
          : ClipRRect(
              borderRadius: LiquidRadii.innerAll,
              child: Image.memory(photo!, width: 44, height: 44, fit: BoxFit.cover),
            ),
      title: Text(item.text.trim().isEmpty ? 'Foto' : item.text.trim(), maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(status, style: AppText.footnote(context).copyWith(color: AppColors.muted(context))),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(time, style: AppText.footnote(context).copyWith(color: AppColors.muted(context))),
          const SizedBox(width: LiquidSpacing.s),
          Icon(
            item.autoLog ? Icons.schedule : Icons.refresh,
            size: 20,
            color: item.autoLog ? AppColors.of(context).info : null,
            semanticLabel: 'Jetzt auswerten',
          ),
        ],
      ),
    );
  }
}
