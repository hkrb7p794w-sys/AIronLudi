import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/providers.dart';
import '../../ui/liquid.dart';
import '../../ui/tokens.dart';
import '../routes/follow_route_screen.dart';
import '../routes/route_parts.dart';
import 'record_controller.dart';
import 'record_map.dart';
import 'record_providers.dart';

/// Unterwegs: Karte, darüber Hinweise zur Route, darunter die Werte und die Knöpfe. Beenden erst in der Pause, damit ein
/// Tippen in der Tasche nichts kostet.
class RecordLiveView extends ConsumerStatefulWidget {
  const RecordLiveView({super.key});

  @override
  ConsumerState<RecordLiveView> createState() => _RecordLiveViewState();
}

class _RecordLiveViewState extends ConsumerState<RecordLiveView> {
  final _map = MapController();
  bool _followCamera = true;

  void _moveTo(GeoPoint? point) {
    if (!_followCamera || point == null) return;
    try {
      _map.move(latLng(point), _map.camera.zoom < 14 ? 16 : _map.camera.zoom);
    } on Object {
      // Karte noch nicht bereit.
    }
  }

  @override
  Widget build(BuildContext context) {
    final record = ref.watch(recordProvider);
    ref.listen(recordProvider, (before, record) => _moveTo(record.position));
    final padding = MediaQuery.paddingOf(context);
    final following = record.following;
    final offRoute = following?.isOffRoute ?? false;
    final colors = AppColors.of(context);
    final voice = record.settings.voice;
    final showsMap = record.settings.showsMap;
    final (String status, Color? tint) = switch (record.recorder?.state) {
      TrackState.paused => (tr('Pause'), colors.caution),
      TrackState.autoPaused => (tr('Automatische Pause'), colors.caution),
      _ when record.problem != null => (record.problem!.message, colors.alert),
      _ when record.signal == TrackSignal.none => (tr('Kein GPS-Signal – die Zeit läuft weiter'), colors.alert),
      _ when offRoute => (
        tr('Abseits der Route ({0})', [Units.shortDistance(following!.offRouteMeters)]),
        colors.alert,
      ),
      _ when following?.arrived ?? false => (tr('Ziel erreicht!'), colors.good),
      _ when record.signal == TrackSignal.weak => (tr('GPS schwach'), colors.caution),
      _ => (record.route?.name ?? record.sport.title, null),
    };
    return Scaffold(
      body: Column(
        children: [
          Expanded(
            child: Stack(
              children: [
                Positioned.fill(
                  child: showsMap
                      ? RecordMap(controller: _map, track: record.track, route: record.route, position: record.position)
                      : _BigValues(record: record, top: padding.top + 76),
                ),
                Positioned(
                  top: padding.top + 10,
                  left: 12,
                  right: 12,
                  child: Column(
                    spacing: 10,
                    children: [
                      Row(
                        spacing: 10,
                        children: [
                          _RoundButton(
                            tooltip: tr('Zurück zur App (läuft weiter)'),
                            icon: Icons.keyboard_arrow_down,
                            onPressed: () => Navigator.of(context).maybePop(),
                          ),
                          Expanded(
                            child: LiquidSurface(
                              radius: LiquidRadii.pill,
                              strong: true,
                              tint: tint,
                              shadow: false,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                                child: Semantics(
                                  liveRegion: true,
                                  child: Text(
                                    status,
                                    textAlign: TextAlign.center,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppText.callout(context).copyWith(fontWeight: FontWeight.w600),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          _RoundButton(
                            tooltip: voice ? tr('Ansagen aus') : tr('Ansagen an'),
                            icon: voice ? Icons.volume_up : Icons.volume_off_outlined,
                            onPressed: () => record.updateSettings(record.settings.copyWith(voice: !voice)),
                          ),
                          _RoundButton(
                            key: const ValueKey('aufzeichnen:ansicht'),
                            tooltip: showsMap ? tr('Werte groß zeigen') : tr('Karte zeigen'),
                            icon: showsMap ? Icons.format_size : Icons.map_outlined,
                            onPressed: () => record.updateSettings(record.settings.copyWith(showsMap: !showsMap)),
                          ),
                          if (showsMap)
                            _RoundButton(
                              tooltip: _followCamera ? tr('Karte frei bewegen') : tr('Karte mitführen'),
                              icon: _followCamera ? Icons.navigation : Icons.navigation_outlined,
                              onPressed: () {
                                setState(() => _followCamera = !_followCamera);
                                _moveTo(record.position);
                              },
                            ),
                        ],
                      ),
                      if (record.guidance case final guidance?
                          when following != null && !following.arrived && !offRoute && !record.isPaused)
                        ManeuverBanner(guidance: guidance),
                    ],
                  ),
                ),
              ],
            ),
          ),
          _Panel(record: record),
        ],
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({super.key, required this.tooltip, required this.icon, required this.onPressed});

  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => LiquidSurface(
    radius: LiquidRadii.pill,
    strong: true,
    child: IconButton(tooltip: tooltip, icon: Icon(icon), onPressed: onPressed),
  );
}

/// Werte und Knöpfe. Bei großer Schrift lassen sich die Werte rollen, die Knöpfe bleiben stehen.
class _Panel extends ConsumerWidget {
  const _Panel({required this.record});

  final RecordController record;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sport = record.sport;
    final lap = record.currentLap;
    final heartRate = record.heartRate;
    final zone = heartRate == null
        ? null
        : LiveHeartRateZone.zone(heartRate, ref.watch(maxHeartRateProvider).value?.value);
    final unit = TrackFormat.paceUnit(sport);
    final name = TrackFormat.paceName(sport);
    final following = record.following;
    final metrics = <({String value, String? unit, String label})>[
      (value: TrackFormat.pace(sport, record.currentSpeed), unit: unit, label: name),
      (value: TrackFormat.pace(sport, record.averageSpeed), unit: unit, label: tr('Durchschnitt')),
      (
        value: heartRate == null ? '–' : '$heartRate',
        unit: 'bpm',
        label: zone == null || zone == 0 ? tr('Puls') : tr('Puls · Zone {0}', [zone]),
      ),
      (
        value: TrackFormat.pace(sport, lap.seconds < 10 ? null : lap.meters / lap.seconds),
        unit: unit,
        label: tr('Runde {0}', [lap.number]),
      ),
      if (record.step == null && following != null)
        (value: RouteFormat.distance(following.remainingMeters), unit: null, label: tr('noch auf der Route'))
      else
        (value: TrackFormat.kilometers(lap.meters), unit: Units.distanceUnit, label: tr('in Runde {0}', [lap.number])),
      (value: '${record.recorder?.ascent.round() ?? 0}', unit: 'm', label: tr('bergauf')),
    ];
    final progress = record.progress;
    final last = record.recorder?.laps.lastOrNull;
    final left = record.step == null ? record.remainingSeconds : null;
    return LiquidSurface(
      strong: true,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(LiquidSpacing.page, LiquidSpacing.l, LiquidSpacing.page, LiquidSpacing.m),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: LiquidSpacing.m,
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.42),
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: LiquidSpacing.m,
                    children: [
                      if (record.step case final step?)
                        _StepHeader(record: record, step: step)
                      else if (record.targetPace != null)
                        _PaceHint(record: record),
                      if (record.settings.showsMap)
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Expanded(
                              child: _Value(
                                value: TrackFormat.kilometers(record.distance),
                                unit: Units.distanceUnit,
                                label: tr('Strecke'),
                                large: true,
                              ),
                            ),
                            Expanded(
                              child: _Value(value: TrackFormat.clock(record.elapsed), label: tr('Zeit'), large: true),
                            ),
                          ],
                        ),
                      if (progress != null) LiquidProgressBar(value: progress, semanticsLabel: tr('Fortschritt')),
                      if (left != null && left > 0)
                        Text(tr('Noch etwa {0} bis zum Ziel', [_about(left)]), style: LiquidText.label(context)),
                      for (var row = 0; row < metrics.length; row += 3)
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: LiquidSpacing.s,
                          children: [
                            for (final metric in metrics.skip(row).take(3))
                              Expanded(
                                child: _Value(value: metric.value, unit: metric.unit, label: metric.label),
                              ),
                          ],
                        ),
                      if (last != null)
                        Text(
                          tr(
                            'Runde {0}: {1} · '
                            '{2}',
                            [last.number, TrackFormat.clock(last.seconds), TrackFormat.paceText(sport, last.speed)],
                          ),
                          style: LiquidText.label(context),
                        ),
                    ],
                  ),
                ),
              ),
              _Buttons(record: record),
            ],
          ),
        ),
      ),
    );
  }
}

String _about(double seconds) {
  final minutes = (seconds / 60).ceil();
  return minutes < 60 ? tr('{0} min', [minutes]) : tr('{0} h {1} min', [minutes ~/ 60, minutes % 60]);
}

/// Laufender Schritt der Einheit: was, wie lange noch, welche Pace und was danach kommt.
class _StepHeader extends StatelessWidget {
  const _StepHeader({required this.record, required this.step});

  final RecordController record;
  final TrackStep step;

  @override
  Widget build(BuildContext context) {
    final next = record.nextStep;
    return Semantics(
      container: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 2,
        children: [
          Text([step.name, ?record.stepRemaining].join(' · '), style: AppText.headline(context)),
          if (step.pace != null)
            _PaceHint(record: record)
          else if (step.note.isNotEmpty && step.note.length <= 60)
            Text(step.note, style: AppText.callout(context)),
          Text(
            next == null ? tr('Letzter Schritt') : tr('Danach: {0}, {1}', [next.name, next.length]),
            style: LiquidText.label(context),
          ),
        ],
      ),
    );
  }
}

/// Zielpace und ob das Tempo gerade passt.
class _PaceHint extends StatelessWidget {
  const _PaceHint({required this.record});

  final RecordController record;

  @override
  Widget build(BuildContext context) {
    final pace = record.targetPace;
    if (pace == null) return const SizedBox.shrink();
    final colors = AppColors.of(context);
    final speed = record.currentSpeed;
    final (String? hint, Color? color) = switch (TrackPaceGuard.side(pace, speed)) {
      _ when speed == null || record.isPaused => (null, null),
      -1 => (tr('schneller'), colors.caution),
      1 => (tr('langsamer'), colors.caution),
      _ => (tr('passt'), colors.good),
    };
    return Text(
      [
        tr('Ziel {0}–{1}', [
          TrackFormat.pace(record.sport, pace.fastest),
          TrackFormat.paceText(record.sport, pace.slowest),
        ]),
        ?hint,
      ].join(' · '),
      style: AppText.callout(context).copyWith(color: color, fontWeight: FontWeight.w600),
    );
  }
}

/// Statt der Karte: Strecke, Pace und Zeit so groß, dass ein Blick im Laufen reicht.
class _BigValues extends StatelessWidget {
  const _BigValues({required this.record, required this.top});

  final RecordController record;
  final double top;

  @override
  Widget build(BuildContext context) {
    final sport = record.sport;
    final values = [
      (value: TrackFormat.kilometers(record.distance), unit: Units.distanceUnit, label: tr('Strecke')),
      (
        value: TrackFormat.pace(sport, record.currentSpeed),
        unit: TrackFormat.paceUnit(sport),
        label: TrackFormat.paceName(sport),
      ),
      (value: TrackFormat.clock(record.elapsed), unit: null, label: tr('Zeit')),
    ];
    return Padding(
      padding: EdgeInsets.fromLTRB(LiquidSpacing.page, top, LiquidSpacing.page, LiquidSpacing.s),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final value in values)
            Expanded(
              child: FittedBox(
                alignment: AlignmentDirectional.centerStart,
                child: _Value(value: value.value, unit: value.unit, label: value.label, large: true),
              ),
            ),
        ],
      ),
    );
  }
}

class _Value extends StatelessWidget {
  const _Value({required this.value, required this.label, this.unit, this.large = false});

  final String value;
  final String? unit;
  final String label;
  final bool large;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: '$label: $value ${unit ?? ''}'.trim(),
    excludeSemantics: true,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        // Kleiner statt abgeschnitten: Die Werte wachsen mit der Strecke.
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerStart,
          child: Text.rich(
            TextSpan(
              text: value,
              children: [if (unit case final unit?) TextSpan(text: ' $unit', style: LiquidText.label(context))],
            ),
            style: LiquidText.kpi(context, size: large ? 40 : 24),
          ),
        ),
        Text(label, style: LiquidText.label(context)),
      ],
    ),
  );
}

class _Buttons extends StatelessWidget {
  const _Buttons({required this.record});

  final RecordController record;

  static const _size = Size.fromHeight(54);

  @override
  Widget build(BuildContext context) {
    final paused = record.isPaused;
    final fill = AppColors.of(context);
    return Row(
      spacing: LiquidSpacing.m,
      children: [
        Expanded(
          child: paused
              ? FilledButton.icon(
                  key: const ValueKey('aufzeichnen:beenden'),
                  style: FilledButton.styleFrom(
                    minimumSize: _size,
                    backgroundColor: fill.alertFill,
                    foregroundColor: AppPalette.onColor,
                  ),
                  onPressed: record.finish,
                  icon: const Icon(Icons.stop),
                  label: Text(tr('Beenden')),
                )
              : OutlinedButton.icon(
                  key: const ValueKey('aufzeichnen:runde'),
                  style: OutlinedButton.styleFrom(minimumSize: _size),
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    record.lap();
                  },
                  icon: Icon(record.step == null ? Icons.flag_outlined : Icons.skip_next),
                  label: Text(record.step == null ? tr('Runde') : tr('Nächster')),
                ),
        ),
        Expanded(
          child: FilledButton.icon(
            key: const ValueKey('aufzeichnen:pause'),
            style: FilledButton.styleFrom(minimumSize: _size),
            onPressed: () {
              HapticFeedback.mediumImpact();
              record.togglePause();
            },
            icon: Icon(paused ? Icons.play_arrow : Icons.pause),
            label: Text(paused ? tr('Weiter') : tr('Pause')),
          ),
        ),
      ],
    );
  }
}
