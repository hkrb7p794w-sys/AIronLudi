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
import 'indoor_workout_views.dart';
import 'squad_controller.dart';
import 'squad_jump.dart';
import 'squad_lobby_screen.dart';

/// Startseite von AIronQuads: offene Squads und Einladungen, beitreten mit Code.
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

  /// Workout wählen und daraus einen Squad ohne Strecke machen (alle im ERG, jede Person nach ihrer FTP).
  Future<void> _workout() async {
    final workout = await showSquadWorkoutPicker(context);
    if (workout == null || !mounted) return;
    await openSquadLobby(context, ref, workout: shareWorkout(ref, workout));
  }

  @override
  Widget build(BuildContext context) {
    final squad = ref.watch(squadProvider);
    ref.watch(accountServiceProvider);
    if (!squad.isAvailable) {
      return FormSection(
        header: tr('Squads'),
        children: [
          EmptyNotice(
            text: tr('Mit einem Konto fährst du mit Freunden auf derselben Strecke und bei offenen Events mit.'),
            action: tr('Anmelden'),
            icon: Icons.groups_outlined,
            onAction: () => presentAccountAuth(context, AccountAuthMode.login),
          ),
        ],
      );
    }
    return FormSection(
      header: tr('Squads'),
      footer: tr(
        'Einen Squad auf einer Strecke erstellst du in ihrer Vorschau mit „Mit Freunden fahren“. Im Workout fahren '
        'alle nach ihrer eigenen FTP.',
      ),
      children: [
        // Offene Events stehen unter „Events“.
        for (final open in squad.openSquads)
          if (!open.isPublic)
            ListTile(
              key: ValueKey('quads:squad:${open.code}'),
              leading: Icon(open.status == SquadStatus.invited ? Icons.mail_outline : Icons.groups_outlined),
              title: Text(open.title),
              subtitle: Text(
                [
                  if (open.status == SquadStatus.invited)
                    tr('Einladung von {0}', [open.host?.displayName ?? tr('Freunden')])
                  else
                    tr('{0} dabei', [open.joined.length]),
                  if (open.hasRoute) routeKilometers(open.length) else tr('Workout'),
                  if (open.startsIn case final seconds? when seconds <= 0)
                    tr('läuft')
                  else if (squad.startOf(open) case final start? when open.isPlanned)
                    SquadEvent.startLabel(start, now: squad.now()),
                ].join(' · '),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => openSquadLobby(context, ref, code: open.code),
            ),
        ListTile(
          key: const ValueKey('quads:squad-workout'),
          leading: const Icon(Icons.fitness_center),
          title: Text(tr('Workout mit Freunden')),
          subtitle: Text(tr('Alle im ERG, gleichzeitig')),
          trailing: const Icon(Icons.chevron_right),
          onTap: squad.busy ? null : _workout,
        ),
        ListTile(
          key: const ValueKey('quads:squad-beitreten'),
          leading: const Icon(Icons.group_add_outlined),
          title: Text(tr('Squad beitreten')),
          subtitle: Text(tr('Mit dem Code von Freunden')),
          trailing: const Icon(Icons.chevron_right),
          onTap: _join,
        ),
      ],
    );
  }
}

/// Workout für einen Squad wählen: Einheiten aus dem Plan, eigene Workouts und Vorlagen (mit der eigenen FTP);
/// `null` bei Abbruch.
Future<TrainerWorkout?> showSquadWorkoutPicker(BuildContext context) => showModalBottomSheet<TrainerWorkout>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (context) => const _SquadWorkoutPicker(),
);

class _SquadWorkoutPicker extends ConsumerWidget {
  const _SquadWorkoutPicker();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plan = [
      for (final option in ref.watch(indoorPlanOptionsProvider))
        if (option.workout case final workout? when !option.rampTest) (option: option, workout: workout),
    ];
    final own = ref.watch(customWorkoutsProvider);
    final templates = [
      for (final template in CustomWorkout.templates())
        if (!own.any((workout) => workout.id == template.id)) template,
    ];
    final ftp = ref.watch(indoorFtpProvider) ?? 200;
    final toTrainer = ref.watch(customTrainerWorkoutProvider);
    Widget custom(CustomWorkout workout) => ListTile(
      key: ValueKey('quads:squad-workout:${workout.id}'),
      leading: const Icon(Icons.fitness_center),
      title: Text(workout.label),
      subtitle: Text(customWorkoutCaption(workout, ftp: ftp)),
      onTap: () => Navigator.of(context).pop(toTrainer(workout)),
    );
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.7,
      maxChildSize: 0.95,
      builder: (context, controller) => ListView(
        controller: controller,
        padding: const EdgeInsets.only(bottom: LiquidSpacing.xxl),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(LiquidSpacing.page, LiquidSpacing.l, LiquidSpacing.page, 0),
            child: Text(tr('Workout mit Freunden'), style: AppText.title(context)),
          ),
          if (plan.isNotEmpty)
            FormSection(
              header: tr('Aus deinem Plan'),
              children: [
                for (final (index, item) in plan.indexed)
                  ListTile(
                    key: ValueKey('quads:squad-workout:plan:$index'),
                    leading: const Icon(Icons.event_note),
                    title: Text(item.option.title),
                    subtitle: Text(item.option.caption),
                    onTap: () => Navigator.of(context).pop(item.workout),
                  ),
              ],
            ),
          if (own.isNotEmpty)
            FormSection(header: tr('Eigene Workouts'), children: [for (final workout in own) custom(workout)]),
          FormSection(
            header: tr('Vorlagen'),
            footer: tr('Die Watt rechnet jede Person mit ihrer eigenen FTP.'),
            children: [for (final workout in templates) custom(workout)],
          ),
          FormSection(
            header: tr('Bibliothek'),
            children: [for (final entry in WorkoutLibrary.all) custom(entry.workout)],
          ),
        ],
      ),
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
      title: Text(tr('Squad beitreten')),
      content: TextField(
        key: const ValueKey('quads:squad-code-eingabe'),
        controller: _field,
        autofocus: true,
        textCapitalization: TextCapitalization.characters,
        decoration: InputDecoration(labelText: tr('Code'), hintText: tr('z. B. ABC 234')),
        onChanged: (_) => setState(() {}),
        onSubmitted: (_) {
          if (valid) Navigator.of(context).pop(_code);
        },
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr('Abbrechen'))),
        TextButton(
          key: const ValueKey('quads:squad-code-weiter'),
          onPressed: valid ? () => Navigator.of(context).pop(_code) : null,
          child: Text(tr('Weiter')),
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
      target: ride.targetWatts,
      finished: ride.phase == RidePhase.finished,
    );
    final me = squad.me;
    // Im Workout ohne Strecke gibt es kein Vorn und Hinten: du zuerst, dann alle anderen.
    final ranked = current.hasRoute;
    final everyone = <({SquadMember? member, SquadRiderState? state})>[
      (member: null, state: mine),
      for (final member in squad.others) (member: member, state: member.state),
    ];
    final riders = ranked ? SquadGap.ranked(everyone, (rider) => rider.state) : everyone;
    final targets = {for (final member in jumpTargets(squad, ride)) member.username};
    return Padding(
      padding: const EdgeInsets.only(bottom: LiquidSpacing.m),
      child: LiquidCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${current.isPlanned ? tr('Event') : tr('Squad')} · ${current.title}',
              style: AppText.headline(context),
            ),
            if (squad.error case final notice?)
              Padding(
                padding: const EdgeInsets.only(top: LiquidSpacing.xs),
                child: Text(
                  tr('Verbindung gestört: {0} Die App versucht es weiter.', [notice]),
                  key: const ValueKey('quads:squad-fehler'),
                  style: AppText.caption(context).copyWith(color: AppColors.of(context).caution),
                ),
              ),
            for (final (index, rider) in riders.indexed)
              _SquadRow(
                key: ValueKey('quads:squad-fahrer:${rider.member?.username ?? me ?? 'ich'}'),
                place: index + 1,
                member: rider.member,
                state: rider.state,
                mine: mine,
                ranked: ranked,
                onJump: switch (rider.member) {
                  final member? when targets.contains(member.username) => () => jumpToFriend(context, ref, member),
                  _ => null,
                },
              ),
          ],
        ),
      ),
    );
  }
}

class _SquadRow extends StatelessWidget {
  const _SquadRow({
    super.key,
    required this.place,
    required this.member,
    required this.state,
    required this.mine,
    this.ranked = true,
    this.onJump,
  });

  final int place;

  /// Zu dieser Person springen; `null`, wenn das gerade nicht geht.
  final VoidCallback? onJump;

  /// Auf einer Strecke mit Platz und Abstand; im Workout mit Ziel-Watt.
  final bool ranked;

  /// `null`: du.
  final SquadMember? member;
  final SquadRiderState? state;
  final SquadRiderState mine;

  /// „Ziel 240 W · 96 %“: wie nah jemand im Workout an den eigenen Ziel-Watt fährt.
  static String _aim(SquadRiderState state) => switch (state.target) {
    final target? when target > 0 => tr('Ziel {0} W · {1} %', [target, (state.watts / target * 100).round()]),
    _ => tr('fährt'),
  };

  String _gap() {
    final member = this.member;
    final state = this.state;
    if (member == null) return ranked ? tr('du') : _aim(mine);
    if (state == null) return tr('noch nicht losgefahren');
    if (member.isStale) return tr('Verbindung weg');
    if (state.finished) return '${ranked ? tr('im Ziel') : tr('fertig')} · ${RideRecords.clock(state.elapsed)}';
    if (!ranked) return _aim(state);
    final gap = SquadGap.between(myMeters: mine.meters, mySpeedKmh: mine.speedKmh, other: state);
    final where = gap.meters >= 0 ? tr('hinter dir') : tr('vor dir');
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
            if (ranked) Units.text('${GermanFormat.decimal((state.speedKmh * 10).round() / 10)} km/h'),
          ].join(' · ');
    final name = member?.name ?? tr('Du');
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: switch (member) {
        null => CircleAvatar(radius: 18, child: ranked ? Text('$place') : const Icon(Icons.person_outline)),
        final member when !ranked => Avatar(person: member.person),
        final member => Stack(
          clipBehavior: Clip.none,
          children: [
            Avatar(person: member.person),
            Positioned(right: -4, bottom: -4, child: _Place(place: place)),
          ],
        ),
      },
      title: Text(name, style: member == null ? const TextStyle(fontWeight: FontWeight.w600) : null),
      subtitle: Text('${_gap()}\n$values'),
      isThreeLine: true,
      trailing: onJump == null
          ? null
          : IconButton.filledTonal(
              key: ValueKey('quads:springen:${member?.username}'),
              tooltip: tr('Zu {0} springen', [name]),
              icon: const Icon(Icons.keyboard_double_arrow_right),
              onPressed: onJump,
            ),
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
