import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/repositories/gym_repository.dart';
import '../../data/storage.dart';
import '../../services/ai/ai_client.dart';
import '../../services/providers.dart';
import '../../services/social/game_service.dart';
import '../../services/social/trophy_service.dart';
import '../../ui/components.dart';
import '../../ui/liquid.dart';
import '../../ui/state_views.dart';
import '../../ui/tokens.dart';
import '../motivation/motivation_views.dart';
import '../social/social_views.dart';
import '../today/now_views.dart';
import '../today/today_controller.dart';
import 'trophy_views.dart';

/// Begleiter und Rangliste unter „Heute“ (Port von `MotivationSections`).
class MotivationSections extends ConsumerWidget {
  const MotivationSections({
    super.key,
    required this.snapshot,
    required this.activities,
    required this.gym,
    this.gymDays,
    this.showsCompanion = true,
    this.showsLeague = true,
  });

  /// Tage mit Krafteinheiten, wenn keine Einheiten übergeben werden (Wochenübersicht).
  final Set<CalendarDay>? gymDays;

  final TodaySnapshot snapshot;
  final List<GarminActivity> activities;
  final List<StoredGymSession> gym;
  final bool showsCompanion;
  final bool showsLeague;

  List<String> _plannedToday(WidgetRef ref, CalendarDay today) {
    final settings = ref.read(coachSettingsProvider);
    if (settings.profile.mode == ProfileMode.personal) {
      return [for (final slot in settings.schedule(today).slots(Weekday.of(today))) slot.title];
    }
    return [
      for (final item in snapshot.today?.items ?? const <TodayPlanItem>[])
        if (item.sport != TodayPlanSport.rest && !item.done) item.title,
    ];
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(coachSettingsProvider);
    final today = snapshot.plan.today;
    final days = TrophyService.trainingDays(
      settings,
      activities,
      gymDays ?? {for (final record in gym) record.session.day},
    );
    final summary = ref.read(appModelProvider).motivation(days, today: today);
    final companion = settings.companion;
    return Column(
      children: [
        if (showsCompanion && companion.isActive)
          CompanionSection(
            companion: companion,
            message: CompanionVoice.message(
              CompanionContext(
                plannedToday: _plannedToday(ref, today),
                trainedToday: days.contains(today),
                recovery: snapshot.recovery?.level,
                week: summary.week,
                missedYesterday: summary.missedYesterday(today),
              ),
              companion: companion,
              day: today,
            ),
          ),
        // Serie, Stufe und nächste Trophäe (auf „Heute“); meldet den Stand an die Freundes-Rangliste.
        if (showsCompanion)
          GameSection(summary: summary, activities: activities, gym: gym, trainingDays: days, today: today),
        if (showsLeague && settings.league.isJoined) LeagueSection(summary: summary),
      ],
    );
  }
}

/// „Heute“: Tages-Serie, Stufe und nächste Trophäe; meldet den Stand an die Freundes-Rangliste (Port von
/// `GameSection`).
class GameSection extends ConsumerStatefulWidget {
  const GameSection({
    super.key,
    required this.summary,
    required this.activities,
    required this.gym,
    required this.trainingDays,
    required this.today,
  });

  final MotivationSummary summary;
  final List<GarminActivity> activities;
  final List<StoredGymSession> gym;
  final Set<CalendarDay> trainingDays;
  final CalendarDay today;

  @override
  ConsumerState<GameSection> createState() => _GameSectionState();
}

class _GameSectionState extends ConsumerState<GameSection> {
  Set<CalendarDay> _mealDays = const {};
  String? _reported;

  @override
  void initState() {
    super.initState();
    unawaited(_loadMeals());
  }

  Future<void> _loadMeals() async {
    final meals = await ref.read(mealRepositoryProvider).all();
    if (!mounted) return;
    setState(() => _mealDays = {for (final meal in meals) meal.day});
  }

  /// Trainingsminuten je Tag aus Aktivitäten und Krafteinheiten (für Challenges).
  Map<CalendarDay, int> get _minutesByDay {
    final result = <CalendarDay, int>{};
    final since = widget.today.adding(-14);
    for (final activity in widget.activities) {
      final day = activity.day;
      final seconds = activity.activeSeconds;
      if (day == null || day < since || seconds == null) continue;
      result[day] = (result[day] ?? 0) + (seconds / 60).round();
    }
    // Krafttraining mit Uhr steht schon unter den Aktivitäten.
    final strengthDays = {
      for (final activity in widget.activities)
        if (activity.sport == ActivitySport.strength) ?activity.day,
    };
    for (final record in widget.gym) {
      final session = record.session;
      final end = session.end;
      if (session.day < since || end == null || strengthDays.contains(session.day)) continue;
      result[session.day] = (result[session.day] ?? 0) + (end.difference(session.start).inSeconds / 60).round();
    }
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final game = ref.watch(gameServiceProvider);
    final meals = _mealDays;
    final streak = DailyStreak.compute(activeDays: {...widget.trainingDays, ...meals}, today: widget.today);
    final summary = widget.summary;
    final level = GameLevel.progress(summary.totalPoints);
    final trophies = ref.watch(trophyServiceProvider);
    final next = trophies.isReady ? trophies.collection.next(trophies.progress) : null;
    final key =
        '${summary.weekPoints}-${summary.totalPoints}-${streak.current}-${meals.length}-${widget.trainingDays.length}';
    if (_reported != key) {
      _reported = key;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        game.snapshot = GameSnapshot(streak: streak, summary: summary);
        unawaited(
          game.report(
            summary: summary,
            streak: streak,
            inputs: GameInputs(
              today: widget.today,
              minutesByDay: _minutesByDay,
              mealDays: meals,
              adherence: summary.week,
            ),
          ),
        );
      });
    }
    final secondary = Theme.of(context).colorScheme.onSurfaceVariant;
    return FormSection(
      header: tr('Fortschritt'),
      footer: streak.jokerDays.isEmpty
          ? null
          : tr('Joker eingesetzt: Ein freier Tag pro Woche unterbricht die Serie nicht – Pausen gehören dazu.'),
      children: [
        InkWell(
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              fullscreenDialog: true,
              builder: (_) => const FriendsScreen(initialPage: FriendsPage.game),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [
                Row(
                  spacing: 8,
                  children: [
                    Icon(
                      Icons.local_fire_department,
                      color: streak.activeToday ? AppColors.of(context).caution : secondary,
                    ),
                    Expanded(
                      child: Text(
                        streak.current == 1 ? tr('1 Tag in Folge') : tr('{0} Tage in Folge', [streak.current]),
                        style: AppText.headline(context),
                      ),
                    ),
                    Text(tr('Stufe {0}', [level.level]), style: const TextStyle(fontWeight: FontWeight.bold)),
                  ],
                ),
                Semantics(
                  label: tr('Fortschritt zur nächsten Stufe: {0} von {1} Punkten', [level.inLevel, level.perLevel]),
                  child: LiquidProgressBar(value: level.perLevel == 0 ? 0 : level.inLevel / level.perLevel),
                ),
                if (!streak.activeToday && streak.current > 0)
                  Text(
                    tr('Erfasse heute ein Training oder eine Mahlzeit, damit die Serie weiterläuft.'),
                    style: AppText.caption(context).copyWith(color: secondary),
                  ),
              ],
            ),
          ),
        ),
        if (next != null)
          ListTile(
            leading: TrophyMedal(trophy: next, earned: false, size: 32),
            title: Text(tr('Nächste Trophäe: {0}', [next.title])),
            subtitle: Text(trophies.collection.progressText(next, trophies.progress)),
            trailing: const DisclosureChevron(),
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const TrophyScreen())),
          ),
      ],
    );
  }
}

/// „Wettkampf“ in Freunde: Stufe und Serie, Rangliste der Woche, Challenges, Trophäen (Port von `GameView`).
class GameScreen extends ConsumerStatefulWidget {
  const GameScreen({super.key});

  @override
  ConsumerState<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends ConsumerState<GameScreen> {
  @override
  void initState() {
    super.initState();
    // Nach dem ersten Frame (siehe FriendsScreen): `refresh` meldet sofort „lädt“.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_load());
    });
  }

  Future<void> _load() async {
    final (game, trophies) = (ref.read(gameServiceProvider), ref.read(trophyServiceProvider));
    await Future.wait([game.refresh(), trophies.loadFriends()]);
    await trophies.refresh();
  }

  Widget _tile(String value, String label, IconData icon, Color color) => Expanded(
    child: Semantics(
      container: true,
      child: Column(
        spacing: 4,
        children: [
          Icon(icon, color: color),
          Text(value, style: AppText.title(context).copyWith(fontWeight: FontWeight.bold)),
          Text(
            label,
            textAlign: TextAlign.center,
            style: AppText.caption(context).copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    ),
  );

  String _challengeHint(List<Challenge> challenges, {required bool noFriends}) {
    final running = challenges.where((challenge) => challenge.status == 'joined').toList();
    if (noFriends && running.isEmpty) return tr('Challenges gibt es mit Freunden – füge zuerst jemanden hinzu.');
    return [
      tr('Eine Challenge läuft immer eine Kalenderwoche. Der Stand aktualisiert sich beim Öffnen von „Heute“.'),
      if (noFriends) tr('Für eine neue Challenge füge zuerst jemanden als Freund hinzu.'),
      if (running.any((challenge) => challenge.joined.any((member) => !member.me))) personHint(),
    ].join(' ');
  }

  @override
  Widget build(BuildContext context) {
    final game = ref.watch(gameServiceProvider);
    final social = ref.watch(socialServiceProvider);
    final snapshot = game.snapshot;
    final secondary = Theme.of(context).colorScheme.onSurfaceVariant;
    final noFriends = social.friends.friends.isEmpty;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          // Oben, damit man es sieht: Rangliste oder Challenges nicht geladen bzw. Aktion fehlgeschlagen.
          if (game.lastError case final error?)
            FormSection(
              children: [
                ErrorNotice(
                  title: tr('Wettkampf nicht aktualisiert'),
                  message: error,
                  onRetry: () => unawaited(game.refresh()),
                ),
              ],
            ),
          if (snapshot != null)
            FormSection(
              footer: tr(
                'Punkte gibt es für dein eigenes Plan-Ziel, nicht für mehr Training: Wer wenig plant, kann genauso '
                'gewinnen. Beste Serie: {0} Tage.',
                [snapshot.streak.best],
              ),
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
                  child: Row(
                    spacing: 8,
                    children: [
                      _tile(
                        '${snapshot.streak.current}',
                        tr('Tage in Folge'),
                        Icons.local_fire_department,
                        AppColors.of(context).caution,
                      ),
                      _tile(
                        '${GameLevel.progress(snapshot.summary.totalPoints).level}',
                        tr('Stufe'),
                        Icons.star,
                        AppPalette.amber,
                      ),
                      _tile(
                        '${snapshot.summary.weekPoints}',
                        tr('Punkte diese Woche'),
                        Icons.bar_chart,
                        AppColors.of(context).info,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          if (game.invitations.isNotEmpty)
            FormSection(
              header: tr('Einladungen'),
              children: [
                for (final challenge in game.invitations)
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 6,
                      children: [
                        Text(challenge.title, style: AppText.headline(context)),
                        Text(
                          tr('{0} · Woche ab {1}', [
                            challenge.metricTitle,
                            challenge.monday == null ? challenge.week : shortDate(challenge.monday!),
                          ]),
                          style: AppText.caption(context).copyWith(color: secondary),
                        ),
                        Wrap(
                          spacing: 8,
                          children: [
                            FilledButton(onPressed: () => game.join(challenge), child: Text(tr('Mitmachen'))),
                            OutlinedButton(onPressed: () => game.leave(challenge), child: Text(tr('Ablehnen'))),
                          ],
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          FormSection(
            header: tr('Rangliste diese Woche'),
            footer: tr('Wochenpunkte: 100 = alles Geplante erledigt.'),
            children: [
              if (game.leaderboard.length <= 1)
                ListTile(
                  title: Text(
                    tr('Füge Freunde hinzu, um euch in der Rangliste zu vergleichen.'),
                    style: TextStyle(color: secondary),
                  ),
                ),
              for (final entry in game.leaderboard)
                ListTile(
                  tileColor: entry.me ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.08) : null,
                  leading: SizedBox(
                    width: 72,
                    child: Row(
                      spacing: 8,
                      children: [
                        SizedBox(
                          width: 28,
                          child: Text(entry.rank <= 3 ? const ['🥇', '🥈', '🥉'][entry.rank - 1] : '${entry.rank}.'),
                        ),
                        Avatar(
                          person: SocialPerson(username: entry.username, displayName: entry.displayName),
                          size: 30,
                        ),
                      ],
                    ),
                  ),
                  title: Text(
                    entry.me ? tr('Du') : entry.displayName,
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  subtitle: Text(tr('Stufe {0} · 🔥 {1}', [entry.level < 1 ? 1 : entry.level, entry.dayStreak])),
                  trailing: Text(
                    entry.reported ? '${entry.weekPoints}' : '–',
                    style: AppText.body(context).copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
            ],
          ),
          FormSection(
            header: tr('Challenges'),
            footer: _challengeHint(game.challenges, noFriends: noFriends),
            children: [
              ListTile(
                enabled: !noFriends,
                leading: const Icon(Icons.sports_score),
                title: Text(tr('Neue Challenge')),
                onTap: () => Navigator.of(context)
                    .push(MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => const NewChallengeScreen())),
              ),
              for (final challenge in game.challenges)
                if (challenge.status == 'joined') _ChallengeRow(challenge: challenge),
            ],
          ),
          const TrophyBoardSection(),
        ],
      ),
    );
  }
}

class _ChallengeRow extends ConsumerWidget {
  const _ChallengeRow({required this.challenge});

  final Challenge challenge;

  Future<void> _confirmLeave(BuildContext context, WidgetRef ref) async {
    final label = challenge.mineCreated ? tr('Löschen') : tr('Verlassen');
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(challenge.mineCreated ? tr('Challenge für alle löschen?') : tr('Challenge verlassen?')),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(tr('Abbrechen'))),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(label, style: TextStyle(color: AppColors.of(context).alert)),
          ),
        ],
      ),
    );
    if (ok ?? false) await ref.read(gameServiceProvider).leave(challenge);
  }

  Widget _memberRow(BuildContext context, ChallengeMember member, double top) {
    final secondary = Theme.of(context).colorScheme.onSurfaceVariant;
    final stacked = hasLargeText(context);
    final name = Text(
      '${member.winner ? '🏆 ' : ''}${member.me ? tr('Du') : member.displayName}',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    final bar = LiquidProgressBar(
      value: (member.progress.clamp(0, top)) / top,
      color: member.me ? Theme.of(context).colorScheme.primary : secondary,
    );
    final value = Text(
      '${member.progress.toInt()} ${challenge.kind?.unit ?? ''}',
      textAlign: TextAlign.end,
      style: AppText.caption(context),
    );
    final row = stacked
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 4,
            children: [
              name,
              Row(
                spacing: 8,
                children: [
                  Expanded(child: bar),
                  value,
                ],
              ),
            ],
          )
        : Row(
            spacing: 8,
            children: [
              SizedBox(width: 110, child: name),
              Expanded(child: bar),
              SizedBox(width: 64, child: value),
            ],
          );
    if (member.me) return Semantics(container: true, child: row);
    return Semantics(
      container: true,
      button: true,
      child: InkWell(
        key: ValueKey('challenge:${challenge.id}:${member.username}'),
        onTap: () => openPerson(context, username: member.username, displayName: member.displayName),
        child: ConstrainedBox(constraints: const BoxConstraints(minHeight: 44), child: row),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final secondary = Theme.of(context).colorScheme.onSurfaceVariant;
    final top = (challenge.max < 1 ? 1 : challenge.max).toDouble();
    final pending = challenge.members.where((member) => member.status == 'invited').length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Row(
            children: [
              Expanded(child: Text(challenge.title, style: AppText.headline(context))),
              if (challenge.finished)
                Text(
                  challenge.iWon ? tr('🏆 Gewonnen') : tr('Beendet'),
                  style: AppText.caption(context).copyWith(
                    fontWeight: FontWeight.bold,
                    color: challenge.iWon ? AppColors.of(context).caution : secondary,
                  ),
                ),
              IconButton(
                tooltip: challenge.mineCreated ? tr('Löschen') : tr('Verlassen'),
                icon: const Icon(Icons.logout),
                onPressed: () => _confirmLeave(context, ref),
              ),
            ],
          ),
          Text(
            challenge.kind?.rule ?? challenge.metricTitle,
            style: AppText.caption(context).copyWith(color: secondary),
          ),
          for (final member in challenge.joined)
            Padding(padding: const EdgeInsets.only(right: 12), child: _memberRow(context, member, top)),
          if (pending > 0)
            Text(
              tr('{0} eingeladen, noch nicht dabei', [pending]),
              style: AppText.caption(context).copyWith(color: secondary),
            ),
        ],
      ),
    );
  }
}

/// Neue Challenge mit Freunden (Port von `NewChallengeSheet`).
class NewChallengeScreen extends ConsumerStatefulWidget {
  const NewChallengeScreen({super.key});

  @override
  ConsumerState<NewChallengeScreen> createState() => _NewChallengeScreenState();
}

class _NewChallengeScreenState extends ConsumerState<NewChallengeScreen> {
  ChallengeMetric _metric = ChallengeMetric.values.first;
  bool _nextWeek = false;
  final _title = TextEditingController();
  final _invited = <String>{};
  String? _error;
  bool _sending = false;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    final monday = PlanAdjustments.monday(CalendarDay.today());
    setState(() => _sending = true);
    try {
      await ref
          .read(gameServiceProvider)
          .create(
            metric: _metric,
            week: _nextWeek ? monday.adding(7) : monday,
            title: _title.text.trim(),
            invite: _invited.toList(),
          );
      if (mounted) Navigator.of(context).pop();
    } on Object catch (error) {
      setState(() => _error = error is AIClientError ? error.message : '$error');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final friends = ref.watch(socialServiceProvider).friends.friends;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Neue Challenge')),
        leading: BarTextButton(tr('Abbrechen'), onPressed: () => Navigator.of(context).pop()),
        leadingWidth: 100,
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          FormSection(
            footer: _metric.rule,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: DropdownButtonFormField<ChallengeMetric>(
                  initialValue: _metric,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: tr('Worum geht’s?')),
                  items: [
                    for (final metric in ChallengeMetric.values)
                      DropdownMenuItem(value: metric, child: Text(metric.title)),
                  ],
                  onChanged: (metric) => setState(() => _metric = metric ?? _metric),
                ),
              ),
            ],
          ),
          FormSection(
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<bool>(
                    segments: [
                      ButtonSegment(value: false, label: SegmentLabel(tr('Diese Woche'))),
                      ButtonSegment(value: true, label: SegmentLabel(tr('Nächste Woche'))),
                    ],
                    selected: {_nextWeek},
                    showSelectedIcon: false,
                    onSelectionChanged: (selection) => setState(() => _nextWeek = selection.first),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: TextField(
                  controller: _title,
                  decoration: InputDecoration(labelText: tr('Name (optional), z. B. Novemberduell')),
                ),
              ),
            ],
          ),
          FormSection(
            header: tr('Freunde einladen'),
            children: [
              for (final friend in friends)
                CheckboxListTile(
                  title: Text(friend.displayName),
                  value: _invited.contains(friend.username),
                  onChanged: (on) =>
                      setState(() => on ?? false ? _invited.add(friend.username) : _invited.remove(friend.username)),
                ),
            ],
          ),
          FormSection(
            footer: _error,
            children: [
              ListTile(
                enabled: _invited.isNotEmpty && !_sending,
                title: Text(tr('Challenge starten')),
                textColor: Theme.of(context).colorScheme.primary,
                onTap: _start,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
