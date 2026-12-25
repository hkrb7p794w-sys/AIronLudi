import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/account/sso_sign_in.dart';
import '../../services/ai/ai_client.dart';
import '../../services/providers.dart';
import '../../ui/components.dart';
import '../../ui/sso_button.dart';
import '../../ui/tokens.dart';

/// Anmelden mit Apple oder Google (nur Store-Ausgabe). Wer noch kein Konto hat, wählt danach einen Benutzernamen; mehr
/// braucht es nicht.
class SsoScreen extends ConsumerStatefulWidget {
  const SsoScreen({super.key});

  @override
  ConsumerState<SsoScreen> createState() => _SsoScreenState();
}

class _SsoScreenState extends ConsumerState<SsoScreen> {
  final _username = TextEditingController();
  final _displayName = TextEditingController();

  /// Bestätigte Anmeldung ohne Konto: Jetzt fehlt nur der Benutzername.
  SsoCredential? _pending;
  bool _working = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    for (final controller in [_username, _displayName]) {
      controller.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    _username.dispose();
    _displayName.dispose();
    super.dispose();
  }

  bool get _canCreate =>
      !_working &&
      AccountRules.usernameProblem(_username.text) == null &&
      AccountRules.displayName(_displayName.text) != null;

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      await action();
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _error = switch (error) {
          AIClientError(:final message) => message,
          SsoException(:final message) => message,
          _ => tr('Die Anmeldung hat nicht geklappt. Bitte versuche es noch einmal.'),
        };
        // Bestätigung abgelaufen oder abgelehnt: noch einmal beim Anbieter anmelden.
        if (error case AIHttpError(status: 401)) _pending = null;
      });
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _signIn(SsoProvider provider) => _run(() async {
    final sso = ref.read(ssoSignInProvider);
    final credential = await sso.signIn(provider);
    if (credential == null || !mounted) return;
    if (await ref.read(accountServiceProvider).signInWith(credential, server: sso.server)) {
      if (mounted) Navigator.of(context).pop();
      return;
    }
    if (!mounted) return;
    _displayName.text = credential.displayName;
    _username.text = AccountRules.usernameSuggestion(credential.displayName);
    setState(() => _pending = credential);
  });

  Future<void> _create(SsoCredential credential) => _run(() async {
    await ref
        .read(accountServiceProvider)
        .registerWith(
          credential,
          server: ref.read(ssoSignInProvider).server,
          username: _username.text,
          displayName: _displayName.text,
        );
    if (mounted) Navigator.of(context).pop();
  });

  @override
  Widget build(BuildContext context) {
    final pending = _pending;
    return PopScope(
      canPop: !_working,
      child: Scaffold(
        appBar: AppBar(
          title: Text(pending == null ? tr('Anmelden') : tr('Konto erstellen')),
          leading: BarTextButton(tr('Abbrechen'), onPressed: _working ? null : () => Navigator.of(context).pop()),
          leadingWidth: 100,
        ),
        body: ListView(
          padding: const EdgeInsets.only(bottom: 32),
          children: [
            if (pending == null) ..._choice(context) else ..._names(context, pending),
            if (_error case final error?)
              Padding(
                padding: const EdgeInsets.fromLTRB(32, 12, 32, 0),
                child: Semantics(
                  liveRegion: true,
                  child: Text(error, style: TextStyle(color: AppColors.of(context).alert)),
                ),
              ),
          ],
        ),
      ),
    );
  }

  List<Widget> _choice(BuildContext context) => [
    Padding(
      padding: const EdgeInsets.fromLTRB(24, 32, 24, 24),
      child: Column(
        spacing: 12,
        children: [
          Icon(Icons.group_outlined, size: 48, color: Theme.of(context).colorScheme.primary),
          Text(tr('Ein Konto für Freunde und KI'), textAlign: TextAlign.center, style: AppText.title(context)),
          Text(
            tr('Du brauchst kein neues Passwort, und deine E‑Mail‑Adresse speichern wir nicht.'),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    ),
    for (final provider in ref.watch(ssoSignInProvider).providers)
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 6),
        child: SsoButton(provider: provider, onPressed: _working ? null : () => _signIn(provider)),
      ),
    if (_working)
      Padding(
        padding: EdgeInsets.all(16),
        child: Center(child: CircularProgressIndicator(semanticsLabel: tr('Anmeldung läuft'))),
      ),
  ];

  List<Widget> _names(BuildContext context, SsoCredential credential) {
    final problem = _username.text.isEmpty ? null : AccountRules.usernameProblem(_username.text);
    return [
      FormSection(
        header: tr('Fast fertig'),
        footer: problem ?? tr('Freunde finden dich über den Benutzernamen. Den Anzeigenamen kannst du später ändern.'),
        children: [
          for (final (controller, label) in [(_username, tr('Benutzername')), (_displayName, tr('Anzeigename'))])
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: TextField(
                controller: controller,
                autocorrect: false,
                textCapitalization: controller == _displayName ? TextCapitalization.words : TextCapitalization.none,
                decoration: InputDecoration(labelText: label),
              ),
            ),
        ],
      ),
      FormSection(
        children: [
          ListTile(
            enabled: _canCreate,
            title: Text(tr('Konto erstellen')),
            textColor: Theme.of(context).colorScheme.primary,
            trailing: _working
                ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : null,
            onTap: () => _create(credential),
          ),
        ],
      ),
    ];
  }
}
