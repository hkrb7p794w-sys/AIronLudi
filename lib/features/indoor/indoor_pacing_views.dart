import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';

import '../../ui/components.dart';
import '../../ui/liquid.dart';
import '../../ui/tokens.dart';
import 'indoor_ride_controller.dart';

/// Geplante Dauer: „5:12 h“ bzw. „48 min“.
String pacingDuration(int seconds) {
  final minutes = (seconds / 60).round();
  return minutes < 60 ? tr('{0} min', [minutes]) : '${minutes ~/ 60}:${(minutes % 60).toString().padLeft(2, '0')} h';
}

/// Rennplan in der Vorschau einer Strecke (nur ohne Workout): Zielintensität, Radzeit, Watt nach Gelände und je
/// Anstieg; auf Wunsch hält der Trainer die Plan-Watt (ERG).
class IndoorRoutePacingSection extends StatefulWidget {
  const IndoorRoutePacingSection({
    super.key,
    required this.enabled,
    required this.plan,
    required this.erg,
    required this.canHoldPower,
    required this.onEnabled,
    required this.onIntensity,
    required this.onErg,
  });

  /// Ohne bekannte FTP wird mit diesen Watt gerechnet (wie beim Verpflegungsplan).
  static const fallbackFtp = 200;

  /// Höchstens so viele Anstiege in der Liste.
  static const maxClimbs = 5;

  /// Steigungen für „Watt nach Gelände“.
  static const terrain = [0.0, 3.0, 6.0, -4.0];

  final bool enabled;

  /// Plan zur Strecke; `null`, solange der Rennplan aus ist.
  final PacingPlan? plan;
  final bool erg;
  final bool canHoldPower;
  final ValueChanged<bool> onEnabled;
  final ValueChanged<double> onIntensity;
  final ValueChanged<bool> onErg;

  @override
  State<IndoorRoutePacingSection> createState() => _IndoorRoutePacingSectionState();
}

class _IndoorRoutePacingSectionState extends State<IndoorRoutePacingSection> {
  /// Wert beim Ziehen: Der Plan wird erst beim Loslassen neu gerechnet (auf langen Strecken kostet das etwas Zeit).
  double? _dragging;

  @override
  Widget build(BuildContext context) {
    final plan = widget.plan;
    final muted = AppText.footnote(context).copyWith(color: AppColors.muted(context));
    final ergOn = widget.erg && widget.canHoldPower;
    return FormSection(
      header: tr('Rennplan'),
      footer: widget.enabled
          ? tr(
              'Bergauf etwas mehr, bergab weniger, in der Ebene gleichmäßig: So bist du bei gleicher Anstrengung schneller '
              'als mit immer gleichen Watt. Gerechnet mit deiner FTP, deinem Gewicht und dem Wind.',
            )
          : null,
      children: [
        SwitchListTile.adaptive(
          key: const ValueKey('quads:rennplan'),
          value: widget.enabled,
          onChanged: widget.onEnabled,
          title: Text(tr('Rennplan')),
          subtitle: Text(
            plan == null || !widget.enabled
                ? tr('Watt je Abschnitt für eine Zielintensität, mit Radzeit')
                : tr('≈ {0} · {1} km/h', [pacingDuration(plan.seconds), GermanFormat.decimal(plan.speedKmh)]),
            key: const ValueKey('quads:rennplan-zeit'),
          ),
        ),
        if (widget.enabled && plan != null) ...[
          _intensity(context, plan, muted),
          ListTile(
            title: Text(tr('Kennzahlen')),
            subtitle: Text(
              [
                '${AppTerms.pick('NP', tr('Gewichtet'))} ${plan.normalizedWatts} W',
                GermanFormat.average('${plan.averageWatts} W'),
                AppTerms.pick('TSS ${plan.stress}', tr('{0} Punkte', [plan.stress])),
                '${GermanFormat.grouped(plan.kilojoules)} kJ',
              ].join(' · '),
              key: const ValueKey('quads:rennplan-werte'),
            ),
          ),
          ListTile(
            title: Text(tr('Watt nach Gelände')),
            subtitle: Text(
              [
                for (final grade in IndoorRoutePacingSection.terrain)
                  '${grade == 0 ? tr('Ebene') : '${grade > 0 ? '' : '−'}${GermanFormat.decimal(grade.abs())} %'} '
                      '${(plan.baseWatts * RacePacing.factor(grade)).round()} W',
              ].join(' · '),
              key: const ValueKey('quads:rennplan-gelaende'),
            ),
          ),
          for (final (index, climb) in plan.climbs.take(IndoorRoutePacingSection.maxClimbs).indexed)
            ListTile(
              key: ValueKey('quads:rennplan-anstieg-$index'),
              title: Text(tr('Anstieg bei km {0}', [GermanFormat.decimal(climb.climb.start / 1000)])),
              subtitle: Text(
                [
                  Units.text('${GermanFormat.decimal(climb.climb.length / 1000)} km'),
                  GermanFormat.percent(GermanFormat.decimal(climb.climb.averageGrade)),
                  '${climb.watts} W',
                  '≈ ${pacingDuration(climb.seconds)}',
                ].join(' · '),
              ),
            ),
          if (plan.climbs.length > IndoorRoutePacingSection.maxClimbs)
            ListTile(
              subtitle: Text(
                tr('und {0} weitere Anstiege', [plan.climbs.length - IndoorRoutePacingSection.maxClimbs]),
                style: muted,
              ),
            ),
          SwitchListTile.adaptive(
            key: const ValueKey('quads:rennplan-erg'),
            value: ergOn,
            onChanged: widget.canHoldPower ? widget.onErg : null,
            title: Text(tr('Trainer hält die Plan-Watt')),
            subtitle: Text(switch ((widget.canHoldPower, ergOn)) {
              (false, _) => tr('Dein Trainer kann keine Watt vorgeben – die Plan-Watt siehst du als Ziel.'),
              (_, true) => tr('ERG: Der Trainer stellt die Watt je Abschnitt ein, die Strecke bestimmt das Tempo.'),
              _ => tr('Aus: Die Steigung bestimmt den Widerstand, die Plan-Watt siehst du als Ziel.'),
            }),
          ),
        ],
      ],
    );
  }

  Widget _intensity(BuildContext context, PacingPlan plan, TextStyle muted) {
    final value = _dragging ?? plan.intensity;
    final percent = (value * 100).round();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(tr('Intensität: {0} % der FTP', [percent]), style: AppText.body(context)),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              tr(
                '{0} {1} W bei FTP {2} W. Langdistanz meist 68–78 %, '
                'Mitteldistanz 75–85 %.',
                [AppTerms.pick('NP', tr('Gewichtet')), (plan.ftp * value).round(), plan.ftp],
              ),
              style: muted,
            ),
          ),
          Slider(
            key: const ValueKey('quads:rennplan-intensitaet'),
            min: RacePacing.minIntensity * 100,
            max: RacePacing.maxIntensity * 100,
            divisions: ((RacePacing.maxIntensity - RacePacing.minIntensity) * 100).round(),
            value: (value * 100).clamp(RacePacing.minIntensity * 100, RacePacing.maxIntensity * 100).toDouble(),
            label: '$percent %',
            semanticFormatterCallback: (value) => tr('Intensität {0} Prozent der FTP', [value.round()]),
            onChanged: (value) => setState(() => _dragging = value.roundToDouble() / 100),
            onChangeEnd: (value) {
              setState(() => _dragging = null);
              widget.onIntensity(value.roundToDouble() / 100);
            },
          ),
        ],
      ),
    );
  }
}

/// Rennplan während der Fahrt: Plan-Watt hier, Leistung der letzten 30 s, vor oder hinter dem Plan, nächster Anstieg.
class PacingRideCard extends StatelessWidget {
  const PacingRideCard({super.key, required this.ride, required this.pacing});

  final IndoorRideController ride;
  final PacingPlan pacing;

  /// Abweichung, die noch als getroffen gilt (Anteil des Ziels; wie bei Workouts).
  static const tolerance = 0.05;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final muted = AppText.footnote(context).copyWith(color: AppColors.muted(context));
    final target = ride.targetWatts ?? ride.pacingWatts ?? 0;
    final recent = ride.recentPower();
    final hit = recent == null || target <= 0 ? null : (recent - target).abs() <= target * tolerance;
    final ahead = ride.pacingAhead;
    final next = ride.climbAhead;
    final climb = next == null ? null : pacing.climbs.where((entry) => entry.climb == next.climb).firstOrNull;
    return Padding(
      padding: const EdgeInsets.only(bottom: LiquidSpacing.m),
      child: LiquidCard(
        key: const ValueKey('quads:rennplan-fahrt'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: Text(tr('Rennplan'), style: AppText.headline(context))),
                const SizedBox(width: LiquidSpacing.s),
                Text(
                  switch (ahead) {
                    null => tr('Plan ≈ {0}', [pacingDuration(pacing.seconds)]),
                    0 => tr('genau im Plan'),
                    > 0 => tr('{0} vor dem Plan', [_gap(ahead)]),
                    _ => tr('{0} hinter dem Plan', [_gap(-ahead)]),
                  },
                  key: const ValueKey('quads:rennplan-abstand'),
                  style: AppText.callout(context),
                ),
              ],
            ),
            const SizedBox(height: LiquidSpacing.xs),
            Semantics(
              container: true,
              label: tr('Ziel {0} Watt. Letzte 30 Sekunden {1} Watt.', [target, recent ?? 'keine']),
              excludeSemantics: true,
              child: Wrap(
                spacing: LiquidSpacing.s,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    tr('Ziel {0} W', [target]),
                    key: const ValueKey('quads:rennplan-ziel'),
                    style: AppText.callout(context),
                  ),
                  if (recent != null) AppChip(text: '30 s: $recent W', color: hit! ? colors.good : colors.caution),
                ],
              ),
            ),
            if (climb != null && next != null) ...[
              const SizedBox(height: LiquidSpacing.xs),
              Text(
                next.inside
                    ? tr('Im Anstieg: {0} W halten', [climb.watts])
                    : tr('Nächster Anstieg in {0} km: {1} W', [GermanFormat.decimal(next.ahead / 1000), climb.watts]),
                style: muted,
              ),
            ],
            if (!ride.isErg)
              Padding(
                padding: const EdgeInsets.only(top: LiquidSpacing.xs),
                child: Text(
                  tr('Die Steigung bestimmt den Widerstand – triff die Watt mit Gang und Trittfrequenz.'),
                  style: muted,
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// „1:05 min“ bzw. „12 s“.
  static String _gap(int seconds) =>
      seconds < 60 ? '$seconds s' : tr('{0} min', [GermanFormat.minutesSeconds(seconds)]);
}
