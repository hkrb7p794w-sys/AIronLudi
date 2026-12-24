import 'dart:async';
import 'dart:math' as math;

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
import '../../ui/wide_layout.dart';
import '../settings/heart_rate_sensor_screen.dart';
import 'indoor_bike_views.dart';
import 'indoor_fuel_views.dart';
import 'indoor_pacing_views.dart';
import 'indoor_power_band.dart';
import 'indoor_power_views.dart';
import 'indoor_providers.dart';
import 'indoor_resistance_cards.dart';
import 'indoor_ride_controller.dart';
import 'indoor_route_detail_screen.dart';
import 'indoor_route_views.dart';
import 'indoor_routes_screen.dart';
import 'indoor_start_views.dart';
import 'indoor_summary_view.dart';
import 'indoor_workout_views.dart';
import 'indoor_zone2_views.dart';
import 'lost_rides_views.dart';
import 'squad_event_views.dart';
import 'squad_lobby_screen.dart';
import 'squad_views.dart';
import 'trainer_devices_screen.dart';
import 'workout_library_screen.dart';

/// Training › AIronQuads: Fahren auf dem Smart-Trainer ohne Zwift-Abo (Entscheidung vom 13.12.2026). Freie Fahrt mit
/// virtuellen Gängen und Zwift Click, Einheiten aus dem Plan im ERG-Modus und der FTP-Rampentest.
class IndoorScreen extends ConsumerStatefulWidget {
  const IndoorScreen({super.key, this.openRoute, this.openPlan});

  /// Gleich die Vorschau dieser Strecke öffnen (Datei von außen, z. B. „Teilen › AIronLudi“).
  final SavedIndoorRoute? openRoute;

  /// Gleich die Vorschau dieser Einheit aus dem Plan öffnen (Wochenübersicht); der FTP-Test startet nur von Hand.
  final IndoorPlanOption? openPlan;

  @override
  ConsumerState<IndoorScreen> createState() => _IndoorScreenState();
}

class _IndoorScreenState extends ConsumerState<IndoorScreen> {
  late final TrainerDevices _devices = ref.read(trainerDevicesProvider);
  late final HeartRateMonitor _heartRate = ref.read(heartRateMonitorProvider);
  late final Future<void> Function(bool on) _screenAwake = ref.read(screenAwakeProvider);
  late final RideFtp _rideFtp = ref.read(rideFtpProvider.notifier);
  bool _awake = false;

  @override
  void initState() {
    super.initState();
    _devices
      ..riderKg = ref.read(indoorSetupProvider).riderKg
      ..acquire();
    _heartRate.acquire();
    _rideFtp;
    if (widget.openPlan case final option?) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_openPlan(option));
      });
    }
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

  /// Vorschau der Einheit; „Losfahren“ startet sie. Eine laufende oder noch nicht gesicherte Fahrt bleibt stehen.
  Future<void> _openPlan(IndoorPlanOption option) async {
    final ride = ref.read(indoorRideProvider);
    final planned = option.workout;
    if (planned == null || ride.phase != RidePhase.ready) return;
    final workout = await showTrainerWorkoutPreview(context, planned, note: option.caption);
    if (workout != null && mounted) ride.start(kind: RideKind.workout, workout: workout);
  }

  @override
  void dispose() {
    if (_awake) unawaited(_screenAwake(false));
    _rideFtp.clearLater();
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
    // Die andere FTP gilt nur für eine Fahrt.
    ref.listen(indoorRideProvider.select((ride) => ride.phase), (_, phase) {
      if (phase == RidePhase.finished) _rideFtp.clearLater();
    });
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
        body: WideContent(
          enabled: riding,
          child: LiquidSwitcher(
            child: switch (ride.phase) {
              RidePhase.ready => const _StartView(key: ValueKey('start')),
              RidePhase.riding || RidePhase.paused => const _RideView(key: ValueKey('ride')),
              RidePhase.finished => const IndoorSummaryView(key: ValueKey('summary')),
            },
          ),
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
      origin: choice.origin,
      afterWorkout: false,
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
        origin: choice.origin,
        afterWorkout: choice.afterWorkout,
      );
}

/// Geräte prüfen und die Fahrt wählen.
class _StartView extends ConsumerWidget {
  const _StartView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Solange die Startseite offen ist, behalten: sonst lädt der Vorschlag bei jedem Scrollen neu.
    ref.listen(workoutDayProvider, (_, _) {});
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
        ResumeRoutesSection(
          onResume: (saved, progress) => _rideRoute(
            context,
            ref,
            Navigator.of(context).push<RouteRide>(
              MaterialPageRoute(
                builder: (_) => IndoorRouteDetailScreen(saved: saved, resume: progress),
              ),
            ),
          ),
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
              caption: AppTerms.pick('Eigene GPX-Strecken, Ironman und Challenge', 'Eigene GPX-Strecken'),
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
            const RideFtpTile(),
            BikeTypeTile(ride: ride),
            const BikeFeelTile(),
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
        const WorkoutSuggestionSection(),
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
        const LostRidesSection(),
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
class _RideView extends ConsumerStatefulWidget {
  const _RideView({super.key});

  @override
  ConsumerState<_RideView> createState() => _RideViewState();
}

class _RideViewState extends ConsumerState<_RideView> {
  /// Die 3D-Karte zieht beim Drehen um, statt neu zu laden.
  final _map = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final ride = ref.watch(indoorRideProvider);
    final devices = ref.watch(trainerDevicesProvider);
    final heartRate = ref.watch(heartRateMonitorProvider).beatsPerMinute ?? devices.heartRate;
    final position = ride.position;
    final paused = ride.phase == RidePhase.paused;
    final notices = [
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
    ];
    // Auf einer Strecke steht die Karte oben wie in einer Navigations-App.
    Widget map(IndoorRoute route, {double height = 300}) => IndoorRouteRideCard(
      key: _map,
      ride: ride,
      route: route,
      friends: squadFriends(ref.watch(squadProvider)),
      mapHeight: height,
    );
    final plan = [
      SquadBoard(ride: ride),
      if (ride.pacing case final pacing?) PacingRideCard(ride: ride, pacing: pacing),
      if (position != null)
        WorkoutOverlayCard(ride: ride, position: position, power: devices.power, heartRate: heartRate),
      if (ride.fuel case final fuel? when ride.fuelDue == null) FuelReminderCard(ride: ride, plan: fuel),
    ];
    final metrics = RideMetricGrid(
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
        (value: GermanFormat.decimal(ride.riddenMeters / 1000), unit: 'km', label: 'Strecke'),
      ],
    );
    final controls = [
      const SizedBox(height: LiquidSpacing.m),
      if (ride.isErg) ErgCard(ride: ride) else GearCard(ride: ride, devices: devices),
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
      const SizedBox(height: LiquidSpacing.l),
    ];
    final band = [PowerBandCard(ride: ride), const SizedBox(height: LiquidSpacing.m)];
    const padding = EdgeInsets.fromLTRB(LiquidSpacing.page, LiquidSpacing.s, LiquidSpacing.page, 32);
    return LayoutBuilder(
      builder: (context, constraints) {
        final route = ride.route;
        if (!WideContent.fits(constraints)) {
          return ListView(
            padding: padding,
            children: [
              ...notices,
              if (route != null) map(route),
              ...plan,
              metrics,
              ...controls,
              ...band,
              ErgSwitch(ride: ride),
            ],
          );
        }
        // Querformat auf dem Tablet: links Karte bzw. Workout, rechts Werte und Bedienung.
        return Row(
          key: const ValueKey('quads:querformat'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ListView(
                primary: false,
                padding: padding.copyWith(right: LiquidSpacing.s),
                children: [
                  ...notices,
                  if (route != null) map(route, height: math.max(300, constraints.maxHeight - 340)) else ...plan,
                  ...band,
                ],
              ),
            ),
            SizedBox(
              width: 420,
              child: ListView(
                primary: false,
                padding: padding.copyWith(left: LiquidSpacing.s),
                children: [
                  metrics,
                  ...controls,
                  if (route != null) ...plan,
                  ErgSwitch(ride: ride),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}
