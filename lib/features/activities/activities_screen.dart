import 'dart:async';

import 'package:coach_core/coach_core.dart' hide Badge;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/deep_links.dart';
import '../../app/training_data_reload.dart';
import '../../data/repositories/gym_repository.dart';
import '../../data/settings/coach_settings.dart';
import '../../data/settings/settings_store.dart';
import '../../data/storage.dart';
import '../../services/providers.dart';
import '../../services/social/social_service.dart';
import '../../ui/components.dart';
import '../../ui/large_title.dart';
import '../../ui/liquid.dart';
import '../../ui/sport_style.dart';
import '../../ui/state_views.dart';
import '../../ui/symbols.dart';
import '../gym/gym_screen.dart';
import '../health/body_battery_screen.dart';
import '../health/health_screen.dart';
import '../social/social_views.dart';
import '../today/today_controller.dart';
import '../training/sleep_coach_screen.dart';
import '../training/training_screen.dart';
import 'activity_detail_screen.dart';
import 'activity_parts.dart';

enum ActivitiesScope {
  all('Alle'),
  mine('Meine'),
  friends('Freunde');

  const ActivitiesScope(this.label);

  final String label;
}

/// Reiter „Aktivitäten“: eigene Trainings und die Beiträge der Freunde in einer Liste, neueste oben. „Meine“ ist der
/// vollständige eigene Verlauf mit Suche und Filter, „Freunde“ nur deren Beiträge (Port von `ActivitiesView`).
class ActivitiesScreen extends ConsumerStatefulWidget {
  const ActivitiesScreen({super.key, this.initialScope = ActivitiesScope.all});

  /// „Alle Aktivitäten“ aus der Wochenübersicht öffnet direkt „Meine“.
  final ActivitiesScope initialScope;

  /// So viele eigene Trainings stehen höchstens unter „Alle“; der ganze Verlauf steht unter „Meine“.
  static const ownLimit = 300;

  /// Zählt, wie oft der Feed neu gerechnet wurde (Test: nicht bei jedem Tastendruck).
  @visibleForTesting
  static int debugFeedBuilds = 0;

  /// So viele Wochen bekommen den Bezug zum Plan (ältere ohne, damit die Liste schnell bleibt).
  static const plannedWeeks = 6;

  @override
  ConsumerState<ActivitiesScreen> createState() => _ActivitiesScreenState();
}

class _ActivitiesScreenState extends ConsumerState<ActivitiesScreen>
    with PendingRouteHandler<ActivitiesScreen>, TrainingDataReload<ActivitiesScreen> {
  /// Neue Aktivität, Tageswerte oder Gym-Einheit in der Datenbank (gleich aus welcher Quelle): neu laden.
  @override
  Future<void> reloadTrainingData() => _reload();

  @override
  Set<AppRoute> get handledRoutes => const {AppRoute.health, AppRoute.sleep, AppRoute.bodyBattery};

  @override
  void handlePendingRoute(PendingRoute pending) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => switch (pending.route) {
        AppRoute.sleep => const SleepCoachScreen(),
        AppRoute.bodyBattery => const BodyBatteryScreen(),
        _ => const HealthScreen(),
      },
    ),
  );

  late ActivitiesScope _scope = widget.initialScope;
  List<GarminActivity> _activities = const [];
  List<StoredGymSession> _gym = const [];
  FeedFilter _filter = const FeedFilter();
  bool _searching = false;

  @override
  void initState() {
    super.initState();
    unawaited(_reload());
    unawaited(_refreshSocial());
  }

  Future<void> _reload() async {
    final results = await (ref.read(activityRepositoryProvider).all(), ref.read(gymRepositoryProvider).all()).wait;
    if (!mounted) return;
    setState(() {
      _feedCache = null;
      _activities = [...results.$1]..sort((a, b) => (b.startLocal ?? '').compareTo(a.startLocal ?? ''));
      _gym = [...results.$2]..sort((a, b) => b.session.start.compareTo(a.session.start));
    });
  }

  Future<void> _refreshSocial() async {
    await ref.read(socialServiceProvider).refresh();
    await ref.read(socialAutoShareProvider).run(isDemo: ref.read(appModelProvider).isDemo);
  }

  Future<void> _refresh() async {
    await ref.read(appModelProvider).syncNow();
    await _refreshSocial();
    await _reload();
  }

  void _openFriends() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => const FriendsScreen(initialPage: FriendsPage.friends),
    ),
  );

  Future<void> _open(FeedEntry entry) async {
    final activity = entry.activity;
    final gym = entry.gym;
    Widget? screen;
    if (activity != null) {
      screen = ActivityDetailScreen(activity: activity);
    } else if (gym != null) {
      final record = _gym.where((record) => record.session.id == gym.id).firstOrNull;
      if (record != null) screen = SessionDetailScreen(record: record);
    }
    if (screen == null) return;
    final page = screen;
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
    await _reload();
  }

  /// Feed (mit Plan-Bezug der letzten Wochen) nur bei neuen Daten, geänderten Einstellungen oder neuem Tag neu
  /// rechnen – nicht bei jedem Neuaufbau, etwa bei jedem Tastendruck in der Suche.
  ({CalendarDay day, List<FeedEntry> entries})? _feedCache;

  /// Gefiltert und nach Wochen gruppiert, solange Feed und Filter gleich bleiben.
  ({List<FeedEntry> feed, FeedFilter filter, List<FeedEntry> entries, List<FeedWeek> weeks})? _weeksCache;

  List<FeedEntry> _feed(CoachSettings settings) {
    final today = CalendarDay.today();
    if (_feedCache case (:final day, :final entries) when day == today) return entries;
    final entries = _computeFeed(settings, today);
    _feedCache = (day: today, entries: entries);
    return entries;
  }

  List<FeedEntry> _computeFeed(CoachSettings settings, CalendarDay today) {
    ActivitiesScreen.debugFeedBuilds++;
    final sessions = [for (final record in _gym) record.session];
    final results = <SessionResult>[];
    if (settings.profile.mode == ProfileMode.personal) {
      final gymDays = [for (final session in sessions) session.day];
      for (var week = 0; week < ActivitiesScreen.plannedWeeks; week++) {
        results.addAll(
          TodayController.sessionWeek(
            settings: settings,
            activities: _activities,
            gymDays: gymDays,
            today: today,
            weekOf: today.adding(-7 * week),
          ).results,
        );
      }
    }
    return ActivityFeed.entries(
      activities: _activities,
      gym: [for (final session in sessions) GymItem.fromSession(session)],
      results: results,
    );
  }

  @override
  Widget build(BuildContext context) {
    listenPendingRoutes();
    ref.listen(appModelProvider.select((model) => model.lastSync), (_, _) => unawaited(_reload()));
    // Profil, Plan oder Anpassungen geändert: Plan-Bezug neu rechnen.
    ref.listen(coachSettingsProvider, (_, _) => _feedCache = null);
    final settings = ref.watch(coachSettingsProvider);
    final social = ref.watch(socialServiceProvider);
    final incoming = social.incomingCount;
    final autoShare = ref.read(socialAutoShareProvider);
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: incoming > 0 ? 'Freunde, $incoming neue Anfragen' : 'Freunde',
          icon: Badge(
            isLabelVisible: incoming > 0,
            label: Text('$incoming'),
            child: Icon(incoming > 0 ? Icons.people : Icons.people_outline),
          ),
          onPressed: _openFriends,
        ),
        title: _searching && _scope == ActivitiesScope.mine
            ? TextField(
                autofocus: true,
                decoration: const InputDecoration(hintText: 'Name, Sportart, Wert', border: InputBorder.none),
                onChanged: (text) => setState(() => _filter = _copy(_filter, search: text)),
              )
            : const CollapsingTitle(child: Text('Verlauf')),
        actions: [
          // Auswertungen (früher im Reiter Training): Gesundheit, Erholung, Trends, Schlaf, Form, Wochenbericht.
          IconButton(
            tooltip: 'Auswertungen',
            icon: const Icon(Icons.insights_outlined),
            onPressed: () => Navigator.of(context)
                .push(MaterialPageRoute<void>(builder: (_) => const TrainingScreen(section: TrainingSection.history))),
          ),
          if (_scope == ActivitiesScope.mine) ...[
            IconButton(
              tooltip: _searching ? 'Suche schließen' : 'Suchen',
              icon: Icon(_searching ? Icons.close : Icons.search),
              onPressed: () => setState(() {
                _searching = !_searching;
                if (!_searching) _filter = _copy(_filter, search: '');
              }),
            ),
            _FilterMenu(filter: _filter, onChanged: (filter) => setState(() => _filter = filter)),
          ] else if (social.isAvailable)
            PopupMenuButton<void>(
              tooltip: 'Teilen',
              icon: Icon(autoShare.isEnabled ? Icons.wifi_tethering : Icons.more_horiz),
              itemBuilder: (_) => [
                CheckedPopupMenuItem(
                  checked: autoShare.isEnabled,
                  onTap: () async {
                    await autoShare.setEnabled(!autoShare.isEnabled);
                    setState(() {});
                    await autoShare.run(isDemo: ref.read(appModelProvider).isDemo);
                  },
                  child: const Text('Trainings automatisch teilen'),
                ),
                CheckedPopupMenuItem(
                  checked: social.sharesDetails,
                  onTap: () => social.setSharesDetails(!social.sharesDetails),
                  child: const Text('Alle Werte teilen'),
                ),
                PopupMenuItem(
                  enabled: false,
                  child: Text(
                    social.sharesDetails
                        ? 'Freunde sehen deine Trainings wie du – mit Puls, Kalorien, Verlauf und Karte (ohne Start und '
                              'Ziel). Gewicht, HRV und Schlaf bleiben auf deinem Gerät.'
                        : 'Nur Eckdaten: Puls, Kalorien, Verlauf, Karte, Gewicht und Schlaf bleiben auf deinem Gerät.',
                  ),
                ),
              ],
            ),
          const SizedBox(width: 8),
        ],
      ),
      body: Column(
        children: [
          if (!_searching) const LargeTitleHeader('Verlauf', collapsible: true),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: SizedBox(
              width: double.infinity,
              child: SegmentedButton<ActivitiesScope>(
                segments: [
                  for (final scope in ActivitiesScope.values) ButtonSegment(value: scope, label: Text(scope.label)),
                ],
                selected: {_scope},
                showSelectedIcon: false,
                onSelectionChanged: (selection) => setState(() => _scope = selection.first),
              ),
            ),
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _refresh,
              child: switch (_scope) {
                ActivitiesScope.mine => _mine(settings),
                ActivitiesScope.all => _timeline(social, friendsOnly: false),
                ActivitiesScope.friends => _timeline(social, friendsOnly: true),
              },
            ),
          ),
        ],
      ),
    );
  }

  static FeedFilter _copy(
    FeedFilter filter, {
    TrainingSport? sport,
    bool clearSport = false,
    bool? onlyPlanned,
    bool? onlyHard,
    FeedPeriod? period,
    String? search,
  }) => FeedFilter(
    sport: clearSport ? null : (sport ?? filter.sport),
    onlyPlanned: onlyPlanned ?? filter.onlyPlanned,
    onlyHard: onlyHard ?? filter.onlyHard,
    period: period ?? filter.period,
    search: search ?? filter.search,
  );

  (List<FeedEntry>, List<FeedWeek>) _filtered(List<FeedEntry> all) {
    if (_weeksCache case (:final feed, :final filter, :final entries, :final weeks)
        when identical(feed, all) && identical(filter, _filter)) {
      return (entries, weeks);
    }
    final entries = _filter.apply(all, today: CalendarDay.today());
    // Nach Wochen mit Anzahl und Dauer (Roast Stufe 4 / PR 21; vorher nach Monaten).
    final weeks = FeedWeek.group(entries);
    _weeksCache = (feed: all, filter: _filter, entries: entries, weeks: weeks);
    return (entries, weeks);
  }

  Widget _mine(CoachSettings settings) {
    final all = _feed(settings);
    final (entries, weeks) = _filtered(all);
    final secondary = Theme.of(context).colorScheme.onSurfaceVariant;
    // Wochen erst beim Hineinscrollen bauen: mit „Jahr“ oder „Alles“ sind das schnell Tausende Zeilen.
    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverToBoxAdapter(
          child: FormSection(
            footer: _filter.narrows || _filter.search.isNotEmpty
                ? '${entries.length} von ${all.length} Aktivitäten · Filter oben rechts'
                      '${_filter.onlyPlanned ? ' · Plan-Bezug der letzten ${ActivitiesScreen.plannedWeeks} Wochen' : ''}'
                : null,
            children: [
              Padding(
                padding: const EdgeInsets.all(8),
                child: SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<FeedPeriod>(
                    segments: [
                      for (final period in FeedPeriod.values)
                        ButtonSegment(
                          value: period,
                          label: FittedBox(child: Text(period.label)),
                        ),
                    ],
                    selected: {_filter.period},
                    showSelectedIcon: false,
                    onSelectionChanged: (selection) =>
                        setState(() => _filter = _copy(_filter, period: selection.first)),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (all.isEmpty)
          SliverToBoxAdapter(
            child: _Empty(
              title: 'Noch keine Aktivitäten',
              text: 'Ziehe unter „Heute“ nach unten, um deine Daten abzurufen, oder trage ein Training nach.',
              color: secondary,
            ),
          )
        else if (entries.isEmpty)
          SliverToBoxAdapter(
            child: _Empty(
              title: 'Keine Treffer',
              text: _filter.search.isEmpty
                  ? 'Kein Training passt zum Filter.'
                  : 'Nichts gefunden für „${_filter.search}“.',
              color: secondary,
            ),
          ),
        SliverPadding(
          padding: const EdgeInsets.only(bottom: 32),
          sliver: SliverList.builder(
            itemCount: weeks.length,
            itemBuilder: (context, index) => FormSection(
              header: weeks[index].header,
              children: [
                for (final entry in weeks[index].entries)
                  FeedRow(entry: entry, onTap: entry.activity != null || entry.gym != null ? () => _open(entry) : null),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// Mit Freunden, aber ohne „Automatisch teilen“: Die eigenen Trainings erscheinen bei niemandem. Ohne Hinweis wirkt
  /// das wie ein Fehler („Er sieht meine, ich seine nicht“).
  bool _showsShareHint(SocialService social) =>
      social.isAvailable &&
      !ref.read(socialAutoShareProvider).isEnabled &&
      !ref.read(settingsStoreProvider).boolValue(SettingsKeys.socialAutoShareHintDismissed) &&
      (social.friends.friends.isNotEmpty || social.feed.any((post) => !post.mine));

  Widget _shareHint() => FormSection(
    children: [
      ListTile(
        leading: const Icon(Icons.visibility_off_outlined),
        title: const Text('Freunde sehen deine Trainings nicht', style: TextStyle(fontWeight: FontWeight.w600)),
        subtitle: const Text(
          'Bei Freunden erscheint nur, was du teilst. Mit „Automatisch teilen“ kommen neue Trainings von selbst dazu – '
          'mit allen Werten wie bei dir; Gewicht, HRV und Schlaf bleiben privat.',
        ),
      ),
      ListTile(
        title: const Text('Automatisch teilen'),
        textColor: Theme.of(context).colorScheme.primary,
        onTap: () async {
          await ref.read(socialAutoShareProvider).setEnabled(true);
          if (mounted) setState(() {});
          await ref.read(socialAutoShareProvider).run(isDemo: ref.read(appModelProvider).isDemo);
        },
      ),
      ListTile(
        title: const Text('Nicht jetzt'),
        textColor: Theme.of(context).colorScheme.primary,
        onTap: () async {
          await ref.read(settingsStoreProvider).setBool(SettingsKeys.socialAutoShareHintDismissed, true);
          if (mounted) setState(() {});
        },
      ),
    ],
  );

  Widget _timeline(SocialService social, {required bool friendsOnly}) {
    final List<TimelineItem> items;
    if (friendsOnly) {
      items = SocialTimeline.merge(
        entries: const [],
        posts: [
          for (final post in social.feed)
            if (!post.mine) post,
        ],
        shared: const {},
      );
    } else {
      final entries = ActivityFeed.entries(
        activities: _activities.take(ActivitiesScreen.ownLimit).toList(),
        gym: [for (final record in _gym.take(ActivitiesScreen.ownLimit)) GymItem.fromSession(record.session)],
      );
      final oldest = social.isAvailable && social.hasMore ? social.feed.lastOrNull?.date : null;
      items = SocialTimeline.merge(
        entries: entries,
        posts: social.isAvailable ? social.feed : const [],
        shared: SharedPostStore(ref.read(settingsStoreProvider)).load(),
        oldest: oldest,
      );
    }
    final secondary = Theme.of(context).colorScheme.onSurfaceVariant;
    return NotificationListener<ScrollEndNotification>(
      onNotification: (notification) {
        if (notification.metrics.extentAfter < 300) unawaited(social.loadMore());
        return false;
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          // Werbung für Freunde nur im Filter „Freunde“, nicht über den eigenen Aktivitäten.
          if (!social.isAvailable && friendsOnly)
            FormSection(
              children: [
                ListTile(
                  leading: const Icon(Icons.people_outline),
                  title: const Text('Mit Freunden wird daraus ein Feed', style: TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: const Text(
                    'Mit einem Konto siehst du hier auch die Trainings deiner Freunde und kannst reagieren.',
                  ),
                ),
                ListTile(
                  title: const Text('Konto und Freunde'),
                  textColor: Theme.of(context).colorScheme.primary,
                  onTap: _openFriends,
                ),
              ],
            )
          else if (social.lastError case final error?)
            FormSection(
              children: [
                ErrorNotice(
                  title: 'Trainings deiner Freunde nicht geladen',
                  message: error,
                  busy: social.isLoading,
                  onRetry: () => unawaited(_refreshSocial()),
                ),
              ],
            ),
          if (_showsShareHint(social)) _shareHint(),
          if (items.isEmpty && !social.isLoading)
            _Empty(
              title: friendsOnly ? 'Noch nichts von Freunden' : 'Noch keine Aktivitäten',
              text: friendsOnly
                  ? 'Hier erscheint, was deine Freunde teilen. Freunde findest du über den Benutzernamen.'
                  : 'Deine Trainings von Uhr und Gym erscheinen hier, dazu alles, was deine Freunde teilen.',
              color: secondary,
            ),
          for (final (index, item) in items.indexed) ...[
            // Wochen-Zwischenüberschrift (Roast Stufe 4 / PR 21).
            if (index == 0 || _monday(items[index - 1].date) != _monday(item.date))
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                child: Text(
                  FeedWeek.timelineHeader(_monday(item.date), items).toUpperCase(),
                  style: LiquidText.sectionHeader(context),
                ),
              ),
            if (item.entry case final entry?) ...[
              FeedRow(entry: entry, onTap: entry.activity != null || entry.gym != null ? () => _open(entry) : null),
              // Eigener geteilter Beitrag: nur eine dezente Zeile, wenn Freunde reagiert oder kommentiert haben.
              if (item.post case final post?)
                Padding(
                  padding: const EdgeInsets.fromLTRB(60, 0, 8, 4),
                  child: ReactionSummary(post: post),
                ),
              const Divider(height: 1, indent: 60),
            ] else if (item.post case final post?) ...[
              InkWell(
                onTap: () =>
                    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PostDetailScreen(post: post))),
                child: PostCard(post: post, compact: true),
              ),
              const Divider(height: 1),
            ],
          ],
          if (social.isLoading)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Center(child: CircularProgressIndicator()),
            ),
        ],
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.title, required this.text, required this.color});

  final String title;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(32, 48, 32, 16),
    child: Column(
      spacing: 8,
      children: [
        Icon(Icons.directions_run, size: 44, color: color),
        Text(title, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
        Text(
          text,
          textAlign: TextAlign.center,
          style: TextStyle(color: color),
        ),
      ],
    ),
  );
}

/// Filter: Sportart, nur Plan-Einheiten, nur harte Einheiten, zurücksetzen.
class _FilterMenu extends StatelessWidget {
  const _FilterMenu({required this.filter, required this.onChanged});

  final FeedFilter filter;
  final ValueChanged<FeedFilter> onChanged;

  @override
  Widget build(BuildContext context) => PopupMenuButton<VoidCallback>(
    tooltip: 'Filter',
    icon: Icon(filter.narrows ? Icons.filter_alt : Icons.filter_alt_outlined),
    onSelected: (action) => action(),
    itemBuilder: (_) => [
      CheckedPopupMenuItem(
        checked: filter.sport == null,
        value: () => onChanged(_ActivitiesScreenState._copy(filter, clearSport: true)),
        child: const Text('Alle Sportarten'),
      ),
      for (final sport in TrainingSport.values)
        CheckedPopupMenuItem(
          checked: filter.sport == sport,
          value: () => onChanged(_ActivitiesScreenState._copy(filter, sport: sport)),
          child: Row(
            spacing: 8,
            children: [
              Icon(AppSymbols.of(sport.symbol), size: 18, color: sport.color),
              Text(sport.label),
            ],
          ),
        ),
      const PopupMenuDivider(),
      CheckedPopupMenuItem(
        checked: filter.onlyPlanned,
        value: () => onChanged(_ActivitiesScreenState._copy(filter, onlyPlanned: !filter.onlyPlanned)),
        child: const Text('Nur Plan-Einheiten'),
      ),
      CheckedPopupMenuItem(
        checked: filter.onlyHard,
        value: () => onChanged(_ActivitiesScreenState._copy(filter, onlyHard: !filter.onlyHard)),
        child: const Text('Nur harte Einheiten'),
      ),
      if (filter.narrows)
        PopupMenuItem(
          value: () => onChanged(FeedFilter(period: filter.period, search: filter.search)),
          child: const Text('Filter zurücksetzen'),
        ),
    ],
  );
}

/// Montag der Woche eines Zeitpunkts (lokal).
CalendarDay _monday(DateTime date) {
  final day = CalendarDay.fromDate(date.toLocal());
  return day.adding(-day.weekdayIndex);
}
