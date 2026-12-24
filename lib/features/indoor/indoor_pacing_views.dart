import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';

import '../../ui/components.dart';
import '../../ui/liquid.dart';
import '../../ui/tokens.dart';
import 'indoor_ride_controller.dart';

/// Geplante Dauer: „5:12 h“ bzw. „48 min“.
String pacingDuration(int seconds) {
  final minutes = (seconds / 60).round();
  return minutes < 60 ? '$minutes min' : '${minutes ~/ 60}:${(minutes % 60).toString().padLeft(2, '0')} h';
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
      header: 'Rennplan',
      footer: widget.enabled
          ? 'Bergauf etwas mehr, bergab weniger, in der Ebene gleichmäßig: So bist du bei gleicher Anstrengung schneller '
                'als mit immer gleichen Watt. Gerechnet mit deiner FTP, deinem Gewicht und dem Wind.'
          : null,
      children: [
        SwitchListTile.adaptive(
          key: const ValueKey('quads:rennplan'),
          value: widget.enabled,
          onChanged: widget.onEnabled,
          title: const Text('Rennplan'),
          subtitle: Text(
            plan == null || !widget.enabled
                ? 'Watt je Abschnitt für eine Zielintensität, mit Radzeit'
                : '≈ ${pacingDuration(plan.seconds)} · ${GermanFormat.decimal(plan.speedKmh)} km/h',
            key: const ValueKey('quads:rennplan-zeit'),
          ),
        ),
        if (widget.enabled && plan != null) ...[
          _intensity(context, plan, muted),
          ListTile(
            title: const Text('Kennzahlen'),
            subtitle: Text(
              [
                '${AppTerms.pick('NP', 'Gewichtet')} ${plan.normalizedWatts} W',
                'Ø ${plan.averageWatts} W',
                AppTerms.pick('TSS ${plan.stress}', '${plan.stress} Punkte'),
                '${GermanFormat.grouped(plan.kilojoules)} kJ',
              ].join(' · '),
              key: const ValueKey('quads:rennplan-werte'),
            ),
          ),
          ListTile(
            title: const Text('Watt nach Gelände'),
            subtitle: Text(
              [
                for (final grade in IndoorRoutePacingSection.terrain)
                  '${grade == 0 ? 'Ebene' : '${grade > 0 ? '' : '−'}${GermanFormat.decimal(grade.abs())} %'} '
                      '${(plan.baseWatts * RacePacing.factor(grade)).round()} W',
              ].join(' · '),
              key: const ValueKey('quads:rennplan-gelaende'),
            ),
          ),
          for (final (index, climb) in plan.climbs.take(IndoorRoutePacingSection.maxClimbs).indexed)
            ListTile(
              key: ValueKey('quads:rennplan-anstieg-$index'),
              title: Text('Anstieg bei km ${GermanFormat.decimal(climb.climb.start / 1000)}'),
              subtitle: Text(
                [
                  '${GermanFormat.decimal(climb.climb.length / 1000)} km',
                  '${GermanFormat.decimal(climb.climb.averageGrade)} %',
                  '${climb.watts} W',
                  '≈ ${pacingDuration(climb.seconds)}',
                ].join(' · '),
              ),
            ),
          if (plan.climbs.length > IndoorRoutePacingSection.maxClimbs)
            ListTile(
              subtitle: Text(
                'und ${plan.climbs.length - IndoorRoutePacingSection.maxClimbs} weitere Anstiege',
                style: muted,
              ),
            ),
          SwitchListTile.adaptive(
            key: const ValueKey('quads:rennplan-erg'),
            value: ergOn,
            onChanged: widget.canHoldPower ? widget.onErg : null,
            title: const Text('Trainer hält die Plan-Watt'),
            subtitle: Text(switch ((widget.canHoldPower, ergOn)) {
              (false, _) => 'Dein Trainer kann keine Watt vorgeben – die Plan-Watt siehst du als Ziel.',
              (_, true) => 'ERG: Der Trainer stellt die Watt je Abschnitt ein, die Strecke bestimmt das Tempo.',
              _ => 'Aus: Die Steigung bestimmt den Widerstand, die Plan-Watt siehst du als Ziel.',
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
            child: Text('Intensität: $percent % der FTP', style: AppText.body(context)),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              '${AppTerms.pick('NP', 'Gewichtet')} ${(plan.ftp * value).round()} W bei FTP ${plan.ftp} W. Langdistanz meist 68–78 %, '
              'Mitteldistanz 75–85 %.',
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
            semanticFormatterCallback: (value) => 'Intensität ${value.round()} Prozent der FTP',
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
                Expanded(child: Text('Rennplan', style: AppText.headline(context))),
                const SizedBox(width: LiquidSpacing.s),
                Text(
                  switch (ahead) {
                    null => 'Plan ≈ ${pacingDuration(pacing.seconds)}',
                    0 => 'genau im Plan',
                    > 0 => '${_gap(ahead)} vor dem Plan',
                    _ => '${_gap(-ahead)} hinter dem Plan',
                  },
                  key: const ValueKey('quads:rennplan-abstand'),
                  style: AppText.callout(context),
                ),
              ],
            ),
            const SizedBox(height: LiquidSpacing.xs),
            Semantics(
              container: true,
              label: 'Ziel $target Watt. Letzte 30 Sekunden ${recent ?? 'keine'} Watt.',
              excludeSemantics: true,
              child: Wrap(
                spacing: LiquidSpacing.s,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('Ziel $target W', key: const ValueKey('quads:rennplan-ziel'), style: AppText.callout(context)),
                  if (recent != null) AppChip(text: '30 s: $recent W', color: hit! ? colors.good : colors.caution),
                ],
              ),
            ),
            if (climb != null && next != null) ...[
              const SizedBox(height: LiquidSpacing.xs),
              Text(
                next.inside
                    ? 'Im Anstieg: ${climb.watts} W halten'
                    : 'Nächster Anstieg in ${GermanFormat.decimal(next.ahead / 1000)} km: ${climb.watts} W',
                style: muted,
              ),
            ],
            if (!ride.isErg)
              Padding(
                padding: const EdgeInsets.only(top: LiquidSpacing.xs),
                child: Text(
                  'Die Steigung bestimmt den Widerstand – triff die Watt mit Gang und Trittfrequenz.',
                  style: muted,
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// „1:05 min“ bzw. „12 s“.
  static String _gap(int seconds) => seconds < 60 ? '$seconds s' : '${GermanFormat.minutesSeconds(seconds)} min';
}
