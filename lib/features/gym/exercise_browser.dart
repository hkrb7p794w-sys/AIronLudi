import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/providers.dart';
import '../../ui/components.dart';
import '../../ui/liquid.dart';
import '../../ui/tokens.dart';
import 'exercise_picker.dart';
import 'gym_providers.dart';

/// Suchfeld in der Leiste von Bibliothek und Übungsauswahl, mit Löschen-Knopf.
class ExerciseSearchBar extends StatelessWidget implements PreferredSizeWidget {
  const ExerciseSearchBar({super.key, required this.controller, required this.hint});

  final TextEditingController controller;
  final String hint;

  @override
  Size get preferredSize => const Size.fromHeight(56);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
    child: ListenableBuilder(
      listenable: controller,
      builder: (context, _) => TextField(
        controller: controller,
        textInputAction: TextInputAction.search,
        autocorrect: false,
        decoration: InputDecoration(
          hintText: hint,
          prefixIcon: const Icon(Icons.search),
          suffixIcon: controller.text.isEmpty
              ? null
              : IconButton(tooltip: tr('Suche leeren'), icon: const Icon(Icons.clear), onPressed: controller.clear),
          isDense: true,
          border: const OutlineInputBorder(),
        ),
      ),
    ),
  );
}

/// Übungen finden: nach Muskel und Gerät filtern, zuletzt trainierte zuerst, bei einer Suche die besten Treffer oben.
/// Gemeinsam für Bibliothek und Übungsauswahl; die Zeilen baut [row]. Lange Listen entstehen erst beim Scrollen.
class ExerciseBrowser extends ConsumerStatefulWidget {
  const ExerciseBrowser({super.key, required this.search, required this.row, required this.create, this.top});

  final TextEditingController search;
  final Widget Function(ExerciseInfo exercise) row;

  /// „Eigene Übung anlegen“.
  final VoidCallback create;

  /// Hinweis über den Filtern (z. B. die bisherige Auswahl).
  final Widget? top;

  @override
  ConsumerState<ExerciseBrowser> createState() => _ExerciseBrowserState();
}

class _ExerciseBrowserState extends ConsumerState<ExerciseBrowser> {
  MuscleGroup? _group;
  Equipment? _tool;
  bool _onlyAvailable = true;

  @override
  void initState() {
    super.initState();
    widget.search.addListener(_changed);
  }

  @override
  void dispose() {
    widget.search.removeListener(_changed);
    super.dispose();
  }

  void _changed() => setState(() {});

  /// Bibliothekskarte mit Überschrift, deren Zeilen erst beim Scrollen gebaut werden.
  Widget _section(String header, List<ExerciseInfo> items) => SliverMainAxisGroup(
    slivers: [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(LiquidSpacing.page + 18, 14, LiquidSpacing.page + 18, 8),
          child: Text(header.toUpperCase(), style: LiquidText.sectionHeader(context)),
        ),
      ),
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(LiquidSpacing.page, 0, LiquidSpacing.page, 6),
        sliver: DecoratedSliver(
          decoration: BoxDecoration(
            color: LiquidTheme.of(context).fillFor(context),
            borderRadius: BorderRadius.circular(LiquidRadii.card),
          ),
          sliver: SliverList.separated(
            itemCount: items.length,
            separatorBuilder: (_, _) => FormSection.rowDivider(leading: true),
            itemBuilder: (_, index) => Material(type: MaterialType.transparency, child: widget.row(items[index])),
          ),
        ),
      ),
    ],
  );

  /// Nichts gefunden: Treffer mit anderen Geräten anbieten oder die Filter aufheben, sonst selbst anlegen.
  Widget _empty(GymSettings gym) {
    final text = widget.search.text.trim();
    final others = ExerciseLibrary.search(text, custom: gym.customExercises).length;
    final filtered = _group != null || _tool != null || _onlyAvailable;
    return FormSection(
      children: [
        ListTile(
          title: Text(
            text.isEmpty ? tr('Keine Übung passt zu diesen Filtern.') : tr('Keine Übung für „{0}“ gefunden.', [text]),
            style: AppText.body(context).copyWith(color: AppColors.muted(context)),
          ),
        ),
        if (filtered && others > 0)
          ListTile(
            leading: const Icon(Icons.filter_alt_off_outlined),
            title: Text(
              others == 1 ? tr('Ohne Filter: 1 Treffer zeigen') : tr('Ohne Filter: {0} Treffer zeigen', [others]),
            ),
            onTap: () => setState(() {
              _group = null;
              _tool = null;
              _onlyAvailable = false;
            }),
          ),
      ],
    );
  }

  Widget _filters() => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: Row(
      spacing: 8,
      children: [
        FilterChip(
          label: Text(tr('Meine Ausstattung')),
          selected: _onlyAvailable,
          onSelected: (value) => setState(() => _onlyAvailable = value),
        ),
        for (final tool in Equipment.values)
          ChoiceChip(
            label: Text(tool.label),
            selected: _tool == tool,
            onSelected: (_) => setState(() => _tool = _tool == tool ? null : tool),
          ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final gym = ref.watch(coachSettingsProvider).gym;
    final text = widget.search.text.trim();
    final items = ExerciseLibrary.search(
      text,
      custom: gym.customExercises,
      available: _onlyAvailable ? gym.equipment : null,
      group: _group,
      tool: _tool,
    );
    final sessions = ref.watch(gymControllerProvider.select((controller) => controller.sessions));
    final byID = {for (final item in items) item.id: item};
    final recent = text.isEmpty
        ? [for (final id in GymStats.recentExercises(sessions, limit: 30)) ?byID[id]].take(6).toList()
        : const <ExerciseInfo>[];
    final own = [
      for (final item in items)
        if (item.isCustom) item,
    ];
    return CustomScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        if (widget.top case final top?) SliverToBoxAdapter(child: top),
        SliverToBoxAdapter(
          child: MuscleGroupChips(selection: _group, onChanged: (group) => setState(() => _group = group)),
        ),
        SliverToBoxAdapter(child: _filters()),
        if (items.isEmpty)
          SliverToBoxAdapter(child: _empty(gym))
        else if (text.isNotEmpty)
          _section(items.length == 1 ? tr('1 Treffer') : tr('{0} Treffer', [items.length]), items)
        else ...[
          if (recent.isNotEmpty) _section(tr('Zuletzt trainiert'), recent),
          if (own.isNotEmpty) _section(tr('Eigene Übungen'), own),
          for (final group in MuscleGroup.values)
            if ([
                  for (final item in items)
                    if (item.group == group && !item.isCustom) item,
                ]
                case final inGroup when inGroup.isNotEmpty)
              _section('${group.rawValue} · ${inGroup.length}', inGroup),
        ],
        SliverToBoxAdapter(
          child: FormSection(
            children: [
              ListTile(leading: const Icon(Icons.add), title: Text(tr('Eigene Übung anlegen')), onTap: widget.create),
            ],
          ),
        ),
        SliverPadding(padding: EdgeInsets.only(bottom: 24 + MediaQuery.paddingOf(context).bottom)),
      ],
    );
  }
}
