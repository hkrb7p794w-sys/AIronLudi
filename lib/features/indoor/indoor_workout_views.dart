import 'dart:math' as math;

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ui/components.dart';
import '../../ui/liquid.dart';
import '../../ui/state_views.dart';
import '../../ui/tokens.dart';
import 'custom_workout_screens.dart';
import 'indoor_providers.dart';
import 'indoor_ride_controller.dart';

/// Dauer wie auf der Uhr: „4:30“ bzw. ab einer Stunde „1:04:30“.
String workoutClock(int seconds) => seconds >= 3600 ? TimeText.hms(seconds) : GermanFormat.minutesSeconds(seconds);

/// Farbe je Art des Abschnitts (Profil des Workouts).
Color workoutKindColor(WorkoutStepKind kind) => switch (kind) {
  WorkoutStepKind.warmup => AppPalette.teal,
  WorkoutStepKind.interval => AppPalette.deepOrange,
  WorkoutStepKind.recovery => AppPalette.blue,
  WorkoutStepKind.cooldown => AppPalette.indigo,
};

/// Profil eines Workouts: Breite nach Dauer, Höhe nach Watt; mit [elapsed] ein Strich an der aktuellen Stelle.
class WorkoutProfile extends StatelessWidget {
  const WorkoutProfile({super.key, required this.workout, this.height = 64, this.elapsed});

  final TrainerWorkout workout;
  final double height;
  final int? elapsed;

  @override
  Widget build(BuildContext context) {
    final peak = workout.segments.fold(
      0,
      (peak, segment) => math.max(peak, math.max(segment.startWatts, segment.endWatts)),
    );
    return Semantics(
      label: tr('Profil des Workouts: {0}, bis {1} W', [CustomWorkout.durationLabel(workout.totalSeconds), peak]),
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: CustomPaint(
          painter: _ProfilePainter(workout: workout, elapsed: elapsed, marker: Theme.of(context).colorScheme.onSurface),
        ),
      ),
    );
  }
}

class _ProfilePainter extends CustomPainter {
  _ProfilePainter({required this.workout, required this.elapsed, required this.marker});

  final TrainerWorkout workout;
  final int? elapsed;
  final Color marker;

  @override
  void paint(Canvas canvas, Size size) {
    final total = workout.totalSeconds;
    if (total <= 0) return;
    final peak = workout.segments.fold(
      1,
      (peak, segment) => math.max(peak, math.max(segment.startWatts, segment.endWatts)),
    );
    double y(int watts) => size.height - watts / (peak * 1.1) * size.height;
    var start = 0;
    for (final segment in workout.segments) {
      final x0 = start / total * size.width;
      final x1 = (start + segment.seconds) / total * size.width;
      final path = Path()
        ..moveTo(x0, size.height)
        ..lineTo(x0, y(segment.startWatts))
        ..lineTo(x1, y(segment.endWatts))
        ..lineTo(x1, size.height)
        ..close();
      canvas.drawPath(path, Paint()..color = workoutKindColor(segment.kind).withValues(alpha: 0.85));
      start += segment.seconds;
    }
    if (elapsed case final elapsed?) {
      final x = elapsed.clamp(0, total) / total * size.width;
      canvas.drawLine(
        Offset(x, 0),
        Offset(x, size.height),
        Paint()
          ..color = marker
          ..strokeWidth = 2,
      );
    }
  }

  @override
  bool shouldRepaint(_ProfilePainter old) => old.workout != workout || old.elapsed != elapsed || old.marker != marker;
}

/// Während der Fahrt: Abschnitt, Restzeit, Ziel gegen Ist (Watt, bei Pulszonen auch der Puls), nächster Abschnitt.
class WorkoutOverlayCard extends StatelessWidget {
  const WorkoutOverlayCard({
    super.key,
    required this.ride,
    required this.position,
    required this.power,
    required this.heartRate,
  });

  final IndoorRideController ride;
  final TrainerPosition position;
  final int? power;
  final int? heartRate;

  /// Abweichung, die noch als getroffen gilt (Anteil des Ziels).
  static const tolerance = 0.05;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final segment = position.segment;
    final next = position.next;
    final cadence = segment.cadence;
    final target = ride.targetWatts ?? position.targetWatts;
    final hit = power == null || target <= 0 ? null : (power! - target).abs() <= target * tolerance;
    final range = segment.heartRate;
    final pulseHit = range == null || heartRate == null ? null : heartRate! >= range.low && heartRate! <= range.high;
    final title = [
      segment.label,
      if (cadence != null) '$cadence ${tr('U/min')}',
    ].where((text) => text.isNotEmpty).join(' · ');
    final goal = [
      tr('Ziel {0} W', [target]),
      if (segment.target.isNotEmpty) segment.target,
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.only(bottom: LiquidSpacing.m),
      child: LiquidCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: Text(title, style: AppText.headline(context))),
                // Offene Abschnitte (Zone 2 nach km, feste Watt) haben keine sinnvolle Restzeit.
                if (segment.seconds < PowerHold.openSeconds) ...[
                  const SizedBox(width: LiquidSpacing.s),
                  Text(
                    tr('noch {0}', [workoutClock(position.remainingInSegment)]),
                    key: const ValueKey('quads:abschnitt-rest'),
                    style: AppText.headline(context),
                  ),
                ],
              ],
            ),
            const SizedBox(height: LiquidSpacing.xs),
            Semantics(
              container: true,
              label: tr('{0}. Jetzt {1} Watt.', [goal, power ?? 'keine']),
              excludeSemantics: true,
              child: Wrap(
                spacing: LiquidSpacing.s,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(goal, key: const ValueKey('quads:workout-ziel'), style: AppText.callout(context)),
                  if (power != null)
                    AppChip(text: tr('jetzt {0} W', [power]), color: hit! ? colors.good : colors.caution),
                ],
              ),
            ),
            if (range != null) ...[
              const SizedBox(height: LiquidSpacing.xs),
              Wrap(
                spacing: LiquidSpacing.s,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(tr('Puls {0}–{1} bpm', [range.low, range.high]), style: AppText.callout(context)),
                  if (heartRate != null)
                    AppChip(text: tr('jetzt {0} bpm', [heartRate]), color: pulseHit! ? colors.good : colors.caution),
                  if (ride.pulseOffset != 0)
                    Text(
                      tr('Watt {0}{1} für den Puls', [ride.pulseOffset > 0 ? '+' : '', ride.pulseOffset]),
                      style: AppText.footnote(context).copyWith(color: AppColors.muted(context)),
                    ),
                ],
              ),
            ],
            if (!ride.isErg)
              Padding(
                padding: const EdgeInsets.only(top: LiquidSpacing.xs),
                child: Text(
                  tr('Die Steigung bestimmt den Widerstand – triff die Watt mit Gang und Trittfrequenz.'),
                  style: AppText.footnote(context).copyWith(color: AppColors.muted(context)),
                ),
              ),
            const SizedBox(height: LiquidSpacing.s),
            if (ride.workout case final workout?)
              WorkoutProfile(workout: workout, height: 40, elapsed: position.elapsed),
            if (position.segment.seconds < PowerHold.openSeconds) ...[
              const SizedBox(height: LiquidSpacing.xs),
              Text(
                tr('Gesamt noch {0}', [workoutClock(position.remaining)]),
                style: AppText.footnote(context).copyWith(color: AppColors.muted(context)),
              ),
            ],
            if (next != null) ...[
              const SizedBox(height: LiquidSpacing.xs),
              Text(
                [
                  tr('Danach: {0}', [next.label.isEmpty ? tr('Abschnitt') : next.label]),
                  if (next.target.isNotEmpty)
                    next.target
                  else
                    '${next.isRamp ? '${next.startWatts}–${next.endWatts}' : next.startWatts} W',
                  workoutClock(next.seconds),
                ].join(' · '),
                key: const ValueKey('quads:workout-danach'),
                style: AppText.footnote(context),
              ),
            ],
            if (ride.canChangeWorkout) ...[const SizedBox(height: LiquidSpacing.xs), _WorkoutChangeRow(ride: ride)],
          ],
        ),
      ),
    );
  }
}

/// Während der Einheit: Watt um einige Prozent ändern, laufenden Abschnitt überspringen.
class _WorkoutChangeRow extends StatelessWidget {
  const _WorkoutChangeRow({required this.ride});

  final IndoorRideController ride;

  @override
  Widget build(BuildContext context) {
    final percent = ride.workoutIntensity;
    void change(int delta) => ride.setWorkoutIntensity(percent + delta);
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: LiquidSpacing.s,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              key: const ValueKey('quads:watt-weniger'),
              tooltip: tr('Watt {0} % senken', [TrainerWorkout.intensityStep]),
              onPressed: percent > TrainerWorkout.minimumIntensity ? () => change(-TrainerWorkout.intensityStep) : null,
              icon: const Icon(Icons.remove),
            ),
            Text(
              tr('{0} % Watt', [percent]),
              key: const ValueKey('quads:watt-anteil'),
              style: AppText.callout(context),
            ),
            IconButton(
              key: const ValueKey('quads:watt-mehr'),
              tooltip: tr('Watt {0} % erhöhen', [TrainerWorkout.intensityStep]),
              onPressed: percent < TrainerWorkout.maximumIntensity ? () => change(TrainerWorkout.intensityStep) : null,
              icon: const Icon(Icons.add),
            ),
          ],
        ),
        if (ride.canSkipSegment)
          TextButton.icon(
            key: const ValueKey('quads:abschnitt-weiter'),
            onPressed: ride.skipSegment,
            icon: const Icon(Icons.skip_next),
            label: Text(tr('Abschnitt überspringen')),
          ),
      ],
    );
  }
}

/// AIronQuads › Eigene Workouts: starten (im ERG) und verwalten.
class CustomWorkoutsSection extends ConsumerWidget {
  const CustomWorkoutsSection({super.key, required this.enabled, required this.onStart});

  final bool enabled;
  final void Function(CustomWorkout workout) onStart;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final workouts = ref.watch(customWorkoutsProvider);
    final ftp = ref.watch(indoorFtpProvider) ?? 200;
    void manage() => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const CustomWorkoutsScreen()));
    return FormSection(
      header: tr('Eigene Workouts'),
      footer: tr(
        'Ohne Strecke hält der Trainer die Watt (ERG). Auf einer Strecke wählst du das Workout in ihrer Vorschau.',
      ),
      children: [
        if (workouts.isEmpty)
          EmptyNotice(
            text: tr('Noch kein eigenes Workout.'),
            action: tr('Workout erstellen'),
            icon: Icons.add,
            onAction: manage,
          )
        else ...[
          for (final workout in workouts)
            ListTile(
              key: ValueKey('quads:eigen:${workout.id}'),
              enabled: enabled,
              leading: const Icon(Icons.fitness_center),
              title: Text(workout.label),
              subtitle: Text(customWorkoutCaption(workout, ftp: ftp)),
              trailing: const Icon(Icons.play_arrow),
              onTap: () => onStart(workout),
            ),
          ListTile(
            key: const ValueKey('quads:workouts'),
            leading: const Icon(Icons.edit_note),
            title: Text(tr('Workouts verwalten')),
            trailing: const DisclosureChevron(),
            onTap: manage,
          ),
        ],
      ],
    );
  }
}

/// Kurzbeschreibung für Listen, z. B. „1:05 h · Ø 72 % FTP · 8 Abschnitte“; Watt-Ziele bezogen auf [ftp].
String customWorkoutCaption(CustomWorkout workout, {required int ftp}) {
  final count = workout.steps.length;
  return [
    CustomWorkout.durationLabel(workout.totalSeconds),
    '${GermanFormat.average(GermanFormat.percent(workout.averagePercent(ftp: ftp).round()))} FTP',
    count == 1 ? tr('1 Abschnitt') : tr('{0} Abschnitte', [count]),
  ].join(' · ');
}

/// Vorschau einer Strecke: Workout auf der Strecke fahren, im ERG oder in der Simulation.
class IndoorRouteWorkoutSection extends ConsumerWidget {
  const IndoorRouteWorkoutSection({
    super.key,
    required this.workoutId,
    required this.erg,
    required this.onWorkout,
    required this.onErg,
    required this.afterWorkout,
    required this.onAfterWorkout,
  });

  final String? workoutId;
  final bool erg;
  final ValueChanged<String?> onWorkout;
  final ValueChanged<bool> onErg;

  /// Nach dem Workout weiterfahren statt die Fahrt zu beenden.
  final bool afterWorkout;
  final ValueChanged<bool> onAfterWorkout;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final workouts = ref.watch(customWorkoutsProvider);
    final chosen = workouts.where((workout) => workout.id == workoutId).firstOrNull;
    final ends = chosen == null
        ? ''
        : afterWorkout
        ? tr(
            ' Das Workout dauert {0}; danach fährst du die Strecke in '
            'der Simulation weiter.',
            [CustomWorkout.durationLabel(chosen.totalSeconds)],
          )
        : tr(
            ' Die Fahrt endet mit dem Workout nach {0} – oder vorher am '
            'Ende der Strecke bzw. nach deiner Wahl unter „Wie weit?“.',
            [CustomWorkout.durationLabel(chosen.totalSeconds)],
          );
    return FormSection(
      header: tr('Workout'),
      footer: switch (chosen) {
        null => tr('Fahre die Strecke frei oder mit einem eigenen Workout.'),
        _ when erg => tr(
          'ERG: Der Trainer hält die Watt des Workouts, egal wie steil es ist; die Strecke bestimmt nur das '
          'Tempo.{0}',
          [ends],
        ),
        _ => tr(
          'Simulation: Die Steigung bestimmt den Widerstand wie sonst auch; das Workout zeigt dir die Ziel-Watt, die '
          'du mit Gang und Trittfrequenz triffst.{0}',
          [ends],
        ),
      },
      children: [
        if (workouts.isEmpty)
          ListTile(
            key: const ValueKey('quads:workout-erstellen'),
            leading: const Icon(Icons.add),
            title: Text(tr('Workout erstellen')),
            trailing: const DisclosureChevron(),
            onTap: () =>
                Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const CustomWorkoutsScreen())),
          )
        else
          MenuPickerTile<String>(
            key: const ValueKey('quads:strecke-workout'),
            title: tr('Workout'),
            value: chosen?.id ?? '',
            values: ['', for (final workout in workouts) workout.id],
            label: (id) => id.isEmpty ? tr('Ohne') : workouts.firstWhere((workout) => workout.id == id).label,
            onChanged: (id) => onWorkout(id.isEmpty ? null : id),
          ),
        if (chosen != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: SegmentedButton<bool>(
              key: const ValueKey('quads:strecke-modus'),
              showSelectedIcon: false,
              segments: [
                ButtonSegment(value: true, label: SegmentLabel('ERG')),
                ButtonSegment(value: false, label: SegmentLabel(tr('Simulation'))),
              ],
              selected: {erg},
              onSelectionChanged: (selection) => onErg(selection.first),
            ),
          ),
        if (chosen != null)
          SwitchListTile.adaptive(
            key: const ValueKey('quads:nach-workout'),
            value: afterWorkout,
            onChanged: onAfterWorkout,
            title: Text(tr('Nach dem Workout weiterfahren')),
            subtitle: Text(tr('Die Fahrt endet dann erst am Ziel der Strecke.')),
          ),
      ],
    );
  }
}
