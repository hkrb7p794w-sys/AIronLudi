import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/edition.dart';
import '../../ui/balance_card.dart';
import '../../ui/components.dart';
import '../../ui/kpi_ring.dart';
import '../../ui/strain_card.dart';
import '../health/health_screen.dart';
import 'morning_check_section.dart';
import 'today_controller.dart';

class TodayOverview extends ConsumerWidget {
  const TodayOverview({
    super.key,
    required this.snapshot,
    required this.targetHours,
    required this.strain,
    this.lacksEntry = false,
  });

  final TodaySnapshot snapshot;
  final double targetHours;
  final DailyStrain strain;
  final bool lacksEntry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final metrics = snapshot.metrics;
    final sleep = TodayKpis.sleep(metrics, targetHours: targetHours);
    final recovery = TodayKpis.recovery(metrics, snapshot.recovery?.level, isReported: snapshot.isReported);
    final load = TodayKpis.strain(strain);
    void openHealth() =>
        unawaited(Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const HealthScreen())));
    void openStrain() => unawaited(
      showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        builder: (_) => DailyStrainDetails(strain: strain),
      ),
    );
    return FormSection(
      footer: snapshot.isFromYesterday ? tr('Schlaf und Erholung von gestern – heute noch keine Werte.') : null,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: ref.watch(editionProvider).usesRings
              ? Row(
                  children: [
                    for (final (kpi, open) in [(sleep, openHealth), (recovery, openHealth), (load, openStrain)])
                      Expanded(
                        child: KpiRing(kpi: kpi, onTap: open),
                      ),
                  ],
                )
              : BalanceCard(
                  sleep: sleep,
                  recovery: recovery,
                  strain: load,
                  onSleep: openHealth,
                  onRecovery: openHealth,
                  onStrain: openStrain,
                ),
        ),
        if (metrics != null && metrics.morningCheck != null)
          MorningCheckRow(metrics: metrics)
        else if (lacksEntry)
          MorningCheckLaterRow(today: snapshot.plan.today),
      ],
    );
  }
}
