import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/providers.dart';
import '../../services/social/social_service.dart';
import '../../ui/components.dart';
import '../../ui/error_text.dart';
import '../../ui/liquid.dart';
import '../../ui/state_views.dart';
import '../../ui/symbols.dart';
import '../../ui/tokens.dart';
import '../account/account_views.dart';
import '../activities/activity_detail_screen.dart';
import '../game/game_views.dart';
import '../game/trophy_views.dart';
import '../gym/workout_parts.dart' show setValues;
import '../nutrition/meal_share_views.dart';
import 'report_views.dart';

part 'social_comments.dart';
part 'social_comments_friends.dart';
part 'social_person.dart';

String _errorText(Object error) => userErrorText(error, tr('Das hat nicht geklappt. Bitte versuche es noch einmal.'));

String personHint() => tr('Tippe auf eine Person, um sie zu sperren oder zu melden.');

IconData postIcon(SocialPost post) => switch (post.symbol) {
  'fork.knife' => Icons.restaurant,
  'trophy.fill' => Icons.emoji_events,
  'star.fill' => Icons.star,
  final symbol => AppSymbols.of(symbol),
};

enum FriendsPage {
  feed('Feed'),
  friends('Freunde'),
  game('Wettkampf');

  const FriendsPage(this._label);

  final String _label;
  String get label => tr(_label);
}

/// Freunde: Feed mit Trainings, Mahlzeiten und Meilensteinen der Freunde sowie Freundesliste mit Suche (Port von
/// `FriendsView`).
class FriendsScreen extends ConsumerStatefulWidget {
  const FriendsScreen({super.key, this.initialPage = FriendsPage.feed});

  final FriendsPage initialPage;

  @override
  ConsumerState<FriendsScreen> createState() => _FriendsScreenState();
}

class _FriendsScreenState extends ConsumerState<FriendsScreen> {
  late FriendsPage _page = widget.initialPage;

  @override
  void initState() {
    super.initState();
    // Nach dem ersten Frame: `refresh` meldet sofort „lädt“ (notifyListeners) – mitten im Aufbau der Seite verboten.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(ref.read(socialServiceProvider).refresh());
      unawaited(ref.read(gameServiceProvider).refresh());
    });
  }

  @override
  Widget build(BuildContext context) {
    final social = ref.watch(socialServiceProvider);
    final invitations = ref.watch(gameServiceProvider).invitations.length;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Freunde')),
        automaticallyImplyLeading: false,
        actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: CompactText(tr('Fertig')))],
      ),
      body: social.isAvailable
          ? Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<FriendsPage>(
                      segments: [
                        for (final page in FriendsPage.values)
                          ButtonSegment(
                            value: page,
                            label: SegmentLabel(switch (page) {
                              FriendsPage.friends when social.incomingCount > 0 => tr('Freunde ({0})', [
                                social.incomingCount,
                              ]),
                              FriendsPage.game when invitations > 0 => tr('Wettkampf ({0})', [invitations]),
                              _ => page.label,
                            }),
                          ),
                      ],
                      selected: {_page},
                      showSelectedIcon: false,
                      onSelectionChanged: (selection) => setState(() => _page = selection.first),
                    ),
                  ),
                ),
                Expanded(
                  child: switch (_page) {
                    FriendsPage.feed => const FeedList(),
                    FriendsPage.friends => const FriendList(),
                    FriendsPage.game => const GameScreen(),
                  },
                ),
              ],
            )
          : SignInPrompt(
              title: tr('Freunde brauchen ein Konto'),
              text: tr(
                'Mit einem eigenen Konto findest du Freunde über den Benutzernamen, siehst ihre Trainings und teilst '
                'Mahlzeiten. Nur du kennst dein Passwort.',
              ),
            ),
    );
  }
}

/// Hinweis mit „Anmelden“ und „Konto erstellen“.
class SignInPrompt extends StatelessWidget {
  const SignInPrompt({super.key, required this.title, required this.text});

  final String title;
  final String text;

  @override
  Widget build(BuildContext context) => CenteredScroll(
    padding: const EdgeInsets.all(32),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 12,
      children: [
        Icon(Icons.people_outline, size: 48, color: Theme.of(context).colorScheme.onSurfaceVariant),
        Text(
          title,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
        ),
        Text(text, textAlign: TextAlign.center),
        FilledButton(onPressed: () => presentAccountAuth(context, AccountAuthMode.login), child: Text(tr('Anmelden'))),
        TextButton(
          onPressed: () => presentAccountAuth(context, AccountAuthMode.register),
          child: Text(tr('Konto erstellen')),
        ),
      ],
    ),
  );
}

/// Beiträge der Freunde (und eigene) mit Nachladen.
class FeedList extends ConsumerWidget {
  const FeedList({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final social = ref.watch(socialServiceProvider);
    final secondary = Theme.of(context).colorScheme.onSurfaceVariant;
    return RefreshIndicator(
      onRefresh: social.refresh,
      child: NotificationListener<ScrollEndNotification>(
        onNotification: (notification) {
          if (notification.metrics.extentAfter < 300) unawaited(social.loadMore());
          return false;
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            if (social.lastError case final error?)
              ListTile(
                leading: Icon(Icons.warning_amber_rounded, color: AppColors.of(context).caution),
                title: Text(error, style: AppText.footnote(context).copyWith(color: AppColors.of(context).caution)),
              ),
            if (social.feed.isEmpty && !social.isLoading)
              Padding(
                padding: const EdgeInsets.all(32),
                child: Text(
                  tr(
                    'Noch nichts geteilt\nTeile ein Training (Abschluss im Gym oder Aktivität › Teilen) oder eine Mahlzeit '
                    '(Ernährung › Teilen). Hier erscheint, was deine Freunde teilen.',
                  ),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: secondary),
                ),
              ),
            for (final post in social.feed) ...[
              InkWell(
                key: ValueKey('beitrag:${post.id}'),
                onTap: () =>
                    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PostDetailScreen(post: post))),
                child: PostCard(post: post, compact: true),
              ),
              const Divider(height: 1),
            ],
            if (social.isLoading)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Center(child: CircularProgressIndicator()),
              ),
          ],
        ),
      ),
    );
  }
}

/// Ein Beitrag: Person, Zeit, Inhalt, Reaktionen und Kommentare (Port von `PostCard`).
class PostCard extends ConsumerStatefulWidget {
  const PostCard({super.key, required this.post, this.compact = false});

  final SocialPost post;

  /// In Listen: nur eine dezente Zusammenfassung der Reaktionen; Antippen öffnet den Beitrag mit allen Reaktionen.
  final bool compact;

  @override
  ConsumerState<PostCard> createState() => _PostCardState();
}

class _PostCardState extends ConsumerState<PostCard> {
  String? _deleteError;

  SocialPost get post => widget.post;

  Future<void> _confirmDelete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Beitrag löschen?')),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(tr('Abbrechen'))),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(tr('Löschen'), style: TextStyle(color: AppColors.of(context).alert)),
          ),
        ],
      ),
    );
    if ((ok ?? false) && mounted) await _delete();
  }

  Future<void> _delete() async {
    setState(() => _deleteError = null);
    try {
      await ref.read(socialServiceProvider).delete(post);
    } on Object catch (error) {
      if (mounted) setState(() => _deleteError = _errorText(error));
    }
  }

  Future<void> _report() async {
    final social = ref.read(socialServiceProvider);
    if (await showReportSheet(context, kind: ReportKind.post, id: post.id)) social.hide(post);
  }

  @override
  Widget build(BuildContext context) {
    final secondary = Theme.of(context).colorScheme.onSurfaceVariant;
    final payload = post.payload;
    final date = post.date;
    final exercises = payload.exercises ?? const <String>[];
    final meal = payload.meal;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Row(
            spacing: 10,
            children: [
              Avatar(person: post.author),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      post.mine ? tr('Du') : post.author.displayName,
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    if (date != null)
                      Text(SocialFormat.relative(date), style: AppText.caption(context).copyWith(color: secondary)),
                  ],
                ),
              ),
              PopupMenuButton<void>(
                tooltip: tr('Optionen'),
                icon: const Icon(Icons.more_horiz),
                itemBuilder: (_) => [
                  if (post.mine)
                    PopupMenuItem(
                      onTap: _confirmDelete,
                      child: Text(tr('Beitrag löschen'), style: TextStyle(color: AppColors.of(context).alert)),
                    )
                  else
                    PopupMenuItem(onTap: _report, child: Text(tr('Beitrag melden'))),
                ],
              ),
            ],
          ),
          Row(
            spacing: 8,
            children: [
              Icon(postIcon(post), size: 20),
              Expanded(child: Text(post.headline, style: AppText.headline(context))),
            ],
          ),
          if (post.facts.isNotEmpty) Text(post.facts, style: TextStyle(color: secondary)),
          if (exercises.isNotEmpty)
            Text(
              exercises.join(' · '),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppText.footnote(context).copyWith(color: secondary),
            ),
          for (final record in payload.records ?? const <String>[])
            Row(
              spacing: 6,
              children: [
                Icon(Icons.emoji_events, size: 16, color: AppColors.of(context).caution),
                Expanded(
                  child: Text(record, style: AppText.footnote(context).copyWith(color: AppColors.of(context).caution)),
                ),
              ],
            ),
          if (payload.note case final note? when note.isNotEmpty) Text(note),
          if (post.kind == SocialPostKind.meal && meal != null && !post.mine)
            OutlinedButton.icon(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => ReceivedMealScreen(preloaded: meal)),
              ),
              icon: const Icon(Icons.download),
              label: Text(tr('In mein Tagebuch übernehmen')),
            ),
          if (_deleteError case final error?)
            ErrorNotice(title: tr('Beitrag nicht gelöscht'), message: error, onRetry: _delete),
          if (widget.compact) ReactionSummary(post: post) else ReactionBar(post: post),
        ],
      ),
    );
  }
}

/// Dezente Zeile für Listen: vorhandene Reaktionen und Kommentare, sonst nichts. Antippen öffnet den Beitrag.
class ReactionSummary extends StatelessWidget {
  const ReactionSummary({super.key, required this.post});

  final SocialPost post;

  @override
  Widget build(BuildContext context) {
    if (post.reactions == 0 && post.comments == 0) return const SizedBox.shrink();
    final secondary = Theme.of(context).colorScheme.onSurfaceVariant;
    return InkWell(
      onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PostDetailScreen(post: post))),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          spacing: 10,
          children: [
            if (post.reactions > 0)
              Text(
                '${post.topReactions} ${post.reactions}',
                style: AppText.caption(context).copyWith(color: secondary),
              ),
            if (post.comments > 0)
              Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 3,
                children: [
                  Icon(Icons.chat_bubble_outline, size: 13, color: secondary),
                  Text(
                    '${post.comments}',
                    semanticsLabel: tr('{0} Kommentare', [post.comments]),
                    style: AppText.caption(context).copyWith(color: secondary),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// Ein Beitrag mit allen Reaktionen und dem Weg zu den Kommentaren. Hat die Person ein Training mit allen Werten geteilt,
/// folgt darunter dieselbe Detailansicht wie bei eigenen Aktivitäten (Übersicht, Karte, Verlauf, Runden, Kennzahlen)
/// bzw. bei Krafteinheiten alle Sätze.
class PostDetailScreen extends ConsumerStatefulWidget {
  const PostDetailScreen({super.key, required this.post});

  final SocialPost post;

  @override
  ConsumerState<PostDetailScreen> createState() => _PostDetailScreenState();
}

class _PostDetailScreenState extends ConsumerState<PostDetailScreen> {
  WorkoutDetail? _detail;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    if (!widget.post.hasDetail) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final detail = await ref.read(socialServiceProvider).detail(widget.post);
      if (mounted) setState(() => _detail = detail);
    } on Object catch (error) {
      if (mounted) setState(() => _error = userErrorText(error, tr('Prüfe die Verbindung.')));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final post = widget.post;
    // Nach einer Reaktion aktualisiert der Dienst den Beitrag im Feed: den aktuellen Stand anzeigen.
    final current = ref.watch(socialServiceProvider).feed.where((item) => item.id == post.id).firstOrNull ?? post;
    return Scaffold(
      appBar: AppBar(title: Text(current.mine ? tr('Dein Beitrag') : current.author.displayName)),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          PostCard(post: current),
          if (current.kind == SocialPostKind.workout) ..._details(current),
        ],
      ),
    );
  }

  List<Widget> _details(SocialPost post) {
    final secondary = Theme.of(context).colorScheme.onSurfaceVariant;
    if (_loading) {
      return [
        FormSection(
          children: [
            ListTile(
              leading: SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2)),
              title: Text(tr('Werte werden geladen …')),
            ),
          ],
        ),
      ];
    }
    if (_error case final notice?) {
      return [
        FormSection(
          footer: tr('Die Werte des Trainings konnten nicht geladen werden. {0}', [notice]),
          children: [
            ListTile(
              leading: Icon(Icons.warning_amber_rounded, color: AppColors.of(context).caution),
              title: Text(tr('Erneut versuchen')),
              textColor: Theme.of(context).colorScheme.primary,
              onTap: _load,
            ),
          ],
        ),
      ];
    }
    final detail = _detail;
    if (detail == null || detail.isEmpty) {
      return [
        FormSection(
          children: [
            ListTile(
              leading: Icon(Icons.info_outline, color: secondary),
              title: Text(
                post.mine
                    ? tr('Für diesen Beitrag hast du nur die Eckdaten geteilt.')
                    : tr(
                        '{0} hat für dieses Training nur die Eckdaten geteilt. Alle Werte '
                        'erscheinen bei Trainings, die mit einer aktuellen App-Version geteilt werden.',
                        [post.author.displayName],
                      ),
                style: AppText.footnote(context).copyWith(color: secondary),
              ),
            ),
          ],
        ),
      ];
    }
    final exercises = [for (final exercise in detail.exercises) SharedExercisesSection(exercise: exercise)];
    final activity = detail.activity;
    if (activity == null) return exercises;
    return [
      ActivityDetailContent(
        activity: activity,
        report: detail.report,
        route: [for (final point in detail.route) (latitude: point.latitude, longitude: point.longitude)],
        afterHeader: exercises,
        showsMissing: false,
      ),
    ];
  }
}

/// Sätze einer geteilten Übung wie in der eigenen Einheit (`SessionDetailScreen`).
class SharedExercisesSection extends ConsumerWidget {
  const SharedExercisesSection({super.key, required this.exercise});

  final SharedExercise exercise;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final custom = ref.watch(coachSettingsProvider).gym.customExercises;
    final isTime =
        exercise.timed ??
        [...custom, ...ExerciseLibrary.all].where((info) => info.name == exercise.name).firstOrNull?.tracking ==
            ExerciseTracking.time;
    return FormSection(
      header: tr(exercise.name),
      children: [
        for (final (index, set) in exercise.sets.indexed)
          LabeledRow(
            label: set.kind == SetKind.working
                ? tr('Satz {0}', [index + 1])
                : tr('Satz {0} · {1}', [index + 1, set.kind.label]),
            value: [
              setValues(
                LoggedSet(reps: set.reps, weightKg: set.weightKg),
                isTime: isTime,
              ),
              if (set.rir case final rir?) 'RIR $rir',
            ].join(' · '),
          ),
      ],
    );
  }
}

/// Reaktionen und Kommentare unter einem Beitrag (Port von `ReactionBar`).
class ReactionBar extends ConsumerWidget {
  const ReactionBar({super.key, required this.post});

  final SocialPost post;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final secondary = Theme.of(context).colorScheme.onSurfaceVariant;
    final primary = Theme.of(context).colorScheme.primary;
    return Row(
      children: [
        for (final reaction in SocialReaction.values)
          Semantics(
            label: '${reaction.label}${post.myReaction == reaction.rawValue ? tr(', gewählt') : ''}',
            button: true,
            excludeSemantics: true,
            child: InkWell(
              borderRadius: BorderRadius.circular(18),
              onTap: () {
                unawaited(HapticFeedback.selectionClick());
                unawaited(ref.read(socialServiceProvider).react(post, reaction));
              },
              child: Container(
                constraints: const BoxConstraints(minWidth: 40, minHeight: 36),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: post.myReaction == reaction.rawValue ? primary.withValues(alpha: 0.2) : null,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Text(reaction.rawValue, style: AppText.headline(context)),
              ),
            ),
          ),
        const Spacer(),
        if (post.reactions > 0)
          Text('${post.topReactions} ${post.reactions}', style: AppText.caption(context).copyWith(color: secondary)),
        TextButton.icon(
          onPressed: () =>
              Navigator.of(context)
                  .push(MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => CommentsScreen(post: post))),
          icon: const Icon(Icons.chat_bubble_outline, size: 16),
          label: Text('${post.comments}', semanticsLabel: tr('{0} Kommentare', [post.comments])),
        ),
      ],
    );
  }
}

/// Anfangsbuchstabe im Kreis, gleiche Farbe je Benutzername.
class Avatar extends StatelessWidget {
  const Avatar({super.key, required this.person, this.size = 36});

  final SocialPerson person;
  final double size;

  static const _palette = [
    AppPalette.blue,
    AppPalette.green,
    AppPalette.orange,
    AppPalette.pink,
    AppPalette.purple,
    AppPalette.teal,
    AppPalette.indigo,
    AppPalette.cyan,
  ];

  /// Gleiche Farbe je Benutzername (auch für Freunde auf Karte und Profil in AIronQuads).
  static Color colorFor(String username) =>
      _palette[username.runes.fold(0, (total, rune) => total + rune) % _palette.length];

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: CircleAvatar(
        radius: size / 2,
        backgroundColor: colorFor(person.username),
        child: Text(
          person.initial,
          style: TextStyle(fontSize: size * 0.45, fontWeight: FontWeight.w600, color: AppPalette.onColor),
        ),
      ),
    );
  }
}
