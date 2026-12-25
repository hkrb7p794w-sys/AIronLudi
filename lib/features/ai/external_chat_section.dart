import 'dart:async';

import 'package:coach_core/coach_core.dart' show tr;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../services/providers.dart';
import '../../ui/components.dart';
import '../../ui/share_origin.dart';
import '../../ui/tokens.dart';
import 'coach_exchange.dart';

/// „Mit Claude auswerten“: Prompt samt Daten und Antwortformat in die Zwischenablage, Claude öffnen (oder eine andere
/// KI-App über „Teilen“), danach die kopierte Antwort mit einem Tipp übernehmen (`CoachImport`). Läuft über das eigene
/// Konto in der KI-App, ohne API-Kosten (`ExternalChat`, docs/decisions.md „KI kostenlos“).
class ExternalChatSection extends ConsumerStatefulWidget {
  const ExternalChatSection({super.key, required this.compose});

  /// Text für die KI; `null`, solange die Daten noch laden.
  final String? Function() compose;

  @override
  ConsumerState<ExternalChatSection> createState() => _ExternalChatSectionState();
}

class _ExternalChatSectionState extends ConsumerState<ExternalChatSection> {
  /// Was zuletzt an die KI-App ging (um beim Übernehmen den eigenen Prompt zu erkennen).
  String? _sent;
  String? _note;

  Future<String?> _prepare() async {
    final text = widget.compose();
    if (text == null) return null;
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) {
      setState(() {
        _sent = text;
        _note = null;
      });
    }
    return text;
  }

  Future<void> _openClaude() async {
    if (await _prepare() == null) return;
    final opened = await ref.read(externalChatLauncherProvider).openClaude();
    if (!opened && mounted) {
      setState(
        () => _note = tr(
          'Claude ließ sich nicht öffnen. Der Prompt liegt in der Zwischenablage – füge ihn in Claude oder einer '
          'anderen KI-App ein.',
        ),
      );
    }
  }

  Future<void> _shareToOther() async {
    final text = await _prepare();
    if (text == null) return;
    await SharePlus.instance.share(ShareParams(sharePositionOrigin: shareOrigin(), text: text));
  }

  void _takeAnswer() => unawaited(
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => CoachImportScreen(pasteOnOpen: true, sentText: _sent))),
  );

  @override
  Widget build(BuildContext context) {
    final ready = widget.compose() != null;
    return FormSection(
      header: tr('Mit Claude auswerten'),
      footer: tr(
        'Kostenlos über dein Claude-Konto, ohne API-Key. Prompt, Daten und Antwortformat liegen danach in der '
        'Zwischenablage: in Claude ins Eingabefeld tippen, „Einfügen“, senden. Dann die Antwort kopieren und hier '
        '„Antwort übernehmen“ tippen. Es gelten nur die Nutzungsgrenzen deines Claude-Plans; ist das Kontingent '
        'erschöpft, geht derselbe Prompt auch an eine andere KI-App. Enthält Gesundheitsdaten.',
      ),
      children: [
        ListTile(
          enabled: ready,
          leading: const Icon(Icons.open_in_new),
          title: Text(tr('In Claude öffnen')),
          onTap: ready ? () => unawaited(_openClaude()) : null,
        ),
        ListTile(
          enabled: ready,
          leading: const Icon(Icons.ios_share),
          title: Text(tr('An andere KI-App senden')),
          subtitle: Text(tr('ChatGPT, Gemini, Le Chat …')),
          onTap: ready ? () => unawaited(_shareToOther()) : null,
        ),
        if (_sent != null)
          ListTile(
            leading: const Icon(Icons.content_paste_go),
            title: Text(tr('Antwort übernehmen')),
            subtitle: Text(tr('Nachdem du die Antwort in der KI-App kopiert hast')),
            trailing: const DisclosureChevron(),
            onTap: _takeAnswer,
          ),
        if (_note case final note?) ListTile(title: Text(note, style: AppText.footnote(context))),
      ],
    );
  }
}
