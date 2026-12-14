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
import 'indoor_fuel_views.dart';
import 'indoor_providers.dart';
import 'indoor_record_views.dart';
import 'indoor_ride_controller.dart';
import 'indoor_route_detail_screen.dart';
import 'indoor_route_views.dart';
import 'indoor_routes_screen.dart';
import 'indoor_workout_views.dart';
import 'ride_recording_card.dart';
import 'squad_lobby_screen.dart';
import 'squad_views.dart';
import 'trainer_devices_screen.dart';

/// Zeit als „12:34“ bzw. „1:02:03“.
String _clock(int seconds) => seconds >= 3600 ? TimeText.hms(seconds) : GermanFormat.minutesSeconds(seconds);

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
            RideKind.route => ride.route?.title ?? 'Strecke',
          }),
          actions: [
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
            RidePhase.finished => const _SummaryView(key: ValueKey('summary')),
          },
        ),
      ),
    );
  }
}

/// Gewählte Strecke aus der Vorschau: mit Freunden in den Wartebereich des Squads, sonst losfahren.
Future<void> _rideRoute(BuildContext context, WidgetRef ref, Future<RouteRide?> chosen) async {
  final choice = await chosen;
  if (choice == null || !context.mounted) return;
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
        workout: choice.workout,
        routeErg: choice.erg,
        fuel: choice.fuel,
        ghost: choice.ghost,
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
              onTap: () => _rideRoute(
                context,
                ref,
                Navigator.of(context).push<RouteRide>(MaterialPageRoute(builder: (_) => const IndoorRoutesScreen())),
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
        // Fällige Verpflegung ganz oben, damit sie nicht unter der Karte verschwindet.
        if (ride.fuel case final fuel? when ride.fuelDue != null) FuelReminderCard(ride: ride, plan: fuel),
        // Auf einer Strecke steht die Karte oben wie in einer Navigations-App.
        if (ride.route case final route?)
          IndoorRouteRideCard(ride: ride, route: route, friends: squadFriends(ref.watch(squadProvider))),
        SquadBoard(ride: ride),
        if (position != null)
          WorkoutOverlayCard(ride: ride, position: position, power: devices.power, heartRate: heartRate),
        if (ride.fuel case final fuel? when ride.fuelDue == null) FuelReminderCard(ride: ride, plan: fuel),
        _MetricGrid(
          metrics: [
            (
              value: devices.power?.toString() ?? '–',
              unit: 'W',
              label: ride.targetWatts != null ? 'Leistung · Ziel ${ride.targetWatts} W' : 'Leistung',
            ),
            (value: _clock(ride.elapsed), unit: null, label: 'Zeit'),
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

typedef _Metric = ({String value, String? unit, String label});

/// Kennzahlen in zwei Spalten (bleibt bei großer Schrift lesbar).
class _MetricGrid extends StatelessWidget {
  const _MetricGrid({required this.metrics});

  final List<_Metric> metrics;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var index = 0; index < metrics.length; index += 2) {
      rows.add(
        Padding(
          padding: EdgeInsets.only(top: index == 0 ? 0 : LiquidSpacing.s),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (offset, metric) in metrics.skip(index).take(2).indexed) ...[
                  if (offset > 0) const SizedBox(width: LiquidSpacing.s),
                  Expanded(
                    child: LiquidCard(
                      padding: const EdgeInsets.all(LiquidSpacing.m),
                      child: Semantics(
                        container: true,
                        label: '${metric.label}: ${metric.value} ${metric.unit ?? ''}'.trim(),
                        excludeSemantics: true,
                        child: LiquidMetric(value: metric.value, unit: metric.unit, label: metric.label),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    }
    return Column(children: rows);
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
          Text(
            offset == 0 ? 'Der Trainer hält die Leistung.' : 'Angepasst um ${offset > 0 ? '+' : ''}$offset W.',
            style: AppText.footnote(context).copyWith(color: AppColors.muted(context)),
          ),
          const SizedBox(height: LiquidSpacing.m),
          _StepButtons(
            downLabel: '−${IndoorRideController.ergStep} W',
            upLabel: '+${IndoorRideController.ergStep} W',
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
    final chosen = await showDialog<ShiftingMode?>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Schaltung'),
        children: [
          for (final mode in ShiftingMode.values)
            SimpleDialogOption(
              onPressed: () => Navigator.of(context).pop(mode),
              child: ListTile(
                title: Text(mode.label),
                subtitle: Text(switch (mode) {
                  ShiftingMode.trainer => 'Der Trainer schaltet selbst (Zwift-Schaltung, z. B. D100 mit Zwift Cog).',
                  ShiftingMode.simulated => 'Die App rechnet aus Gang und Trittfrequenz die Watt.',
                  ShiftingMode.grade => 'Jeder Gang macht die Steigung um 0,5 % steiler oder flacher.',
                }),
                trailing: ride.shifting == mode ? const Icon(Icons.check) : null,
              ),
            ),
        ],
      ),
    );
    if (chosen != null) ride.setShifting(chosen);
  }

  @override
  Widget build(BuildContext context) {
    final ratio = VirtualGears.ratio(ride.gear);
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
            subtitle: Text(ride.shiftingChosen ? ride.shifting.label : '${ride.shifting.label} (automatisch)'),
            trailing: const DisclosureChevron(),
            onTap: () => _chooseShifting(context),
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

/// Auswertung nach der Fahrt; beim Rampentest mit „FTP übernehmen“.
class _SummaryView extends ConsumerStatefulWidget {
  const _SummaryView({super.key});

  @override
  ConsumerState<_SummaryView> createState() => _SummaryViewState();
}

class _SummaryViewState extends ConsumerState<_SummaryView> {
  bool _saved = false;
  bool _saving = false;

  Future<void> _saveFtp(int ftp) async {
    setState(() => _saving = true);
    try {
      await ref.read(indoorSaveFtpProvider)(ftp);
      if (mounted) setState(() => _saved = true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ride = ref.watch(indoorRideProvider);
    final summary = ride.summary ?? RideSummary.of(const []);
    final currentFtp = ref.watch(indoorFtpProvider);
    final rampFtp = ride.rampFtp;
    String watts(int? value) => value?.toString() ?? '–';
    return ListView(
      padding: const EdgeInsets.fromLTRB(LiquidSpacing.page, LiquidSpacing.s, LiquidSpacing.page, 32),
      children: [
        if (ride.kind == RideKind.route && ride.goalReached)
          Padding(
            padding: const EdgeInsets.only(bottom: LiquidSpacing.m),
            child: Row(
              children: [
                Icon(Icons.flag, color: AppColors.of(context).good),
                const SizedBox(width: LiquidSpacing.s),
                Expanded(
                  child: Text(
                    'Ziel erreicht',
                    key: const ValueKey('quads:ziel-erreicht'),
                    style: AppText.headline(context),
                  ),
                ),
              ],
            ),
          ),
        RecordNewsCard(news: ride.recordNews),
        if (ride.fuel case final fuel? when fuel.intra.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: LiquidSpacing.m),
            child: Row(
              spacing: LiquidSpacing.s,
              children: [
                Icon(Icons.restaurant, color: AppColors.muted(context)),
                Expanded(
                  child: Text(
                    'Verpflegung: ${rideFuelSummary(fuel, ride.fuelStates)}',
                    key: const ValueKey('quads:verpflegung-summe'),
                    style: AppText.callout(context),
                  ),
                ),
              ],
            ),
          ),
        if (ride.kind == RideKind.rampTest)
          Padding(
            padding: const EdgeInsets.only(bottom: LiquidSpacing.m),
            child: LiquidCard(
              child: rampFtp == null
                  ? Text(
                      'Für eine FTP braucht der Test mindestens eine Minute mit Leistung.',
                      style: AppText.body(context),
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Semantics(
                          container: true,
                          label: 'Deine FTP: $rampFtp W',
                          excludeSemantics: true,
                          child: LiquidMetric(
                            value: '$rampFtp',
                            unit: 'W',
                            label: 'Deine FTP (75 % der besten Minute)',
                          ),
                        ),
                        if (currentFtp != null)
                          Padding(
                            padding: const EdgeInsets.only(top: LiquidSpacing.xs),
                            child: Text(
                              'Bisher $currentFtp W',
                              style: AppText.footnote(context).copyWith(color: AppColors.muted(context)),
                            ),
                          ),
                        const SizedBox(height: LiquidSpacing.m),
                        if (_saved)
                          Text('Übernommen – Zonen und Einheiten rechnen jetzt damit.', style: AppText.callout(context))
                        else
                          FilledButton(
                            key: const ValueKey('quads:ftp-uebernehmen'),
                            onPressed: _saving || rampFtp == currentFtp ? null : () => _saveFtp(rampFtp),
                            child: Text(rampFtp == currentFtp ? 'FTP unverändert' : 'FTP übernehmen'),
                          ),
                      ],
                    ),
            ),
          ),
        _MetricGrid(
          metrics: [
            (value: _clock(summary.seconds), unit: null, label: 'Zeit'),
            (value: GermanFormat.decimal(summary.distanceMeters / 1000), unit: 'km', label: 'Strecke'),
            (value: watts(summary.averagePower), unit: 'W', label: 'Ø Leistung'),
            (value: watts(summary.normalizedPower), unit: 'W', label: 'Normalisierte Leistung'),
            (value: watts(summary.maxPower), unit: 'W', label: 'Höchste Leistung'),
            (value: watts(summary.bestMinutePower), unit: 'W', label: 'Beste Minute'),
            (value: watts(summary.averageHeartRate), unit: 'bpm', label: 'Ø Puls'),
            (value: '${summary.kilojoules}', unit: 'kJ', label: 'Arbeit'),
          ],
        ),
        const SizedBox(height: LiquidSpacing.m),
        if (ride.recording case final recording?) RideRecordingCard(recording: recording),
        const SizedBox(height: LiquidSpacing.s),
        FilledButton(key: const ValueKey('quads:fertig'), onPressed: ride.reset, child: const Text('Fertig')),
      ],
    );
  }
}
