import 'dart:async';
import 'dart:math' as math;

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/heart_rate/heart_rate_monitor.dart';
import '../../services/providers.dart';
import '../../services/store/subscription_service.dart';
import '../../services/trainer/indoor_route_store.dart';
import '../../services/trainer/trainer_devices.dart';
import '../../ui/components.dart';
import '../../ui/liquid.dart';
import '../../ui/state_views.dart';
import '../../ui/tokens.dart';
import '../../ui/wide_layout.dart';
import '../subscription/paywall_screen.dart';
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
import 'indoor_settings_screen.dart';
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
  ConsumerState<IndoorScreen> createState() => _IndoorGateState();
}

/// Ohne Abo steht hier, was AIronQuads kann. Einmal offen, bleibt die Seite offen: Eine Fahrt endet nie, weil das Abo
/// ausläuft.
class _IndoorGateState extends ConsumerState<IndoorScreen> {
  late bool _open = ref.read(indoorRideProvider.exists) && ref.read(indoorRideProvider).phase != RidePhase.ready;

  @override
  Widget build(BuildContext context) {
    if (ref.watch(appAccessProvider).hasIndoor) _open = true;
    if (_open) return _IndoorContent(openRoute: widget.openRoute, openPlan: widget.openPlan);
    return Scaffold(
      appBar: AppBar(title: Text(AppTerms.indoor)),
      body: ListView(
        children: [
          FormSection(
            footer: tr('Gefahrenes bleibt im Verlauf. Unterwegs aufzeichnen geht auch ohne Abo.'),
            children: [
              for (final (symbol, color, title, detail) in [
                (
                  'point.topleft.down.to.point.bottomright.curvepath',
                  AppPalette.teal,
                  tr('Echte Strecken nachfahren'),
                  tr('Dein Smart-Trainer stellt den Widerstand passend zur Steigung ein.'),
                ),
                (
                  'chart.bar.xaxis',
                  AppPalette.purple,
                  tr('Workouts nach Watt'),
                  tr('Aus der Bibliothek, selbst gebaut oder aus deinem Plan.'),
                ),
                ('bolt.heart', AppPalette.deepOrange, tr('Locker in Zone 2'), tr('Die Leistung folgt deinem Puls.')),
                (
                  'chart.line.uptrend.xyaxis',
                  AppPalette.cyan,
                  tr('FTP-Test'),
                  tr('Findet deine Schwellenleistung für alle Bereiche.'),
                ),
              ])
                ListTile(
                  leading: SportIcon(symbol: symbol, color: color),
                  title: Text(title),
                  subtitle: Text(detail),
                ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  spacing: 8,
                  children: [
                    FilledButton(
                      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                      onPressed: () => unawaited(PaywallScreen.show(context, PlusFeature.indoor)),
                      child: Text(tr('Abo ansehen')),
                    ),
                    Text(
                      tr('Im Abo enthalten, noch in der Beta.'),
                      style: AppText.footnote(context).copyWith(color: AppColors.muted(context)),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _IndoorContent extends ConsumerStatefulWidget {
  const _IndoorContent({this.openRoute, this.openPlan});

  final SavedIndoorRoute? openRoute;
  final IndoorPlanOption? openPlan;

  @override
  ConsumerState<_IndoorContent> createState() => _IndoorScreenState();
}

class _IndoorScreenState extends ConsumerState<_IndoorContent> {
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
        title: Text(tr('Fahrt beenden?')),
        content: Text(tr('Die Fahrt wird ausgewertet; danach kannst du die Seite verlassen.')),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(tr('Weiterfahren'))),
          TextButton(onPressed: () => Navigator.of(context).pop(true), child: Text(tr('Beenden'))),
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
            _ when !riding && ride.phase != RidePhase.finished => AppTerms.indoor,
            RideKind.free => tr('Freie Fahrt'),
            RideKind.workout => ride.workout?.title ?? tr('Einheit'),
            RideKind.rampTest => 'FTP-Test',
            RideKind.ftpTest20 => tr('FTP-Test 20 min'),
            RideKind.zone2 => tr('Zone 2'),
            RideKind.power => tr('Feste Watt'),
            RideKind.route => ride.route?.title ?? tr('Strecke'),
          }),
          actions: [
            // Während der Fahrt schnell stumm schalten: Ansagen → Töne → aus → Ansagen.
            if (riding)
              IconButton(
                key: const ValueKey('quads:ansagen-wechseln'),
                tooltip: switch (ride.cues) {
                  RideCueMode.voice => tr('Ansagen an – tippen für nur Töne'),
                  RideCueMode.tones => tr('Nur Töne – tippen für stumm'),
                  RideCueMode.off => tr('Stumm – tippen für Ansagen'),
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
              tooltip: tr('Geräte'),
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

String _deviceSummary(TrainerDevices devices, HeartRateMonitor heartRate) => [
  [trainerLinkText(devices.trainerState), if (devices.hasVirtualGears) tr('Schaltung im Trainer')].join(' · '),
  for (final controller in devices.controllers) '${controller.paired.name}: ${trainerLinkText(controller.state)}',
  if (heartRate.paired case final sensor?) '${sensor.name}: ${heartRateText(heartRate)}',
].join('\n');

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
          header: tr('Geräte'),
          footer: ready || devices.pairedTrainer == null
              ? null
              : tr(
                  'Fahren geht, sobald der Trainer verbunden ist. Ohne Controller schaltest du mit den Knöpfen am '
                  'Bildschirm.',
                ),
          children: [
            if (devices.pairedTrainer case final trainer?)
              ListTile(
                key: const ValueKey('quads:geraete'),
                leading: const Icon(Icons.pedal_bike),
                title: Text(trainer.name),
                subtitle: Text(_deviceSummary(devices, heartRate)),
                trailing: const DisclosureChevron(),
                onTap: openDevices,
              )
            else
              EmptyNotice(
                text: tr('Koppel deinen Smart-Trainer, um zu fahren.'),
                action: tr('Trainer koppeln'),
                icon: Icons.pedal_bike,
                onAction: openDevices,
              ),
          ],
        ),
        if (options.isNotEmpty)
          FormSection(
            header: tr('Aus deinem Plan'),
            children: [
              for (final (index, option) in options.indexed)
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
          header: tr('Fahren'),
          footer: ftp == null ? tr('Ohne FTP rechnet die App mit 200 W. Ein FTP-Test ermittelt deine.') : 'FTP $ftp W',
          children: [
            _StartRow(
              key: const ValueKey('quads:frei'),
              icon: Icons.route_outlined,
              title: tr('Freie Fahrt'),
              caption: tr('Schalten mit dem Click, Steigung selbst wählen'),
              enabled: ready,
              onTap: ride.start,
            ),
            _StartRow(
              key: const ValueKey('quads:strecken'),
              icon: Icons.map_outlined,
              title: tr('Strecke fahren'),
              caption: AppTerms.pick(tr('Eigene GPX-Strecken, Ironman und Challenge'), tr('Eigene GPX-Strecken')),
              enabled: true,
              onTap: () => _rideRoute(context, ref, _pickRoute(context)),
            ),
            _StartRow(
              key: const ValueKey('quads:zone2'),
              icon: Icons.favorite_outline,
              title: tr('Zone 2'),
              caption: ftp == null
                  ? tr('Locker Grundlage fahren – nach Zeit, Kilometern oder Strecke')
                  : tr('Grundlage {0}', [
                      zone2Caption(ftp: ftp, maxHeartRate: ref.watch(maxHeartRateProvider).value?.value),
                    ]),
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
              title: tr('Feste Watt'),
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
              title: tr('FTP-Test (Rampe)'),
              caption: tr(
                'Start bei {0} W, jede Minute {1} W mehr, bis es nicht '
                'mehr geht (etwa 15 min)',
                [RampTest.startWatts(ftp), RampTest.stepWattsFor(ftp)],
              ),
              enabled: ready && devices.canHoldPower,
              onTap: () => ride.start(kind: RideKind.rampTest),
            ),
            _StartRow(
              key: const ValueKey('quads:ftp20'),
              icon: Icons.timer_outlined,
              title: tr('FTP-Test (20 Minuten)'),
              caption: tr(
                'Einfahren, dann 20 Minuten so hart wie möglich, Watt mit dem Click anpassen – für Ausdauertypen '
                'meist genauer (etwa 45 min)',
              ),
              enabled: ready && devices.canHoldPower,
              onTap: () => ride.start(kind: RideKind.ftpTest20),
            ),
            const RideFtpTile(),
            ListTile(
              key: const ValueKey('quads:einstellungen'),
              leading: const Icon(Icons.tune),
              title: Text(tr('Einstellungen zur Fahrt')),
              trailing: const DisclosureChevron(),
              onTap: () =>
                  Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const IndoorSettingsScreen())),
            ),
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
            child: Text(tr('Trainer: {0}', [trainerLinkText(devices.trainerState)]), style: AppText.callout(context)),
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
                    ride.elapsed == 0
                        ? tr('Tritt an, dann läuft die Zeit.')
                        : tr('Pause – tritt an, dann geht es weiter.'),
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
          label: ride.targetWatts != null ? tr('Leistung · Ziel {0} W', [ride.targetWatts]) : tr('Leistung'),
        ),
        (value: rideClock(ride.elapsed), unit: null, label: tr('Zeit')),
        (value: devices.cadence?.round().toString() ?? '–', unit: tr('U/min'), label: tr('Trittfrequenz')),
        (value: heartRate?.toString() ?? '–', unit: 'bpm', label: tr('Puls')),
        (value: GermanFormat.decimal(ride.speedKmh), unit: 'km/h', label: tr('Tempo')),
        (value: GermanFormat.decimal(ride.riddenMeters / 1000), unit: 'km', label: tr('Strecke')),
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
              label: Text(paused ? tr('Weiter') : tr('Pause')),
            ),
          ),
          const SizedBox(width: LiquidSpacing.m),
          Expanded(
            child: FilledButton.icon(
              key: const ValueKey('quads:ende'),
              onPressed: ride.finish,
              icon: const Icon(Icons.stop),
              label: Text(tr('Beenden')),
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
