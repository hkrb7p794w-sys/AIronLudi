part of 'social_views.dart';

class _PersonHint extends StatelessWidget {
  const _PersonHint();

  @override
  Widget build(BuildContext context) =>
      Text(personHint(), style: AppText.footnote(context).copyWith(color: AppColors.muted(context)));
}

class _PersonLabel extends StatelessWidget {
  const _PersonLabel({required this.person});

  final SocialPerson person;

  @override
  Widget build(BuildContext context) => Row(
    spacing: 10,
    children: [
      Avatar(person: person, size: 32),
      Flexible(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(person.displayName, overflow: TextOverflow.ellipsis),
            Text(
              '@${person.username}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppText.caption(context).copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    ],
  );
}

enum _FriendSection { search, incoming, outgoing }

class _PersonActionTile extends StatelessWidget {
  const _PersonActionTile({required this.person, required this.onTap, required this.actions});

  final SocialPerson person;
  final VoidCallback? onTap;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: LiquidSpacing.s,
        children: [
          _PersonLabel(person: person),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: actions),
        ],
      ),
    ),
  );
}

/// Freundesliste mit Suche, Anfragen und Einladung (Port von `FriendList`).
class FriendList extends ConsumerStatefulWidget {
  const FriendList({super.key});

  @override
  ConsumerState<FriendList> createState() => _FriendListState();
}

class _FriendListState extends ConsumerState<FriendList> {
  final _query = TextEditingController();
  List<SocialPerson> _results = const [];
  String? _error;
  ({_FriendSection section, String username, _FailedAction action})? _failed;
  final _failureKey = GlobalKey();
  Timer? _debounce;
  int _searchRun = 0;

  @override
  void initState() {
    super.initState();
    _query.addListener(() {
      setState(() {});
      _debounce?.cancel();
      _debounce = Timer(const Duration(milliseconds: 300), _search);
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final run = ++_searchRun;
    try {
      final results = await ref.read(socialServiceProvider).search(_query.text);
      if (mounted && run == _searchRun) {
        setState(() {
          _results = results;
          _error = null;
        });
      }
    } on Object catch (error) {
      if (mounted && run == _searchRun) setState(() => _error = _errorText(error));
    }
  }

  Future<void> _act(
    _FriendSection section,
    String username,
    String failureTitle,
    Future<void> Function() action, {
    bool researchAfter = false,
  }) async {
    setState(() => _failed = null);
    try {
      await action();
      if (!mounted) return;
      setState(() => _error = null);
      if (researchAfter) await _search();
    } on Object catch (error) {
      if (!mounted) return;
      setState(
        () => _failed = (
          section: section,
          username: username,
          action: (
            title: failureTitle,
            message: _errorText(error),
            retry: () => _act(section, username, failureTitle, action, researchAfter: researchAfter),
          ),
        ),
      );
      _revealFailure();
    }
  }

  void _revealFailure() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (_failureKey.currentContext case final shown? when shown.mounted) {
      unawaited(Scrollable.ensureVisible(shown, alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart));
    }
  });

  List<Widget> _failureFor(_FriendSection section, [String? username]) => [
    if (_failed case final failed? when failed.section == section && (username == null || failed.username == username))
      ErrorNotice(
        key: _failureKey,
        title: failed.action.title,
        message: failed.action.message,
        onRetry: failed.action.retry,
      ),
  ];

  Future<void> _add(_FriendSection section, SocialPerson person, String failureTitle) => _act(
    section,
    person.username,
    failureTitle,
    () => ref.read(socialServiceProvider).addFriend(person.username),
    researchAfter: section == _FriendSection.search,
  );

  Future<void> _open(SocialPerson person) async {
    await openPerson(context, username: person.username, displayName: person.displayName);
    if (mounted) await _search();
  }

  Widget _status(String text, TextStyle style) => Padding(
    padding: const EdgeInsets.only(right: LiquidSpacing.s, bottom: LiquidSpacing.xs),
    child: Text(text, style: style),
  );

  Widget _searchAction(SocialPerson person) {
    final social = ref.read(socialServiceProvider);
    final secondary = AppText.caption(context).copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
    final relation = social.isBlocked(person.username)
        ? SocialRelation.blocked
        : person.relation ?? SocialRelation.none;
    return switch (relation) {
      SocialRelation.friends => _status(tr('Befreundet'), secondary),
      SocialRelation.outgoing => _status(tr('Angefragt'), secondary),
      SocialRelation.incoming => TextButton(
        onPressed: () => _add(_FriendSection.search, person, tr('Anfrage nicht angenommen')),
        child: Text(tr('Annehmen')),
      ),
      SocialRelation.blocked => TextButton(
        onPressed: () => _act(
          _FriendSection.search,
          person.username,
          tr('Nicht entsperrt'),
          () => social.unblock(person.username),
          researchAfter: true,
        ),
        child: Text(tr('Entsperren')),
      ),
      SocialRelation.none || SocialRelation.me => FilledButton.icon(
        onPressed: () => _add(_FriendSection.search, person, tr('Anfrage nicht gesendet')),
        icon: const Icon(Icons.person_add_alt, size: 18),
        label: CompactText(tr('Hinzufügen')),
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final social = ref.watch(socialServiceProvider);
    final friends = social.friends;
    final secondary = Theme.of(context).colorScheme.onSurfaceVariant;
    return RefreshIndicator(
      onRefresh: social.refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: TextField(
              controller: _query,
              autocorrect: false,
              decoration: InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: tr('Benutzername suchen'),
                border: OutlineInputBorder(),
              ),
            ),
          ),
          if (_failed?.section == _FriendSection.search) FormSection(children: _failureFor(_FriendSection.search)),
          if (_query.text.isNotEmpty)
            FormSection(
              header: tr('Suche'),
              footer: _results.isEmpty ? null : personHint(),
              children: [
                if (_results.isEmpty)
                  ListTile(
                    title: Text(
                      tr('Niemand gefunden. Benutzernamen beginnen mit dem, was du tippst.'),
                      style: TextStyle(color: secondary),
                    ),
                  ),
                for (final person in _results)
                  _PersonActionTile(
                    person: person,
                    onTap: person.relation == SocialRelation.me ? null : () => _open(person),
                    actions: [Flexible(child: _searchAction(person))],
                  ),
              ],
            ),
          if (friends.incoming.isNotEmpty)
            FormSection(
              header: tr('Anfragen an dich'),
              footer: personHint(),
              children: [
                for (final person in friends.incoming) ...[
                  ..._failureFor(_FriendSection.incoming, person.username),
                  _PersonActionTile(
                    person: person,
                    onTap: () => _open(person),
                    actions: [
                      Flexible(
                        child: FilledButton(
                          onPressed: () => _add(_FriendSection.incoming, person, tr('Anfrage nicht angenommen')),
                          child: CompactText(tr('Annehmen')),
                        ),
                      ),
                      IconButton(
                        tooltip: tr('Ablehnen'),
                        icon: const Icon(Icons.close),
                        onPressed: () => _act(
                          _FriendSection.incoming,
                          person.username,
                          tr('Anfrage nicht abgelehnt'),
                          () => social.removeFriend(person.username),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          FormSection(
            header: tr('Freunde ({0})', [friends.friends.length]),
            children: [
              if (friends.friends.isEmpty)
                ListTile(
                  title: Text(
                    tr('Noch keine Freunde. Suche oben nach einem Benutzernamen oder lade jemanden ein.'),
                    style: TextStyle(color: secondary),
                  ),
                ),
              for (final person in friends.friends)
                ListTile(
                  title: _PersonLabel(person: person),
                  trailing: const DisclosureChevron(),
                  onTap: () => _open(person),
                ),
            ],
          ),
          if (friends.outgoing.isNotEmpty)
            FormSection(
              header: tr('Gesendete Anfragen'),
              children: [
                for (final person in friends.outgoing) ...[
                  ..._failureFor(_FriendSection.outgoing, person.username),
                  StackingTile(
                    onTap: () => _open(person),
                    title: _PersonLabel(person: person),
                    trailing: TextButton(
                      onPressed: () => _act(
                        _FriendSection.outgoing,
                        person.username,
                        tr('Anfrage nicht zurückgezogen'),
                        () => social.removeFriend(person.username),
                      ),
                      child: Text(tr('Zurückziehen')),
                    ),
                  ),
                ],
              ],
            ),
          FormSection(
            footer: tr(
              'Trainings und Mahlzeiten sehen Freunde nur, wenn du sie teilst – Trainings auf Wunsch mit allen Werten wie bei dir, '
              'nie Gewicht, HRV oder Schlaf. Punkte, Serie und Trophäen sehen sie immer; Trophäen kannst du verbergen.',
            ),
            children: [
              ListTile(
                leading: const Icon(Icons.person_add_alt),
                title: Text(tr('Jemanden ohne Konto einladen')),
                trailing: const DisclosureChevron(),
                onTap: () =>
                    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const AccountDetailScreen())),
              ),
            ],
          ),
          if (_error case final error?)
            ListTile(
              title: Text(error, style: AppText.footnote(context).copyWith(color: AppColors.of(context).alert)),
            ),
        ],
      ),
    );
  }
}

/// Was geteilt wird.
sealed class ShareContent {
  const ShareContent();
}

final class ShareWorkout extends ShareContent {
  const ShareWorkout(this.workout);

  final WorkoutShare workout;
}

final class ShareMeal extends ShareContent {
  const ShareMeal(this.meal);

  final SharedMeal meal;
}

/// „Mit Freunden teilen“: kurze Notiz, Vorschau dessen, was geteilt wird, dann senden (Port von
/// `ShareWithFriendsSheet`).
class ShareWithFriendsScreen extends ConsumerStatefulWidget {
  const ShareWithFriendsScreen({super.key, required this.content, this.localKeys = const []});

  final ShareContent content;

  /// Schlüssel des eigenen Trainings (`SocialTimeline.keys`).
  final List<String> localKeys;

  @override
  ConsumerState<ShareWithFriendsScreen> createState() => _ShareWithFriendsScreenState();
}

class _ShareWithFriendsScreenState extends ConsumerState<ShareWithFriendsScreen> {
  final _note = TextEditingController();
  bool _sending = false;
  String? _error;

  /// Alle Werte, die mitgehen können; ob sie mitgehen, entscheidet „Alle Werte teilen“ beim Senden.
  late final WorkoutDetail? _detail = switch (widget.content) {
    ShareWorkout(:final workout) => workout.detail,
    ShareMeal() => null,
  };

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() => _sending = true);
    final trimmed = _note.text.trim();
    final note = trimmed.isEmpty
        ? null
        : (trimmed.runes.length > 280 ? String.fromCharCodes(trimmed.runes.take(280)) : trimmed);
    final social = ref.read(socialServiceProvider);
    try {
      switch (widget.content) {
        case ShareWorkout(:final workout):
          workout
            ..note = note
            ..detail = social.sharesDetails ? _detail : null;
          await social.shareWorkout(workout, localKeys: widget.localKeys);
        case ShareMeal(:final meal):
          await social.shareMeal(MealPostShare(meal: meal, note: note));
      }
      if (mounted) Navigator.of(context).pop();
    } on Object catch (error) {
      if (mounted) setState(() => _error = _errorText(error));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  List<Widget> _preview(SocialService social) => switch (widget.content) {
    ShareWorkout(:final workout) => [
      if (_hasDetail)
        SwitchListTile.adaptive(
          title: Text(tr('Alle Werte teilen')),
          value: social.sharesDetails,
          onChanged: (on) => social.setSharesDetails(on),
        ),
      LabeledRow(label: tr('Training'), value: workout.title),
      if (workout.durationMin case final minutes?) LabeledRow(label: tr('Dauer'), value: tr('{0} min', [minutes])),
      if (workout.distanceKm case final km?)
        LabeledRow(label: tr('Strecke'), value: Units.text('${GermanFormat.decimal(km)} km')),
      if (workout.elevationM case final up?) LabeledRow(label: tr('Höhenmeter'), value: Units.elevation(up)),
      if (workout.sets case final sets?) LabeledRow(label: tr('Sätze'), value: '$sets'),
      if (workout.exercises case final exercises?) ListTile(dense: true, title: Text(exercises.join(' · '))),
      for (final record in workout.records ?? const <String>[])
        ListTile(dense: true, leading: const Icon(Icons.emoji_events), title: Text(record)),
      if (social.sharesDetails)
        for (final line in _detailLines(_detail))
          ListTile(dense: true, leading: const Icon(Icons.check), title: Text(line)),
    ],
    ShareMeal(:final meal) => [
      LabeledRow(label: meal.title, value: tr('{0} kcal', [GermanFormat.grouped(meal.kilocalories)])),
      ListTile(
        dense: true,
        title: Text(
          tr('{0} Positionen mit Mengen und Nährwerten – deine Freunde können sie übernehmen.', [meal.items.length]),
        ),
      ),
    ],
  };

  static List<String> _detailLines(WorkoutDetail? detail) => [
    if (detail?.activity != null) tr('Alle Kennzahlen: Puls, Zonen, Kalorien, Tempo, Trainingseffekt …'),
    if (detail?.report != null) tr('Verlauf, Runden und Abschnitte'),
    if ((detail?.route.length ?? 0) > 1)
      tr('Karte – ohne die ersten und letzten {0} m', [WorkoutDetail.hiddenMeters.round()]),
    if (detail?.exercises.isNotEmpty ?? false) tr('Alle Sätze mit Gewicht und Wiederholungen'),
  ];

  bool get _hasDetail => !(_detail?.isEmpty ?? true);

  String get _footer => switch (widget.content) {
    ShareWorkout() when _hasDetail && ref.read(socialServiceProvider).sharesDetails => tr(
      'Deine Freunde sehen das Training wie du. Gewicht, HRV und Schlaf bleiben auf deinem Gerät. Die Einstellung gilt '
      'auch für „Automatisch teilen“.',
    ),
    ShareWorkout() => tr('Nur Eckdaten: Puls, Kalorien, Verlauf, Karte, Gewicht und Schlaf bleiben auf deinem Gerät.'),
    ShareMeal() => tr('Keine Körperwerte: Gewicht und Schlaf bleiben auf deinem Gerät.'),
  };

  @override
  Widget build(BuildContext context) {
    final social = ref.watch(socialServiceProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Mit Freunden teilen')),
        leading: BarTextButton(tr('Abbrechen'), onPressed: () => Navigator.of(context).pop()),
        leadingWidth: 100,
      ),
      body: social.isAvailable
          ? ListView(
              padding: const EdgeInsets.only(bottom: 32),
              children: [
                FormSection(header: tr('Das sehen deine Freunde'), footer: _footer, children: _preview(social)),
                FormSection(
                  header: tr('Notiz (optional)'),
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: TextField(
                        controller: _note,
                        minLines: 1,
                        maxLines: 4,
                        decoration: InputDecoration(hintText: tr('z. B. Endlich wieder unter 5 min/km!')),
                      ),
                    ),
                  ],
                ),
                FormSection(
                  footer: _error,
                  children: [
                    ListTile(
                      enabled: !_sending,
                      title: Text(tr('Teilen')),
                      textColor: Theme.of(context).colorScheme.primary,
                      trailing: _sending
                          ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
                          : null,
                      onTap: _send,
                    ),
                  ],
                ),
              ],
            )
          : SignInPrompt(title: tr('Konto nötig'), text: tr('Zum Teilen mit Freunden brauchst du ein Konto.')),
    );
  }
}
