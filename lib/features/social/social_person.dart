part of 'social_views.dart';

Future<void> openPerson(BuildContext context, {required String username, required String displayName}) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PersonScreen(username: username, displayName: displayName),
      ),
    );

typedef _FailedAction = ({String title, String message, Future<void> Function() retry});

class PersonScreen extends ConsumerStatefulWidget {
  const PersonScreen({super.key, required this.username, required this.displayName});

  final String username;
  final String displayName;

  @override
  ConsumerState<PersonScreen> createState() => _PersonScreenState();
}

class _PersonScreenState extends ConsumerState<PersonScreen> {
  SocialProfile? _profile;
  String? _loadError;
  _FailedAction? _failed;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(ref.read(trophyServiceProvider).loadFriends());
    unawaited(_loadProfile());
  }

  Future<void> _loadProfile() async {
    setState(() => _loadError = null);
    try {
      final profile = await ref.read(socialServiceProvider).profile(widget.username);
      if (mounted) setState(() => _profile = profile);
    } on Object catch (error) {
      if (mounted) setState(() => _loadError = _errorText(error));
    }
  }

  Future<void> _run(String failureTitle, Future<void> Function() action, void Function() onSuccess) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _failed = null;
    });
    try {
      await action();
      if (mounted) onSuccess();
    } on Object catch (error) {
      if (mounted) {
        setState(
          () => _failed = (
            title: failureTitle,
            message: _errorText(error),
            retry: () => _run(failureTitle, action, onSuccess),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmBlock() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('{0} sperren?', [widget.displayName])),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(tr('Abbrechen'))),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(tr('Sperren'), style: TextStyle(color: AppColors.of(context).alert)),
          ),
        ],
      ),
    );
    if (!(ok ?? false) || !mounted) return;
    final social = ref.read(socialServiceProvider);
    final trophies = ref.read(trophyServiceProvider);
    final game = ref.read(gameServiceProvider);
    await _run(tr('Nicht gesperrt'), () => social.block(widget.username), () {
      unawaited(trophies.loadFriends());
      unawaited(game.refresh());
      _closeIfOnTop();
    });
  }

  Future<void> _unblock() {
    final social = ref.read(socialServiceProvider);
    return _run(tr('Nicht entsperrt'), () => social.unblock(widget.username), () {
      setState(() => _profile = null);
      unawaited(_loadProfile());
    });
  }

  Future<void> _endFriendship() {
    final social = ref.read(socialServiceProvider);
    return _run(tr('Freundschaft nicht beendet'), () => social.removeFriend(widget.username), _closeIfOnTop);
  }

  void _closeIfOnTop() {
    if (ModalRoute.of(context)?.isCurrent ?? false) {
      Navigator.of(context).pop();
    } else {
      setState(() => _profile = null);
      unawaited(_loadProfile());
    }
  }

  @override
  Widget build(BuildContext context) {
    final social = ref.watch(socialServiceProvider);
    final profile = _profile;
    final relation = profile?.relation;
    final isSelf = widget.username == ref.watch(accountServiceProvider).account?.username;
    final isBlocked = social.isBlocked(widget.username) || relation == SocialRelation.blocked;
    final isFriend =
        !isBlocked &&
        (relation == null
            ? social.friends.friends.any((person) => person.username == widget.username)
            : relation == SocialRelation.friends);
    final alert = TextStyle(color: AppColors.of(context).alert);
    return Scaffold(
      appBar: AppBar(title: Text(widget.displayName)),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          FormSection(
            children: [
              ListTile(
                leading: Avatar(
                  person: SocialPerson(username: widget.username, displayName: widget.displayName),
                  size: 56,
                ),
                title: Text(
                  widget.displayName,
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
                ),
                subtitle: Text('@${widget.username}'),
              ),
            ],
          ),
          if (isFriend || relation == null && !isBlocked) PersonTrophies(username: widget.username),
          if (_loadError case final error?)
            FormSection(
              children: [ErrorNotice(title: tr('Profil nicht geladen'), message: error, onRetry: _loadProfile)],
            )
          else if (profile == null)
            FormSection(children: [LoadingNotice(text: tr('Profil wird geladen …'))])
          else if (isFriend)
            _posts(profile),
          if (_failed case final failed?)
            FormSection(
              children: [ErrorNotice(title: failed.title, message: failed.message, busy: _busy, onRetry: failed.retry)],
            ),
          if (!isSelf)
            FormSection(
              footer: tr(
                'Wer gesperrt ist, sieht deine Beiträge nicht und kann dir keine Anfragen schicken. Es gibt keine '
                'Mitteilung.',
              ),
              children: [
                if (isFriend)
                  ListTile(
                    enabled: !_busy,
                    title: Text(tr('Freundschaft beenden'), style: alert),
                    onTap: _endFriendship,
                  ),
                if (isBlocked)
                  ListTile(enabled: !_busy, title: Text(tr('Entsperren')), onTap: _unblock)
                else
                  ListTile(
                    enabled: !_busy,
                    title: Text(tr('Sperren'), style: alert),
                    onTap: _confirmBlock,
                  ),
                ListTile(
                  title: Text(tr('Person melden')),
                  onTap: () => showReportSheet(context, kind: ReportKind.person, id: widget.username),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _posts(SocialProfile profile) => FormSection(
    header: tr('Letzte Beiträge'),
    children: [
      if (profile.posts.isEmpty)
        ListTile(
          title: Text(tr('Noch nichts geteilt.'), style: TextStyle(color: AppColors.muted(context))),
        ),
      for (final post in profile.posts)
        ListTile(
          leading: Icon(postIcon(post)),
          title: Text(post.headline, style: const TextStyle(fontWeight: FontWeight.w600)),
          subtitle: Text(
            [
              if (post.facts.isNotEmpty) post.facts,
              if (post.date case final date?) SocialFormat.relative(date),
            ].join('\n'),
          ),
        ),
    ],
  );
}
