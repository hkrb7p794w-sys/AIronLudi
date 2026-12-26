import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../ui/components.dart';
import '../../ui/tokens.dart';

/// Wiederherstellungscode einmalig zeigen; erst nach Bestätigung schließen (Port von `RecoveryCodeView`).
class RecoveryCodeScreen extends StatefulWidget {
  const RecoveryCodeScreen({super.key, required this.code, required this.onDone});

  final String code;
  final VoidCallback onDone;

  @override
  State<RecoveryCodeScreen> createState() => _RecoveryCodeScreenState();
}

class _RecoveryCodeScreenState extends State<RecoveryCodeScreen> {
  bool _saved = false;
  bool _copied = false;

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _saved,
    child: Scaffold(
      appBar: AppBar(title: Text(tr('Konto bereit')), automaticallyImplyLeading: false),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          FormSection(
            header: tr('Dein Wiederherstellungscode'),
            footer: tr(
              'Mit diesem Code setzt du dein Passwort zurück, falls du es vergisst. Er wird nur jetzt angezeigt. '
              'Bewahre ihn sicher auf, z. B. im Passwort-Manager, und gib ihn niemandem.',
            ),
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Center(
                  child: Semantics(
                    label: tr('Wiederherstellungscode {0}', [widget.code.split('').join(' ')]),
                    child: SelectableText(
                      widget.code,
                      style: AppText.title(context).copyWith(fontFamily: 'monospace', fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
              ),
              ListTile(
                leading: Icon(_copied ? Icons.check : Icons.copy),
                title: Text(_copied ? tr('Kopiert') : tr('Kopieren')),
                onTap: () async {
                  await Clipboard.setData(ClipboardData(text: widget.code));
                  if (mounted) setState(() => _copied = true);
                },
              ),
            ],
          ),
          FormSection(
            children: [
              SwitchListTile.adaptive(
                title: Text(tr('Ich habe den Code sicher aufbewahrt')),
                value: _saved,
                onChanged: (on) => setState(() => _saved = on),
              ),
              ListTile(
                enabled: _saved,
                title: Text(tr('Fertig')),
                textColor: Theme.of(context).colorScheme.primary,
                onTap: widget.onDone,
              ),
            ],
          ),
        ],
      ),
    ),
  );
}
