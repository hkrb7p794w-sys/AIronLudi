import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/storage.dart';
import '../../services/providers.dart';
import '../../ui/components.dart';
import '../../ui/state_views.dart';
import '../../ui/tokens.dart';
import 'gear_edit_screen.dart';

/// Material, dessen Wechsel fällig ist (Hinweis auf „Heute“ und im Verlauf).
List<GearItem> dueGear(GearLibrary gear, List<GarminActivity> activities) {
  if (gear.items.every((item) => item.limitKilometers == null || !item.isActive)) return const [];
  final kilometers = gear.kilometers(activities);
  return [
    for (final item in gear.items)
      if (gear.statusOf(item, kilometers[item.id] ?? 0) == GearStatus.due) item,
  ];
}

String gearKilometers(double value) => Units.text('${GermanFormat.decimal(value.roundToDouble())} km');

/// Schuhe, Räder und Radteile mit ihren Kilometern.
class GearScreen extends ConsumerStatefulWidget {
  const GearScreen({super.key});

  @override
  ConsumerState<GearScreen> createState() => _GearScreenState();
}

class _GearScreenState extends ConsumerState<GearScreen> {
  List<GarminActivity>? _activities;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() => _failed = false);
    final List<GarminActivity> activities;
    try {
      activities = await ref.read(activityRepositoryProvider).all();
    } on Object {
      if (mounted) setState(() => _failed = true);
      return;
    }
    if (mounted) setState(() => _activities = activities);
  }

  void _edit(GearKind kind, {GearItem? item, String? bikeID}) => unawaited(
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => GearEditScreen(kind: kind, item: item, bikeID: bikeID),
      ),
    ),
  );

  Future<void> _addPart(GearItem bike) async {
    final kind = await showModalBottomSheet<GearKind>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final kind in GearKind.values)
              if (kind.isPart) ListTile(title: Text(kind.label), onTap: () => Navigator.of(context).pop(kind)),
          ],
        ),
      ),
    );
    if (kind != null && mounted) _edit(kind, bikeID: bike.id);
  }

  @override
  Widget build(BuildContext context) {
    final gear = ref.watch(coachSettingsProvider).gear;
    final activities = _activities;
    if (activities == null) {
      return Scaffold(
        appBar: AppBar(title: Text(tr('Schuhe & Räder'))),
        body: _failed
            ? ListView(
                children: [
                  FormSection(
                    children: [
                      ErrorNotice(
                        title: tr('Kilometer nicht geladen'),
                        message: tr(
                          'Die Aktivitäten ließen sich nicht lesen. Deine Schuhe und Räder sind gespeichert.',
                        ),
                        onRetry: () => unawaited(_load()),
                      ),
                    ],
                  ),
                ],
              )
            : const Center(child: CircularProgressIndicator()),
      );
    }
    final kilometers = gear.kilometers(activities);
    Widget row(GearItem item, {String? value}) => _GearRow(
      item: item,
      inUse: gear.inUse(item),
      status: gear.statusOf(item, kilometers[item.id] ?? 0),
      bikeName: gear.inUse(item) ? null : gear.item(item.bikeID)?.name,
      kilometers: kilometers[item.id] ?? 0,
      onTap: () => _edit(item.kind, item: item, bikeID: item.bikeID),
    );
    final retired = [
      for (final item in gear.items)
        if (!gear.inUse(item)) item,
    ];
    return Scaffold(
      appBar: AppBar(title: Text(tr('Schuhe & Räder'))),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          FormSection(
            header: tr('Laufschuhe'),
            footer: tr(
              'Läufe zählen für den Schuh, der als Standard markiert ist. In der Aktivität kannst du einen anderen '
              'wählen.',
            ),
            children: [
              for (final item in gear.items)
                if (item.kind == GearKind.shoes && item.isActive) row(item),
              ListTile(
                key: const ValueKey('material:schuh'),
                leading: const Icon(Icons.add),
                title: Text(tr('Laufschuh hinzufügen')),
                onTap: () => _edit(GearKind.shoes),
              ),
            ],
          ),
          for (final bike in gear.items)
            if (bike.kind == GearKind.bike && bike.isActive)
              FormSection(
                header: bike.name,
                children: [
                  row(bike),
                  for (final part in gear.items)
                    if (part.bikeID == bike.id && part.isActive) row(part),
                  ListTile(
                    key: ValueKey('material:teil-${bike.id}'),
                    leading: const Icon(Icons.add),
                    title: Text(tr('Teil hinzufügen')),
                    onTap: () => _addPart(bike),
                  ),
                ],
              ),
          FormSection(
            footer: tr('Fahrten zählen für das Rad, das als Standard markiert ist, und für seine Teile.'),
            children: [
              ListTile(
                key: const ValueKey('material:rad'),
                leading: const Icon(Icons.add),
                title: Text(tr('Rad hinzufügen')),
                onTap: () => _edit(GearKind.bike),
              ),
            ],
          ),
          if (retired.isNotEmpty)
            FormSection(header: tr('Abgelegt'), children: [for (final item in retired) row(item)]),
        ],
      ),
    );
  }
}

class _GearRow extends StatelessWidget {
  const _GearRow({
    required this.item,
    required this.inUse,
    required this.status,
    required this.bikeName,
    required this.kilometers,
    required this.onTap,
  });

  final GearItem item;
  final bool inUse;
  final GearStatus status;
  final String? bikeName;
  final double kilometers;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final limit = item.limitKilometers;
    final colors = AppColors.of(context);
    final (hint, color) = switch (status) {
      GearStatus.due => (tr('Wechsel fällig'), colors.alert),
      GearStatus.soon => (tr('bald wechseln'), colors.caution),
      GearStatus.fine => (null, Theme.of(context).colorScheme.primary),
    };
    final caption = [
      if (item.kind.isPart && (item.kind.label != item.name || bikeName != null)) item.kind.label,
      ?bikeName,
      if (item.isDefault && inUse) tr('Standard'),
      if (item.end case final end?) tr('bis {0}', [GermanFormat.date(end)]),
      ?hint,
    ].join(' · ');
    return ListTile(
      key: ValueKey('material:${item.id}'),
      title: Text(item.name),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 4,
        children: [
          Text(
            limit == null
                ? gearKilometers(kilometers)
                : tr('{0} von {1}', [gearKilometers(kilometers), gearKilometers(limit)]),
          ),
          if (caption.isNotEmpty) Text(caption),
          if (limit != null && limit > 0 && inUse)
            ExcludeSemantics(
              child: LinearProgressIndicator(value: (kilometers / limit).clamp(0, 1).toDouble(), color: color),
            ),
        ],
      ),
      trailing: const DisclosureChevron(),
      onTap: onTap,
    );
  }
}
