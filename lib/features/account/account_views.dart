import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../app/edition.dart';
import '../../services/account/sso_sign_in.dart';
import '../../services/ai/ai_client.dart';
import '../../services/providers.dart';
import '../../ui/components.dart';
import '../../ui/dates.dart';
import '../../ui/share_origin.dart';
import '../../ui/state_views.dart';
import '../../ui/tokens.dart';
import '../social/report_views.dart';
import 'change_password_screen.dart';
import 'recovery_code_screen.dart';
import 'sso_screen.dart';
import 'usage_statistics_screen.dart';

String _errorText(Object error) => switch (error) {
  AIClientError(:final message) => message,
  SsoException(:final message) => message,
  _ => '$error',
};

enum AccountAuthMode {
  login('Anmelden'),
  register('Registrieren'),
  recover('Vergessen');

  const AccountAuthMode(this._title);

  final String _title;
  String get title => this == recover ? L10n.pick(german: _title, english: 'Reset') : tr(_title);
}

/// Anmeldefenster öffnen (Einstellungen, Freunde, Einladungslink).
Future<void> presentAccountAuth(BuildContext context, AccountAuthMode mode, {AccountInvite? invite}) =>
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        // Mit Einladung immer die Registrierung am genannten Server, sonst in der Store-Ausgabe Apple und Google.
        builder: (context) => invite == null && _usesSso(context)
            ? const SsoScreen()
            : AccountAuthScreen(initialMode: mode, invite: invite),
      ),
    );

bool _usesSso(BuildContext context) =>
    ProviderScope.containerOf(context, listen: false).read(ssoSignInProvider).providers.isNotEmpty;

/// Abschnitt „Konto“ in den Einstellungen (Port von `AccountSettingsSection`).
class AccountSettingsSection extends ConsumerWidget {
  const AccountSettingsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final account = ref.watch(accountServiceProvider);
    final info = account.account;
    final usesSso = ref.watch(ssoSignInProvider).providers.isNotEmpty;
    return FormSection(
      header: tr('Konto'),
      footer: account.isSignedIn
          ? null
          : usesSso
          ? tr('Mit einem Konto findest du Freunde und nutzt die KI. Deine E-Mail-Adresse speichern wir nicht.')
          : tr(
              'Mit einem eigenen Konto findest du Freunde über den Benutzernamen. Nur du kennst dein Passwort; deine '
              'Gesundheitsdaten bleiben auf diesem Gerät.',
            ),
      children: [
        if (account.isSignedIn && info != null)
          ListTile(
            leading: const Icon(Icons.account_circle),
            title: Text(info.displayName),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('@${info.username}', style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                const DisclosureChevron(),
              ],
            ),
            onTap: () =>
                Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const AccountDetailScreen())),
          )
        else ...[
          if (account.notice case final notice?)
            ListTile(
              leading: Icon(Icons.warning_amber_rounded, color: AppColors.of(context).caution),
              title: Text(notice, style: TextStyle(color: AppColors.of(context).caution)),
            ),
          ListTile(
            title: Text(usesSso ? tr('Anmelden oder Konto erstellen') : tr('Anmelden')),
            textColor: Theme.of(context).colorScheme.primary,
            onTap: () => presentAccountAuth(context, AccountAuthMode.login),
          ),
          if (!usesSso)
            ListTile(
              title: Text(tr('Konto erstellen')),
              textColor: Theme.of(context).colorScheme.primary,
              onTap: () => presentAccountAuth(context, AccountAuthMode.register),
            ),
        ],
      ],
    );
  }
}

/// Anmelden, Registrieren oder Passwort mit dem Wiederherstellungscode zurücksetzen (Port von `AccountAuthView`).
class AccountAuthScreen extends ConsumerStatefulWidget {
  const AccountAuthScreen({super.key, required this.initialMode, this.invite});

  final AccountAuthMode initialMode;
  final AccountInvite? invite;

  @override
  ConsumerState<AccountAuthScreen> createState() => _AccountAuthScreenState();
}

class _AccountAuthScreenState extends ConsumerState<AccountAuthScreen> {
  late AccountAuthMode _mode = widget.invite == null ? widget.initialMode : AccountAuthMode.register;
  late final _server = TextEditingController(text: widget.invite?.workerURL ?? '');
  final _username = TextEditingController();
  final _displayName = TextEditingController();
  final _password = TextEditingController();
  final _repeated = TextEditingController();
  late final _inviteCode = TextEditingController(text: widget.invite?.code ?? '');
  final _recovery = TextEditingController();
  bool _working = false;
  String? _error;
  String? _recoveryCode;

  @override
  void initState() {
    super.initState();
    for (final controller in [_server, _username, _displayName, _password, _repeated, _inviteCode, _recovery]) {
      controller.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    for (final controller in [_server, _username, _displayName, _password, _repeated, _inviteCode, _recovery]) {
      controller.dispose();
    }
    super.dispose();
  }

  /// Server-Feld nur, wenn keiner gespeichert ist oder die Einladung einen anderen nennt.
  bool get _showsServer {
    final saved = AIClient.normalizedURL(ref.read(accountServiceProvider).workerURL);
    if (saved == null) return true;
    final host = widget.invite?.host;
    if (host == null) return false;
    return saved.host.toLowerCase() != host;
  }

  String get _serverURL => _showsServer ? _server.text : ref.read(accountServiceProvider).workerURL;

  bool get _needsInvite =>
      _mode == AccountAuthMode.register && (ref.read(accountServiceProvider).needsInviteCode || _showsServer);

  String? get _usernameHint =>
      _username.text.isEmpty || _mode == AccountAuthMode.login ? null : AccountRules.usernameProblem(_username.text);

  String? get _passwordHint {
    if (_mode == AccountAuthMode.login || _password.text.isEmpty) return null;
    if (AccountRules.passwordProblem(_password.text, username: _username.text) case final problem?) return problem;
    if (_repeated.text.isNotEmpty && _repeated.text != _password.text) {
      return tr('Die Passwörter stimmen nicht überein.');
    }
    return null;
  }

  bool get _canSubmit {
    if (_working || AIClient.normalizedURL(_serverURL) == null || _username.text.isEmpty || _password.text.isEmpty) {
      return false;
    }
    final passwordOK =
        AccountRules.passwordProblem(_password.text, username: _username.text) == null &&
        _repeated.text == _password.text;
    return switch (_mode) {
      AccountAuthMode.login => true,
      AccountAuthMode.register =>
        AccountRules.usernameProblem(_username.text) == null &&
            passwordOK &&
            AccountRules.displayName(_displayName.text) != null &&
            (!_needsInvite || AccountRules.normalizeCode(_inviteCode.text).length == 10),
      AccountAuthMode.recover => passwordOK && AccountRules.normalizeCode(_recovery.text).length == 16,
    };
  }

  Future<void> _submit() async {
    final account = ref.read(accountServiceProvider);
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      if (_showsServer) await account.useServer(_server.text);
      switch (_mode) {
        case AccountAuthMode.login:
          await account.login(username: _username.text, password: _password.text);
          if (mounted) Navigator.of(context).pop();
        case AccountAuthMode.register:
          final code = await account.register(
            username: _username.text,
            displayName: _displayName.text,
            password: _password.text,
            invite: _inviteCode.text,
          );
          if (mounted) setState(() => _recoveryCode = code);
        case AccountAuthMode.recover:
          final code = await account.recover(
            username: _username.text,
            recoveryCode: _recovery.text,
            newPassword: _password.text,
          );
          if (mounted) setState(() => _recoveryCode = code);
      }
    } on Object catch (error) {
      if (mounted) setState(() => _error = _errorText(error));
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_recoveryCode case final code?) {
      return RecoveryCodeScreen(code: code, onDone: () => Navigator.of(context).pop());
    }
    final title = switch (_mode) {
      AccountAuthMode.login => tr('Anmelden'),
      AccountAuthMode.register => tr('Konto erstellen'),
      AccountAuthMode.recover => tr('Passwort vergessen'),
    };
    final hints = [
      ?_usernameHint,
      ?_passwordHint,
      if (_mode == AccountAuthMode.register && _usernameHint == null && _passwordHint == null)
        tr('Freunde finden dich über den Benutzernamen. Passwort: mindestens 10 Zeichen.'),
      if (_mode == AccountAuthMode.recover)
        tr(
          'Den Wiederherstellungscode hast du bei der Registrierung erhalten. Ohne Code kann die Person, die den Server '
          'betreibt, dir einen neuen ausstellen.',
        ),
    ];
    Widget field(TextEditingController controller, String label, {bool secret = false, bool code = false}) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final style = code ? const TextStyle(fontFamily: 'monospace') : null;
          final labelStyle = Theme.of(context).textTheme.bodyLarge?.merge(style);
          final above = textWidth(context, label, labelStyle) + 1 > constraints.maxWidth;
          final input = TextField(
            controller: controller,
            obscureText: secret,
            autocorrect: false,
            enableSuggestions: !secret && !code,
            textCapitalization: code ? TextCapitalization.characters : TextCapitalization.none,
            style: style,
            decoration: InputDecoration(labelText: above ? null : label),
          );
          return above
              ? MergeSemantics(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [WholeWordsText(label), input],
                    ),
                  ),
                )
              : input;
        },
      ),
    );

    return PopScope(
      canPop: !_working,
      child: Scaffold(
        appBar: AppBar(
          title: Text(title),
          // Läuft die Anfrage, bleibt die Seite offen: Der Wiederherstellungscode wird nur einmal gezeigt.
          leading: BarTextButton(tr('Abbrechen'), onPressed: _working ? null : () => Navigator.of(context).pop()),
          leadingWidth: 100,
        ),
        body: ListView(
          padding: const EdgeInsets.only(bottom: 32),
          children: [
            FormSection(
              footer: widget.invite == null
                  ? null
                  : tr('Du wurdest eingeladen. Lege dein eigenes Konto an – nur du kennst dein Passwort.'),
              children: [
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<AccountAuthMode>(
                      segments: [
                        for (final mode in AccountAuthMode.values)
                          ButtonSegment(value: mode, label: SegmentLabel(mode.title)),
                      ],
                      selected: {_mode},
                      showSelectedIcon: false,
                      onSelectionChanged: widget.invite != null
                          ? null
                          : (selection) => setState(() {
                              _mode = selection.first;
                              _error = null;
                            }),
                    ),
                  ),
                ),
              ],
            ),
            if (_showsServer)
              FormSection(
                header: tr('Server'),
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: TextField(
                      controller: _server,
                      keyboardType: TextInputType.url,
                      autocorrect: false,
                      decoration: const InputDecoration(
                        hintText: 'https://coach-ai.<name>.workers.dev',
                        hintMaxLines: 3,
                      ),
                    ),
                  ),
                ],
              ),
            FormSection(
              footer: hints.isEmpty ? null : hints.join('\n'),
              children: [
                field(_username, tr('Benutzername')),
                if (_mode == AccountAuthMode.register) field(_displayName, tr('Anzeigename (z. B. Vorname)')),
                if (_mode == AccountAuthMode.recover) field(_recovery, tr('Wiederherstellungscode'), code: true),
                field(
                  _password,
                  _mode == AccountAuthMode.recover ? tr('Neues Passwort') : tr('Passwort'),
                  secret: true,
                ),
                if (_mode != AccountAuthMode.login) field(_repeated, tr('Passwort wiederholen'), secret: true),
                if (_needsInvite) field(_inviteCode, tr('Einladungscode'), code: true),
              ],
            ),
            FormSection(
              footer: _error,
              children: [
                ListTile(
                  enabled: _canSubmit,
                  title: Text(switch (_mode) {
                    AccountAuthMode.login => tr('Anmelden'),
                    AccountAuthMode.register => tr('Konto erstellen'),
                    AccountAuthMode.recover => tr('Passwort zurücksetzen'),
                  }),
                  textColor: Theme.of(context).colorScheme.primary,
                  trailing: _working
                      ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
                      : null,
                  onTap: _submit,
                ),
              ],
            ),
            if (_error case final error?)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 32),
                child: Text(error, style: TextStyle(color: AppColors.of(context).alert)),
              ),
          ],
        ),
      ),
    );
  }
}

/// Konto verwalten: Anzeigename, Einladungen, Geräte, Passwort, Abmelden, Löschen (Port von `AccountDetailView`).
class AccountDetailScreen extends ConsumerStatefulWidget {
  const AccountDetailScreen({super.key});

  /// „14. Nov. 2026“ aus einer Zeit des Workers (`toISOString()`).
  static String shortDate(String iso) {
    final date = DateTime.tryParse(iso);
    return date == null ? iso : dateFormat('d. MMM y').format(date.toLocal());
  }

  @override
  ConsumerState<AccountDetailScreen> createState() => _AccountDetailScreenState();
}

class _AccountDetailScreenState extends ConsumerState<AccountDetailScreen> {
  // In initState anlegen, nicht lazy: sonst legt erst dispose den Controller an (ref nach dem Abbau).
  late final TextEditingController _displayName;
  String? _error;
  String? _logoutEverywhereError;
  bool _loggingOutEverywhere = false;
  AccountInvite? _newInvite;
  bool _working = false;

  @override
  void initState() {
    super.initState();
    _displayName = TextEditingController(text: ref.read(accountServiceProvider).account?.displayName ?? '')
      ..addListener(() => setState(() {}));
    unawaited(_refresh());
  }

  @override
  void dispose() {
    _displayName.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    final account = ref.read(accountServiceProvider);
    try {
      await account.refresh();
      await account.loadInvites();
    } on Object catch (error) {
      if (mounted) setState(() => _error = _errorText(error));
    }
    if (mounted && !account.isSignedIn) Navigator.of(context).pop();
  }

  Future<void> _run(Future<void> Function() action) async {
    try {
      await action();
    } on Object catch (error) {
      if (mounted) setState(() => _error = _errorText(error));
    }
  }

  Future<void> _confirmLogoutEverywhere() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Auf allen Geräten abmelden?')),
        content: Text(tr('Du musst dich danach auf jedem Gerät neu anmelden.')),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(tr('Abbrechen'))),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(tr('Überall abmelden'), style: TextStyle(color: AppColors.of(context).alert)),
          ),
        ],
      ),
    );
    if (ok ?? false) await _logoutEverywhere();
  }

  Future<void> _logoutEverywhere() async {
    final account = ref.read(accountServiceProvider);
    setState(() => _loggingOutEverywhere = true);
    try {
      await account.logout(everywhere: true);
    } on Object catch (error) {
      if (mounted) setState(() => _logoutEverywhereError = _errorText(error));
    }
    if (!mounted) return;
    setState(() => _loggingOutEverywhere = false);
    if (!account.isSignedIn) Navigator.of(context).pop();
  }

  /// Anbieter, mit dem ein Konto ohne Passwort das Löschen bestätigt; `null`, wenn er auf diesem Gerät fehlt.
  SsoProvider? get _confirmingProvider {
    final available = ref.read(ssoSignInProvider).providers;
    return ref.read(accountServiceProvider).providers.where(available.contains).firstOrNull;
  }

  Future<void> _deleteWithProvider() async {
    final provider = _confirmingProvider;
    if (provider == null) {
      setState(
        () => _error = tr(
          'Zum Löschen musst du dich noch einmal anmelden. Das geht auf einem Gerät, auf dem du dich mit '
          'demselben Anbieter anmelden kannst, und nur mit Internet.',
        ),
      );
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Konto löschen?')),
        content: Text(
          tr(
            'Konto und Anmeldungen werden auf dem Server gelöscht. Deine Daten auf diesem Gerät bleiben. Zur Sicherheit '
            'meldest du dich dafür noch einmal mit {0} an.',
            [provider.title],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(tr('Abbrechen'))),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(tr('Endgültig löschen'), style: TextStyle(color: AppColors.of(context).alert)),
          ),
        ],
      ),
    );
    if (!(ok ?? false)) return;
    await _run(() async {
      final credential = await ref.read(ssoSignInProvider).signIn(provider);
      if (credential == null) return;
      await ref.read(accountServiceProvider).deleteAccountWith(credential);
      if (mounted) Navigator.of(context).pop();
    });
  }

  Future<void> _delete() async {
    if (!ref.read(accountServiceProvider).hasPassword) return _deleteWithProvider();
    final password = await showTextDialog<String>(
      context,
      title: tr('Konto löschen?'),
      content: (context, controller) => Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 12,
        children: [
          Text(
            tr(
              'Konto, Anmeldungen und offene Einladungen werden auf dem Server gelöscht. Deine Daten auf diesem Gerät '
              'bleiben.',
            ),
          ),
          TextField(
            controller: controller,
            obscureText: true,
            decoration: InputDecoration(labelText: tr('Passwort')),
          ),
        ],
      ),
      actions: (context, controller) => [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr('Abbrechen'))),
        TextButton(
          onPressed: () => Navigator.of(context).pop(controller.text),
          child: Text(tr('Endgültig löschen'), style: TextStyle(color: AppColors.of(context).alert)),
        ),
      ],
    );
    if (password == null) return;
    try {
      await ref.read(accountServiceProvider).deleteAccount(password);
      if (mounted) Navigator.of(context).pop();
    } on Object catch (error) {
      if (mounted) setState(() => _error = _errorText(error));
    }
  }

  @override
  Widget build(BuildContext context) {
    final account = ref.watch(accountServiceProvider);
    final info = account.account;
    final secondary = Theme.of(context).colorScheme.onSurfaceVariant;
    final link = _newInvite?.shareURL;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Konto'))),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          if (info != null)
            FormSection(
              header: tr('Profil'),
              footer: tr('Freunde sehen Benutzernamen und Anzeigenamen.'),
              children: [
                LabeledRow(label: tr('Benutzername'), value: '@${info.username}'),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: TextField(
                    controller: _displayName,
                    decoration: InputDecoration(labelText: tr('Anzeigename')),
                    onSubmitted: (name) => _run(() => account.updateDisplayName(name)),
                  ),
                ),
                if (_displayName.text != info.displayName && AccountRules.displayName(_displayName.text) != null)
                  ListTile(
                    title: Text(tr('Anzeigenamen speichern')),
                    textColor: Theme.of(context).colorScheme.primary,
                    onTap: () => _run(() => account.updateDisplayName(_displayName.text)),
                  ),
              ],
            ),
          if (info?.isAdmin ?? false)
            FormSection(
              footer: tr('Gemeldete Inhalte und anonyme Summen zur Nutzung. Nur du als Betreiber siehst sie.'),
              children: [
                ListTile(
                  leading: const Icon(Icons.flag_outlined),
                  title: Text(tr('Meldungen')),
                  trailing: const DisclosureChevron(),
                  onTap: () =>
                      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ReportsScreen())),
                ),
                ListTile(
                  leading: const Icon(Icons.bar_chart),
                  title: Text(tr('Nutzungsstatistik')),
                  trailing: const DisclosureChevron(),
                  onTap: () =>
                      Navigator.of(context)
                          .push(MaterialPageRoute<void>(builder: (_) => const UsageStatisticsScreen())),
                ),
              ],
            ),
          if (info != null)
            FormSection(
              footer: ref.watch(socialServiceProvider).sharesDetails
                  ? tr(
                      'Neue Trainings von Uhr und Gym erscheinen von selbst bei deinen Freunden im Reiter „Verlauf“. '
                      'Mit „Alle Werte teilen“ sehen sie sie wie du: Puls, Zonen, Kalorien, Verlauf, Runden, die Karte '
                      '(ohne Start und Ziel) und alle Sätze. Gewicht, HRV und Schlaf bleiben auf deinem Gerät. Ältere '
                      'Trainings werden nicht nachträglich geteilt.',
                    )
                  : tr(
                      'Neue Trainings von Uhr und Gym erscheinen von selbst bei deinen Freunden im Reiter „Verlauf“ – nur '
                      'Sportart, Dauer, Strecke, Höhenmeter und Sätze. Puls, Kalorien, Verlauf, Karte, Gewicht und Schlaf '
                      'bleiben auf deinem Gerät. Ältere Trainings werden nicht nachträglich geteilt.',
                    ),
              children: [
                SwitchListTile.adaptive(
                  title: Text(tr('Trainings automatisch teilen')),
                  value: ref.read(socialAutoShareProvider).isEnabled,
                  onChanged: (on) async {
                    await ref.read(socialAutoShareProvider).setEnabled(on);
                    if (mounted) setState(() {});
                  },
                ),
                SwitchListTile.adaptive(
                  title: Text(tr('Alle Werte teilen')),
                  value: ref.watch(socialServiceProvider).sharesDetails,
                  onChanged: (on) => ref.read(socialServiceProvider).setSharesDetails(on),
                ),
              ],
            ),
          // Ohne Einladungspflicht genügt es, die App zu laden.
          if (!ref.watch(editionProvider).hasOpenSignIn || ref.watch(storeTestProvider))
            FormSection(
              header: tr('Freunde und Familie einladen'),
              footer: tr('Jede Einladung gilt einmal und 14 Tage. Höchstens 5 offene Einladungen.'),
              children: [
                ListTile(
                  enabled: !_working,
                  leading: const Icon(Icons.person_add_alt),
                  title: Text(tr('Neue Einladung erstellen')),
                  onTap: () async {
                    setState(() => _working = true);
                    await _run(() async {
                      final invite = await account.createInvite();
                      if (mounted) setState(() => _newInvite = invite);
                    });
                    if (mounted) setState(() => _working = false);
                  },
                ),
                if (_newInvite != null && link != null)
                  ListTile(
                    leading: const Icon(Icons.ios_share),
                    title: Text(tr('Einladung {0} teilen', [_newInvite!.code])),
                    onTap: () => SharePlus.instance.share(
                      ShareParams(
                        sharePositionOrigin: shareOrigin(),
                        text: tr(
                          'Komm zu AIronLudi! Mit diesem Link legst du dein Konto an (14 Tage gültig, einmalig): {0}',
                          [link],
                        ),
                      ),
                    ),
                  ),
                for (final invite in account.invites)
                  ListTile(
                    title: Text(invite.code, style: const TextStyle(fontFamily: 'monospace')),
                    subtitle: Text(tr('bis {0}', [AccountDetailScreen.shortDate(invite.expiresAt)])),
                    trailing: IconButton(
                      tooltip: tr('Löschen'),
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () => _run(() => account.deleteInvite(invite.code)),
                    ),
                  ),
              ],
            ),
          FormSection(
            header: tr('Angemeldete Geräte'),
            children: [
              for (final session in account.sessions)
                ListTile(
                  title: Text('${session.device}${session.current ? tr(' · dieses Gerät') : ''}'),
                  subtitle: Text(tr('Zuletzt aktiv {0}', [AccountDetailScreen.shortDate(session.lastUsed)])),
                ),
              ListTile(
                title: Text(tr('Auf allen Geräten abmelden'), style: TextStyle(color: AppColors.of(context).alert)),
                trailing: _loggingOutEverywhere
                    ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
                    : null,
                onTap: _loggingOutEverywhere ? null : _confirmLogoutEverywhere,
              ),
              if (_logoutEverywhereError case final error?)
                ErrorNotice(
                  title: tr('Nicht überall abgemeldet'),
                  message: error,
                  busy: _loggingOutEverywhere,
                  onRetry: _logoutEverywhere,
                ),
            ],
          ),
          FormSection(
            header: tr('Sicherheit'),
            children: [
              if (account.hasPassword)
                ListTile(
                  title: Text(tr('Passwort ändern')),
                  trailing: const DisclosureChevron(),
                  onTap: () =>
                      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ChangePasswordScreen())),
                ),
              ListTile(
                title: Text(tr('Auf diesem Gerät abmelden')),
                textColor: Theme.of(context).colorScheme.primary,
                onTap: () async {
                  await _run(account.logout);
                  if (context.mounted) Navigator.of(context).pop();
                },
              ),
              ListTile(
                title: Text(tr('Konto löschen'), style: TextStyle(color: AppColors.of(context).alert)),
                onTap: _delete,
              ),
            ],
          ),
          if (_error case final error?)
            FormSection(
              children: [
                ListTile(
                  title: Text(error, style: TextStyle(color: AppColors.of(context).alert)),
                ),
              ],
            ),
          if (account.sessions.isEmpty && info == null)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(tr('Wird geladen …'), style: TextStyle(color: secondary)),
            ),
        ],
      ),
    );
  }
}

/// Einladungslink geöffnet, obwohl schon ein Konto angemeldet ist (Port von `AlreadySignedInSheet`).
class AlreadySignedInScreen extends StatelessWidget {
  const AlreadySignedInScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      automaticallyImplyLeading: false,
      actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('OK'))],
    ),
    body: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        spacing: 12,
        children: [
          Icon(Icons.verified_user_outlined, size: 48, color: Theme.of(context).colorScheme.primary),
          Text(
            tr('Schon angemeldet'),
            style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
          ),
          Text(
            tr(
              'Die Einladung ist für eine Person ohne Konto. Gib den Link an die Person weiter, für die er gedacht ist.',
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    ),
  );
}
