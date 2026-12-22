import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/heart_rate/heart_rate_monitor.dart';
import '../../services/providers.dart';
import '../../services/trainer/indoor_route_store.dart';
import '../../services/trainer/trainer_devices.dart';
import '../../ui/components.dart';
import '../../ui/liquid.dart';
import '../../ui/state_views.dart';
import '../../ui/tokens.dart';
import '../settings/heart_rate_sensor_screen.dart';
import 'indoor_bike_views.dart';
import 'indoor_fuel_views.dart';
import 'indoor_pacing_views.dart';
import 'indoor_power_views.dart';
import 'indoor_providers.dart';
import 'indoor_ride_controller.dart';
import 'indoor_route_detail_screen.dart';
import 'indoor_route_views.dart';
import 'indoor_routes_screen.dart';
import 'indoor_summary_view.dart';
import 'indoor_workout_views.dart';
import 'indoor_zone2_views.dart';
import 'squad_event_views.dart';
import 'squad_lobby_screen.dart';
import 'squad_views.dart';
import 'trainer_devices_screen.dart';

/// Training › AIronQuads: Fahren auf dem Smart-Trainer ohne Zwift-Abo (Entscheidung vom 13.12.2026). Freie Fahrt mit
/// virtuellen Gängen und Zwift Click, Einheiten aus dem Plan im ERG-Modus und der FTP-Rampentest.
class IndoorScreen extends ConsumerStatefulWidget {
  const IndoorScreen({super.key, this.openRoute});

  /// Gleich die Vorschau dieser Strecke öffnen (Datei von außen, z. B. „Teilen › AIronLudi“).
  final SavedIndoorRoute? openRoute;

  @override
  ConsumerState<IndoorScreen> createState() => _IndoorScreenState();
}

class _IndoorScreenState extends ConsumerState<IndoorScreen> {
  late final TrainerDevices _devices = ref.read(trainerDevicesProvider);
  late final HeartRateMonitor _heartRate = ref.read(heartRateMonitorProvider);
  late final Future<void> Function(bool on) _screenAwake = ref.read(screenAwakeProvider);
  bool _awake = false;

  @override
  void initState() {
    super.initState();
    _devices
      ..riderKg = ref.read(indoorSetupProvider).riderKg
      ..acquire();
    _heartRate.acquire();
    if (widget.openRoute case final saved?) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        unawaited(
          _rideRoute(
            context,
            ref,
            Navigator.of(context)
                .push<RouteRide>(MaterialPageRoute(builder: (_) => IndoorRouteDetailScreen(saved: saved))),
          ),
        );
      });
    }
  }

  @override
  void dispose() {
    if (_awake) unawaited(_screenAwake(false));
    _devices.release();
    _heartRate.release();
    super.dispose();
  }

  /// Bildschirm bleibt während der Fahrt an.
  void _keepAwake(bool on) {
    if (on == _awake) return;
    _awake = on;
    unawaited(_screenAwake(on));
  }

  Future<bool> _confirmLeave() async {
    final ride = ref.read(indoorRideProvider);
    if (ride.phase != RidePhase.riding && ride.phase != RidePhase.paused) return true;
    final leave = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Fahrt beenden?'),
        content: const Text('Die Fahrt wird ausgewertet; danach kannst du die Seite verlassen.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Weiterfahren')),
          TextButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Beenden')),
        ],
      ),
    );
    if (leave ?? false) ride.finish();
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final ride = ref.watch(indoorRideProvider);
    final riding = ride.phase == RidePhase.riding || ride.phase == RidePhase.paused;
    _keepAwake(riding);
    return PopScope(
      canPop: !riding,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_confirmLeave());
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(switch (ride.kind) {
            _ when !riding && ride.phase != RidePhase.finished => 'AIronQuads',
            RideKind.free => 'Freie Fahrt',
            RideKind.workout => ride.workout?.title ?? 'Einheit',
            RideKind.rampTest => 'FTP-Test',
            RideKind.ftpTest20 => 'FTP-Test 20 min',
            RideKind.zone2 => 'Zone 2',
            RideKind.power => 'Feste Watt',
            RideKind.route => ride.route?.title ?? 'Strecke',
          }),
          actions: [
            // Während der Fahrt schnell stumm schalten: Ansagen → Töne → aus → Ansagen.
            if (riding)
              IconButton(
                key: const ValueKey('quads:ansagen-wechseln'),
                tooltip: switch (ride.cues) {
                  RideCueMode.voice => 'Ansagen an – tippen für nur Töne',
                  RideCueMode.tones => 'Nur Töne – tippen für stumm',
                  RideCueMode.off => 'Stumm – tippen für Ansagen',
                },
                icon: Icon(switch (ride.cues) {
                  RideCueMode.voice => Icons.record_voice_over_outlined,
                  RideCueMode.tones => Icons.notifications_active_outlined,
                  RideCueMode.off => Icons.volume_off_outlined,
                }),
                onPressed: () => ride.setCues(switch (ride.cues) {
                  RideCueMode.voice => RideCueMode.tones,
                  RideCueMode.tones => RideCueMode.off,
                  RideCueMode.off => RideCueMode.voice,
                }),
              ),
            IconButton(
              tooltip: 'Geräte',
              icon: const Icon(Icons.settings_bluetooth),
              onPressed: () =>
                  Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const TrainerDevicesScreen())),
            ),
          ],
        ),
        body: LiquidSwitcher(
          child: switch (ride.phase) {
            RidePhase.ready => const _StartView(key: ValueKey('start')),
            RidePhase.riding || RidePhase.paused => const _RideView(key: ValueKey('ride')),
            RidePhase.finished => const IndoorSummaryView(key: ValueKey('summary')),
          },
        ),
      ),
    );
  }
}

/// Strecke in der Liste wählen.
Future<RouteRide?> _pickRoute(BuildContext context) =>
    Navigator.of(context).push<RouteRide>(MaterialPageRoute(builder: (_) => const IndoorRoutesScreen()));

/// Gewählte Strecke aus der Vorschau: mit Freunden in den Wartebereich des Squads, sonst losfahren. Mit [zone2] wird die
/// Strecke locker in Zone 2 bzw. mit festen Watt im ERG gefahren (Rennplan, Ghost und ein anderes Workout entfallen
/// dann); [ergStep] sind die Watt je Schaltvorgang.
Future<void> _rideRoute(
  BuildContext context,
  WidgetRef ref,
  Future<RouteRide?> chosen, {
  TrainerWorkout? zone2,
  int? ergStep,
}) async {
  var choice = await chosen;
  if (choice == null || !context.mounted) return;
  if (zone2 != null) {
    choice = (
      route: choice.route,
      wind: choice.wind,
      limit: choice.limit,
      onward: choice.onward,
      workout: zone2,
      erg: true,
      pacing: null,
      pacingErg: false,
      fuel: choice.fuel,
      ghost: false,
      squad: choice.squad,
      event: choice.event,
    );
  }
  if (choice.squad) {
    await openSquadLobby(context, ref, create: choice);
    return;
  }
  ref
      .read(indoorRideProvider)
      .start(
        kind: RideKind.route,
        route: choice.route,
        wind: choice.wind,
        limit: choice.limit,
        onward: choice.onward,
        workout: choice.workout,
        routeErg: choice.erg,
        pacing: choice.pacing,
        pacingErg: choice.pacingErg,
        fuel: choice.fuel,
        ghost: choice.ghost,
        ergStep: ergStep,
      );
}

/// Geräte prüfen und die Fahrt wählen.
class _StartView extends ConsumerWidget {
  const _StartView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final devices = ref.watch(trainerDevicesProvider);
    final heartRate = ref.watch(heartRateMonitorProvider);
    final ride = ref.read(indoorRideProvider);
    final ftp = ref.watch(indoorFtpProvider);
    final options = ref.watch(indoorPlanOptionsProvider);
    final ready = devices.trainerState == TrainerLinkState.connected;
    final problem = devices.problem;
    void openDevices() =>
        Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const TrainerDevicesScreen()));
    return ListView(
      padding: const EdgeInsets.only(bottom: 32),
      children: [
        if (problem != null)
          FormSection(
            children: [
              ErrorNotice(
                title: problem.title,
                message: problem.advice,
                onRetry: devices.connectPaired,
                busy: devices.trainerState == TrainerLinkState.connecting,
              ),
            ],
          ),
        FormSection(
          header: 'Geräte',
          footer: ready
              ? null
              : 'Fahren geht, sobald der Trainer verbunden ist. Ohne Controller schaltest du mit den Knöpfen am '
                    'Bildschirm.',
          children: [
            if (devices.pairedTrainer == null)
              EmptyNotice(
                text: 'Koppel deinen Smart-Trainer, um zu fahren.',
                action: 'Trainer koppeln',
                icon: Icons.pedal_bike,
                onAction: openDevices,
              )
            else
              _DeviceRow(
                icon: Icons.pedal_bike,
                name: devices.pairedTrainer!.name,
                status: [
                  trainerLinkText(devices.trainerState),
                  if (devices.hasVirtualGears) 'Schaltung im Trainer',
                ].join(' · '),
                onTap: openDevices,
              ),
            if (devices.controllers.isEmpty)
              _DeviceRow(
                icon: Icons.gamepad_outlined,
                name: 'Zwift Click',
                status: 'Nicht gekoppelt',
                onTap: openDevices,
              )
            else
              for (final controller in devices.controllers)
                _DeviceRow(
                  icon: Icons.gamepad_outlined,
                  name: controller.paired.name,
                  status: trainerLinkText(controller.state),
                  onTap: openDevices,
                ),
            _DeviceRow(
              icon: Icons.monitor_heart_outlined,
              name: heartRate.paired?.name ?? 'Pulssender',
              status: switch (heartRate.beatsPerMinute) {
                final bpm? => '$bpm bpm',
                null => heartRate.paired == null ? 'Nicht gekoppelt' : 'Wartet auf Puls',
              },
              onTap: () =>
                  Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const HeartRateSensorScreen())),
            ),
          ],
        ),
        FormSection(
          header: 'Fahren',
          children: [
            _StartRow(
              key: const ValueKey('quads:frei'),
              icon: Icons.route_outlined,
              title: 'Freie Fahrt',
              caption: 'Schalten mit dem Click, Steigung selbst wählen',
              enabled: ready,
              onTap: ride.start,
            ),
            _StartRow(
              key: const ValueKey('quads:strecken'),
              icon: Icons.map_outlined,
              title: 'Strecke fahren',
              caption: 'Eigene GPX-Strecken, Ironman und Challenge',
              enabled: true,
              onTap: () => _rideRoute(context, ref, _pickRoute(context)),
            ),
            _StartRow(
              key: const ValueKey('quads:zone2'),
              icon: Icons.favorite_outline,
              title: 'Zone 2',
              caption: ftp == null
                  ? 'Locker Grundlage fahren – nach Zeit, Kilometern oder Strecke'
                  : 'Grundlage ${zone2Caption(ftp: ftp, maxHeartRate: ref.watch(maxHeartRateProvider).value?.value)}',
              enabled: ready && devices.canHoldPower,
              onTap: () => startZone2(
                context,
                ref,
                onRoute: (workout) => _rideRoute(context, ref, _pickRoute(context), zone2: workout),
              ),
            ),
            _StartRow(
              key: const ValueKey('quads:watt'),
              icon: Icons.bolt_outlined,
              title: 'Feste Watt',
              caption: powerHoldCaption(ref),
              enabled: ready && devices.canHoldPower,
              onTap: () => startPowerHold(
                context,
                ref,
                onRoute: (workout, step) =>
                    _rideRoute(context, ref, _pickRoute(context), zone2: workout, ergStep: step),
              ),
            ),
            _StartRow(
              key: const ValueKey('quads:ftp'),
              icon: Icons.trending_up,
              title: 'FTP-Test (Rampe)',
              caption:
                  'Start bei ${RampTest.startWatts(ftp)} W, jede Minute ${RampTest.stepWatts} W mehr, bis es nicht '
                  'mehr geht',
              enabled: ready && devices.canHoldPower,
              onTap: () => ride.start(kind: RideKind.rampTest),
            ),
            _StartRow(
              key: const ValueKey('quads:ftp20'),
              icon: Icons.timer_outlined,
              title: 'FTP-Test (20 Minuten)',
              caption:
                  'Einfahren, dann 20 Minuten so hart wie möglich, Watt mit dem Click anpassen – für Ausdauertypen '
                  'meist genauer (etwa 45 min)',
              enabled: ready && devices.canHoldPower,
              onTap: () => ride.start(kind: RideKind.ftpTest20),
            ),
            SwitchListTile.adaptive(
              key: const ValueKey('quads:autopause'),
              value: ride.autoPause,
              onChanged: ride.setAutoPause,
              secondary: const Icon(Icons.pause_circle_outline),
              title: const Text('Automatische Pause'),
              subtitle: const Text('Die Zeit läuft ab dem ersten Tritt und hält an, wenn du stehst.'),
            ),
            ListTile(
              leading: const Icon(Icons.record_voice_over_outlined),
              title: const Text('Ansagen und Töne'),
              subtitle: Padding(
                padding: const EdgeInsets.only(top: LiquidSpacing.s),
                child: SegmentedButton<RideCueMode>(
                  key: const ValueKey('quads:ansagen'),
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: RideCueMode.off, label: Text('Aus')),
                    ButtonSegment(value: RideCueMode.tones, label: Text('Töne')),
                    ButtonSegment(value: RideCueMode.voice, label: Text('Ansagen')),
                  ],
                  selected: {ride.cues},
                  onSelectionChanged: (value) => ride.setCues(value.single),
                ),
              ),
            ),
            BikeTypeTile(ride: ride),
          ],
        ),
        FormSection(
          header: 'Aus deinem Plan',
          footer: ftp == null ? 'Ohne FTP rechnet die App mit 200 W. Der FTP-Test oben ermittelt deine.' : 'FTP $ftp W',
          children: [
            if (options.isEmpty)
              EmptyNotice(
                text: 'Diese Woche ist keine Rad-Einheit geplant.',
                action: 'Freie Fahrt starten',
                icon: Icons.route_outlined,
                onAction: ready ? ride.start : openDevices,
              ),
            for (final (index, option) in options.indexed) ...[
              _StartRow(
                key: ValueKey('quads:plan:$index'),
                icon: option.rampTest ? Icons.trending_up : Icons.fitness_center,
                title: option.title,
                caption: option.caption,
                enabled: ready && devices.canHoldPower,
                onTap: () => option.rampTest
                    ? ride.start(kind: RideKind.rampTest)
                    : ride.start(kind: RideKind.workout, workout: option.workout),
              ),
            ],
          ],
        ),
        const IndoorSquadSection(),
        IndoorEventSection(
          onPlanRoute: () => _rideRoute(
            context,
            ref,
            Navigator.of(context).push<RouteRide>(MaterialPageRoute(builder: (_) => const IndoorRoutesScreen())),
          ),
        ),
        CustomWorkoutsSection(
          enabled: ready && devices.canHoldPower,
          onStart: (workout) =>
              ride.start(kind: RideKind.workout, workout: ref.read(customTrainerWorkoutProvider)(workout)),
        ),
      ],
    );
  }
}

class _DeviceRow extends StatelessWidget {
  const _DeviceRow({required this.icon, required this.name, required this.status, required this.onTap});

  final IconData icon;
  final String name;
  final String status;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: Icon(icon),
    title: Text(name),
    subtitle: Text(status),
    trailing: const DisclosureChevron(),
    onTap: onTap,
  );
}

class _StartRow extends StatelessWidget {
  const _StartRow({
    super.key,
    required this.icon,
    required this.title,
    required this.caption,
    required this.enabled,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String caption;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    enabled: enabled,
    leading: Icon(icon),
    title: Text(title),
    subtitle: Text(caption),
    trailing: const Icon(Icons.play_arrow),
    onTap: onTap,
  );
}

/// Live-Ansicht während der Fahrt.
class _RideView extends ConsumerWidget {
  const _RideView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ride = ref.watch(indoorRideProvider);
    final devices = ref.watch(trainerDevicesProvider);
    final heartRate = ref.watch(heartRateMonitorProvider).beatsPerMinute ?? devices.heartRate;
    final position = ride.position;
    final paused = ride.phase == RidePhase.paused;
    return ListView(
      padding: const EdgeInsets.fromLTRB(LiquidSpacing.page, LiquidSpacing.s, LiquidSpacing.page, 32),
      children: [
        if (devices.trainerState != TrainerLinkState.connected)
          Padding(
            padding: const EdgeInsets.only(bottom: LiquidSpacing.m),
            child: LiquidCard(
              tint: AppColors.of(context).caution,
              child: Text('Trainer: ${trainerLinkText(devices.trainerState)}', style: AppText.callout(context)),
            ),
          ),
        if (ride.autoPaused)
          Padding(
            padding: const EdgeInsets.only(bottom: LiquidSpacing.m),
            child: LiquidCard(
              key: const ValueKey('quads:autopausiert'),
              child: Row(
                spacing: LiquidSpacing.s,
                children: [
                  Icon(Icons.pause_circle_outline, color: AppColors.muted(context)),
                  Expanded(
                    child: Text(
                      ride.elapsed == 0 ? 'Tritt an, dann läuft die Zeit.' : 'Pause – tritt an, dann geht es weiter.',
                      style: AppText.callout(context),
                    ),
                  ),
                ],
              ),
            ),
          ),
        // Fällige Verpflegung ganz oben, damit sie nicht unter der Karte verschwindet.
        if (ride.fuel case final fuel? when ride.fuelDue != null) FuelReminderCard(ride: ride, plan: fuel),
        // Auf einer Strecke steht die Karte oben wie in einer Navigations-App.
        if (ride.route case final route?)
          IndoorRouteRideCard(ride: ride, route: route, friends: squadFriends(ref.watch(squadProvider))),
        SquadBoard(ride: ride),
        if (ride.pacing case final pacing?) PacingRideCard(ride: ride, pacing: pacing),
        if (position != null)
          WorkoutOverlayCard(ride: ride, position: position, power: devices.power, heartRate: heartRate),
        if (ride.fuel case final fuel? when ride.fuelDue == null) FuelReminderCard(ride: ride, plan: fuel),
        RideMetricGrid(
          metrics: [
            (
              value: devices.power?.toString() ?? '–',
              unit: 'W',
              label: ride.targetWatts != null ? 'Leistung · Ziel ${ride.targetWatts} W' : 'Leistung',
            ),
            (value: rideClock(ride.elapsed), unit: null, label: 'Zeit'),
            (value: devices.cadence?.round().toString() ?? '–', unit: 'U/min', label: 'Trittfrequenz'),
            (value: heartRate?.toString() ?? '–', unit: 'bpm', label: 'Puls'),
            (value: GermanFormat.decimal(ride.speedKmh), unit: 'km/h', label: 'Tempo'),
            (value: GermanFormat.decimal(ride.distanceMeters / 1000), unit: 'km', label: 'Strecke'),
          ],
        ),
        const SizedBox(height: LiquidSpacing.m),
        if (ride.isErg) _ErgCard(ride: ride) else _GearCard(ride: ride, devices: devices),
        const SizedBox(height: LiquidSpacing.l),
        Row(
          children: [
            Expanded(
              child: FilledButton.tonalIcon(
                key: const ValueKey('quads:pause'),
                style: tonalButtonStyle(context),
                onPressed: paused ? ride.resume : ride.pause,
                icon: Icon(paused ? Icons.play_arrow : Icons.pause),
                label: Text(paused ? 'Weiter' : 'Pause'),
              ),
            ),
            const SizedBox(width: LiquidSpacing.m),
            Expanded(
              child: FilledButton.icon(
                key: const ValueKey('quads:ende'),
                onPressed: ride.finish,
                icon: const Icon(Icons.stop),
                label: const Text('Beenden'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// ERG: Ziel verschieben (auch mit dem Click).
class _ErgCard extends StatelessWidget {
  const _ErgCard({required this.ride});

  final IndoorRideController ride;

  @override
  Widget build(BuildContext context) {
    final offset = ride.ergOffset;
    return LiquidCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Ziel ${ride.targetWatts ?? '–'} W', style: AppText.headline(context)),
          Text(switch (ride.kind) {
            RideKind.power => [
              if (PowerHold.percentOfFtp(ride.targetWatts ?? 0, ride.ftp) case final percent?) '$percent % FTP',
              'Hoch- und Runterschalten ändert die Watt um ${ride.ergStepWatts} W.',
            ].join(' · '),
            _ when offset == 0 => 'Der Trainer hält die Leistung.',
            _ => 'Angepasst um ${offset > 0 ? '+' : ''}$offset W.',
          }, style: AppText.footnote(context).copyWith(color: AppColors.muted(context))),
          const SizedBox(height: LiquidSpacing.m),
          _StepButtons(
            downLabel: '−${ride.ergStepWatts} W',
            upLabel: '+${ride.ergStepWatts} W',
            onDown: () => ride.shift(-1),
            onUp: () => ride.shift(1),
            center: null,
          ),
        ],
      ),
    );
  }
}

/// Freie Fahrt: Gang und Steigung.
class _GearCard extends StatelessWidget {
  const _GearCard({required this.ride, required this.devices});

  final IndoorRideController ride;
  final TrainerDevices devices;

  Future<void> _chooseShifting(BuildContext context) async {
    // Im Record, damit „Automatisch“ (null) vom Schließen ohne Wahl zu unterscheiden ist.
    final chosen = await showDialog<({ShiftingMode? mode})>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Schaltung'),
        children: [
          for (final mode in [null, ...ShiftingMode.values])
            SimpleDialogOption(
              key: ValueKey('quads:schaltung:${mode?.name ?? 'auto'}'),
              onPressed: () => Navigator.of(context).pop((mode: mode)),
              child: ListTile(
                title: Text(mode?.label ?? 'Automatisch'),
                subtitle: Text(switch (mode) {
                  null => 'Im Trainer, wenn er die Zwift-Schaltung hat und die Steigung schafft, sonst berechnet.',
                  ShiftingMode.trainer => 'Der Trainer schaltet selbst (Zwift-Schaltung, z. B. D100 mit Zwift Cog).',
                  ShiftingMode.simulated => 'Die App rechnet aus Gang und Trittfrequenz die Watt.',
                  ShiftingMode.grade => 'Jeder Gang macht die Steigung um 0,5 % steiler oder flacher.',
                }),
                trailing: ride.chosenShifting == mode ? const Icon(Icons.check) : null,
              ),
            ),
        ],
      ),
    );
    if (chosen != null) ride.setShifting(chosen.mode);
  }

  Future<void> _chooseHardness(BuildContext context) async {
    final chosen = await showDialog<int>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Schwerste Gänge'),
        children: [
          for (final percent in GearHardness.choices)
            SimpleDialogOption(
              key: ValueKey('quads:gaenge:$percent'),
              onPressed: () => Navigator.of(context).pop(percent),
              child: ListTile(
                title: Text(GearHardness.label(percent)),
                subtitle: Text(
                  'Gang 24: Übersetzung ${GermanFormat.decimal(VirtualGears.ratio(VirtualGears.count, hardness: percent))}',
                ),
                trailing: ride.gearHardness == percent ? const Icon(Icons.check) : null,
              ),
            ),
        ],
      ),
    );
    if (chosen != null) ride.setGearHardness(chosen);
  }

  @override
  Widget build(BuildContext context) {
    final ratio = VirtualGears.ratio(ride.gear, hardness: ride.gearHardness);
    return LiquidCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _StepButtons(
            downLabel: 'Leichter',
            upLabel: 'Schwerer',
            onDown: () => ride.shift(-1),
            onUp: () => ride.shift(1),
            center: Semantics(
              container: true,
              label: 'Gang ${ride.gear} von ${VirtualGears.count}',
              excludeSemantics: true,
              child: Column(
                children: [
                  Text('${ride.gear}', style: LiquidText.kpi(context, size: 44)),
                  Text('Gang · ${GermanFormat.decimal(ratio)}', style: LiquidText.label(context)),
                ],
              ),
            ),
          ),
          if (ride.route == null) ...[
            const SizedBox(height: LiquidSpacing.m),
            Text(
              'Steigung ${ride.gradePercent > 0 ? '+' : ''}${GermanFormat.decimal(ride.gradePercent)} %',
              style: AppText.headline(context),
            ),
            Slider(
              key: const ValueKey('quads:steigung'),
              min: -5,
              max: 15,
              divisions: 40,
              value: ride.gradePercent,
              label: '${GermanFormat.decimal(ride.gradePercent)} %',
              semanticFormatterCallback: (value) => 'Steigung ${GermanFormat.decimal(value)} Prozent',
              onChanged: ride.setGrade,
            ),
          ],
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Schaltung'),
            subtitle: Text(switch (ride.chosenShifting) {
              _ when ride.shiftingUnavailable => 'Im Trainer – die Schaltung antwortet nicht, die App rechnet',
              final chosen? => chosen.label,
              null => '${ride.shifting.label} (automatisch)',
            }),
            trailing: const DisclosureChevron(),
            onTap: () => _chooseShifting(context),
          ),
          ListTile(
            key: const ValueKey('quads:gaenge'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Schwerste Gänge'),
            subtitle: Text(
              ride.gearHardness == GearHardness.standard
                  ? 'Wie Zwift – zu leicht? Hier schwerer machen'
                  : '${GearHardness.label(ride.gearHardness)} – die oberen Gänge sind schwerer',
            ),
            trailing: const DisclosureChevron(),
            onTap: () => _chooseHardness(context),
          ),
        ],
      ),
    );
  }
}

class _StepButtons extends StatelessWidget {
  const _StepButtons({
    required this.downLabel,
    required this.upLabel,
    required this.onDown,
    required this.onUp,
    required this.center,
  });

  final String downLabel;
  final String upLabel;
  final VoidCallback onDown;
  final VoidCallback onUp;
  final Widget? center;

  @override
  Widget build(BuildContext context) {
    // Wenig Innenabstand und eine Zeile: „Leichter“/„Schwerer“ sollen nie mitten im Wort umbrechen; bei großer Schrift
    // wird der Text eher etwas kleiner.
    final size = FilledButton.styleFrom(
      minimumSize: const Size(64, 56),
      padding: const EdgeInsets.symmetric(horizontal: LiquidSpacing.s),
    );
    return Row(
      children: [
        Expanded(
          child: FilledButton.tonalIcon(
            key: const ValueKey('quads:runter'),
            style: tonalButtonStyle(context, size),
            onPressed: onDown,
            icon: const Icon(Icons.remove),
            label: FittedBox(fit: BoxFit.scaleDown, child: Text(downLabel, maxLines: 1)),
          ),
        ),
        if (center case final center?)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: LiquidSpacing.m),
            child: center,
          )
        else
          const SizedBox(width: LiquidSpacing.m),
        Expanded(
          child: FilledButton.tonalIcon(
            key: const ValueKey('quads:hoch'),
            style: tonalButtonStyle(context, size),
            onPressed: onUp,
            icon: const Icon(Icons.add),
            label: FittedBox(fit: BoxFit.scaleDown, child: Text(upLabel, maxLines: 1)),
          ),
        ),
      ],
    );
  }
}
