import 'dart:math' as math;

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ui/components.dart';
import '../../ui/tokens.dart';
import 'indoor_providers.dart';
import 'indoor_ride_controller.dart';
import 'indoor_route_views.dart';

/// Wie weit gefahren wird (Auftrag vom 13.12.2026): ganze Strecke, Kilometer ab einem Startpunkt oder Zeit, auf
/// Wunsch danach weiter (15.12.2026); dazu die Anstiege der Strecke – einer davon antippen wählt ihn (mit etwas Anlauf)
/// als Teilstück.
class IndoorRouteGoalSection extends StatelessWidget {
  const IndoorRouteGoalSection({
    super.key,
    required this.route,
    required this.goal,
    required this.onGoal,
    this.onward = false,
    this.onOnward,
  });

  final IndoorRoute route;
  final RideGoal goal;
  final ValueChanged<RideGoal> onGoal;

  /// Nach Distanz oder Zeit weiterfahren ([RideGoal.onward]).
  final bool onward;
  final ValueChanged<bool>? onOnward;

  /// Anlauf vor und Auslauf nach einem gewählten Anstieg (Meter).
  static const leadIn = 500.0;
  static const runOut = 200.0;

  /// Höchstens so viele Anstiege in der Liste (die längsten zuerst gezählt, in Fahrtrichtung angezeigt).
  static const maxClimbs = 12;

  /// Vorschläge beim Wechsel: 25 km bzw. 60 min.
  static const defaultMeters = 25000.0;
  static const defaultMinutes = 60;

  /// Schritt der Dauer in Minuten.
  static const minuteStep = 5;

  String _km(double meters) => GermanFormat.decimal(meters / 1000);

  void _choose(RideGoalKind kind) {
    if (kind == goal.kind) return;
    final start = goal.start;
    onGoal(switch (kind) {
      RideGoalKind.whole => const RideGoal.whole(),
      RideGoalKind.distance => RideGoal.distance(
        start: start,
        meters: math.min(defaultMeters, RideGoal.longest(route, start)),
      ),
      RideGoalKind.time => RideGoal.time(start: start, minutes: defaultMinutes),
    });
  }

  @override
  Widget build(BuildContext context) {
    final start = goal.startOn(route);
    final latest = RideGoal.latestStart(route);
    final muted = AppText.footnote(context).copyWith(color: AppColors.muted(context));
    final climbs = RouteClimbs.find(route);
    final shown = (climbs.toList()..sort((a, b) => b.gain.compareTo(a.gain))).take(maxClimbs).toSet();
    final canGoOn = goal.onward(route) != null;
    final goingOn = onward && canGoOn;
    return Column(
      children: [
        FormSection(
          header: tr('Wie weit?'),
          footer: switch (goal.kind) {
            _ when goingOn =>
              route.isLoop
                  ? tr(
                      'Am Ziel sagt AIronQuads es an und wertet die Bestzeit; danach fährst du weiter, bis du beendest.',
                    )
                  : tr(
                      'Am Ziel sagt AIronQuads es an und wertet die Bestzeit; danach fährst du weiter, bis du beendest '
                      '– spätestens bis zum Ende der Strecke.',
                    ),
            RideGoalKind.whole => tr('Du fährst die Strecke von Anfang bis Ende.'),
            RideGoalKind.distance =>
              route.isLoop
                  ? tr('Auf dem Rundkurs geht es über das Ziel weiter, bis die Kilometer gefahren sind.')
                  : tr('Die Fahrt endet nach den Kilometern, spätestens am Ende der Strecke.'),
            RideGoalKind.time =>
              route.isLoop
                  ? tr('Die Fahrt endet nach Ablauf der Zeit, egal in welcher Runde du bist.')
                  : tr('Die Fahrt endet nach Ablauf der Zeit – ist die Strecke früher zu Ende, dann dort.'),
          },
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: SegmentedButton<RideGoalKind>(
                key: const ValueKey('quads:ziel'),
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(value: RideGoalKind.whole, label: SegmentLabel(tr('Ganz'))),
                  ButtonSegment(
                    value: RideGoalKind.distance,
                    label: SegmentLabel(Units.isImperial ? tr('Meilen') : tr('Kilometer')),
                  ),
                  ButtonSegment(value: RideGoalKind.time, label: SegmentLabel(tr('Zeit'))),
                ],
                selected: {goal.kind},
                onSelectionChanged: (selection) => _choose(selection.first),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Text(goal.describe(route), key: const ValueKey('quads:ziel-text'), style: AppText.body(context)),
            ),
            if (goal.kind != RideGoalKind.whole && latest > 0) ...[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(start <= 0 ? tr('Start: am Anfang') : tr('Start: bei km {0}', [_km(start)]), style: muted),
              ),
              Slider(
                key: const ValueKey('quads:startpunkt'),
                max: latest,
                divisions: (latest / 100).round().clamp(1, 1000),
                value: start,
                label: Units.text('km ${_km(start)}'),
                semanticFormatterCallback: (value) => tr('Start bei Kilometer {0}', [_km(value)]),
                onChanged: (value) => onGoal(goal.withStart(value)),
              ),
            ],
            if (goal.kind == RideGoalKind.distance) _distance(context, start),
            if (goal.kind == RideGoalKind.time) _time(context),
            if (canGoOn && onOnward != null)
              SwitchListTile.adaptive(
                key: const ValueKey('quads:weiterfahren'),
                title: Text(tr('Am Ziel weiterfahren')),
                subtitle: Text(
                  goal.kind == RideGoalKind.time
                      ? tr('Nach Ablauf der Zeit endet die Fahrt nicht')
                      : tr('Nach den Kilometern endet die Fahrt nicht'),
                ),
                value: onward,
                onChanged: onOnward,
              ),
          ],
        ),
        FormSection(
          header: tr('Anstiege'),
          footer: tr('Antippen fährt nur diesen Anstieg, mit 500 m Anlauf.'),
          children: [
            if (climbs.isEmpty)
              ListTile(
                leading: const Icon(Icons.terrain),
                title: Text(
                  tr('Keine nennenswerten Anstiege.'),
                  style: AppText.body(context).copyWith(color: AppColors.muted(context)),
                ),
              ),
            for (final (index, climb) in climbs.indexed)
              if (shown.contains(climb))
                ListTile(
                  key: ValueKey('quads:anstieg:$index'),
                  leading: const Icon(Icons.terrain),
                  title: Text(
                    tr(
                      'Ab km {0}: {1} · '
                      'Ø {2} %',
                      [_km(climb.start), routeKilometers(climb.length), GermanFormat.decimal(climb.averageGrade)],
                    ),
                  ),
                  subtitle: Text(tr('{0} hm · nur diesen Anstieg fahren', [climb.gain.round()])),
                  onTap: () {
                    final from = math.max(0.0, climb.start - leadIn);
                    onGoal(RideGoal.distance(start: from, meters: climb.end + runOut - from));
                  },
                ),
          ],
        ),
      ],
    );
  }

  /// Wunschdistanz in ganzen Kilometern (bis zum Ende der Strecke bzw. 300 km auf Rundkursen).
  Widget _distance(BuildContext context, double start) {
    final longest = RideGoal.longest(route, start);
    final maxKm = math.max(1, (longest / Units.splitMeters).ceil());
    final km = (goal.meters / Units.splitMeters).round().clamp(1, maxKm);
    void set(int value) => onGoal(RideGoal.distance(start: goal.start, meters: value * Units.splitMeters));
    return _StepperRow(
      title: tr('Distanz'),
      value: '$km ${Units.distanceUnit}',
      sliderKey: const ValueKey('quads:distanz'),
      lessKey: const ValueKey('quads:distanz-weniger'),
      moreKey: const ValueKey('quads:distanz-mehr'),
      min: 1,
      max: maxKm,
      current: km,
      step: 1,
      semantics: (value) => Units.spokenDistance(value * Units.splitMeters),
      onChanged: set,
    );
  }

  /// Wunschdauer in Schritten von 5 Minuten.
  Widget _time(BuildContext context) {
    final minutes = (goal.minutes / minuteStep).round() * minuteStep;
    return _StepperRow(
      title: tr('Dauer'),
      value: tr('{0} min', [minutes.clamp(RideGoal.minMinutes, RideGoal.maxMinutes)]),
      sliderKey: const ValueKey('quads:dauer'),
      lessKey: const ValueKey('quads:dauer-weniger'),
      moreKey: const ValueKey('quads:dauer-mehr'),
      min: RideGoal.minMinutes,
      max: RideGoal.maxMinutes,
      current: minutes.clamp(RideGoal.minMinutes, RideGoal.maxMinutes),
      step: minuteStep,
      semantics: (value) => tr('{0} Minuten', [value]),
      onChanged: (value) => onGoal(RideGoal.time(start: goal.start, minutes: value)),
    );
  }
}

/// Wert mit −/+ und Schieberegler (ganze Schritte).
class _StepperRow extends StatelessWidget {
  const _StepperRow({
    required this.title,
    required this.value,
    required this.sliderKey,
    required this.lessKey,
    required this.moreKey,
    required this.min,
    required this.max,
    required this.current,
    required this.step,
    required this.semantics,
    required this.onChanged,
  });

  final String title;
  final String value;
  final Key sliderKey;
  final Key lessKey;
  final Key moreKey;
  final int min;
  final int max;
  final int current;
  final int step;
  final String Function(int value) semantics;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.only(left: 16, right: 4),
        child: Row(
          children: [
            Expanded(child: Text(title, style: AppText.body(context))),
            Text(value, style: AppText.headline(context)),
            IconButton(
              key: lessKey,
              tooltip: tr('{0} verringern', [title]),
              icon: const Icon(Icons.remove_circle_outline),
              onPressed: current > min ? () => onChanged(math.max(min, current - step)) : null,
            ),
            IconButton(
              key: moreKey,
              tooltip: tr('{0} erhöhen', [title]),
              icon: const Icon(Icons.add_circle_outline),
              onPressed: current < max ? () => onChanged(math.min(max, current + step)) : null,
            ),
          ],
        ),
      ),
      if (max > min)
        Slider(
          key: sliderKey,
          min: min.toDouble(),
          max: max.toDouble(),
          divisions: ((max - min) / step).round().clamp(1, 1000),
          value: current.toDouble(),
          label: value,
          semanticFormatterCallback: (value) => semantics(value.round()),
          onChanged: (value) => onChanged(value.round()),
        ),
    ],
  );
}

/// Steigung, die der Trainer im SIM-Modus schafft, und was das für diese Strecke heißt.
class IndoorTrainerLimitSection extends ConsumerWidget {
  const IndoorTrainerLimitSection({super.key, required this.route});

  final IndoorRoute route;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ride = ref.watch(indoorRideProvider);
    final limit = ride.maxGrade;
    final steepest = TrainerGradeLimit.steepestUphill(route, gradeFeel: ride.gradeFeel);
    final steep = tr('Die Strecke hat bis zu {0} %', [GermanFormat.decimal(steepest)]);
    final trainerOnly = ride.shiftingChosen && ride.shifting == ShiftingMode.trainer && ride.devices.hasVirtualGears;
    final detail = switch (limit) {
      null => tr('Die Steigung geht so an den Trainer, wie sie ist.'),
      _ when !TrainerGradeLimit.exceeded(route, limit, gradeFeel: ride.gradeFeel) => tr(
        '{0} – das schafft der Trainer selbst.',
        [steep],
      ),
      _ when trainerOnly => tr(
        '{0} – mehr, als der Trainer schafft. Mit der Schaltung „Im Trainer“ wird es darüber nicht schwerer; '
        '„Berechnet“ rechnet auch steile Anstiege mit.',
        [steep],
      ),
      _ => tr(
        '{0} – mehr, als der Trainer schafft. Deshalb rechnet die App den Widerstand selbst und gibt ihn als '
        'Watt vor: So werden auch steile Anstiege schwer.',
        [steep],
      ),
    };
    return FormSection(
      header: tr('Trainer'),
      footer: tr(
        'Viele Trainer bilden im SIM-Modus nur eine begrenzte Steigung nach, der Van Rysel D100 etwa 6 %. Darüber '
        'rechnet die App die Leistung aus Gang, Trittfrequenz, Steigung und deinem Gewicht.',
      ),
      children: [
        MenuPickerTile<int>(
          key: const ValueKey('quads:steigungsgrenze'),
          title: tr('Steigung des Trainers'),
          value: limit ?? 0,
          values: [for (final choice in TrainerGradeLimit.choices) choice ?? 0],
          label: (percent) => TrainerGradeLimit.label(percent == 0 ? null : percent),
          onChanged: (percent) => ride.setMaxGrade(percent == 0 ? null : percent),
          detail: detail,
        ),
      ],
    );
  }
}
