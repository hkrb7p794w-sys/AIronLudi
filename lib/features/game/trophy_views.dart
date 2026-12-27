import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/providers.dart';
import '../../ui/components.dart';
import '../../ui/liquid.dart';
import '../../ui/state_views.dart';
import '../../ui/symbols.dart';
import '../../ui/tokens.dart';
import '../today/now_views.dart';

IconData trophyIcon(String symbol) => switch (symbol) {
  '5.circle.fill' || '10.circle.fill' || 'star.circle.fill' => Icons.stars,
  'bolt.fill' => Icons.bolt,
  'calendar' => Icons.calendar_month,
  'calendar.badge.checkmark' => Icons.event_available,
  'checkmark.seal' || 'checkmark.seal.fill' => Icons.verified,
  'flame' || 'flame.fill' => Icons.local_fire_department,
  'fork.knife' || 'fork.knife.circle.fill' => Icons.restaurant,
  'globe' => Icons.public,
  'house' => Icons.home,
  'medal.fill' => Icons.military_tech,
  'mountain.2' => Icons.terrain,
  'person.2' || 'person.3.fill' => Icons.groups,
  'road.lanes' => Icons.route,
  'rosette' => Icons.workspace_premium,
  'scalemass' => Icons.scale,
  'sparkles' => Icons.auto_awesome,
  'timer' => Icons.timer,
  'trophy' || 'trophy.fill' => Icons.emoji_events,
  'water.waves' => Icons.waves,
  final other => AppSymbols.of(other),
};

IconData trophyAreaIcon(TrophyArea area) => switch (area) {
  TrophyArea.running => Icons.directions_run,
  TrophyArea.cycling => Icons.directions_bike,
  TrophyArea.indoor => Icons.home,
  TrophyArea.swimming => Icons.pool,
  TrophyArea.strength => Icons.fitness_center,
  TrophyArea.mobility => Icons.accessibility_new,
  TrophyArea.variety => Icons.auto_awesome,
  TrophyArea.consistency => Icons.local_fire_department,
  TrophyArea.nutrition => Icons.restaurant,
  TrophyArea.community => Icons.groups,
};

extension TrophyTierColor on TrophyTier {
  Color get color => switch (this) {
    TrophyTier.bronze => AppPalette.trophyBronze,
    TrophyTier.silver => AppPalette.trophySilver,
    TrophyTier.gold => AppPalette.trophyGold,
    TrophyTier.platinum => AppPalette.trophyPlatinum,
  };
}

/// Medaille in der Farbe der Stufe; noch nicht erreicht: grau.
class TrophyMedal extends StatelessWidget {
  const TrophyMedal({super.key, required this.trophy, required this.earned, this.size = 44});

  final Trophy trophy;
  final bool earned;
  final double size;

  @override
  Widget build(BuildContext context) {
    final color = trophy.tier.color;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: earned ? null : muted.withValues(alpha: 0.1),
          gradient: earned
              ? LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color.lerp(color, AppPalette.onColor, 0.2)!, color],
                )
              : null,
          border: earned ? null : Border.all(color: color.withValues(alpha: 0.6), width: 1.5),
        ),
        child: Icon(
          trophyIcon(trophy.symbol),
          size: size * 0.52,
          color: earned ? AppPalette.onColor : muted.withValues(alpha: 0.6),
        ),
      ),
    );
  }
}

/// Punkte groß, darunter die Zahl je Stufe.
class TrophySummary extends StatelessWidget {
  const TrophySummary({super.key, required this.collection});

  final TrophyCollection collection;

  @override
  Widget build(BuildContext context) {
    final secondary = Theme.of(context).colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.all(16),
      child: MergeSemantics(
        child: Column(
          spacing: 12,
          children: [
            Column(
              children: [
                Text(GermanFormat.grouped(collection.points), style: LiquidText.kpi(context)),
                Text(tr('Trophäenpunkte'), style: AppText.footnote(context).copyWith(color: secondary)),
              ],
            ),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 20,
              runSpacing: 8,
              children: [
                for (final tier in TrophyTier.values.reversed)
                  Semantics(
                    label: '${tier.label}: ${collection.count(tier)}',
                    excludeSemantics: true,
                    child: Column(
                      spacing: 2,
                      children: [
                        Icon(Icons.emoji_events, color: tier.color, size: 28),
                        Text('${collection.count(tier)}', style: AppText.headline(context)),
                        Text(tier.label, style: AppText.caption(context).copyWith(color: secondary)),
                      ],
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Eine Trophäe: Medaille, Name, Bedingung, darunter Datum bzw. Fortschritt.
class TrophyRow extends StatelessWidget {
  const TrophyRow({super.key, required this.trophy, required this.collection, this.progress, this.mine});

  final Trophy trophy;
  final TrophyCollection collection;

  /// Nur bei den eigenen Trophäen; Freunde zeigen keinen Fortschritt.
  final TrophyProgress? progress;

  /// Eigener Stand zum Vergleich, wenn [collection] einer befreundeten Person gehört.
  final TrophyCollection? mine;

  @override
  Widget build(BuildContext context) {
    final secondary = Theme.of(context).colorScheme.onSurfaceVariant;
    final caption = AppText.footnote(context).copyWith(color: secondary);
    final day = collection.day(trophy);
    final own = mine?.day(trophy);
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          spacing: 14,
          children: [
            TrophyMedal(trophy: trophy, earned: day != null),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 3,
                children: [
                  WholeWordsText(trophy.title, style: AppText.headline(context)),
                  Text(trophy.detail, style: caption),
                  if (day != null)
                    Text(tr('Erreicht am {0}', [GermanFormat.date(day)]), style: caption)
                  else if (progress case final progress?) ...[
                    LiquidProgressBar(value: collection.fraction(trophy, progress), color: trophy.tier.color),
                    Text(collection.progressText(trophy, progress), style: caption),
                  ] else
                    Text(tr('Noch nicht erreicht'), style: caption),
                  if (mine != null)
                    Text(own == null ? tr('Du: noch nicht') : tr('Du: {0}', [GermanFormat.date(own)]), style: caption),
                ],
              ),
            ),
            Semantics(
              label: tr('{0}, {1} Punkte', [trophy.tier.label, trophy.points]),
              excludeSemantics: true,
              child: Text('${trophy.points}', style: AppText.headline(context).copyWith(color: secondary)),
            ),
          ],
        ),
      ),
    );
  }
}

/// Alle Trophäen nach Disziplin: die eigenen oder mit [username] die einer befreundeten Person im Vergleich.
class TrophyScreen extends ConsumerStatefulWidget {
  const TrophyScreen({super.key, this.username});

  final String? username;

  @override
  ConsumerState<TrophyScreen> createState() => _TrophyScreenState();
}

class _TrophyScreenState extends ConsumerState<TrophyScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || widget.username != null) return;
      final service = ref.read(trophyServiceProvider)..clearNews();
      unawaited(service.refresh());
    });
  }

  @override
  Widget build(BuildContext context) {
    final service = ref.watch(trophyServiceProvider);
    final person = widget.username == null ? null : service.friend(widget.username!);
    final collection = person?.collection ?? (widget.username == null ? service.collection : TrophyCollection.empty);
    final secondary = Theme.of(context).colorScheme.onSurfaceVariant;
    final own = widget.username == null;
    final next = [
      for (final trophy in TrophyCatalog.all)
        if (!collection.has(trophy) && collection.fraction(trophy, service.progress) > 0) trophy,
    ]..sort((a, b) => collection.fraction(b, service.progress).compareTo(collection.fraction(a, service.progress)));
    return Scaffold(
      appBar: AppBar(title: Text(own ? tr('Trophäen') : tr('Trophäen von {0}', [person?.displayName ?? '']))),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          FormSection(children: [TrophySummary(collection: collection)]),
          if (own && !service.isReady && collection.earned.isEmpty)
            FormSection(children: [LoadingNotice(text: tr('Dein bisheriges Training wird ausgewertet …'))])
          else if (own && next.isNotEmpty)
            FormSection(
              header: tr('Fast geschafft'),
              children: [
                for (final trophy in next.take(3))
                  TrophyRow(trophy: trophy, collection: collection, progress: service.progress),
              ],
            ),
          FormSection(
            header: tr('Disziplinen'),
            footer: own
                ? tr(
                    'Bronze zählt 10 Punkte, Silber 25, Gold 50 und Platin 100. Platin gibt es, wenn alle anderen '
                    'Trophäen der Disziplin erreicht sind. Gezählt wird, was du insgesamt geschafft hast – nie mehr '
                    'Training pro Woche und nie weniger Essen.',
                  )
                : null,
            children: [
              for (final area in TrophyArea.values)
                _AreaRow(
                  area: area,
                  collection: collection,
                  mine: own ? null : service.collection,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => TrophyAreaScreen(area: area, username: widget.username),
                    ),
                  ),
                ),
            ],
          ),
          if (own && service.isAvailable)
            FormSection(
              footer: tr(
                'Freunde sehen, welche Trophäen du wann erreicht hast, auch die für das Ernährungstagebuch – aber keine '
                'einzelnen Trainings oder Mahlzeiten.',
              ),
              children: [
                SwitchListTile.adaptive(
                  title: Text(tr('Für Freunde sichtbar')),
                  value: service.isVisible,
                  onChanged: (on) => unawaited(service.setVisible(on)),
                ),
              ],
            ),
          if (own && !service.isAvailable)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
              child: Text(
                tr('Mit einem Konto könnt ihr eure Trophäen unter Freunden vergleichen.'),
                style: AppText.footnote(context).copyWith(color: secondary),
              ),
            ),
        ],
      ),
    );
  }
}

class _AreaRow extends StatelessWidget {
  const _AreaRow({required this.area, required this.collection, required this.mine, required this.onTap});

  final TrophyArea area;
  final TrophyCollection collection;
  final TrophyCollection? mine;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final secondary = Theme.of(context).colorScheme.onSurfaceVariant;
    final trophies = TrophyCatalog.of(area);
    final earned = trophies.where(collection.has).length;
    final complete = earned == trophies.length;
    return MergeSemantics(
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
          child: Row(
            spacing: 14,
            children: [
              Icon(trophyAreaIcon(area), color: complete ? AppPalette.trophyPlatinum : secondary),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 6,
                  children: [
                    Text(area.label, style: AppText.body(context)),
                    LiquidProgressBar(
                      value: earned / trophies.length,
                      color: complete ? AppPalette.trophyPlatinum : null,
                    ),
                    Text(
                      [
                        tr('{0} von {1}', [earned, trophies.length]),
                        if (mine case final mine?) tr('du {0}', [trophies.where(mine.has).length]),
                      ].join(' · '),
                      style: AppText.footnote(context).copyWith(color: secondary),
                    ),
                  ],
                ),
              ),
              const DisclosureChevron(),
            ],
          ),
        ),
      ),
    );
  }
}

/// Trophäen einer Disziplin.
class TrophyAreaScreen extends ConsumerWidget {
  const TrophyAreaScreen({super.key, required this.area, this.username});

  final TrophyArea area;
  final String? username;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final service = ref.watch(trophyServiceProvider);
    final friend = username == null ? null : service.friend(username!)?.collection ?? TrophyCollection.empty;
    return Scaffold(
      appBar: AppBar(title: Text(area.label)),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          FormSection(
            children: [
              for (final trophy in TrophyCatalog.of(area))
                TrophyRow(
                  trophy: trophy,
                  collection: friend ?? service.collection,
                  progress: friend == null ? service.progress : null,
                  mine: friend == null ? null : service.collection,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Zeile „Trophäen“ mit Punkten, öffnet alle.
class TrophyEntryTile extends ConsumerWidget {
  const TrophyEntryTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final collection = ref.watch(trophyServiceProvider).collection;
    return ListTile(
      leading: const Icon(Icons.emoji_events_outlined),
      title: Text(tr('Trophäen')),
      subtitle: Text(
        tr('{0} von {1} · {2} Punkte', [
          collection.trophies.length,
          TrophyCatalog.all.length,
          GermanFormat.grouped(collection.points),
        ]),
      ),
      trailing: const DisclosureChevron(),
      onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const TrophyScreen())),
    );
  }
}

/// „Wettkampf“: eigene Trophäen und der Vergleich nach Punkten.
class TrophyBoardSection extends ConsumerWidget {
  const TrophyBoardSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final service = ref.watch(trophyServiceProvider);
    final secondary = Theme.of(context).colorScheme.onSurfaceVariant;
    final rows = [
      (username: null, name: tr('Du'), collection: service.collection),
      for (final person in service.friends)
        (username: person.username, name: person.displayName, collection: person.collection),
    ]..sort((a, b) => b.collection.points.compareTo(a.collection.points));
    return FormSection(
      header: tr('Trophäen'),
      footer: service.friends.isEmpty
          ? tr('Sobald Freunde die neue Version nutzen, stehen ihre Trophäen hier.')
          : tr('Tippe auf jemanden, um eure Trophäen zu vergleichen.'),
      children: [
        for (final row in rows)
          ListTile(
            leading: Icon(
              Icons.emoji_events,
              color: row.username == null ? Theme.of(context).colorScheme.primary : secondary,
            ),
            title: Text(row.name, style: const TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text(tr('{0} Trophäen', [row.collection.trophies.length])),
            trailing: Text(GermanFormat.grouped(row.collection.points), style: AppText.headline(context)),
            onTap: () =>
                Navigator.of(context)
                    .push(MaterialPageRoute<void>(builder: (_) => TrophyScreen(username: row.username))),
          ),
        if (service.lastError case final error?)
          ErrorNotice(
            title: tr('Trophäen deiner Freunde nicht geladen'),
            message: error,
            onRetry: () => unawaited(service.loadFriends()),
          ),
      ],
    );
  }
}

/// Profil einer befreundeten Person: Punkte, Stufen und die letzten drei Trophäen.
class PersonTrophies extends ConsumerWidget {
  const PersonTrophies({super.key, required this.username});

  final String username;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final service = ref.watch(trophyServiceProvider);
    final person = service.friend(username);
    if (person == null) return const SizedBox.shrink();
    return FormSection(
      header: tr('Trophäen'),
      children: [
        TrophySummary(collection: person.collection),
        for (final trophy in person.collection.trophies.take(3))
          ListTile(
            leading: TrophyMedal(trophy: trophy, earned: true, size: 32),
            title: Text(trophy.title),
            subtitle: Text('${trophy.detail} · ${shortDate(person.collection.day(trophy)!)}'),
          ),
        ListTile(
          title: Text(tr('Mit deinen vergleichen')),
          trailing: const DisclosureChevron(),
          onTap: () =>
              Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => TrophyScreen(username: username))),
        ),
      ],
    );
  }
}

/// „Heute“: neue Trophäe, mehrere auf einmal oder beim ersten Mal der Stand aus dem bisherigen Training. Eine Karte statt
/// einer Einblendung, damit beim Trainieren nie etwas über den Knöpfen liegt.
class TrophyNewsSection extends ConsumerWidget {
  const TrophyNewsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final service = ref.watch(trophyServiceProvider);
    final news = service.news;
    if (news == null) return const SizedBox.shrink();
    final best = news.trophies.reduce((a, b) => b.points > a.points ? b : a);
    final name = '${best.tier.label}: ${best.title}';
    final (title, text) = switch (news.trophies.length) {
      final count when news.first && count > 1 => (
        tr('{0} Trophäen', [count]),
        tr('Schon erreicht mit deinem bisherigen Training.'),
      ),
      1 => (name, best.detail),
      final count => (tr('{0} neue Trophäen', [count]), tr('Darunter {0}', [name])),
    };
    return FormSection(
      header: tr('Trophäe erreicht'),
      children: [
        ListTile(
          key: const ValueKey('heute:trophaee'),
          leading: TrophyMedal(trophy: best, earned: true, size: 40),
          title: Text(title),
          subtitle: Text(text, style: AppText.footnote(context).copyWith(color: AppColors.muted(context))),
          trailing: IconButton(tooltip: tr('Schließen'), icon: const Icon(Icons.close), onPressed: service.clearNews),
          onTap: () async {
            // Gleich lesen: Nach dem Ansehen ist diese Karte weg.
            final review = ref.read(reviewServiceProvider);
            await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const TrophyScreen()));
            await review.succeeded(ReviewMoment.trophy);
          },
        ),
      ],
    );
  }
}
