import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/edition.dart';
import '../../services/ai/ai_client.dart';
import '../../services/providers.dart';
import '../../ui/components.dart';
import '../../ui/error_text.dart';
import '../../ui/liquid.dart';
import '../../ui/state_views.dart';
import '../../ui/tokens.dart';
import '../account/account_views.dart';
import '../settings/settings_index.dart';
import '../settings/settings_screen.dart';
import '../subscription/paywall_screen.dart';
import '../today/today_controller.dart';
import 'ai_data.dart';
import 'coach_facts.dart';

final class _Message {
  _Message({required this.fromCoach, required this.text, this.sources = const []});

  final bool fromCoach;
  final String text;
  final List<String> sources;
}

enum _Remedy {
  signIn(Icons.login),
  settings(Icons.settings_outlined),
  subscribe(Icons.workspace_premium_outlined);

  const _Remedy(this.icon);

  final IconData icon;

  String get label => switch (this) {
    signIn => tr('Anmelden'),
    settings => tr('Einstellungen öffnen'),
    subscribe => tr('Abo ansehen'),
  };
}

/// Chat mit dem Coach. Die App schickt nur Fakten aus ihren Regeln (im Modus „reduziert“ ohne Rohwerte); die KI
/// antwortet daraus. Antworten mit Zahlen, die nicht in den Fakten stehen, verwirft der Worker. Der Verlauf bleibt nur
/// im Speicher, solange der Chat offen ist (Port von `ChatView`).
class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({super.key, required this.snapshot});

  final TodaySnapshot? snapshot;

  static List<String> get suggestions => [
    tr('Soll ich heute hart trainieren?'),
    tr('Wie war mein Schlaf diese Woche?'),
    tr('Wie viel sollte ich heute essen?'),
    tr('Wie läuft meine Vorbereitung?'),
  ];

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  final _messages = <_Message>[];
  final _draft = TextEditingController();
  final _scroll = ScrollController();
  bool _sending = false;
  String? _failure;
  _Remedy? _remedy;

  @override
  void initState() {
    super.initState();
    _draft.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _draft.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _append(_Message message) {
    if (!mounted) return;
    setState(() => _messages.add(message));
    _scrollToEnd();
  }

  void _fail(String reason, {_Remedy? remedy}) {
    if (!mounted) return;
    setState(() {
      _failure = reason;
      _remedy = remedy;
    });
    _scrollToEnd();
  }

  _Remedy get _setup => ref.read(editionProvider).showsServerSettings ? _Remedy.settings : _Remedy.signIn;

  _Remedy? _remedyFor(Object error) {
    if (error == AIClientError.signedOut) return _Remedy.signIn;
    if (error == AIClientError.unauthorized) return _setup;
    if (error == AIClientError.plusRequired || (error is AIHttpError && error.code == 'plus_required')) {
      return _Remedy.subscribe;
    }
    return null;
  }

  Future<void> _resolve(_Remedy remedy) => switch (remedy) {
    _Remedy.signIn => presentAccountAuth(context, AccountAuthMode.login),
    _Remedy.subscribe => PaywallScreen.show(context, PlusFeature.coach),
    _Remedy.settings => Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen(open: SettingsPage.technik))),
  };

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        unawaited(
          _scroll.animateTo(
            _scroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOut,
          ),
        );
      }
    });
  }

  List<ChatMessage> _history(Iterable<_Message> messages) => [
    for (final message in messages) (role: message.fromCoach ? 'coach' : 'user', text: message.text),
  ];

  Future<void> _send(String text) async {
    final question = text.trim();
    if (question.isEmpty || _sending) return;
    final history = _history(_messages);
    _append(_Message(fromCoach: false, text: question));
    _draft.clear();
    await _answer(question, history);
  }

  Future<void> _retry() async {
    if (_sending) return;
    await _answer(_messages.last.text, _history(_messages.take(_messages.length - 1)));
  }

  Future<void> _answer(String question, List<ChatMessage> history) async {
    setState(() {
      _failure = null;
      _sending = true;
    });
    try {
      final ai = ref.read(aiClientProvider);
      if (!ai.isConfigured) {
        _fail(tr('Für den Chat brauche ich den KI-Worker – richte ihn in den Einstellungen ein.'), remedy: _setup);
        return;
      }
      final data = await loadAIData(ref);
      if (!mounted) return;
      final facts = CoachFacts.chat(
        settings: ref.read(coachSettingsProvider),
        sync: ref.read(garminSyncServiceProvider),
        weights: data.weights,
        snapshot: widget.snapshot,
        metrics: data.metrics,
        activities: data.activities,
        meals: data.meals,
        gymDays: [for (final session in data.gym) session.day],
        gym: data.gym,
      );
      final input = ChatContext.focusedInput(facts, question: question, history: history, today: CalendarDay.today());
      final response = await ai.run('coach_chat', input: input);
      final answer = ChatContext.answer(response.output);
      _append(
        answer == null
            ? _Message(fromCoach: true, text: tr('Dazu habe ich gerade keine belegte Antwort.'))
            : _Message(fromCoach: true, text: answer.text, sources: answer.sources),
      );
    } on Object catch (error) {
      if (!mounted) return;
      _fail(
        userErrorText(error, tr('Die Anfrage ist fehlgeschlagen. Versuche es noch einmal.')),
        remedy: _remedyFor(error),
      );
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final secondary = theme.colorScheme.onSurfaceVariant;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Coach fragen')),
        automaticallyImplyLeading: false,
        leading: BarTextButton(tr('Schließen'), onPressed: () => Navigator.of(context).pop()),
        leadingWidth: 100,
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              controller: _scroll,
              padding: const EdgeInsets.all(16),
              children: [
                if (_messages.isEmpty) ...[
                  Text(
                    tr(
                      'Frag mich zu Training, Erholung, Schlaf oder Ernährung. Ich antworte nur aus deinen Daten und den '
                      'Regeln der App.',
                    ),
                    style: TextStyle(color: secondary),
                  ),
                  const SizedBox(height: 8),
                  for (final suggestion in ChatScreen.suggestions)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(onPressed: () => _send(suggestion), child: Text(suggestion)),
                    ),
                ],
                for (final message in _messages) _Bubble(message: message),
                if (_failure case final failure?)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: LiquidSurface(
                      child: Column(
                        children: [
                          ErrorNotice(title: tr('Keine Antwort'), message: failure, onRetry: () => unawaited(_retry())),
                          if (_remedy case final remedy?) ...[
                            FormSection.rowDivider(leading: true),
                            ListTile(
                              leading: Icon(remedy.icon),
                              title: Text(remedy.label),
                              textColor: theme.colorScheme.primary,
                              iconColor: theme.colorScheme.primary,
                              onTap: () => unawaited(_resolve(remedy)),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                if (_sending)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      spacing: 8,
                      children: [
                        const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                        Text(tr('Coach denkt nach …'), style: TextStyle(color: secondary)),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          Material(
            color: theme.colorScheme.surfaceContainer,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 8,
                  children: [
                    Row(
                      spacing: 8,
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _draft,
                            minLines: 1,
                            maxLines: 4,
                            textInputAction: TextInputAction.send,
                            decoration: appFieldDecoration(context, hintText: tr('Frage stellen')),
                            onSubmitted: _send,
                          ),
                        ),
                        IconButton.filled(
                          style: filledIconButtonStyle(context),
                          tooltip: tr('Senden'),
                          icon: const Icon(Icons.arrow_upward),
                          onPressed: _draft.text.trim().isEmpty || _sending ? null : () => _send(_draft.text),
                        ),
                      ],
                    ),
                    Text(
                      tr('Hier antwortet eine KI. Sie kann sich irren und ersetzt keinen ärztlichen Rat.'),
                      style: AppText.caption(context).copyWith(color: secondary),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.message});

  final _Message message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final coach = message.fromCoach;
    return Align(
      alignment: coach ? Alignment.centerLeft : Alignment.centerRight,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.85),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            crossAxisAlignment: coach ? CrossAxisAlignment.start : CrossAxisAlignment.end,
            spacing: 6,
            children: [
              GestureDetector(
                onLongPress: () => Clipboard.setData(ClipboardData(text: message.text)),
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: coach
                        ? theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.15)
                        : theme.colorScheme.primary.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: SelectableText(message.text),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
