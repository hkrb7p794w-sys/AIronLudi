import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';

import '../../ui/components.dart';
import '../../ui/dates.dart';
import '../../ui/platform_names.dart';
import '../../ui/sport_style.dart';
import '../../ui/tokens.dart';
import '../today/now_views.dart';

/// „Sa., 14. Nov.“ wie `Formatters.day`.
String formatDay(CalendarDay day) => dateFormat('EEE, d. MMM').format(day.referenceDate);

/// Kleine Etiketten: Quelle(n) und Intensität (Port von `FeedBadges`).
class FeedBadges extends StatelessWidget {
  const FeedBadges({super.key, required this.sources, required this.intensity, this.parallel = false});

  final List<ActivitySource> sources;
  final SessionKind? intensity;

  /// Zweitaufzeichnung eines anderen Geräts: steht im Verlauf, zählt aber nicht doppelt.
  final bool parallel;

  @override
  Widget build(BuildContext context) {
    final secondary = Theme.of(context).colorScheme.onSurfaceVariant;
    final intensity = this.intensity;
    return Wrap(
      spacing: 4,
      runSpacing: 4,
      children: [
        if (intensity != null && intensity != SessionKind.gym)
          _Badge(
            intensity.label,
            intensity == SessionKind.easy ? AppColors.of(context).good : AppColors.of(context).caution,
          ),
        for (final source in sources) _Badge(activitySourceName(source), secondary),
        if (parallel) _Badge(tr('Zweitaufzeichnung'), secondary),
      ],
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge(this.text, this.color);

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    decoration: BoxDecoration(
      color: color.withValues(alpha: AppColors.badgeTint),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Text(
      text,
      style: AppText.caption(context).copyWith(fontWeight: FontWeight.w600, color: AppColors.textOn(context, color)),
    ),
  );
}

/// Zeit in den fünf Herzfrequenzzonen als ein Balken (Port von `ZoneShareBar`).
class ZoneShareBar extends StatelessWidget {
  const ZoneShareBar({super.key, required this.shares});

  final List<double> shares;
  static const _colors = [AppPalette.grey, AppPalette.blue, AppPalette.green, AppPalette.orange, AppPalette.red];

  @override
  Widget build(BuildContext context) {
    String percent(int index) => '${(shares[index] * 100).round()}';
    return Semantics(
      label: tr('Zonen: {0}', [
        [
          for (var i = 0; i < shares.length; i++) tr('Zone {0} {1} Prozent', [i + 1, percent(i)]),
        ].join(', '),
      ]),
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 4,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(5),
            child: SizedBox(
              height: 10,
              child: Row(
                spacing: 1,
                children: [
                  for (final (index, share) in shares.indexed)
                    if (share > 0)
                      Expanded(
                        flex: (share * 1000).round().clamp(1, 1000),
                        child: ColoredBox(color: _colors[index % _colors.length]),
                      ),
                ],
              ),
            ),
          ),
          Wrap(
            spacing: 8,
            children: [
              for (var index = 0; index < shares.length; index++)
                Text(
                  'Z${index + 1} ${GermanFormat.percent(percent(index))}',
                  style: AppText.caption(context).copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Was fehlt und was das heißt – statt leerer Felder (Port von `MissingDataSection`).
class MissingDataSection extends StatelessWidget {
  const MissingDataSection({super.key, required this.notes});

  final List<String> notes;

  @override
  Widget build(BuildContext context) {
    if (notes.isEmpty) return const SizedBox.shrink();
    final secondary = Theme.of(context).colorScheme.onSurfaceVariant;
    return FormSection(
      header: tr('Fehlende Daten'),
      children: [
        for (final note in notes)
          ListTile(
            dense: true,
            leading: Icon(Icons.info_outline, color: secondary),
            title: Text(note, style: AppText.footnote(context).copyWith(color: secondary)),
          ),
      ],
    );
  }
}

/// Zeile im Verlauf: Sportart, Titel, Kernwerte, Intensität, Quellen und Bezug zum Plan (Port von `FeedRow`).
class FeedRow extends StatelessWidget {
  const FeedRow({super.key, required this.entry, this.onTap, this.extra});

  final FeedEntry entry;
  final VoidCallback? onTap;

  /// Zusätzlicher Wert hinter den Kennzahlen (z. B. „Strain 8,9“ auf „Heute“).
  final String? extra;

  static const _dateGap = 4.0;
  static const _titleStyle = TextStyle(fontWeight: FontWeight.w600);

  @override
  Widget build(BuildContext context) {
    final sport = SessionMatcher.sport(entry.sport);
    // „Anderes“ (Bouldern, Yoga, HIIT …): Symbol der feineren Sportart.
    final kind = switch (entry.activity) {
      final activity? when entry.sport == ActivitySport.other => ActivityKind.ofActivity(activity),
      _ => null,
    };
    final secondary = Theme.of(context).colorScheme.onSurfaceVariant;
    final planned = entry.planned;
    // Ab hier bliebe neben dem Datum nur noch Platz für halbe Wörter.
    final largeText = MediaQuery.textScalerOf(context).scale(10) > 14;
    final date = Text(formatDay(entry.day), style: AppText.caption(context).copyWith(color: secondary));
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            SportIcon(symbol: kind?.symbol ?? sport.symbol, color: kind?.color ?? sport.color),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 3,
                children: [
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final dateWidth = textWidth(context, formatDay(entry.day), AppText.caption(context));
                      final dateBelow =
                          largeText ||
                          widestWordWidth(context, entry.title, _titleStyle) + _dateGap + dateWidth + 1 >
                              constraints.maxWidth;
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 3,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                // Zwei Zeilen: Namen wie „Intervalle 6 × 800 m“ passen so auch bei großer Schrift.
                                child: Text(
                                  entry.title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  textScaler: dateBelow
                                      ? WholeWordsText.scalerFor(
                                          context,
                                          entry.title,
                                          _titleStyle,
                                          constraints.maxWidth,
                                        )
                                      : null,
                                  style: _titleStyle,
                                ),
                              ),
                              if (!dateBelow) ...[const SizedBox(width: _dateGap), date],
                            ],
                          ),
                          if (dateBelow) date,
                        ],
                      );
                    },
                  ),
                  if (entry.values.isNotEmpty || extra != null)
                    Text(
                      [...entry.values, ?extra].join(' · '),
                      style: AppText.caption(context).copyWith(color: secondary),
                    ),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      FeedBadges(sources: entry.sources, intensity: entry.intensity, parallel: entry.isParallel),
                      if (planned != null) SessionStatusBadge(status: planned.status),
                    ],
                  ),
                  if (planned != null)
                    Text(
                      tr('Plan: {0}{1}', [
                        planned.planned.slot.title,
                        planned.intensityNote == null ? '' : ' · ${planned.intensityNote}',
                      ]),
                      style: AppText.caption(context).copyWith(color: secondary),
                    ),
                ],
              ),
            ),
            if (onTap != null) const DisclosureChevron(),
          ],
        ),
      ),
    );
  }
}

/// Zeile einer Aktivität: Symbol, Name, Datum und Kernwerte (Port von `ActivitySummaryRow`).
class ActivitySummaryRow extends StatelessWidget {
  const ActivitySummaryRow({super.key, required this.activity, this.onTap, this.trailing});

  final GarminActivity activity;
  final VoidCallback? onTap;
  final Widget? trailing;

  static String symbol(ActivitySport sport) => switch (sport) {
    ActivitySport.run => 'figure.run',
    ActivitySport.bike => 'figure.outdoor.cycle',
    ActivitySport.swim => 'figure.pool.swim',
    ActivitySport.strength => 'dumbbell.fill',
    ActivitySport.other => 'figure.mixed.cardio',
  };

  static Color color(ActivitySport sport) => switch (sport) {
    ActivitySport.run => AppPalette.green,
    ActivitySport.bike => AppPalette.orange,
    ActivitySport.swim => AppPalette.blue,
    ActivitySport.strength => AppPalette.purple,
    ActivitySport.other => AppPalette.teal,
  };

  @override
  Widget build(BuildContext context) {
    final meters = activity.distanceMeters;
    final load = activity.trainingLoad;
    return ListTile(
      onTap: onTap,
      leading: SportIcon(symbol: symbol(activity.sport), color: color(activity.sport)),
      title: Text(
        activity.name ?? activity.typeKey ?? tr('Aktivität'),
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      subtitle: Text(
        [
          if (activity.day case final day?) formatDay(day),
          if (activity.durationSeconds case final seconds?) ActivityDetails.duration(seconds),
          if (meters != null && meters > 0) ActivityDetails.distance(meters, activity.sport),
          if (load != null) tr('Belastung {0}', [load.round()]),
        ].join('   '),
      ),
      trailing: trailing,
    );
  }
}
