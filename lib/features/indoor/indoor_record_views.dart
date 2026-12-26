import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';

import '../../ui/components.dart';
import '../../ui/liquid.dart';
import '../../ui/tokens.dart';
import 'indoor_ride_controller.dart';
import 'indoor_route_views.dart';

String _date(DateTime date) => GermanFormat.date(CalendarDay.fromDate(date));

/// Vorschau einer Strecke: Bestzeit und meiste Leistung für das gewählte Ziel, Bestwerte an den Anstiegen, Ghost.
class IndoorRouteRecordsSection extends StatelessWidget {
  const IndoorRouteRecordsSection({
    super.key,
    required this.route,
    required this.records,
    required this.recordKey,
    required this.ghost,
    required this.onGhost,
  });

  /// Strecke, wie sie gefahren wird (nach „Wie weit?“).
  final IndoorRoute route;
  final RideRecords records;
  final String recordKey;
  final bool ghost;
  final ValueChanged<bool> onGhost;

  @override
  Widget build(BuildContext context) {
    final best = records.best[recordKey];
    final strongest = records.strongest[recordKey];
    final climbs = [
      for (final climb in RouteClimbs.find(route))
        if (records.climbs[RideRecords.climbKey(route, climb)] case final record?) (climb: climb, record: record),
    ];
    return FormSection(
      header: tr('Bestzeiten'),
      footer: best == null
          ? tr('Noch keine Fahrt bis zum Ziel mit dieser Wahl. Danach fährt dein Ghost mit.')
          : tr('Der Ghost zeigt auf Karte und Profil, wo du bei deiner Bestzeit warst.'),
      children: [
        if (best != null) ...[
          ListTile(
            key: const ValueKey('quads:bestzeit'),
            title: Text(best.byTime ? tr('Weiteste Strecke') : tr('Bestzeit')),
            subtitle: Text(
              [
                _date(best.date),
                if (best.byTime) RideRecords.clock(best.seconds) else routeKilometers(best.meters),
                Units.text('${GermanFormat.decimal((best.speedKmh * 10).round() / 10)} km/h'),
                ?best.workout,
              ].join(' · '),
            ),
            trailing: Text(
              best.byTime ? routeKilometers(best.meters) : RideRecords.clock(best.seconds),
              style: AppText.headline(context),
            ),
          ),
          if (strongest?.averageWatts case final watts?)
            ListTile(
              key: const ValueKey('quads:bestleistung'),
              title: Text(tr('Meiste Leistung')),
              subtitle: Text(_date(strongest!.date)),
              trailing: Text('$watts W', style: AppText.headline(context)),
            ),
          SwitchListTile(
            key: const ValueKey('quads:ghost'),
            value: ghost,
            onChanged: onGhost,
            title: Text(tr('Gegen deine Bestzeit fahren')),
          ),
        ],
        for (final (:climb, :record) in climbs)
          ListTile(
            key: ValueKey('quads:anstieg-bestzeit:${climb.start.round()}'),
            leading: const Icon(Icons.terrain),
            title: Text(tr('Anstieg ab {0}', [routeKilometers(climb.start)])),
            subtitle: Text(
              [record.label, _date(record.date), if (record.averageWatts case final watts?) '$watts W'].join(' · '),
            ),
            trailing: Text(RideRecords.clock(record.seconds), style: AppText.headline(context)),
          ),
      ],
    );
  }
}

/// Abstand zum Ghost während der Fahrt: „Ghost: 0:12 hinter dir“ bzw. „… vor dir“; `null` ohne Ghost.
({String text, bool ahead})? ghostLabel(IndoorRideController ride) {
  final gap = RideRecords.ghostGap(ride.ghost, elapsed: ride.elapsed, meters: ride.distanceMeters);
  if (gap == null) return null;
  if (gap.meters case final meters?) {
    final ahead = meters >= 0;
    return (
      text: tr('Ghost: {0} {1}', [routeKilometers(meters.abs()), ahead ? tr('hinter dir') : tr('vor dir')]),
      ahead: ahead,
    );
  }
  final seconds = gap.seconds!.round();
  final ahead = seconds >= 0;
  return (
    text: tr('Ghost: {0} {1}', [RideRecords.clock(seconds), ahead ? tr('hinter dir') : tr('vor dir')]),
    ahead: ahead,
  );
}

/// Zeile im Fahrt-Bildschirm: Abstand zum Ghost, grün voraus, orange zurück.
class GhostRow extends StatelessWidget {
  const GhostRow({super.key, required this.ride});

  final IndoorRideController ride;

  @override
  Widget build(BuildContext context) {
    final label = ghostLabel(ride);
    if (label == null) return const SizedBox.shrink();
    final colors = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: LiquidSpacing.s),
      child: Row(
        spacing: LiquidSpacing.s,
        children: [
          Icon(Icons.timer_outlined, size: 20, color: label.ahead ? colors.good : colors.caution),
          Expanded(
            child: Text(label.text, key: const ValueKey('quads:ghost-abstand'), style: AppText.callout(context)),
          ),
        ],
      ),
    );
  }
}

/// Auswertung: neue Bestwerte der Fahrt.
class RecordNewsCard extends StatelessWidget {
  const RecordNewsCard({super.key, required this.news});

  final List<String> news;

  @override
  Widget build(BuildContext context) {
    if (news.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: LiquidSpacing.m),
      child: LiquidCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: LiquidSpacing.xs,
          children: [
            Row(
              spacing: LiquidSpacing.s,
              children: [
                Icon(Icons.emoji_events_outlined, color: AppColors.of(context).good),
                Text(tr('Bestzeiten'), style: AppText.headline(context)),
              ],
            ),
            for (final (index, line) in news.indexed)
              Text(line, key: ValueKey('quads:bestwert:$index'), style: AppText.callout(context)),
          ],
        ),
      ),
    );
  }
}
