import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/providers.dart';
import '../../ui/components.dart';
import '../../ui/error_text.dart';

/// Passwort ändern; andere Geräte werden danach abgemeldet (Port von `ChangePasswordView`).
class ChangePasswordScreen extends ConsumerStatefulWidget {
  const ChangePasswordScreen({super.key});

  @override
  ConsumerState<ChangePasswordScreen> createState() => _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends ConsumerState<ChangePasswordScreen> {
  final _old = TextEditingController();
  final _new = TextEditingController();
  final _repeated = TextEditingController();
  String? _error;
  bool _working = false;

  @override
  void initState() {
    super.initState();
    for (final controller in [_old, _new, _repeated]) {
      controller.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    for (final controller in [_old, _new, _repeated]) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final username = ref.watch(accountServiceProvider).account?.username ?? '';
    final hint = _new.text.isEmpty
        ? null
        : AccountRules.passwordProblem(_new.text, username: username) ??
              (_repeated.text.isEmpty || _repeated.text == _new.text
                  ? null
                  : tr('Die Passwörter stimmen nicht überein.'));
    final enabled =
        !_working && _old.text.isNotEmpty && hint == null && _repeated.text == _new.text && _new.text.isNotEmpty;
    Widget field(TextEditingController controller, String label) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: TextField(
        controller: controller,
        obscureText: true,
        decoration: InputDecoration(labelText: label),
      ),
    );
    return Scaffold(
      appBar: AppBar(title: Text(tr('Passwort ändern'))),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          FormSection(
            footer: hint ?? tr('Andere Geräte werden danach abgemeldet.'),
            children: [
              field(_old, tr('Bisheriges Passwort')),
              field(_new, tr('Neues Passwort')),
              field(_repeated, tr('Neues Passwort wiederholen')),
            ],
          ),
          FormSection(
            footer: _error,
            children: [
              ListTile(
                enabled: enabled,
                title: Text(tr('Passwort ändern')),
                textColor: Theme.of(context).colorScheme.primary,
                onTap: () async {
                  setState(() => _working = true);
                  try {
                    await ref.read(accountServiceProvider).changePassword(old: _old.text, newPassword: _new.text);
                    if (context.mounted) Navigator.of(context).pop();
                  } on Object catch (error) {
                    setState(
                      () => _error = userErrorText(error, tr('Das hat nicht geklappt. Bitte versuche es noch einmal.')),
                    );
                  } finally {
                    if (mounted) setState(() => _working = false);
                  }
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}
