import 'dart:math' as math;

import 'package:coach_core/coach_core.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import 'components.dart';
import 'liquid.dart';
import 'tokens.dart';

Color strainColor(StrainLevel level) => switch (level) {
  StrainLevel.rest => Colors.grey,
  StrainLevel.light => Colors.teal,
  StrainLevel.moderate => Colors.blue,
  StrainLevel.high => Colors.orange,
  StrainLevel.veryHigh => Colors.red,
};

(String, Color) recoveryChip(RecoveryLevel? level) => switch (level) {
  RecoveryLevel.normal => (tr('Erholt'), Colors.green),
  RecoveryLevel.locker => (tr('Eingeschränkt'), Colors.orange),
  RecoveryLevel.pause => (tr('Erholung nötig'), Colors.red),
  null => (tr('Erholung unbekannt'), Colors.grey),
};

/// „Meine Belastung heute“: Balken aus Erledigtem und Geplantem gegen den üblichen Tag, Erholungsampel, die letzten
/// sieben Tage. Antippen zeigt die Zahlen dahinter.
class DailyStrainCard extends StatelessWidget {
  const DailyStrainCard({super.key, required this.strain});

  final DailyStrain strain;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = strainColor(strain.level);
    final (recoveryText, recoveryColor) = recoveryChip(strain.recovery);
    return FormSection(
      header: tr('Meine Belastung heute'),
      children: [
        InkWell(
          onTap: () => showModalBottomSheet<void>(
            context: context,
            showDragHandle: true,
            builder: (_) => DailyStrainDetails(strain: strain),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 10,
              children: [
                SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      Text(
                        strain.headline,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: AppColors.textOn(context, color),
                        ),
                      ),
                      AppChip(text: recoveryText, color: recoveryColor),
                    ],
                  ),
                ),
                StrainBar(strain: strain),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: Text(
                        strain.advice,
                        style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Column(
                      spacing: 2,
                      children: [
                        SizedBox(width: 84, height: 34, child: StrainWeekBars(strain: strain)),
                        Text(tr('7 Tage'), style: AppText.caption(context).copyWith(color: AppColors.muted(context))),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Erledigt (voll), geplant (hell) und Strich beim üblichen Tag.
class StrainBar extends StatelessWidget {
  const StrainBar({super.key, required this.strain});

  final DailyStrain strain;

  @override
  Widget build(BuildContext context) {
    final color = strainColor(strain.level);
    final scale = math.max(strain.total, strain.typical * 1.6);
    final track = LiquidTheme.of(context).track;
    return Semantics(
      label: tr(
        'Erledigt {0} Punkte, geplant {1}, üblicher Tag '
        '{2}',
        [strain.done.round(), strain.planned.round(), strain.typical.round()],
      ),
      excludeSemantics: true,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          double part(double value) => scale <= 0 ? 0 : value / scale * width;
          final glow = [BoxShadow(color: color.withValues(alpha: 0.35), blurRadius: 10, spreadRadius: -2)];
          // Füllung läuft mit einer Feder auf ihren Wert (Erscheinen und jede Änderung).
          return TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: LiquidMotion.of(context, LiquidMotion.slow),
            curve: LiquidMotion.settle,
            builder: (context, progress, _) => SizedBox(
              height: 14,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    decoration: BoxDecoration(color: track, borderRadius: BorderRadius.circular(7)),
                  ),
                  Positioned(
                    left: 0,
                    top: 0,
                    bottom: 0,
                    width: part(strain.total) * progress,
                    child: Container(
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.3),
                        borderRadius: BorderRadius.circular(7),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 0,
                    top: 0,
                    bottom: 0,
                    width: part(strain.done) * progress,
                    child: Container(
                      decoration: BoxDecoration(
                        gradient: LiquidGradients.linear(color),
                        borderRadius: BorderRadius.circular(7),
                        boxShadow: strain.done > 0 ? glow : null,
                      ),
                    ),
                  ),
                  Positioned(
                    left: math.min(part(strain.typical), width - 2),
                    top: -2,
                    bottom: -2,
                    width: 2,
                    child: Container(
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.onSurface,
                        borderRadius: BorderRadius.circular(1),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Belastung der letzten sieben Tage, heute farbig.
class StrainWeekBars extends StatelessWidget {
  const StrainWeekBars({super.key, required this.strain});

  final DailyStrain strain;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant.withValues(alpha: 0.35);
    final maxY = math.max(strain.week.fold<double>(0, math.max), strain.typical) * 1.1;
    return ExcludeSemantics(
      child: BarChart(
        BarChartData(
          maxY: maxY <= 0 ? 1 : maxY,
          barTouchData: const BarTouchData(enabled: false),
          titlesData: const FlTitlesData(show: false),
          gridData: const FlGridData(show: false),
          borderData: FlBorderData(show: false),
          barGroups: [
            for (final (index, value) in strain.week.indexed)
              BarChartGroupData(
                x: index,
                barRods: [
                  BarChartRodData(
                    toY: value,
                    width: 7,
                    color: index == strain.week.length - 1 ? strainColor(strain.level) : muted,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// Zahlen hinter der Karte.
class DailyStrainDetails extends StatelessWidget {
  const DailyStrainDetails({super.key, required this.strain});

  final DailyStrain strain;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (strain.measured case final measured?)
            FormSection(
              header: AppTerms.pick(tr('Belastung (Skala wie WHOOP-Strain)'), tr('Belastung')),
              footer: switch (strain.source) {
                StrainSource.whoop => tr('Wert von WHOOP (Tageszyklus).'),
                _ => tr(
                  'Aus deinem Puls über den ganzen Tag: Jede Minute zählt nach ihrem Anteil an der '
                  'Herzfrequenzreserve (Zonen 50–60 … 90–100 %, Gewicht 1–5; Alltagsbewegung ab 30 % leicht). '
                  '{0} Krafttraining kommt mit seinen Punkten obendrauf, weil der '
                  'Puls Muskelarbeit kaum zeigt.',
                  [
                    AppTerms.pick(
                      tr(
                        'Skala 0–21 wie bei WHOOP – nach oben immer schwerer zu steigern. Näherung, die genaue WHOOP-Formel ist nicht öffentlich.',
                      ),
                      tr('Skala 0–100, nach oben immer schwerer zu steigern.'),
                    ),
                  ],
                ),
              },
              children: [
                LabeledRow(
                  label: strain.addsStrength ? tr('Aus dem Puls') : tr('Belastung'),
                  value: tr('{0} von {1}', [AppTerms.strain(measured), AppTerms.strainMaximum]),
                ),
                LabeledRow(label: tr('Quelle'), value: strain.source.label),
                // Im Ring kommt Krafttraining obendrauf; der Puls zeigt Muskelarbeit kaum.
                if (strain.addsStrength)
                  LabeledRow(
                    label: tr('Mit Kraft'),
                    value: tr('{0} von {1}', [TodayKpis.strain(strain).value, AppTerms.strainMaximum]),
                  ),
                if (strain.heartRate case final result?) ...[
                  LabeledRow(
                    label: tr('Ruhepuls · HFmax'),
                    value: tr('{0} · {1} bpm', [result.restingHeartRate.round(), result.maxHeartRate.round()]),
                  ),
                  for (final (zone, minutes) in result.zoneMinutes.indexed.skip(1))
                    if (minutes > 0)
                      LabeledRow(
                        label: tr('Zone {0} ({1}–{2} %)', [zone, 40 + zone * 10, 50 + zone * 10]),
                        value: tr('{0} min', [minutes.round()]),
                      ),
                ],
              ],
            ),
          FormSection(
            header: strain.measured == null ? tr('Heute') : tr('Trainings heute (Belastungspunkte)'),
            children: [
              LabeledRow(label: tr('Erledigt'), value: tr('{0} Punkte', [strain.done.round()])),
              LabeledRow(label: tr('Noch geplant'), value: tr('{0} Punkte', [strain.planned.round()])),
              LabeledRow(label: tr('Üblicher Tag'), value: tr('{0} Punkte', [strain.typical.round()])),
              LabeledRow(label: tr('Erholung'), value: recoveryChip(strain.recovery).$1),
            ],
          ),
          FormSection(
            header: tr('Letzte Wochen'),
            footer: tr(
              'Punkte wie Training Stress Score: 100 = eine Stunde an der Schwelle. Aus Leistung, Tempo bzw. Puls '
              'deiner Aufzeichnungen, sonst geschätzt aus Dauer und Sportart; geplante Einheiten nach Sportart und '
              'Intensität. Üblicher Tag = Fitness (Schnitt der letzten 6 Wochen), Ermüdung = letzte Woche.',
            ),
            children: [
              LabeledRow(label: tr('Fitness'), value: strain.typical.round().toString()),
              LabeledRow(label: tr('Ermüdung'), value: strain.fatigue.round().toString()),
              LabeledRow(label: tr('Form'), value: strain.form.round().toString()),
            ],
          ),
        ],
      ),
    ),
  );
}
