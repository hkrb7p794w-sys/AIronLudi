import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../data/settings/settings_store.dart';
import '../../data/storage.dart';
import '../../services/providers.dart';
import '../../services/trainer/trainer_devices.dart';
import '../../ui/components.dart';
import '../../ui/liquid.dart';
import '../../ui/share_origin.dart';
import '../../ui/tokens.dart';
import '../social/report_views.dart';
import '../social/social_views.dart';
import 'indoor_providers.dart';
import 'indoor_ride_controller.dart';
import 'indoor_route_detail_screen.dart';
import 'indoor_route_views.dart';
import 'indoor_workout_views.dart';
import 'squad_controller.dart';
import 'squad_event_views.dart';

/// Squad öffnen: mit [code] beitreten bzw. ansehen, mit [create] aus der Vorschau einer Strecke (samt Workout, falls
/// gewählt) oder mit [workout] ohne Strecke neu erstellen; mit [event] (bzw. `create.event`) als Event mit fester
/// Startzeit. Bei einem Fehler bleibt es beim Hinweis unten.
Future<void> openSquadLobby(
  BuildContext context,
  WidgetRef ref, {
  String? code,
  RouteRide? create,
  SquadWorkout? workout,
  SquadEventPlan? event,
}) async {
  final squad = ref.read(squadProvider);
  final messenger = ScaffoldMessenger.of(context);
  final navigator = Navigator.of(context);
  final ok = switch ((code, create, workout)) {
    (_, final create?, _) => await squad.create(
      route: create.route,
      limit: create.limit,
      workout: switch (create.workout) {
        final chosen? => shareWorkout(ref, chosen, erg: create.erg),
        null => null,
      },
      startAt: create.event?.start,
      isPublic: create.event?.isPublic ?? false,
    ),
    (_, _, final workout?) => await squad.create(
      workout: workout,
      startAt: event?.start,
      isPublic: event?.isPublic ?? false,
    ),
    (final code?, _, _) => await squad.open(code),
    _ => false,
  };
  if (!ok) {
    messenger.showSnackBar(SnackBar(content: Text(squad.error ?? tr('Squad nicht geladen.'))));
    return;
  }
  await navigator.push(MaterialPageRoute<void>(builder: (_) => SquadLobbyScreen(options: create)));
}

/// Workout für den Squad: in Promille der eigenen FTP, Pulsbereiche als Zone – so fährt es jede Person nach ihrer FTP.
SquadWorkout shareWorkout(WidgetRef ref, TrainerWorkout workout, {bool erg = true}) => SquadWorkout.from(
  workout,
  ftp: ref.read(indoorFtpProvider) ?? 200,
  maxHeartRate: ref.read(maxHeartRateProvider).value?.value,
  erg: erg,
);

/// Workout des Squads mit der eigenen FTP (ohne FTP 200 W) und dem eigenen Maximalpuls.
TrainerWorkout? ownSquadWorkout(WidgetRef ref, SquadWorkout? workout) => workout?.toTrainer(
  ftp: ref.read(indoorFtpProvider) ?? 200,
  maxHeartRate: ref.read(maxHeartRateProvider).value?.value,
);

/// Wartebereich eines Squads: Strecke, Code und Link, wer dabei ist, Freunde einladen, gemeinsamer Start.
class SquadLobbyScreen extends ConsumerStatefulWidget {
  const SquadLobbyScreen({super.key, this.options});

  /// Eigene Wahl aus der Vorschau (Wind, Workout, Verpflegung, Ghost) für wen den Squad erstellt hat.
  final RouteRide? options;

  @override
  ConsumerState<SquadLobbyScreen> createState() => _SquadLobbyScreenState();
}

class _SquadLobbyScreenState extends ConsumerState<SquadLobbyScreen> {
  late final SquadController _squad;
  var _started = false;

  @override
  void initState() {
    super.initState();
    _squad = ref.read(squadProvider)
      ..watchLobby()
      ..addListener(_startWhenDue);
  }

  @override
  void dispose() {
    _squad
      ..removeListener(_startWhenDue)
      ..stopLobby();
    super.dispose();
  }

  void _startWhenDue() {
    final countdown = _squad.countdown;
    if (_started || countdown == null || countdown > 0 || countdown <= -5) return;
    if (_squad.squad?.status != SquadStatus.joined) return;
    if (ref.read(trainerDevicesProvider).trainerState != TrainerLinkState.connected) return;
    if (ref.read(indoorRideProvider).phase != RidePhase.ready) return;
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (mounted) _ride();
      })
      ..ensureVisualUpdate();
  }

  /// Eigener Schalter „Nach dem Workout weiterfahren“ (fehlt = an).
  bool get _continuesAfterWorkout {
    final store = ref.read(settingsStoreProvider);
    return !store.contains(SettingsKeys.trainerAfterWorkout) || store.boolValue(SettingsKeys.trainerAfterWorkout);
  }

  /// Losfahren mit der Strecke bzw. dem Workout des Squads; der eigene Stand geht ab jetzt an alle.
  void _ride() {
    final squad = _squad.squad;
    final lobby = ModalRoute.of(context);
    final route = _squad.route;
    final shared = _squad.workout;
    final ride = ref.read(indoorRideProvider);
    // Eine laufende Fahrt (z. B. Link während der Fahrt geöffnet) wird nie ersetzt: Sie wäre ohne Auswertung weg.
    if (_started || squad == null || (route == null && shared == null) || _busy(ride.phase)) return;
    _started = true;
    final options = widget.options;
    // Wer den Squad erstellt hat, fährt die eigene Wahl aus der Vorschau, alle anderen das Workout nach ihrer FTP.
    final workout = options?.workout ?? ownSquadWorkout(ref, shared);
    if (route == null) {
      ride.start(kind: RideKind.workout, workout: workout);
    } else {
      // Weiterfahren nach Distanz bzw. Zeit: wer erstellt hat, wie in der Vorschau gewählt; alle anderen nach ihrem
      // Schalter „Am Ziel weiterfahren“, wenn der Squad eine solche Grenze hat (ein Teilstück endet an seinem Ende).
      final limited = squad.limit.meters != null || squad.limit.seconds != null;
      final onward = options != null
          ? options.onward
          : (limited && ref.read(settingsStoreProvider).boolValue(SettingsKeys.trainerOnward) ? route : null);
      ride.start(
        kind: RideKind.route,
        route: route,
        limit: squad.limit,
        onward: onward,
        wind: options?.wind ?? RideWind.calm,
        workout: workout,
        routeErg: options?.erg ?? shared?.erg ?? false,
        pacing: options?.pacing,
        pacingErg: options?.pacingErg ?? false,
        fuel: options?.fuel,
        ghost: options?.ghost ?? true,
        origin: options?.origin,
        afterWorkout: options?.afterWorkout ?? _continuesAfterWorkout,
      );
    }
    final devices = ref.read(trainerDevicesProvider);
    final kg = ref.read(indoorSetupProvider).riderKg;
    _squad.attach(ride, () {
      final watts = devices.power ?? 0;
      return SquadRiderState(
        meters: ride.distanceMeters,
        watts: watts,
        speedKmh: ride.speedKmh,
        elapsed: ride.elapsed,
        wattsPerKilogram: _squad.shareWkg && kg > 0 ? watts / kg : null,
        target: ride.targetWatts,
        finished: ride.phase == RidePhase.finished,
      );
    });
    Navigator.of(context)
      ..popUntil((shown) => shown == lobby)
      ..pop();
  }

  static bool _busy(RidePhase phase) => phase == RidePhase.riding || phase == RidePhase.paused;

  Future<void> _leave() async {
    final squad = _squad.squad;
    if (squad == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(switch ((squad.isHost, squad.isPlanned)) {
          (true, true) => tr('Event absagen?'),
          (true, false) => tr('Squad beenden?'),
          (false, true) => tr('Event verlassen?'),
          (false, false) => tr('Squad verlassen?'),
        }),
        content: Text(switch ((squad.isHost, squad.isPlanned)) {
          (true, true) => tr(
            'Das Event endet für alle und verschwindet aus der Liste. Wer gerade fährt, fährt allein weiter.',
          ),
          (true, false) => tr('Der Squad endet für alle. Wer gerade fährt, fährt allein weiter.'),
          (false, _) when squad.isPublic => tr('Du fährst nicht mehr mit. Unter „Events“ kommst du wieder hinein.'),
          (false, _) => tr('Du fährst nicht mehr mit. Mit dem Code kommst du wieder hinein.'),
        }),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(tr('Abbrechen'))),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(squad.isHost ? (squad.isPlanned ? tr('Absagen') : tr('Beenden')) : tr('Verlassen')),
          ),
        ],
      ),
    );
    if (!(confirmed ?? false)) return;
    if (await _squad.leave() && mounted) Navigator.of(context).pop();
  }

  Future<void> _invite() async {
    final usernames = await showModalBottomSheet<List<String>>(
      context: context,
      isScrollControlled: true,
      builder: (_) =>
          _InviteSheet(already: {for (final member in _squad.squad?.members ?? const <SquadMember>[]) member.username}),
    );
    if (usernames != null && usernames.isNotEmpty) await _squad.invite(usernames);
  }

  @override
  Widget build(BuildContext context) {
    final squad = ref.watch(squadProvider);
    final current = squad.squad;
    final ready =
        ref.watch(trainerDevicesProvider.select((devices) => devices.trainerState)) == TrainerLinkState.connected;
    final phase = ref.watch(indoorRideProvider.select((ride) => ride.phase));
    final riding = _busy(phase);
    if (current == null) {
      return Scaffold(
        appBar: AppBar(title: Text(tr('Squad'))),
        body: Center(child: Text(tr('Der Squad ist beendet.'))),
      );
    }
    final route = squad.route;
    final countdown = squad.countdown;
    final joined = current.status == SquadStatus.joined;
    // Gemeinsamer Start: Wer bereit ist, fährt bei null von selbst los (nicht, wer viel später dazukommt, und nicht über
    // eine Fahrt hinweg, die noch läuft oder deren Auswertung offen ist).
    _startWhenDue();
    final share = squad.shareURL;
    final host = current.host?.displayName ?? tr('der Person, die ihn erstellt hat');
    final workout = squad.workout;
    final preview = route == null ? ownSquadWorkout(ref, workout) : null;
    return Scaffold(
      appBar: AppBar(title: Text(current.title)),
      body: ListView(
        padding: const EdgeInsets.only(top: LiquidSpacing.s, bottom: 32),
        children: [
          if (route != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: LiquidSpacing.page),
              child: IndoorRouteMap(route: route, height: 180),
            )
          else if (preview != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: LiquidSpacing.page),
              child: WorkoutProfile(key: const ValueKey('quads:squad-workout-profil'), workout: preview, height: 96),
            ),
          FormSection(
            header: tr('Code'),
            footer: [
              if (current.hasRoute) routeKilometers(current.length),
              if (workout != null) ...[
                if (current.hasRoute) tr('mit Workout „{0}“', [workout.title]),
                CustomWorkout.durationLabel(workout.totalSeconds),
                tr('jede Person nach ihrer FTP'),
              ],
              if (current.limit.seconds case final seconds?) tr('{0} min', [seconds ~/ 60]),
              if (current.limit.meters case final meters?)
                L10n.pick(german: 'bis ${routeKilometers(meters)}', english: 'up to ${routeKilometers(meters)}'),
              if (current.isPublic)
                tr('Offenes Event: Alle mit Konto auf diesem Server sehen es unter „Events“ und fahren ohne Code mit.')
              else
                tr('Mit Code oder Link kommen Freunde dazu (eigenes Konto auf demselben Server).'),
            ].join(' · '),
            children: [
              ListTile(
                title: Text(
                  SquadCode.display(current.code),
                  key: const ValueKey('quads:squad-code'),
                  style: LiquidText.kpi(context),
                  semanticsLabel: tr('Code {0}', [current.code.split('').join(' ')]),
                ),
                trailing: IconButton(
                  tooltip: tr('Code kopieren'),
                  icon: const Icon(Icons.copy),
                  onPressed: () => Clipboard.setData(ClipboardData(text: current.code)),
                ),
              ),
              if (share != null)
                ListTile(
                  key: const ValueKey('quads:squad-teilen'),
                  leading: const Icon(Icons.ios_share),
                  title: Text(tr('Link teilen')),
                  onTap: () => SharePlus.instance.share(
                    ShareParams(
                      sharePositionOrigin: shareOrigin(),
                      subject: AppTerms.indoor,
                      text: tr('Fahr mit mir „{0}“ in AIronQuads: {1} (Code {2})', [
                        current.title,
                        share,
                        current.code,
                      ]),
                    ),
                  ),
                ),
            ],
          ),
          FormSection(
            header: tr('Dabei'),
            children: [
              for (final member in current.members)
                ListTile(
                  key: ValueKey('quads:squad-mitglied:${member.username}'),
                  leading: Avatar(person: member.person),
                  title: Text(member.username == squad.me ? tr('{0} (du)', [member.name]) : member.name),
                  subtitle: Text(switch (member.status) {
                    _ when member.isHost =>
                      current.isPlanned ? tr('hat das Event geplant') : tr('hat den Squad erstellt'),
                    SquadStatus.invited => tr('eingeladen'),
                    _ => tr('dabei'),
                  }),
                  trailing: member.username == squad.me ? null : const DisclosureChevron(),
                  onTap: member.username == squad.me
                      ? null
                      : () => openPerson(context, username: member.username, displayName: member.name),
                ),
              if (joined)
                ListTile(
                  key: const ValueKey('quads:squad-einladen'),
                  leading: const Icon(Icons.person_add_alt),
                  title: Text(tr('Freunde einladen')),
                  onTap: squad.busy ? null : _invite,
                ),
            ],
          ),
          FormSection(
            footer: tr('Mit den Watt verrät W/kg ungefähr dein Gewicht. Puls und Gewicht gehen nie an den Squad.'),
            children: [
              SwitchListTile.adaptive(
                key: const ValueKey('quads:squad-wkg'),
                value: squad.shareWkg,
                onChanged: squad.setShareWkg,
                title: Text(tr('W/kg zeigen')),
              ),
            ],
          ),
          if (squad.error case final error?)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: LiquidSpacing.page),
              child: Text(
                error,
                key: const ValueKey('quads:squad-fehler'),
                style: AppText.footnote(context).copyWith(color: AppColors.of(context).alert),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(LiquidSpacing.page, LiquidSpacing.m, LiquidSpacing.page, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: LiquidSpacing.s,
              children: [
                if (!joined) ...[
                  if (current.isPlanned && countdown != null && countdown > 0)
                    Text(
                      SquadEvent.waitLabel(countdown, now: squad.now()) ?? '',
                      key: const ValueKey('quads:event-start-text'),
                      style: AppText.headline(context),
                      textAlign: TextAlign.center,
                    ),
                  FilledButton.icon(
                    key: const ValueKey('quads:squad-mitfahren'),
                    onPressed: squad.busy ? null : squad.join,
                    icon: const Icon(Icons.group_add_outlined),
                    label: Text(tr('Mitfahren')),
                  ),
                ] else ...[
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      switch (countdown) {
                        null when current.isHost => tr('Starte, wenn alle da sind. Alle fahren dann gleichzeitig los.'),
                        null => tr('Wartet auf den Start von {0}.', [host]),
                        final seconds when seconds > 0 => SquadEvent.waitLabel(seconds, now: squad.now()) ?? '',
                        final seconds => tr('{0} fährt seit {1}.', [
                          current.isPlanned ? tr('Das Event') : tr('Der Squad'),
                          RideRecords.clock(-seconds),
                        ]),
                      },
                      key: const ValueKey('quads:squad-start-text'),
                      style: switch (countdown) {
                        final seconds? when seconds >= 3600 => AppText.title(context),
                        final seconds? when seconds > 0 => LiquidText.kpi(context),
                        _ => AppText.body(context),
                      },
                      textAlign: TextAlign.center,
                    ),
                  ),
                  // Event: Wer zur Startzeit im Wartebereich ist und den Trainer verbunden hat, fährt von selbst los.
                  if (current.isPlanned && countdown != null && countdown > 0)
                    Text(
                      [
                        tr('Sei vor dem Start hier und verbinde den Trainer: Bei null fahren alle gemeinsam los.'),
                        if (countdown > SquadEvent.reminderLead.inSeconds && squad.remindsOfEvents)
                          tr('Zehn Minuten vorher kommt eine Erinnerung.'),
                      ].join(' '),
                      key: const ValueKey('quads:event-hinweis'),
                      style: AppText.footnote(context).copyWith(color: AppColors.muted(context)),
                      textAlign: TextAlign.center,
                    ),
                  if (countdown == null && current.isHost)
                    FilledButton.icon(
                      key: const ValueKey('quads:squad-start'),
                      onPressed: squad.busy ? null : squad.startTogether,
                      icon: const Icon(Icons.flag_outlined),
                      label: Text(tr('Gemeinsam starten (in 10 s)')),
                    ),
                  if (countdown == null || countdown <= 0)
                    OutlinedButton.icon(
                      key: const ValueKey('quads:squad-losfahren'),
                      onPressed: ready && !riding && (route != null || workout != null) ? _ride : null,
                      icon: const Icon(Icons.play_arrow),
                      label: Text(countdown == null ? tr('Schon losfahren') : tr('Losfahren')),
                    ),
                  if (riding || !ready)
                    Text(
                      riding
                          ? tr('Du fährst gerade. Beende die Fahrt, dann fährst du hier mit.')
                          : tr('Verbinde zuerst den Trainer.'),
                      key: const ValueKey('quads:squad-hinweis'),
                      style: AppText.footnote(context).copyWith(color: AppColors.muted(context)),
                      textAlign: TextAlign.center,
                    ),
                ],
              ],
            ),
          ),
          // Wie „Strecke löschen“: zerstörerische Aktion als rote Zeile am Ende.
          FormSection(
            children: [
              ListTile(
                key: const ValueKey('quads:squad-verlassen'),
                enabled: !squad.busy,
                leading: Icon(
                  current.isHost ? Icons.cancel_outlined : Icons.logout,
                  color: AppColors.of(context).alert,
                ),
                title: Text(switch ((current.isHost, current.isPlanned)) {
                  (true, true) => tr('Event absagen'),
                  (true, false) => tr('Squad beenden'),
                  (false, true) => tr('Event verlassen'),
                  (false, false) => tr('Squad verlassen'),
                }, style: TextStyle(color: AppColors.of(context).alert)),
                onTap: _leave,
              ),
              if (current.isPublic && !current.isHost)
                ListTile(
                  key: const ValueKey('quads:event-melden'),
                  leading: const Icon(Icons.flag_outlined),
                  title: Text(tr('Event melden')),
                  onTap: () => showReportSheet(context, kind: ReportKind.event, id: current.code),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Freunde zum Einladen wählen (nur, wer noch nicht dabei oder eingeladen ist).
class _InviteSheet extends ConsumerStatefulWidget {
  const _InviteSheet({required this.already});

  final Set<String> already;

  @override
  ConsumerState<_InviteSheet> createState() => _InviteSheetState();
}

class _InviteSheetState extends ConsumerState<_InviteSheet> {
  final _chosen = <String>{};

  @override
  void initState() {
    super.initState();
    unawaited(ref.read(socialServiceProvider).refresh());
  }

  @override
  Widget build(BuildContext context) {
    final social = ref.watch(socialServiceProvider);
    final friends = [
      for (final person in social.friends.friends)
        if (!widget.already.contains(person.username)) person,
    ];
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(LiquidSpacing.page),
            child: Text(tr('Freunde einladen'), style: AppText.title(context)),
          ),
          if (friends.isEmpty)
            Padding(
              padding: const EdgeInsets.all(LiquidSpacing.page),
              child: social.isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : Text(tr('Alle Freunde sind schon dabei oder eingeladen. Teile sonst den Code.')),
            )
          else
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final person in friends)
                    CheckboxListTile(
                      key: ValueKey('quads:einladen:${person.username}'),
                      value: _chosen.contains(person.username),
                      onChanged: (value) => setState(
                        () => value ?? false ? _chosen.add(person.username) : _chosen.remove(person.username),
                      ),
                      secondary: Avatar(person: person),
                      title: Text(person.displayName),
                      subtitle: Text('@${person.username}'),
                    ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(LiquidSpacing.page),
            child: FilledButton(
              key: const ValueKey('quads:einladen-senden'),
              onPressed: _chosen.isEmpty ? null : () => Navigator.of(context).pop(_chosen.toList()),
              child: Text(_chosen.length <= 1 ? tr('Einladen') : tr('{0} einladen', [_chosen.length])),
            ),
          ),
        ],
      ),
    );
  }
}
