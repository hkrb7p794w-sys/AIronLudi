import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/providers.dart';
import '../../ui/components.dart';

/// Schuh bzw. Rad einer Aktivität ansehen und ändern; unsichtbar ohne angelegtes Material der Sportart.
class ActivityGearSection extends ConsumerWidget {
  const ActivityGearSection({super.key, required this.activity});

  final GarminActivity activity;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(coachSettingsProvider);
    final gear = settings.gear;
    final day = activity.day;
    final kind = switch (activity.sport) {
      ActivitySport.run => GearKind.shoes,
      ActivitySport.bike => GearKind.bike,
      _ => null,
    };
    final choices = [
      for (final item in gear.items)
        if (item.kind == kind && day != null && item.usedOn(day)) item,
    ];
    if (choices.isEmpty) return const SizedBox.shrink();
    final current = gear.gearOf(activity);
    final label = kind == GearKind.shoes ? tr('Schuh') : tr('Rad');
    return FormSection(
      children: [
        ListTile(
          key: const ValueKey('aktivitaet:material'),
          leading: const Icon(Icons.build_outlined),
          title: Text(label),
          subtitle: Text(current?.name ?? tr('keine Zuordnung')),
          trailing: const DisclosureChevron(),
          onTap: () async {
            final chosen = await showModalBottomSheet<String>(
              context: context,
              showDragHandle: true,
              builder: (context) => SafeArea(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final item in choices)
                      ListTile(
                        title: Text(item.name),
                        trailing: item.id == current?.id ? const Icon(Icons.check) : null,
                        onTap: () => Navigator.of(context).pop(item.id),
                      ),
                    ListTile(
                      title: Text(tr('Ohne Zuordnung')),
                      trailing: current == null ? const Icon(Icons.check) : null,
                      onTap: () => Navigator.of(context).pop(GearLibrary.none),
                    ),
                  ],
                ),
              ),
            );
            if (chosen != null) settings.gear = settings.gear.assigning(activity.id, chosen);
          },
        ),
      ],
    );
  }
}
