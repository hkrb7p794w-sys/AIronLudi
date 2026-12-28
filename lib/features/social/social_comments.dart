part of 'social_views.dart';

class CommentsScreen extends ConsumerStatefulWidget {
  const CommentsScreen({super.key, required this.post});

  final SocialPost post;

  @override
  ConsumerState<CommentsScreen> createState() => _CommentsScreenState();
}

class _CommentsScreenState extends ConsumerState<CommentsScreen> {
  List<SocialComment>? _comments;
  final _text = TextEditingController();
  final _textFocus = FocusNode();
  String? _loadError;
  _FailedAction? _failed;

  @override
  void initState() {
    super.initState();
    _text.addListener(() => setState(() {}));
    unawaited(_load());
  }

  @override
  void dispose() {
    _text.dispose();
    _textFocus.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loadError = null);
    try {
      final comments = await ref.read(socialServiceProvider).comments(widget.post);
      if (mounted) setState(() => _comments = comments);
    } on Object catch (error) {
      if (mounted) setState(() => _loadError = _errorText(error));
    }
  }

  Future<void> _change(String failureTitle, Future<void> Function() action) async {
    setState(() => _failed = null);
    try {
      await action();
      if (mounted) await _load();
    } on Object catch (error) {
      if (!mounted) return;
      setState(
        () => _failed = (title: failureTitle, message: _errorText(error), retry: () => _change(failureTitle, action)),
      );
    }
  }

  Future<void> _send() {
    final social = ref.read(socialServiceProvider);
    return _change(tr('Kommentar nicht gesendet'), () async {
      final trimmed = _text.text.trim();
      if (trimmed.isEmpty) return;
      final value = trimmed.runes.length > 280 ? String.fromCharCodes(trimmed.runes.take(280)) : trimmed;
      await social.comment(widget.post, value);
      if (mounted) _text.clear();
    });
  }

  Future<void> _delete(SocialComment comment) {
    final social = ref.read(socialServiceProvider);
    return _change(tr('Kommentar nicht gelöscht'), () => social.deleteComment(comment, on: widget.post));
  }

  Future<void> _report(SocialComment comment) async {
    final sent = await showReportSheet(context, kind: ReportKind.comment, id: comment.id);
    if (sent && mounted) await _load();
  }

  Widget _row(SocialComment comment, {required bool own}) {
    final secondary = Theme.of(context).colorScheme.onSurfaceVariant;
    final author = comment.author;
    return ListTile(
      onTap: own ? null : () => openPerson(context, username: author.username, displayName: author.displayName),
      title: Wrap(
        spacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(author.displayName, style: const TextStyle(fontWeight: FontWeight.bold)),
          if (SocialFormat.date(comment.createdAt) case final date?)
            Text(SocialFormat.relative(date), style: AppText.caption(context).copyWith(color: secondary)),
        ],
      ),
      subtitle: Text(comment.text),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!own)
            IconButton(
              tooltip: tr('Kommentar melden'),
              icon: const Icon(Icons.flag_outlined),
              onPressed: () => _report(comment),
            ),
          if (comment.canDelete)
            IconButton(
              tooltip: tr('Löschen'),
              icon: const Icon(Icons.delete_outline),
              onPressed: () => _delete(comment),
            ),
        ],
      ),
    );
  }

  List<Widget> _list() {
    final social = ref.watch(socialServiceProvider);
    final me = ref.watch(accountServiceProvider).account?.username;
    final comments = _comments?.where((comment) => !social.isBlocked(comment.author.username)).toList();
    return [
      if (comments == null)
        if (_loadError case final error?)
          ErrorNotice(title: tr('Kommentare nicht geladen'), message: error, onRetry: _load)
        else
          LoadingNotice(text: tr('Kommentare werden geladen …'))
      else if (comments.isEmpty)
        EmptyNotice(
          text: tr('Noch keine Kommentare.'),
          action: tr('Kommentar schreiben'),
          icon: Icons.edit_outlined,
          onAction: _textFocus.requestFocus,
        ),
      for (final comment in comments ?? const <SocialComment>[]) _row(comment, own: comment.author.username == me),
      if (comments?.any((comment) => comment.author.username != me) ?? false)
        Padding(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8), child: const _PersonHint()),
    ];
  }

  List<Widget> _failures() => [
    if (_loadError case final error? when _comments != null)
      ErrorNotice(title: tr('Kommentare nicht geladen'), message: error, onRetry: _load),
    if (_failed case final failed?) ErrorNotice(title: failed.title, message: failed.message, onRetry: failed.retry),
  ];

  @override
  Widget build(BuildContext context) {
    final failures = _failures();
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.post.headline),
        automaticallyImplyLeading: false,
        actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: CompactText(tr('Fertig')))],
      ),
      body: LayoutBuilder(
        builder: (context, constraints) => Column(
          children: [
            Expanded(child: ListView(children: _list())),
            if (failures.isNotEmpty)
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: constraints.maxHeight * 0.4),
                child: Material(
                  color: Theme.of(context).colorScheme.surfaceContainer,
                  child: SingleChildScrollView(child: Column(children: failures)),
                ),
              ),
            Material(
              color: Theme.of(context).colorScheme.surfaceContainer,
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    spacing: 8,
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _text,
                          focusNode: _textFocus,
                          minLines: 1,
                          maxLines: 4,
                          decoration: appFieldDecoration(context, hintText: tr('Kommentar …')),
                        ),
                      ),
                      IconButton.filled(
                        style: filledIconButtonStyle(context),
                        tooltip: tr('Senden'),
                        icon: const Icon(Icons.send),
                        onPressed: _text.text.trim().isEmpty ? null : _send,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
