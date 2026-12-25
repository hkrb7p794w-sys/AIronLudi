import 'package:coach_core/coach_core.dart' show tr;
import 'package:flutter/material.dart';

import 'components.dart';
import 'tokens.dart';

// Laden, Leer und Fehler als Zeilen eines [FormSection] (UI-Regel: jeder datengetriebene Baustein hat diese drei
// Zustände). Leer: ein Satz und ein Knopf. Fehler: was ist passiert, was kann ich tun, „Erneut versuchen“.

/// Laden: kleiner Kreis und ein Satz; Screenreader sagen ihn an.
class LoadingNotice extends StatelessWidget implements LeadingFormRow {
  const LoadingNotice({super.key, this._text});

  final String? _text;
  String get text => _text ?? tr('Wird geladen …');

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: ListTile(
      leading: const ExcludeSemantics(
        child: SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2)),
      ),
      title: Text(text),
    ),
  );
}

/// Leer: ein Satz, was hier erscheinen wird, und ein Knopf, der dorthin führt.
class EmptyNotice extends StatelessWidget {
  const EmptyNotice({super.key, required this.text, required this.action, required this.onAction, this.icon});

  final String text;
  final String action;
  final VoidCallback onAction;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          title: Text(text, style: AppText.body(context).copyWith(color: AppColors.muted(context))),
        ),
        FormSection.rowDivider(leading: icon != null),
        ListTile(
          leading: icon == null ? null : Icon(icon),
          title: Text(action),
          textColor: primary,
          iconColor: primary,
          onTap: onAction,
        ),
      ],
    );
  }
}

/// Fehler: [title] sagt, was passiert ist, [message], was man tun kann (oder die Meldung des Dienstes); darunter
/// „Erneut versuchen“. Während [busy] (z. B. der neue Versuch läuft) ist der Knopf gesperrt.
class ErrorNotice extends StatelessWidget implements LeadingFormRow {
  const ErrorNotice({
    super.key,
    required this.title,
    this.message,
    required this.onRetry,
    this._retryLabel,
    this.busy = false,
  });

  final String title;
  final String? message;
  final VoidCallback onRetry;
  final String? _retryLabel;
  String get retryLabel => _retryLabel ?? tr('Erneut versuchen');
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          liveRegion: true,
          child: ListTile(
            leading: Icon(Icons.warning_amber_rounded, color: AppColors.of(context).caution),
            title: Text(title),
            subtitle: switch (message) {
              final message? => Text(
                message,
                style: AppText.footnote(context).copyWith(color: AppColors.muted(context)),
              ),
              null => null,
            },
          ),
        ),
        FormSection.rowDivider(leading: true),
        ListTile(
          enabled: !busy,
          leading: const Icon(Icons.refresh),
          title: Text(retryLabel),
          textColor: primary,
          iconColor: primary,
          onTap: onRetry,
        ),
      ],
    );
  }
}
