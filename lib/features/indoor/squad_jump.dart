import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ui/liquid.dart';
import '../../ui/tokens.dart';
import '../social/social_views.dart';
import 'indoor_providers.dart';
import 'indoor_ride_controller.dart';
import 'squad_controller.dart';

/// Freunde im Squad, zu denen man auf der Strecke springen kann: fahren gerade, Verbindung steht, weit genug weg.
List<SquadMember> jumpTargets(SquadController squad, IndoorRideController ride) => [
  if (squad.isRiding && (squad.squad?.hasRoute ?? false))
    for (final member in squad.others)
      if (member.state case final state? when !member.isStale && !state.finished && ride.canJumpTo(state.meters))
        member,
];

/// Nachfragen und zu [member] springen. Gesprungen wird an die Stelle, die beim Bestätigen zuletzt gemeldet war.
Future<void> jumpToFriend(BuildContext context, WidgetRef ref, SquadMember member) async {
  final messenger = ScaffoldMessenger.of(context);
  final squad = ref.read(squadProvider);
  final ride = ref.read(indoorRideProvider);
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(tr('Zu {0} springen?', [member.name])),
      content: Text(
        tr(
          'Du fährst an derselben Stelle der Strecke weiter. Deine Kilometer und Höhenmeter zählen nur, was du selbst '
          'gefahren bist. Für Bestzeiten zählt die Fahrt dann nicht.',
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(tr('Abbrechen'))),
        TextButton(
          key: const ValueKey('quads:springen-ok'),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(tr('Springen')),
        ),
      ],
    ),
  );
  if (confirmed != true) return;
  final target = jumpTargets(squad, ride).where((friend) => friend.username == member.username).firstOrNull?.state;
  final jumped = target != null && ride.jumpTo(target.meters);
  messenger.showSnackBar(
    SnackBar(
      content: Text(
        jumped
            ? tr('Du fährst jetzt bei {0}.', [member.name])
            : tr('Zu {0} kannst du gerade nicht springen.', [member.name]),
      ),
    ),
  );
}

/// Knopf auf der Karte im Vollbild: zu einem Freund springen, bei mehreren erst auswählen. Ohne Ziel nicht zu sehen.
class SquadJumpButton extends ConsumerWidget {
  const SquadJumpButton({super.key});

  Future<void> _choose(BuildContext context, WidgetRef ref, List<SquadMember> targets) async {
    final member = targets.length == 1
        ? targets.single
        : await showModalBottomSheet<SquadMember>(
            context: context,
            useSafeArea: true,
            isScrollControlled: true,
            builder: (context) => _JumpSheet(targets: targets),
          );
    if (member != null && context.mounted) await jumpToFriend(context, ref, member);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final targets = jumpTargets(ref.watch(squadProvider), ref.watch(indoorRideProvider));
    if (targets.isEmpty) return const SizedBox.shrink();
    return IconButton.filledTonal(
      key: const ValueKey('quads:springen'),
      tooltip: targets.length == 1 ? tr('Zu {0} springen', [targets.single.name]) : tr('Zu einem Freund springen'),
      icon: const Icon(Icons.group),
      onPressed: () => _choose(context, ref, targets),
    );
  }
}

class _JumpSheet extends StatelessWidget {
  const _JumpSheet({required this.targets});

  final List<SquadMember> targets;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.only(bottom: LiquidSpacing.xl),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(LiquidSpacing.page, LiquidSpacing.l, LiquidSpacing.page, LiquidSpacing.s),
          child: Text(tr('Zu wem springen?'), style: AppText.title(context)),
        ),
        for (final member in targets)
          ListTile(
            leading: Avatar(person: member.person),
            title: Text(member.name),
            subtitle: Text(tr('bei {0}', [SquadGap.meters(member.state!.meters)])),
            onTap: () => Navigator.of(context).pop(member),
          ),
      ],
    ),
  );
}
