import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/providers.dart';
import '../../ui/liquid.dart';
import '../../ui/tokens.dart';
import 'indoor_fuel_views.dart';
import 'indoor_providers.dart';
import 'indoor_record_views.dart';
import 'indoor_ride_controller.dart';
import 'ride_recording_card.dart';

/// Zeit als „12:34“ bzw. „1:02:03“.
String rideClock(int seconds) => seconds >= 3600 ? TimeText.hms(seconds) : GermanFormat.minutesSeconds(seconds);

typedef RideMetric = ({String value, String? unit, String label});

/// Kennzahlen in zwei Spalten (bleibt bei großer Schrift lesbar).
class RideMetricGrid extends StatelessWidget {
  const RideMetricGrid({super.key, required this.metrics, this.fitted = false});

  final List<RideMetric> metrics;
  final bool fitted;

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
                        label: Units.text('${metric.label}: ${metric.value} ${metric.unit ?? ''}').trim(),
                        excludeSemantics: true,
                        child: LiquidMetric(
                          value: metric.value,
                          unit: metric.unit,
                          label: metric.label,
                          fitted: fitted,
                        ),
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

/// Auswertung nach der Fahrt; beim Rampentest mit „FTP übernehmen“.
class IndoorSummaryView extends ConsumerStatefulWidget {
  const IndoorSummaryView({super.key});

  @override
  ConsumerState<IndoorSummaryView> createState() => _IndoorSummaryViewState();
}

class _IndoorSummaryViewState extends ConsumerState<IndoorSummaryView> {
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
    final currentFtp = ref.watch(profileFtpProvider);
    final testFtp = ride.testFtp;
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
                    tr('Ziel erreicht'),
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
                    tr('Verpflegung: {0}', [rideFuelSummary(fuel, ride.fuelStates)]),
                    key: const ValueKey('quads:verpflegung-summe'),
                    style: AppText.callout(context),
                  ),
                ),
              ],
            ),
          ),
        if (ride.isFtpTest)
          Padding(
            padding: const EdgeInsets.only(bottom: LiquidSpacing.m),
            child: LiquidCard(
              child: testFtp == null
                  ? Text(
                      ride.kind == RideKind.ftpTest20
                          ? tr('Für eine FTP braucht der Test 20 Minuten mit Leistung.')
                          : tr(
                              'Der Test war zu kurz für eine FTP. Fahr nach dem Einfahren mindestens drei Stufen und so '
                              'lange, bis du die Watt nicht mehr halten kannst. War schon der Start zu schwer, trag '
                              'unter „FTP für diese Fahrt“ einen kleineren Wert ein.',
                            ),
                      style: AppText.body(context),
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Semantics(
                          container: true,
                          label: tr('Deine FTP: {0} W', [testFtp]),
                          excludeSemantics: true,
                          child: LiquidMetric(
                            value: '$testFtp',
                            unit: 'W',
                            label: ride.kind == RideKind.ftpTest20
                                ? tr('Deine FTP (95 % der besten 20 Minuten)')
                                : tr('Deine FTP (75 % der besten Minute)'),
                          ),
                        ),
                        if (currentFtp != null)
                          Padding(
                            padding: const EdgeInsets.only(top: LiquidSpacing.xs),
                            child: Text(
                              tr('Bisher {0} W', [currentFtp]),
                              style: AppText.footnote(context).copyWith(color: AppColors.muted(context)),
                            ),
                          ),
                        const SizedBox(height: LiquidSpacing.m),
                        if (_saved)
                          Text(
                            tr('Übernommen – Zonen und Einheiten rechnen jetzt damit.'),
                            style: AppText.callout(context),
                          )
                        else
                          FilledButton(
                            key: const ValueKey('quads:ftp-uebernehmen'),
                            onPressed: _saving || testFtp == currentFtp ? null : () => _saveFtp(testFtp),
                            child: Text(testFtp == currentFtp ? tr('FTP unverändert') : tr('FTP übernehmen')),
                          ),
                      ],
                    ),
            ),
          ),
        RideMetricGrid(
          metrics: [
            (value: rideClock(summary.seconds), unit: null, label: tr('Zeit')),
            (value: GermanFormat.decimal(summary.distanceMeters / 1000), unit: 'km', label: tr('Strecke')),
            (value: watts(summary.averagePower), unit: 'W', label: tr('Ø Leistung')),
            (value: watts(summary.normalizedPower), unit: 'W', label: tr('Normalisierte Leistung')),
            (value: watts(summary.maxPower), unit: 'W', label: tr('Höchste Leistung')),
            (value: watts(summary.bestMinutePower), unit: 'W', label: tr('Beste Minute')),
            (value: watts(summary.averageHeartRate), unit: 'bpm', label: tr('Ø Puls')),
            (value: '${summary.kilojoules}', unit: 'kJ', label: tr('Arbeit')),
          ],
        ),
        const SizedBox(height: LiquidSpacing.m),
        if (ride.recording case final recording?) RideRecordingCard(recording: recording),
        const SizedBox(height: LiquidSpacing.s),
        FilledButton(
          key: const ValueKey('quads:fertig'),
          onPressed: () {
            unawaited(ref.read(reviewServiceProvider).succeeded(ReviewMoment.workout));
            ride.reset();
          },
          child: Text(tr('Fertig')),
        ),
      ],
    );
  }
}
