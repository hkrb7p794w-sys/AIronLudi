import 'dart:math' as math;

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ui/components.dart';
import '../../ui/tokens.dart';
import 'indoor_providers.dart';
import 'indoor_route_views.dart';

/// Teilstück der Strecke (von–bis in Metern) und ihre Anstiege; ein Anstieg antippen wählt ihn als Teilstück (mit
/// etwas Anlauf). `null` = ganze Strecke.
class IndoorRoutePartSection extends StatelessWidget {
  const IndoorRoutePartSection({super.key, required this.route, required this.part, required this.onPart});

  final IndoorRoute route;
  final RangeValues? part;
  final ValueChanged<RangeValues?> onPart;

  /// Anlauf vor und Auslauf nach einem gewählten Anstieg (Meter).
  static const leadIn = 500.0;
  static const runOut = 200.0;

  /// Höchstens so viele Anstiege in der Liste (die längsten zuerst gezählt, in Fahrtrichtung angezeigt).
  static const maxClimbs = 12;

  String _km(double meters) => GermanFormat.decimal(meters / 1000);

  @override
  Widget build(BuildContext context) {
    final length = route.length;
    final range = part ?? RangeValues(0, length);
    final climbs = RouteClimbs.find(route);
    final shown = (climbs.toList()..sort((a, b) => b.gain.compareTo(a.gain))).take(maxClimbs).toSet();
    final steps = (length / 500).round().clamp(1, 400);
    return FormSection(
      header: 'Teilstück',
      footer:
          'Fahre nur einen Teil der Strecke, z. B. einen Anstieg. Die Fahrt beginnt am Anfang des Teilstücks und endet '
          'an seinem Ende.',
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  part == null
                      ? 'Ganze Strecke'
                      : 'km ${_km(range.start)}–${_km(range.end)} · ${routeKilometers(range.end - range.start)}',
                  key: const ValueKey('squads:teilstueck-text'),
                  style: AppText.body(context),
                ),
              ),
              RangeSlider(
                key: const ValueKey('squads:teilstueck'),
                max: length,
                divisions: steps,
                values: range,
                labels: RangeLabels('km ${_km(range.start)}', 'km ${_km(range.end)}'),
                semanticFormatterCallback: (value) => 'Kilometer ${_km(value)}',
                onChanged: (values) {
                  final whole = values.start <= 0 && values.end >= length;
                  if (!whole && values.end - values.start < IndoorRoute.minPartLength) return;
                  onPart(whole ? null : values);
                },
              ),
            ],
          ),
        ),
        if (part != null)
          ListTile(
            key: const ValueKey('squads:teilstueck-ganz'),
            leading: const Icon(Icons.restart_alt),
            title: const Text('Ganze Strecke fahren'),
            onTap: () => onPart(null),
          ),
        if (climbs.isEmpty)
          ListTile(
            leading: const Icon(Icons.terrain),
            title: Text(
              'Keine nennenswerten Anstiege.',
              style: AppText.body(context).copyWith(color: AppColors.muted(context)),
            ),
          ),
        for (final (index, climb) in climbs.indexed)
          if (shown.contains(climb))
            ListTile(
              key: ValueKey('squads:anstieg:$index'),
              leading: const Icon(Icons.terrain),
              title: Text(
                'Ab km ${_km(climb.start)}: ${routeKilometers(climb.length)} · '
                'Ø ${GermanFormat.decimal(climb.averageGrade)} %',
              ),
              subtitle: Text('${climb.gain.round()} hm · nur diesen Anstieg fahren'),
              onTap: () => onPart(RangeValues(math.max(0, climb.start - leadIn), math.min(length, climb.end + runOut))),
            ),
      ],
    );
  }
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
    final steep = 'Die Strecke hat bis zu ${GermanFormat.decimal(steepest)} %';
    final trainerOnly = ride.shiftingChosen && ride.shifting == ShiftingMode.trainer && ride.devices.hasVirtualGears;
    final detail = switch (limit) {
      null => 'Die Steigung geht so an den Trainer, wie sie ist.',
      _ when !TrainerGradeLimit.exceeded(route, limit, gradeFeel: ride.gradeFeel) =>
        '$steep – das schafft der Trainer selbst.',
      _ when trainerOnly =>
        '$steep – mehr, als der Trainer schafft. Mit der Schaltung „Im Trainer“ wird es darüber nicht schwerer; '
            '„Berechnet“ rechnet auch steile Anstiege mit.',
      _ =>
        '$steep – mehr, als der Trainer schafft. Deshalb rechnet die App den Widerstand selbst und gibt ihn als '
            'Watt vor: So werden auch steile Anstiege schwer.',
    };
    return FormSection(
      header: 'Trainer',
      footer:
          'Viele Trainer bilden im SIM-Modus nur eine begrenzte Steigung nach, der Van Rysel D100 etwa 6 %. Darüber '
          'rechnet die App die Leistung aus Gang, Trittfrequenz, Steigung und deinem Gewicht.',
      children: [
        MenuPickerTile<int>(
          key: const ValueKey('squads:steigungsgrenze'),
          title: 'Steigung des Trainers',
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
