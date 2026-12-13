import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/providers.dart';
import '../../ui/components.dart';
import '../../ui/liquid.dart';
import '../../ui/state_views.dart';
import '../../ui/tokens.dart';
import '../account/account_views.dart';
import '../social/social_views.dart';
import 'indoor_providers.dart';
import 'indoor_ride_controller.dart';
import 'indoor_route_views.dart';
import 'squad_controller.dart';
import 'squad_lobby_screen.dart';

/// Startseite von AIronSquads: offene Squads und Einladungen, beitreten mit Code.
class IndoorSquadSection extends ConsumerStatefulWidget {
  const IndoorSquadSection({super.key});

  @override
  ConsumerState<IndoorSquadSection> createState() => _IndoorSquadSectionState();
}

class _IndoorSquadSectionState extends ConsumerState<IndoorSquadSection> {
  @override
  void initState() {
    super.initState();
    unawaited(ref.read(squadProvider).refreshList());
  }

  Future<void> _join() async {
    final code = await showSquadCodeDialog(context);
    if (code == null || !mounted) return;
    await openSquadLobby(context, ref, code: code);
  }

  @override
  Widget build(BuildContext context) {
    final squad = ref.watch(squadProvider);
    ref.watch(accountServiceProvider);
    if (!squad.isAvailable) {
      return FormSection(
        header: 'Squads',
        children: [
          EmptyNotice(
            text: 'Mit einem Konto fährst du mit Freunden auf derselben Strecke.',
            action: 'Anmelden',
            icon: Icons.groups_outlined,
            onAction: () => presentAccountAuth(context, AccountAuthMode.login),
          ),
        ],
      );
    }
    return FormSection(
      header: 'Squads',
      footer: 'Einen Squad erstellst du in der Vorschau einer Strecke mit „Mit Freunden fahren“.',
      children: [
        for (final open in squad.openSquads)
          ListTile(
            key: ValueKey('squads:squad:${open.code}'),
            leading: Icon(open.status == SquadStatus.invited ? Icons.mail_outline : Icons.groups_outlined),
            title: Text(open.title),
            subtitle: Text(
              [
                if (open.status == SquadStatus.invited)
                  'Einladung von ${open.host?.displayName ?? 'Freunden'}'
                else
                  '${open.joined.length} dabei',
                routeKilometers(open.length),
                if (open.startsIn case final seconds? when seconds <= 0) 'läuft',
              ].join(' · '),
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => openSquadLobby(context, ref, code: open.code),
          ),
        ListTile(
          key: const ValueKey('squads:squad-beitreten'),
          leading: const Icon(Icons.group_add_outlined),
          title: const Text('Squad beitreten'),
          subtitle: const Text('Mit dem Code von Freunden'),
          trailing: const Icon(Icons.chevron_right),
          onTap: _join,
        ),
      ],
    );
  }
}

/// Code eingeben (sechs Zeichen); `null` bei Abbruch.
Future<String?> showSquadCodeDialog(BuildContext context) =>
    showDialog<String>(context: context, builder: (context) => const _SquadCodeDialog());

class _SquadCodeDialog extends StatefulWidget {
  const _SquadCodeDialog();

  @override
  State<_SquadCodeDialog> createState() => _SquadCodeDialogState();
}

class _SquadCodeDialogState extends State<_SquadCodeDialog> {
  final _field = TextEditingController();

  String get _code => SquadCode.normalize(_field.text);

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final valid = SquadCode.isValid(_code);
    return AlertDialog(
      title: const Text('Squad beitreten'),
      content: TextField(
        key: const ValueKey('squads:squad-code-eingabe'),
        controller: _field,
        autofocus: true,
        textCapitalization: TextCapitalization.characters,
        decoration: const InputDecoration(labelText: 'Code', hintText: 'z. B. ABC 234'),
        onChanged: (_) => setState(() {}),
        onSubmitted: (_) {
          if (valid) Navigator.of(context).pop(_code);
        },
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Abbrechen')),
        TextButton(
          key: const ValueKey('squads:squad-code-weiter'),
          onPressed: valid ? () => Navigator.of(context).pop(_code) : null,
          child: const Text('Weiter'),
        ),
      ],
    );
  }
}

/// Freunde auf Karte und Profil (ohne dich, ohne verlorene Verbindung).
List<RouteFriend> squadFriends(SquadController squad) => [
  for (final member in squad.others)
    if (member.state case final state? when !member.isStale)
      (
        name: member.name,
        initial: member.person.initial,
        meters: state.meters,
        color: Avatar.colorFor(member.username),
      ),
];

/// Rangliste des Squads während der Fahrt und in der Auswertung: Abstand in Metern und Sekunden, Watt, W/kg, km/h.
class SquadBoard extends ConsumerWidget {
  const SquadBoard({super.key, required this.ride});

  final IndoorRideController ride;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final squad = ref.watch(squadProvider);
    final current = squad.squad;
    if (current == null || !squad.isRiding && ride.phase != RidePhase.finished) return const SizedBox.shrink();
    final devices = ref.watch(trainerDevicesProvider);
    final kg = ref.watch(indoorSetupProvider).riderKg;
    final watts = devices.power ?? 0;
    final mine = SquadRiderState(
      meters: ride.distanceMeters,
      watts: watts,
      speedKmh: ride.speedKmh,
      elapsed: ride.elapsed,
      wattsPerKilogram: squad.shareWkg && kg > 0 ? watts / kg : null,
      finished: ride.phase == RidePhase.finished,
    );
    final me = squad.me;
    final riders = SquadGap.ranked<({SquadMember? member, SquadRiderState? state})>([
      (member: null, state: mine),
      for (final member in squad.others) (member: member, state: member.state),
    ], (rider) => rider.state);
    return Padding(
      padding: const EdgeInsets.only(bottom: LiquidSpacing.m),
      child: LiquidCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Squad · ${current.title}', style: AppText.headline(context)),
            if (squad.error case final error?)
              Padding(
                padding: const EdgeInsets.only(top: LiquidSpacing.xs),
                child: Text(
                  'Verbindung gestört: $error Die App versucht es weiter.',
                  key: const ValueKey('squads:squad-fehler'),
                  style: AppText.caption(context).copyWith(color: AppColors.of(context).caution),
                ),
              ),
            for (final (index, rider) in riders.indexed)
              _SquadRow(
                key: ValueKey('squads:squad-fahrer:${rider.member?.username ?? me ?? 'ich'}'),
                place: index + 1,
                member: rider.member,
                state: rider.state,
                mine: mine,
              ),
          ],
        ),
      ),
    );
  }
}

class _SquadRow extends StatelessWidget {
  const _SquadRow({super.key, required this.place, required this.member, required this.state, required this.mine});

  final int place;

  /// `null`: du.
  final SquadMember? member;
  final SquadRiderState? state;
  final SquadRiderState mine;

  String _gap() {
    final member = this.member;
    final state = this.state;
    if (member == null) return 'du';
    if (state == null) return 'noch nicht losgefahren';
    if (member.isStale) return 'Verbindung weg';
    if (state.finished) return 'im Ziel · ${RideRecords.clock(state.elapsed)}';
    final gap = SquadGap.between(myMeters: mine.meters, mySpeedKmh: mine.speedKmh, other: state);
    final where = gap.meters >= 0 ? 'hinter dir' : 'vor dir';
    return [
      SquadGap.meters(gap.meters),
      if (gap.seconds case final seconds?) SquadGap.clock(seconds),
      where,
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final state = this.state;
    final member = this.member;
    final values = state == null
        ? '–'
        : [
            '${state.watts} W',
            if (state.wattsPerKilogram case final wkg?) '${GermanFormat.decimal((wkg * 10).round() / 10)} W/kg',
            '${GermanFormat.decimal((state.speedKmh * 10).round() / 10)} km/h',
          ].join(' · ');
    final name = member?.name ?? 'Du';
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: member == null
          ? CircleAvatar(radius: 18, child: Text('$place'))
          : Stack(
              clipBehavior: Clip.none,
              children: [
                Avatar(person: member.person),
                Positioned(right: -4, bottom: -4, child: _Place(place: place)),
              ],
            ),
      title: Text(name, style: member == null ? const TextStyle(fontWeight: FontWeight.w600) : null),
      subtitle: Text('${_gap()}\n$values'),
      isThreeLine: true,
    );
  }
}

class _Place extends StatelessWidget {
  const _Place({required this.place});

  final int place;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(color: Theme.of(context).colorScheme.surface, shape: BoxShape.circle),
    child: Padding(
      padding: const EdgeInsets.all(3),
      child: Text('$place', style: AppText.caption(context)),
    ),
  );
}
